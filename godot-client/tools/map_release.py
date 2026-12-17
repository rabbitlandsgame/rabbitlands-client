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
import subprocess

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
    if "seaBed" in world:
        _verify(folder / "sea-bed.bin", world["seaBed"]["sha256"])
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


def publication_key(record, stage="m4"):
    """Shared by source verification and identity reconstruction on sparse runners."""
    try:
        key = record["server"]["stages"][stage]["manifestBlockSha256"]
    except (TypeError, KeyError) as exc:
        raise ValueError("Missing map publication digest") from exc
    if not isinstance(key, str) or not re.fullmatch("[0-9a-f]{64}", key):
        raise ValueError("Invalid map publication digest")
    return key


def committed_key(repo: Path, commit: str) -> str | None:
    """Read only the dispatched Git tree, never a staged or working copy of the record."""
    if not re.fullmatch("[0-9a-f]{40}", commit):
        raise ValueError("A full release commit is required")
    # Older clients already had publication.json but did not embed a map key.
    # They predate the map release tool and must retain their exact identity.
    marker, source = "godot-client/tools/map_release.py", f"{V2}/{RECORD}"
    paths = subprocess.check_output(
        ["git", "ls-tree", "--name-only", commit, "--", marker, source], cwd=repo, text=True).splitlines()
    if marker not in paths:
        return None
    if source not in paths:
        raise ValueError("Release commit has no map publication record")
    data = subprocess.check_output(["git", "cat-file", "blob", f"{commit}:{source}"], cwd=repo)
    return publication_key(json.loads(data))


def check(project, *, server=None, stage="m4", record=None):
    """Read source inputs before the packager retires any server-only files."""
    project = Path(project).resolve()
    base = project.parent / V2
    record = _json(record or base / RECORD)
    key = publication_key(record, stage)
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


def _check_packs(package):
    """Verify the installed files, including texture packs outside the core PCK."""
    import desktop_content as content
    from release_world_preparation import digest, regular

    regular(package, content.CORE_PCK)
    folder = package / content.PACKS_PREFIX
    if folder.is_symlink() or folder.is_junction() or (folder.exists() and not folder.is_dir()):
        raise ValueError("Invalid content pack directory")
    files = {}
    for path in folder.glob("*"):
        name = path.relative_to(package).as_posix()
        checked = regular(package, name)
        files[name] = {"size": checked.stat().st_size, "sha256": digest(checked)}
    content.read_pck_layout(package, files)


def check_installed(package, server_data, *, record=None, stage="m4"):
    """Compare two finished, unpacked builds. No working tree assets are read."""
    from prepared_content_package import ExportView
    import release_world_preparation as prepared

    package = Path(package).resolve()
    server_data = Path(server_data).resolve()
    _check_packs(package)
    view = ExportView(package)
    app = package / "app"
    identity = _json(app / "client-release.json")
    key = identity.get("map_publication_sha256")
    if (not isinstance(key, str) or not re.fullmatch("[a-f0-9]{64}", key)
            or identity != json.loads(view.read("data/client_release.json"))):
        raise ValueError("Installed client and exported game disagree on the release")
    seal = _json(server_data / "maps/served-map-release.json")
    if seal.get("schema") != "rabbitlands-served-maps-v1" or key != seal.get("publicationSha256"):
        raise ValueError("Installed builds have different map publications")
    grids = {name: item["gridSha256"] for name, item in seal["maps"].items()}
    if record is not None:
        publication = _json(record)
        expected = publication["server"]
        if expected["stages"][stage]["manifestBlockSha256"] != key or expected["vendored"] != grids:
            raise ValueError("Installed builds differ from the requested publication")
        _check_boats(publication, json.loads(view.read("data/world/boat-pennants.json")))
    registry = json.loads(view.read("data/maps/registry.json"))["maps"]
    shipped = {}
    for name, row in registry.items():
        if row.get("status") not in ("continent-v2-served", "continent-v2-interior-served"):
            continue
        path = f"{V2}/{name}/client/world.json"
        if not re.fullmatch("[a-z0-9_]+", name) or row.get("manifest") != f"res://../{path}":
            raise ValueError(f"Invalid installed map: {name}")
        world = _json(prepared.regular(package, path))
        collision = world["collision"]
        # Instanced dungeons are generated afresh on the server for each run.
        if ("servedGrid" not in collision and collision.get("authority") == "server"
                and row["status"] == "continent-v2-interior-served"):
            continue
        if row["coordinateTransform"] != world["coordinateTransform"]:
            raise ValueError(f"{name}: installed coordinate frame mismatch")
        shipped[name] = collision["servedGrid"]["sha256"]
    if not shipped or grids != shipped:
        raise ValueError("Installed server grids differ from the desktop map list")
    for name, item in seal["maps"].items():
        path = prepared.regular(server_data, f"maps/nymara/{name}.elm")
        if path.stat().st_size != item["bytes"] or item["bytes"] <= 0:
            raise ValueError(f"{name}: unexpected server map size")
        _verify(path, item["elmSha256"])
    data = json.loads(view.read(prepared.DESCRIPTOR))
    if (data.get("policy") != prepared.POLICY or data.get("schema") != prepared.SCHEMA
            or not data.get("variants") or data != _json(app / prepared.DESCRIPTOR)):
        raise ValueError("Desktop game and installed world descriptors disagree")
    for compatibility, row in data["variants"].items():
        if not prepared.HASH.fullmatch(compatibility) or row["catalog"] != compatibility + "/catalog.json":
            raise ValueError("Malformed installed world descriptor")
        path = prepared.regular(app, "prepared-world/" + row["catalog"])
        _verify(path, row["sha256"])
        catalog = prepared.validate(app, path, runtime_view=view, platform=identity["platform"])["catalog"]
        if catalog["compatibility"] != compatibility or catalog.get("map_publication_sha256") != key:
            raise ValueError("Installed geometry belongs to another map publication")
    return key


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--server", type=Path, help="also compare the server release seal and actual grids")
    parser.add_argument("--stage", default="m4")
    parser.add_argument("--record", type=Path, help="verify a staged candidate publication")
    parser.add_argument("--client-package", type=Path, help="unpacked desktop build containing app/")
    parser.add_argument("--server-data", type=Path, help="installed server data root containing maps/")
    args = parser.parse_args()
    if args.client_package is not None or args.server_data is not None:
        if args.client_package is None or args.server_data is None or args.server is not None:
            parser.error("use --client-package and --server-data together, without --server")
        verified = check_installed(args.client_package, args.server_data, record=args.record, stage=args.stage)
    else:
        verified = check(args.project, server=args.server, record=args.record, stage=args.stage)
    print("Map publication", verified)
