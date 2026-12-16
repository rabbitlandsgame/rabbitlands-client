"""Bake the active territories and validate a paired client/server map release.

All products stay local. The cache belongs to this worktree and is disposable.
Run with --plan to see which scene snapshots can be used again.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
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
        profile = str(self.work / "godot-profile")
        self.env.update(APPDATA=profile, LOCALAPPDATA=profile, XDG_DATA_HOME=profile, XDG_CONFIG_HOME=profile,
                        XDG_CACHE_HOME=profile)

    def run(self, label, tool, *args):
        command = [str(self.engine)] if tool == self.engine else [sys.executable, "-B", str(tool)]
        started = time.monotonic()
        print(f"Building {label}", flush=True)
        self.logs.mkdir(parents=True, exist_ok=True)
        path = self.logs / (label + ".log")
        with path.open("wb") as log:
            result = subprocess.run(command + list(map(str, args)), env=self.env, cwd=ROOT,
                                    stdout=log, stderr=subprocess.STDOUT)
        elapsed = round(time.monotonic() - started, 2)
        self.summary["steps"][label] = elapsed
        if result.returncode:
            raise ValueError(f"{label} failed. See {path}\n" + path.read_text(errors="replace")[-900:])
        print(f"Finished {label} in {elapsed:g}s", flush=True)

    def snapshot(self, region):
        return self.scenes / region / SCENE

    def bake_args(self):
        return [item for name in self.regions for item in ("--bake", f"{name}={self.scenes / name}")]

    def scene_receipt(self, region, producer):
        path = self.snapshot(region)
        doc = load(path)
        if doc["regionId"] != region:
            raise ValueError(f"Wrong scene in {path}")
        imports = scene_inputs(doc, path.parent, self.digest)
        return {"producer": producer, "imports": imports, "snapshot": sha(path)}

    def snapshots(self):
        scripts = sorted(PROJECT.glob("src/dev/map_authoring*/**/*.gd"))
        producer = fingerprint([self.digest(self.engine), self.digest(PROJECT / "project.godot"),
                                {p.relative_to(ROOT).as_posix(): self.digest(p) for p in scripts}])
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
            if valid or self.args.plan:
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            (self.work / "godot-profile").mkdir(exist_ok=True)
            log = path.parent / "godot.log"
            self.run("scene-" + name, self.engine, "--headless", "--path", PROJECT, "--log-file", log,
                     "--script", "res://src/dev/map_authoring_region/region_bake_cli.gd", "--", "--scene",
                     f"res://world_authoring/regions/{name}/{name}.tscn", "--output", path)
            output = log.read_text(errors="replace")
            if "ERROR:" in output or "continent_authoring_bake_ok" not in output:
                raise ValueError(f"Scene bake failed. See {log}")
            save(receipt, self.scene_receipt(name, producer))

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
        tools.append(HERE / "image_policy.json")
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

    def art_proof(self, name, producer, collision, world):
        import map_release
        return {"publisherSha256": self.art_input(name, producer, collision),
                "geometrySha256": map_release.geometry_digest(PACKAGE / name / "client", world)}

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
                        or previous.get("bake") != self.art_proof(name, producer, block, data)):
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

    def render_packages(self, dirty, outputs, blocks, producer):
        # publish_finish resolves shared mesh and road references relative
        # to the real package path. Retain the previous package locally until
        # the new image aliases, chunk budgets and map figures all pass.
        import publish_client as client
        import shared_meshes
        shared = HERE / "shared-assets"
        recovery = self.work / "recovery" / str(time.time_ns())
        recovery.mkdir(parents=True)
        previous_images = set(shared.iterdir())
        previous_meshes = set(shared_meshes.POOL.glob("*.glb"))
        folders = [PACKAGE / name / "client" for name in dirty]
        for folder in folders:
            shutil.copytree(folder, recovery / folder.parent.name, ignore=shutil.ignore_patterns(".local"))
        shutil.copyfile(shared_meshes.INDEX, recovery / "index.json")
        bake_files.install(outputs)
        for name, folder in zip(dirty, folders):
            self.run("package-" + name, HERE / "publish_client.py", "--region", name, "--snapshot",
                     self.snapshot(name), "--out", folder, "--work", self.work / "client" / name,
                     "--shared", shared, "--collision", self.collision / f"{name}.collision.json")
        self.consolidate(folders, recovery, set(shared.iterdir()) - previous_images,
                         set(shared_meshes.POOL.glob("*.glb")) - previous_meshes)
        self.run("restamp", TOOLS / "publish_finish.py", "--restamp", *folders)
        records = {}
        for name, folder in zip(dirty, folders):
            path = folder / "publication.json"
            world, record = load(folder / "world.json"), load(path)
            block, stamp = blocks[name]
            if world["collision"] != block or record["collision"] != stamp:
                raise ValueError(f"{name}: published collision changed during render")
            # The space and image passes run after the first minimap check.
            # Reuse a previous image only if the final GLBs are identical.
            if "minimap" not in world:
                saved = recovery / name
                old = load(saved / "world.json").get("minimap")
                if old and (folder / client.MINIMAP).is_file():
                    chunks = world["streamingChunks"]["chunks"]
                    if (sha(folder / client.MINIMAP) == old["imageSha256"] and
                            client.chunks_digest(folder, chunks) == old["cartographyRender"]["chunksSha256"]):
                        world["minimap"] = old
                        records[folder / "world.json"] = serialise(world)
            record["bake"] = self.art_proof(name, producer, block, world)
            records[path] = serialise(record)
        bake_files.install(records)

    def consolidate(self, folders, recovery, images, fresh):
        """Only newly emitted, byte-identical, policy-compatible images can move.

        Never run a whole-tree canonicalisation as part of an island bake.
        Verify policy, rewrite references before rendering the maps and keep
        the previous GLBs in the same recovery folder as the packages.
        """
        import canonicalize_map_images as canonical
        import shared_meshes

        def relative(path):
            return path.relative_to(ROOT).as_posix()

        pool = PACKAGE.parent / "nymara-regions/_continent/shared-assets"
        twins = {relative(p): relative(pool / p.name) for p in images
                 if canonical.candidate_image(relative(p)) and (pool / p.name).is_file()
                 and sha(pool / p.name) == sha(p)}
        if not twins:
            return
        selected = set(twins) | set(twins.values())
        paths = {relative(p) for p in fresh} | {relative(shared_meshes.INDEX)}
        for folder in folders:
            paths.update(relative(p) for p in folder.rglob("*") if p.is_file() and ".local" not in p.parts
                         and p.suffix.lower() in (".json", ".glb", ".gltf"))
        path = recovery / "image-plan.json"
        plan = canonical.make_plan(ROOT, path, files=sorted(paths | selected), images=sorted(selected))
        if (any(twins.get(k) != v for k, v in plan["aliases"].items())
                or any(row["path"] not in paths for row in plan["changes"])
                or any(row["path"] not in twins for row in plan["deletes"])):
            raise ValueError(f"Unexpected image changes. See {path}")
        canonical.apply_plan(ROOT, path, recovery / "images")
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
            interiors = [load(ROOT / spec.source)["map"]["id"] for spec in self.interior_sources()]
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

    def shared(self):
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

    def execute(self):
        self.snapshots()
        if self.args.plan and "bake" in self.summary["scenes"].values():
            self.summary["collision"] = "pending snapshots"
            return
        if not self.export():
            return
        self.packages()
        if not (self.args.plan or self.args.prepare):
            self.shared()
            self.pair()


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
    parser.add_argument("--picture-jobs", type=int, default=1,
                        help="concurrent cartography workers for changed images, one by default")
    parser.add_argument("--rebuild", action="store_true", help="bypass bake receipts")
    args = parser.parse_args()
    if args.picture_jobs < 1:
        parser.error("--picture-jobs must be positive")
    if os.environ.get("ELORIA_MAPS_ROOT"):
        parser.error("unset the ELORIA_MAPS_ROOT test override before a paired bake")
    if args.region and not args.apply:
        parser.error("--region needs --apply")
    if not (args.server / "tools/served_map_bake.py").is_file():
        parser.error("choose a matching server checkout with the paired map tools")
    if not args.work.resolve().is_relative_to(ROOT / ".local"):
        parser.error("--work must be in this client worktree's ignored .local folder")
    start = time.monotonic()
    try:
        bake = Bake(args)
        with ExitStack() as locks:
            if not args.plan:
                locks.enter_context(bake_files.lock(ROOT / ".local/map-bake.lock"))
            if args.apply:
                locks.enter_context(bake_files.lock(bake.server / ".local/map-bake.lock"))
            bake.execute()
            bake.summary["seconds"] = round(time.monotonic() - start, 2)
            if not args.plan:
                save(bake.work / "summary.json", bake.summary)
        print(json.dumps(bake.summary, indent=2))
    except (KeyError, OSError, ValueError) as exc:
        print(f"Map bake refused: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
