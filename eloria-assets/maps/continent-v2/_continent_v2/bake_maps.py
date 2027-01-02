"""Bake the active territories and validate a paired client/server map release.

All products stay local. The cache belongs to this worktree and is disposable.
Run with --plan to see which scene snapshots can be used again.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from contextlib import ExitStack, contextmanager
from functools import lru_cache
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

import bake_files
import frames

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
PROJECT = ROOT / "godot-client"
TOOLS = ROOT / "eloria-assets/tools"
PACKAGE = HERE.parent
SCENE = "continent-authoring.json"


sys.path.extend((str(TOOLS), str(PROJECT / "tools")))


def code_hash(path):
    return hashlib.sha256(path.read_bytes().replace(b"\r\n", b"\n")).hexdigest()


def serialise(data):
    return (json.dumps(data, indent=1, ensure_ascii=False) + "\n").encode()


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def fingerprint(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def load(path):
    return json.loads(path.read_bytes())


def current(path, expected):
    if not path.is_file():
        return False
    try:
        return load(path) == expected
    except (ValueError, OSError):
        return False


def save(path, data):
    bake_files.install({path: (json.dumps(data, indent=2, sort_keys=True) + "\n").encode()})


def scene_inputs(doc, directory, digest):
    """Verify the snapshot's actual sources, including imported textures and loose prototype GLBs."""
    sources = doc["sources"]
    paths = [sources["scene"], sources["authoringSpec"], *sources["dependencies"]]
    paths.extend(item["bakedSource"] for item in doc["objects"] if item.get("bakedSource"))
    imports = {}
    seen = {}
    for value in paths:
        name, expected = value["path"], value["sha256"]
        if name in seen and seen[name] == expected:
            continue
        path = ROOT / name
        physical = path.resolve()
        if not (physical.is_relative_to(PROJECT) or physical.is_relative_to(ROOT / "eloria-assets")):
            raise ValueError(f"Invalid scene dependency: {name}")
        if digest(path) != expected:
            raise ValueError(f"Input differs from scene bake: {name}")
        seen[name] = expected
        meta = path.with_name(path.name + ".import")
        if meta.is_file():
            imports[name] = digest(meta)
    for key in ("baseColors", "baseHeights", "resolvedHeights"):
        row = doc["terrain"][key]
        path = directory / row["path"]
        if path.resolve().parent != directory or sha(path) != row["sha256"]:
            raise ValueError(f"Invalid {key} buffer in {directory}")
    return fingerprint(imports)


class Bake:
    def __init__(self, args):
        self.args = args
        self.work = args.work.resolve()
        self.server = args.server.resolve()
        self.regions = frames.regions(ROOT)
        self.logs = self.work / "logs"
        self.scenes = self.work / "scenes"
        self.collision = self.work / "collision"
        self.engine = shutil.which(str(args.godot))
        if self.engine is None:
            raise ValueError("Pass a Godot executable with --godot")
        self.engine = Path(self.engine).resolve()
        self.digest = lru_cache(None)(sha)
        self.summary = {"steps": {}, "scenes": {}}
        self.env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1", PYTHONUTF8="1", PYTHONUNBUFFERED="1")
        # Sandbox map-root and import overrides must not redirect a release.
        self.env.pop("ELORIA_MAPS_ROOT", None)
        self.env["ELORIA_SERVER_ROOT"] = str(self.server)
        self.env.update(self.profile(self.work / "godot-profile"))

    @staticmethod
    def profile(path):
        return dict.fromkeys(("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"),
                             str(path))

    def run(self, label, tool, *args, maps_root=None):
        command = [str(self.engine)] if tool == self.engine else [sys.executable, "-B", str(tool)]
        started = time.monotonic()
        print(f"Building {label}", flush=True)
        self.logs.mkdir(parents=True, exist_ok=True)
        path = self.logs / (label + ".log")
        with path.open("wb") as log:
            env = self.env if maps_root is None else dict(self.env, ELORIA_MAPS_ROOT=str(maps_root))
            if tool == self.engine:
                # Workers may share read-only imports, never Godot's writable profile.
                profile = self.work / "godot-profile" / label
                profile.mkdir(parents=True, exist_ok=True)
                env = dict(env, **self.profile(profile))
            result = subprocess.run(command + list(map(str, args)), env=env, cwd=ROOT,
                                    stdout=log, stderr=subprocess.STDOUT)
        elapsed = round(time.monotonic() - started, 2)
        self.summary["steps"][label] = elapsed
        if result.returncode:
            raise ValueError(f"{label} failed. See {path}\n" + path.read_text(errors="replace")[-900:])
        print(f"Completed {label} in {elapsed:g}s", flush=True)

    @contextmanager
    def phase(self, label):
        """Account for work inside this process as well as child commands."""
        start = time.monotonic()
        print(f"Starting {label}", flush=True)
        yield
        elapsed = round(time.monotonic() - start, 2)
        self.summary.setdefault("phases", {})[label] = elapsed
        print(f"Completed {label} in {elapsed:g}s", flush=True)

    def snapshot(self, region):
        return self.scenes / region / SCENE

    def bake_args(self):
        return [item for name in self.regions for item in ("--bake", f"{name}={self.scenes / name}")]

    def scene_receipt(self, region, producer):
        path = self.snapshot(region)
        doc = load(path)
        scene = f"godot-client/world_authoring/regions/{region}/{region}.tscn"
        if doc["regionId"] != region or doc["sources"]["scene"]["path"] != scene:
            raise ValueError(f"Wrong scene in {path}")
        imports = scene_inputs(doc, path.parent, self.digest)
        return {"producer": producer, "imports": imports, "snapshot": sha(path)}

    def export_scene(self, name, producer):
        path = self.snapshot(name)
        path.parent.mkdir(parents=True, exist_ok=True)
        label = "scene-" + name
        log = path.parent / "godot.log"
        self.run(label, self.engine, "--headless", "--path", PROJECT, "--log-file", log,
                 "--script", "res://src/dev/map_authoring_region/region_bake_cli.gd", "--", "--scene",
                 f"res://world_authoring/regions/{name}/{name}.tscn", "--output", path)
        # Check the fresh process output as well as the file in the cache.
        # An earlier successful engine log must never certify a failed retry.
        transcript = self.logs / (label + ".log")
        output = transcript.read_text(errors="replace")
        receipt = self.scene_receipt(name, producer)
        marker = f"continent_authoring_bake_ok region={name} "
        if ("ERROR:" in output or "ERROR:" in log.read_text(errors="replace") or not any(
                line.startswith(marker) and line.endswith(" sha256=" + receipt["snapshot"])
                for line in output.splitlines())):
            raise ValueError(f"Scene bake failed. See {transcript}")
        save(path.parent / "receipt.json", receipt)

    def snapshots(self):
        scripts = sorted(PROJECT.glob("src/dev/map_authoring*/**/*.gd"))
        # Dependencies preloaded by the snapshot and terrain controls outside
        # src/dev. Include them in the producer even on a warm import.
        scripts.extend(PROJECT / p for p in ("addons/map_authoring_workspace/ownership_geometry.gd",
                                             "src/world/biome_blend_material.gd", "src/world/biome_blend.gdshader"))
        producer = fingerprint([self.digest(self.engine), self.digest(PROJECT / "project.godot"),
                                {p.relative_to(ROOT).as_posix(): self.digest(p) for p in scripts}])
        pending = []
        for name in self.regions:
            path = self.snapshot(name)
            receipt = path.parent / "receipt.json"
            try:
                valid = (not self.args.rebuild and receipt.is_file()
                         and current(receipt, self.scene_receipt(name, producer)))
            except (ValueError, OSError, KeyError, TypeError):
                valid = False
            status = "reuse" if valid else "bake"
            print(f"{name}: {status}", flush=True)
            self.summary["scenes"][name] = status
            if not valid:
                pending.append(name)
        if not pending or self.args.plan:
            return
        with ThreadPoolExecutor(max_workers=min(len(pending), self.args.scene_jobs)) as pool:
            jobs = [pool.submit(self.export_scene, name, producer) for name in pending]
            try:
                for job in as_completed(jobs):
                    job.result()
            finally:
                # On failure, keep completed receipts, let active writes finish
                # under the lock and do not start any more expensive exports.
                for job in jobs:
                    job.cancel()

    def binary_dir(self, name):
        return self.collision / "packages" / name / "client"

    def geometry_sources(self):
        # Include the reader, terrain composer, shared mesh builder and world
        # contract. Ignore unrelated changes to authoring docs, tests or dates.
        composer = PACKAGE.parent / "nymara-regions"
        tools = [HERE / f"{name}.py" for name in ("arrivals", "frames", "ownership", "publish_client",
                 "image_policy", "ground_shade", "chunk_budget", "harvest_presentation")]
        tools.extend(composer.glob("_continent/*.py"))
        tools.extend(composer.glob("_toolkit/*.py"))
        tools.extend(composer.glob("_toolkit/amberwood/*.py"))
        tools.extend(TOOLS / f"{name}.py" for name in ("publish_finish", "shared_meshes", "shared_images",
                 "canonicalize_map_images", "apply_road_terrain_blend", "road_terrain_blend", "road_texture_trial",
                 "road_terrain_blend_trial"))
        tools.extend((HERE / "image_policy.json", PROJECT / "src/audio/footstep_surface.gd"))
        return fingerprint({p.relative_to(ROOT).as_posix(): code_hash(p) for p in tools})

    def collision_sources(self):
        import export_collision as X
        import numpy as np
        import scipy
        files = [HERE / "export_collision.py", HERE / "solid_raster.py", ROOT / X.PLAN,
                 ROOT / frames.CATALOG, ROOT / X.ENTRANCE_REGISTRY]
        for name in self.regions:
            files.append(PACKAGE / name / "world.json")
        objects = load(ROOT / X.ENTRANCE_REGISTRY)["authoredObjects"]
        for obj in objects.values():
            if obj.get("entrance") and obj.get("scene"):
                files.append(PROJECT / obj["scene"].removeprefix("res://"))
        rules = ("eloria/served_grid.py", "eloria/collision.py", "tools/collision_sources.py",
                 "tools/authored_collision.py", "tools/sync_authored_collision.py",
                 "tools/generate_nymara_maps.py", "tools/continent_v2_registry.py")
        return fingerprint([self.geometry_sources(), np.__version__, scipy.__version__,
                            {p.relative_to(ROOT).as_posix(): self.digest(p) for p in files},
                            {p: code_hash(self.server / p) for p in rules},
                            {name: sha(self.snapshot(name)) for name in self.regions}])

    def collision_receipt(self, key):
        files = [self.collision / "export-report.json"]
        for name in self.regions:
            files.extend(self.collision / (name + suffix) for suffix in (".tiles.npz", ".collision.json"))
            files.extend(self.binary_dir(name) / f for f in ("collision.bin", "served-grid.escg.gz"))
        return {"inputs": key, "outputs": {p.relative_to(self.collision).as_posix(): sha(p) for p in files}}

    def export(self):
        receipt = self.collision / "receipt.json"
        key = self.collision_sources()
        try:
            reuse = (not self.args.rebuild and receipt.is_file()
                     and current(receipt, self.collision_receipt(key)))
        except OSError:
            reuse = False
        self.summary["collision"] = "reuse" if reuse else "bake"
        if not reuse:
            if self.args.plan:
                return False
            self.run("collision", HERE / "export_collision.py", "--server", self.server,
                     "--out", self.collision, "--packages", self.collision / "packages", *self.bake_args())
        report = load(self.collision / "export-report.json")
        if report["partial"] or not report["ac5"]["pass"] or set(report["maps"]) != set(self.regions):
            raise ValueError("Collision group incomplete or seam check failed")
        if not reuse:
            save(receipt, self.collision_receipt(key))
        self.preflight()
        return True

    def preflight(self):
        """Catch blocked spawns and doors before spending time rendering packages.

        The final server pass also checks NPC posts, body size, climb, ownership,
        cross-map routing and full reach on the published grids.
        """
        import numpy as np
        import publish_server as server
        content = server.content_tables(ROOT, self.regions)
        held = content.tables.get("holdBack", {})
        points = {name: [] for name in self.regions}
        for name, doc in content.spawns.items():
            frame = frames.load(name, ROOT)
            for row in doc["spawns"]:
                if row["id"] in held.get("spawns", []) and held.get("map") in (None, name):
                    continue
                points[name].append((row["id"], frame.tile(*row["local"]), server.RING))
        for source in server.U.SOURCES:
            path = ROOT / source.source
            if not path.is_file():
                continue
            for section in load(path)["sections"]:
                doors = [section["entrance"]] if "entrance" in section else section.get("entrances", [])
                for door in doors:
                    for tile in ("tile", "returnTile"):
                        points[door["map"]].append((f"{door['object']} {tile}", door[tile],
                                                    [(0, 0), *server.U.FOUR]))
        errors = []
        for name, rows in points.items():
            with np.load(self.collision / f"{name}.tiles.npz", allow_pickle=False) as data:
                grid = data["codes"]
            h, w = grid.shape
            for label, (x, y), offsets in rows:
                if not all(0 <= x+dx < w and 0 <= y+dy < h and grid[y+dy, x+dx] for dx, dy in offsets):
                    errors.append(f"{name}: {label} at {(x, y)} has a blocked approach")
        if errors:
            raise ValueError("\n".join(errors))
        self.summary["approaches"] = sum(map(len, points.values()))

    def sidecar(self, name):
        import publish_client as client
        path = self.snapshot(name)
        return client.collision_block(self.collision / f"{name}.collision.json", sha(path), name,
                                      load(path)["server"], self.binary_dir(name))

    def art_input(self, name, producer, collision):
        # Walls crossing a seam can change another island's collision. Only
        # the list of *other* snapshots is safe to change in place.
        own = {k: v for k, v in collision.items() if k != "groupExport"}
        return fingerprint([producer, self.digest(PACKAGE / name / "world.json"),
                            self.digest(ROOT / frames.CATALOG), own])

    def art_proof(self, name, producer, collision, folder, world):
        import map_release
        return {"publisherSha256": self.art_input(name, producer, collision),
                "geometrySha256": map_release.geometry_digest(folder, world)}

    def packages(self):
        producer = self.geometry_sources()
        dirty = []
        stamps = []
        outputs = {}
        blocks = {}
        for name in self.regions:
            folder = PACKAGE / name / "client"
            path = folder / "world.json"
            record = folder / "publication.json"
            block, stamp = self.sidecar(name)
            blocks[name] = (block, stamp)
            try:
                data = load(path)
                previous = load(record)
                old = data["collision"]
                if ((self.args.rebuild and not self.args.check) or name in self.args.region
                        or old.get("groupExport") is None
                        or dict(old, groupExport=block["groupExport"]) != block
                        or previous.get("bake") != self.art_proof(name, producer, block, folder, data)):
                    dirty.append(name)
                    continue
            except (KeyError, OSError, TypeError, ValueError):
                dirty.append(name)
                continue
            if old != block or previous["collision"] != stamp:
                stamps.append(name)
                data["collision"] = block
                previous["collision"] = stamp
                outputs[path] = serialise(data)
                outputs[record] = serialise(previous)
        self.summary.update(packages=dirty, restamp=stamps)
        print(f"Rebuild {dirty}, refresh group records {stamps}", flush=True)
        if self.args.plan or self.args.prepare:
            return
        if self.args.check and (dirty or stamps):
            raise ValueError("Stale island packages. Run with --apply in the paired task worktrees.")
        for name in self.regions:
            for f in ("collision.bin", "served-grid.escg.gz"):
                staged = self.binary_dir(name) / f
                path = PACKAGE / name / "client" / f
                if not path.is_file() or sha(staged) != sha(path):
                    if self.args.check:
                        raise ValueError(f"Published collision differs: {path}")
                    outputs[path] = staged.read_bytes()
        if not self.args.apply:
            return
        if dirty:
            self.render_packages(dirty, outputs, blocks, producer)
        else:
            bake_files.install(outputs)

    def raw_package(self, name, producer, block):
        # No shared writer during parallel export. Each worker gets the same
        # relative layout and its own temporary pool of content-addressed images.
        import bake_stage
        source = self.binary_dir(name)
        key = fingerprint([self.art_input(name, producer, block), block])
        directory = self.work / "raw" / name
        index = directory / "receipt.json"
        try:
            saved = load(index)
            slot = saved["slot"]
            if (not self.args.rebuild and name not in self.args.region
                    and saved["key"] == key and isinstance(slot, str)
                    and slot.isdecimal() and not (directory / slot).is_symlink()):
                cached = directory / slot / "continent-v2"
                if saved["files"] and saved["files"] == bake_stage.files(cached):
                    print(f"Reusing unfinished {name}", flush=True)
                    return name, cached, saved["files"]
        except (KeyError, TypeError, OSError, ValueError):
            pass
        slot = str(time.time_ns())
        raw = directory / slot / "continent-v2"
        client = raw / name / "client"
        client.mkdir(parents=True)
        for filename in ("collision.bin", "served-grid.escg.gz"):
            shutil.copyfile(source / filename, client / filename)
        self.run("package-" + name, HERE / "publish_client.py", "--region", name, "--snapshot",
                 self.snapshot(name), "--out", client, "--work", directory / slot / "work",
                 "--shared", raw / "_continent_v2/shared-assets", "--defer-finish",
                 "--collision", self.collision / f"{name}.collision.json")
        files = bake_stage.files(raw)
        if f"{name}/client/pending.json" not in files:
            raise ValueError(f"{name}: missing raw package receipt")
        save(index, {"key": key, "slot": slot, "files": files})
        return name, raw, files

    def render_packages(self, dirty, outputs, blocks, producer):
        import bake_stage
        import publish_client as client
        import tempfile
        # The stage mirrors the final URI layout and allows the road pass to
        # inspect neighbouring terrain. Keep live packages readable throughout.
        with tempfile.TemporaryDirectory(prefix="isles-", dir=self.work) as scratch:
            root = Path(scratch)
            stage = bake_stage.Stage(ROOT, root, dirty)
            with self.phase("stage island inputs"):
                stage.seed(self.regions, outputs)
            with ThreadPoolExecutor(max_workers=min(self.args.package_jobs, len(dirty))) as pool:
                jobs = [pool.submit(self.raw_package, name, producer, blocks[name][0]) for name in dirty]
                for job in jobs:
                    stage.assemble(*job.result())
            self.run("finish", HERE / "bake_stage.py", root, *dirty)
            folders = [root / bake_stage.ISLANDS / name / "client" for name in dirty]
            with self.phase("consolidate shared textures"):
                self.consolidate(root, folders, stage.new_files(bake_stage.IMAGES),
                                 stage.new_files(bake_stage.MESHES))
            self.run("restamp", TOOLS / "publish_finish.py", "--restamp", *folders,
                     maps_root=root / bake_stage.MAPS)
            for name, folder in zip(dirty, folders):
                path = folder / "publication.json"
                world, record = load(folder / "world.json"), load(path)
                block, stamp = blocks[name]
                if world["collision"] != block or record["collision"] != stamp:
                    raise ValueError(f"{name}: published collision changed during render")
                saved = PACKAGE / name / "client"
                # Pictures do not belong to the geometry stage. Preserve them
                # only if the final GLBs and road fields match the drawing.
                previous = saved / "world.json"
                old = load(previous).get("minimap") if previous.is_file() else None
                if old and (saved / client.MINIMAP).is_file():
                    chunks = world["streamingChunks"]["chunks"]
                    if (sha(saved / client.MINIMAP) == old["imageSha256"] and
                            client.chunks_digest(folder, chunks) == old["cartographyRender"]["chunksSha256"]):
                        world["minimap"] = old
                        (folder / "world.json").write_bytes(serialise(world))
                record["bake"] = self.art_proof(name, producer, block, folder, world)
                path.write_bytes(serialise(record))
            recovery = self.work / "recovery" / str(time.time_ns())
            with self.phase("install verified scenery"):
                self.summary["installed_files"] = stage.install(outputs, recovery)

    def consolidate(self, root, folders, images, fresh):
        """Restrict consolidation and both policy checks to this fresh, untracked stage."""
        import canonicalize_map_images as canonical
        import bake_stage

        def relative(path):
            return path.relative_to(root).as_posix()

        pool = root / bake_stage.CANONICAL
        twins = {relative(p): relative(pool / p.name) for p in images
                 if canonical.candidate_image(relative(p)) and (pool / p.name).is_file()
                 and sha(pool / p.name) == sha(p)}
        if not twins:
            return
        selected = set(twins) | set(twins.values())
        paths = {relative(p) for p in fresh} | {bake_stage.INDEX.as_posix()}
        for folder in folders:
            paths.update(relative(p) for p in folder.rglob("*") if p.is_file()
                         and ".local" not in p.relative_to(folder).parts
                         and p.suffix.lower() in (".json", ".glb", ".gltf"))
        path = root / "image-plan.json"
        files = sorted(paths | selected)
        scope = bake_stage.policy_scope(root, files)
        policies = canonical.policy_inventory(root, scope=scope)
        plan = canonical.make_plan(root, path, files=files, images=sorted(selected), policies=policies)
        if (any(twins.get(k) != v for k, v in plan["aliases"].items())
                or any(row["path"] not in paths for row in plan["changes"])
                or any(row["path"] not in twins for row in plan["deletes"])):
            raise ValueError("Unexpected image changes in staged packages")
        canonical.apply_plan(root, path, root / "images", policy_scope=scope)
        self.summary["reused_images"] = len(plan["aliases"])

    def crossings(self):
        # Publish to scratch first. Even a warm run still goes through
        # crossings_v2.load + check_one_run and the server reach checks.
        source = {}
        for name in self.regions:
            world = load(PACKAGE / name / "client/world.json")
            source[name] = {k: world[k] for k in ("continentGeography", "coordinateTransform",
                                                 "collision", "spawnPoints", "provenance")}
        tool = HERE / "crossings_v2.py"
        producer = fingerprint([self.collision_sources(), source, sha(tool)])
        path = HERE / "crossings.json"
        receipt = self.work / "crossings-receipt.json"
        if (not self.args.rebuild and path.is_file()
                and current(receipt, {"inputs": producer, "sha256": sha(path)})):
            self.summary["crossings"] = "reuse"
            return
        self.summary["crossings"] = "bake"
        staged = self.work / "crossings.json"
        self.run("crossings", tool, "--server", self.server, "--out", staged)
        if self.args.apply:
            bake_files.install({path: staged.read_bytes()})
        if not path.is_file() or sha(path) != sha(staged):
            raise ValueError("Crossings differ. Rerun with --apply")
        save(receipt, {"inputs": producer, "sha256": sha(staged)})

    def draw(self, kind, script, names, publish):
        """Render in independent processes, then install from their checked reports in order.

        The cartographer opens neighbouring manifests as it draws. No publisher
        may modify a neighbour or the shared index while those readers run.
        """
        if not names:
            return

        def render(name):
            folder = self.work / kind / name
            self.run(f"{kind}-{name}", script, "--region", name, "--work", folder)
            return name, folder, load(folder / name / "render-report.json")

        with ThreadPoolExecutor(max_workers=min(self.args.picture_jobs, len(names))) as pool:
            reports = list(pool.map(render, names))
        for name, folder, report in reports:
            if report["region"] != name:
                raise ValueError(f"Wrong region in {kind} report for {name}")
            publish(name, folder, report)

    def pictures(self):
        import render_minimap
        problems = render_minimap.check(ROOT, self.regions)
        dirty = [name for name in self.regions if any(p.startswith(name + ":") for p in problems)]
        self.summary["minimaps"] = dirty
        if problems:
            if not self.args.apply or not dirty:
                raise ValueError("\n".join(problems))
            self.draw("minimap", HERE / "render_minimap.py", dirty,
                      lambda name, folder, report: render_minimap.apply(ROOT, name, folder, report))
            self.run("verify-minimaps", HERE / "render_minimap.py", "--check")
        self.run("cartography", HERE / "publish_cartography.py", *self.check_only())
        detail = TOOLS / "render_region_map_details.py"
        selected = [p for name in self.regions for p in ("--region", name)]
        if self.args.apply:
            import render_region_map_details as details
            rows = {row["serverMap"]: row for row in details.regions()}
            digests = {}
            stale = [name for name in self.regions if not details.current(rows[name], digests=digests)]
            self.summary["details"] = stale
            self.draw("detail", detail, stale,
                      lambda name, folder, report: details.publish(rows[name], folder, report))
            bake_files.install({details.INDEX: serialise(details.index_data())})
        self.run("details", detail, "--check", *selected)
        background = TOOLS / "render_map_backgrounds.py"
        if self.args.apply:
            import publish_cartography
            interiors = [design["map"]["id"] for _, design, _, _ in publish_cartography.interior_sources(ROOT)]
            selected = [p for name in [*self.regions, *interiors] for p in ("--map", name)]
            self.run("backgrounds", background, "--apply", "--work", self.work / "backgrounds", *selected)
        self.run("verify-pictures", background, "--check")

    def interior_sources(self):
        import underground
        return [s for s in underground.SOURCES if (ROOT / s.source).is_file()]

    @property
    def mode(self):
        return "--apply" if self.args.apply else "--check"

    def check_only(self):
        return [] if self.args.apply else ["--check"]

    def shared(self, *, include_pictures=True):
        tools = PROJECT / "tools"
        # These training and expedition layouts are authored independently.
        # Catch stale outputs without changing their collision or source art.
        self.run("practice", TOOLS / "finish_practice_maps.py", "--check")
        self.run("trails", PACKAGE.parent / "gauntlets/_toolkit/finish_landscape.py", "--check", "--all")
        self.run("harvest-models", ROOT / "tools/prepare_isle_harvestables.py", "--check")
        self.run("registry", HERE / "publish_registry.py", *self.check_only())
        self.run("look", HERE / "publish_look.py", "--check")
        self.run("doors", HERE / "retarget_underground.py", "--server", self.server, *self.check_only())
        self.refresh_interiors()
        self.run("interior-light", tools / "bake_interior_light.py", self.mode)
        self.run("relief", HERE / "bake_island_relief.py", self.mode)
        self.run("scenery", HERE / "bake_island_scenery.py", "--godot", self.engine, self.mode)
        self.crossings()
        self.run("links", HERE / "publish_links.py", *self.check_only())
        if include_pictures:
            self.pictures()
        # Boat landings and outdoor merchants come from the newly finished chart.
        self.run("heraldry", tools / "bake_heraldry.py", *self.check_only())
        self.run("territories", tools / "continent_v2_territories.py")

    def refresh_interiors(self):
        """Regenerate just the two small scenery manifests, never the imported models."""
        sys.path.insert(0, str(ROOT / "tools"))
        import prepare_underground_scenery as scenery
        outputs = {ROOT / scenery.INTERIORS[name]["config"]: scenery.config_bytes(config)
                   for name, config in scenery.configs().items()}
        if self.args.apply:
            bake_files.install(outputs)
        else:
            for path, data in outputs.items():
                if data != bake_files.read(path):
                    raise ValueError(f"Stale interior placements: {path}")

    def pair(self):
        report = self.work / "server.json"
        self.run("paired-world", HERE / "publish_server.py", self.mode, "--server", self.server,
                 "--release-work", self.work / "server", "--report", report, "--stage", "m4", *self.bake_args())
        self.summary["publicationSha256"] = load(report)["publicationSha256"]
        self.run("client-release", PROJECT / "tools/map_release.py", "--server", self.server)
        self.run("server-release", self.server / "tools/served_map_bake.py", self.work / "server",
                 "--client-record", HERE / "publication.json")

    def finish(self):
        # An apply must finish the pictures before deriving heraldry and
        # installing the paired publication. A check reads the existing files.
        # Its three independent passes have separate logs and scratch outputs.
        if not self.args.check or self.args.jobs == 1:
            self.shared()
            self.pair()
            return
        with ThreadPoolExecutor(max_workers=min(3, self.args.jobs)) as pool:
            checks = [pool.submit(self.pictures), pool.submit(self.pair),
                      pool.submit(self.shared, include_pictures=False)]
            for job in as_completed(checks):
                job.result()

    def run_with_report(self):
        """A failed or interrupted rerun must not leave yesterday's success in summary.json."""
        start = time.monotonic()
        summary = self.work / "summary.json"
        mode = next(m for m in ("plan", "prepare", "check", "apply") if getattr(self.args, m))
        self.summary.update(mode=mode, status="running")
        if not self.args.plan:
            save(summary, self.summary)
        try:
            self.execute()
            self.summary["status"] = "complete"
        finally:
            if self.summary["status"] == "running":
                self.summary["status"] = "failed"
            self.summary["seconds"] = round(time.monotonic() - start, 2)
            if not self.args.plan:
                save(summary, self.summary)

    def execute(self):
        with self.phase("verify scenes"):
            self.snapshots()
        if self.args.plan and "bake" in self.summary["scenes"].values():
            self.summary["collision"] = "pending snapshots"
            return
        if not self.export():
            return
        with self.phase("island packages"):
            self.packages()
        if not (self.args.plan or self.args.prepare):
            self.finish()


def configure_jobs(parser, args):
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    for kind in ("scene", "package", "picture"):
        name = kind + "_jobs"
        value = getattr(args, name)
        if value is None:
            setattr(args, name, args.jobs)
        elif value < 1:
            parser.error(f"--{kind}-jobs must be positive")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--plan", action="store_true", help="inspect available receipts without writing")
    mode.add_argument("--prepare", action="store_true", help="only bake snapshots and collision into the work folder")
    mode.add_argument("--apply", action="store_true", help="update the two task checkouts locally")
    mode.add_argument("--check", action="store_true", help="validate the pair, writing only in scratch")
    parser.add_argument("--server", type=Path, required=True, help="paired server task checkout")
    parser.add_argument("--work", type=Path, default=ROOT / ".local/map-bake", help="Git-ignored working folder")
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--region", action="append", default=[], choices=frames.regions(ROOT),
                        help="also force a geometry refresh for this island when applying")
    parser.add_argument("--jobs", type=int, default=1,
                        help="workers per phase, including independent checks (default 1)")
    parser.add_argument("--scene-jobs", type=int, help="override the number of concurrent Godot exports")
    parser.add_argument("--package-jobs", type=int, help="override concurrent island geometry workers")
    parser.add_argument("--picture-jobs", type=int, help="override concurrent cartography workers")
    parser.add_argument("--rebuild", action="store_true", help="bypass bake receipts")
    args = parser.parse_args()
    configure_jobs(parser, args)
    if os.environ.get("ELORIA_MAPS_ROOT"):
        parser.error("unset the ELORIA_MAPS_ROOT test override before a paired bake")
    if args.region and not args.apply:
        parser.error("--region needs --apply")
    if not (args.server / "tools/served_map_bake.py").is_file():
        parser.error("choose a matching server checkout with the paired map tools")
    if not args.work.resolve().is_relative_to(ROOT / ".local"):
        parser.error("--work must be in this client worktree's ignored .local folder")
    try:
        bake = Bake(args)
        with ExitStack() as locks:
            if not args.plan:
                locks.enter_context(bake_files.lock(ROOT / ".local/map-bake.lock"))
            if args.apply:
                locks.enter_context(bake_files.lock(bake.server / ".local/map-bake.lock"))
            bake.run_with_report()
        print(json.dumps(bake.summary, indent=2))
    except (KeyError, OSError, ValueError) as exc:
        print(f"Map bake refused: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
