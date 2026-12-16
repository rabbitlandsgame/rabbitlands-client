"""Verify client island packages before export, optionally against a sealed server build.

The pairing ID is the existing publication record's digest of the served
manifest block. No Git revision, workstation path or timestamp participates.
Only this identifier needs to travel with a packaged client.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re

V2 = "eloria-assets/maps/continent-v2"
RECORD = "_continent_v2/publication.json"


def _json(path):
    return json.loads(path.read_bytes())


def _verify(path, expected):
    if not path.is_file() or path.is_symlink():
        raise ValueError(f"Missing or linked map input: {path}")
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
            raise ValueError(f"Map input differs from publication: {path}")


def geometry_digest(folder, world):
    """Bind the actual chunk bytes, terrain fields and draw lists for one island.

    Group membership and cartography are checked separately. A change on
    another island must not cause an otherwise identical package to rebuild.
    """
    rows = []
    for entry in world["streamingChunks"]["chunks"]:
        identity = entry["id"]
        if not re.fullmatch(r"\d+_\d+", identity) or entry["manifest"] != f"chunks/{identity}/world.json":
            raise ValueError(f"Invalid chunk identity: {identity}")
        chunk = folder / "chunks" / identity
        if chunk.is_symlink() or not (chunk / "world.json").is_file() or not (chunk / "world.glb").is_file():
            raise ValueError(f"Missing or linked chunk: {chunk}")
        for path in sorted(chunk.iterdir(), key=lambda p: p.name):
            if path.suffix.lower() in {".glb", ".json", ".png", ".zst", ".bin"}:
                if path.is_symlink() or not path.is_file():
                    raise ValueError(f"Invalid chunk content: {path}")
                with path.open("rb") as stream:
                    rows.append((identity, path.name, hashlib.file_digest(stream, "sha256").hexdigest()))
    if not rows:
        raise ValueError(f"Empty streamed territory: {folder}")
    _verify(folder / "ground-shade.bin", world["groundShade"]["sha256"])
    # Preserve pickups, doors, lighting and transforms as well as the chunk
    # list. Collision and cartography are independently checked publications.
    draw = {k: v for k, v in world.items() if k not in ("collision", "minimap")}
    data = json.dumps([draw, rows], sort_keys=True, separators=(",", ":")).encode()
    return hashlib.sha256(data).hexdigest()


def _check_art(folder, world, source):
    published = _json(folder / "publication.json")
    if (published["snapshot"]["sha256"] != source["snapshotSha256"]
            or published["collision"]["servedGridSha256"] != world["collision"]["servedGrid"]["sha256"]
            or published["collision"]["collisionSha256"] != world["collision"]["sha256"]
            or published["bake"]["geometrySha256"] != geometry_digest(folder, world)):
        raise ValueError(f"{folder}: published scenery differs from the map bake")


def _check_boats(record, flags):
    assignments = {(name, key): (row["tile"], row["region"])
                   for name, sailings in flags.items() for key, row in sailings.items()}
    expected = {(row["map"], str(row["object"])): (row["trigger"], row["destination"])
                for row in record["boats"]}
    if len(expected) != len(record["boats"]) or assignments != expected:
        raise ValueError("Boat pennants do not match the published boarding tiles and destinations")


def check(project, *, server=None, stage="m4", record=None):
    """Read source inputs before the packager retires any server-only files."""
    project = Path(project).resolve()
    base = project.parent / V2
    record = _json(record or base / RECORD)
    key = record["server"]["stages"][stage]["manifestBlockSha256"]
    if not re.fullmatch("[0-9a-f]{64}", key):
        raise ValueError("Invalid map publication digest")
    islands, interiors = record["maps"], record.get("interiors", {})
    grids = record["server"]["vendored"]
    registry = _json(project / "data/maps/registry.json")["maps"]
    served = {m for m, row in registry.items() if row.get("status") == "continent-v2-served"}
    if not islands or served != set(islands) or set(grids) != set(islands) | set(interiors):
        raise ValueError("Map publication does not cover the active registry and vendored grids")
    group = {m: {"servedGridSha256": grids[m], "snapshotSha256": row["bake"]["snapshotSha256"]}
             for m, row in islands.items()}
    _verify(base / "_continent_v2/crossings.json", record["inputs"]["crossingsSha256"])
    for source, sha in record["inputs"]["contentTables"].items():
        path = (project.parent / source).resolve()
        if not path.is_relative_to(base):
            raise ValueError(f"Unexpected map content source: {source}")
        _verify(path, sha)
    _check_boats(record, _json(project / "data/world/boat-pennants.json"))
    for name, grid_sha in grids.items():
        if (not re.fullmatch("[a-z0-9_]+", name) or registry.get(name, {}).get("manifest")
                != f"res://../{V2}/{name}/client/world.json"):
            raise ValueError(f"{name}: missing or incorrect package path")
        folder = base / name / "client"
        path = folder / "world.json"
        world = _json(path)
        package = islands[name]["package"] if name in islands else interiors[name]
        collision = world["collision"]
        if (world["coordinateTransform"] != registry[name]["coordinateTransform"]
                or collision["sha256"] != package["collisionSha256"]
                or collision["servedGrid"]["sha256"] != grid_sha or package["servedGridSha256"] != grid_sha):
            raise ValueError(f"{name}: package and published collision disagree")
        _verify(folder / "served-grid.escg.gz", grid_sha)
        _verify(folder / "collision.bin", package["collisionSha256"])
        if name in islands:
            source = islands[name]["bake"]
            if (collision["groupExport"]["maps"] != group
                    or collision["sourceSnapshotSha256"] != source["snapshotSha256"]
                    or collision["sourceSceneSha256"] != source["sceneSha256"]
                    or any(world["provenance"][k] != v for k, v in source.items())):
                raise ValueError(f"{name}: mismatched snapshot or collision group")
            _verify(project / "world_authoring/regions" / name / f"{name}.tscn", source["sceneSha256"])
            _check_art(folder, world, source)
        else:
            _verify(path, package["manifestSha256"])
    if server is not None:
        seal = _json(Path(server) / "tools/served_map_release.json")
        if (seal.get("schema") != "rabbitlands-served-maps-v1" or key != seal.get("publicationSha256")
                or grids != {m: row["gridSha256"] for m, row in seal["maps"].items()}):
            raise ValueError("The server seal is for another map publication")
        for name, sha in grids.items():
            _verify(Path(server) / "tools/collision" / f"{name}.escg.gz", sha)
    return key


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--server", type=Path, help="also compare the server release seal and actual grids")
    parser.add_argument("--stage", default="m4")
    parser.add_argument("--record", type=Path, help="verify a staged candidate publication")
    print("Map publication", check(**vars(parser.parse_args())))
