"""Stable, deterministic update packages, streamed one bounded part at a time.

Package membership depends on paths and the size class of content-addressed
world scenes. Adding a file never moves its neighbours to another package.
"""
from __future__ import annotations

from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
import hashlib
import json
from pathlib import Path
import re
import zipfile

import client_release
from release_storage import PartWriter

PREPARED_WORLD_BLOB_BUCKETS = 128
PREPARED_SCENE_BUCKETS = 96
PREPARED_MODEL_BUCKETS = 16
PREPARED_PHYSICS_BUCKETS = 16
PHYSICS_METADATA_BUCKETS = 4
LARGE_SCENE_BYTES = 1024 * 1024
LARGE_SCENE_BUCKETS = 32
PREPARED_WORLD_METADATA_BUCKETS = 8
SHARED_MODEL_BUCKETS = 64
MAP_CHUNK_BUCKETS = 16
MAP_TEXTURE_BUCKETS = 128
MAP_METADATA_BUCKETS = 8
# Actor VRAM sidecars (AT-C3: app/assets/actors/<a>/<b>/.../vram/*, the .evt
# files and their index.json) are a group of their own per actor folder,
# actors-<a>-<b>-textures. Existing actor files keep their packages, so a
# code-only or GLB-only release downloads no sidecars and a sidecar change
# re-downloads no GLB package.
ACTOR_TEXTURE_BUCKETS = 32
SIDECAR_DIRECTORY = "vram"
# The release descriptor names the commit, so its bytes change in every
# release. The packager writes it twice: app/client-release.json for the
# updater and launcher, and the loose app/data/client_release.json copy (the
# PCK carries a third). A package of its own keeps that change out of the
# PCK's package and out of a records bucket of unrelated loose files.
RELEASE_DESCRIPTOR_PACKAGE = "release-descriptor"
RELEASE_DESCRIPTOR_PATHS = frozenset({"app/client-release.json", "app/data/client_release.json"})
# A split PCK (W2-UD-06, tools/pck_split.py): app/RabbitLands.pck is the core
# pack and stays "client"; each content pack beside it, app/packs/<name>.pck, is
# a package of its own, pck-<name>, so a release re-downloads exactly the packs
# whose bytes changed (a code-only release: none of them).
CONTENT_PACK = re.compile(r"^app/packs/([a-z0-9][a-z0-9-]{0,62})\.pck$")
# How many parts one build may write. Partitioned shared parts (the sixteen
# client-assets-<hex> pools, and the R2 content set, whose URLs are rewritten
# after the build) may number up to the R2-aware reader's cap,
# desktop_r2.READER_CAP_W1A (W1a/W2, design Q10): smaller R2 parts and the AT-C3
# sidecar packages need the room. One GitHub release holds at most 1,000 assets,
# so a versioned release (shared=False) and the single legacy pool (shared=True)
# keep the older bound, which leaves room for the installers and manifests.
MAX_PARTS = 2000
MAX_RELEASE_PARTS = 850
MAX_PACK_WORKERS = 4
CLIENT = Path(__file__).resolve().parents[1]


def package_limit(source: Path = CLIENT) -> int:
    """How many packages the updater in `source` reads: the smallest
    `release.packages.size() > N` check in its package_updates.gd (850 before the
    R2-aware reader, 2000 with it), never more than MAX_PARTS. build() writes no
    more, so the updater and setup helper of this tree can read what it builds."""
    import release_manifest
    path = Path(source) / "src/updates/package_updates.gd"
    text = path.read_text(encoding="utf-8") if path.is_file() else ""
    return min(MAX_PARTS, release_manifest.reader_capabilities("", text).package_limit)


def package_id(relative: str, *, size: int = 0) -> str:
    """Pass the inventory size for native scenes, whose paths include their digest."""
    parts = relative.split("/")
    bucket_key = relative
    if relative in ("app/RabbitLands.exe", "app/RabbitLands.x86_64"):
        return "engine"
    if relative in RELEASE_DESCRIPTOR_PATHS:
        return RELEASE_DESCRIPTOR_PACKAGE
    if relative == "app/RabbitLands.pck":
        return "client"
    content_pack = CONTENT_PACK.match(relative)
    if content_pack:
        return "pck-" + content_pack.group(1)
    if relative.startswith("app/prepared-world/") and len(parts) >= 4:
        # Compatibility describes native format/renderer policy, never the
        # game release. Code-only releases can reuse every world package.
        # Hashing also keeps IDs bounded without truncating distinct variants.
        variant = hashlib.sha256(parts[2].encode()).hexdigest()[:16]
        prefix = "prepared-world-" + variant
        if len(parts) == 4 and parts[3] == "catalog.json":
            return prefix + "-catalog"
        # Scenes, shared meshes and physics change independently. Divide the
        # 128 ordinary payload buckets between them. Only content-addressed
        # scenes use a size class, which is fixed for each content address.
        native = len(parts) == 7 and parts[5] == "blobs"
        physics = parts[3] in ("collision", "paving")
        if native and parts[3] == "geometry" and re.fullmatch(r"[0-9a-f]{64}\.scn", parts[6]):
            if size >= LARGE_SCENE_BYTES:
                group, slots = prefix + "-large-scenes", LARGE_SCENE_BUCKETS
            else:
                group, slots = prefix + "-blobs", PREPARED_SCENE_BUCKETS
        elif native and parts[3] == "geometry" and re.fullmatch(r"[0-9a-f]{64}\.res", parts[6]):
            group, slots = prefix + "-model-blobs", PREPARED_MODEL_BUCKETS
        elif native and physics and re.fullmatch(r"[0-9a-f]{64}\.(rlc|res)", parts[6]):
            group, slots = prefix + "-physics-blobs", PREPARED_PHYSICS_BUCKETS
        elif "blobs" in parts[3:-1]:
            group, slots = prefix + "-blobs", PREPARED_WORLD_BLOB_BUCKETS
        elif physics and len(parts) == 7 and parts[5] == "entries" and parts[6].endswith(".json"):
            group, slots = prefix + "-physics-metadata", PHYSICS_METADATA_BUCKETS
        else:
            group, slots = prefix + "-metadata", PREPARED_WORLD_METADATA_BUCKETS
    elif relative == "app/data/maps/prepared-world.json":
        return "world-descriptor"
    elif relative.startswith(("app/data/maps/", "app/data/world/")):
        group, slots = "world-records", MAP_METADATA_BUCKETS
    elif relative.startswith("app/assets/actors/"):
        group, slots = "actors-" + "-".join(parts[3:5]), 16
        if SIDECAR_DIRECTORY in parts[5:-1]:
            group, slots = group + "-textures", ACTOR_TEXTURE_BUCKETS
    elif relative.startswith("eloria-assets/maps/"):
        group = "map-" + parts[2]
        if re.fullmatch(r"eloria-assets/maps/_shared/meshes/[0-9a-f]{64}\.glb", relative):
            group, slots = "shared-models", SHARED_MODEL_BUCKETS
        elif "/vram/" in relative and relative.endswith(".evt"):
            group, slots = group + "-textures", MAP_TEXTURE_BUCKETS
        elif relative.endswith(".json"):
            group, slots = group + "-metadata", MAP_METADATA_BUCKETS
        elif len(parts) >= 8 and parts[4:6] == ["client", "chunks"]:
            # A chunk's mesh, collision, coverage and triangle IDs are normally
            # updated together. Keep the whole chunk in one download.
            group, slots = group + "-chunks", MAP_CHUNK_BUCKETS
            bucket_key = "/".join(parts[:7])
        elif relative.startswith("eloria-assets/maps/continent-v2/_continent_v2/shared-assets/"):
            group, slots = group + "-images", 8
        else:
            slots = 8
    elif relative.startswith("app/assets/world/underground/"):
        group, slots = "assets-world-underground", 8
    elif relative.startswith("app/assets/audio/"):
        group, slots = "audio", 8
    elif relative.startswith("app/assets/"):
        group, slots = "assets-" + parts[2], 8
    else:
        group, slots = "records", 8
    # Fixed buckets also bound large collections of models and shared textures.
    group = re.sub(r"[^a-z0-9-]", "-", group.lower())[:72].strip("-")
    bucket = int(hashlib.sha256(bucket_key.encode()).hexdigest()[:8], 16) % slots
    return f"{group}-{bucket:02d}"


def file_package_id(path: Path, relative: str) -> str:
    """Use the same grouping on disk as for an already hashed inventory."""
    return package_id(relative, size=path.stat().st_size if relative.endswith(".scn") else 0)


def write_payload(stage: Path, files: list[dict], output) -> None:
    def write(archive, name, data):
        info = zipfile.ZipInfo(name, (1980, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.create_system = 3
        info.external_attr = 0o100644 << 16
        archive.writestr(info, data, compresslevel=1)

    with zipfile.ZipFile(output, "w", allowZip64=True) as archive:
        for index, entry in enumerate(files):
            path = stage / entry["path"]
            with path.open("rb") as source:
                chunk = 0
                while data := source.read(client_release.CHUNK_BYTES):
                    write(archive, f"files/{index:06d}/{chunk:06d}", data)
                    chunk += 1
        write(archive, "inventory.json", json.dumps(files, separators=(",", ":")).encode())


def build(stage: Path, base: str, *, accept_part=None, budget=None, shared=False,
          previous_packages=None, reuse_package=None, part_bytes: int | None = None, workers: int = 1) -> list[dict]:
    """Package rows for the stage's app/ and eloria-assets/ files.

    part_bytes: the size of each new part (default client_release.PART_BYTES;
    client_release.R2_PART_BYTES for content packed for R2). A reused package
    keeps its earlier parts, whatever their size.

    Offline builds may hash and compress independent packages concurrently.
    Keep the original single writer for streaming uploads and budgeted builds.
    Reuse decisions and final inventory order always follow sorted package ids.
    """
    part_bytes = client_release.PART_BYTES if part_bytes is None else part_bytes
    if type(part_bytes) is not int or not 0 < part_bytes <= client_release.MAX_PART_BYTES:
        raise ValueError("Invalid package part size.")
    if type(workers) is not int or not 1 <= workers <= MAX_PACK_WORKERS:
        raise ValueError(f"Use 1 to {MAX_PACK_WORKERS} package workers.")
    if accept_part is not None or budget is not None:
        workers = 1
    groups = defaultdict(list)
    seen = set()
    for root in ("app", "eloria-assets"):
        for path in sorted((stage / root).rglob("*")):
            if path.is_symlink():
                raise ValueError("Update packages cannot include links.")
            if not path.is_file():
                continue
            relative = path.relative_to(stage).as_posix()
            if relative.lower() in seen:
                raise ValueError("Update packages contain case-colliding paths.")
            seen.add(relative.lower())
            groups[file_package_id(path, relative)].append((path, relative))

    def inventory(name):
        return [{"path": relative, "size": path.stat().st_size, "sha256": client_release.digest(path)}
                for path, relative in groups[name]]

    def compress(name):
        files = inventories[name]
        archive = stage.parent / f"{stage.name}.pkg.{name}.zip"
        with PartWriter(archive, base, part_bytes, accept_part, budget, shared=shared) as writer:
            write_payload(stage, files, writer)
        return {"id": name, "sha256": writer.sha256, "size": writer.size,
                "unpacked_size": sum(f["size"] for f in files),
                "file_count": len(files), "files": files, "parts": writer.parts}

    names = sorted(groups)
    results, pending = {}, []
    with (ThreadPoolExecutor(workers) if workers > 1 else nullcontext()) as pool:
        rows = pool.map(inventory, names) if pool else map(inventory, names)
        inventories = dict(zip(names, rows))
        for name in names:
            previous = (previous_packages or {}).get(name)
            if (shared and previous and previous.get("files") == inventories[name] and reuse_package
                    and reuse_package(previous)):
                results[name] = previous
            elif pool:
                pending.append(name)
            else:
                results[name] = compress(name)
        if pool:
            # Start the largest archives first to avoid leaving a big file until last.
            pending.sort(key=lambda key: sum(f["size"] for f in inventories[key]), reverse=True)
            results.update(zip(pending, pool.map(compress, pending)))
    packages = [results[name] for name in names]
    parts = sum(len(p["parts"]) for p in packages)
    if (not packages or len(packages) > package_limit()
            or parts > (MAX_PARTS if shared == "partitioned" else MAX_RELEASE_PARTS)):
        raise ValueError("Invalid package count; leave room for installers and platform metadata.")
    return packages
