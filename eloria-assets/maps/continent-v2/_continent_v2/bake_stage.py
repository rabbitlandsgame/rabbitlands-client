"""Render completed islands in an ignored tree, then install only changed files.

The expensive exporters have private directories. The common finish sees all
the new terrain, processes the mesh pool in a stable order, and publishes no
file to either checkout. The parent verifies and installs the results.
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import posixpath
import re
import shutil
import sys
import time

import bake_files

MAPS = Path("eloria-assets/maps")
ISLANDS = MAPS / "continent-v2"
IMAGES = ISLANDS / "_continent_v2/shared-assets"
CANONICAL = MAPS / "nymara-regions/_continent/shared-assets"
MESHES = MAPS / "_shared/meshes"
INDEX = MESHES / "index.json"
POOLS = (IMAGES, MESHES, MAPS / "_shared/images")
# Own only generated files. A local capture, source or recovery bundle
# under the same package must survive regeneration.
LEAVES = re.compile(r"(world\.(glb|json)|world\.part\d+\.bin|roads\.json|coverage-mip\d+\.png"
                    r"|affine-coefficients\.rgba32f\.zst|triangle-ids\.bin\.zst)")
REGION_FILES = {"world.json", "publication.json", "ground-shade.bin", "sea-bed.bin",
                "served-grid.escg.gz", "collision.bin"}


def sha(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError(f"Invalid staged file: {path}")
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def files(folder):
    """Exact output of one unpooled exporter, including the bytes it wants to share."""
    return {p.relative_to(folder).as_posix(): sha(p) for p in sorted(folder.rglob("*")) if p.is_file()}


def checked(root, path):
    if path.is_symlink() or path.resolve() != path or not path.is_relative_to(root):
        raise ValueError(f"Unexpected map path: {path}")
    return path


def owned(root, name):
    folder = root / ISLANDS / name / "client"
    for filename in REGION_FILES:
        path = folder / filename
        if path.exists():
            yield checked(root, path)
    for path in (folder / "chunks").glob("*/*"):
        if re.fullmatch(r"\d+_\d+", path.parent.name) and LEAVES.fullmatch(path.name):
            yield checked(root, path)


def policy_scope(root, files):
    """Audit inherited prototypes as readers, never as rewrite targets.

    A leaf can use a texture inline and inherit it through a shared mesh.
    After deduplication both point at the same image, but the prototype's
    original directory still owns its independent GPU delivery policy.
    """
    readers = {}
    for owner in files:
        if not owner.endswith("/world.json"):
            continue
        manifest = json.loads((root / owner).read_bytes())
        for uri, digest in manifest.get("externalMeshes", {}).items():
            key = Path(posixpath.normpath(posixpath.join(posixpath.dirname(owner), uri)))
            if key.parent != MESHES or key.suffix != ".glb":
                raise ValueError(f"Unexpected mesh reference in {owner}: {uri}")
            if key not in readers:
                readers[key] = sha(checked(root, root / key))
            if readers[key] != digest:
                raise ValueError(f"Mesh digest differs in {owner}: {uri}")
    return sorted(set(files) | {p.as_posix() for p in readers})


def copy(source, target):
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)


class Stage:
    def __init__(self, root, stage, dirty):
        self.root = root
        self.folder = stage
        self.dirty = dirty
        self.before = {}
        self.originals = set()
        self.inputs = {}

    def seed(self, regions, pending=()):
        for path in pending:
            rel = checked(self.root, path).relative_to(self.root)
            self.before[rel] = sha(path) if path.exists() else None
        # Other islands are needed for terrain samples just across a seam.
        # Never use hard links to a writable source file.
        jobs = []
        for name in regions:
            for path in owned(self.root, name):
                rel = path.relative_to(self.root)
                if name in self.dirty:
                    self.originals.add(rel)
                    jobs.append((rel, "original"))
                elif path.name in ("world.json", "world.glb"):
                    jobs.append((rel, "neighbour"))
        for pool in (*POOLS, CANONICAL):
            for path in (self.root / pool).iterdir():
                if path.suffix not in (".glb", ".jpg", ".png", ".webp", ".jpeg") and path.name != "index.json":
                    continue
                jobs.append((path.relative_to(self.root), "pixels" if pool == CANONICAL else "pool"))

        # Independent small files dominate the stage on Windows. Leave
        # cataloguing and all shared mutable state on the publisher thread.
        def snapshot(job):
            rel, kind = job
            source = checked(self.root, self.root / rel)
            if kind == "original":
                return rel, kind, sha(source)
            target = self.folder / rel
            copy(source, target)
            return rel, kind, None if kind == "pixels" else sha(target)

        with ThreadPoolExecutor(max_workers=4) as readers:
            for rel, kind, digest in readers.map(snapshot, jobs):
                if kind == "neighbour":
                    self.inputs[rel] = digest
                elif kind != "pixels":
                    self.before[rel] = digest
        extra = ["godot-client/src/audio/footstep_surface.gd", "godot-client/data/maps/geometry-cache-scope.json"]
        extra.extend(f"godot-client/world_authoring/regions/{name}/{name}.tscn" for name in self.dirty)
        for rel in extra:
            copy(self.root / rel, self.folder / rel)
            self.inputs[rel] = sha(self.folder / rel)

    def assemble(self, name, raw, receipt):
        if files(raw) != receipt or f"{name}/client/pending.json" not in receipt:
            raise ValueError(f"{name}: incomplete or changed raw package")
        for key, digest in receipt.items():
            rel = ISLANDS / key
            if rel.parent == IMAGES:
                if rel.stem != digest:
                    raise ValueError(f"Invalid shared image digest for {key}")
            elif not rel.is_relative_to(ISLANDS / name / "client"):
                raise ValueError(f"Unexpected export: {key}")
            target = checked(self.folder, self.folder / rel)
            if target.exists():
                if sha(target) != digest:
                    raise ValueError(f"Conflicting staged asset: {key}")
            else:
                copy(raw / key, target)
                if sha(target) != digest:
                    raise ValueError(f"Failed to copy {key}")

    def new_files(self, pool):
        return {p for p in (self.folder / pool).iterdir() if p.relative_to(self.folder) not in self.before}

    def install(self, pending, recovery):
        """Resolve additions, retirement and replacement against the pre-render state."""
        updates = {}
        retired = set(self.originals)
        for name in self.dirty:
            for path in owned(self.folder, name):
                rel = path.relative_to(self.folder)
                retired.discard(rel)
                updates[rel] = path
        for pool in POOLS:
            for path in (self.folder / pool).iterdir():
                rel = checked(self.folder, path).relative_to(self.folder)
                if rel in self.before and rel != INDEX:
                    if sha(path) != self.before[rel]:
                        raise ValueError(f"Staging changed an existing shared model or image: {rel}")
                elif path.suffix in (".glb", ".png", ".jpg", ".webp", ".jpeg") or rel == INDEX:
                    updates[rel] = path
        for rel in retired:
            updates[rel] = None
        for path, payload in pending.items():
            rel = checked(self.root, path).relative_to(self.root)
            if rel in updates:
                # A dirty package already carries the new collision bytes.
                if updates[rel] is None or updates[rel].read_bytes() != payload:
                    raise ValueError(f"Conflicting staged publication: {rel}")
                continue
            if rel not in self.before:
                raise ValueError(f"Unexpected pending map file: {rel}")
            updates[rel] = self.folder / rel
            updates[rel].parent.mkdir(parents=True, exist_ok=True)
            updates[rel].write_bytes(payload)
        for rel, digest in self.inputs.items():
            if sha(self.root / rel) != digest:
                raise ValueError(f"Source changed during render: {rel}")
        return promote(self.root, updates, self.before, recovery)


def promote(root, updates, before, recovery):
    """Bound memory to one map file. Retain a checked recovery set on disk."""
    written = []
    changes = {}
    for rel, path in sorted(updates.items()):
        target = checked(root, root / rel)
        actual = sha(target) if target.exists() else None
        if actual != before.get(rel):
            raise ValueError(f"Map changed during render: {rel}")
        desired = sha(path) if path else None
        if desired != actual:
            changes[rel] = (actual, desired)
    if not changes:
        return 0
    recovery.mkdir(parents=True)
    for rel, (old, _) in changes.items():
        if old is not None:
            copy(root / rel, recovery / rel)
            if sha(recovery / rel) != old:
                raise ValueError(f"Bad backup: {rel}")
    report = {str(rel.as_posix()): row for rel, row in changes.items()}
    (recovery / "changes.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    try:
        for rel, (old, new) in changes.items():
            path = root / rel
            if (sha(path) if path.exists() else None) != old:
                raise ValueError(f"Map changed during installation: {rel}")
            data = updates[rel].read_bytes() if new else None
            if new and hashlib.sha256(data).hexdigest() != new:
                raise ValueError(f"Staged bytes changed: {rel}")
            bake_files.replace(path, data)
            written.append(rel)
            if (sha(path) if path.exists() else None) != new:
                raise ValueError(f"Replacement did not read back: {rel}")
    except BaseException:
        for rel in reversed(written):
            path = root / rel
            old, new = changes[rel]
            if (sha(path) if path.exists() else None) == new:
                bake_files.replace(path, (recovery / rel).read_bytes() if old else None)
        raise
    return len(changes)


def finish(root, names):
    """Run in a child with its own pool. Share the inherited prototype lookup."""
    checkout = Path(__file__).resolve().parents[4]
    if not root.is_relative_to(checkout / ".local") or not (root / INDEX).is_file():
        raise ValueError("Choose the baker's private geometry stage")
    os.environ["ELORIA_MAPS_ROOT"] = str(root / MAPS)
    import publish_client as client
    if client.PF.MAPS != root / MAPS:
        raise ValueError("Shared mesh pool does not belong to this stage")
    inherited = client.continent_inherited_prototypes()
    for name in names:
        if not re.fullmatch("[a-z0-9_]+", name):
            raise ValueError("Unexpected island")
        start = time.monotonic()
        out = root / ISLANDS / name / "client"
        pending = out / "pending.json"
        record = json.loads(pending.read_bytes())
        if record["region"] != name:
            raise ValueError(f"{name}: wrong package")
        print(f"Finishing {name}", flush=True)
        client.finish_package(out, record, inherited, road_root=root)
        pending.unlink()
        print(f"Finished {name} in {time.monotonic()-start:.2f}s", flush=True)


if __name__ == "__main__":
    finish(Path(sys.argv[1]).resolve(), sys.argv[2:])
