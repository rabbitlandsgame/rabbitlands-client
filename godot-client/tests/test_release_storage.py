"""Exercise storage bounds, archive compatibility, and failure-safe part disposal."""
import hashlib
import io
import json
import os
from pathlib import Path
import sys
import tarfile
import zipfile
import subprocess
from contextlib import contextmanager

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import client_release
import package_client as package
import release_storage as storage
from runner_release import RunnerStorage, GitHubSink


def collector(root, buffers, limit):
    def accept(path, row):
        current = list(root.glob("archive*.*[0-9]"))
        assert current == [path]
        data = path.read_bytes()
        assert len(data) == row["size"] <= limit
        assert hashlib.sha256(data).hexdigest() == row["sha256"]
        buffers.append(data)
    return accept


def test_streamed_zip_reassembles_and_retains_only_one_part(tmp_path):
    stage = tmp_path / "game"
    (stage / "app").mkdir(parents=True)
    (stage / "eloria-assets").mkdir()
    contents = os.urandom(100_000)
    (stage / "app/game.pck").write_bytes(contents)
    (stage / "eloria-assets/map.json").write_text("{}")
    buffers = []
    path = tmp_path / "archive.update.zip"
    with storage.PartWriter(path, "https://example.invalid/releases", 4096,
                            collector(tmp_path, buffers, 4096)) as writer:
        count, unpacked = client_release.build_payload(stage, writer)
    data = b"".join(buffers)
    assert count == 2 and unpacked == len(contents) + 2
    assert writer.size == len(data) and writer.sha256 == hashlib.sha256(data).hexdigest()
    assert not path.exists() and not list(tmp_path.glob("archive.update.zip.*"))
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        assert archive.testzip() is None
        assert archive.read("files/000000/000000") == contents
        assert archive.getinfo("files/000000/000000").flag_bits & 8  # ZIP data descriptor
        assert len(json.loads(archive.read("inventory.json"))) == 2


def test_unacknowledged_part_survives_and_no_further_parts_are_created(tmp_path):
    def reject(path, row):
        raise RuntimeError("Remote checksum did not match")
    writer = storage.PartWriter(tmp_path / "archive", "", 4, reject)
    with pytest.raises(RuntimeError, match="checksum"):
        with writer:
            writer.write(b"abcdefgh")
    assert (tmp_path / "archive.001").read_bytes() == b"abcd"
    assert not (tmp_path / "archive.002").exists()
    assert writer.parts == []


def test_failed_compressor_does_not_acknowledge_its_partial_archive(tmp_path):
    calls = []
    with pytest.raises(RuntimeError):
        with storage.PartWriter(tmp_path / "archive", "", 100, lambda *args: calls.append(args)) as writer:
            writer.write(b"incomplete")
            raise RuntimeError("compression failed")
    assert calls == [] and (tmp_path / "archive.001").exists()


def test_tar_stream_keeps_modes_and_contains_real_files_for_hard_links(tmp_path, monkeypatch):
    stage = tmp_path / "game"
    (stage / "app").mkdir(parents=True)
    (stage / package.MARKER).write_text("a" * 40)
    (stage / "RabbitLands.sh").write_text("#!/bin/sh\n")
    binary = stage / "app/RabbitLands.x86_64"
    binary.write_bytes(os.urandom(10_000))
    storage.link_file(binary, stage / "app/identical.data")
    monkeypatch.setattr(client_release, "PART_BYTES", 2048)
    buffers = []
    def accept(path, row):
        buffers.append(path.read_bytes())
        assert len(list(tmp_path.glob("*.tar.gz.*"))) == 1
    result = package.make_tarball_parts(stage, package.PLATFORMS["linux"], "", accept, None)
    data = b"".join(buffers)
    assert result["size"] == len(data) and result["sha256"] == hashlib.sha256(data).hexdigest()
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        assert not any(member.islnk() or member.issym() for member in archive.getmembers())
        assert not any(member.name.endswith(package.MARKER) for member in archive.getmembers())
        assert archive.getmember("game/RabbitLands.sh").mode == 0o755
        assert archive.getmember("game/app/RabbitLands.x86_64").mode == 0o755
        assert archive.getmember("game/app/identical.data").mode == 0o644
        assert archive.extractfile("game/app/identical.data").read() == binary.read_bytes()
    assert not list(tmp_path.glob("*.tar.gz*"))


def test_budget_counts_linked_assets_once_and_preserves_margin(tmp_path, monkeypatch):
    source, stage = tmp_path / "source", tmp_path / "stage"
    source.mkdir(); stage.mkdir()
    (source / "asset").write_bytes(bytes(128))
    storage.link_file(source / "asset", stage / "asset")
    assert storage.unique_bytes([source, stage, source, source / "asset"]) == 128
    budget = storage.DiskBudget([source, stage], capacity=256, reserve=64)
    budget.check("staged", additional=64)
    assert budget.peak == 128 and budget.planned_peak == 192
    with pytest.raises(ValueError, match="margin"):
        budget.check("too large", additional=65)
    monkeypatch.setattr(storage.shutil, "disk_usage", lambda path: type("Usage", (), {"free": 63})())
    with pytest.raises(ValueError, match="reserve"):
        budget.free_check()


def test_live_resource_rename_rescans_directory_and_counts_final_file(tmp_path, monkeypatch):
    staging, final = tmp_path / "writing-000952.res", tmp_path / "digest.res"
    staging.write_bytes(bytes(256))
    original = Path.lstat
    moved = []

    def rename_before_stat(path, *args, **kwargs):
        if path == staging and not moved:
            staging.rename(final)
            moved.append(True)
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "lstat", rename_before_stat)
    assert storage.unique_bytes([tmp_path]) == 256
    assert moved and final.is_file() and not staging.exists()


@pytest.mark.parametrize("replace", [False, True])
def test_directory_retry_accounts_observed_same_name_growth_or_replacement(tmp_path, monkeypatch, replace):
    stable = tmp_path / "a-stable.res"
    stable.write_bytes(bytes(64))
    staging, final = tmp_path / "writing-000952.res", tmp_path / "digest.res"
    staging.write_bytes(bytes(128))
    original_stat, original_scan = Path.lstat, storage.os.scandir
    moved = []

    @contextmanager
    def sorted_scan(path):
        with original_scan(path) as entries:
            ordered = sorted(entries, key=lambda entry: entry.name)
        yield iter(ordered)

    def publish_and_grow(path, *args, **kwargs):
        if path == staging and not moved:
            staging.rename(final)
            if replace:
                replacement = tmp_path / "replacement.res"
                replacement.write_bytes(bytes(1024))
                replacement.replace(stable)
            else:
                stable.write_bytes(bytes(1024))
            moved.append(True)
        return original_stat(path, *args, **kwargs)

    monkeypatch.setattr(storage.os, "scandir", sorted_scan)
    monkeypatch.setattr(Path, "lstat", publish_and_grow)
    budget = storage.DiskBudget([tmp_path], capacity=1000, reserve=64)
    with pytest.raises(ValueError, match="margin"):
        budget.check("live growth must remain accounted")
    assert budget.peak == 1152 + (64 if replace else 0)
    assert storage.unique_bytes([tmp_path]) == 1152  # Fresh idle inventory.


def test_rename_retry_discovers_new_nested_directory_and_deduplicates_links(tmp_path, monkeypatch):
    (tmp_path / "nested").mkdir()
    (tmp_path / "nested/keep.res").write_bytes(bytes(64))
    staging, final = tmp_path / "writing-000952.res", tmp_path / "digest.res"
    staging.write_bytes(bytes(128))
    original = Path.lstat
    moved = []

    def publish_with_new_directory(path, *args, **kwargs):
        if path == staging and not moved:
            staging.rename(final)
            nested = tmp_path / "new-nested"
            nested.mkdir()
            os.link(final, nested / "alias.res")
            (nested / "new.res").write_bytes(bytes(256))
            moved.append(True)
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "lstat", publish_with_new_directory)
    assert storage.unique_bytes([tmp_path]) == 448
    assert moved


def test_inventory_retry_preserves_inode_dedup_and_keeps_budget_enforcement(tmp_path, monkeypatch):
    staging, final, alias = tmp_path / "writing-000952.res", tmp_path / "digest.res", tmp_path / "a-alias.res"
    staging.write_bytes(bytes(256))
    os.link(staging, alias)
    original_stat, original_scan = Path.lstat, storage.os.scandir
    moved, scans = [], []

    @contextmanager
    def sorted_scan(path):
        scans.append(Path(path))
        with original_scan(path) as entries:
            ordered = sorted(entries, key=lambda entry: entry.name)
        yield iter(ordered)

    def rename_before_stat(path, *args, **kwargs):
        if path == staging and not moved:
            staging.rename(final)
            moved.append(True)
        return original_stat(path, *args, **kwargs)

    budget = storage.DiskBudget([tmp_path], capacity=384, reserve=64)
    monkeypatch.setattr(storage.os, "scandir", sorted_scan)
    monkeypatch.setattr(Path, "lstat", rename_before_stat)
    budget.check("live rename", additional=64)
    assert scans == [tmp_path, tmp_path]
    assert budget.peak == 256 and budget.planned_peak == 320
    with pytest.raises(ValueError, match="margin"):
        budget.check("still enforced", additional=65)
    monkeypatch.setattr(storage.shutil, "disk_usage", lambda path: type("Usage", (), {"free": 63})())
    with pytest.raises(ValueError, match="reserve"):
        budget.check("physical reserve still enforced")


def test_removed_duplicate_staging_resource_is_absent_after_retry(tmp_path, monkeypatch):
    staging = tmp_path / "writing-000952.res"
    staging.write_bytes(bytes(256))
    (tmp_path / "digest.res").write_bytes(bytes(256))
    original = Path.lstat
    removed = []

    def remove_before_stat(path, *args, **kwargs):
        if path == staging and not removed:
            staging.unlink()
            removed.append(True)
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "lstat", remove_before_stat)
    assert storage.unique_bytes([tmp_path]) == 256
    assert removed


def test_inventory_churn_is_bounded_and_permissions_still_fail(tmp_path, monkeypatch):
    staging = tmp_path / "writing-000952.res"
    staging.write_bytes(bytes(256))
    original = Path.lstat
    for exception in (FileNotFoundError, PermissionError, OSError):
        calls = []

        def fail_stat(path, *args, **kwargs):
            if path == staging:
                calls.append(True)
                raise exception("fixture storage change")
            return original(path, *args, **kwargs)

        with monkeypatch.context() as patch:
            patch.setattr(Path, "lstat", fail_stat)
            if exception is FileNotFoundError:
                with pytest.raises(ValueError, match="cannot verify disk budget"):
                    storage.unique_bytes([tmp_path])
                assert len(calls) == storage.INVENTORY_ATTEMPTS
            else:
                with pytest.raises(exception, match="fixture storage change"):
                    storage.unique_bytes([tmp_path])
                assert len(calls) == 1


def test_missing_required_inventory_root_is_never_a_transient_entry(tmp_path):
    with pytest.raises(FileNotFoundError):
        storage.unique_bytes([tmp_path / "missing-required-root"])


def test_removed_preparation_lock_before_directory_open_rescans_parent(tmp_path, monkeypatch):
    lock = tmp_path / "preparing.lock"
    lock.mkdir()
    (tmp_path / "prepared.res").write_bytes(bytes(256))
    original = storage.os.scandir
    removed = []

    def unlock_before_open(path):
        if Path(path) == lock and not removed:
            lock.rmdir()
            removed.append(True)
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", unlock_before_open)
    assert storage.unique_bytes([tmp_path]) == 256
    assert removed


def test_removed_preparation_lock_during_entry_stat_rescans_live_parent(tmp_path, monkeypatch):
    lock = tmp_path / "preparing.lock"
    lock.mkdir()
    owner = lock / "owner.json"
    owner.write_bytes(b"{}")
    (tmp_path / "prepared.res").write_bytes(bytes(256))
    original = Path.lstat
    removed = []

    def unlock_before_owner_stat(path, *args, **kwargs):
        if path == owner and not removed:
            owner.unlink()
            lock.rmdir()
            removed.append(True)
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "lstat", unlock_before_owner_stat)
    assert storage.unique_bytes([tmp_path]) == 256
    assert removed


def test_nested_removed_lock_rescans_only_the_nearest_live_parent(tmp_path, monkeypatch):
    unaffected = tmp_path / "unaffected"
    unaffected.mkdir()
    (unaffected / "asset.res").write_bytes(bytes(128))
    parent = tmp_path / "prepared-world" / "geometry"
    parent.mkdir(parents=True)
    lock = parent / "preparing.lock"
    lock.mkdir()
    (parent / "prepared.res").write_bytes(bytes(256))
    original = storage.os.scandir
    scans, removed = [], []

    def unlock_before_open(path):
        path = Path(path)
        scans.append(path)
        if path == lock and not removed:
            lock.rmdir()
            removed.append(True)
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", unlock_before_open)
    assert storage.unique_bytes([tmp_path]) == 384
    assert scans.count(tmp_path) == scans.count(unaffected) == 1
    assert scans.count(parent) == 2


def test_lock_directory_recreated_at_same_name_is_measured(tmp_path, monkeypatch):
    lock = tmp_path / "preparing.lock"
    lock.mkdir()
    (tmp_path / "prepared.res").write_bytes(bytes(256))
    original = storage.os.scandir
    replaced = []

    def replace_before_open(path):
        if Path(path) == lock and not replaced:
            lock.rmdir()
            lock.mkdir()
            (lock / "new.res").write_bytes(bytes(1024))
            replaced.append(True)
            raise FileNotFoundError(2, "fixture old directory handle vanished", str(lock))
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", replace_before_open)
    assert storage.unique_bytes([tmp_path]) == 1280
    assert replaced


@pytest.mark.parametrize("remove", [False, True])
@pytest.mark.parametrize("winerror", [None, 5, 32])
def test_directory_access_denial_requires_windows_delete_and_proven_absence(tmp_path, monkeypatch, remove, winerror):
    lock = tmp_path / "preparing.lock"
    lock.mkdir()
    (tmp_path / "prepared.res").write_bytes(bytes(256))
    original = storage.os.scandir
    denied = []

    def denied_open(path):
        if Path(path) == lock and not denied:
            denied.append(True)
            if remove:
                lock.rmdir()
            error = PermissionError(13, "fixture Windows directory access denied", str(lock))
            if winerror is not None:
                error.winerror = winerror
            raise error
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", denied_open)
    if remove and winerror == 5:
        assert storage.unique_bytes([tmp_path]) == 256
    else:
        with pytest.raises(PermissionError, match="fixture Windows"):
            storage.unique_bytes([tmp_path])
    assert denied


def test_required_root_access_denial_is_fatal_even_if_deleted(tmp_path, monkeypatch):
    root = tmp_path / "required-root"
    root.mkdir()
    original = storage.os.scandir

    def delete_and_deny(path):
        if Path(path) == root:
            root.rmdir()
            error = PermissionError(13, "fixture required root denied", str(root))
            error.winerror = 5
            raise error
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", delete_and_deny)
    with pytest.raises(PermissionError, match="required root denied"):
        storage.unique_bytes([root])


@pytest.mark.parametrize("replace_after_completion", [False, True])
def test_directory_replacement_never_inherits_old_completion(tmp_path, monkeypatch, replace_after_completion):
    lock = tmp_path / "preparing.lock"
    lock.mkdir()
    (lock / "old.res").write_bytes(bytes(64))
    staging, final = tmp_path / "writing.res", tmp_path / "digest.res"
    staging.write_bytes(bytes(128))
    retired = tmp_path / "retired-directory"
    original_stat, original_scan = Path.lstat, storage.os.scandir
    lock_stats, replaced = [], []

    @contextmanager
    def sorted_scan(path):
        with original_scan(path) as entries:
            ordered = sorted(entries, key=lambda entry: entry.name)
        yield iter(ordered)

    def replace_directory(path, *args, **kwargs):
        if path == lock:
            lock_stats.append(True)
        trigger = (path == staging if replace_after_completion else path == lock and len(lock_stats) == 2)
        if trigger and not replaced:
            assert lock.resolve().is_relative_to(tmp_path.resolve())
            assert retired.resolve().is_relative_to(tmp_path.resolve())
            lock.rename(retired)  # Retain the old inode so identity replacement is deterministic.
            lock.mkdir()
            (lock / "new.res").write_bytes(bytes(1024))
            replaced.append(True)
            if replace_after_completion:
                staging.rename(final)
        return original_stat(path, *args, **kwargs)

    monkeypatch.setattr(storage.os, "scandir", sorted_scan)
    monkeypatch.setattr(Path, "lstat", replace_directory)
    assert storage.unique_bytes([tmp_path]) == 1216
    assert replaced


def test_persistent_child_directory_disappearance_is_bounded(tmp_path, monkeypatch):
    lock = tmp_path / "preparing.lock"
    lock.mkdir()
    original = storage.os.scandir
    calls = []

    def disappearing_handle(path):
        if Path(path) == lock:
            calls.append(True)
            raise FileNotFoundError(2, "fixture child directory churn", str(lock))
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", disappearing_handle)
    with pytest.raises(ValueError, match="cannot verify disk budget"):
        storage.unique_bytes([tmp_path])
    assert len(calls) == storage.INVENTORY_ATTEMPTS


def test_several_transient_entry_races_can_settle_within_bounded_inventory_attempts(tmp_path, monkeypatch):
    staging = tmp_path / "writing-000952.res"
    staging.write_bytes(bytes(256))
    original = Path.lstat
    calls = []

    def initially_changing(path, *args, **kwargs):
        if path == staging:
            calls.append(True)
            if len(calls) < storage.INVENTORY_ATTEMPTS:
                raise FileNotFoundError("fixture concurrent resource publication")
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "lstat", initially_changing)
    assert storage.unique_bytes([tmp_path]) == 256
    assert len(calls) == storage.INVENTORY_ATTEMPTS


@pytest.mark.parametrize("error", [PermissionError(13, "fixture inaccessible directory"),
                                 OSError(5, "fixture directory IO failure")])
def test_unreadable_directory_enumeration_is_never_silently_omitted(tmp_path, monkeypatch, error):
    blocked = tmp_path / "unreadable"
    blocked.mkdir()
    (blocked / "asset.res").write_bytes(bytes(256))
    original = storage.os.scandir

    def fail_enumeration(path):
        if Path(path) == blocked:
            raise error
        return original(path)

    monkeypatch.setattr(storage.os, "scandir", fail_enumeration)
    with pytest.raises(type(error), match="fixture"):
        storage.unique_bytes([tmp_path])


def test_required_inventory_root_disappearing_during_scan_still_fails(tmp_path, monkeypatch):
    root = tmp_path / "required-root"
    root.mkdir()
    original = storage.os.scandir
    scans = []

    @contextmanager
    def remove_root_during_scan(path):
        scans.append(True)
        with original(path) as entries:
            observed = list(entries)
        root.rmdir()
        yield iter(observed)

    monkeypatch.setattr(storage.os, "scandir", remove_root_during_scan)
    with pytest.raises(FileNotFoundError):
        storage.unique_bytes([root])
    assert len(scans) == 1


def test_inventory_still_rejects_a_link_after_transient_rename(tmp_path, monkeypatch):
    staging, final = tmp_path / "writing-000952.res", tmp_path / "digest.res"
    staging.write_bytes(bytes(256))
    original = Path.lstat
    moved = []

    def rename_then_observe_link(path, *args, **kwargs):
        if path == staging and not moved:
            staging.rename(final)
            moved.append(True)
        if path == final:
            # Exercise the link policy without requiring Windows symlink privileges.
            return type("LinkStat", (), {"st_mode": 0o120777})()
        return original(path, *args, **kwargs)

    monkeypatch.setattr(Path, "lstat", rename_then_observe_link)
    with pytest.raises(ValueError, match="link escapes"):
        storage.unique_bytes([tmp_path])
    assert moved


def test_hard_link_failure_has_no_silent_copy_fallback(tmp_path, monkeypatch):
    source = tmp_path / "original"
    source.write_bytes(b"asset")
    monkeypatch.setattr(storage.os, "link", lambda *args: (_ for _ in ()).throw(OSError("another filesystem")))
    with pytest.raises(OSError):
        storage.link_file(source, tmp_path / "copy")
    assert not (tmp_path / "copy").exists()


def test_cleanup_cannot_touch_an_unowned_cache(tmp_path):
    outside = tmp_path / "user-cache"
    outside.mkdir()
    (outside / "keep").write_text("user data")
    root = tmp_path / "owned"
    root.mkdir()
    runner = RunnerStorage(root, storage.DiskBudget([root]), None)
    with pytest.raises(ValueError, match="Refusing"):
        runner.clear_cache(outside)
    assert (outside / "keep").read_text() == "user data"


def test_runner_checks_authoring_before_retiring_it(tmp_path, monkeypatch):
    project = tmp_path / "owned/source/godot-client"
    folder = project / "world_authoring"
    folder.mkdir(parents=True)
    scene = folder / "coast.tscn"
    scene.write_text("source")
    config = project / "project.godot"
    config.write_text('[editor_plugins]\nenabled=PackedStringArray("editor")\n[native]\nenabled=true\n')
    runner = RunnerStorage(tmp_path / "owned", storage.DiskBudget([tmp_path / "owned"]), None)
    runner.actor_plans[project.parent] = {"loose": set()}

    def verify(path):
        assert path == project and scene.read_text() == "source"
        return "a" * 64

    def reject(_path):
        raise ValueError("different coast")

    def backgrounds(root):
        assert root == project.parent and scene.read_text() == "source"

    monkeypatch.setattr(package, "check_map_backgrounds", backgrounds)
    monkeypatch.setattr(package.map_release, "check", reject)
    with pytest.raises(ValueError, match="different coast"):
        package.prepare_map_sources(project, verify=True, storage=runner)
    assert scene.exists() and '"editor"' in config.read_text()
    monkeypatch.setattr(package.map_release, "check", verify)
    monkeypatch.setattr(package, "check_map_backgrounds", reject)
    for verify_maps in (True, False):
        with pytest.raises(ValueError, match="different coast"):
            package.prepare_map_sources(project, verify=verify_maps, storage=runner)
        assert scene.exists() and '"editor"' in config.read_text()
    monkeypatch.setattr(package, "check_map_backgrounds", backgrounds)
    assert package.prepare_map_sources(project, verify=True) == "a" * 64
    assert scene.exists() and (folder / ".gdignore").exists()
    assert package.prepare_map_sources(project, verify=True, storage=runner) == "a" * 64
    assert not scene.exists() and (folder / ".gdignore").exists()
    assert config.read_text() == "[editor_plugins]\nenabled=PackedStringArray()\n[native]\nenabled=true\n"


def test_map_preflight_checks_must_overlap_and_join_before_retirement(tmp_path, monkeypatch):
    from threading import Event
    project = tmp_path / "godot-client"
    project.mkdir()
    (project / "project.godot").write_text("config_version=5")
    scanning, checking, finished = Event(), Event(), Event()

    def scan(path):
        assert path == tmp_path
        scanning.set()
        assert checking.wait(5)
        finished.set()

    def verify(path):
        assert path == project
        checking.set()
        assert scanning.wait(5)
        return "a" * 64

    class Runner:
        def retire_editor_sources(self, path):
            assert path == project and finished.is_set()

    monkeypatch.setattr(package, "check_map_backgrounds", scan)
    monkeypatch.setattr(package.map_release, "check", verify)
    assert package.prepare_map_sources(project, verify=True, storage=Runner()) == "a" * 64


@pytest.mark.parametrize("failure", ["", "actors", "world", "maps", "coverage"])
def test_local_source_readers_finish_before_any_import_settings(tmp_path, monkeypatch, failure):
    from threading import Barrier
    project = tmp_path / "godot-client"
    actors = {"loose_folders": {"body"}}
    world = {"raw_models": {"tree.glb"}}
    arrived, finished, writes = Barrier(4, timeout=10), set(), []
    def checkout(root, sha, *, parallel):
        assert root == tmp_path and sha == "a" * 40 and parallel
        return project

    monkeypatch.setattr(package, "_checkout_build_tree", checkout)

    def scan(name, root, value):
        assert root == (project if name == "maps" else tmp_path)
        arrived.wait()
        assert not writes
        finished.add(name)
        if failure == name:
            raise package.PackageError(name)
        return value

    def configure(actual, a, w):
        assert actual == project and a is actors and w is world
        assert finished == {"actors", "world", "maps", "coverage"}
        writes.append("imports")

    monkeypatch.setattr(package, "actor_shipping", lambda path: scan("actors", path, actors))
    monkeypatch.setattr(package, "world_import_shipping", lambda path: scan("world", path, world))
    monkeypatch.setattr(package.map_release, "check", lambda path: scan("maps", path, "b" * 64))
    monkeypatch.setattr(package, "check_map_backgrounds", lambda path: scan("coverage", path, None))
    monkeypatch.setattr(package, "_configure_imports", configure)
    monkeypatch.setattr(package, "_configure_editor", lambda path: writes.append("editor"))
    if failure:
        with pytest.raises(package.PackageError, match=failure):
            package._prepare_local_sources(tmp_path, "a" * 40)
        assert not writes
    else:
        assert package._prepare_local_sources(tmp_path, "a" * 40) == (project, "b" * 64)
        assert writes == ["imports", "editor"]
    assert finished == {"actors", "world", "maps", "coverage"}


@pytest.mark.parametrize("change", ["complete", "no_sidecar", "other_import", "untracked", "orphan",
                                    "plain", "marker", "nested", "link"])
def test_only_whole_skip_trees_can_leave_editor_scans(tmp_path, change):
    project = tmp_path / "godot-client"
    root = project / package.SKIP_SUBTREES[0]
    model = root / "variant/mesh.glb"
    model.parent.mkdir(parents=True)
    files = [model, root / "tex.jpg"]
    for path in files:
        path.write_bytes(b"raw")
        path.with_name(path.name + ".import").write_bytes(package.SKIP_IMPORT.encode())
    sidecar = model.with_suffix(".glb.import")
    guard = root / ".gdignore"
    if change == "no_sidecar":
        sidecar.unlink()
    elif change == "other_import":
        sidecar.write_bytes(b'[remap]\nimporter="scene"\n')
    elif change == "untracked":
        (root / "new.png").write_bytes(b"new")
    elif change == "orphan":
        (root / "removed.glb.import").write_bytes(package.SKIP_IMPORT.encode())
    elif change == "plain":
        (root / "metadata.json").write_text("{}")
    elif change == "marker":
        guard.write_bytes(b"existing")
    elif change == "nested":
        (model.parent / "future.glb").write_bytes(b"later")
    elif change == "link":
        try:
            (root / "linked").symlink_to(model.parent, target_is_directory=True)
        except OSError as error:
            pytest.skip(f"cannot create directory links here: {error}")
    before = {p: p.read_bytes() for p in root.rglob("*") if p.is_file()}
    guards = []
    if change == "marker":
        with pytest.raises(package.PackageError, match="Unexpected import guard"):
            package.guard_skipped_subtrees(project, guards)
    else:
        package.guard_skipped_subtrees(project, guards)
    assert guards == ([guard] if change == "complete" else [])
    assert guard.exists() == (change in {"complete", "marker"})
    assert {p: p.read_bytes() for p in before} == before


@pytest.mark.parametrize("flag", ["--import", "--export-release", "--export-pack", "--script"])
def test_editor_temp_does_not_change_the_parent_profile(tmp_path, monkeypatch, flag):
    original = {"TEMP": "original", "APPDATA": "templates"}
    paths = []

    def launch(args, **options):
        environment = options["env"]
        assert environment["APPDATA"] == "templates"
        if os.name == "nt" and flag != "--script":
            assert environment["TMP"] == environment["TMPDIR"] == environment["TEMP"]
            path = Path(environment["TMP"])
            assert path.is_dir() and path.parent == tmp_path
            paths.append(path)
        else:
            assert environment == original
        return subprocess.CompletedProcess(args, 0)

    monkeypatch.setattr(package.subprocess, "run", launch)
    package.run_godot("editor", ["--headless", flag], tmp_path / "import.log", 60, env=original)
    assert original == {"TEMP": "original", "APPDATA": "templates"}
    assert not any(path.exists() for path in paths)


def test_import_settles_on_actual_products_and_checks_the_final_log(tmp_path, monkeypatch):
    products = tmp_path / ".godot/imported"
    products.mkdir(parents=True)
    passes = []

    def run(_engine, _args, log, **kwargs):
        passes.append(log.name)
        if len(passes) == 1:
            (products / "pending.ctex").write_bytes(b"?")
            return "ERROR: Failed to load an intermediate"
        if len(passes) == 2:
            (products / "pending.ctex").rename(products / "final.ctex")
        if len(passes) == 3:
            (products / "final.ctex").write_bytes(b"complete")
        return ""

    monkeypatch.setattr(package, "run_godot", run)
    package.import_project("engine", tmp_path, tmp_path)
    assert len(passes) == 4
    monkeypatch.setattr(package, "run_godot", lambda *a, **k: "\x1b[31mSCRIPT ERROR: missing map class")
    with pytest.raises(package.PackageError, match="missing map class"):
        package.import_project("engine", tmp_path, tmp_path)
    (products / "final.ctex").unlink()
    monkeypatch.setattr(package, "run_godot", lambda *a, **k: "")
    with pytest.raises(package.PackageError, match="never settled"):
        package.import_project("engine", tmp_path, tmp_path)


@pytest.mark.parametrize("change,expected", [
    ("none", 1), ("log", 2), ("time", 2), ("added", 2), ("incomplete", 2), ("diagnostic", 2),
])
def test_final_import_requires_a_complete_matching_scan_of_the_same_build(tmp_path, monkeypatch, change, expected):
    products = tmp_path / ".godot/imported"
    products.mkdir(parents=True)
    item = products / "one.ctex"
    item.write_bytes(b"image")
    output = "[ DONE ] first_scan_filesystem\n[ DONE ] loading_editor_layout\n"
    if change == "incomplete":
        output = "[ DONE ] first_scan_filesystem\n"
    if change == "diagnostic":
        output += "ERROR: Error saving editor settings\n"
    calls = []

    def run(_engine, args, path, **kwargs):
        assert "--import" in args
        calls.append(path.name)
        return output

    monkeypatch.setattr(package, "run_godot", run)
    settled = package.import_project("engine", tmp_path, tmp_path)
    assert len(calls) == 2
    calls.clear()
    if change == "log":
        output = "changed scan\n" + output
    elif change == "time":
        updated = item.stat().st_mtime_ns + 10_000_000_000
        os.utime(item, ns=(updated, updated))
    elif change == "added":
        (products / "added.ctex").write_bytes(b"new")
    package.import_project("engine", tmp_path, tmp_path, settled=settled)
    assert len(calls) == expected

    # No shortcut on a new build or when the later import logs an error.
    calls.clear()
    package.import_project("engine", tmp_path, tmp_path)
    assert len(calls) == 2
    output += "SCRIPT ERROR: failed in final import"
    with pytest.raises(package.PackageError, match="failed in final import"):
        package.import_project("engine", tmp_path, tmp_path, settled=settled)


@pytest.mark.parametrize("mode", ["local", "runner", "serial", "limited", "map_error", "import_error"])
def test_full_build_joins_map_staging_and_import_before_export(tmp_path, monkeypatch, mode):
    from threading import Event
    from types import SimpleNamespace

    build = tmp_path / "build"
    project = build / "godot-client"
    registry = build / package.REGISTRY_FILE
    registry.parent.mkdir(parents=True)
    registry.write_text('{"maps":{}}')
    raw = project / package.SKIP_SUBTREES[0] / "mesh.glb"
    raw.parent.mkdir(parents=True)
    raw.write_bytes(b"raw")
    raw.with_suffix(".glb.import").write_bytes(package.SKIP_IMPORT.encode())
    guard = raw.parent / ".gdignore"
    importing, staging, imported, checked = (Event() for _ in range(4))
    runner = mode == "runner"
    native_checked = Event()
    serial = mode in ("serial", "limited")
    native = SimpleNamespace(prepare_native=lambda: tmp_path / "payload", check_native=native_checked.set,
                             render_workers=lambda: 1 if serial else 2)
    budget = SimpleNamespace(check=lambda *args: None, retire_unstaged_maps=lambda *args: None)
    monkeypatch.setattr(package.full_optimization_package, "FullOptimizationBuild", lambda *a, **kw: native)
    monkeypatch.setattr(package.client_release, "identity", lambda *a, **kw: {})
    monkeypatch.setattr(package.release_world_preparation, "capture", lambda *args: {})
    monkeypatch.setattr(package.full_optimization_package.release_prepared_content,
                        "selected_source_inputs", lambda *args: set())
    monkeypatch.setattr(package, "git", lambda *a, **kw: "a" * 40)
    monkeypatch.setattr(package, "find_godot", lambda *args: tmp_path / "godot")
    sources = []
    monkeypatch.setattr(package.release_software_graphics, "local_render_workers", lambda *_: 1 if mode == "limited" else 3)
    monkeypatch.setattr(package, "prepare_build_tree", lambda *_: sources.append("ordinary") or project)
    monkeypatch.setattr(package, "_prepare_local_sources", lambda *_: sources.append("parallel") or (project, "b" * 64))
    for name in ("prepare_map_sources", "actor_sidecar_dirs", "split_pack_reason", "strip_rl_head_stage",
                 "check_map_backgrounds", "check_actor_imports", "check_scene_texture_imports",
                 "check_served_packages", "check_registry", "check_shared_meshes"):
        monkeypatch.setattr(package, name, lambda *a, **kw: None)

    def run_import(*args):
        assert guard.exists() == (not runner)
        importing.set()
        if runner:
            assert not staging.is_set()
        else:
            assert staging.wait(5)
        imported.set()
        if mode == "import_error":
            raise package.PackageError("bad import")

    def stage(*args):
        assert not staging.is_set()
        staging.set()
        if runner:
            assert imported.is_set()
        else:
            assert importing.wait(5)
        return []

    def verify(*args):
        checked.set()
        if mode == "map_error":
            raise package.PackageError("invalid staged map")

    class ReachedExport(Exception):
        pass

    def export(*args):
        assert imported.is_set() and checked.is_set()
        assert native_checked.is_set() == (runner or serial)
        raise ReachedExport

    monkeypatch.setattr(package, "import_project", run_import)
    monkeypatch.setattr(package, "stage_eloria_assets", stage)
    monkeypatch.setattr(package, "check_map_data_names_no_editor_sources", verify)
    monkeypatch.setattr(package, "export_project", export)
    args = ["--platform", "windows", "--no-fetch", "--no-client-updates", "--no-zip", "--full-optimizations",
            "--prepared-world-catalog", str(tmp_path / "catalog.json"), "--build-dir", str(build),
            "--out", str(tmp_path / "out")]
    if mode == "serial":
        args.append("--serial-preparation")
    if mode.endswith("_error"):
        assert package.main(args) == 1
    else:
        with pytest.raises(ReachedExport):
            package.main(args, storage=budget if runner else None)
    assert imported.is_set() and checked.is_set()
    assert sources == ["ordinary" if runner or serial else "parallel"]
    assert not guard.exists()
    assert raw.read_bytes() == b"raw"


def test_editor_sources_are_removed_only_after_reference_proof(tmp_path, monkeypatch):
    root = tmp_path / "owned"
    project = root / "source/godot-client"
    authoring = project / "world_authoring"
    authoring.mkdir(parents=True)
    (authoring / "editor-model.glb").write_bytes(b"editor-only geometry")
    runner = RunnerStorage(root, storage.DiskBudget([root]), None)
    with pytest.raises(ValueError, match="reference proof"):
        runner.retire_editor_sources(project)
    assert (authoring / "editor-model.glb").exists()
    calls = []
    proof = {"loose": {"kept-because-editor-names-it.png"}}
    monkeypatch.setattr(package, "_actor_shipping", lambda path: calls.append(path) or proof)
    monkeypatch.setattr(package, "STORAGE", runner)
    assert package.actor_shipping(project.parent) is proof
    runner.retire_editor_sources(project)
    assert not (authoring / "editor-model.glb").exists() and (authoring / ".gdignore").exists()
    assert package.actor_shipping(project.parent) is proof
    assert calls == [project.parent]


def test_sink_requires_github_recorded_digest_before_disposal(tmp_path, monkeypatch):
    import runner_release
    import build_release
    monkeypatch.setattr(runner_release, "authorize", lambda: None)
    draft = {"draft": True, "author": {"login": "rabbitlandsgame"}, "tag_name": "current"}
    monkeypatch.setattr(build_release, "gh", lambda *args: json.dumps(draft))
    monkeypatch.setattr(build_release, "github_assets", lambda release_id: [])
    monkeypatch.setattr(build_release, "upload_asset_api", lambda *args: {})
    path = tmp_path / "part"
    path.write_bytes(b"part")
    row = {"name": "part", "size": 4, "sha256": client_release.digest(path)}
    sink = GitHubSink(1)
    with pytest.raises(ValueError, match="retaining"):
        sink.accept(path, row)
    assert path.read_bytes() == b"part"


def test_direct_upload_streams_once_and_checks_github_digest(tmp_path, monkeypatch):
    import build_release
    import io
    from contextlib import contextmanager
    path = tmp_path / "package.zip.001"
    path.write_bytes(b"package bytes" * 1024)
    row = {"size": path.stat().st_size, "sha256": client_release.digest(path)}
    calls = []
    monkeypatch.setenv("GH_TOKEN", "test-only-token")
    monkeypatch.setattr(build_release, "github_assets", lambda _: pytest.fail("No per-upload release listing is needed."))

    @contextmanager
    def upload(request, timeout):
        calls.append(request.full_url)
        assert request.full_url == "https://uploads.github.com/repos/rabbitlandsgame/rabbitlands-client/releases/123/assets?name=package.zip.001"
        assert int(request.get_header("Content-length")) == row["size"]
        assert hasattr(request.data, "read") and request.data.read() == path.read_bytes()
        yield io.BytesIO(json.dumps({"id": 42, "name": path.name, "state": "uploaded",
                                    "size": row["size"], "digest": "sha256:" + row["sha256"]}).encode())

    monkeypatch.setattr(build_release.urllib.request, "urlopen", upload)
    assert build_release.upload_asset_api(123, path, row, {})["id"] == 42
    assert len(calls) == 1 and path.is_file()


def test_direct_upload_recovers_acknowledgement_lost_after_github_stored_bytes(tmp_path, monkeypatch):
    import build_release
    path = tmp_path / "package.zip.001"
    path.write_bytes(b"package")
    row = {"size": path.stat().st_size, "sha256": client_release.digest(path)}
    actual = {"id": 42, "name": path.name, "state": "uploaded", "size": row["size"], "digest": "sha256:" + row["sha256"]}
    monkeypatch.setenv("GH_TOKEN", "test-only-token")
    monkeypatch.setattr(build_release.urllib.request, "urlopen", lambda *a, **k: (_ for _ in ()).throw(build_release.urllib.error.URLError("connection lost")))
    monkeypatch.setattr(build_release, "github_assets", lambda _: [actual])
    assert build_release.upload_asset_api(123, path, row, {}) == actual
    assert path.is_file()


def test_disposable_worktree_cleanup_handles_long_windows_paths(tmp_path, monkeypatch):
    repo, root = tmp_path / "repo", tmp_path / "owned"
    root.mkdir()
    worktree = root / "source"
    repo.mkdir()
    def git(*args):
        return subprocess.check_output(["git", "-c", "core.longpaths=true", *args], cwd=repo, stderr=subprocess.STDOUT)
    git("init", "-b", "master")
    git("config", "user.name", "Runner storage test")
    git("config", "user.email", "storage@example.invalid")
    asset = repo / ("x" * 100) / ("y" * 100) / "asset.txt"
    asset.parent.mkdir(parents=True)
    asset.write_text("long-path fixture")
    git("add", ".")
    git("commit", "-m", "fixture")
    git("worktree", "add", "--detach", str(worktree), "HEAD")
    assert (worktree / asset.relative_to(repo)).read_text() == "long-path fixture"
    sha = git("rev-parse", "HEAD").decode().strip()
    (root / ".runner-release.json").write_text(json.dumps({"repository": "rabbitlandsgame/rabbitlands-client", "commit": sha}))
    stage = root / "downloads/game"
    stage.mkdir(parents=True)
    (stage / package.MARKER).write_text(sha)
    logs = root / "downloads/.build/logs/test"
    (logs / "installer-project").mkdir(parents=True)
    (logs / "updater-project").mkdir()
    (logs / "RabbitLands-install-fixture.exe").write_bytes(b"generated helper")
    (logs / "smoke.log").write_text("startup passed")
    real_git = package.git
    monkeypatch.setattr(package, "git", lambda *args, **kwargs: real_git(*args, cwd=repo, **kwargs))
    RunnerStorage(root, storage.DiskBudget([root, repo]), None).cleanup(stage, sha)
    assert not worktree.exists()
    assert not stage.exists()
    assert (logs / "smoke.log").exists()
    assert not (logs / "installer-project").exists() and not list(logs.glob("*.exe"))
