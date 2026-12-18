"""Tiny Python fixtures only: no Godot import, build, network or engine run."""
import hashlib
import json
from pathlib import Path
import shutil
import sys

CLIENT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(CLIENT / "tools"))
import asset_packages as P
import client_release


def put(stage, relative, content):
    path = stage / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(content)
    return path


def world_tree(stage, compatibility="a" * 64):
    prefix = f"app/prepared-world/{compatibility}"
    payload = b"first native mesh bytes"
    digest = hashlib.sha256(payload).hexdigest()
    blob = f"{prefix}/geometry/{'b' * 64}/blobs/{digest}.scn"
    entry = f"{prefix}/geometry/{'b' * 64}/entries/{'c' * 64}.json"
    catalog = f"{prefix}/catalog.json"
    put(stage, blob, payload)
    put(stage, entry, json.dumps({"blob": digest}, sort_keys=True).encode())
    put(stage, catalog, json.dumps({"entry": entry}, sort_keys=True).encode())
    put(stage, "app/RabbitLands.pck", b"code release one")
    put(stage, "app/client-release.json", b'{"commit":"one"}')
    return prefix, blob, entry, catalog


def test_nested_caches_keep_payloads_and_metadata_out_of_client_package():
    prefix = "app/prepared-world/" + "a" * 64
    catalog = P.package_id(prefix + "/catalog.json")
    assert catalog.endswith("-catalog") and catalog != "client"
    for kind, extension in (("geometry", "scn"), ("collision", "rlc"), ("paving", "res")):
        blob = P.package_id(f"{prefix}/{kind}/{'b' * 64}/blobs/{'c' * 64}.{extension}")
        entry = P.package_id(f"{prefix}/{kind}/{'b' * 64}/entries/{'d' * 64}.json")
        assert "-blobs-" in blob and "-metadata-" in entry
        assert len({catalog, blob, entry, "client"}) == 4
        assert len(blob) <= 96 and set(blob) <= set("abcdefghijklmnopqrstuvwxyz0123456789-")
    assert P.package_id(prefix + "/catalog.json") != P.package_id(prefix.replace("a" * 64, "e" * 64) + "/catalog.json")


def test_code_only_release_reuses_identical_world_package_records(tmp_path):
    first_stage, second_stage = tmp_path / "first", tmp_path / "second"
    world_tree(first_stage)
    first = P.build(first_stage, "https://example.invalid/shared", shared=True)
    shutil.copytree(first_stage, second_stage)
    put(second_stage, "app/RabbitLands.pck", b"code release two")
    put(second_stage, "app/client-release.json", b'{"commit":"two"}')
    previous = {row["id"]: row for row in first}
    reused = []
    second = P.build(second_stage, "https://example.invalid/shared", shared=True,
                     previous_packages=previous,
                     reuse_package=lambda row: reused.append(row["id"]) or True)
    world_ids = {row["id"] for row in first if row["id"].startswith("prepared-world-")}
    assert set(reused) == world_ids
    for row in second:
        if row["id"] in world_ids:
            assert row is previous[row["id"]]
            assert row["sha256"] == previous[row["id"]]["sha256"]
        else:
            # W2-UD-01: the pack and the release descriptor change, each in its own package.
            assert row["id"] in ("client", "release-descriptor")
            assert row["sha256"] != previous[row["id"]]["sha256"]
    assert {row["id"] for row in second} - world_ids == {"client", "release-descriptor"}


def test_changed_blob_updates_only_its_buckets_and_drops_obsolete_inventory(tmp_path):
    before_stage, after_stage = tmp_path / "before", tmp_path / "after"
    prefix, old_blob, entry, catalog = world_tree(before_stage)
    old_group = P.package_id(old_blob)
    # Model and physics files never share a bucket with a scene or its record,
    # even when their path hashes happen to land in the same numbered slot.
    unrelated = {}
    for kind, extension in (("geometry", "res"), ("collision", "rlc"), ("paving", "res")):
        content = f"unchanged native {kind}".encode()
        digest = hashlib.sha256(content).hexdigest()
        payload = f"{prefix}/{kind}/{'b' * 64}/blobs/{digest}.{extension}"
        put(before_stage, payload, content)
        unrelated[kind] = payload
        if kind != "geometry":
            record = f"{prefix}/{kind}/{'b' * 64}/entries/{'d' * 64}.json"
            put(before_stage, record, json.dumps({"blob": digest}).encode())
            unrelated[kind + "_record"] = record
    survivor = unrelated["collision"]
    assert "-model-blobs-" in P.package_id(unrelated["geometry"])
    for kind in ("paving", "collision"):
        assert "-physics-blobs-" in P.package_id(unrelated[kind])
        assert "-physics-metadata-" in P.package_id(unrelated[kind + "_record"])
    base = "https://example.invalid/shared"
    before = {row["id"]: row for row in P.build(before_stage, base, shared=True)}
    shutil.copytree(before_stage, after_stage)
    (after_stage / old_blob).unlink()
    changed = b"changed native mesh bytes"
    digest = hashlib.sha256(changed).hexdigest()
    new_blob = f"{prefix}/geometry/{'b' * 64}/blobs/{digest}.scn"
    put(after_stage, new_blob, changed)
    put(after_stage, entry, json.dumps({"blob": digest}, sort_keys=True).encode())
    put(after_stage, catalog, json.dumps({"entry": entry, "updated": digest}, sort_keys=True).encode())
    after = {row["id"]: row for row in P.build(after_stage, base, shared=True, workers=2,
                                               previous_packages=before, reuse_package=lambda row: True)}
    allowed = {old_group, P.package_id(new_blob), P.package_id(entry), P.package_id(catalog)}
    changed_groups = {name for name in before.keys() | after.keys()
                      if before.get(name, {}).get("sha256") != after.get(name, {}).get("sha256")}
    assert changed_groups <= allowed
    for path in unrelated.values():
        group = P.package_id(path)
        assert group not in allowed and after[group] is before[group]
    files = {item["path"]: item for row in after.values() for item in row["files"]}
    assert old_blob not in files and files[new_blob]["sha256"] == digest
    # The existing updater's matches() hashes each listed path. Its signed
    # inventory continues to distinguish corruption at the unchanged path.
    put(after_stage, survivor, b"corrupt local bytes")
    assert client_release.digest(after_stage / survivor) != files[survivor]["sha256"]


def test_large_content_addressed_scenes_are_isolated_from_chunk_replacements(tmp_path):
    stage = tmp_path / "stage"
    prefix, small, *_ = world_tree(stage)
    data = hashlib.shake_256(b"large scene").digest(P.LARGE_SCENE_BYTES)
    large = f"{prefix}/geometry/{'b' * 64}/blobs/{hashlib.sha256(data).hexdigest()}.scn"
    path = put(stage, large, data)
    name = P.file_package_id(path, large)
    assert name == P.package_id(large, size=len(data)) and "-large-scenes-" in name
    assert "-blobs-" in P.package_id(large, size=len(data) - 1)
    assert "-blobs-" in P.package_id(large.replace(".scn", ".res"), size=len(data))
    assert "-blobs-" in P.package_id(large.replace("geometry", "paving"), size=len(data))
    previous = {row["id"]: row for row in P.build(stage, "https://example.invalid/shared", shared=True)}
    assert [item["path"] for item in previous[name]["files"]] == [large]
    (stage / small).unlink()
    reused = []
    after = P.build(stage, "https://example.invalid/shared", shared=True, workers=2,
                    previous_packages=previous, reuse_package=lambda row: reused.append(row["id"]) or True)
    assert name in reused and previous[name] in after


def test_shared_models_and_world_records_stay_out_of_unrelated_updates(tmp_path):
    stage = tmp_path / "stage"
    models = "eloria-assets/maps/_shared/meshes/"
    first = models + "a" * 64 + ".glb"
    candidates = (models + hashlib.sha256(str(i).encode()).hexdigest() + ".glb" for i in range(100))
    second = next(path for path in candidates if P.package_id(path) != P.package_id(first))
    index = models + "index.json"
    description = "app/data/maps/prepared-world.json"
    records = "app/data/maps/registry.json"
    lighting = "app/data/world/light.bin"
    for name in (first, index, description, records, lighting, "app/data/actors/faces.json",
                 "eloria-assets/maps/_shared/images/shared.png"):
        put(stage, name, name.encode())
    assert P.package_id(first).startswith("shared-models-")
    assert P.package_id(index).startswith("map--shared-metadata-")
    assert P.package_id(records).startswith("world-records-")
    assert P.package_id(lighting).startswith("world-records-")
    previous = {p["id"]: p for p in P.build(stage, "https://example.invalid", shared=True)}
    for path in (second, description, index):
        put(stage, path, b"new data")
    current = P.build(stage, "https://example.invalid", shared=True, previous_packages=previous,
                      reuse_package=lambda row: True, workers=2)
    assert {p["id"] for p in current if p != previous.get(p["id"])} == {
        P.package_id(second), P.package_id(index), "world-descriptor"}


def test_chunk_patch_leaves_shared_images_and_other_world_assets_alone(tmp_path):
    stage = tmp_path / "stage"
    maps = "eloria-assets/maps/continent-v2/"
    chunk = maps + "boarsend/client/chunks/00_01/"
    assets = maps + "_continent_v2/shared-assets/"
    files = [chunk + name for name in ("world.glb", "collision.bin", "coverage-mip8.png", "triangle-ids.bin.zst")]
    unrelated = [assets + "terrain.jpg", assets + "vram/terrain.evt", chunk + "map.json",
                 maps + "landfall_insides/client/world.glb", "app/assets/world/underground/mine.glb"]
    heraldry = "app/assets/world/heraldry/emblems.svg"
    for path in files + unrelated + [heraldry]:
        put(stage, path, path.encode())
    group = P.package_id(files[0])
    assert all(P.package_id(path) == group for path in files)
    assert len({P.package_id(path) for path in unrelated + [heraldry, files[0]]}) == len(unrelated) + 2
    assert "-textures-" in P.package_id(unrelated[1])
    assert "-metadata-" in P.package_id(unrelated[2])
    previous = {p["id"]: p for p in P.build(stage, "https://example.invalid", shared=True)}
    for path in files + [heraldry]:
        put(stage, path, b"changed")
    current = P.build(stage, "https://example.invalid", shared=True, previous_packages=previous,
                      reuse_package=lambda row: True, workers=2)
    assert {p["id"] for p in current if p != previous.get(p["id"])} == {group, P.package_id(heraldry)}


def test_package_count_and_streamed_part_bounds_stay_bounded(tmp_path, monkeypatch):
    groups = set()
    for compatibility in ("a" * 64, "b" * 64):
        prefix = f"app/prepared-world/{compatibility}"
        groups.add(P.package_id(prefix + "/catalog.json"))
        for index in range(2048):
            digest = hashlib.sha256(str(index).encode()).hexdigest()
            for kind, extension in (("geometry", "scn"), ("collision", "rlc"), ("paving", "res")):
                groups.add(P.package_id(f"{prefix}/{kind}/policy/blobs/{digest}.{extension}"))
                groups.add(P.package_id(f"{prefix}/{kind}/policy/entries/{digest}.json"))
            groups.add(P.package_id(f"{prefix}/geometry/policy/blobs/{digest}.scn", size=P.LARGE_SCENE_BYTES))
    assert len(groups) <= 2 * (1 + 8 + 128 + P.LARGE_SCENE_BUCKETS) < 850
    monkeypatch.setattr(client_release, "PART_BYTES", 1024)
    stage = tmp_path / "small"
    put(stage, "app/prepared-world/compat/geometry/policy/blobs/mesh.scn",
        hashlib.shake_256(b"incompressible small fixture").digest(4096))
    packages = P.build(stage, "https://example.invalid/parts")
    assert len(packages) == 1 and len(packages[0]["parts"]) > 1
    assert all(part["size"] <= 1024 for part in packages[0]["parts"])
