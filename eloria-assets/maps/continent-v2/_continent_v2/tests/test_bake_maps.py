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
