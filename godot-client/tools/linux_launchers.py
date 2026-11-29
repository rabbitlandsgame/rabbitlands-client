"""The same Linux launcher bytes used by portable packages and online installs."""
import json
from pathlib import Path


def scripts(client: Path | None = None) -> dict[str, str]:
    client = client or Path(__file__).resolve().parents[1]
    config = json.loads((client / "src/updates/linux_launchers.json").read_text(encoding="utf-8"))
    return {row["name"]: config["template"].replace("@LOG@", row["log"]).replace("@MODE@", row["option"])
            for row in config["launchers"]}


def write(root: Path, client: Path | None = None) -> None:
    for name, body in scripts(client).items():
        path = root / name
        path.write_text(body, encoding="utf-8", newline="\n")
        path.chmod(0o755)
