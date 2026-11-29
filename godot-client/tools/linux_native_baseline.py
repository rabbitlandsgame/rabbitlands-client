"""Build the shipping Linux native payload in a pinned glibc 2.31 environment.

The source snapshot contains verified committed build inputs, no Git metadata,
credentials, game assets or player data. The same entry point works on CI Linux
and a Windows developer's Docker Desktop. Nothing signs, uploads or publishes.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

import build_client_runtime as builder
import client_runtime_package as package
import linux_abi

DOCKERFILE = Path("godot-client/tools/linux-native/Dockerfile")


def ensure_image(recipe: Path, run=None) -> tuple[str, str]:
    docker = shutil.which("docker")
    if not docker:
        raise ValueError("Docker is required for the Ubuntu 20.04 Linux native baseline")
    image = "rabbitlands-linux-native:" + hashlib.sha256(recipe.read_bytes()).hexdigest()[:20]
    (run or builder.run)([docker, "build", "--platform", "linux/amd64", "--tag", image, str(recipe.parent)])
    return docker, image


def toolchain_identity() -> dict:
    tools = Path(__file__).resolve().parent
    docker, image = ensure_image(tools / "linux-native/Dockerfile")
    probe = ("import sys,json;sys.path.insert(0,'/tools');import build_client_runtime as b;"
             "print(json.dumps(b.toolchain_identity('linux','cargo',b.RUST_VERSION,'cmake','/usr/bin/ninja',b.build_environment('linux'))))")
    return json.loads(builder.output([docker, "run", "--rm", "--platform", "linux/amd64", "--mount",
                                      f"type=bind,source={tools},target=/tools,readonly", image, "python", "-c", probe]))


def build(repository: Path, commit: str, work: Path, *, jobs=2, run=None) -> Path:
    import release_native_runtime as release
    run = run or builder.run
    repository, work = Path(repository).resolve(), Path(work).resolve()
    if not 1 <= jobs <= 8 or work == repository or repository.is_relative_to(work):
        raise ValueError("Invalid Linux baseline build directory or job count")
    if work.exists() and any(work.iterdir()):
        raise ValueError("Linux baseline build directory must start empty")
    source, expected = release.git_source_identity(repository, commit)
    work.mkdir(parents=True, exist_ok=True)
    snapshot, scratch, payload = work / "source", work / "scratch", work / "native-payload"
    for folder in (snapshot, scratch, payload):
        folder.mkdir()
    for relative, blob in expected.items():
        data = subprocess.check_output(["git", "-C", str(repository), "show", f"{commit}:{relative}"])
        if hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest() != blob:
            raise ValueError("Linux build snapshot differs from selected Git blob: " + relative)
        destination = snapshot / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(data)
    recipe = snapshot / DOCKERFILE
    docker, image = ensure_image(recipe, run)
    command = [docker, "run", "--rm", "--platform", "linux/amd64", "--cpus", str(jobs),
               "--cidfile", str(work / "container-id"),
               "--mount", f"type=bind,source={snapshot},target=/source,readonly",
               "--mount", f"type=bind,source={scratch},target=/build",
               "--mount", f"type=bind,source={payload},target=/payload",
               "--env", "CARGO_HOME=/build/cargo-home"]
    if os.name != "nt":
        command += ["--user", f"{os.getuid()}:{os.getgid()}"]
    command += [image, "python", "/source/godot-client/tools/build_client_runtime.py",
                "--repository", "/source", "--platform", "linux", "--jobs", str(jobs),
                "--build-root", "/build/runtime", "--dependency-dir", "/build/godot-cpp",
                "--out", "/payload", "--ninja", "/usr/bin/ninja"]
    try:
        run(command)
    except BaseException:
        # A budget cancellation kills the Docker client. Explicitly stop only
        # its recorded container before the caller removes mounted scratch.
        cid = work / "container-id"
        container = cid.read_text().strip() if cid.is_file() else ""
        if re.fullmatch(r"[0-9a-f]{64}", container):
            subprocess.run([docker, "rm", "--force", container], check=False, timeout=30)
        raise
    abi = linux_abi.audit(payload / package.LIBRARIES["linux"])
    manifest_path = payload / "runtime-manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest["linux_abi"] = abi
    manifest["baseline_image"] = image
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    (payload / ".gdignore").write_text("", encoding="utf-8")
    # Compare with the committed snapshot, not a later edit of the caller's tree.
    package.validate_payload(payload, snapshot, "linux")
    (work / "linux-baseline-build.json").write_text(json.dumps({
        "commit": commit, "source": source, "image": image, "abi": abi,
        "library_sha256": package.sha256(payload / package.LIBRARIES["linux"]),
        "cache_hit": False}, indent=2) + "\n", encoding="utf-8")
    return payload


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=2)
    options = parser.parse_args()
    print(build(options.repository, options.commit, options.work, jobs=options.jobs))
