"""Verified lazy browser asset groups from the current runtime catalogs."""
from __future__ import annotations
import hashlib
import json
import shutil
import subprocess
import re
from collections import defaultdict
from pathlib import Path

IMAGE = {".png", ".jpg", ".jpeg", ".webp"}
INPUTS = ("godot-client/assets", "godot-client/data/actors", "godot-client/data/maps",
          "godot-client/data/assets", "godot-client/src/ui/creation_archetypes.gd",
          "godot-client/src/actors/player_creation_policy.gd",
          "eloria-assets/maps", "eloria-assets/world", "eloria-assets/fonts")
POLICY = "rl-browser-groups-zip2m-heads-v4"

class Sources(set):
    def __init__(self, paths, root):
        super().__init__(paths)
        self.source_root = root

def actor_asset_literals(client):
    literals = set()
    for folder in ("src/actors", "src/mounts"):
        for source in (client / folder).rglob("*.gd"):
            literals.update(re.findall(r'''["'](res://assets/actors/[^"'\s]+\.(?:glb|gltf|json|bin|png|jpg|jpeg|webp))["']''', source.read_text(encoding="utf-8-sig")))
    return literals

def fingerprint(root):
    if subprocess.check_output(["git", "diff", "HEAD", "--name-only", "--", *INPUTS], cwd=root).strip():
        raise ValueError("Commit asset/catalog inputs before building or reusing an asset catalog")
    result = {name: subprocess.check_output(["git", "rev-parse", "HEAD:" + name], cwd=root, text=True).strip() for name in INPUTS}
    result["$actor_asset_literals"] = hashlib.sha256("\0".join(sorted(actor_asset_literals(root / "godot-client"))).encode()).hexdigest()
    return result

def creation_models(client, registry):
    policy = (client / "src/actors/player_creation_policy.gd").read_text()
    allowed = re.search(r"const ACTOR_TYPES:\s*Array\[int\]\s*=\s*(\[[^\]]+\])", policy)
    if allowed is None: raise ValueError("Unknown player creation availability policy")
    types = set(json.loads(allowed.group(1)))
    return {str(row["model"]) for row in registry["creationOptions"] if row.get("actorType") in types}

def save(web, directory):
    directory.mkdir(parents=True, exist_ok=True)
    assets = directory / "assets"; assets.mkdir(exist_ok=True)
    inputs = fingerprint(web.REPO)
    catalog, files = build(web, assets)
    if fingerprint(web.REPO) != inputs: raise ValueError("Asset inputs changed during packaging")
    payload = {"policy":POLICY, "source_root":str(web.REPO),
               "inputs":inputs, "catalog":catalog,
               "files":[path.relative_to(web.REPO).as_posix() for path in sorted(files)]}
    (directory / "catalog.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
    return catalog, files

def load(web, path, assets):
    payload = json.loads(path.read_text())
    if payload.get("policy") != POLICY or payload.get("inputs") != fingerprint(web.REPO):
        raise ValueError("Prebuilt browser assets do not match the current committed runtime inputs")
    provider = Path(payload["source_root"]).resolve()
    def common(root):
        value = subprocess.check_output(["git", "rev-parse", "--git-common-dir"], cwd=root, text=True).strip()
        return (root / value).resolve()
    if common(provider) != common(web.REPO) or fingerprint(provider) != payload["inputs"]:
        raise ValueError("Prebuilt assets must come from the same sanitized repository and unchanged public source")
    catalog = payload["catalog"]
    for group in catalog["groups"].values():
        for row in group["archives"]:
            if not re.fullmatch(r"[0-9a-f]{64}", row["sha256"]) or row["file"] != row["sha256"] + ".zip":
                raise ValueError("Invalid prebuilt archive filename")
            source = path.parent / "assets" / row["file"]
            if web.describe(source) != row: raise ValueError("Prebuilt browser archive changed")
            target = assets / source.name
            if target.resolve() != source.resolve(): shutil.copy2(source, target)
    files = []
    for name in payload["files"]:
        source = (provider / name).resolve()
        if not source.is_relative_to(provider) or not name.startswith(("godot-client/assets/", "eloria-assets/")):
            raise ValueError("Invalid prebuilt public source path")
        files.append(source)
    return catalog, Sources(files, provider)


def group_sources(web, *, include_map_geometry=True):
    repository, client = web.REPO, web.CLIENT
    tracked = set(web.subprocess.check_output(["git", "ls-files", "-z"], cwd=repository).decode().split("\0"))
    hashes = {}
    parsed = {}
    glb_dependencies = {}
    retirement = json.loads((client / "data/assets/retired_procedural_models.json").read_text())
    retired = {(client / "assets" / name).resolve() for name in retirement.get("runtimePaths", [])}

    def closure(seeds):
        result = set()

        def add(path):
            path = path.resolve()
            if path in retired: raise ValueError(f"Retired procedural asset cannot ship to browsers: {path}")
            if not path.is_relative_to(repository) or path.relative_to(repository).as_posix() not in tracked or not path.is_file():
                raise ValueError(f"Missing/unsafe browser runtime dependency: {path}")
            if path in result: return
            result.add(path)
            if path.suffix == ".glb":
                if path not in glb_dependencies: glb_dependencies[path] = tuple(web.glb_dependencies(path))
                for dependency in glb_dependencies[path]: add(dependency)
                if path.is_relative_to(repository / "eloria-assets/maps/_shared/meshes"):
                    add(path.parent / "index.json")
            elif path.suffix == ".json":
                # Shared indexes describe an entire pool, but a map only needs
                # the prototypes/images its own verified closure names.
                if path.name == "index.json": return
                if path not in parsed: parsed[path] = json.loads(path.read_text())
                document = parsed[path]
                if path.name == "world.json":
                    from road_ground_dependencies import dependencies
                    for dependency in dependencies(repository, path, document.get("roadGround")): add(dependency)
                # Streamed roots retain metadata but not the unused review GLB.
                streamed = bool(document.get("streamingChunks"))
                skip = str(document.get("asset", {}).get("glb", "")) if streamed else ""
                for value in web.strings(document):
                    if value == skip or ":" in value or value.startswith(("/", "\\")): continue
                    candidate = (path.parent / value).resolve()
                    if candidate.suffix.lower() in {".glb", ".gltf", ".json", ".bin", ".png", ".jpg", ".jpeg", ".webp", ".ktx", ".ktx2"} and candidate.is_file(): add(candidate)
                for section in ("externalResources", "externalMeshes"):
                    for relative, expected in document.get(section, {}).items():
                        dependency = (path.parent / relative).resolve()
                        # The source closure, including immutable shared pools,
                        # is verified once even when many maps reference it.
                        if dependency not in hashes:
                            with dependency.open("rb") as source: hashes[dependency] = hashlib.file_digest(source, "sha256").hexdigest()
                        if hashes[dependency] != expected: raise ValueError(f"Map dependency hash changed: {dependency}")
                        add(dependency)
        for seed in seeds: add(seed)
        return result

    def resources(document):
        return [client / value[6:] for value in web.strings(document)
                if value.startswith("res://assets/") and Path(value).suffix.lower() not in {".svg", ".tres", ".tscn"}]

    model_registry = json.loads((client / "data/actors/models.json").read_text())
    models = model_registry["models"]
    equipment = json.loads((client / "data/actors/equipment.json").read_text())["models"]
    registry = json.loads((client / "data/maps/registry.json").read_text())["maps"]
    groups = {}; model_groups = {}; equipment_groups = {}; map_groups = {}; source_groups = {}
    startup = set()
    for root in ("rl_head_textures", "face_masks"):
        startup.update(path for path in (client / "assets/actors/native" / root).rglob("*")
                       if path.is_file() and path.suffix not in {".uid", ".import", ".md"}
                       and path.relative_to(repository).as_posix() in tracked)
    startup.add(client / "assets/actors/native/equipment/generic_cape.glb")
    # Renderer-selected shirts retain the canonical body files.
    startup.add(client / "assets/actors/native/races/luminous_female_shirt.glb")
    startup.add(client / "assets/actors/native/races/luminous_male_shirt.glb")
    for value in actor_asset_literals(client):
        path = client / value[6:]
        if path.is_file() and not path.is_relative_to(client / "assets/actors/native/rl_heads"):
            startup.add(path)
    # Character choices remain available in the catalog, but a login must not
    # unpack every hairstyle. Admit the selected face's exact source closure
    # before creating an avatar or preview. ALL still saves every archive first.
    for path in sorted((client / "assets/actors/native/rl_heads").rglob("*.glb")):
        relative = path.relative_to(repository).as_posix()
        if relative not in tracked: continue
        resource = "res://" + path.relative_to(client).as_posix()
        key = "head-source:" + hashlib.sha256(resource.encode()).hexdigest()[:24]
        groups[key] = closure([path])
        source_groups[resource] = [key]
    for root in (repository / "eloria-assets/fonts", repository / "eloria-assets/world/_shared/images", client / "assets/world"):
        startup.update(path for path in root.rglob("*") if path.is_file() and path.suffix.lower() in {".glb", ".json", ".png", ".jpg", ".jpeg", ".webp", ".ttf", ".otf"}
                       and path.relative_to(repository).as_posix() in tracked)
    startup.update((client / "assets/ui/cursors").glob("*.png"))
    # World-map browsing must not download the terrain of every region shown.
    # The small prerendered maps travel with shared UI files and decode lazily.
    backgrounds = json.loads((client / "data/maps/map-backgrounds.json").read_text())
    def add_backgrounds(value):
        if isinstance(value, dict):
            if str(value.get("path", "")).startswith("res://"):
                path = (client / value["path"][6:]).resolve()
                if "sha256" in value:
                    with path.open("rb") as source: actual = hashlib.file_digest(source, "sha256").hexdigest()
                    if actual != value["sha256"]: raise ValueError(f"Map background changed: {path}")
                startup.add(path)
            for item in value.values(): add_backgrounds(item)
        elif isinstance(value, list):
            for item in value: add_backgrounds(item)
    add_backgrounds(backgrounds.get("maps", {}))
    for name in ("cartography.json", "cartography-continent-v2.json"):
        for value in web.strings(json.loads((client / "data/maps" / name).read_text())):
            if value.startswith("res://") and Path(value).suffix.lower() in IMAGE:
                startup.add((client / value[6:]).resolve())
    playable = creation_models(client, model_registry)
    for name, model in models.items():
        key = "model:" + name
        groups[key] = closure(resources(model))
        model_groups[name] = [key]
        if name in playable: startup.update(groups[key])
    for name, model in equipment.items():
        key = "equipment:" + name
        groups[key] = closure(resources(model))
        equipment_groups[name] = [key]
    # The existing four starter kits render before an account exists.
    for part, visual in re.findall(r'(\d+):\s*(\d+)', (client / "src/ui/creation_archetypes.gd").read_text()):
        startup.update(groups.get("equipment:" + part + ":" + visual, set()))
    groups["startup"] = closure(startup)
    for name, entry in registry.items():
        seen = set(); canonical = name
        while "alias" in registry[canonical]:
            if canonical in seen: raise ValueError("Cyclic map alias: " + name)
            seen.add(canonical); canonical = registry[canonical]["alias"]
        key = "map:" + canonical
        map_groups[name] = [key]
        manifest = client / registry[canonical]["manifest"].removeprefix("res://")
        if include_map_geometry and key not in groups: groups[key] = closure([manifest])
        # Small root metadata enables portal relationships, route planning and
        # streamed-map detection before a territory is downloaded.
        groups["startup"].add(manifest.resolve())
    return groups, {"maps": map_groups, "model_groups": model_groups,
                    "equipment_groups": equipment_groups, "source_groups": source_groups}


def factor_groups(sources):
    """Each source path belongs to exactly one physical extraction bundle."""
    owners = defaultdict(list)
    for group, paths in sorted(sources.items()):
        for path in paths: owners[path].append(group)
    bundles = defaultdict(set); dependencies = defaultdict(set)
    for path, groups in owners.items():
        if "startup" in groups: bundle = "startup"
        elif len(groups) == 1: bundle = groups[0]
        else: bundle = "shared:" + hashlib.sha256("\0".join(groups).encode()).hexdigest()[:24]
        bundles[bundle].add(path)
        for group in groups:
            if group != bundle: dependencies[group].add(bundle)
    for name in sources: bundles[name]  # Keep logical groups with no unique files.
    return dict(bundles), {key: sorted(value) for key, value in dependencies.items()}


def build(web, assets):
    sources, catalog = group_sources(web)
    bundles, dependencies = factor_groups(sources)
    groups = {}
    for name, paths in sorted(bundles.items()):
        groups[name] = {"archives": web.raw_archives(sorted(paths), assets) if paths else [],
                        "dependencies": dependencies.get(name, []),
                        "unpacked_bytes": sum(path.stat().st_size for path in paths)}
    catalog["groups"] = groups
    return catalog, Sources(set().union(*sources.values()), web.REPO)
