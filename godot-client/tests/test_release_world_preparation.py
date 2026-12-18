"""Tiny storage/provenance fixtures; no Godot, cook, export or game assets."""
import copy
import hashlib
import json
from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import release_world_preparation as world


def put(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(value)
    return path


@pytest.fixture
def generation(tmp_path):
    project = tmp_path / "repo/godot-client"
    put(project / "project.godot", b"config_version=5\n")
    world.write_json(project / world.geometry.SCOPE, {"schema": 1, "maps": ["fixture"]})
    world.write_json(project / world.geometry.REGISTRY, {"maps": {"fixture": {}}})
    source = "eloria-assets/maps/fixture/chunks/00_00/world.json"
    raw = put(project.parent / source, b'{"asset":{"id":"fixture__chunk_00_00"}}')
    plan = {"targets": [{"kind": "world", "source": "res://../" + source,
                         "id": "fixture__chunk_00_00"}], "producer_sha256": "d" * 64}
    key = "world|" + source
    user = tmp_path / "user"
    policies = dict(zip(world.NAMESPACES, ("a" * 64, "b" * 64, "c" * 64)))
    compatibility = world.data_digest([world.POLICY, *policies.values(), "Windows"])
    geometry_root = f"res://prepared-world/{compatibility}/geometry/{policies['geometry']}"
    inputs = [{"path": source, "sha256": world.digest(raw)}]
    native = {}
    for kind, suffix in (("geometry", "scn"), ("collision", "rlc"), ("paving", "res")):
        data = (kind + " opaque native bytes").encode()
        sha = hashlib.sha256(data).hexdigest()
        if kind == "geometry":
            uri = geometry_root + f"/blobs/{sha}.{suffix}"
            put(project / uri[6:], data)
        else:
            path = f"{world.NAMESPACES[kind]}/{policies[kind]}/blobs/{sha}.{suffix}"
            put(user / path, data)
            uri = "user://" + path
        native[kind] = (uri, sha, data)
    for kind, policy in policies.items():
        entry = {"schema": 4 if kind == "geometry" else 1, "policy": policy,
                 "source": source, "source_digest": "e" * 64, "inputs": inputs}
        path, sha, _ = native[kind]
        if kind == "geometry":
            entry.update(kind="world", primary=path, payloads={path: sha}, shared_meshes={}, bindings={})
        elif kind == "collision":
            entry.update(blob=path, sha256=sha)
        else:
            entry.update(meshes={"Ground": {"blob": path, "sha256": sha}})
        identity = world.data_digest(["world", source] if kind == "geometry" else source)
        root = project / geometry_root[6:] if kind == "geometry" else user / world.NAMESPACES[kind] / policy
        world.write_json(root / "entries" / (identity + ".json"), entry)
    meta = {"scope_complete": True, "platform": "Windows", "renderer": "forward_plus",
            "engine": {"hash": "engine", "string": "4.7.2.stable"}, "geometry_schema": 4,
            "engine_executable_sha256": "f" * 64,
            "geometry_root": geometry_root,
            "user_data_path": str(user), "scope_sha256": world.digest(project / world.geometry.SCOPE),
            "registry_sha256": world.digest(project / world.geometry.REGISTRY),
            "target_keys": [key], "collision_target_keys": [key], "paving_target_keys": [key],
            **{kind + "_policy": policy for kind, policy in policies.items()}}
    return project, plan, {"ok": True, "release_metadata": meta}, native, raw


def test_duplicate_plan_targets_cannot_hide_a_missing_entry(generation, tmp_path):
    project, plan, report, *_ = generation
    target = tmp_path / "frozen"
    world.collect(project, plan, report, target)
    plan["targets"] += [plan["targets"][0]]
    with pytest.raises(ValueError, match="full scope"):
        world.validate(project, target / "catalog.json", plan=plan)


def test_installed_map_checks_require_the_exact_content_packs(tmp_path):
    import map_release
    import pck_split as pck

    root = tmp_path / "app"
    (root / "packs").mkdir(parents=True)
    core = root / "RabbitLands.pck"
    entry = pck.IMPORTED + "road-paint.ctex"
    name, feature = pck.classify(entry)
    texture = root / "packs" / (name + ".pck")
    pck.write_pack(texture, {entry: pck.Source(data=b"road")}, fmt=4, version=(4, 7, 2))
    row = {"file": texture.relative_to(root).as_posix(), "feature": feature,
           "sha256": world.digest(texture), "entries": 1, "bytes": texture.stat().st_size}
    pck.write_pack(core, {pck.MANIFEST: pck.Source(data=pck.manifest_bytes([row]))},
                   fmt=4, version=(4, 7, 2))
    map_release._check_packs(tmp_path)
    data = texture.read_bytes()
    texture.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
    with pytest.raises(ValueError, match="SHA-256"):
        map_release._check_packs(tmp_path)
    texture.unlink()
    with pytest.raises(ValueError, match="not shipped"):
        map_release._check_packs(tmp_path)
    texture.write_bytes(data)
    (root / "packs/unlisted.pck").write_bytes(data)
    with pytest.raises(ValueError, match="does not declare"):
        map_release._check_packs(tmp_path)


def test_compare_installed_builds_with_the_source_tree_absent(generation, tmp_path):
    import map_release
    import pck_split as pck

    project, plan, report, native, source = generation
    base, server = tmp_path / "installed", tmp_path / "server"
    key = "9" * 64
    plan.update(map_publication_sha256=key, runtime_inputs=[])
    app = base / "app"
    region = f"{map_release.V2}/shore/client/world.json"
    registry = project / world.geometry.REGISTRY
    frame = {"serverCells": [12, 12]}
    world.write_json(registry, {"maps": {"shore": {"status": "continent-v2-served",
        "manifest": "res://../" + region, "coordinateTransform": frame}}})
    meta = report["release_metadata"]
    meta["registry_sha256"] = world.digest(registry)
    name = world.data_digest([world.POLICY, *(meta[k + "_policy"] for k in world.NAMESPACES), "Windows"])
    cooked = app / "prepared-world" / name
    world.collect(project, plan, report, cooked)
    put(base / source.relative_to(project.parent), source.read_bytes())
    staged = app / world.DESCRIPTOR
    world.write_json(staged, {"schema": world.SCHEMA, "policy": world.POLICY, "variants": {
        name: {"catalog": name + "/catalog.json", "sha256": world.digest(cooked / "catalog.json")}}})
    metadata = app / "client-release.json"
    world.write_json(metadata, {"platform": "windows", "map_publication_sha256": key})
    flags = project / "data/world/boat-pennants.json"
    world.write_json(flags, {"shore": {"9": {"tile": [2, 1], "region": "harbor"}}})
    pck.write_pack(app / "RabbitLands.pck", {n: pck.Source(data=p.read_bytes()) for n, p in [
        ("data/world/boat-pennants.json", flags),
        (world.geometry.SCOPE, project / world.geometry.SCOPE), (world.geometry.REGISTRY, registry),
        (world.DESCRIPTOR, staged), ("data/client_release.json", metadata)]}, fmt=4, version=(4, 7, 2))
    project.parent.rename(tmp_path / "unavailable")
    grid = "a" * 64
    world.write_json(base / region, {"coordinateTransform": frame, "collision": {"servedGrid": {"sha256": grid}}})
    elm = put(server / "maps/nymara/shore.elm", b"shore")
    seal = server / "maps/served-map-release.json"
    signed_off = {"schema": "rabbitlands-served-maps-v1", "publicationSha256": key,
                  "maps": {"shore": {"gridSha256": grid, "bytes": 5, "elmSha256": world.digest(elm)}}}
    world.write_json(seal, signed_off)
    assert map_release.check_installed(base, server) == key
    record = tmp_path / "requested.json"
    row = {"map": "shore", "object": 9, "trigger": [2, 1], "destination": "harbor"}
    publication = {"boats": [row], "server": {"vendored": {"shore": grid},
                   "stages": {"m4": {"manifestBlockSha256": key}}}}
    world.write_json(record, publication)
    assert map_release.check_installed(base, server, record=record) == key
    for routes in ([row, row], [dict(row, trigger=[1, 2])], [dict(row, destination="river")]):
        world.write_json(record, dict(publication, boats=routes))
        with pytest.raises(ValueError, match="Boat pennants"):
            map_release.check_installed(base, server, record=record)
    world.write_json(seal, dict(signed_off, publicationSha256="1" * 64))
    with pytest.raises(ValueError, match="different map"):
        map_release.check_installed(base, server)
    world.write_json(seal, signed_off)
    elm.write_bytes(b"wrong")
    with pytest.raises(ValueError, match="differs from publication"):
        map_release.check_installed(base, server)
    elm.write_bytes(b"shore")
    (cooked / "catalog.json").write_bytes(b"broken")
    with pytest.raises(ValueError, match="differs from publication"):
        map_release.check_installed(base, server)


def test_post_load_files_and_map_pair_are_locked_to_the_export(generation, tmp_path):
    project, plan, report, *_ = generation
    flags = put(project / "data/world/boats.json", b"[]")
    plan.update(runtime_inputs=[{"path": "res://data/world/boats.json", "sha256": world.digest(flags)}],
                source_closure_sha256="a" * 64, map_publication_sha256="b" * 64)
    catalog = tmp_path / "generation/catalog.json"
    world.collect(project, plan, report, catalog.parent)
    world.validate(project, catalog, plan=plan)
    for field in ("runtime_inputs", "map_publication_sha256", "source_closure_sha256"):
        stale = {**plan, field: [] if field == "runtime_inputs" else "c" * 64}
        with pytest.raises(ValueError, match=field):
            world.validate(project, catalog, plan=stale)

    class BrokenExport:
        def runtime_hash(self, name):
            if name == "godot-client/data/world/boats.json":
                return "0" * 64
            return world.digest(project.parent / name)

    with pytest.raises(ValueError, match="boats.json"):
        world.validate(project, catalog, plan=plan, runtime_view=BrokenExport())
    flags.write_bytes(b"changed")
    with pytest.raises(ValueError, match="boats.json"):
        world.validate(project, catalog, plan=plan)


def test_collect_checks_each_shared_blob_once_and_every_reference(generation, tmp_path, monkeypatch):
    project, plan, report, native, _ = generation
    user = Path(report["release_metadata"]["user_data_path"])
    path = next((user / world.NAMESPACES["paving"]).glob("*/entries/*.json"))
    entry = json.loads(path.read_bytes())
    entry["meshes"]["Other"] = dict(entry["meshes"]["Ground"])
    world.write_json(path, entry)
    reads = []
    regular = world.regular

    def track(root, relative):
        if relative.endswith(".res"):
            reads.append(relative)
        return regular(root, relative)

    monkeypatch.setattr(world, "regular", track)
    output = tmp_path / "shared"
    world.collect(project, plan, report, output)
    assert reads == [native["paving"][0].removeprefix("user://")]
    assert json.loads(path.read_bytes()) == entry
    assert world.validate(project, output / "catalog.json", plan=plan)["files"] == 6
    entry["meshes"]["Other"]["sha256"] = "f" * 64
    world.write_json(path, entry)
    with pytest.raises(ValueError, match="content-addressed"):
        world.collect(project, plan, report, tmp_path / "bad-reference")


@pytest.mark.parametrize("fail", [False, True])
def test_collect_overlaps_distinct_blobs_and_waits_before_publishing(generation, tmp_path, monkeypatch, fail):
    from threading import Barrier
    project, plan, report, *_ = generation
    output = tmp_path / "collected"
    arrived = Barrier(3, timeout=10)
    done = []
    original = world._copy

    def copy_blob(source, target, **kwargs):
        assert target.parent.name == "blobs" and not (output / "catalog.json").exists()
        arrived.wait()
        if fail and target.suffix == ".rlc":
            raise OSError("fixture blob copy failed")
        original(source, target, **kwargs)
        done.append(target.suffix)

    monkeypatch.setattr(world, "_copy", copy_blob)
    if fail:
        with pytest.raises(OSError, match="blob copy failed"):
            world.collect(project, plan, report, output)
        assert sorted(done) == [".res", ".scn"] and not (output / "catalog.json").exists()
    else:
        catalog = world.collect(project, plan, report, output)
        assert sorted(done) == [".res", ".rlc", ".scn"]
        assert world.validate(project, output / "catalog.json", plan=plan)["catalog"] == catalog


def test_entry_write_failure_leaves_no_catalog(generation, tmp_path, monkeypatch):
    project, plan, report, *_ = generation
    output = tmp_path / "failed"
    real = world.write_json

    def fail(path, value):
        if Path(path).is_relative_to(output / "collision"):
            raise OSError("fixture metadata write failed")
        real(path, value)

    monkeypatch.setattr(world, "write_json", fail)
    with pytest.raises(OSError, match="metadata write failed"):
        world.collect(project, plan, report, output)
    assert not (output / "catalog.json").exists()


def test_failed_cache_retention_preserves_the_last_complete_generation(generation, tmp_path, monkeypatch):
    project, plan, report, *_ = generation
    catalog = world.collect(project, plan, report, tmp_path / "generation")
    user = tmp_path / "profile"
    marker = put(user / "native/old", b"preserve")
    copy = world._copy

    def fail(source, target, **kwargs):
        if target.parent.name == "blobs":
            raise OSError("fixture native copy failed")
        copy(source, target, **kwargs)

    monkeypatch.setattr(world, "_copy", fail)
    with pytest.raises(OSError, match="native copy failed"):
        world.retain_native(project, user, catalog)
    assert marker.read_bytes() == b"preserve"
    assert (user / "native.pending").is_dir()
    assert not (user / "native.previous").exists()


def test_collect_rejects_duplicate_entry_writes(generation, tmp_path):
    project, plan, report, *_ = generation
    plan["targets"] *= 2
    for field in ("target_keys", "collision_target_keys"):
        report["release_metadata"][field] *= 2
    with pytest.raises(ValueError, match="Duplicate world cook target"):
        world.collect(project, plan, report, tmp_path / "duplicate")


def test_repeat_preparation_requires_a_complete_byte_identical_generation(generation, tmp_path, monkeypatch):
    import prepared_content_package
    import release_graphics_preflight
    import release_software_graphics
    import shutil

    project, plan, report, _, source = generation
    seed = tmp_path / "seed"
    (project / "prepared-world").rename(seed)
    editor = put(tmp_path / "godot", b"engine")
    profile = tmp_path / "cache"
    meta = report["release_metadata"]
    meta["engine_executable_sha256"] = world.digest(editor)
    calls, preflights, checks = [], [], []

    class View:
        entries = {}

        def __init__(self, stage):
            self.stage = stage

        def runtime_hash(self, name):
            checks.append((self.stage.name, name))
            return world.digest(project.parent / name)

    def cook(*args, user_root, **kwargs):
        calls.append(user_root)
        data = user_root / "Godot/app_userdata/test"
        if not data.exists():
            shutil.copytree(tmp_path / "user", data)
        meta["user_data_path"] = str(data)
        shutil.copytree(seed, project / "prepared-world", dirs_exist_ok=True)
        path = user_root / "last-report.json"
        world.write_json(path, report)
        return {"prepared": 1, "reused": 0, "report": str(path)}

    def build(name, *, reuse=True):
        world.reset_build(project)
        stage = tmp_path / "stages" / name
        result = world.prepare(project, stage, editor, platform="windows", plan=plan,
                               cache_root=profile, work_root=tmp_path / "logs" / name, reuse_completed=reuse)
        assert not (project / ".prepared-cook-project.json").exists()
        assert not (calls[-1] / ".release-preparation.lock").exists()
        return result

    monkeypatch.setattr(prepared_content_package, "ExportView", View)
    monkeypatch.setattr(release_software_graphics, "prepare_world_graphics", lambda *a, **k: None)
    monkeypatch.setattr(release_graphics_preflight, "run_preflight", lambda *a: preflights.append(1))
    monkeypatch.setattr(world.geometry, "build", cook)
    first = build("first")
    assert first["prepared"] == 1 and not first["verified_cache_hit"]
    marker = calls[-1] / "complete-world.json"
    receipt = json.loads(marker.read_bytes())
    assert receipt["user_directory"] == "Godot/app_userdata/test"
    assert "user_data_path" not in receipt["metadata"]
    repeat = build("repeat")
    assert repeat["verified_cache_hit"] and len(calls) == 1 and len(preflights) == 2
    assert repeat["prepared"] == 0 and repeat["reused"] == 1
    assert repeat["catalog_sha256"] == first["catalog_sha256"]
    assert Path(repeat["path"]).read_bytes() == Path(first["path"]).read_bytes()
    assert checks.count(("repeat", source.relative_to(project.parent).as_posix())) == 2

    # A receipt is only a hint. A missing item, new import, corrupt record
    # or unverified profile must take the normal path, even for the same plan.
    saved = json.loads(marker.read_bytes())
    world.write_json(marker, {**saved, "user_directory": "../outside"})
    assert not build("outside")["verified_cache_hit"]
    assert not (profile / "windows/outside").exists()
    marker.write_text("{")
    assert not build("broken")["verified_cache_hit"]
    world.write_json(marker, {**saved, "catalog_sha256": "0" * 64})
    assert not build("wrong-hash")["verified_cache_hit"]
    next((calls[-1] / "native").rglob("*.scn")).unlink()
    assert not build("partial")["verified_cache_hit"]
    assert build("recovered")["verified_cache_hit"]
    (project / "project.godot").write_bytes(b"config_version=5\n; new setting\n")
    assert not build("settings")["verified_cache_hit"]
    plan["map_publication_sha256"] = "8" * 64
    assert not build("map")["verified_cache_hit"]
    assert build("map-repeat")["verified_cache_hit"]
    assert "verified_cache_hit" not in build("ordinary", reuse=False)
    assert len(calls) == 8
    next((calls[-1] / "native").glob("*/geometry/*/entries/*.json")).unlink()
    with monkeypatch.context() as patch:
        patch.setattr(world, "_reuse_completed", lambda *a: pytest.fail("missing native entry is already known"))
        assert not build("missing-entry")["verified_cache_hit"]
    assert build("restored-entry")["verified_cache_hit"]
    source.write_bytes(b"changed behind the plan")
    with pytest.raises(ValueError, match="source changed"):
        build("stale")
    assert len(calls) == 10 and not (tmp_path / "stages/stale").exists()
    assert not (calls[-1] / ".release-preparation.lock").exists()


@pytest.mark.parametrize("fault", ["", "recooked", "collision", "paving", "incomplete", "scope"])
def test_seeded_build_requires_complete_independent_engine_check(generation, tmp_path, monkeypatch, fault):
    from types import SimpleNamespace
    import prepared_content_package
    import release_graphics_preflight
    import release_software_graphics
    import release_world_parallel
    import shutil

    project, plan, report, _, _ = generation
    cache = tmp_path / "cache"
    editor = put(tmp_path / "godot", b"engine")
    (project / "prepared-world").rename(tmp_path / "private-seed")
    stage = tmp_path / "stage"
    work = tmp_path / "work"
    events = []

    def seed(root, users, output, executable, captured, run, engine_sha):
        assert (root, output, executable, captured) == (project, work, editor, plan)
        events.append("seed")
        shutil.copytree(tmp_path / "private-seed", project / "prepared-world", dirs_exist_ok=True)
        user = users / "Godot/app_userdata/Eloria"
        shutil.copytree(tmp_path / "user", user)
        report["release_metadata"].update(user_data_path=str(user), engine_executable_sha256=engine_sha)
        return [{"prepared": len(plan["targets"])}]

    def recheck(tree, executable, *, user_root, plan_path, **kwargs):
        assert events == ["seed"] and (tree, executable) == (project, editor)
        assert kwargs["resume"] and kwargs["release_preparation"] and world.geometry.read_json(plan_path) == plan
        events.append("check")
        report.update(prepared=int(fault == "recooked"), reused=int(fault != "incomplete"),
                      collisions_prepared=int(fault == "collision"), paving_prepared=int(fault == "paving"))
        report["release_metadata"]["scope_complete"] = fault != "scope"
        path = user_root / "report.json"
        world.write_json(path, report)
        return {"prepared": report["prepared"], "reused": report["reused"], "report": str(path)}

    overlay = {"exported_texture_sha256": "6" * 64, "hidden_unshipped_sources": []}
    view = SimpleNamespace(runtime_hash=lambda name: world.digest(project.parent / name))
    monkeypatch.setattr(prepared_content_package, "ExportView", lambda root: view)
    monkeypatch.setattr(world, "runtime_import_overlay", lambda *args: overlay)
    monkeypatch.setattr(release_software_graphics, "prepare_world_graphics", lambda *a, **k: None)
    monkeypatch.setattr(release_graphics_preflight, "run_preflight", lambda *a: None)
    monkeypatch.setattr(release_world_parallel, "warm_cache", seed)
    monkeypatch.setattr(world.geometry, "build", recheck)

    def build():
        return world.prepare(project, stage, editor, platform="windows", plan=plan, cache_root=cache,
                             work_root=work, parallel=True, reuse_completed=True)

    if fault:
        with pytest.raises(ValueError, match="exact production scope|Full world check"):
            build()
        assert not list(cache.rglob("complete-world.json")) and not stage.exists()
    else:
        receipt = build()
        assert receipt["prepared"] == 1 and receipt["reused"] == 0 and not receipt["verified_cache_hit"]
        assert receipt["parallel_preparation"] == {"seeds": [{"prepared": 1}], "verified": 1}
        assert len(list(cache.rglob("complete-world.json"))) == 1
    assert events == ["seed", "check"]
    assert not (project / ".prepared-cook-project.json").exists()
    assert not list(cache.rglob(".release-preparation.lock"))


def test_complete_world_key_binds_runtime_and_ignores_only_checkout_locations(generation):
    project, plan, *_ = generation
    inputs = {"hidden_unshipped_sources": ["asset.png"], "exported_texture_sha256": "1" * 64}
    first = world._reuse_key(project, plan, "engine", inputs)
    assert first == world._reuse_key(project, dict(plan, project="elsewhere", scope="elsewhere/scope"), "engine", inputs)
    assert first != world._reuse_key(project, plan, "other", inputs)
    assert first != world._reuse_key(project, plan, "engine", dict(inputs, hidden_unshipped_sources=[]))
    assert first != world._reuse_key(project, plan, "engine", dict(inputs, exported_texture_sha256="2" * 64))
    assert first != world._reuse_key(project, dict(plan, source_closure_sha256="1" * 64), "engine", inputs)
    (project / world.geometry.REGISTRY).write_bytes(b"{}")
    assert first != world._reuse_key(project, plan, "engine", inputs)


def test_complete_generation_is_portable_and_native_bytes_unchanged(generation, tmp_path):
    project, plan, report, native, _ = generation
    output = tmp_path / "generation"
    catalog = world.collect(project, plan, report, output)
    checked = world.validate(project, output / "catalog.json", plan=plan, platform="windows")
    assert checked["files"] == 6
    assert catalog["target_keys"] == ["world|eloria-assets/maps/fixture/chunks/00_00/world.json"]
    for kind, (_, sha, original) in native.items():
        path = next(path for path in catalog["files"] if path.startswith(kind + "/") and "/blobs/" in path)
        assert (output / path).read_bytes() == original
        assert world.digest(output / path) == sha
    for path in output.rglob("*.json"):
        assert "user://" not in path.read_text()
        assert str(tmp_path) not in path.read_text()
    # Repeating a cook receipt with another private profile path does not
    # change any shipped metadata or native payload bytes.
    another = tmp_path / "other-output"
    world.collect(project, plan, report, another)
    assert (output / "catalog.json").read_bytes() == (another / "catalog.json").read_bytes()


@pytest.mark.parametrize("padding", [1, 1 << 20])
def test_validate_hashes_the_exact_metadata_it_parses(generation, tmp_path, monkeypatch, padding):
    project, plan, report, *_ = generation
    output = tmp_path / "generation"
    catalog = world.collect(project, plan, report, output)
    relative = catalog["targets"][catalog["target_keys"][0]]["geometry"]
    path = output / relative
    data = b"\xef\xbb\xbf" + path.read_bytes() + b" " * padding
    path.write_bytes(data)
    row = catalog["files"][relative]
    row.update(bytes=len(data), sha256=world.digest(path))
    world.write_json(output / "catalog.json", catalog)
    opened, original = [], Path.open

    def count_opens(self, *args, **kwargs):
        if self == path:
            opened.append(self)
        return original(self, *args, **kwargs)

    monkeypatch.setattr(Path, "open", count_opens)
    checked = world.validate(project, output / "catalog.json", plan=plan)
    assert opened == [path]
    assert checked["bytes"] == sum(f.stat().st_size for f in output.rglob("*") if f.is_file())
    assert checked["files"] == 6 and checked["source_inputs"] == 1
    # Another valid JSON encoding of the same length still needs its own digest.
    path.write_bytes(data[:-1] + b"\n")
    with pytest.raises(ValueError, match="changed"):
        world.validate(project, output / "catalog.json", plan=plan)


@pytest.mark.parametrize("bad", [b"[]", b"{", b"\xff"])
def test_validate_rejects_malformed_entries_even_with_matching_hash(generation, tmp_path, bad):
    project, plan, report, *_ = generation
    output = tmp_path / "generation"
    catalog = world.collect(project, plan, report, output)
    relative = catalog["targets"][catalog["target_keys"][0]]["collision"]
    path = output / relative
    path.write_bytes(bad)
    catalog["files"][relative].update(bytes=len(bad), sha256=world.digest(path))
    world.write_json(output / "catalog.json", catalog)
    with pytest.raises(ValueError, match="JSON"):
        world.validate(project, output / "catalog.json", plan=plan)


@pytest.mark.parametrize("failure", ["coverage", "source", "blob"])
def test_incomplete_or_changed_generations_fail_closed(generation, tmp_path, failure):
    project, plan, report, native, source = generation
    output = tmp_path / "bad"
    if failure == "coverage":
        report = copy.deepcopy(report)
        report["release_metadata"]["collision_target_keys"] = []
        with pytest.raises(ValueError, match="coverage"):
            world.collect(project, plan, report, output)
        return
    world.collect(project, plan, report, output)
    if failure == "source":
        source.write_bytes(b"changed source")
    else:
        blob = next(output.rglob("*.scn"))
        blob.write_bytes(b"changed native bytes")
    with pytest.raises(ValueError, match="changed"):
        world.validate(project, output / "catalog.json", plan=plan, platform="windows")


def test_plan_and_runtime_sources_share_canonical_keys():
    assert world.runtime_name("res://../eloria-assets/maps/a/world.json") == "eloria-assets/maps/a/world.json"
    assert world.runtime_name("res://assets/world/tree.glb") == "godot-client/assets/world/tree.glb"
    assert world.target_key({"kind": "asset", "source": "res://assets/world/tree.glb"}) == "asset|godot-client/assets/world/tree.glb"
    for source in ("res://../../private", "godot-client/../eloria-assets/a", "eloria-assets/%2e%2e/a"):
        with pytest.raises(ValueError):
            world.runtime_name(source)


def test_actual_import_overlay_hides_only_unshipped_raw_sources(tmp_path, monkeypatch):
    import prepared_content_package
    from release_prepared_content import _Overlay
    project, stage = tmp_path / "repo/godot-client", tmp_path / "stage"
    remap = "assets/world/biome/ground.png.import"
    image = remap.removesuffix(".import")
    product = ".godot/imported/ground.ctex"
    original = b"original editor remap"
    exported = b'path="res://.godot/imported/ground.ctex"\x00'
    put(project / remap, original)
    put(project / image, b"source pixels")
    put(project / product, b"native texture")
    payloads = {remap: exported, product: b"native texture"}

    class View:
        def __init__(self, _stage): self.entries = payloads
        def read(self, name, maximum=1 << 20): return payloads[name]
        def runtime_hash(self, name): return hashlib.sha256(payloads[name.removeprefix("godot-client/")]).hexdigest()

    monkeypatch.setattr(prepared_content_package, "ExportView", View)
    overlay = _Overlay(project.parent, tmp_path / "backups", None)
    try:
        result = world.runtime_import_overlay(project, stage, overlay)
        assert result["hidden_unshipped_sources"] == [image]
        assert not (project / image).exists()
        assert (project / remap).read_bytes() == exported
    finally:
        overlay.restore()
    assert (project / image).read_bytes() == b"source pixels"
    assert (project / remap).read_bytes() == original


def test_overlay_reserves_backups_in_batches_not_one_budget_walk_per_file(tmp_path, monkeypatch):
    # A runner's budget check walks every accounted root. The world cook's overlay backs up about
    # 2,000 imports one at a time; one check each took about 1.5 h in a local replay of the ci leg.
    import release_prepared_content as content
    root = tmp_path / "repo"
    small = [put(root / f"godot-client/assets/world/t{index}.png.import", b"remap" * 20) for index in range(50)]
    large = put(root / "godot-client/assets/world/large.png", b"x" * 3000)
    checks = []

    def budget(phase, additional=0):
        checks.append((phase, additional))

    monkeypatch.setattr(content, "BACKUP_BATCH_BYTES", 1000, raising=False)
    overlay = content._Overlay(root, tmp_path / "backups", budget)
    for path in small:
        overlay.remember(path)
        path.write_bytes(b"changed")
    overlay.isolate(large)
    total = sum(len(b"remap" * 20) for _ in small)
    # 50 x 100 bytes in batches of 1000: five checks, each reserving a whole batch before its copies.
    assert checks[:5] == [("prepared: backup selected input", 1000)] * 5
    # A file larger than a batch reserves its own size; its isolated copy reserves again.
    assert checks[5:] == [("prepared: backup selected input", 3000), ("prepared: isolate selected import", 3000)]
    assert sum(additional for _, additional in checks[:5]) >= total
    overlay.restore()
    assert all(path.read_bytes() == b"remap" * 20 for path in small)
    assert large.read_bytes() == b"x" * 3000

    def refuse(phase, additional=0):
        raise ValueError("Runner disk budget exceeded during " + phase)

    refused = content._Overlay(root, tmp_path / "refused", refuse)
    with pytest.raises(ValueError, match="budget exceeded"):
        refused.remember(small[0])
    assert not any((tmp_path / "refused").iterdir())  # nothing copied past a refused reservation


def test_cache_pruning_preserves_unknown_profiles(tmp_path):
    platform = tmp_path / "windows"
    current, old, unknown = (platform / (letter * 64) for letter in "abc")
    for path in (current, old, unknown): path.mkdir(parents=True)
    world.write_json(old / "world-cache-owner.json", {"schema": 1, "policy": world.POLICY,
        "platform": "windows", "namespace": old.name})
    assert world.prune_cache_namespaces(current) == [old.name]
    assert current.is_dir() and unknown.is_dir() and not old.exists()


def test_reused_build_reset_requires_ownership_and_exact_descriptor(tmp_path):
    project = tmp_path / "godot-client"
    put(project / "prepared-world/blob.res", b"owned native")
    with pytest.raises(ValueError, match="Unowned"):
        world.reset_build(project)
    owner = world._claim_build(project)
    descriptor = project / world.DESCRIPTOR
    world.write_json(descriptor, {"generated": True})
    owner["descriptor_sha256"] = world.digest(descriptor)
    world.write_json(project / world.BUILD_OWNER, owner)
    world.reset_build(project)
    assert not descriptor.exists() and not (project / "prepared-world").exists()
    assert not (project / world.BUILD_OWNER).exists()
