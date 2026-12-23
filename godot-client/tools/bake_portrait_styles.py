"""Re-render the editable Human presets on Godot's real High actor, once per peer."""
from __future__ import annotations

import argparse
from contextlib import ExitStack
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

CLIENT = Path(__file__).resolve().parents[1]
OUTPUT = CLIENT / "assets/ui/portrait_styles"
sys.path.insert(0, str(CLIENT / "tests/integration"))
from crowd_benchmark_support import BenchmarkLock, default_lock_path  # noqa: E402


def render(executable: Path, folder: Path, version: int) -> dict[str, bytes]:
    directory = folder / f"pc{version}"
    env = dict(os.environ, APPDATA=str(folder / "roaming"), LOCALAPPDATA=str(folder / "local"),
               XDG_DATA_HOME=str(folder / "data"), XDG_CONFIG_HOME=str(folder / "config"))
    subprocess.run([
        str(executable), "--path", str(CLIENT), "--windowed", "--resolution", "320x320",
        "--rendering-method", "forward_plus", "--disable-vsync", "--fixed-fps", "30",
        "--script", "res://tests/integration/character_fidelity.gd", "--",
        "--mode", "portraits", "--ids", "designs", "--protocol", str(version),
        "--views", "card", "--pose", "Idle", "--time", "0.34", "--size", "320",
        "--light", "soft", "--out", directory.as_posix(),
    ], cwd=CLIENT, env=env, check=True, timeout=600)
    report = json.loads((directory / "capture.json").read_text(encoding="utf8"))
    photos = {}
    if report["errors"] or not report["records"]:
        raise ValueError(f"Failed PC/{version} capture")
    for row in report["records"]:
        key = row["id"]
        if not re.fullmatch("[a-z][a-z0-9_]*", key) or key in photos or key.endswith("_pc3"):
            raise ValueError(f"Choose a unique plain preset name for {key!r}")
        if row["file"] != f"{key}-high-card.png" or row["equipment"]:
            raise ValueError(f"Unexpected camera or gear for {key}")
        data = (directory / row["file"]).read_bytes()
        if data[16:24] != (320).to_bytes(4, "big") * 2:
            raise ValueError(f"Incorrect portrait size for {key}")
        photos[key] = data
    return photos


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path, help="Supported Godot console executable")
    parser.add_argument("--check", action="store_true", help="Compare on the same GPU without writing")
    args = parser.parse_args()
    exe = args.godot.resolve(strict=True)
    with ExitStack() as stack:
        for path in sorted({default_lock_path(CLIENT), default_lock_path(exe.parent)}):
            stack.enter_context(BenchmarkLock(path, timeout=300, label="portrait-styles"))
        temp = Path(stack.enter_context(tempfile.TemporaryDirectory(prefix="rl-portraits-")))
        older = render(exe, temp, 3)
        latest = render(exe, temp, 4)
    if older.keys() != latest.keys():
        raise ValueError("PC/3 and PC/4 preset lists differ")
    targets = {}
    for name, data in latest.items():
        targets[OUTPUT / f"{name}.png"] = data
        alternative = OUTPUT / f"{name}_pc3.png"
        if data != older[name] or alternative.exists():
            targets[alternative] = older[name]
    changed = [p for p, data in targets.items() if not p.is_file() or p.read_bytes() != data]
    print(f"{len(latest)} editable looks, {len(targets)} cards, {len(changed)} changed")
    if changed and args.check:
        raise SystemExit("Mismatched cards: " + ", ".join(p.name for p in changed))
    if changed:
        OUTPUT.mkdir(parents=True, exist_ok=True)
        for path in changed:
            path.write_bytes(targets[path])
            print(path.name)


if __name__ == "__main__":
    main()
