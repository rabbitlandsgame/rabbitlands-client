"""Package signed client updates for public GitHub Releases.

Payload files are divided into small ZIP entries (bounded extraction memory),
and the resulting ZIP is divided into assets below GitHub's 2 GiB limit.
"""
from __future__ import annotations

import hashlib
import json
import re
import shutil
import subprocess
import zipfile
from pathlib import Path
from typing import BinaryIO
from release_storage import PartWriter

CHUNK_BYTES = 8 * 1024 * 1024
# GitHub-hosted parts (the versioned release and the client-assets pools), the
# schema-1 tarball and the offline installer's slices.
PART_BYTES = 256 * 1024 * 1024
# Package parts on Cloudflare R2 (desktop/v1/parts/<sha256>.bin, design Q10).
# A failed part restarts from zero, so the smaller part bounds a retry, and it
# stays far below the edge's 512 MB cache limit. Content packed for R2 passes
# it to asset_packages.build(part_bytes=...); GitHub-hosted parts keep PART_BYTES.
R2_PART_BYTES = 64 * 1024 * 1024
# The largest part the updater accepts (package_updates.gd validate).
MAX_PART_BYTES = 256 * 1024 * 1024
MAX_ANCESTORS = 100000


def digest(path: Path) -> str:
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def identity(repo: Path, sha: str, platform: str, public_key: Path | None,
             repository: str, distribution: str = "github", *, release_build: bool = False) -> dict:
    if distribution not in {"github", "steam", "standalone"}:
        raise ValueError("unsupported client distribution")
    if not re.fullmatch(r"[0-9a-f]{40}", sha):
        raise ValueError("client release requires a full Git commit")
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("GitHub repository must be OWNER/REPO")
    shallow = subprocess.check_output(["git", "rev-parse", "--is-shallow-repository"], cwd=repo, text=True).strip()
    if shallow != "false":
        raise ValueError("fetch the full client history before packaging ancestry checks")
    ancestors = subprocess.check_output(["git", "rev-list", sha], cwd=repo, text=True).splitlines()
    if len(ancestors) > MAX_ANCESTORS:
        raise ValueError("client history exceeds the update handshake limit")
    pem = public_key.read_text(encoding="ascii") if public_key else ""
    if public_key and ("PRIVATE KEY" in pem or "PUBLIC KEY" not in pem):
        raise ValueError("update-public-key must contain a public RSA key only")
    result = {"schema": 1, "commit": sha, "platform": platform,
              "ancestors": ancestors, "public_key": pem, "repository": repository,
              "distribution": distribution, "release_build": release_build}
    if release_build:
        # The build, content verifier and signer independently recreate this
        # descriptor. They must all see the same publication for this commit.
        import map_release
        publication = map_release.committed_key(repo, sha)
        if publication is not None:
            result["map_publication_sha256"] = publication
    return result


def build_payload(stage: Path, output: Path | BinaryIO) -> tuple[int, int]:
    inventory = []
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED, compresslevel=1, allowZip64=True) as archive:
        paths = sorted(path for root in ("app", "eloria-assets")
                       for path in (stage / root).rglob("*") if path.is_file())
        for index, path in enumerate(paths):
            if path.is_symlink():
                raise ValueError("release payloads cannot include symlinks")
            relative = path.relative_to(stage).as_posix()
            entry = {"path": relative, "size": path.stat().st_size, "sha256": digest(path)}
            inventory.append(entry)
            with path.open("rb") as handle:
                chunk = 0
                while data := handle.read(CHUNK_BYTES):
                    archive.writestr(f"files/{index:06d}/{chunk:06d}", data)
                    chunk += 1
        archive.writestr("inventory.json", json.dumps(inventory, separators=(",", ":")))
    return len(inventory), sum(item["size"] for item in inventory)


def split_payload(archive: Path, base_url: str, part_bytes: int = PART_BYTES) -> list[dict]:
    parts = []
    with archive.open("rb") as source:
        index = 1
        while True:
            first = source.read(min(CHUNK_BYTES, part_bytes))
            if not first:
                break
            path = archive.with_name(f"{archive.name}.{index:03d}")
            remaining = part_bytes
            sha = hashlib.sha256()
            with path.open("wb") as target:
                data = first
                while data:
                    target.write(data)
                    sha.update(data)
                    remaining -= len(data)
                    if not remaining:
                        break
                    data = source.read(min(CHUNK_BYTES, remaining))
            parts.append({"url": f"{base_url}/{path.name}", "size": path.stat().st_size,
                          "sha256": sha.hexdigest()})
            index += 1
    return parts


def export_launcher(stage: Path, metadata: dict, godot: Path, source: Path,
                    preset_text: str, preset_name: str, run_godot, logs: Path, *, cache=None,
                    template: Path | None = None, template_choice: str | None = None) -> dict:
    """The updater (and the uninstaller, the same bytes under another name) in `stage`.

    Delegates to desktop_helpers.export_into, the exporter the R2 workflow
    uses: the project is generated at logs/updater-project from `source`'s
    updater scripts and branding plus the release trust (no commit, so
    asset-only releases keep the helper), and exported with the helper's own
    fixed preset. `preset_text` (the game's presets) no longer shapes the
    helper, so a game preset change never changes helper bytes; `preset_name`
    must name the platform's preset. `cache` keeps exports by
    desktop_helpers.fingerprint (the project, the editor and the pinned helper
    template of helper_template.json; `template_choice` overrides its select,
    `template` is that template's file, else it is fetched only for an export).
    Returns the helper rows in the legacy pool form.
    """
    import desktop_helpers
    platform = metadata["platform"]
    if desktop_helpers.PRESET_NAMES.get(platform) != preset_name:
        raise ValueError(f"The updater helper exports with the {platform} preset, not {preset_name!r}.")
    (stage / "RabbitLands-updater.pck").unlink(missing_ok=True)
    # A refusal is a desktop_helpers.HelperError, a ValueError with a stable code.
    helper = desktop_helpers.export_into(stage, source, metadata, platform=platform, godot=godot,
                                         run_godot=run_godot, project=logs / "updater-project",
                                         work=logs / "updater-export", cache=cache, template=template,
                                         template_choice=template_choice)
    if not all(path.is_file() for path in helper.paths):
        raise ValueError("updater export is incomplete")
    return helper.rows


def publish_artifacts(stage: Path, metadata: dict, private_key: Path,
                      godot: Path, source: Path, run_godot, logs: Path,
                      *, accept_part=None, budget=None, shared=False,
                      previous_packages=None, reuse_package=None) -> list[Path]:
    """Build, sign and verify the release manifest of `stage`.

    The payload comes from release_manifest.release_payload, the writer the R2
    workflow signs through as well, as canonical bytes: equal rows give a
    byte-equal payload (and, signing being deterministic, manifest) on both
    paths. The schema is the lowest the rows need that the packaged reader
    (`source`/src/updates) reads: 2, or 3 once packages carry zstd rows.
    """
    import release_manifest
    commit = metadata["commit"]
    platform = metadata["platform"]
    tag = f"client-{commit}"
    base = f'https://github.com/{metadata["repository"]}/releases/download/{tag}'
    import asset_packages
    import shared_release_assets as shared_assets
    capabilities = release_manifest.folder_capabilities(source)
    downloads = shared_assets.base(metadata["repository"]) if shared else base
    packages = asset_packages.build(stage, downloads, accept_part=accept_part, budget=budget, shared=shared,
                                    previous_packages=previous_packages, reuse_package=reuse_package)
    defaults = stage / "launcher-defaults.json"
    launch_args = json.loads(defaults.read_text()).get("args", []) if defaults.is_file() else []
    rows = {}
    helpers = []
    extension = "exe" if platform == "windows" else "x86_64"
    for kind in ("updater", "uninstall"):
        original = stage / f"RabbitLands-{kind}.{extension}"
        filename = shared_assets.name(digest(original), kind, extension) if shared else f"{stage.name}-{kind}.{extension}"
        path = stage.parent / filename
        # Keep runner accounting bounded: link the existing helper, no copy.
        if path.exists():
            if path.stat().st_size != original.stat().st_size or digest(path) != digest(original):
                raise ValueError("A local bootstrap checksum conflicts with its shared filename.")
        else:
            path.hardlink_to(original)
        rows[kind] = {"url": f"{downloads}/{path.name}", "size": path.stat().st_size, "sha256": digest(path)}
        helpers.append(path)
    # Every row is in hand: refuse what the packaged reader cannot read before any helper upload.
    release = release_manifest.release_payload(
        schema=release_manifest.release_schema(packages, capabilities), repository=metadata["repository"],
        commit=commit, ancestors=metadata["ancestors"], platform=platform, version=stage.name, packages=packages,
        helpers=rows, launch_args=launch_args, capabilities=capabilities)
    if accept_part:
        for kind, path in zip(("updater", "uninstall"), helpers):
            accept_part(path, rows[kind])
            path.unlink()
    payload = logs / "release-payload.json"
    payload.write_bytes(release_manifest.payload_bytes(release))
    manifest = stage.parent / f"{stage.name}-{platform}.json"
    run_godot(godot, ["--headless", "--path", str(logs / "updater-project"), "--script",
                     str(source / "tools" / "sign_client_release.gd"), "--", "sign",
                     str(private_key.resolve()), str(payload), str(manifest)], logs / "release-sign.log", timeout=120)
    # Verify that the configured public key actually matches the signing key.
    request = logs / "verify-release.json"
    request.write_text(json.dumps({"manifest": str(manifest), "identity": metadata}), encoding="utf-8")
    run_godot(godot, ["--headless", "--path", str(logs / "updater-project"), "--script",
                     str(source / "tools" / "verify_client_release.gd"), "--", str(request)],
              logs / "release-verify.log", timeout=120)
    alias = stage.parent / f"RabbitLands-{platform}.json"
    shutil.copyfile(manifest, alias)
    policy = stage.parent / f"{stage.name}-server-policy.json"
    policy.write_text(json.dumps({"schema": 1, "required_commit": commit, "enforce": True,
                                 "manifests": {platform: f"{base}/{manifest.name}"}}, indent=2), encoding="utf-8")
    instructions = stage.parent / f"{stage.name}-github-release.txt"
    assets = [manifest, alias, *helpers] + [stage.parent / part["url"].rsplit("/", 1)[1] for part in release["parts"]]
    instructions.write_text(
        f'Create public GitHub Release {tag} in {metadata["repository"]}, targeting client commit {commit}.\n'
        'Upload these assets (all download parts are under 2 GiB):\n'
        + "\n".join(str(path) for path in assets)
        + f'\n\nAfter uploads complete, copy {policy.name} to the server profile as client_updates.json.\n'
        'Merge windows/linux manifest rows if publishing both platforms. Connected players are notified within 30 seconds.\n',
        encoding="utf-8")
    if shared:
        with instructions.open("a", encoding="utf-8") as output:
            output.write("\nUse build_release.py upload for a combined build. Checksum-named packages and helpers belong in the shared client-assets release, not the versioned installer release.\n")
    return assets + [policy, instructions]


def export_installer_helper(stage: Path, godot: Path, tools_source: Path,
                            preset_text: str, run_godot, logs: Path) -> Path:
    """Build the small setup helper; the selected game's bytes stay untouched."""
    project = logs / "installer-project"
    scripts = project / "src/updates"
    scripts.mkdir(parents=True, exist_ok=True)
    for name in ("release.gd", "package_updates.gd", "package_download.gd", "update_transport.gd"):
        shutil.copyfile(tools_source / "src/updates" / name, scripts / name)
    shutil.copyfile(tools_source / "tools/install_client_payload.gd", project / "install.gd")
    data = project / "data"
    data.mkdir(exist_ok=True)
    shutil.copyfile(stage / "app/client-release.json", data / "client_release.json")
    shutil.copyfile(stage.parent / f"{stage.name}-windows.json", data / "install_manifest.json")
    branding = project / "assets/branding"
    branding.mkdir(parents=True, exist_ok=True)
    for name in ("rabbitlands-icon.ico", "rabbitlands-mark-64.png"):
        shutil.copyfile(stage / "app/assets/branding" / name, branding / name)
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="Rabbit Lands Setup"\n'
        'config/use_custom_user_dir=true\nconfig/custom_user_dir_name="Godot/app_userdata/Eloria"\n'
        'run/flush_stdout_on_print=true\n'
        'run/main_scene="res://main.tscn"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n', encoding="utf-8")
    (project / "main.tscn").write_text(
        '[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://install.gd" id="1"]\n'
        '[node name="Installer" type="Node"]\nscript=ExtResource("1")\n', encoding="utf-8")
    preset_text = preset_text.replace('binary_format/embed_pck=false', 'binary_format/embed_pck=true')
    (project / "export_presets.cfg").write_text(preset_text, encoding="utf-8")
    run_godot(godot, ["--headless", "--path", str(project), "--import"], logs / "installer-import.log", timeout=120)
    helper_hash = hashlib.sha256((project / "install.gd").read_bytes()
        + (scripts / "release.gd").read_bytes() + (data / "install_manifest.json").read_bytes()).hexdigest()[:12]
    binary = logs / f"RabbitLands-install-{helper_hash}.exe"
    run_godot(godot, ["--headless", "--path", str(project), "--export-release", "Windows Desktop", str(binary)],
              logs / "installer-export.log", timeout=120)
    if not binary.is_file():
        raise ValueError("The online installer helper export is incomplete.")
    return binary
