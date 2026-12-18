"""Fake-only full desktop release gates; never launch an engine or publish."""
from __future__ import annotations

import ast
import copy
import hashlib
import json
import os
from pathlib import Path
import subprocess
import shutil
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import full_optimization_package as full

COMMIT = "a" * 40
OPT_IN_PROFILE = {"profile": {"features": dict(full.FEATURES), "profile": "human-testing",
                            "human_testing": True, "reason": "human_testing_selected"},
           "runtime": {"mode": "rust", "native_available": True},
           "remote": {"backend": "rust"}, "admission": {"mode": "rust", "worker_limit": 1},
           "prepared": {"catalog_present": True, "mode": "auto", "node_policy": "lazy-source-v1"},
           "effects": {"requested": "heat_bolt"}}
PROFILE = {"profile": {"features": dict(full.DEFAULT_FEATURES), "profile": "legacy",
                       "human_testing": False, "reason": "default_legacy"},
           "runtime": {"mode": "legacy", "native_available": False},
           "remote": {"backend": "legacy"}, "admission": {"mode": "legacy", "requested": False},
           "prepared": {"catalog_present": True, "mode": "raw", "node_policy": "retain"},
           "effects": {"requested": "legacy"}}


def startup(value=None):
    return "RABBITLANDS_OPTIMIZATION_STARTUP " + json.dumps(PROFILE if value is None else value) + "\n"


def observation(platform="windows"):
    return {"policy": full.graphics.OBSERVATION_POLICY, "platform": platform,
            "rendering_method": "forward_plus" if platform == "windows" else "gl_compatibility",
            "rendering_driver": "d3d12" if platform == "windows" else "opengl3",
            "adapter_type": 4 if platform == "windows" else 0,
            "adapter_name": "Microsoft Basic Render Driver" if platform == "windows" else "llvmpipe (fixture)",
            "software_adapter": True, "detected_format_mask": 7, "resource_buffer_probe": True}


@pytest.fixture
def context(tmp_path, monkeypatch):
    repository = tmp_path / "source"
    project, stage = repository / "godot-client", tmp_path / "package"
    (project / "tools").mkdir(parents=True)
    (project / "tests").mkdir()
    (stage / "app").mkdir(parents=True)
    (stage / "app/RabbitLands.pck").write_bytes(b"final-pck-fixture")
    for name in ("test_optimization_profile.gd", "test_remote_presentation.gd", "test_native_resource_admission.gd",
                 "test_rust_spell_flights.gd", "test_rust_mounted_upper.gd"):
        (project / "tests" / name).write_bytes(b"# committed test fixture\n")
    (project / "tools/check_prepared_release.gd").write_bytes(b"# external final-PCK guard\n")
    godot = tmp_path / "tools/godot"
    godot.parent.mkdir()
    godot.write_bytes(b"verified-editor-fixture")
    graphics = {"platform": "windows", "rendering_method": "forward_plus", "rendering_driver": "d3d12",
                "display_driver": "windows", "gpu_index": 0, "command_prefix": [], "env": {}}
    monkeypatch.setattr(full.graphics, "prepare_graphics", lambda *args, **kwargs: graphics)
    budget = []
    build = full.FullOptimizationBuild(project, stage, godot, "windows", COMMIT,
        tmp_path / "optimization", tmp_path / "native-cache", lambda *args: budget.append(args))
    rows, required = [], {}
    for skip, quality in enumerate(("full", "half", "quarter")):
        group = []
        for kind, policy in (("scene", "retain"), ("world", "lazy-source-v1")):
            row = {"kind": kind, "source": "eloria-assets/" + kind + ".json", "node_policy": policy,
                   "texture_skip": skip, "source_digest": "b" * 64,
                   "entry_id": hashlib.sha256((quality + kind).encode()).hexdigest(),
                   "texture_token": "vram|" + quality + "|7|actual"}
            rows.append(row)
            group.append((kind, row["source"], policy))
        required[quality] = group
    index = project / "prepared-content/index.json"
    index.parent.mkdir()
    index.write_text(json.dumps({"entries": rows}))
    build.receipt.update(native={"source": {"source_digest": "c" * 64}},
                         prepared={"entries": len(rows), "required_entries": required},
                         prepared_export={"export": {"status": "complete"},
                                          "catalog_sha256": full.native.sha256(index)})
    build.save()
    return build, rows, budget


def final_engine(build, rows, reports, *, mutation=None):
    def run(argv, environment, log, timeout_seconds, **kwargs):
        editor = guard_editor(build)
        assert Path(argv[0]) == editor
        assert editor.is_file() and editor.read_bytes() == build.godot.read_bytes()
        assert argv[argv.index("--main-pack") + 1] == build.stage / "app/RabbitLands.pck"
        assert "--path" not in argv
        script = Path(argv[argv.index("--script") + 1])
        assert script == build.project / "tools/check_prepared_release.gd"
        assert not script.is_relative_to(build.stage)
        job = json.loads(Path(argv[-1]).read_text())
        quality = job["texture_quality"]
        selected = full.release_prepared_content.entries_for_quality({"entries": rows}, ("full", "half", "quarter").index(quality))
        assert job["expected_stage_root"] == str(build.stage)
        assert job["expected_stage_app"] == str(build.stage / "app")
        assert job["catalog_sha256"] == full.native.sha256(build.project / "prepared-content/index.json")
        assert job["required_entries"] == [{key: row[key] for key in
            ("kind", "source", "node_policy", "entry_id", "source_digest", "texture_token")} for row in selected]
        assert not Path(job["report"]).is_relative_to(build.stage)
        assert not Path(job["expected_user_directory"]).is_relative_to(build.stage)
        assert not Path(job["report"]).exists()
        assert all(Path(value).is_relative_to(build.root / "users") for value in environment.values())
        report = {"schema_version": 1, "status": "pass", "failures": [],
                  "catalog_sha256": job["catalog_sha256"], "catalog_entries": len(rows),
                  "entry_ids": [row["entry_id"] for row in selected], "entries": selected,
                  "texture_quality": quality, "stage_app": str(build.stage / "app"),
                  "project_root": str(build.stage / "app"), "graphics": observation(build.platform),
                  "resources": {"mesh_surfaces": 3, "multimesh_instances": 2, "textures": 2,
                                "animation_keys": 4, "skeleton_bones": 5, "collision_shapes": 1},
                  "nodes_before": 1, "nodes_after": 1,
                  "prepared": {"hits": len(selected), "consumed_entries": selected}}
        if mutation:
            mutation(report, build)
        Path(job["report"]).write_text(json.dumps(report))
        reports.append(job)
        return "PREPARED_RELEASE_CHECK " + json.dumps({"status": report["status"]})
    return run


def guard_editor(build):
    return build.stage / "app" / ("RabbitLands-release-guard-editor.exe" if build.platform == "windows"
                                   else "RabbitLands-release-guard-editor.x86_64")


def test_explicit_opt_in_startup_requires_exact_six_features_and_actual_backends():
    assert full.validate_startup(startup(OPT_IN_PROFILE), profile="human-testing") == OPT_IN_PROFILE
    for path, value in (("runtime", {"mode": "legacy", "native_available": False}),
                        ("remote", {"backend": "legacy"}),
                        ("admission", {"mode": "rust", "worker_limit": 2}),
                        ("prepared", {"catalog_present": False, "mode": "auto", "node_policy": "retain"}),
                        ("effects", {"requested": "legacy"})):
        candidate = copy.deepcopy(OPT_IN_PROFILE)
        candidate[path] = value
        with pytest.raises(ValueError):
            full.validate_startup(startup(candidate), profile="human-testing")
    changed = copy.deepcopy(OPT_IN_PROFILE)
    changed["profile"]["features"]["prepared_content"] = "raw"
    with pytest.raises(ValueError):
        full.validate_startup(startup(changed), profile="human-testing")


def test_ordinary_startup_requires_true_default_off_without_profile_override():
    assert full.validate_startup(startup()) == PROFILE
    for key, value in (("runtime", {"mode": "rust", "native_available": True}),
                       ("remote", {"backend": "rust"}), ("admission", {"mode": "rust"}),
                       ("prepared", {"catalog_present": True, "mode": "auto", "node_policy": "lazy-source-v1"}),
                       ("effects", {"requested": "heat_bolt"})):
        changed = copy.deepcopy(PROFILE)
        changed[key] = value
        with pytest.raises(ValueError):
            full.validate_startup(startup(changed))
    changed = copy.deepcopy(PROFILE)
    changed["profile"]["reason"] = "legacy_selected"
    with pytest.raises(ValueError):
        full.validate_startup(startup(changed))
    with pytest.raises(ValueError):
        full.validate_startup(startup(OPT_IN_PROFILE))
    with pytest.raises(ValueError):
        full.validate_startup(startup(), profile="human-testing")


@pytest.mark.parametrize("text", ["", "ordinary game opened\n", startup() + startup()])
def test_missing_or_duplicate_startup_receipt_is_not_proof(text):
    with pytest.raises(ValueError):
        full.validate_startup(text)


def test_final_pck_checks_all_qualities_exact_identities_and_isolated_jobs(context, monkeypatch):
    build, rows, _ = context
    reports = []
    before = build.stage_inventory()
    monkeypatch.setattr(build, "run_engine", final_engine(build, rows, reports))
    build.check_final_package()
    assert not guard_editor(build).exists()
    assert build.stage_inventory() == before
    assert [job["texture_quality"] for job in reports] == ["full", "half", "quarter"]
    assert len(build.receipt["prepared_checks"]) == 3
    assert build.receipt["status"] == "verified_before_signing"
    with pytest.raises(ValueError, match="incomplete"):
        build.proof()  # Final PCK success cannot substitute for ordinary startup.
    log = build.root / "ordinary.log"
    log.write_text(startup())
    build.record_startup(log)
    with pytest.raises(ValueError, match="incomplete"):
        build.proof()  # Ordinary off does not prove explicit opt-in works.
    opt_in_log = build.root / "opt-in.log"
    opt_in_log.write_text(startup(OPT_IN_PROFILE))
    build.record_startup(opt_in_log, profile="human-testing")
    proof = build.proof()
    assert proof["catalog_sha256"] == full.native.sha256(build.project / "prepared-content/index.json")
    assert proof["receipt_sha256"] == full.native.sha256(build.root / "full-optimizations.json")
    assert proof["commit"] == COMMIT and proof["platform"] == "windows"
    assert proof["default_profile"] == "legacy" and proof["default_features"] == full.DEFAULT_FEATURES
    assert proof["opt_in_profile"] == "human-testing" and proof["features"] == full.FEATURES
    assert proof["ordinary_startup_sha256"] != proof["opt_in_startup_sha256"]


def test_one_canonical_full_mip_world_scene_is_acquired_at_every_quality(context, monkeypatch):
    build, rows, _ = context
    scene = {"kind": "scene", "source": "godot-client/assets/world/interactives/storage.glb",
        "node_policy": "retain", "texture_skip": 0, "source_digest": "d" * 64,
        "entry_id": "e" * 64,
        "texture_token": full.release_prepared_content.FULL_MIP_WORLD_TOKEN + "formats=7|fixture"}
    rows.append(scene)
    for required in build.receipt["prepared"]["required_entries"].values():
        required.append((scene["kind"], scene["source"], "retain"))
    index = build.project / "prepared-content/index.json"
    index.write_text(json.dumps({"entries": rows}))
    build.receipt["prepared"]["entries"] = len(rows)
    build.receipt["prepared_export"]["catalog_sha256"] = full.native.sha256(index)
    reports = []
    monkeypatch.setattr(build, "run_engine", final_engine(build, rows, reports))
    build.check_final_package()
    assert len(reports) == 3
    assert all(scene["entry_id"] in {row["entry_id"] for row in report["required_entries"]} for report in reports)
    assert all(report["expected_entries"] == 3 for report in reports)


@pytest.mark.parametrize("problem", ["no-export", "wrong-coverage", "failed-report", "wrong-catalog", "missing-entry", "extra-entry", "stage-write",
    "reported-failures", "duplicate-entry", "wrong-quality", "wrong-stage"])
def test_final_pck_failure_never_makes_a_publishable_proof(context, monkeypatch, problem):
    build, rows, _ = context
    if problem == "no-export":
        build.receipt.pop("prepared_export")
    elif problem == "wrong-coverage":
        build.receipt["prepared"]["required_entries"]["full"] = []
    def mutation(report, owner):
        if problem == "failed-report":
            report["status"] = "failed"
        elif problem == "wrong-catalog":
            report["catalog_sha256"] = "f" * 64
        elif problem == "missing-entry":
            report["entry_ids"].pop()
        elif problem == "extra-entry":
            report["entry_ids"].append("f" * 64)
        elif problem == "stage-write":
            (owner.stage / "app/unexpected-user-file").write_bytes(b"must not ship")
        elif problem == "reported-failures":
            report["failures"] = ["actual resource mismatch"]
        elif problem == "duplicate-entry":
            report["entry_ids"].append(report["entry_ids"][0])
        elif problem == "wrong-quality":
            report["texture_quality"] = "different-job"
        elif problem == "wrong-stage":
            report["project_root"] = str(owner.project)
    monkeypatch.setattr(build, "run_engine", final_engine(build, rows, [], mutation=mutation))
    with pytest.raises(ValueError):
        build.check_final_package()
    assert not guard_editor(build).exists()
    assert build.receipt["status"] != "verified_before_signing"
    with pytest.raises(ValueError):
        build.proof()


def test_existing_guard_editor_is_preserved_and_never_launched(context, monkeypatch):
    build, _, _ = context
    editor = guard_editor(build)
    editor.write_bytes(b"not owned by this invocation")
    monkeypatch.setattr(build, "run_engine", lambda *a, **k: pytest.fail("existing editor must not launch"))
    with pytest.raises(ValueError, match="already contains"):
        build.check_final_package()
    assert editor.read_bytes() == b"not owned by this invocation"
    assert build.receipt["status"] != "verified_before_signing"


@pytest.mark.parametrize("platform", ["windows", "linux"])
def test_cross_volume_guard_copy_is_budgeted_verified_and_removed(context, monkeypatch, platform):
    build, rows, budget = context
    build.platform = platform
    actual = observation(platform)
    build.graphics.update(platform=platform, rendering_method=actual["rendering_method"],
                          rendering_driver=actual["rendering_driver"])
    copies = []
    original = full.shutil.copy2
    def copy(source, target):
        assert any("before temporary final-PCK editor" in phase and size == build.godot.stat().st_size
                   for phase, size in budget)
        assert Path(source) == build.godot and Path(target) == guard_editor(build)
        copies.append((source, target))
        return original(source, target)
    monkeypatch.setattr(full.os, "link", lambda *a, **k: (_ for _ in ()).throw(OSError("cross-volume fixture")))
    monkeypatch.setattr(full.shutil, "copy2", copy)
    monkeypatch.setattr(build, "run_engine", final_engine(build, rows, []))
    build.check_final_package()
    assert len(copies) == 1
    assert not guard_editor(build).exists()
    assert build.godot.read_bytes() == b"verified-editor-fixture"


def test_guard_copy_reservation_failure_prevents_materialization(context, monkeypatch):
    build, _, _ = context
    def exhausted(phase, upcoming_bytes):
        assert "before temporary final-PCK editor" in phase
        assert upcoming_bytes == build.godot.stat().st_size
        raise ValueError("fixture copy budget exhausted")
    build.budget_callback = exhausted
    monkeypatch.setattr(full.os, "link", lambda *a, **k: pytest.fail("budget refusal must precede linking"))
    monkeypatch.setattr(full.shutil, "copy2", lambda *a, **k: pytest.fail("budget refusal must precede copying"))
    with pytest.raises(ValueError, match="budget exhausted"):
        build.check_final_package()
    assert not guard_editor(build).exists()


def test_corrupt_temporary_guard_copy_never_launches_and_is_removed(context, monkeypatch):
    build, _, _ = context
    monkeypatch.setattr(full.os, "link", lambda *a, **k: (_ for _ in ()).throw(OSError("cross-volume fixture")))
    monkeypatch.setattr(full.shutil, "copy2", lambda source, target: Path(target).write_bytes(b"changed editor bytes"))
    monkeypatch.setattr(build, "run_engine", lambda *a, **k: pytest.fail("unverified editor must not launch"))
    with pytest.raises(ValueError, match="differs from verified tool"):
        build.check_final_package()
    assert not guard_editor(build).exists()
    assert build.godot.read_bytes() == b"verified-editor-fixture"


def test_final_engine_failure_cleans_temporary_editor_before_propagating(context, monkeypatch):
    build, _, _ = context
    def failed(argv, *args, **kwargs):
        assert Path(argv[0]) == guard_editor(build) and guard_editor(build).is_file()
        raise ValueError("fixture final-PCK engine failure")
    monkeypatch.setattr(build, "run_engine", failed)
    with pytest.raises(ValueError, match="final-PCK engine failure"):
        build.check_final_package()
    assert not guard_editor(build).exists()
    assert build.receipt["status"] != "verified_before_signing"


def test_native_payload_is_verified_before_staging_and_source_scan_is_guarded(context, monkeypatch):
    build, _, _ = context
    events = []
    payload = build.root / "fixture-payload"
    payload.mkdir()
    def prepare(repository, commit, platform, cache, out, work, check):
        assert repository == build.project.parent and commit == COMMIT and platform == "windows"
        events.append("verified-native")
        return {"payload": str(payload), "source": {"source_digest": "c" * 64}}
    def stage(source, repository, project, platform):
        assert events == ["verified-native"]
        assert source == payload and repository == build.project.parent
        events.append("stage-native")
        (project / "bin/client_runtime").mkdir(parents=True)
    monkeypatch.setattr(full.release_native_runtime, "prepare_runtime", prepare)
    monkeypatch.setattr(full.native, "stage_payload", stage)
    assert build.prepare_native() == payload
    assert events == ["verified-native", "stage-native"]
    assert (build.project / "bin/client_runtime/.gdignore").read_bytes() == b""


def test_failed_native_verification_never_stages_or_reaches_proof(context, monkeypatch):
    build, _, _ = context
    build.receipt.pop("native")
    monkeypatch.setattr(full.release_native_runtime, "prepare_runtime", lambda *a, **k: (_ for _ in ()).throw(ValueError("native identity mismatch")))
    monkeypatch.setattr(full.native, "stage_payload", lambda *a, **k: pytest.fail("failed payload must not be staged"))
    with pytest.raises(ValueError, match="native identity"):
        build.prepare_native()
    assert "native" not in build.receipt
    with pytest.raises(ValueError):
        build.proof()


def test_full_native_setup_uses_only_verified_handoff_after_sdk_retirement(context, monkeypatch):
    build, _, _ = context
    build.native_bootstrap = {"fixture": "same-process-only"}
    payload = build.root / "verified-payload"
    payload.mkdir()
    def handoff(repository, commit, platform, cache, output, bootstrap, budget):
        assert repository == build.project.parent and commit == COMMIT and platform == "windows"
        assert cache == build.cache and output == build.root / "runtime-payload"
        assert bootstrap is build.native_bootstrap
        return {"payload": str(payload), "prewarm_handoff": {"compiler_probe": False}}
    def stage(*args):
        (build.project / "bin/client_runtime").mkdir(parents=True)
    monkeypatch.setattr(full.release_native_runtime, "prepare_from_prewarm", handoff)
    monkeypatch.setattr(full.release_native_runtime, "prepare_runtime", lambda *a, **k: pytest.fail("SDK has retired"))
    monkeypatch.setattr(full.native, "stage_payload", stage)
    assert build.prepare_native() == payload
    assert build.receipt["native"]["prewarm_handoff"]["compiler_probe"] is False


def native_completion(argv):
    script = str(argv[argv.index("--script") + 1]).rsplit("/", 1)[-1]
    if script == "test_rust_mounted_upper.gd":
        mount = next(str(value).removeprefix("--mount=") for value in argv if str(value).startswith("--mount="))
        return "RUST_MOUNTED_PROFILE " + mount + "\nRUST_MOUNTED_POSE_CHECKS 42 failures=0\n"
    return {"test_optimization_profile.gd": "optimization profile: PASS\n",
            "test_remote_presentation.gd": "remote presentation tests: PASS\n",
            "test_native_resource_admission.gd": "native resource admission tests: PASS\n",
            "test_rust_spell_flights.gd": "Rust spell flights: PASS GD geometry cases=150 C++ cases=120\n"}[script]


def test_native_checks_require_actual_contract_and_all_five_supported_mounts(context, monkeypatch):
    build, _, _ = context
    calls = []
    def run(argv, *args, **kwargs):
        calls.append(argv)
        return native_completion(argv)
    monkeypatch.setattr(build, "run_engine", run)
    build.check_native()
    assert len(calls) == 9 and len(build.receipt["native_checks"]) == 9
    mounts = [str(value).removeprefix("--mount=") for argv in calls for value in argv if str(value).startswith("--mount=")]
    assert mounts == ["moor_pony", "golden_plains_horse", "crystalback_tortoise", "rabbit", "jadefeather_raptor"]
    assert all("--optimization-profile=legacy" in argv for argv in calls[1:])


@pytest.mark.parametrize("output", ["", "clean startup only\n", "SKIP actual work\n"])
def test_native_zero_exit_without_completion_never_proves_checks(context, monkeypatch, output):
    build, _, _ = context
    monkeypatch.setattr(build, "run_engine", lambda *args, **kwargs: output)
    with pytest.raises(ValueError):
        build.check_native()
    assert not build.receipt["native_checks"]


@pytest.mark.parametrize("fail", [False, True])
def test_local_native_jobs_have_independent_evidence_and_join_on_failure(context, monkeypatch, fail):
    from threading import Event, current_thread
    build, _, _ = context
    build.budget_callback = None
    build.parallel_checks = True
    monkeypatch.setattr(full.graphics, "local_render_workers", lambda *_: 2)
    primary, started, finished = current_thread(), Event(), Event()
    profiles = {}
    writer = build.save

    def save():
        assert current_thread() is primary
        writer()

    def run(argv, environment, log, timeout, *, working_directory):
        assert working_directory == build.project
        assert timeout == 300 and current_thread() is not primary
        assert log.parent == build.root / "native-checks"
        profile = build.root / "users" / log.stem
        assert set(environment.values()) == {str(profile)} and profile.is_dir()
        profiles[log.stem] = profile
        if log.stem == "profile":
            assert started.wait(10)
            if fail:
                return "SKIP"
        if log.stem == "remote":
            started.set()
            finished.set()
        return native_completion(argv)

    monkeypatch.setattr(build, "run_engine", run)
    monkeypatch.setattr(build, "save", save)
    if fail:
        with pytest.raises(ValueError, match="skipped"):
            build.check_native()
        assert finished.is_set() and not build.receipt["native_checks"]
    else:
        build.check_native()
        rows = json.loads((build.root / "full-optimizations.json").read_bytes())["native_checks"]
        assert [row["name"] for row in rows] == [
            "profile", "remote", "admission", "spell", "upper-moor_pony", "upper-golden_plains_horse",
            "upper-crystalback_tortoise", "upper-rabbit", "upper-jadefeather_raptor"]
        assert len(set(profiles.values())) == 9


@pytest.mark.parametrize("failure", [None, "native", "textures"])
def test_staged_texture_and_source_readers_both_finish_before_return(tmp_path, monkeypatch, failure):
    from threading import Event, current_thread
    from types import SimpleNamespace
    import package_client as package
    started, native_done, textures_done = Event(), Event(), Event()
    owner = current_thread()

    def native():
        assert current_thread() is owner
        assert started.wait(10)
        native_done.set()
        if failure == "native":
            raise RuntimeError("native")

    def staged(stage):
        assert stage == tmp_path and current_thread() is not owner
        started.set()
        assert native_done.wait(10)

    def loose(app):
        assert app == tmp_path / "app" and current_thread() is not owner
        textures_done.set()
        if failure == "textures":
            raise RuntimeError("textures")

    monkeypatch.setattr(package, "check_vram_textures", staged)
    monkeypatch.setattr(package, "check_loose_vram_textures", loose)
    deferred = SimpleNamespace(render_workers=lambda: 2, check_native=native)
    if failure:
        with pytest.raises(RuntimeError, match=failure):
            package.check_staged_graphics(tmp_path, tmp_path / "app", deferred_native=deferred)
    else:
        package.check_staged_graphics(tmp_path, tmp_path / "app", deferred_native=deferred)
    assert native_done.is_set() and textures_done.is_set()


@pytest.mark.parametrize("defer", [True, False])
def test_reduced_capacity_keeps_all_deferred_checks_serial(tmp_path, monkeypatch, defer):
    from threading import current_thread
    from types import SimpleNamespace
    import package_client as package
    owner, done = current_thread(), []

    def record(name):
        assert current_thread() is owner
        done.append(name)

    monkeypatch.setattr(package, "check_vram_textures", lambda stage: record("staged"))
    monkeypatch.setattr(package, "check_loose_vram_textures", lambda app: record("loose"))
    deferred = SimpleNamespace(render_workers=lambda: 1, check_native=lambda: record("native"))
    package.check_staged_graphics(tmp_path, tmp_path / "app", deferred_native=deferred if defer else None)
    assert done == (["native"] if defer else []) + ["staged", "loose"]


@pytest.mark.parametrize("fail", [False, True])
def test_parallel_qualities_use_distinct_profiles_and_join_before_editor_removal(context, monkeypatch, fail):
    from threading import Barrier, Event, current_thread
    build, rows, _ = context
    build.budget_callback = None
    build.parallel_checks = True
    monkeypatch.setattr(full.graphics, "local_render_workers", lambda *_: 4)
    owner, all_running, released = current_thread(), Barrier(3), Event()
    reports = []
    run = final_engine(build, rows, reports)
    save_receipt = build.save

    def save():
        assert current_thread() is owner
        save_receipt()

    def guard(argv, env, log, timeout):
        assert current_thread() is not owner and "--position" in argv
        assert log.parent == build.root / "prepared-checks"
        assert set(env.values()) == {str(build.root / "users" / ("prepared-" + log.stem))}
        assert env["TEMP"] == env["APPDATA"]
        all_running.wait(timeout=10)
        if log.stem == "full":
            released.set()
            if fail:
                raise RuntimeError("full quality failed")
        assert released.wait(10)
        return run(argv, env, log, timeout)

    monkeypatch.setattr(build, "run_engine", guard)
    monkeypatch.setattr(build, "save", save)
    if fail:
        with pytest.raises(RuntimeError, match="full quality failed"):
            build.check_final_package()
        assert build.receipt["status"] == "incomplete"
        assert not build.receipt["prepared_checks"]
        assert len(reports) == 2
    else:
        build.check_final_package()
        assert build.receipt["status"] == "verified_before_signing"
        assert [r["texture_quality"] for r in build.receipt["prepared_checks"]] == ["full", "half", "quarter"]
        assert len({r["expected_user_directory"] for r in reports}) == 3
    assert not guard_editor(build).exists()


def test_final_pack_requires_each_quality_even_if_the_plan_is_incomplete(context, monkeypatch):
    build, _, _ = context
    del build.receipt["prepared"]["required_entries"]["half"]
    monkeypatch.setattr(build, "run_engine", lambda *a, **k: pytest.fail("incomplete quality plan"))
    with pytest.raises(ValueError, match="every texture quality"):
        build.check_final_package()
    assert build.receipt["status"] == "incomplete"
    assert not guard_editor(build).exists()


@pytest.mark.parametrize("platform, cpus, memory, disk, expected", [
    ("windows", 8, 8, 4, True), ("linux", 8, 16, 8, False), ("windows", 4, 16, 8, False),
    ("windows", 8, 7, 12, False), ("windows", 16, 24, 3, False), ("windows", 16, None, 8, False),
])
def test_renderer_pair_requires_known_spare_capacity(tmp_path, monkeypatch, platform, cpus, memory, disk, expected):
    from types import SimpleNamespace
    graphics = full.graphics
    monkeypatch.setattr(graphics, "host_platform", lambda: platform)
    monkeypatch.setattr(graphics.os, "process_cpu_count", lambda: cpus, raising=False)
    monkeypatch.setitem(sys.modules, "psutil", None if memory is None else SimpleNamespace(
        virtual_memory=lambda: SimpleNamespace(available=memory * 1024**3)))
    monkeypatch.setattr(graphics.shutil, "disk_usage", lambda p: SimpleNamespace(
        free=(disk if p == tmp_path else 16) * 1024**3))
    assert (graphics.local_render_workers(tmp_path.parent, tmp_path) >= 2) is expected


@pytest.mark.parametrize("cpus,available,disk,workers", [
    (6, 16, 8, 1), (8, 9, 8, 2), (12, 9, 8, 2), (12, 10, 8, 3), (12, 16, 8, 3),
    (16, 11, 8, 3), (16, 12, 5, 3), (16, 12, 6, 4), (32, 32, 32, 4)])
def test_bounded_render_workers(tmp_path, monkeypatch, cpus, available, disk, workers):
    from types import SimpleNamespace
    graphics = full.graphics
    monkeypatch.setattr(graphics, "host_platform", lambda: "windows")
    monkeypatch.setattr(graphics.os, "process_cpu_count", lambda: cpus, raising=False)
    monkeypatch.setitem(sys.modules, "psutil", SimpleNamespace(
        virtual_memory=lambda: SimpleNamespace(available=available * 1024**3)))
    monkeypatch.setattr(graphics.shutil, "disk_usage", lambda _: SimpleNamespace(free=disk * 1024**3))
    assert graphics.local_render_workers(tmp_path) == workers


def test_mounted_positive_completion_requires_nonzero_work(context, monkeypatch):
    build, _, _ = context
    def run(argv, *args, **kwargs):
        return native_completion(argv).replace("CHECKS 42", "CHECKS 0")
    monkeypatch.setattr(build, "run_engine", run)
    with pytest.raises(ValueError, match="mounted"):
        build.check_native()
    assert all(not row["name"].startswith("upper-") for row in build.receipt["native_checks"])


def test_cook_proof_is_checked_before_accepting_generated_catalog(context, monkeypatch):
    build, _, _ = context
    calls = []
    monkeypatch.setattr(build, "run_engine", lambda *a, **k: calls.append(a))
    def prepare(project, stage, **kwargs):
        kwargs["run_cook"]({"argv": [build.godot, "--script", "cook.gd"], "environment": {"FIXTURE": "yes"},
                            "log": build.root / "cook.log", "timeout_seconds": 300})
        return {"catalog": str(build.project / "prepared-content/index.json"),
                "variants": [{"renderer": observation()}]}
    monkeypatch.setattr(full.release_prepared_content, "prepare_generation", prepare)
    assert build.prepare_content() == build.project / "prepared-content/index.json"
    assert len(calls) == 1
    assert build.receipt["prepared"]["graphics"][0]["status"] == "verified"


def intermediate_ready(build):
    (build.stage / ".eloria-package").write_text(COMMIT + "\n")
    digest = full.native.sha256(build.project / "prepared-content/index.json")
    build.receipt["prepared"].update(status="cooked_pending_final_export",
        selected_source_inputs_restored=True, index_sha256=digest)
    return {"index_sha256": digest}


def native_export(context, *, conflict=False, variant="full-retain"):
    import release_world_preparation as worlds
    build, _, _ = context
    build.budget_callback = None
    pack = build.stage / "app/RabbitLands.pck"
    (build.stage / "app/RabbitLands.exe").write_bytes(b"template")
    original = {"project.binary": full.pck_split.Source(data=b"settings"),
                "src/boot.gdc": full.pck_split.Source(data=b"script")}
    if conflict:
        original["Prepared-Content/OLD.res"] = full.pck_split.Source(data=b"foreign")
    full.pck_split.write_pack(pack, original, fmt=4, version=(4, 7, 2))
    first = build.first_export()
    assert first and first["sha256"] == full.pck_split.sha256(pack)
    root = build.project / "prepared-content"
    payloads = []
    for extension, data in (("res", b"material"), ("scn", b"scene")):
        sha = hashlib.sha256(data).hexdigest()
        target = root / variant / (sha + "." + extension)
        target.parent.mkdir(exist_ok=True)
        target.write_bytes(data)
        payloads.append({"path": "res://" + target.relative_to(build.project).as_posix(), "sha256": sha})
    full.write_json(root / "index.json", {"schema_version": full.prepared.SCHEMA, "policy": full.prepared.POLICY,
                    "entries": [{"payloads": payloads}, {"payloads": payloads[:1]}]})
    installed = dict(intermediate_ready(build), entries=2, payloads=2)
    key = "c" * 64
    world = {"compatibility": key, "catalog_sha256": "d" * 64}
    descriptor = build.project / worlds.DESCRIPTOR
    descriptor.parent.mkdir(parents=True)
    full.write_json(descriptor, {"schema": worlds.SCHEMA, "policy": worlds.POLICY,
                    "variants": {key: {"catalog": key + "/catalog.json", "sha256": world["catalog_sha256"]}}})
    full.write_json(build.project / worlds.BUILD_OWNER, {"project": str(build.project),
                    "schema": worlds.SCHEMA, "policy": worlds.POLICY, "descriptor_sha256": full.native.sha256(descriptor)})
    return build, pack, first, installed, world


def test_compose_only_verified_generated_entries(context):
    build, pack, first, installed, world = native_export(context)
    build.compose_prepared_export(installed, world, first)
    final = full.pck_split.read_pack(pack)
    assert final.read("project.binary") == b"settings" and final.read("src/boot.gdc") == b"script"
    assert final.read("data/maps/prepared-world.json") == (build.project / "data/maps/prepared-world.json").read_bytes()
    files = [p for p in (build.project / "prepared-content").rglob("*") if p.is_file()]
    assert len(files) == 3 and len(final.entries) == 6
    for path in files:
        assert final.read(path.relative_to(build.project).as_posix()) == path.read_bytes()
    proof = build.receipt["intermediate_export"]
    assert proof["sha256"] == first["sha256"] and proof["status"] == "composed_before_split"
    assert proof["final"]["sha256"] == full.pck_split.sha256(pack)
    assert proof["final"]["added"] == 4
    with pytest.raises(ValueError):
        build.compose_prepared_export(installed, world, first)


@pytest.mark.parametrize("fault", ["index", "payload", "foreign", "count", "variant", "descriptor", "owner",
                                    "pack", "binary", "marker", "overlap", "write", "disk", "uid"])
def test_compose_fails_closed_without_replacing_first_pack(context, monkeypatch, fault):
    import release_world_preparation as worlds
    build, pack, first, installed, world = native_export(
        context, conflict=fault == "overlap", variant="test-only" if fault == "variant" else "full-retain")
    root = build.project / "prepared-content"
    if fault == "index":
        (root / "index.json").write_bytes(b"{}")
    elif fault == "payload":
        next(root.rglob("*.res")).write_bytes(b"Material")
    elif fault == "foreign":
        (root / "extra.res").write_bytes(b"stray")
    elif fault == "count":
        installed["payloads"] += 1
    elif fault == "descriptor":
        world["catalog_sha256"] = "e" * 64
    elif fault == "owner":
        (build.project / worlds.BUILD_OWNER).write_bytes(b"{}")
    elif fault == "pack":
        full.pck_split.write_pack(pack, {"project.binary": full.pck_split.Source(data=b"other")},
                                 fmt=4, version=(4, 7, 2))
    elif fault == "binary":
        pack.with_suffix(".exe").write_bytes(b"replaced")
    elif fault == "marker":
        (build.project / ".prepared-cook-project.json").write_bytes(b"{}")
    elif fault == "write":
        def fail(path, *args, **kwargs):
            path.write_bytes(b"partial")
            raise full.pck_split.SplitError("disk write failed")
        monkeypatch.setattr(full.pck_split, "write_pack", fail)
    elif fault == "disk":
        from types import SimpleNamespace
        monkeypatch.setattr(full.shutil, "disk_usage", lambda path: SimpleNamespace(free=1))
    elif fault == "uid":
        monkeypatch.setattr(full.pck_split, "uid_paths", lambda p: {"uid://a": worlds.DESCRIPTOR})
    before = pack.read_bytes()
    others = set(pack.parent.iterdir())
    with pytest.raises(ValueError):
        build.compose_prepared_export(installed, world, first)
    assert pack.read_bytes() == before and set(pack.parent.iterdir()) == others
    assert "intermediate_export" not in build.receipt


def test_editor_export_fallback_for_unqualified_combinations(context):
    build, _, _ = context
    assert build.first_export() is None  # Storage-constrained runner.
    build.budget_callback = None
    build.platform = "linux"
    assert build.first_export() is None
    build.platform = "windows"
    (build.stage / "app/RabbitLands.exe").write_bytes(b"exe")
    for fmt, version in ((4, (4, 8, 0)), (3, (4, 7, 2))):
        full.pck_split.write_pack(build.stage / "app/RabbitLands.pck", {}, fmt=fmt, version=version)
        assert build.first_export() is None


def test_first_pack_retirement_keeps_proof_and_reserves_entire_final_pack(context):
    build, _, budget = context
    installed = intermediate_ready(build)
    pack = build.stage / "app/RabbitLands.pck"
    first_bytes, first_hash = pack.stat().st_size, full.native.sha256(pack)
    native_file = build.project / "prepared-content/native/test.res"
    native_file.parent.mkdir()
    native_file.write_bytes(b"compressed fixture payload")
    native_bytes = sum(p.stat().st_size for p in native_file.parent.parent.rglob("*") if p.is_file())
    build.retire_intermediate_pck(installed)
    assert not pack.exists()
    proof = build.receipt["intermediate_export"]
    assert proof["sha256"] == first_hash and proof["bytes"] == first_bytes
    assert proof["status"] == "retired_before_final_export"
    assert budget[-1] == ("optimizations: before final prepared export", first_bytes + native_bytes + 64 * 1024**2)
    assert native_file.read_bytes() == b"compressed fixture payload"


@pytest.mark.parametrize("condition", ["wrong-stage", "cook-incomplete", "inputs-unrestored", "runtime-marker", "catalog-change", "repeat"])
def test_first_pack_cannot_retire_until_exact_cook_install_and_ownership_pass(context, condition):
    build, _, _ = context
    installed = intermediate_ready(build)
    if condition == "wrong-stage":
        (build.stage / ".eloria-package").write_text("b" * 40)
    elif condition == "cook-incomplete":
        build.receipt["prepared"]["status"] = "incomplete"
    elif condition == "inputs-unrestored":
        build.receipt["prepared"]["selected_source_inputs_restored"] = False
    elif condition == "runtime-marker":
        (build.project / full.prepared.RUNTIME_IMPORT_MARKER).write_text("{}")
    elif condition == "catalog-change":
        (build.project / "prepared-content/index.json").write_text("changed")
    else:
        build.receipt["intermediate_export"] = {"status": "already_retired"}
    with pytest.raises(ValueError):
        build.retire_intermediate_pck(installed)
    assert (build.stage / "app/RabbitLands.pck").read_bytes() == b"final-pck-fixture"


def test_final_export_budget_failure_blocks_after_intermediate_retirement(context, monkeypatch):
    build, _, _ = context
    installed = intermediate_ready(build)
    def check(phase, allocation=0):
        if allocation:
            raise ValueError("insufficient final export capacity")
    monkeypatch.setattr(build, "check_budget", check)
    with pytest.raises(ValueError, match="final export"):
        build.retire_intermediate_pck(installed)
    assert not (build.stage / "app/RabbitLands.pck").exists()
    assert build.receipt["intermediate_export"]["status"] == "retired_before_final_export"


def scratch_retirement_ready(build):
    (build.stage / ".eloria-package").write_text(COMMIT + "\n")
    source = build.project / "prepared-content"
    generation = build.root / "prepared-work/generation/prepared-content"
    shutil.copytree(source, generation)
    build.receipt["prepared"].update(catalog=str(generation / "index.json"), selected_source_inputs_restored=True)
    build.receipt.update(status="verified_before_signing", ordinary_startup=PROFILE, opt_in_startup=OPT_IN_PROFILE)
    build.save()
    return source, generation


def test_prepared_scratch_retires_only_after_final_pack_proof_and_keeps_that_proof(context):
    build, _, budget = context
    source, generation = scratch_retirement_ready(build)
    proof = build.proof()
    pack_hash = full.native.sha256(build.stage / "app/RabbitLands.pck")
    build.retire_prepared_sources()
    assert not source.exists() and not generation.exists()
    assert build.proof() == proof
    assert full.native.sha256(build.stage / "app/RabbitLands.pck") == pack_hash
    saved = json.loads((build.root / "prepared-source-retirement.json").read_text())
    assert saved["proof"] == proof and saved["final_pck_sha256"] == pack_hash
    assert saved["status"] == "retired_after_final_pck_and_ordinary_startup_checks"
    assert saved["files"]["installed"]["index.json"]["sha256"] == proof["catalog_sha256"]
    assert budget[-1] == ("optimizations: prepared source scratch retired before archives and installer", 0)


@pytest.mark.parametrize("condition", ["incomplete", "wrong-owner", "wrong-catalog", "foreign-generation", "unrestored"])
def test_prepared_scratch_requires_final_qualification_and_exact_owned_catalog(context, condition):
    build, _, _ = context
    source, generation = scratch_retirement_ready(build)
    if condition == "incomplete":
        build.receipt["status"] = "incomplete"
    elif condition == "wrong-owner":
        (build.stage / ".eloria-package").write_text("b" * 40)
    elif condition == "wrong-catalog":
        (generation / "index.json").write_text("changed")
    elif condition == "foreign-generation":
        build.receipt["prepared"]["catalog"] = str(source / "index.json")
    else:
        build.receipt["prepared"]["selected_source_inputs_restored"] = False
    build.save()
    with pytest.raises(ValueError):
        build.retire_prepared_sources()
    assert source.is_dir() and generation.is_dir()


@pytest.mark.parametrize("failure", ["generation", "wrong-adapter", "missing-buffer"])
def test_cook_failure_cannot_be_recorded_as_accepted(context, monkeypatch, failure):
    build, _, _ = context
    build.receipt.pop("prepared")
    def prepare(*args, **kwargs):
        if failure == "generation":
            raise ValueError("failed fresh cook")
        value = observation()
        value["adapter_name" if failure == "wrong-adapter" else "resource_buffer_probe"] = "Hardware GPU" if failure == "wrong-adapter" else False
        return {"catalog": "must-not-return", "variants": [{"renderer": value}]}
    monkeypatch.setattr(full.release_prepared_content, "prepare_generation", prepare)
    with pytest.raises(ValueError):
        build.prepare_content()
    assert "prepared" not in build.receipt
    with pytest.raises(ValueError):
        build.proof()


def test_package_call_order_dominates_the_first_signing_and_upload_boundary():
    """Guard the actual public entrypoint, not a test-only copy of its pipeline."""
    source = Path(full.__file__).with_name("package_client.py").read_text(encoding="utf-8")
    tree = ast.parse(source)
    main = next(node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name == "_main")
    public = next(node for node in tree.body if isinstance(node, ast.FunctionDef) and node.name == "main")
    assert any(isinstance(node, ast.Call) and ast.unparse(node.func) == "_main" for node in ast.walk(public))
    calls = {}
    for node in ast.walk(main):
        if isinstance(node, ast.Call):
            name = ast.unparse(node.func)
            calls.setdefault(name, []).append(node.lineno)
    sequence = ["optimization.prepare_native", "optimization.check_native", "optimization.prepare_content",
                "optimization.record_export", "optimization.record_startup", "optimization.check_final_package",
                "optimization.proof", "client_release.publish_artifacts"]
    assert all(name in calls for name in sequence)
    assert [min(calls[name]) for name in sequence] == sorted(min(calls[name]) for name in sequence)
    assert len(calls["optimization.record_startup"]) == 2
    assert max(calls["optimization.record_startup"]) < min(calls["optimization.check_final_package"])
    opt_in = [node for node in ast.walk(main) if isinstance(node, ast.Call) and ast.unparse(node.func) == "smoke_launch"
              and any(keyword.arg == "optimization_profile" and isinstance(keyword.value, ast.Constant)
                      and keyword.value.value == "human-testing" for keyword in node.keywords)]
    assert len(opt_in) == 1
    # Archive/install paths are downstream of the same pre-publication gates.
    for name in ("make_zip", "make_tarball", "make_online_installer", "make_installer"):
        assert min(calls["optimization.proof"]) < min(calls[name])


@pytest.mark.parametrize("field,value", [("status", "pending"), ("commit", "b" * 40),
    ("platform", "linux"), ("entries", 0), ("entries", True), ("receipt_sha256", "not-sha"),
    ("native_source_digest", ""), ("coverage_sha256", "f" * 63), ("policy", "rl-full-optimization-package-v1"),
    ("default_profile", "human-testing"), ("opt_in_profile", "legacy"), ("default_features", dict(full.FEATURES)),
    ("ordinary_startup_sha256", ""), ("opt_in_startup_sha256", "not-sha")])
def test_unverified_or_wrong_identity_proof_is_rejected(field, value):
    proof = {"policy": full.POLICY, "status": "verified_before_signing", "commit": COMMIT,
             "platform": "windows", "features": dict(full.FEATURES), "entries": 6,
             "default_features": dict(full.DEFAULT_FEATURES), "default_profile": "legacy", "opt_in_profile": "human-testing",
             **{name: "c" * 64 for name in ("receipt_sha256", "native_source_digest", "catalog_sha256", "coverage_sha256",
                                           "ordinary_startup_sha256", "opt_in_startup_sha256")}}
    assert full.validate_proof(proof, COMMIT, "windows") == proof
    proof[field] = value
    with pytest.raises(ValueError):
        full.validate_proof(proof, COMMIT, "windows")


@pytest.mark.parametrize("profile", [None, "human-testing"])
def test_packaged_smoke_uses_no_default_override_and_separate_explicit_opt_in(tmp_path, monkeypatch, profile):
    import package_client as package
    stage = tmp_path / "package"
    app, logs = stage / "app", tmp_path / "logs"
    app.mkdir(parents=True)
    logs.mkdir()
    (app / "RabbitLands.exe").write_bytes(b"fixture; never executed")
    monkeypatch.setenv("RABBITLANDS_OPTIMIZATION_PROFILE", "human-testing")
    monkeypatch.setenv("RABBITLANDS_CLIENT_RUNTIME", "rust")
    monkeypatch.setenv("GH_TOKEN", "fixture-not-a-secret")
    calls = []
    def launch(binary, arguments, log, **kwargs):
        assert binary == app / "RabbitLands.exe"
        assert all(key not in kwargs["env"] for key in
                   ("RABBITLANDS_OPTIMIZATION_PROFILE", "RABBITLANDS_CLIENT_RUNTIME", "GH_TOKEN"))
        assert Path(kwargs["env"]["APPDATA"]).is_dir()
        calls.append((arguments, log, kwargs["env"]["APPDATA"]))
        return "fixture startup\n"
    monkeypatch.setattr(package, "run_godot", launch)
    name = "smoke.log" if profile is None else "smoke-human-testing.log"
    package.smoke_launch(app, logs, {"preset": "Windows Desktop", "binary": "RabbitLands.exe"},
        clean_feature_environment=True, optimization_profile=profile, log_name=name)
    assert calls[0][0] == ["--headless", "--quit-after", "600", *([] if profile is None else
                            ["--", "--optimization-profile=human-testing"])]
    assert calls[0][1] == logs / name
    assert not Path(calls[0][2]).exists()


def test_engine_failure_stops_only_owned_child_and_filters_secrets(context, monkeypatch):
    build, _, _ = context
    stopped, environments = [], []
    class Child:
        pid, returncode = 12345, None
        def poll(self):
            return self.returncode
        def wait(self, timeout):
            raise subprocess.TimeoutExpired("fixture-owned", timeout)
    child = Child()
    def popen(command, **kwargs):
        environments.append(kwargs["env"])
        assert "--rendering-driver" in command and "d3d12" in command
        return child
    monkeypatch.setenv("CLIENT_UPDATE_SIGNING_KEY", "fixture-private-key")
    monkeypatch.setenv("GITHUB_TOKEN", "fixture-token")
    monkeypatch.setenv("RABBITLANDS_REMOTE_PRESENTATION", "inherited-setting")
    monkeypatch.setattr(full.subprocess, "Popen", popen)
    monkeypatch.setattr(full, "stop_owned", lambda owner: stopped.append(owner))
    monkeypatch.setattr(full.time, "monotonic", iter((0, 500)).__next__)
    with pytest.raises(ValueError, match="timed out"):
        build.run_engine([build.godot, "--script", "fixture.gd"], {"RABBITLANDS_CLIENT_RUNTIME": "rust"},
                         build.root / "owned.log", 1)
    assert stopped == [child]
    assert all(key not in environments[0] for key in ("CLIENT_UPDATE_SIGNING_KEY", "GITHUB_TOKEN", "RABBITLANDS_REMOTE_PRESENTATION"))
    assert environments[0]["RABBITLANDS_CLIENT_RUNTIME"] == "rust"


@pytest.mark.parametrize("bad_log", ["ERROR: render failure\n", "SCRIPT ERROR: failed\n", "ObjectDB instances leaked at exit\n"])
def test_exit_zero_with_engine_or_shutdown_error_rejects(context, monkeypatch, bad_log):
    build, _, _ = context
    class Child:
        pid, returncode = 12345, 0
        def poll(self):
            return 0
    def popen(command, **kwargs):
        Path(command[command.index("--log-file") + 1]).write_text(bad_log)
        return Child()
    monkeypatch.setattr(full.subprocess, "Popen", popen)
    with pytest.raises(ValueError, match="diagnostic"):
        build.run_engine([build.godot, "--script", "fixture.gd"], {}, build.root / "error.log", 30)


def test_timeout_cleanup_targets_the_owned_process_handle_only(monkeypatch):
    actions = []
    class Child:
        pid, code = 67890, None
        def poll(self):
            return self.code
        def terminate(self):
            actions.append(("terminate", self.pid))
        def wait(self, timeout):
            if timeout == 5:
                raise subprocess.TimeoutExpired("owned-fixture", timeout)
            self.code = 0
            actions.append(("wait", self.pid))
        def kill(self):
            actions.append(("kill", self.pid))
    child = Child()
    with monkeypatch.context() as patch:
        patch.setattr(full.os, "name", "nt")
        full.stop_owned(child)
    assert actions == [("terminate", 67890), ("kill", 67890), ("wait", 67890)]
