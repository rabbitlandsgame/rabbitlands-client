"""The reviewed game must survive failures when producing the next generation."""
from pathlib import Path
import hashlib
import json
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import bake_stage as stage
import bake_files


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return path


def test_raw_images_are_addressed_and_isolated(tmp_path):
    work = stage.Stage(tmp_path, tmp_path / ".local/candidate", ["pine", "rock"])
    digest = hashlib.sha256(b"image").hexdigest()
    for name in work.dirty:
        raw = tmp_path / ".local" / name
        write(raw / f"{name}/client/pending.json", b"{}")
        image = write(raw / f"_continent_v2/shared-assets/{digest}.png", b"image")
        receipt = stage.files(raw)
        work.assemble(name, raw, receipt)
        assert (work.folder / stage.IMAGES / image.name).read_bytes() == b"image"
        assert not (tmp_path / stage.IMAGES / image.name).exists()
        image.write_bytes(b"torn")
        with pytest.raises(ValueError, match="changed raw"):
            work.assemble(name, raw, receipt)
    with pytest.raises(ValueError, match="digest"):
        work.assemble(name, raw, stage.files(raw))


def test_rollback_includes_removed_and_previously_missing_files(tmp_path, monkeypatch):
    candidate = tmp_path / "scratch"
    outputs = {}
    old = {}
    for name in ("a", "c", "d"):
        path = write(tmp_path / name, name.encode())
        old[Path(name)] = stage.sha(path)
    for name in ("b", "c", "d"):
        outputs[Path(name)] = write(candidate / name, b"new")
    outputs[Path("a")] = None
    original = bake_files.replace

    def interrupted(path, content):
        if path.name == "d":
            raise PermissionError("locked")
        original(path, content)

    monkeypatch.setattr(bake_files, "replace", interrupted)
    recovery = tmp_path / "recovery"
    with pytest.raises(PermissionError):
        stage.promote(tmp_path, outputs, old, recovery)
    assert not (tmp_path / "b").exists()
    assert sorted(json.loads((recovery / "changes.json").read_bytes())) == list("abcd")
    for name, sha in old.items():
        assert stage.sha(tmp_path / name) == stage.sha(recovery / name) == sha


def test_preflight_rejects_edits_to_staged_files_and_preserves_unowned_files(tmp_path):
    root = tmp_path
    work = stage.Stage(root, root / ".local/isles", ["harbour"])
    for pool in (*stage.POOLS, stage.CANONICAL):
        (root / pool).mkdir(parents=True, exist_ok=True)
        (work.folder / pool).mkdir(parents=True, exist_ok=True)
    write(root / stage.INDEX, b"{}")
    write(root / "godot-client/data/maps/geometry-cache-scope.json", b"{}")
    write(root / "godot-client/src/audio/footstep_surface.gd", b"steps")
    scene = write(root / "godot-client/world_authoring/regions/harbour/harbour.tscn", b"forest")
    region = stage.ISLANDS / "harbour/client"
    chunk = region / "chunks/10_15"
    note = write(root / chunk / "art-notes.md", b"keep")
    road = write(root / chunk / "coverage-mip3.png", b"past")
    mesh = write(root / chunk / "world.glb", b"before")
    world = write(root / region / "world.json", b"same")
    old = world.stat().st_mtime_ns
    neighbour = write(root / stage.ISLANDS / "mill/client/publication.json", b"initial")
    work.seed(["harbour"], {neighbour: b"refresh"})
    neighbour.write_bytes(b"separate edit")
    with pytest.raises(ValueError, match="changed during render"):
        work.install({neighbour: b"refresh"}, root / "backups")
    assert neighbour.read_bytes() == b"separate edit"
    write(work.folder / chunk / "world.glb", b"after")
    write(work.folder / region / "world.json", b"same")
    scene.write_bytes(b"edited")
    with pytest.raises(ValueError, match="Source changed"):
        work.install({}, root / "backups")
    scene.write_bytes(b"forest")
    mesh.write_bytes(b"another user")
    with pytest.raises(ValueError, match="changed during render"):
        work.install({}, root / "backups")
    assert not (root / "backups").exists()
    assert road.read_bytes() == b"past" and mesh.read_bytes() == b"another user"
    mesh.write_bytes(b"before")
    assert work.install({}, root / "backups") == 2
    assert world.stat().st_mtime_ns == old
    assert mesh.read_bytes() == b"after" and note.read_bytes() == b"keep"
    assert not road.exists()
    assert (root / "backups" / chunk / "coverage-mip3.png").read_bytes() == b"past"


def test_superseded_source_after_first_write_is_never_rolled_back(tmp_path, monkeypatch):
    root = tmp_path
    old = {Path(n): stage.sha(write(root / n, b"old")) for n in ("a", "b")}
    outputs = {n: write(root / "scratch" / n, b"new") for n in old}
    original = bake_files.replace

    def edit(path, data):
        original(path, data)
        if path.name == "a":
            (root / "b").write_bytes(b"editor")

    monkeypatch.setattr(bake_files, "replace", edit)
    with pytest.raises(ValueError, match="changed during installation"):
        stage.promote(root, outputs, old, root / "recovery")
    assert (root / "a").read_bytes() == b"old"
    assert (root / "b").read_bytes() == b"editor"


def test_inherited_prototype_retains_its_own_texture_policy(tmp_path):
    import json
    mesh = write(tmp_path / stage.MESHES / "bridge.glb", b"immutable")
    folder = stage.ISLANDS / "harbour/client/chunks/08_10"
    owner = (folder / "world.json").as_posix()
    refs = {"../../../../../_shared/meshes/bridge.glb": stage.sha(mesh)}
    write(tmp_path / owner, json.dumps({"externalMeshes": refs}).encode())
    writable = [owner]
    assert stage.policy_scope(tmp_path, writable) == sorted([owner, mesh.relative_to(tmp_path).as_posix()])
    assert writable == [owner]
    mesh.write_bytes(b"someone else edited the pool")
    with pytest.raises(ValueError, match="Mesh digest"):
        stage.policy_scope(tmp_path, writable)


def test_reject_path_outside_the_checkout(tmp_path):
    with pytest.raises(ValueError, match="Unexpected map path"):
        stage.promote(tmp_path, {Path("../file"): None}, {}, tmp_path / "recovery")
