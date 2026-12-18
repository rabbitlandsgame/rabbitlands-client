"""Fake-only desktop native release checks; no compiler, network or engine."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

PROJECT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT / "tools"))
import build_client_runtime as build
import release_native_runtime as release
import client_runtime_package as package
import linux_native_baseline
from test_linux_abi import elf_with_versions

COMMIT = "a" * 40


def blob(data):
    return hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()


def toolchain(platform="windows"):
    return {"policy": build.BUILD_POLICY, "rustc": "rustc 1.99.1 (fixture 2026-01-01)",
            "rust_host": build.HOST_TARGETS[platform], "cargo": "cargo 1.99.1 (fixture)",
            "cmake": "cmake version 4.1.2", "ninja": "1.13.1", "compiler": "MSVC fixture x64" if platform == "windows" else "g++ fixture",
            "compiler_path": "cl.exe" if platform == "windows" else "/usr/bin/g++", "generator": "Ninja"}


class NativeReleaseTests(unittest.TestCase):
    def fixture(self, root):
        repository = root / "selected"
        files = {package.NATIVE_PATH / "src/client_runtime.cpp": b"// adapter\n",
                 package.NATIVE_PATH / "core/src/lib.rs": b"pub const ABI: u32 = 1;\n",
                 package.NATIVE_PATH / "CMakeLists.txt": b"project(runtime)\n",
                 package.NATIVE_PATH / "client_runtime.gdextension.in": b"[configuration]\nentry_symbol=\"fixture\"\n"}
        files.update({path: b"// external math\n" for path in package.EXTERNAL_SOURCE_INPUTS})
        files.update({path: b"# selected helper\n" for path in release.BUILD_TOOLS})
        for relative, data in files.items():
            path = repository / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        tree = "\0".join("100644 blob " + blob(data) + "\t" + path.as_posix()
                         for path, data in files.items()) + "\0"
        def git_output(command, *args, **kwargs):
            if "ls-tree" in command:
                return tree
            if "rev-parse" in command:
                return COMMIT
            self.fail("unexpected external command: " + str(command))
        return repository, git_output

    def payload(self, directory, repository, platform, actual):
        directory.mkdir(parents=True, exist_ok=True)
        if platform == "windows":
            data = bytearray(128)
            data[:2] = b"MZ"
            struct.pack_into("<I", data, 60, 64)
            data[64:68] = b"PE\0\0"
            struct.pack_into("<H", data, 68, 0x8664)
            struct.pack_into("<H", data, 88, 0x20B)
        else:
            data = elf_with_versions("GLIBC_2.31")
        library = directory / package.LIBRARIES[platform]
        library.write_bytes(data)
        descriptor = directory / "client_runtime.gdextension"
        descriptor.write_bytes((repository / package.NATIVE_PATH / "client_runtime.gdextension.in").read_bytes())
        (directory / ".gdignore").write_bytes(b"")
        manifest = {"schema": 1, "abi": package.ABI, "engine_major": 4, "engine_minor": 7,
                    "platform": platform, "architecture": "x86_64", "library": library.name,
                    "rustc": actual["rustc"], "cargo": actual["cargo"], "build": actual,
                    "godot_cpp_revision": build.GODOT_CPP_REVISION,
                    "source_digest": package.source_digest(repository), "library_sha256": package.sha256(library),
                    "descriptor_sha256": package.sha256(descriptor)}
        (directory / "runtime-manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        return manifest

    def test_key_needs_only_selected_git_tree_not_materialized_inputs_or_head(self):
        with tempfile.TemporaryDirectory() as temporary:
            repository, git = self.fixture(Path(temporary))
            with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())):
                first = release.release_cache_key(repository, COMMIT, "windows")
                # Tool-only checkout may lack every runtime/asset source file.
                import shutil
                shutil.rmtree(repository / package.NATIVE_PATH)
                second = release.release_cache_key(repository, COMMIT, "windows")
            self.assertEqual(first, second)
            self.assertTrue(first["requires_materialized_verification"])

    def test_materialized_source_checks_actual_blob_bytes_and_missing_or_extra_inputs(self):
        for mutation in ("modified", "missing", "extra"):
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as temporary:
                repository, git = self.fixture(Path(temporary))
                path = repository / package.NATIVE_PATH / "src/client_runtime.cpp"
                if mutation == "modified":
                    path.write_bytes(b"changed")
                elif mutation == "missing":
                    path.unlink()
                else:
                    (path.parent / "untracked.cpp").write_bytes(b"new")
                with mock.patch.object(build, "output", side_effect=git), self.assertRaisesRegex(ValueError, "input"):
                    release.source_identity(repository, COMMIT)

    def test_unrelated_generated_import_does_not_invalidate_selected_native_source(self):
        with tempfile.TemporaryDirectory() as temporary:
            repository, git = self.fixture(Path(temporary))
            (repository / "godot-client/generated.import").write_bytes(b"unrelated generated data")
            with mock.patch.object(build, "output", side_effect=git):
                verified = release.source_identity(repository, COMMIT)
            self.assertEqual(verified["selected_commit"], COMMIT)

    def test_wrong_head_and_uncommitted_external_or_helper_bytes_reject(self):
        with tempfile.TemporaryDirectory() as temporary:
            repository, git = self.fixture(Path(temporary))
            with mock.patch.object(build, "output", return_value="b" * 40), self.assertRaisesRegex(ValueError, "HEAD"):
                release.source_identity(repository, COMMIT)
            for relative in (package.EXTERNAL_SOURCE_INPUTS[0], release.BUILD_TOOLS[0]):
                path = repository / relative
                original = path.read_bytes()
                path.write_bytes(b"modified selected input")
                with mock.patch.object(build, "output", side_effect=git), self.assertRaisesRegex(ValueError, "Git blob"):
                    release.source_identity(repository, COMMIT)
                path.write_bytes(original)

    def test_key_changes_with_platform_toolchain_pin_source_and_helper_blobs(self):
        source = {"selected_commit": COMMIT, "input_blob_digest": "1", "input_count": 9, "build_tools": {"helper": "2"}}
        first = release.cache_identity(source, "windows", toolchain())
        same = dict(source, selected_commit="b" * 40)
        self.assertEqual(release.cache_key(first), release.cache_key(release.cache_identity(same, "windows", toolchain())))
        variants = [release.cache_identity(source, "linux", toolchain("linux")),
                    release.cache_identity(dict(source, input_blob_digest="changed"), "windows", toolchain()),
                    release.cache_identity(dict(source, build_tools={"helper": "changed"}), "windows", toolchain()),
                    release.cache_identity(source, "windows", dict(toolchain(), compiler="new compiler"))]
        self.assertEqual(len({release.cache_key(first), *(release.cache_key(value) for value in variants)}), 5)

    def test_prepare_builds_then_reuses_only_verified_payload_and_cleans_owned_scratch(self):
        for platform in ("windows", "linux"):
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                repository, git = self.fixture(root)
                actual = toolchain(platform)
                budget = []
                def fake_build(args, target, env, identity, checkpoint=None):
                    self.assertEqual(target, platform)
                    self.assertTrue(args.build_root.is_relative_to(root / "work"))
                    self.assertTrue(args.dependency_dir.is_relative_to(root / "work"))
                    (args.build_root / "bounded-target").mkdir(parents=True)
                    return self.payload(args.out, repository, target, identity)
                def fake_baseline(repo, commit, work, *, jobs, run):
                    self.assertEqual(repo, repository)
                    self.assertEqual(commit, COMMIT)
                    self.assertTrue(work.is_relative_to(root / "work"))
                    payload = work / "native-payload"
                    self.payload(payload, repo, "linux", actual)
                    return payload
                with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, actual)), mock.patch.object(build, "build_payload", side_effect=fake_build) as called, mock.patch.object(linux_native_baseline, "build", side_effect=fake_baseline) as baseline:
                    first = release.prepare_runtime(repository, COMMIT, platform, root / "cache", root / "out1", root / "work", lambda label, upcoming_bytes=0: budget.append((label, upcoming_bytes)))
                    second = release.prepare_runtime(repository, COMMIT, platform, root / "cache", root / "out2", root / "work", lambda *args, **kwargs: None)
                self.assertEqual(called.call_count, int(platform == "windows"))
                self.assertEqual(baseline.call_count, int(platform == "linux"))
                self.assertFalse(first["cache_hit"])
                self.assertTrue(second["cache_hit"])
                self.assertEqual(second["workspace_budget"]["status"], "not_created")
                self.assertIsNone(second["workspace_budget"]["observed_peak_workspace_bytes"])
                self.assertTrue(first["scratch_cleaned"])
                self.assertTrue(first["workspace_budget"]["measured_before_cleanup"])
                self.assertGreater(first["workspace_budget"]["observed_peak_workspace_bytes"], 0)
                self.assertEqual(list((root / "work").iterdir()), [])
                self.assertEqual(first["verification"]["files"], second["verification"]["files"])
                self.assertTrue(any(size == release.BUILD_RESERVE_BYTES for _, size in budget))

    def test_same_run_native_artifact_is_fresh_and_reverified_on_each_platform(self):
        import desktop_release_ci as ci
        for platform in ("windows", "linux"):
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                repository, git = self.fixture(root)
                actual = toolchain(platform)

                def windows(args, target, env, identity, checkpoint=None):
                    return self.payload(args.out, repository, target, identity)

                def linux(repo, commit, work, *, jobs, run):
                    self.payload(work / "payload", repo, "linux", actual)
                    return work / "payload"

                with mock.patch.object(build, "output", side_effect=git), \
                        mock.patch.object(release, "tool_context", return_value=({}, actual)), \
                        mock.patch.object(build, "build_payload", side_effect=windows) as win, \
                        mock.patch.object(linux_native_baseline, "build", side_effect=linux) as lin:
                    ci.native_artifact(repository, COMMIT, platform, root, "1234")
                    self.assertEqual((win.call_count, lin.call_count), (int(platform == "windows"), int(platform == "linux")))
                    folder = root / f"native-{platform}"
                    self.assertEqual({p.name for p in folder.iterdir()}, {"native.json", "payload"})
                    digest = ci.tree_digest(folder)
                    consumer = root / "other-runner"
                    copy = consumer / folder.name
                    shutil.copytree(folder, copy)

                    def check(expected=digest):
                        return ci.verified_native(repository, COMMIT, platform, consumer, "1234", expected)

                    self.assertEqual(check(), copy / "payload")
                    self.assertEqual(win.call_count + lin.call_count, 1)
                    with self.assertRaisesRegex(ci.CiError, "producer"):
                        check("f" * 64)
                    record_path = copy / "native.json"
                    original = record_path.read_bytes()
                    record = json.loads(original)
                    for edit in ({"platform": "other"}, {"cache_hit": True}, {"run_id": "2345"},
                                 {"commit": "c" * 40}, {"source": {}}, {"verification": {}}):
                        record_path.write_text(json.dumps({**record, **edit}))
                        with self.assertRaises(ci.CiError):
                            check(ci.tree_digest(copy))
                    record_path.write_bytes(original)
                    library = copy / "payload" / package.LIBRARIES[platform]
                    library.write_bytes(library.read_bytes() + b"changed")
                    with self.assertRaisesRegex(ci.CiError, "producer"):
                        check()
                    with self.assertRaisesRegex(ci.CiError, "verification"):
                        check(ci.tree_digest(copy))

    def test_corrupt_restored_cache_fails_without_rebuild_or_output(self):
        for mutation in ("library", "receipt", "extra"):
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                repository, git = self.fixture(root)
                with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload", side_effect=lambda args, target, env, actual, **kwargs: self.payload(args.out, repository, target, actual)):
                    first = release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out1", root / "work", lambda *a, **k: None)
                entry = root / "cache" / first["cache_key"]
                if mutation == "library":
                    (entry / "payload/client_runtime.dll").write_bytes(b"corrupt")
                elif mutation == "receipt":
                    (entry / "cache-record.json").write_text("{}")
                else:
                    (entry / "unknown").write_bytes(b"unknown")
                with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload") as build_again, self.assertRaises(ValueError):
                    release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out2", root / "work", lambda *a, **k: None)
                build_again.assert_not_called()
                self.assertFalse((root / "out2").exists())

    def test_failed_build_cleans_only_owned_scratch_and_never_publishes_cache(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, git = self.fixture(root)
            sibling = root / "work/unrelated"
            sibling.mkdir(parents=True)
            with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload", side_effect=RuntimeError("fixture compile failed")), self.assertRaisesRegex(RuntimeError, "compile failed"):
                release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out", root / "work", lambda *a, **k: None)
            self.assertEqual(list((root / "work").iterdir()), [sibling])
            self.assertEqual(list((root / "cache").iterdir()), [])
            with self.assertRaisesRegex(ValueError, "unowned"):
                release.remove_owned_work(sibling, root / "work")

    def test_budget_refusal_does_not_start_build_or_create_output(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, git = self.fixture(root)
            def exhausted(label, upcoming_bytes=0):
                raise ValueError("fixture disk budget exhausted")
            with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload") as called, self.assertRaisesRegex(ValueError, "disk budget"):
                release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out", root / "work", exhausted)
            called.assert_not_called()
            self.assertFalse((root / "out").exists())
            self.assertFalse((root / "work").exists())

    def test_observed_workspace_over_reservation_fails_and_still_cleans(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, git = self.fixture(root)
            checkpoints = []
            def fake_build(args, target, env, actual, checkpoint=None):
                checkpoint("fixture compiler running")
            with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload", side_effect=fake_build), mock.patch.object(release, "workspace_bytes", return_value=release.BUILD_RESERVE_BYTES + 1), self.assertRaisesRegex(ValueError, "3 GiB"):
                release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out", root / "work", lambda label, **kwargs: checkpoints.append(label))
            self.assertIn("fixture compiler running", checkpoints)
            self.assertIn("native peak before scratch cleanup", checkpoints)
            self.assertEqual(list((root / "work").iterdir()), [])
            self.assertFalse((root / "out").exists())

    def test_copied_output_is_reverified_and_cannot_be_accepted_after_corruption(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, git = self.fixture(root)
            with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload", side_effect=lambda args, target, env, actual, **kwargs: self.payload(args.out, repository, target, actual)):
                release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out1", root / "work", lambda *a, **k: None)
            original = release.shutil.copytree
            def corrupt_copy(source, destination, *args, **kwargs):
                result = original(source, destination, *args, **kwargs)
                if Path(destination) == root / "out2":
                    (Path(destination) / "client_runtime.dll").write_bytes(b"changed during output materialization")
                return result
            with mock.patch.object(build, "output", side_effect=git), mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(release.shutil, "copytree", side_effect=corrupt_copy), self.assertRaisesRegex(ValueError, "checksum"):
                release.prepare_runtime(repository, COMMIT, "windows", root / "cache", root / "out2", root / "work", lambda *a, **k: None)

    def test_overlapping_cleanup_roots_reject_before_external_work(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, _ = self.fixture(root)
            with mock.patch.object(release, "source_identity") as queried, self.assertRaisesRegex(ValueError, "disjoint"):
                release.prepare_runtime(repository, COMMIT, "windows", root / "work/cache", root / "out", root / "work", lambda *a, **k: None)
            queried.assert_not_called()

    def test_cleanup_retry_is_limited_to_owned_read_only_git_file(self):
        with tempfile.TemporaryDirectory() as temporary:
            parent = Path(temporary)
            owned = parent / "rl-native-fixture"
            owned.mkdir()
            (owned / ".rl-native-work.json").write_text(json.dumps({"path": str(owned.resolve())}))
            packed = owned / "pack.idx"
            packed.write_bytes(b"owned git pack")
            retried = mock.Mock()
            def fake_rmtree(directory, onexc=None):
                onexc(retried, packed, PermissionError("fixture readonly"))
                with self.assertRaisesRegex(ValueError, "escaped"):
                    onexc(retried, parent / "unrelated", PermissionError("outside"))
            with mock.patch.object(release.shutil, "rmtree", side_effect=fake_rmtree):
                release.remove_owned_work(owned, parent)
            retried.assert_called_once_with(packed)

    def test_manifest_provenance_descriptor_and_binary_architecture_are_verified(self):
        for mutation in ("revision", "rust", "compiler", "descriptor", "architecture"):
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                repository, _ = self.fixture(root)
                actual = toolchain()
                payload = root / "payload"
                manifest = self.payload(payload, repository, "windows", actual)
                identity = release.cache_identity({}, "windows", actual)
                if mutation in {"revision", "rust", "compiler"}:
                    manifest[{"revision": "godot_cpp_revision", "rust": "rustc", "compiler": "build"}[mutation]] = "bad"
                elif mutation == "descriptor":
                    (payload / "client_runtime.gdextension").write_bytes(b"changed")
                    manifest["descriptor_sha256"] = package.sha256(payload / "client_runtime.gdextension")
                else:
                    binary = bytearray((payload / "client_runtime.dll").read_bytes())
                    struct.pack_into("<H", binary, 68, 0xAA64)
                    (payload / "client_runtime.dll").write_bytes(binary)
                    manifest["library_sha256"] = package.sha256(payload / "client_runtime.dll")
                (payload / "runtime-manifest.json").write_text(json.dumps(manifest))
                with self.assertRaises(ValueError):
                    release.verify_release_payload(payload, repository, "windows", identity)


class NativeBuilderTests(unittest.TestCase):
    def test_subprocess_checks_budget_while_running_and_after_completion(self):
        child = mock.Mock()
        child.wait.side_effect = [build.subprocess.TimeoutExpired("fixture", 5), 0]
        checkpoints = []
        with mock.patch.object(build.subprocess, "Popen", return_value=child), mock.patch.object(build, "stop_owned_child") as stopped:
            build.run(["fixture", "--compile"], checkpoint=checkpoints.append, label="C++")
        self.assertEqual(checkpoints, ["C++ before start", "C++ running", "C++ completed"])
        self.assertEqual(child.wait.call_args_list, [mock.call(timeout=5), mock.call(timeout=5)])
        stopped.assert_not_called()

    def test_budget_failure_stops_exact_owned_child_and_propagates(self):
        child = mock.Mock()
        child.wait.side_effect = build.subprocess.TimeoutExpired("fixture", 5)
        def budget(label):
            if label.endswith("running"):
                raise ValueError("fixture budget exhausted during compilation")
        with mock.patch.object(build.subprocess, "Popen", return_value=child), mock.patch.object(build, "stop_owned_child") as stopped, self.assertRaisesRegex(ValueError, "during compilation"):
            build.run(["fixture"], checkpoint=budget)
        stopped.assert_called_once_with(child)

    def test_workspace_sample_skips_a_file_the_running_build_removes(self):
        # The budget sample walks the workspace while cargo still writes it. A local replay of the
        # ci content leg failed on a temporary object cargo deleted between the listing and the stat
        # (FileNotFoundError on ...\examples\digest_bench.<hash>.rcgu.o during "native Rust tests").
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "debug/examples").mkdir(parents=True)
            (root / "debug/examples/kept.rlib").write_bytes(b"12345")
            (root / "debug/examples/temp.rcgu.o").write_bytes(b"x" * 1000)
            walk = os.walk

            def walk_then_remove(top, *args, **kwargs):
                for folder, folders, files in walk(top, *args, **kwargs):
                    if "temp.rcgu.o" in files:
                        (Path(folder) / "temp.rcgu.o").unlink()  # removed after the listing
                    yield folder, folders, files

            with mock.patch.object(release.os, "walk", side_effect=walk_then_remove):
                self.assertEqual(release.workspace_bytes(root), 5)
            self.assertEqual(release.workspace_bytes(root), 5)

    def test_nonzero_child_exit_cannot_be_accepted_by_budget_wrapper(self):
        child = mock.Mock()
        child.wait.return_value = 17
        with mock.patch.object(build.subprocess, "Popen", return_value=child), mock.patch.object(build, "stop_owned_child"), self.assertRaises(build.subprocess.CalledProcessError) as error:
            build.run(["fixture"], checkpoint=lambda label: None)
        self.assertEqual(error.exception.returncode, 17)

    def test_windows_stop_uses_only_owned_pid_tree_and_reaps(self):
        child = mock.Mock(pid=123456)
        child.poll.side_effect = [None, 0]
        with mock.patch.object(build.subprocess, "run") as terminate:
            build.stop_owned_child(child, system="nt")
        self.assertEqual(terminate.call_args.args[0], ["taskkill", "/PID", "123456", "/T", "/F"])
        child.wait.assert_called_once_with(timeout=15)

    def test_intel_macos_local_builder_is_preserved_but_not_release_target(self):
        with mock.patch.object(build.platform, "system", return_value="Darwin"), mock.patch.object(build.platform, "machine", return_value="x86_64"):
            self.assertEqual(build.host_platform(), "macos")
        with self.assertRaisesRegex(ValueError, "Windows and Linux only"):
            release.tool_context("macos")

    def test_environment_is_child_only_and_removes_unbound_build_overrides(self):
        original = {"PATH": "fixture", "RUSTFLAGS": "-C danger", "CARGO_TARGET_X_LINKER": "bad", "CMAKE_GENERATOR": "old", "CXX": "wrong", "KEEP": "yes",
                    "CARGO_BUILD_RUSTC": "unbound", "CARGO_BUILD_RUSTFLAGS": "unbound", "CARGO_PROFILE_RELEASE_PANIC": "abort"}
        result = build.build_environment("linux", original)
        self.assertEqual(result, {"PATH": "fixture", "KEEP": "yes"})
        self.assertIn("RUSTFLAGS", original)

    def test_windows_uses_detected_vs_environment_not_hard_coded_generator_year(self):
        with tempfile.TemporaryDirectory() as temporary:
            install = Path(temporary) / "Visual Studio Future"
            script = install / "Common7/Tools/VsDevCmd.bat"
            script.parent.mkdir(parents=True)
            script.write_text("fixture")
            with mock.patch.object(build.shutil, "which", return_value="vswhere.exe"), mock.patch.object(build, "output", side_effect=[str(install), "Path=MSVC-new\nVSCMD_ARG_TGT_ARCH=x64\nKEEP=yes"]) as called:
                result = build.windows_environment({"PATH": "old"})
            self.assertEqual(result["PATH"], "MSVC-new")
            self.assertNotIn("Path", result)
            self.assertIn("-arch=x64", called.call_args_list[1].args[0])
            self.assertIsInstance(called.call_args_list[1].args[0], str)
            self.assertNotIn('\\"', called.call_args_list[1].args[0])
            self.assertNotIn("2022", str(called.call_args_list))

    @unittest.skipUnless(os.name == "nt", "actual cmd.exe grammar is a Windows control")
    def test_actual_windows_batch_path_with_spaces_and_parentheses(self):
        with tempfile.TemporaryDirectory() as temporary:
            install = Path(temporary) / "Visual Studio (Future Edition)"
            script = install / "Common7/Tools/VsDevCmd.bat"
            script.parent.mkdir(parents=True)
            script.write_bytes(b"@echo off\r\nset VSCMD_ARG_TGT_ARCH=x64\r\nset RL_FIXTURE_VS=space-parentheses\r\n")
            original = build.output
            def vswhere_or_real(command, *args, **kwargs):
                if isinstance(command, list) and "-property" in command:
                    return str(install)
                return original(command, *args, **kwargs)
            with mock.patch.object(build.shutil, "which", return_value="vswhere.exe"), mock.patch.object(build, "output", side_effect=vswhere_or_real):
                actual = build.windows_environment(dict(os.environ))
            self.assertEqual(actual["RL_FIXTURE_VS"], "space-parentheses")
            self.assertEqual(actual["VSCMD_ARG_TGT_ARCH"], "x64")

    def test_wrong_rust_version_target_or_dirty_godot_cpp_fails_closed(self):
        for rust in ("rustc 1.98.0 (old)\nhost: x86_64-unknown-linux-gnu", "rustc 1.99.1 (new)\nhost: aarch64-unknown-linux-gnu"):
            with mock.patch.object(build, "output", return_value=rust), self.assertRaises(ValueError):
                build.toolchain_identity("linux", "cargo", "1.99.1", "cmake", "ninja", {})
        for observed in [("wrong", ""), (build.GODOT_CPP_REVISION, " M tracked.h"), (build.GODOT_CPP_REVISION, "?? untracked.h")]:
            with mock.patch.object(build, "output", side_effect=observed), self.assertRaisesRegex(ValueError, "pinned"):
                build.verify_dependency(Path("fixture"), {})

    def test_linux_gnu_triplet_and_actual_tool_versions(self):
        responses = ["rustc 1.99.1 (fixture)\nhost: x86_64-unknown-linux-gnu", "g++ 14.2", "x86_64-linux-gnu", "cargo 1.99.1", "cmake version 4.1.2", "1.13.1"]
        with mock.patch.object(build.shutil, "which", side_effect=lambda name, **kwargs: "/usr/bin/"+name), mock.patch.object(build, "output", side_effect=responses):
            actual = build.toolchain_identity("linux", "cargo", "1.99.1", "cmake", "ninja", {})
        self.assertEqual(actual["generator"], "Ninja")
        self.assertEqual(actual["compiler"], "g++ 14.2")

    def test_windows_identity_retains_version_when_stdout_usage_precedes_stderr_banner(self):
        responses = ["rustc 1.99.1 (fixture)\nhost: x86_64-pc-windows-msvc",
                     "cargo 1.99.1", "cmake version 4.4.3", "1.11.1"]
        probe = mock.Mock(stdout="usage: cl [ option... ] filename...\n",
                          stderr="Microsoft (R) C/C++ Optimizing Compiler Version 19.44.35228 for x64\n")
        with mock.patch.object(build.shutil, "which", side_effect=lambda name, **kwargs: name), mock.patch.object(build, "output", side_effect=responses), mock.patch.object(build.subprocess, "run", return_value=probe):
            actual = build.toolchain_identity("windows", "cargo.exe", "1.99.1", "cmake.exe", "ninja.exe", {})
        self.assertIn("usage: cl", actual["compiler"])
        self.assertIn("Compiler Version 19.44.35228 for x64", actual["compiler"])

    def test_build_uses_ninja_pinned_dependency_bounded_jobs_and_external_cargo_target(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, _ = NativeReleaseTests().fixture(root)
            args = build.parser().parse_args([])
            args.repository, args.out = repository, root / "out"
            args.build_root, args.dependency_dir = root / "owned/build", root / "owned/godot-cpp"
            calls = []
            def fake_run(command, env=None, cwd=None, **kwargs):
                calls.append((list(map(str, command)), env, cwd))
                if "--build" in command:
                    artifact = args.build_root / "cpp/client_runtime.dll"
                    artifact.parent.mkdir(parents=True)
                    artifact.write_bytes(b"compiled fixture")
            with mock.patch.object(build, "run", side_effect=fake_run), mock.patch.object(build, "prepare_dependency"), mock.patch.object(build, "verify_dependency", return_value=build.GODOT_CPP_REVISION):
                manifest = build.build_payload(args, "windows", {}, toolchain())
            configure = next(row for row in calls if "-S" in row[0])[0]
            self.assertEqual(configure[configure.index("-G")+1], "Ninja")
            self.assertIn("-DGODOT_CPP_REVISION="+build.GODOT_CPP_REVISION, configure)
            self.assertIn("-DFETCHCONTENT_SOURCE_DIR_GODOT_CPP="+str(args.dependency_dir), configure)
            self.assertTrue(all(row[1]["CARGO_TARGET_DIR"] == str(args.build_root / "cargo") for row in calls))
            self.assertEqual(manifest["build"]["policy"], build.BUILD_POLICY)
            self.assertEqual(manifest["godot_cpp_revision"], build.GODOT_CPP_REVISION)


@unittest.skipUnless(shutil.which("git"), "native-only prewarm requires local Git")
class NativePrewarmTests(unittest.TestCase):
    def git(self, repository, *arguments):
        return subprocess.check_output(["git", "-C", str(repository), *arguments], stderr=subprocess.STDOUT,
                                       timeout=30).decode().strip()

    def fixture(self, root):
        repository, _ = NativeReleaseTests().fixture(root)
        asset = repository / "godot-client/assets/unrelated-game-asset.bin"
        asset.parent.mkdir(parents=True)
        asset.write_bytes(b"game asset must never enter native prewarm")
        self.git(repository, "init", "--quiet")
        self.git(repository, "config", "core.autocrlf", "false")
        self.git(repository, "add", "--all")
        self.git(repository, "-c", "user.name=Native fixture", "-c", "user.email=native-fixture@rabbitlands.invalid",
                 "-c", "commit.gpgsign=false", "-c", "core.hooksPath=" + str(root / "no-hooks"),
                 "commit", "--quiet", "-m", "native prewarm fixture")
        commit = self.git(repository, "rev-parse", "HEAD")
        # A checkout on Windows would rewrite the LF source bytes. Prewarm must
        # use Git's original blobs and the real index rather than checkout.
        self.git(repository, "config", "core.autocrlf", "true")
        return repository, commit

    def build_context(self, callback):
        return mock.patch.object(build, "build_payload", side_effect=callback)

    def payload(self, args, target, env, actual, **kwargs):
        return NativeReleaseTests().payload(args.out, args.repository, target, actual)

    def test_native_only_raw_blobs_and_index_prewarm_then_full_checkout_hits_same_cache(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            source, expected = release.git_source_identity(repository, commit)
            seen = []
            budget = []
            def compile(args, target, env, actual, **kwargs):
                self.assertNotEqual(args.repository, repository)
                self.assertFalse((args.repository / "godot-client/assets").exists())
                self.assertEqual(release.source_identity(args.repository, commit)["input_blob_digest"], source["input_blob_digest"])
                for relative, oid in expected.items():
                    data = (args.repository / relative).read_bytes()
                    self.assertEqual(blob(data), oid)
                    index = self.git(args.repository, "ls-files", "--stage", "--", relative)
                    self.assertIn(oid, index)
                seen.append(args.repository)
                return self.payload(args, target, env, actual, **kwargs)
            # DiskBudget.check names its second parameter 'additional', so a
            # forwarded upcoming_bytes keyword would fail this real signature.
            def check(phase, additional=0):
                budget.append((phase, additional))
            with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), self.build_context(compile) as built:
                first = release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", check)
                second = release.prepare_runtime(repository, commit, "windows", root / "cache", root / "out", root / "later-work", lambda *a, **k: None)
            self.assertEqual(built.call_count, 1)
            self.assertFalse(first["cache_hit"])
            self.assertTrue(second["cache_hit"])
            self.assertEqual(first["cache_key"], second["cache_key"])
            self.assertEqual(first["verification"]["files"], second["verification"]["files"])
            self.assertNotIn("payload", first)
            self.assertTrue(first["prewarm"]["scratch_cleaned"])
            self.assertFalse(first["prewarm"]["game_assets_materialized"])
            self.assertEqual(first["prewarm"]["input_count"], len(expected))
            self.assertTrue(first["workspace_budget"]["measured_before_cleanup"])
            self.assertTrue(any(value == release.BUILD_RESERVE_BYTES for _, value in budget))
            self.assertEqual(list((root / "prewarm").iterdir()), [])
            self.assertFalse(seen[0].exists())
            self.assertEqual(self.git(repository, "worktree", "list", "--porcelain").count("worktree "), 1)

    def test_failed_compile_cleans_tiny_git_worktree_and_preserves_unrelated_sibling(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            sibling = root / "prewarm/unrelated/keep"
            sibling.parent.mkdir(parents=True)
            sibling.write_bytes(b"preserve")
            with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), self.build_context(mock.Mock(side_effect=RuntimeError("fixture compiler failure"))), self.assertRaisesRegex(RuntimeError, "compiler failure"):
                release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", lambda *a: None)
            self.assertEqual(list((root / "prewarm").iterdir()), [sibling.parent])
            self.assertEqual(sibling.read_bytes(), b"preserve")
            self.assertEqual(self.git(repository, "worktree", "list", "--porcelain").count("worktree "), 1)
            self.assertEqual(list((root / "cache").iterdir()), [])

    def test_corrupt_existing_cache_still_fails_closed_without_rebuild(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), self.build_context(self.payload):
                first = release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", lambda *a: None)
            bad = root / "cache" / first["cache_key"] / "payload/client_runtime.dll"
            bad.write_bytes(b"corrupted restored cache")
            with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload") as compiled, self.assertRaises(ValueError):
                release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", lambda *a: None)
            compiled.assert_not_called()
            self.assertEqual(bad.read_bytes(), b"corrupted restored cache")
            self.assertEqual(list((root / "prewarm").iterdir()), [])

    def test_cache_publication_race_preserves_other_entry_and_cleans_owned_work(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            source, _ = release.git_source_identity(repository, commit)
            key = release.cache_key(release.cache_identity(source, "windows", toolchain()))
            other = root / "cache" / key / "other-owner"
            def competing(args, target, env, actual, **kwargs):
                self.payload(args, target, env, actual, **kwargs)
                other.parent.mkdir()
                other.write_bytes(b"concurrent owner")
            with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), self.build_context(competing), self.assertRaises(FileExistsError):
                release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", lambda *a: None)
            self.assertEqual(other.read_bytes(), b"concurrent owner")
            self.assertEqual(list((root / "prewarm").iterdir()), [])
            self.assertEqual(self.git(repository, "worktree", "list", "--porcelain").count("worktree "), 1)

    def test_blob_read_failure_removes_only_its_registered_worktree(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            original = release.subprocess.run
            def fail_blob(command, *args, **kwargs):
                if "cat-file" in command and "blob" in command:
                    raise subprocess.CalledProcessError(1, command, stderr=b"fixture missing object")
                return original(command, *args, **kwargs)
            with mock.patch.object(release.subprocess, "run", side_effect=fail_blob), mock.patch.object(build, "build_payload") as compiled, self.assertRaises(subprocess.CalledProcessError):
                release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", lambda *a: None)
            compiled.assert_not_called()
            self.assertEqual(list((root / "prewarm").iterdir()), [])
            self.assertEqual(self.git(repository, "worktree", "list", "--porcelain").count("worktree "), 1)

    def test_preexisting_file_overlapping_roots_and_initial_budget_refusal_do_not_create_worktrees(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            file = root / "preexisting"
            file.write_bytes(b"keep")
            with self.assertRaisesRegex(ValueError, "not a directory"):
                release.prewarm_cache(repository, commit, "windows", root / "cache", file, lambda *a: None)
            with self.assertRaisesRegex(ValueError, "disjoint"):
                release.prewarm_cache(repository, commit, "windows", root / "work/cache", root / "work", lambda *a: None)
            def exhausted(*args):
                raise ValueError("fixture prewarm budget exhausted")
            with self.assertRaisesRegex(ValueError, "budget exhausted"):
                release.prewarm_cache(repository, commit, "windows", root / "cache", root / "work", exhausted)
            self.assertFalse((root / "work").exists())
            self.assertEqual(file.read_bytes(), b"keep")
            self.assertEqual(self.git(repository, "worktree", "list", "--porcelain").count("worktree "), 1)

    def test_linked_work_parent_is_rejected_without_following_or_cleaning_target(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit = self.fixture(root)
            target = root / "target"
            target.mkdir()
            link = root / "linked"
            try:
                link.symlink_to(target, target_is_directory=True)
            except OSError:
                self.skipTest("directory symlink privilege unavailable")
            with self.assertRaisesRegex(ValueError, "linked"):
                release.prewarm_cache(repository, commit, "windows", root / "cache", link / "work", lambda *a: None)
            self.assertEqual(list(target.iterdir()), [])


@unittest.skipUnless(shutil.which("git"), "native handoff requires local Git")
class NativeHandoffTests(unittest.TestCase):
    def warm(self, root):
        repository, commit = NativePrewarmTests().fixture(root)
        def compile(args, target, env, actual, **kwargs):
            return NativeReleaseTests().payload(args.out, args.repository, target, actual)
        with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload", side_effect=compile):
            receipt = release.prewarm_cache(repository, commit, "windows", root / "cache", root / "prewarm", lambda *a: None)
        return repository, commit, receipt

    def handoff(self, root, repository, commit, receipt, output="out", budget=None):
        with mock.patch.object(build, "host_platform", return_value="windows"), mock.patch.object(release, "tool_context", side_effect=AssertionError("SDK already retired")), mock.patch.object(build, "toolchain_identity", side_effect=AssertionError("compiler probe forbidden")), mock.patch.object(build, "build_payload", side_effect=AssertionError("rebuild forbidden")):
            return release.prepare_from_prewarm(repository, commit, "windows", root / "cache", root / output,
                                                receipt, budget or (lambda *a: None))

    def test_handoff_after_sdk_retirement_matches_normal_verified_cache_hit(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit, receipt = self.warm(root)
            with mock.patch.object(release, "tool_context", return_value=({}, toolchain())), mock.patch.object(build, "build_payload", side_effect=AssertionError("cache hit cannot rebuild")):
                normal = release.prepare_runtime(repository, commit, "windows", root / "cache", root / "ordinary", root / "later-work", lambda *a, **k: None)
            requests = []
            actual = self.handoff(root, repository, commit, receipt, budget=lambda phase, additional=0: requests.append((phase, additional)))
            for key in ("source", "cache_key", "built_for_commit", "verification", "selected_commit", "platform"):
                self.assertEqual(actual[key], normal[key])
            self.assertTrue(actual["cache_hit"])
            self.assertEqual(actual["workspace_budget"]["status"], "not_created")
            self.assertEqual(actual["workspace_budget"]["sample_count"], 0)
            self.assertIsNone(actual["workspace_budget"]["observed_peak_workspace_bytes"])
            self.assertFalse(actual["prewarm_handoff"]["compiler_probe"])
            self.assertEqual(actual["prewarm_handoff"]["receipt_sha256"], hashlib.sha256(release.canonical(receipt)).hexdigest())
            self.assertEqual([size for _, size in requests], [actual["verification"]["bytes"], 0])
            self.assertFalse((root / "later-work").exists())

    def test_missing_or_mutated_receipt_fails_before_payload_copy(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit, receipt = self.warm(root)
            variants = [None, {}]
            for kind in ("commit", "platform", "key", "source", "cleaned", "policy", "assets", "identity", "rust", "foreign_compiler", "verification", "built_for"):
                changed = json.loads(json.dumps(receipt))
                if kind == "commit": changed["selected_commit"] = "f" * 40
                elif kind == "platform": changed["platform"] = "linux"
                elif kind == "key": changed["cache_key"] = "../other-cache"
                elif kind == "source": changed["source"]["input_blob_digest"] = "changed"
                elif kind == "cleaned": changed["prewarm"]["scratch_cleaned"] = False
                elif kind == "policy": changed["prewarm"]["policy"] = "unverified"
                elif kind == "assets": changed["prewarm"]["game_assets_materialized"] = True
                elif kind == "identity": changed.pop("cache_identity")
                elif kind == "rust": changed["cache_identity"]["toolchain"]["rustc"] = "rustc 1.98.0 (wrong)"
                elif kind == "foreign_compiler":
                    changed["cache_identity"]["toolchain"]["compiler"] = "another observed compiler"
                    changed["cache_key"] = release.cache_key(changed["cache_identity"])
                elif kind == "verification": changed["verification"]["manifest"]["library_sha256"] = "f" * 64
                elif kind == "built_for": changed["built_for_commit"] = "f" * 40
                variants.append(changed)
            for index, changed in enumerate(variants):
                with self.subTest(index=index), self.assertRaises(ValueError):
                    self.handoff(root, repository, commit, changed, output="bad-" + str(index))
                self.assertFalse((root / ("bad-" + str(index))).exists())

    def test_missing_cache_or_modified_materialized_source_never_rebuilds(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit, receipt = self.warm(root)
            source = repository / package.EXTERNAL_SOURCE_INPUTS[0]
            original = source.read_bytes()
            source.write_bytes(b"source changed after prewarm")
            with self.assertRaisesRegex(ValueError, "Git blob"):
                self.handoff(root, repository, commit, receipt)
            source.write_bytes(original)
            shutil.rmtree(root / "cache" / receipt["cache_key"])
            with self.assertRaisesRegex(ValueError, "cache entry is missing"):
                self.handoff(root, repository, commit, receipt)
            self.assertFalse((root / "out").exists())

    def test_cache_native_descriptor_and_compiler_provenance_are_reverified(self):
        for mutation in ("checksum", "architecture", "descriptor", "compiler"):
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                repository, commit, receipt = self.warm(root)
                entry = root / "cache" / receipt["cache_key"]
                payload = entry / "payload"
                manifest = json.loads((payload / "runtime-manifest.json").read_text())
                if mutation in {"checksum", "architecture"}:
                    data = bytearray((payload / "client_runtime.dll").read_bytes())
                    struct.pack_into("<H", data, 68, 0xAA64)
                    (payload / "client_runtime.dll").write_bytes(data)
                    if mutation == "architecture":
                        manifest["library_sha256"] = package.sha256(payload / "client_runtime.dll")
                elif mutation == "descriptor":
                    (payload / "client_runtime.gdextension").write_bytes(b"[configuration]\nentry_symbol=\"changed\"\n")
                    manifest["descriptor_sha256"] = package.sha256(payload / "client_runtime.gdextension")
                else:
                    manifest["build"]["compiler"] = "different compiler provenance"
                (payload / "runtime-manifest.json").write_text(json.dumps(manifest))
                with self.assertRaises(ValueError):
                    self.handoff(root, repository, commit, receipt)
                self.assertFalse((root / "out").exists())

    def test_copied_payload_and_end_of_copy_source_are_rechecked(self):
        for mutation in ("payload", "source"):
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                repository, commit, receipt = self.warm(root)
                original = release.shutil.copytree
                def changed_copy(source, destination, *args, **kwargs):
                    result = original(source, destination, *args, **kwargs)
                    if mutation == "payload":
                        (Path(destination) / "client_runtime.dll").write_bytes(b"changed during copy")
                    else:
                        (repository / package.NATIVE_PATH / "src/client_runtime.cpp").write_bytes(b"changed after source proof")
                    return result
                with mock.patch.object(release.shutil, "copytree", side_effect=changed_copy), self.assertRaises(ValueError):
                    self.handoff(root, repository, commit, receipt)

    def test_budget_refusal_preserves_cache_and_does_not_create_output(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            repository, commit, receipt = self.warm(root)
            def exhausted(phase, additional=0):
                self.assertEqual(additional, receipt["verification"]["bytes"])
                raise ValueError("fixture handoff budget exhausted")
            with self.assertRaisesRegex(ValueError, "budget exhausted"):
                self.handoff(root, repository, commit, receipt, budget=exhausted)
            self.assertFalse((root / "out").exists())
            self.assertTrue((root / "cache" / receipt["cache_key"]).is_dir())


if __name__ == "__main__":
    unittest.main()
