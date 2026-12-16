"""Failure paths in the paired map baker. No Godot or real checkouts required."""
from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bake_files
import bake_maps


def test_concurrent_jobs_cannot_use_the_same_ignored_stage(tmp_path):
    path = tmp_path / "scratch/active.lock"
    with pytest.raises(RuntimeError, match="interrupted"):
        with bake_files.lock(path):
            with pytest.raises(ValueError, match="concurrent build"):
                with bake_files.lock(path):
                    pytest.fail("second baker admitted")
            raise RuntimeError("interrupted")
    with bake_files.lock(path):
        assert path.is_file()


def test_batch_skips_equal_records_and_rolls_back_on_locked_manifest(tmp_path, monkeypatch):
    same, grid, manifest, stamp = (tmp_path / name for name in ("same", "grid", "manifest", "stamp"))
    bake_files.install({same: b"ok", grid: b"before", manifest: b"old"})
    actual = bake_files.replace
    writes = []

    def fail(path, data):
        writes.append(path)
        if path == manifest:
            raise PermissionError("locked")
        actual(path, data)

    monkeypatch.setattr(bake_files, "replace", fail)
    with pytest.raises(PermissionError, match="locked"):
        bake_files.install({same: b"ok", grid: b"after", stamp: b"new", manifest: b"updated"})
    assert writes == [grid, stamp, manifest, stamp, grid]
    assert manifest.read_bytes() == b"old"
    assert grid.read_bytes() == b"before"
    assert not stamp.exists()


@pytest.mark.parametrize("retire", [False, True])
def test_short_windows_lock_is_retried_without_altering_old_bytes(tmp_path, monkeypatch, retire):
    target = tmp_path / "world.json"
    target.write_bytes(b"old")
    method = "unlink" if retire else "replace"
    action = getattr(Path, method)
    attempts = []
    monkeypatch.setattr(bake_files.time, "sleep", lambda seconds: None)

    def transient(path, *args, **kwargs):
        if (path if retire else args[0]) == target:
            attempts.append(target.read_bytes())
            if len(attempts) < 3:
                error = PermissionError("brief lock")
                error.winerror = 5 if retire else 32
                raise error
        return action(path, *args, **kwargs)

    monkeypatch.setattr(Path, method, transient)
    bake_files.install({target: None if retire else b"ready"})
    assert attempts == [b"old"] * 3
    assert bake_files.read(target) == (None if retire else b"ready")


@pytest.mark.parametrize("other_writer", [False, True])
def test_lock_cannot_override_an_edit_or_prevent_rollback(tmp_path, monkeypatch, other_writer):
    first, second = tmp_path / "grid", tmp_path / "manifest"
    first.write_bytes(b"before")
    second.write_bytes(b"old")
    move = Path.replace
    delays = []

    def wait(seconds):
        delays.append(seconds)
        if other_writer:
            second.write_bytes(b"new")

    def blocked(path, dest):
        if dest == second:
            error = PermissionError("share denied")
            error.winerror = 33
            raise error
        return move(path, dest)

    monkeypatch.setattr(Path, "replace", blocked)
    monkeypatch.setattr(bake_files.time, "sleep", wait)
    with pytest.raises(ValueError if other_writer else PermissionError,
                       match="changed while locked" if other_writer else "share denied"):
        bake_files.install({first: b"after", second: b"ready"})
    assert len(delays) == (1 if other_writer else 7)
    assert first.read_bytes() == b"before"
    assert second.read_bytes() == (b"new" if other_writer else b"old")


def test_pictures_finish_reading_before_any_publication(tmp_path):
    from types import SimpleNamespace
    worker = bake_maps.Bake.__new__(bake_maps.Bake)
    worker.args = SimpleNamespace(picture_jobs=2)
    worker.work = tmp_path
    names = ["west", "east", "hill"]
    installed = []

    def stage(label, script, region, name, work, folder):
        assert not installed and folder.name == name
        bake_maps.save(folder / name / "render-report.json", {"region": name})

    def publish(name, folder, report):
        installed.append(report["region"])

    def fail(label, *args):
        if label.endswith("hill"):
            raise ValueError("bad input")
        stage(label, *args)

    worker.run = fail
    with pytest.raises(ValueError, match="bad input"):
        worker.draw("minimap", "tool", names, publish)
    assert not installed
    worker.run = stage
    worker.draw("minimap", "tool", names, publish)
    assert installed == names


def test_changing_a_dependency_invalidates_a_cached_scene(tmp_path, monkeypatch):
    root = tmp_path.resolve()
    project = root / "godot-client"
    project.mkdir()
    monkeypatch.setattr(bake_maps, "ROOT", root)
    monkeypatch.setattr(bake_maps, "PROJECT", project)

    def make(name):
        path = root / name
        path.parent.mkdir(exist_ok=True)
        path.write_bytes(name.encode())
        return {"path": name, "sha256": bake_maps.sha(path)}

    scene, spec, terrain, mesh = map(make, ("godot-client/a.tscn", "godot-client/a.json",
                                           "eloria-assets/arrival.json", "godot-client/tree.glb"))
    data = {"sources": {"scene": scene, "authoringSpec": spec, "dependencies": [terrain]},
            "objects": [{"bakedSource": mesh}],
            "terrain": {k: make(k) for k in ("baseColors", "baseHeights", "resolvedHeights")}}

    def receipt():
        return bake_maps.scene_inputs(data, root, bake_maps.sha)

    before = receipt()
    (project / "tree.glb.import").write_bytes(b"changed settings")
    assert before != receipt()
    (project / "tree.glb").write_bytes(b"edited")
    with pytest.raises(ValueError, match="tree.glb"):
        receipt()
    make(mesh["path"])
    (root / "resolvedHeights").write_bytes(b"bad ground")
    with pytest.raises(ValueError, match="resolvedHeights"):
        receipt()


def test_partial_or_corrupt_receipts_are_not_cache_hits(tmp_path):
    path = tmp_path / "record.json"
    record = {"inputs": "a", "outputs": {"a": "b"}}
    assert not bake_maps.current(path, record)
    path.write_bytes(b"{")
    assert not bake_maps.current(path, record)
    bake_maps.save(path, record)
    assert bake_maps.current(path, record)
    assert not bake_maps.current(path, dict(record, inputs="b"))


def test_publication_hash_reads_the_candidate_not_superseded_road_fields(tmp_path, monkeypatch):
    import map_release

    live = tmp_path / "mill/client"
    stage = tmp_path / ".local/mill/client"
    worker = bake_maps.Bake.__new__(bake_maps.Bake)
    monkeypatch.setattr(bake_maps, "PACKAGE", tmp_path)
    monkeypatch.setattr(worker, "art_input", lambda *_: "source")
    for folder in (live, stage):
        chunk = folder / "chunks/00_01"
        chunk.mkdir(parents=True)
        (chunk / "world.json").write_bytes(b"{}")
        (chunk / "world.glb").write_bytes(b"geometry")
        (folder / "ground-shade.bin").write_bytes(b"lighting")
    (live / "chunks/00_01/coverage-mip6.png").write_bytes(b"abandoned mask")
    world = {"streamingChunks": {"chunks": [{"id": "00_01", "manifest": "chunks/00_01/world.json"}]},
             "groundShade": {"sha256": bake_maps.sha(stage / "ground-shade.bin")}}
    result = worker.art_proof("mill", "publisher", {}, stage, world)
    assert result["geometrySha256"] == map_release.geometry_digest(stage, world)
    assert result["geometrySha256"] != map_release.geometry_digest(live, world)


def test_neighbor_provenance_is_not_part_of_own_geometry(tmp_path, monkeypatch):
    monkeypatch.setattr(bake_maps, "PACKAGE", tmp_path)
    monkeypatch.setattr(bake_maps, "ROOT", tmp_path)
    (tmp_path / "a").mkdir()
    (tmp_path / "a/world.json").write_bytes(b"a")
    monkeypatch.setattr(bake_maps.frames, "CATALOG", "catalog.json")
    (tmp_path / "catalog.json").write_bytes(b"maps")
    worker = bake_maps.Bake.__new__(bake_maps.Bake)
    worker.digest = bake_maps.sha
    a = {"groupExport": {"maps": {"a": "a", "b": "b"}}, "sha256": "source"}
    b = dict(a, groupExport={"maps": {"a": "a", "b": "other"}})
    key = worker.art_input("a", "tool", a)
    assert key == worker.art_input("a", "tool", b)
    assert key != worker.art_input("a", "tool", dict(a, sha256="different"))
    assert key != worker.art_input("a", "new tool", a)


def test_batch_detects_concurrent_changes(tmp_path, monkeypatch):
    one, two = tmp_path / "one", tmp_path / "two"
    actual = bake_files.replace

    def concurrent(path, data):
        if path == one:
            two.write_bytes(b"unrelated")
        actual(path, data)

    monkeypatch.setattr(bake_files, "replace", concurrent)
    with pytest.raises(ValueError, match="target changed"):
        bake_files.install({one: b"first", two: b"second"})
    assert not one.exists()
    assert two.read_bytes() == b"unrelated"
