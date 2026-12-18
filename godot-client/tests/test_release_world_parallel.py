"""Cold-local world seeding must never promote a partial generation."""
from __future__ import annotations

import hashlib
import os
from pathlib import Path
import sys
from threading import Barrier

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import release_world_parallel as seed
import release_world_preparation as world


def put(path, data=b"payload"):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


@pytest.fixture
def cold(tmp_path, monkeypatch):
    project = tmp_path / "build/godot-client"
    users, work = tmp_path / "cache", tmp_path / "work"
    users.mkdir()
    work.mkdir()
    put(project.parent / ".git", b"worktree")
    put(project / "project.godot")
    put(project / ".prepared-cook-project.json")
    put(project / ".godot/imported/fixture.ctex")
    put(project / ".godot/editor/local")
    put(project / ".godot/uid_cache.bin")
    put(project / "src/actors/glb_scene_cache.gd")
    for name in ("map_geometry_cache", "release_world_preparation", "release_world_parallel"):
        put(project / "tools" / (name + ".py"))
    world.hydrate_native(project, users)
    put(project / "prepared-world/unrelated")
    plan = {"producer_inputs": world.producer_inputs(project), "targets": [
        {"kind": "world", "id": f"land__chunk_{i}", "source": f"res://../eloria-assets/land/{i}.json"}
        for i in range(512)]}
    monkeypatch.setattr(seed.graphics, "local_render_workers", lambda *args: 2)
    return project, users, work, tmp_path / "editor", plan, None, "e" * 64


@pytest.mark.parametrize("workers, fault", [
    (2, ""), (3, ""), (4, ""), (2, "foreign"), (3, "scope"), (4, "engine"),
    (2, "overlap"), (3, "worker"), (4, "policies")])
def test_disjoint_cold_jobs_and_shared_blob_verification(cold, workers, fault, monkeypatch):
    project, users, work, godot, plan, _, engine = cold
    # A small plan uses two jobs even when four could fit.
    if workers == 2:
        monkeypatch.setattr(seed.graphics, "local_render_workers", lambda *args: 4)
    else:
        monkeypatch.setattr(seed.graphics, "local_render_workers", lambda *args: workers)
        plan["targets"].extend(dict(row, source=row["source"].replace("land/", "extra/"), id="extra-" + row["id"])
                               for row in plan["targets"].copy())
    arrived = Barrier(workers, timeout=10)
    policies = ["a" * 64, "b" * 64, "c" * 64]
    compatibility = world.data_digest([world.POLICY, *policies, "Windows"])
    native = Path("prepared-world") / compatibility / "geometry" / policies[0]
    shared = hashlib.sha256(b"payload").hexdigest()
    roots = {}

    def cook(client, editor, *, user_root, plan_path, **kwargs):
        index = int(plan_path.stem.removeprefix("seed-"))
        assert (client != project) == (index != 0)
        assert editor == godot and kwargs["release_preparation"] and kwargs["resume"]
        subset = world.geometry.read_json(plan_path)["targets"]
        roots[index] = client, user_root, subset
        if index:
            assert client.parent == project.parent and user_root != users
            assert not (client / "prepared-world/unrelated").exists()
            assert not (client / ".godot/editor").exists()
            assert (client / ".godot/imported/fixture.ctex").samefile(project / ".godot/imported/fixture.ctex")
            for name in ("project.godot", ".godot/uid_cache.bin", ".prepared-cook-project.json"):
                assert not (client / name).samefile(project / name)
        user = user_root / "Godot/app_userdata/Eloria"
        entry = (str(index) * 64) + ".json"
        put(user / world.NAMESPACES["collision"] / policies[1] / "entries" / entry)
        put(client / native / "entries" / entry)
        put(client / native / "blobs" / (shared + ".res"))
        keys = sorted(world.target_key(row) for row in subset)
        meta = {"scope_complete": False, "target_keys": keys, "collision_target_keys": keys, "paving_target_keys": [],
                "engine_executable_sha256": engine, "platform": "Windows", "renderer": "forward_plus",
                "geometry_root": "res://" + native.as_posix(), "user_data_path": str(user),
                **dict(zip((k + "_policy" for k in world.NAMESPACES), policies))}
        arrived.wait()
        if index == workers - 1 and fault:
            if fault == "worker":
                raise world.geometry.PlanError("failed engine")
            meta.update({"foreign": {"user_data_path": str(users)}, "scope": {"scope_complete": True},
                         "engine": {"engine_executable_sha256": "0" * 64},
                         "overlap": {"target_keys": [world.target_key(plan["targets"][0])]},
                         "policies": {"collision_policy": "1" * 64}}[fault])
        report = user_root / "report.json"
        world.write_json(report, {"ok": True, "release_metadata": meta, "prepared": len(subset), "reused": 0})
        return {"report": str(report)}

    monkeypatch.setattr(seed.geometry, "build", cook)
    if fault:
        with pytest.raises((ValueError, world.geometry.PlanError)):
            seed.warm_cache(*cold)
        assert not (project / native / "entries" / ("1" * 64 + ".json")).exists()
    else:
        result = seed.warm_cache(*cold)
        assert [r["prepared"] for r in result] == {2: [272, 240], 3: [352, 336, 336], 4: [288, 256, 240, 240]}[workers]
        assert all(Path(r["report"]).is_file() for r in result)
        for index in range(workers):
            entry = str(index) * 64 + ".json"
            assert (project / native / "entries" / entry).is_file()
            assert (users / "Godot/app_userdata/Eloria" / world.NAMESPACES["collision"] / policies[1]
                    / "entries" / entry).is_file()
        assert (project / native / "blobs" / (shared + ".res")).read_bytes() == b"payload"
    assert len({tree for tree, _, _ in roots.values()}) == workers
    assert len({profile for _, profile, _ in roots.values()}) == workers
    for i in range(workers):
        assert roots[i][2] == [row for n, row in enumerate(plan["targets"]) if n // seed.BATCH % workers == i]
    assert not list(project.parent.glob(".rl-world-*"))
    assert (project / "prepared-world/unrelated").read_bytes() == b"payload"
    assert not (users / "complete-world.json").exists()


@pytest.mark.parametrize("skip", ["earlier", "low-memory", "small", "checkout", "no-links", "older-tools"])
def test_seed_only_on_fresh_eligible_builds(cold, skip, monkeypatch):
    project, users, work, _, plan, *_ = cold
    if skip == "earlier":
        put(users / "native/data")
    elif skip == "low-memory":
        monkeypatch.setattr(seed.graphics, "local_render_workers", lambda *args: 1)
    elif skip == "small":
        plan["targets"] = plan["targets"][:99]
    elif skip == "checkout":
        (project.parent / ".git").unlink()
    elif skip == "older-tools":
        plan["producer_inputs"].pop("res://tools/release_world_parallel.py")
    else:
        def no_links(*args):
            raise OSError("unsupported")
        monkeypatch.setattr(seed.os, "link", no_links)
    monkeypatch.setattr(seed.geometry, "build", lambda *a, **k: pytest.fail("started a partial cook"))
    assert seed.warm_cache(*cold) is None
    assert not list(project.parent.glob(".rl-world-*")) and not list(work.iterdir())


def test_last_clone_failure_keeps_single_process_fallback_available(cold, monkeypatch):
    project, users, work, _, plan, *_ = cold
    plan["targets"].extend(dict(row, source=row["source"] + ".extra") for row in plan["targets"].copy())
    monkeypatch.setattr(seed.graphics, "local_render_workers", lambda *_: 4)
    clone, copies = seed._clone, []

    def fail_last(source, other):
        assert source == project and not list(work.iterdir())
        copies.append(other)
        if len(copies) == 3:
            raise OSError("no more links")
        clone(source, other)

    monkeypatch.setattr(seed, "_clone", fail_last)
    monkeypatch.setattr(seed.geometry, "build", lambda *a, **k: pytest.fail("started a partial cook"))
    assert seed.warm_cache(*cold) is None
    assert len(copies) == 3 and not any(tree.exists() for tree in copies)
    assert not list(work.iterdir()) and not list(users.iterdir())
    assert (project / "prepared-world/unrelated").read_bytes() == b"payload"


@pytest.mark.parametrize("bad", ["wrong", "conflicting", "foreign", "entry", "directory"])
def test_reject_changed_or_linked_seed_files(tmp_path, bad):
    source = tmp_path / "partial"
    destination = tmp_path / "live"
    destination.mkdir()
    rel = Path("cache")
    name = hashlib.sha256(b"payload").hexdigest() + ".scn"
    protected = put(tmp_path / "outside" / name, b"preserve")
    link = destination / rel / "blobs"
    put(source / rel / "blobs" / name, b"different" if bad == "wrong" else b"payload")
    if bad == "conflicting":
        put(link / name, b"preserve")
    elif bad == "foreign":
        put(source / rel / "blobs/foreign.scn")
    elif bad == "entry":
        for root in (source, destination):
            put(root / rel / "entries" / ("a" * 64 + ".json"))
    elif bad == "directory":
        link.parent.mkdir(parents=True)
        if os.name == "nt":
            import _winapi
            _winapi.CreateJunction(str(protected.parent), str(link))
        else:
            link.symlink_to(protected.parent, target_is_directory=True)
    try:
        with pytest.raises(ValueError):
            seed._merge(source, destination, rel)
        assert protected.read_bytes() == b"preserve"
        if bad == "conflicting":
            assert (link / name).read_bytes() == b"preserve"
    finally:
        if bad == "directory":
            if os.name == "nt":
                link.rmdir()
            else:
                link.unlink()
