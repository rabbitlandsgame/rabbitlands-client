# Linux library and updater compatibility

Shipping x86_64 native runtime builds use the pinned container recipe in
`godot-client/tools/linux-native/Dockerfile`. Its Debian 11 system libraries have
the same glibc 2.31 floor as Ubuntu 20.04. Docker is required on the Linux release
runner and on local machines preparing a Linux native release. The engine and
Linux updater still use the official Godot 4.7.2 templates; the newer-libc custom
Linux updater template remains blocked.

`release_native_runtime.py` builds only the selected commit's verified native
inputs in that container. No Git metadata, signing keys, player data or game
assets enter its source snapshot. The Docker recipe and build tools participate
in the existing cache identity, alongside the observed container toolchain.
The build is subject to the native scratch budget and cleans its own container
on cancellation. The downloaded toolchain image lives in Docker's image store,
outside the native scratch budget.

`linux_abi.py` reads ELF version-needs records, rather than searching binary
strings. Building, restoring a release cache, and staging a payload reject
requirements above GLIBC 2.31, GLIBCXX 3.4.28 or CXXABI 1.3.12. A matching checksum
does not bypass this check. The original November 29 library required GLIBC 2.38
and could not load on either Ubuntu 20.04 or 22.04.

## Repeating the real-binary checks

Use a task worktree at the selected commit, Docker, the supported local editor
and its official Linux release template. Put all generated output in the ignored
`godot-client/test-artifacts/` folder. These steps build and test locally; they
do not sign a production release, upload anything or change release pointers.

Build the native payload from committed inputs (also works with Docker Desktop
on Windows):

```sh
python godot-client/tools/linux_native_baseline.py \
  --repository . --commit <full-commit> \
  --work godot-client/test-artifacts/linux-compat/baseline --jobs 4
```

Prepare signed fixtures using a new output folder. The fixture uses an ephemeral
test key and redirects only the helper's download transport to a local HTTP
server. Production signature verification, checksums, installation, locking,
helper replacement and game launch code run unchanged. The small graphical
test project loads and instantiates the real native extension in the official
release engine. It does not load the full world or measure gameplay performance.

```sh
python godot-client/tests/run_linux_compatibility_tests.py \
  --prepare godot-client/test-artifacts/linux-compat/fixtures \
  --godot /absolute/path/to/godot-editor \
  --template /absolute/path/to/linux_release.x86_64 \
  --native godot-client/test-artifacts/linux-compat/baseline/native-payload
```

Optionally add `--old-native /path/to/published/client_runtime.so` to demonstrate
the original libc failure before testing the replacement.

Build each runtime image with `godot-client/tools/linux-native/test.Dockerfile`:

| Image tag | `BASE` argument |
| --- | --- |
| `rabbitlands-compat-test:ubuntu2004` | `ubuntu:20.04@sha256:8feb4d8ca5354def3d8fce243717141ce31e2c428701f6682bd2fafe15388214` |
| `rabbitlands-compat-test:ubuntu2204` | `ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb` |

For each version, mount the prepared fixtures read-only at `/fixtures` and a
fresh writable evidence folder at `/checks`, then run:

```sh
sh -c 'cp -a /fixtures/. /checks/ && python3 /checks/run-checks.py --run /checks'
```

The driver writes `result.json` and individual logs. It checks native loading,
fresh signed installation, helper replacement, executable launcher creation,
signed update without a display, graphical OpenGL launch through a terminal
updater, explicit headless game operation, early graphics error logging and
nonzero game exit propagation. It also runs the generated download script,
checks its retained installer output and final exit status, and uses paths with
spaces and shell metacharacters. Xvfb and Mesa software rendering exercise
graphics initialization without requiring a physical GPU. Hardware driver
support and performance still need testing on the affected computer.

## Verification on November 29, 2026

The original published `client_runtime.so` failed to load with `GLIBC_2.38 not
found` in both images. The replacement's highest glibc requirement was 2.30.

| Real-binary check | Ubuntu 20.04.6, glibc 2.31 | Ubuntu 22.04.5, glibc 2.35 |
| --- | --- | --- |
| Rebuilt native library loads and instantiates in Godot | Pass | Pass |
| Fresh signed install, helper replacement, executable shell launchers | Pass | Pass |
| Signed update without a display | Pass | Pass |
| Terminal updater starts graphical OpenGL game | Pass | Pass |
| Early graphics failure retains output and returns an error | Pass | Pass |
| Explicit headless game launch remains headless | Pass | Pass |
| Game exit 17 reaches both launcher and download installer | Pass | Pass |
| Installer log survives helper replacement; shell metacharacters stay literal | Pass | Pass |

The release preparation path also built from committed inputs, restored its
verified cache without recompiling, and removed its owned scratch. Its output
matched the tested library byte-for-byte (SHA-256
`e9367916c056a32a5865db9b31ffafbf91d893455c28ed26346fbd32aadadead`).
Observed native workspace use was approximately 282 MiB, below its 3 GiB budget.
The native core's 45 tests passed. The focused Python regression run passed 273
tests and 71 subtests, with three optional tests skipped and three Windows/WSL
installer tests excluded. Eight additional launcher-argument checks and the
isolated Godot renderer-policy checks passed. These results cover library,
installer and startup behavior with software OpenGL, not in-world FPS or a
physical AMD/Nvidia driver installation.
