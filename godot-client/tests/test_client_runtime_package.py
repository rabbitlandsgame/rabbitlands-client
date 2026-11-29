"""Optional Rust payload provenance and staging; never builds or starts Godot."""
from __future__ import annotations

import json
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest import mock

PROJECT = Path(__file__).resolve().parents[1]
REPOSITORY = PROJECT.parent
sys.path.insert(0, str(PROJECT / "tools"))
import client_runtime_package as runtime_package
from test_linux_abi import elf_with_versions


class ClientRuntimePackageTests(unittest.TestCase):
    def test_checksum_valid_linux_payload_requiring_new_libc_cannot_be_staged(self):
        with tempfile.TemporaryDirectory() as directory:
            repository, payload, manifest = self.fixture(Path(directory))
            library = payload / "client_runtime.so"
            library.write_bytes(elf_with_versions("GLIBC_2.38"))
            manifest.update(platform="linux", library=library.name,
                            library_sha256=runtime_package.sha256(library))
            self.write_manifest(payload, manifest)
            app = Path(directory) / "app"
            with self.assertRaisesRegex(ValueError, "GLIBC_2.38"):
                runtime_package.stage_payload(payload, repository, app, "linux")
            self.assertFalse(app.exists())

    def fixture(self, root: Path):
        repository = root / "repository"
        native = repository / runtime_package.NATIVE_PATH
        source = native / "core/src/lib.rs"
        source.parent.mkdir(parents=True)
        source.write_text("pub const ABI: u32 = 1;\n", encoding="utf-8")
        (native / "CMakeLists.txt").write_text("project(runtime)\n", encoding="utf-8")
        for relative in runtime_package.EXTERNAL_SOURCE_INPUTS:
            shared = repository / relative
            shared.parent.mkdir(parents=True, exist_ok=True)
            shared.write_text("// fixture shared native arithmetic\n", encoding="utf-8")
        payload = root / "payload"
        payload.mkdir()
        (payload / "client_runtime.dll").write_bytes(b"fixture-native-library")
        (payload / "client_runtime.gdextension").write_text("fixture descriptor\n", encoding="utf-8")
        manifest = {
            "schema": 1, "abi": 1, "engine_major": 4, "engine_minor": 7,
            "platform": "windows", "architecture": "x86_64", "library": "client_runtime.dll",
            "source_digest": runtime_package.source_digest(repository),
            "library_sha256": runtime_package.sha256(payload / "client_runtime.dll"),
            "descriptor_sha256": runtime_package.sha256(payload / "client_runtime.gdextension"),
        }
        self.write_manifest(payload, manifest)
        return repository, payload, manifest

    @staticmethod
    def write_manifest(directory, manifest):
        (directory / "runtime-manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

    def test_actual_built_payload_stages_its_exact_verified_inventory(self):
        payload = PROJECT / "bin/client_runtime"
        if not (payload / "runtime-manifest.json").is_file():
            self.skipTest("optional actual native build is absent")
        manifest = json.loads((payload / "runtime-manifest.json").read_text(encoding="utf-8"))
        platform = manifest["platform"]
        validated = runtime_package.validate_payload(payload, REPOSITORY, platform)
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / "app"
            staged = runtime_package.stage_payload(payload, REPOSITORY, app, platform)
            self.assertEqual(staged, validated)
            destination = app / "bin/client_runtime"
            names = {runtime_package.LIBRARIES[platform], "client_runtime.gdextension", "runtime-manifest.json"}
            self.assertEqual({p.name for p in destination.iterdir()}, names)
            for name in names:
                self.assertEqual(runtime_package.sha256(destination / name), runtime_package.sha256(payload / name))

    def test_source_change_rejects_previously_built_payload_before_staging(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            repository, payload, _ = self.fixture(root)
            (repository / runtime_package.NATIVE_PATH / "core/src/lib.rs").write_text("changed source", encoding="utf-8")
            app = root / "app"
            with self.assertRaisesRegex(ValueError, "different source"):
                runtime_package.stage_payload(payload, repository, app, "windows")
            self.assertFalse(app.exists())

    def test_source_digest_covers_adapter_core_descriptor_and_toolchain_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            repository, _, _ = self.fixture(root)
            native = repository / runtime_package.NATIVE_PATH
            for relative in ["src/client_runtime.cpp", "src/client_core.h", "core/Cargo.toml",
                             "core/Cargo.lock", "core/rust-toolchain.toml", "client_runtime.gdextension.in", "build_profile.json"]:
                with self.subTest(input=relative):
                    before = runtime_package.source_digest(repository)
                    path = native / relative
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text("another source input", encoding="utf-8")
                    self.assertNotEqual(runtime_package.source_digest(repository), before)

    def test_exact_external_arithmetic_bytes_are_bound_and_required(self):
        with tempfile.TemporaryDirectory() as directory:
            repository, _, _ = self.fixture(Path(directory))
            for relative in runtime_package.EXTERNAL_SOURCE_INPUTS:
                before = runtime_package.source_digest(repository)
                path = repository / relative
                path.write_text("// changed external arithmetic\n", encoding="utf-8")
                self.assertNotEqual(runtime_package.source_digest(repository), before)
            path.unlink()
            with self.assertRaisesRegex(ValueError, "external native source input"):
                runtime_package.source_digest(repository)

    def test_build_outputs_are_not_mistaken_for_source_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            repository, _, _ = self.fixture(Path(directory))
            before = runtime_package.source_digest(repository)
            for relative in ["core/target/release/generated.rs", "build/generated/client.h", ".deps/dependency.cpp"]:
                path = repository / runtime_package.NATIVE_PATH / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("ignored build output", encoding="utf-8")
            self.assertEqual(runtime_package.source_digest(repository), before)

    def test_api_platform_architecture_and_library_path_mismatches_reject(self):
        for field, bad in [("abi", 99), ("engine_minor", 99), ("platform", "linux"),
                           ("architecture", "arm64"), ("library", "../elsewhere.dll")]:
            with self.subTest(field=field), tempfile.TemporaryDirectory() as directory:
                repository, payload, manifest = self.fixture(Path(directory))
                manifest[field] = bad
                self.write_manifest(payload, manifest)
                with self.assertRaises(ValueError):
                    runtime_package.validate_payload(payload, repository, "windows")

    def test_missing_or_mutated_library_and_descriptor_fail_closed(self):
        for name in ["client_runtime.dll", "client_runtime.gdextension"]:
            for mutation in ["missing", "changed"]:
                with self.subTest(file=name, mutation=mutation), tempfile.TemporaryDirectory() as directory:
                    repository, payload, _ = self.fixture(Path(directory))
                    path = payload / name
                    if mutation == "missing":
                        path.unlink()
                    else:
                        path.write_bytes(b"changed bytes")
                    with self.assertRaisesRegex(ValueError, "checksum"):
                        runtime_package.validate_payload(payload, repository, "windows")

    def test_staging_revalidates_copied_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            repository, payload, _ = self.fixture(root)
            original = runtime_package.shutil.copy2

            def corrupt_copy(source, destination):
                result = original(source, destination)
                if Path(destination).name == "client_runtime.dll":
                    Path(destination).write_bytes(b"corrupted during staging")
                return result

            with mock.patch.object(runtime_package.shutil, "copy2", side_effect=corrupt_copy):
                with self.assertRaisesRegex(ValueError, "checksum"):
                    runtime_package.stage_payload(payload, repository, root / "app", "windows")

    def test_launchers_offer_explicit_legacy_and_comparison_profiles(self):
        for platform, extension in [("windows", "bat"), ("linux", "sh")]:
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as directory:
                stage = Path(directory)
                runtime_package.write_launchers(stage, platform)
                for label, mode in [("Rust rider pilot", "rust"), ("Rust comparison", "compare"), ("legacy runtime", "legacy")]:
                    text = (stage / f"RabbitLands ({label}).{extension}").read_text(encoding="utf-8")
                    self.assertIn("RABBITLANDS_CLIENT_RUNTIME=" + mode, text)
                    self.assertIn("%*" if platform == "windows" else '"$@"', text)


    def test_spell_comparator_source_inputs_and_explicit_pilot_launchers(self):
        for relative in ("godot-client/native/native_crowd/src/native_spell_flight_geometry.cpp",
                         "godot-client/native/native_crowd/src/native_spell_flight_geometry.h"):
            self.assertIn(Path(relative), runtime_package.EXTERNAL_SOURCE_INPUTS)
        # The generic exact-external-bytes test above mutates every listed input,
        # including both unchanged C++ comparator implementation and header.
        for platform, extension in (("windows", "bat"), ("linux", "sh")):
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as directory:
                stage = Path(directory)
                runtime_package.write_launchers(stage, platform)
                pilot = (stage / f"RabbitLands (Rust heat bolt pilot).{extension}").read_text(encoding="utf-8")
                self.assertIn("RABBITLANDS_CLIENT_RUNTIME=rust", pilot)
                self.assertIn("RABBITLANDS_RUST_EFFECTS=heat_bolt", pilot)
                self.assertIn("ELORIA_NATIVE_PRESENTATION=0", pilot)
                for label in ("Rust rider pilot", "Rust comparison", "legacy runtime"):
                    text = (stage / f"RabbitLands ({label}).{extension}").read_text(encoding="utf-8")
                    self.assertIn("RABBITLANDS_RUST_EFFECTS=", text)
                    self.assertNotIn("RABBITLANDS_RUST_EFFECTS=heat_bolt", text)

    def test_native_crowd_kernels_and_reducer_are_bound_source_inputs(self):
        # rust-batch C1: the kernels and the reducer are compiled into the payload
        # from native_crowd/src, so their exact bytes are part of source_digest.
        for name in ("native_cape_constraint_kernel", "native_world_effect_geometry", "native_crowd_reducer"):
            for suffix in (".cpp", ".h"):
                relative = Path("godot-client/native/native_crowd/src/" + name + suffix)
                with self.subTest(input=relative.as_posix()):
                    self.assertIn(relative, runtime_package.EXTERNAL_SOURCE_INPUTS)
        # The benchmark extension's own registration and build files are not
        # compiled into the payload and stay out of its provenance.
        for name in ("register_types.cpp", "register_types.h"):
            self.assertNotIn(Path("godot-client/native/native_crowd/src/" + name),
                             runtime_package.EXTERNAL_SOURCE_INPUTS)
        self.assertEqual(len(set(runtime_package.EXTERNAL_SOURCE_INPUTS)),
                         len(runtime_package.EXTERNAL_SOURCE_INPUTS))

    @staticmethod
    def actual_external_build_inputs(repository: Path) -> set:
        """Every file outside NATIVE_PATH that the real CMakeLists.txt compiles or
        that a compiled file #includes (transitively), as repository paths."""
        native = (repository / runtime_package.NATIVE_PATH).resolve()
        pending = [path.resolve() for path in (native / "src").rglob("*") if path.suffix in {".cpp", ".h"}]
        cmake = (native / "CMakeLists.txt").read_text(encoding="utf-8")
        for reference in re.findall(r"\$\{CMAKE_CURRENT_SOURCE_DIR\}/([^\s)\"]+)", cmake):
            target = (native / reference).resolve()
            # Inside references that are not C++ (build_profile.json, the
            # .deps binding checkout) are covered by source_digest's own walk
            # or are the pinned dependency; anything outside must be source.
            if not target.is_relative_to(native) or target.suffix in {".cpp", ".h", ".hpp", ".c", ".cc", ".inl"}:
                pending.append(target)
        seen = set()
        while pending:
            path = pending.pop()
            if path in seen:
                continue
            if not path.is_file():
                raise AssertionError("native build reference does not resolve to a file: " + str(path))
            seen.add(path)
            for include in re.findall(r'^\s*#\s*include\s+"([^"]+)"', path.read_text(encoding="utf-8"), re.MULTILINE):
                pending.append((path.parent / include).resolve())
        return {path.relative_to(repository.resolve()).as_posix() for path in seen if not path.is_relative_to(native)}

    def test_external_inputs_equal_what_the_real_build_compiles_and_includes(self):
        # Provenance follows the build: a source added to CMakeLists.txt from
        # outside native/client_runtime, or a new cross-directory #include, must
        # be listed, and nothing unused is listed.
        actual = self.actual_external_build_inputs(REPOSITORY)
        listed = {path.as_posix() for path in runtime_package.EXTERNAL_SOURCE_INPUTS}
        self.assertEqual(actual, listed)
        self.assertIn("godot-client/native/native_crowd/src/native_crowd_reducer.cpp", actual)
        self.assertIn("godot-client/native/shared/mounted_cape_surface_math.h", actual)

    def test_human_and_legacy_launchers_isolate_all_optional_families(self):
        legacy = {
            "RABBITLANDS_CLIENT_RUNTIME": "legacy",
            "RABBITLANDS_REMOTE_PRESENTATION": "legacy",
            "RABBITLANDS_RUST_EFFECTS": "legacy",
            "RABBITLANDS_RESOURCE_ADMISSION": "legacy",
            "RABBITLANDS_PREPARED_CONTENT": "raw",
            "RABBITLANDS_PREPARED_NODE_POLICY": "retain",
        }
        human = dict(zip(legacy, ("rust", "rust", "heat_bolt", "rust", "auto", "lazy-source-v1")))
        expected = {
            "optimization testing": ("human-testing", human),
            "legacy runtime": ("legacy", legacy),
            "Rust rider pilot": ("legacy", {**legacy, "RABBITLANDS_CLIENT_RUNTIME": "rust"}),
            "Rust comparison": ("legacy", {**legacy, "RABBITLANDS_CLIENT_RUNTIME": "compare"}),
            "Rust heat bolt pilot": ("legacy", {**legacy, "RABBITLANDS_CLIENT_RUNTIME": "rust",
                                                    "RABBITLANDS_RUST_EFFECTS": "heat_bolt"}),
        }
        for platform, extension in (("windows", "bat"), ("linux", "sh")):
            with self.subTest(platform=platform), tempfile.TemporaryDirectory() as directory:
                stage = Path(directory)
                runtime_package.write_launchers(stage, platform)
                for label, (profile, families) in expected.items():
                    with self.subTest(launcher=label):
                        # Model a polluted parent shell; emitted assignments must
                        # replace every selector before the game is launched.
                        environment = {key: "inherited-other-experiment" for key in legacy}
                        environment["RABBITLANDS_OPTIMIZATION_PROFILE"] = "human-testing"
                        environment["ELORIA_NATIVE_PRESENTATION"] = "1"
                        environment["ELORIA_NATIVE_CROWD"] = "1"
                        text = (stage / f"RabbitLands ({label}).{extension}").read_text(encoding="utf-8")
                        for line in text.splitlines():
                            if line.startswith('set "') and line.endswith('"'):
                                key, value = line[5:-1].split("=", 1)
                            elif line.startswith("export "):
                                key, value = line[7:].split("=", 1)
                            else:
                                continue
                            environment[key] = value
                        self.assertEqual({key: environment[key] for key in legacy}, families)
                        self.assertEqual(environment["RABBITLANDS_OPTIMIZATION_PROFILE"], profile)
                        self.assertEqual(environment["ELORIA_NATIVE_PRESENTATION"], "0")
                        self.assertEqual(environment["ELORIA_NATIVE_CROWD"], "0")
                        if platform == "windows":
                            self.assertIn("setlocal", text)
                        self.assertIn("%*" if platform == "windows" else '"$@"', text)


if __name__ == "__main__":
    unittest.main()
