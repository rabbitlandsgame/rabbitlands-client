"""Opt-in desktop audio. Import outside Git and inject only game resources before splitting."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import re
import tempfile

import pck_split as pck

INDEX = "data/gameplay_audio.json"
DIRECTORY = "assets/audio/gameplay/"
ID = re.compile(r"[a-z][a-z0-9_]{0,47}")


# Private-only slots do not require a placeholder WAV or a public license entry.
EXTRA_GROUPS = {
    "Movement": "step_mud step_ice step_metal".split(),
    "Interface": "quest_take page_turn map_pin mail_notice ui_denied".split(),
    "Magic": "heal_land ward_on blink_arrive venom_hit magic_impact heat_hit frost_hit radiant_hit drain_pull ward_break veil_fall summon_enter".split(),
    "Combat": "bow_release arrow_land armor_block hurt_low downed return_play".split(),
    "Weather": "thunder_far".split(),
    "Wildlife": "harbor_gull wolf_alert boar_rush bear_challenge stag_alarm shell_attack wing_lift golem_move".split(),
    "Events": "gauntlet_ready timer_low wave_start crown_roar caravan_start bloom_wake vault_timer sky_warning fair_start".split(),
    "Craft": "craft_finish smelt_quench hammer_shape tailor_pull potion_cork alchemy_react gear_lock craft_fail craft_summon craft_jewel".split(),
    "Travel": "cache_open waystone_travel gate_pass secret_found mine_drop waypoint_arrive drop_lever".split(),
    "Trade": "storage_open trade_seal equip_gear potion_drink".split(),
    "Gathering": "mine_strike ore_crystal gather_wet rare_find water_fill".split(),
    "Ambience": "harbor_water taproom_air forge_air woods_day wild_dark mine_air market_air reed_marsh rock_surf steppe_breeze snow_ridge thunder_rain sand_gusts ash_drift vault_resonance barrow_air temple_air fire_depths".split(),
}
EXTRA = {name: group for group, names in EXTRA_GROUPS.items() for name in names}


def outside_git(path: Path) -> Path:
    path = path.resolve()
    for parent in (path, *path.parents):
        if (parent / ".git").exists() or ((parent / "HEAD").is_file() and (parent / "objects").is_dir()):
            raise ValueError("Private audio must stay outside Git")
    return path


def read_manifest(path: Path, *, review: bool) -> list[dict]:
    path = outside_git(path)
    if not path.is_file():
        raise ValueError("Missing private audio manifest")
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("Expected a private audio manifest object")
    if data.get("schema") != 1 or data.get("purpose") not in ("review", "distribution"):
        raise ValueError("Expected a version 1 private audio manifest with an explicit purpose")
    if data["purpose"] == "review" and not review:
        raise ValueError("Review audio is for local standalone builds only")
    clearance = data.get("clearance")
    if data["purpose"] == "distribution" and not (isinstance(clearance, str) and clearance.strip()):
        raise ValueError("Missing private distribution clearance reference")
    cues = data.get("cues")
    if not isinstance(cues, list) or not cues:
        raise ValueError("No private cues selected")
    seen = set()
    for cue in cues:
        if not isinstance(cue, dict) or not all(isinstance(cue.get(k, ""), str)
                                                for k in ("kind", "target", "title", "sha256", "file")):
            raise ValueError("Invalid private cue fields")
        kind, target = cue.get("kind"), cue.get("target")
        if kind not in ("effect", "music") or not ID.fullmatch(str(target or "")):
            raise ValueError("Invalid private cue type or target")
        if (kind, target) in seen:
            raise ValueError(f"Duplicate private cue for {target}")
        seen.add((kind, target))
        ext = ".wav" if kind == "effect" else ".ogg"
        name = cue.get("file", "")
        if not re.fullmatch(r"[a-z0-9_-]{1,80}" + re.escape(ext), name):
            raise ValueError("Expected a local WAV effect or Ogg music basename")
        source = path.parent / name
        if source.is_symlink() or source.resolve().parent != path.parent or not source.is_file():
            raise ValueError(f"Missing or redirected private cue for {target}")
        if not re.fullmatch("[0-9a-f]{64}", cue.get("sha256", "")) or pck.sha256(source) != cue["sha256"]:
            raise ValueError(f"Wrong private audio hash for {target}")
        cue["source"] = source
        cue["review"] = data["purpose"] == "review"
    return cues


def _index_row(cue: dict) -> dict:
    kind, target = cue["kind"], cue["target"]
    name = f"rlgame_{kind}_{target}{cue['source'].suffix}"
    return {"kind": kind, "target": target, "file": "gameplay/" + name,
            "title": cue.get("title", target), "group": EXTRA.get(target, "")}


def _prepare(project: Path, scratch: Path, cues: list[dict]) -> list[dict]:
    audio = project / "assets/audio"
    catalog = json.loads((audio / "catalog.json").read_text(encoding="utf-8"))
    programs = json.loads((audio / "music-program.json").read_text(encoding="utf-8"))["programs"]
    effects = {row["name"] for row in catalog["sounds"]} | {"harbor_bell"} | set(EXTRA)
    (scratch / DIRECTORY).mkdir(parents=True)
    (scratch / "project.godot").write_text('config_version=5\n[application]\nconfig/name="Audio import"\n')
    rows = []
    for cue in cues:
        kind, target = cue["kind"], cue["target"]
        if target not in (programs if kind == "music" else effects):
            raise ValueError(f"Unknown {kind} target {target}")
        source = cue["source"]
        row = _index_row(cue)
        payload = source.read_bytes()
        if hashlib.sha256(payload).hexdigest() != cue["sha256"]:
            raise ValueError(f"Private input changed during build: {target}")
        (scratch / "assets/audio" / row["file"]).write_bytes(payload)
        rows.append(row)
    return rows


def _resources(scratch: Path, rows: list[dict], *, review: bool = False) -> dict[str, pck.Source]:
    result = {INDEX: pck.Source(data=json.dumps({"schema": 1, "cues": rows, "review": review},
                                               sort_keys=True).encode())}
    for row in rows:
        path = "assets/audio/" + row["file"]
        sidecar = scratch / (path + ".import")
        if not sidecar.is_file():
            raise ValueError(f"Godot did not import {path}")
        remap = sidecar.read_text(encoding="utf-8").split("[deps]")[0]
        paths = re.findall(r'^path="res://(.+)"$', remap, re.MULTILINE)
        extension = "sample" if row["kind"] == "effect" else "oggvorbisstr"
        prefix = pck.IMPORTED + Path(path).name + "-"
        if len(paths) != 1 or not re.fullmatch(re.escape(prefix) + r"[0-9a-f]{32}\." + extension, paths[0]):
            raise ValueError(f"Unexpected import mapping for {path}")
        product = scratch / paths[0]
        if not product.is_file() or not product.stat().st_size:
            raise ValueError(f"Missing private product for {path}")
        # Reference by path. Fresh import UIDs are local to the isolated editor project.
        remap = re.sub(r'^uid=.*\n', '', remap, flags=re.MULTILINE)
        result[path + ".import"] = pck.Source(data=remap.encode())
        result[paths[0]] = pck.Source(path=product, size=product.stat().st_size)
    return result


def inject(godot: Path, project: Path, monolith: Path, logs: Path, cues: list[dict], run_godot) -> set[str]:
    """Runs after final export, so the source tree, export cache and launcher never see the recordings."""
    outside_git(monolith)
    outside_git(logs)
    if INDEX not in (project / "src/audio/audio_director.gd").read_text(encoding="utf-8"):
        raise ValueError("The selected revision cannot play private audio")
    source = pck.read_pack(monolith)
    if any(reserved(name) for name in source.entries):
        raise ValueError("Private audio namespace is already occupied")
    with tempfile.TemporaryDirectory(dir=logs, prefix="audio-") as tmp:
        scratch = Path(tmp).resolve()
        user = scratch / "profile"
        user.mkdir()
        editor = scratch / "editor"
        rows = _prepare(project, editor, cues)
        env = dict(os.environ, APPDATA=str(user), LOCALAPPDATA=str(user), HOME=str(user),
                   XDG_DATA_HOME=str(user), XDG_CONFIG_HOME=str(user))
        text = run_godot(godot, ["--headless", "--editor", "--path", str(editor), "--import"],
                         logs / "private-import.log", timeout=300, env=env, cwd=editor)
        if "ERROR:" in text:
            raise ValueError("Private audio import failed. Check private-import.log")
        additions = _resources(editor, rows, review=all(c.get("review") for c in cues))
        entries = {name: pck.Source(monolith, entry.offset, entry.size, entry.md5)
                   for name, entry in source.entries.items()}
        output = scratch / "mixed.pck"
        pck.write_pack(output, entries | additions, fmt=source.format, version=source.version)
        output.replace(monolith)
        return set(additions)


def guard_project(project: Path) -> None:
    # Inputs must never enter the shared project import, including on public builds.
    if (project / INDEX).exists() or (project / DIRECTORY).exists():
        raise ValueError("Reserved private audio paths in build checkout")
    if any((project / ".godot/imported").glob("rlgame_*")):
        raise ValueError("Stale gameplay audio in project import cache")


def reserved(name: str) -> bool:
    return name == INDEX or name.startswith((DIRECTORY, pck.GAMEPLAY_IMPORT))


def verify(app: Path, expected: set[str], cues: list[dict]) -> None:
    core = pck.read_pack(app / "RabbitLands.pck")
    if set(filter(reserved, core.entries)) != expected:
        raise ValueError("Private core contents differ from the selected resources")
    if cues:
        index = json.loads(core.read(INDEX))
        if (index.get("schema") != 1 or any(index.get("review") is not c["review"] for c in cues)
                or index.get("cues") != [_index_row(c) for c in cues]):
            raise ValueError("Private audio index or review mode does not match the manifest")
    # The split proof has already established unique ownership of every entry.
    # Check for source copies and renamed products in the staged tree as well.
    fingerprints = {(c["source"].stat().st_size, c["sha256"]) for c in cues}
    for name in expected:
        if name.startswith(pck.GAMEPLAY_IMPORT):
            fingerprints.add((core.entries[name].size, hashlib.sha256(core.read(name)).hexdigest()))
    sizes = {size for size, _ in fingerprints}
    for path in app.parent.rglob("*"):
        if path.is_file():
            size = path.stat().st_size
            if (reserved(path.relative_to(app.parent).as_posix().removeprefix("app/"))
                    or path.name.startswith("rlgame_")
                    or (size in sizes and (size, pck.sha256(path)) in fingerprints)):
                raise ValueError(f"Loose private audio in stage: {path.name}")
