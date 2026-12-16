"""Verify the client half of a paired map release, using a tiny complete island."""
import hashlib
import json
from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import map_release as release  # noqa: E402


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if not isinstance(data, bytes):
        data = json.dumps(data).encode()
    path.write_bytes(data)
    return hashlib.sha256(data).hexdigest()


@pytest.fixture
def pair(tmp_path):
    project = tmp_path / "client/godot-client"
    root = project.parent / release.V2
    region = root / "shore/client"
    hall = root / "hall/client"
    server = tmp_path / "server"
    scene = write(project / "world_authoring/regions/shore/shore.tscn", b"trees")
    crossings = write(root / "_continent_v2/crossings.json", b"lanes")
    source = {"sceneSha256": scene, "snapshotSha256": "b" * 64}
    table = root / "shore/content/spawns.json"
    table_digest = write(table, {"spawns": []})
    grid = {}
    for name in ("shore", "hall"):
        grid[name] = write(root / name / "client/served-grid.escg.gz", name.encode())
        write(server / "tools/collision" / (name + ".escg.gz"), name.encode())
    registry = {"shore": {"status": "continent-v2-served"}, "hall": {}}
    for name in registry:
        registry[name].update(coordinateTransform={"serverCells": [12, 12]},
                              manifest=f"res://../{release.V2}/{name}/client/world.json")
    write(project / "data/maps/registry.json", {"maps": registry})
    packages = {}
    for name, path in (("shore", region), ("hall", hall)):
        lattice = write(path / "collision.bin", name.encode())
        packages[name] = {"collisionSha256": lattice, "servedGridSha256": grid[name]}
        world = {"coordinateTransform": registry[name]["coordinateTransform"],
                 "collision": {"sha256": lattice, "servedGrid": {"sha256": grid[name]}}}
        if name == "shore":
            world.update(seaBed={"sha256": write(region / "sea-bed.bin", b"shallows")})
            world.update(provenance=source, groundShade={"sha256": write(region / "ground-shade.bin", b"shade")},
                         streamingChunks={"chunks": [{"id": "00_00", "manifest": "chunks/00_00/world.json"}]})
            write(region / "chunks/00_00/world.json", {})
            write(region / "chunks/00_00/world.glb", b"meadow")
            world["collision"].update(groupExport={"maps": {"shore": {
                "snapshotSha256": source["snapshotSha256"], "servedGridSha256": grid[name]}}},
                sourceSnapshotSha256=source["snapshotSha256"], sourceSceneSha256=scene)
            write(region / "publication.json", {"snapshot": {"sha256": source["snapshotSha256"]},
                  "collision": packages[name], "bake": {"geometrySha256": release.geometry_digest(region, world)}})
        digest = write(path / "world.json", world)
        if name == "hall":
            packages[name]["manifestSha256"] = digest
    write(project / "data/world/boat-pennants.json", {"shore": {"7": {"tile": [2, 3], "region": "bay"}}})
    write(root / release.RECORD, {
        "server": {"stages": {"m4": {"manifestBlockSha256": "f" * 64}}, "vendored": grid},
        "inputs": {"crossingsSha256": crossings, "contentTables": {
            table.relative_to(project.parent).as_posix(): table_digest}},
        "boats": [{"map": "shore", "object": 7, "trigger": [2, 3], "destination": "bay"}],
        "maps": {"shore": {"bake": source, "package": packages["shore"]}}, "interiors": {"hall": packages["hall"]},
    })
    write(server / "tools/served_map_release.json", {"schema": "rabbitlands-served-maps-v1",
          "publicationSha256": "f" * 64, "maps": {m: {"gridSha256": d} for m, d in grid.items()}})
    return project, server, root


def test_match_requires_no_server_during_packaging(pair):
    project, server, _ = pair
    assert release.check(project) == release.check(project, server=server) == "f" * 64


@pytest.mark.parametrize("file", [
    "shore/client/chunks/00_00/world.glb", "shore/client/chunks/00_00/world.json",
    "shore/client/chunks/00_00/road.zst", "shore/client/ground-shade.bin",
    "shore/client/sea-bed.bin", "shore/client/collision.bin", "hall/client/served-grid.escg.gz", "_continent_v2/crossings.json",
    "shore/content/spawns.json",
])
def test_mutated_package_refused(pair, file):
    project, _, root = pair
    write(root / file, b"changed")
    with pytest.raises(ValueError):
        release.check(project)


@pytest.mark.parametrize("field", ["lighting", "interactives", "harvestables", "environment", "portals"])
def test_edited_draw_or_interaction_data_requires_a_fresh_bake(pair, field):
    project, _, root = pair
    path = root / "shore/client/world.json"
    world = json.loads(path.read_bytes())
    world[field] = {"handEdited": True}
    write(path, world)
    with pytest.raises(ValueError, match="published scenery"):
        release.check(project)


def test_another_publication_or_stale_vendored_grid_cannot_pair(pair):
    project, server, _ = pair
    seal = server / "tools/served_map_release.json"
    data = json.loads(seal.read_bytes())
    write(seal, dict(data, publicationSha256="e" * 64))
    with pytest.raises(ValueError, match="another map publication"):
        release.check(project, server=server)
    write(seal, data)
    write(server / "tools/collision/hall.escg.gz", b"unrelated")
    with pytest.raises(ValueError, match="hall.escg"):
        release.check(project, server=server)


def test_wrong_pennant_and_duplicate_destination_refused(pair):
    project, _, root = pair
    path = root / release.RECORD
    record = json.loads(path.read_bytes())
    for changes in ({"destination": "reef"}, {"trigger": [2, 4]}, {"object": 9}):
        write(path, dict(record, boats=[dict(record["boats"][0], **changes)]))
        with pytest.raises(ValueError, match="pennants"):
            release.check(project)
    write(path, dict(record, boats=record["boats"] * 2))
    with pytest.raises(ValueError, match="pennants"):
        release.check(project)


def test_current_grid_cannot_mask_a_different_source_scene_or_group(pair):
    project, _, root = pair
    path = root / "shore/client/world.json"
    data = json.loads(path.read_bytes())
    data["collision"]["groupExport"]["maps"]["shore"]["servedGridSha256"] = "a" * 64
    write(path, data)
    with pytest.raises(ValueError, match="collision group"):
        release.check(project)
