"""Seed a fresh Windows world cache using isolated, partial Godot jobs.

No partial job can declare the world complete. The caller always runs
the normal full-scope engine job, catalog checks, install and export checks.
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
import os
from pathlib import Path
import shutil
import stat
import tempfile

import map_geometry_cache as geometry
import release_software_graphics as graphics
from release_world_preparation import (BUILD_OWNER, DESCRIPTOR, HASH, NAMESPACES, POLICY, _copy, data_digest,
                                       digest, hydrate_native, producer_inputs, require, target_key, write_json)


# Keep adjacent chunks together for shared models, but distribute the larger
# islands between workers. Small builds do not amortize another start.
BATCH = 48


def _clone(project, other):
    # Run sibling projects so they all see the same read-only
    # ../eloria-assets. Never share the cook outputs, user profile or editor
    # state. Only link immutable inputs, including the runtime import overlay.
    def exclude(directory, names):
        folder = Path(directory)
        ignored = set()
        if folder == project:
            ignored = {BUILD_OWNER, "prepared-world", "prepared-content", "test-artifacts"}
        elif folder == project / ".godot":
            ignored = {"shader_cache", "editor", "exported", "uid_cache.bin.bak"}
        elif folder == project / Path(DESCRIPTOR).parent:
            ignored = {Path(DESCRIPTOR).name}
        for name in set(names) - ignored:
            path = folder / name
            require(not path.is_symlink() and not path.is_junction(), "Linked world build input")
        return ignored

    def link(source, target):
        parts = Path(source).relative_to(project).parts
        # Read-only Windows links could change source attributes on cleanup.
        if (len(parts) == 1 or (parts[0] == ".godot" and parts[1] != "imported")
                or not os.stat(source).st_mode & stat.S_IWRITE):
            return shutil.copyfile(source, target)
        return os.link(source, target)

    shutil.copytree(project, other, ignore=exclude, copy_function=link, dirs_exist_ok=True)


def _directory(root, relative, *, create=False):
    for component in Path(relative).parts:
        require(component not in (".", "..") and not Path(component).anchor, "Invalid seed directory")
        root = root / component
        if create:
            root.mkdir(exist_ok=True)
        require(root.is_dir() and not root.is_symlink() and not root.is_junction(), "Linked or missing seed directory")
    return root


def _merge(source, destination, relative):
    # The path is computed from validated policy digests, never taken from a
    # reported path. Shared models can appear twice. Metadata must be unique.
    for field in ("entries", "blobs"):
        path = relative / field
        if not (source / path).exists():
            continue
        folder = _directory(source, path)
        out = _directory(destination, path, create=True)
        for item in folder.iterdir():
            require(item.is_file() and not item.is_symlink() and not item.is_junction()
                    and HASH.fullmatch(item.stem)
                    and item.suffix in ((".json",) if field == "entries" else (".scn", ".res", ".rlc")),
                    "Unexpected world seed file")
            target = out / item.name
            if field == "blobs":
                require(digest(item) == item.stem, "World seed blob changed")
            require(not target.is_symlink() and not target.is_junction(), "Linked world seed target")
            if target.exists():
                require(field == "blobs" and digest(target) == item.stem, "Conflicting world seed file")
            else:
                _copy(item, target, links=True)


def _seed(project, profile, godot, plan_path, targets, run_engine, engine_sha):
    write_json(plan_path, {"schema": geometry.SCHEMA, "targets": targets})
    result = geometry.build(project, godot, user_root=profile, plan_path=plan_path, resume=True,
                            rendering_method="forward_plus", release_preparation=True, run_engine=run_engine)
    report = geometry.read_json(Path(result["report"]))
    meta = report.get("release_metadata", {})
    keys = sorted(target_key(row) for row in targets)
    chunks = sorted(target_key(row) for row in targets if row["kind"] == "world" and "__chunk_" in row["id"])
    paving = meta.get("paving_target_keys")
    require(report.get("ok") is True and meta.get("scope_complete") is False
            and meta.get("target_keys") == keys and len(keys) == len(set(keys))
            and meta.get("collision_target_keys") == chunks
            and isinstance(paving, list) and paving == sorted(set(paving)) and set(paving).issubset(chunks)
            and report.get("prepared") == len(targets) and report.get("reused") == 0
            and meta.get("engine_executable_sha256") == engine_sha
            and meta.get("platform") == "Windows" and meta.get("renderer") == "forward_plus",
            "World seed did not cover its assigned targets")
    user = _directory(profile, "Godot/app_userdata/Eloria")
    require(Path(meta.get("user_data_path", "")).resolve() == user, "Unexpected world seed profile")
    return meta, user, {"report": result["report"], "prepared": len(targets)}


def warm_cache(project, users, work, godot, plan, run_engine, engine_sha):
    """Return partial-job diagnostics, or None for single-process preparation."""
    targets = plan["targets"]
    if (len(targets) < 512 or not (project.parent / ".git").is_file()
            or "res://tools/release_world_parallel.py" not in plan.get("producer_inputs", {})
            or any(p.name not in {"world-cache-owner.json", ".release-preparation.lock"} for p in users.iterdir())):
        return None
    workers = min(graphics.local_render_workers(project, users, work), len(targets) // 256)
    if workers < 2:
        return None

    groups = [[] for _ in range(workers)]
    for index, row in enumerate(targets):
        groups[(index // BATCH) % workers].append(row)
    require(len({target_key(row) for row in targets}) == len(targets), "Duplicate world seed target")
    with ExitStack() as cleanup:
        trees = [project]
        # Finish every clone before starting a writer. A filesystem without
        # hard links can still take the original verified single-process path.
        for _ in range(1, workers):
            other = Path(cleanup.enter_context(tempfile.TemporaryDirectory(dir=project.parent, prefix=".rl-world-")))
            try:
                _clone(project, other)
            except OSError:
                return None
            require(producer_inputs(other) == plan["producer_inputs"], "World seed producer changed")
            trees.append(other)

        profiles = [users]
        for i, tree in enumerate(trees[1:], 1):
            profile = work / f"secondary-{i}"
            profile.mkdir()
            hydrate_native(tree, profile)
            profiles.append(profile)
        with ThreadPoolExecutor(max_workers=workers) as pool:
            jobs = [pool.submit(_seed, tree, profiles[i], godot, work / f"seed-{i}.json",
                                groups[i], run_engine, engine_sha) for i, tree in enumerate(trees)]
            results = [job.result() for job in jobs]

        primary, primary_user, _ = results[0]
        local = {"target_keys", "collision_target_keys", "paving_target_keys", "user_data_path"}

        def shared(meta):
            return {k: v for k, v in meta.items() if k not in local}

        require(all(shared(meta) == shared(primary) for meta, _, _ in results[1:]),
                "World seed policies or engine observations differ")
        policies = [primary.get(kind + "_policy") for kind in NAMESPACES]
        require(all(isinstance(key, str) and HASH.fullmatch(key) for key in policies), "Invalid world seed policies")
        compatibility = data_digest([POLICY, *policies, "Windows"])
        native = Path("prepared-world") / compatibility / "geometry" / primary["geometry_policy"]
        require(primary.get("geometry_root") == "res://" + native.as_posix(), "Unexpected world seed geometry root")
        for tree, (_, user, _) in zip(trees[1:], results[1:]):
            _merge(tree, project, native)
            for kind in ("collision", "paving"):
                _merge(user, primary_user, Path(NAMESPACES[kind]) / primary[kind + "_policy"])
    return [detail for _, _, detail in results]
