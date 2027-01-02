"""Build the standalone public bestiary from the current sibling server.

Portraits use the active client models and the maintained offline renderer.
Public map and encounter names are resolved from the served definitions and cave grid.
The optional sync updates review metadata. Source models remain untouched.

    python tools/build_creature_bestiary.py
"""
from __future__ import annotations

import argparse
import base64
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import date
import hashlib
import io
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_SERVER = ROOT.parent / "rabbitlands-server"
CACHE = ROOT / ".local/asset-authoring/working/bestiary-20261021/portraits"
TEMPLATE = ROOT / "tools/bestiary/template.html"
OUTPUT = ROOT / "docs/bestiary/creatures.html"
PORTRAIT_SIZE = 160
PORTRAIT_VERSION = "bestiary-portrait-v2"
FAMILY_NAMES = {
    "beast": "Wildlife", "humanoid": "Humanoids", "avian": "Birds",
    "construct": "Constructs", "aquatic": "Aquatic life", "undead": "Undead",
    "insect": "Insects", "canine": "Hounds & wolves", "crustacean": "Shellfish",
    "feline": "Big cats", "draconic": "Dragons & kin", "reptile": "Reptiles",
    "spirit": "Spirits", "cervine": "Deer & antelope", "plant": "Forest folk",
    "ursine": "Bears", "vulpine": "Foxes",
}


def underground_habitats(server: Path) -> dict[tuple[int, int], str]:
    """Resolve every wild resident on the regional underground maps to its own cave."""
    from collections import deque
    from eloria.collision import CollisionMap
    from tools.authored_collision import read_grid

    profile = server / "config/eloria"
    # Several caves share one map. Use the walkable component of each
    # entrance so a book entry never directs a player to a different cave.
    cave = {}
    meta = json.loads((profile / "client_content_manifest.json").read_text(encoding="utf-8"))
    for inside in meta["continentV2"]["interiorMaps"]:
        if not inside.endswith("_insides"):
            continue
        floors = cave[inside] = {}
        sections = meta["continentV2"]["interiorMaps"][inside]["sections"]
        grid = CollisionMap.from_grid(read_grid(server / "tools/collision" / f"{inside}.escg.gz"))
        for section in sections:
            start = tuple(section["arrival"])
            todo = deque([start])
            floors[start] = section["name"]
            while todo:
                x, y = todo.popleft()
                for point in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if point not in floors and grid.can_step(x, y, *point, 2):
                        floors[point] = section["name"]
                        todo.append(point)
    return cave


def landfall_encounters(server: Path, creatures, spawns, maps, cave) -> dict:
    """Public encounter labels, derived from the same homes and courts as the game."""
    from eloria.spawn_groups import load_bosses, load_instance_control, load_spawn_groups

    profile = server / "config/eloria"
    invasion = profile / "spawn_groups/invasion"
    roster = {key: dict(homes=[], gauntlets=[], events=[])
              for key, c in creatures.items() if c.raw.get("spawn_mode") == "landfall"}
    if not roster:
        return {}
    for row in spawns:
        if row.creature in roster and not row.tame:
            habitat = (cave[row.map_id][row.x, row.y] if row.map_id in cave else maps[row.map_id].name)
            record = roster[row.creature]
            if habitat not in record["homes"]:
                record["homes"].append(habitat)
            if row.map_id in cave:
                record["underground"] = True
            elif row.map_id in {"hornmere", "whitepeak"}:
                record["north"] = True
            elif row.map_id in {"coilmere", "suncoil"}:
                record["south"] = True

    for record in roster.values():
        record["homes"].sort()

    ecology = json.loads((profile / "gauntlet_ecology.json").read_text(encoding="utf-8"))
    bosses = load_bosses(invasion / "bosses.def")
    courts = load_spawn_groups(invasion / "gauntlets_trail.def")
    for route, keys in ecology.items():
        road = load_instance_control(profile / "instances" / f"{route}_gauntlet.def")
        if road.exit_map != "landfall":
            continue
        kinds = set(keys)
        for leg in road.legs:
            if leg.kind == "court":
                for variant in leg.variants:
                    for name in variant:
                        boss = bosses.get(courts[name.casefold()].boss_type.casefold())
                        if boss:
                            kinds.add(boss.creature)
        for key in kinds & roster.keys():
            roster[key]["gauntlets"].append(road.description)

    for hunt in json.loads((profile / "field_hunts.json").read_text(encoding="utf-8")):
        for key in (hunt["pack"], hunt["boss"]):
            if key in roster:
                roster[key]["hunt"] = True
                roster[key]["events"].append(
                    f'{maps[hunt["map"]].name} hunt · {hunt["window"]} or clear the pack · #hunts {hunt["map"]}')
    for table in ("invasion_landfall.def", "invasion_frontier.def", "invasion_nymara.def"):
        for wave in load_spawn_groups(invasion / table).values():
            # A _b alternative has the same guards. Only its named leader
            # needs another entry in the guide.
            members = set() if wave.name.endswith("_b") else {point.creature for point in wave.points}
            if wave.boss_type and wave.boss_type.casefold() in bosses:
                members.add(bosses[wave.boss_type.casefold()].creature)
            for key in members & roster.keys():
                roster[key]["invasion"] = True
                roster[key]["events"].append("Invasion · " + wave.description.replace(": ", " · ", 1))
    return roster


def field_notes(profile: Path, maps, spawns) -> dict[str, list[str]]:
    """Describe changes in abundance without listing visitors as permanent homes."""
    permanent = {(s.map_id, s.creature) for s in spawns if not s.tame}
    changes = defaultdict(Counter)
    for patch in json.loads((profile / "landfall_cycles.json").read_text(encoding="utf-8")):
        area = patch["map"]
        for when in ("night", "spring", "summer", "autumn", "winter"):
            if when in patch:
                changes[patch["resident"], area][when] -= len(patch["homes"])
                changes[patch[when], area][when] += len(patch["homes"])
    notes = defaultdict(list)
    for (species, area), delta in sorted(changes.items()):
        for when, count in delta.items():
            if count == 0:
                continue
            if (area, species) not in permanent:
                text = when.capitalize() + " only"
            elif when == "night":
                text = "More at night" if count > 0 else "More by day"
            else:
                text = ("More in " if count > 0 else "Fewer in ") + when
            notes[species].append(f"{maps[area].name} · {text}")
    notes["nightweave_spider"].append(
        "Pinebrow · The marked spider in the copper cut is a late-game hunt. Give it a wide berth.")
    return notes


def sync_frontier(rows: list[dict]) -> None:
    """Keep the optional motion viewer searchable by body name and final title."""
    path = ROOT / "godot-client/data/actors/frontier.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    by_key = {row["id"]: row for row in rows if "landfall" in row}
    if set(by_key) != {entry["type"] for entry in data["creatures"]}:
        raise ValueError("Frontier review and server roster differ")
    for entry in data["creatures"]:
        row = by_key[entry["type"]]
        if entry["name"] != row["name"]:
            entry.setdefault("formName", entry["name"])
        entry["name"] = row["name"]
        for key in ("level", "health", "attack", "defense", "boss"):
            entry[key] = row[key]
        entry["landfall"] = row["landfall"]
        if row.get("projectile"):
            entry.update(projectile=row["projectile"], range=row["range"])
        else:
            entry.pop("projectile", None)
            entry.pop("range", None)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n",
                    encoding="utf-8", newline="\n")


REGION_NOTES = {
    "landfall": "Start beyond the beam with rabbits and hedgehogs. Kobolds and foragers make a tougher second hunt.",
    "warrenmead": "Foxes take over some rabbit runs at night. Look for larger burrowers and Quillhide hunters farther out.",
    "pinebrow": "Kobolds work the forest edge. More moths and wolves appear after dark. Give the marked spider in the copper cut a wide berth.",
    "twinbrook": "Follow the river for small game. Brigands hold the roads, and wolves are more common after dark.",
    "reedfall": "Look for snappers and silt golems in the reeds. Dusk trolls spread across the marsh at night.",
    "brambleshaw": "Fern trolls and Bramblepaws shelter in the thickets. Watch for spiders after dark.",
    "boarsend": "Hunt boars and Quillhides in the brush. Ogre warriors and owlbears are tougher quarry.",
    "stagheath": "Centaur outrunners share the grassland with deer. Antler Stags visit in autumn.",
    "hearthcroft": "Brigands and enforcers control the farm roads. Look for antelope and owlbears beyond the crofts.",
    "greenlight": "Start with crabs on the tidal flats. The sirens and Tideclaws along the shore hit harder.",
    "ravenhead": "Harpy lookouts and cliff ogres watch the heights. More Storm Harpies gather at night.",
    "saltsound": "The coast gives way to scorpions, fire spirits and drakes around the crater. The Geode is dangerous even for seasoned hunters.",
    "ringholm": "Horses and centaurs roam the steppe. Worg riders and Thunder Wyrms are more common after dark.",
    "coilmere": "Lynx stalk the forest. Watch the water for crocodiles and hydras, and the cliffs for wyverns.",
    "suncoil": "Azure Scales guard the temple approaches. Ancient hydras and dragons hunt beyond them.",
    "hornmere": "Tuskfolk and storm revenants roam the high ground above the deer lawns. Rimeback Mammoths visit in winter.",
    "whitepeak": "Wolves hunt the lower slopes. The snowfields shelter glacier giants, frost wyrms and mammoth herds.",
}


def hunting_grounds(profile, creatures, spawns, maps, caves, rows):
    """Describe the served population, counting each home once in each of eight phases."""
    from statistics import median
    from eloria.landfall_wildlife import Wildlife, eligible_homes, load_cycles
    from eloria.seasons import NAMES

    meta = json.loads((profile / "client_content_manifest.json").read_bytes())["continentV2"]
    guides = {maps[key].name: {"kind": "Region", "overview": REGION_NOTES[key], "routes": []}
              for key in meta["maps"]}
    for inside in caves:
        for section in meta["interiorMaps"][inside]["sections"]:
            guides[section["name"]] = {"kind": "Cave", "overview": section["danger"].rstrip(".") + ".",
                                       "routes": []}

    def title(key, x, y):
        return caves[key][x, y] if key in caves else maps[key].name

    for src, _, x, y, dest, dx, dy, *_ in meta["undergroundPortals"]:
        if src not in caves and dest not in caves:
            continue
        here, there = title(src, x, y), title(dest, dx, dy)
        if there not in guides[here]["routes"]:
            guides[here]["routes"].append(there)

    residents = defaultdict(list)
    for home in spawns:
        if not home.tame and (home.map_id in caves or home.map_id in meta["maps"]):
            residents[title(home.map_id, home.x, home.y)].append(home)
    homes = eligible_homes(spawns, creatures)
    wildlife = Wildlife(homes, load_cycles(profile / "spawns.txt", homes, creatures, overlay=True))
    by_id = {r["id"]: r for r in rows}
    for area, points in residents.items():
        samples, abundance = [], Counter()
        for season in NAMES:
            for sky in ("day", "night"):
                keys = [wildlife.resident(h, (sky, season.lower())) for h in points]
                samples.append(math.floor(median(by_id[k]["rating"] for k in keys) + 0.5))
                abundance.update(keys)
        # Prefer the easier quarry when species are equally abundant. A
        # lone endgame hunt already has its own strongest-resident line.
        common = sorted(abundance, key=lambda key: (-abundance[key], by_id[key]["rating"], key))
        guides[area].update(
            typical=[min(samples), max(samples)],
            common=common[:3],
            peak=max(abundance, key=lambda key: by_id[key]["rating"]),
            hostile=any(by_id[k]["aggressive"] for k in abundance),
        )
    return guides


def sync_encyclopedia(rows: list[dict], atlas: str, columns: int, grounds: dict) -> None:
    """Ship just the public field guide and the same portraits as the offline guide."""
    fields = ("id", "name", "formerName", "command", "portrait", "level", "boss", "family", "availability",
              "fieldMaps", "tameMaps", "aggressive", "assistFamily", "attack", "defense",
              "health", "damage", "armor", "range", "poison", "rating", "fieldNotes")
    entries = []
    for row in rows:
        entry = {field: row[field] for field in fields if field in row}
        if row["boss"] and row.get("landfall", {}).get("gauntlets"):
            entry["gauntlets"] = row["landfall"]["gauntlets"]
        entries.append(entry)
    data = {"columns": columns, "size": PORTRAIT_SIZE, "creatures": entries, "grounds": grounds}
    path = ROOT / "godot-client/data/reference/bestiary.json"
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n",
                    encoding="utf-8", newline="\n")
    (ROOT / "godot-client/assets/ui/bestiary.webp").write_bytes(base64.b64decode(atlas))


def load_catalog(server: Path) -> tuple[list[dict], list[dict]]:
    rows, models, _ = load_guide(server)
    return rows, models


def load_guide(server: Path) -> tuple[list[dict], list[dict], dict]:
    sys.path.insert(0, str(server))
    from eloria import companion_pacts as pacts, companion_rules as keepers
    from eloria import content_overlay
    from eloria.creature_names import invasion_name
    from eloria.creatures import load_creatures
    from eloria.drops import load_drops
    from eloria.invasion_assistant import combat_rating
    from eloria.maps import load_maps
    from eloria.questlines import load_questlines
    from eloria.spawns import load_spawns
    from eloria.recipes import load_recipes
    from eloria.stats import MAX_SKILL_LEVEL
    from tools.generate_drops import family_of, load_families

    profile = server / "config/eloria"
    creatures = load_creatures(profile / "creatures.txt")
    drops = load_drops(profile / "drops.txt")
    maps, _ = load_maps(str(profile / "maps.txt"), overlay=True)
    spawns = load_spawns(profile / "spawns.txt", overlay=True)
    cave = underground_habitats(server)
    landfall = landfall_encounters(server, creatures, spawns, maps, cave)
    notes = field_notes(profile, maps, spawns)
    isles = content_overlay.overlay_maps(profile / "maps.txt", True)
    hunts = load_questlines(profile / "questlines.txt", overlay=True)
    residents = pacts.resident_hints(
        spawns, isles, ((stage.target, stage.map_id, stage.mark)
                        for quest in hunts.values() for stage in quest.stages if stage.mark))

    summons = {r.summon: r for r in load_recipes(profile / "recipes.txt") if r.summon}
    families = load_families(profile / "drop_families.txt")
    extents = json.loads((server / "tools/creature_extents.json").read_text(encoding="utf-8"))["extents"]
    registry = json.loads((ROOT / "godot-client/data/actors/models.json").read_text())
    retired = set(json.loads((ROOT / "godot-client/data/assets/retired_procedural_models.json").read_text())["runtimePaths"])
    models = {}
    rows = []

    def map_name(key: str) -> str:
        return maps[key].name if key in maps else key.replace("_", " ").title()

    # Reuse the original portrait cells when a creature changes name. Multiple
    # bosses can use the same model, so assign cells before sorting the labels.
    for key, c in sorted(creatures.items(), key=lambda pair: pair[1].raw.get(
            "former_name", pair[1].name).casefold()):
        # Reusable training targets have no creature loot or field encounters.
        if key == "temple_practice_dummy":
            continue
        model_key = registry["actorTypes"][str(c.actor_type)]
        model = registry["models"][model_key]
        relative = model["scene"].removeprefix("res://")
        if relative.removeprefix("assets/") in retired:
            raise ValueError(f"Retired portrait source: {model_key}")
        source = ROOT / "godot-client" / relative
        if not source.is_file():
            raise FileNotFoundError(source)
        if model_key not in models:
            models[model_key] = {"key": model_key, "path": str(source),
                                 "index": len(models)}
        placements = [s for s in spawns if s.creature == key]
        field = sorted({cave[s.map_id][s.x, s.y] if s.map_id in cave else map_name(s.map_id)
                        for s in placements
                        if not s.tame and not s.map_id.endswith("_secrets")})
        training = sorted({map_name(s.map_id) for s in placements
                           if not s.tame and s.map_id.endswith("_secrets")})
        tame = sorted({map_name(s.map_id) for s in placements if s.tame})
        aggressive = c.raw.get("aggressive", "0").casefold() in {"1", "true", "yes", "on"}
        group = "special" if c.boss or not field else "aggressive" if aggressive else "passive"
        availability = "Named boss" if c.boss else "Field creature" if field else "Livestock" if tame else "Encounter catalog"
        base = next((other.name for other in creatures.values()
                     if not other.boss and c.boss and other.actor_type == c.actor_type), "")
        family = family_of(c, families).name
        extent = extents.get(str(c.actor_type))
        size_factor = c.scale * float(model.get("import", {}).get("scale", 1.0))
        row = {
            "id": key, "name": c.name, "attack": c.attack, "defense": c.defense,
            "average": (c.attack + c.defense) / 2, "level": c.level,
            "rating": combat_rating(c.attack + c.defense, c.effective_damage_max,
                                    c.armor_max, c.material_points),
            "health": c.material_points, "ether": c.ethereal_points,
            "damage": [c.effective_damage_min, c.effective_damage_max],
            "armor": [c.armor_min, c.armor_max], "attributes": c.attributes,
            "range": c.attack_range, "poison": c.poison_damage,
            "size": ({axis: round(float(extent[axis]) * size_factor, 2)
                      for axis in ("width", "depth", "height")} if extent else None),
            "footprint": [c.footprint.width, c.footprint.depth],
            "aggressive": aggressive, "boss": c.boss, "base": base,
            "family": FAMILY_NAMES.get(family, family.title()),
            "group": group, "availability": availability,
            "fieldMaps": field, "trainingMaps": training, "tameMaps": tame,
            "summonable": key in summons, "portrait": models[model_key]["index"],
            "endgame": not c.boss and min(c.attack, c.defense) >= MAX_SKILL_LEVEL,
            "aboveCap": min(c.attack, c.defense) > MAX_SKILL_LEVEL,
            "cutoffs": {name: int(c.raw[name]) for name in
                        ("ignore_defense", "ignore_attack", "ignore_combat") if name in c.raw},
            "drops": [{"item": d.item, "min": d.minimum, "max": d.maximum,
                       "chance": d.chance, "rare": d.rare} for d in drops[key]],
        }
        if former := c.raw.get("former_name"):
            row["formerName"] = former
        if invasion_name(c) != key:
            row["command"] = invasion_name(c)
        if key in notes:
            row["fieldNotes"] = notes[key]
        # Combat allies can cross loot categories and include several roles.
        if c.assist_family:
            row["assistFamily"] = c.assist_family.replace("_", " ").title()
        if key in summons:
            call = summons[key]
            skill = keepers.ROSTER[key]
            row.update(summoningLevel=call.level, animalNexus=call.animal_nexus,
                       callEther=call.mana, callSupplies=call.ingredients,
                       callRole=skill.role, callAbility=skill.skill, callEffect=skill.description,
                       callStrict=pacts.strict(key), solo=key in pacts.SOLO)
            if pact := pacts.PACTS.get(key):
                row["pact"] = dict(method=pact.method, rite=pact.rite, supplies=pact.offerings,
                                   habitat=pact.habitat, **residents.get(pact.quarry or key, {}))
                if pact.quarry:
                    row["pact"]["target"] = creatures[pact.quarry].name
            if crest := pacts.CRESTS.get(key):
                row["crest"] = dict(name=crest.name, boss=creatures[crest.boss].name,
                                    guardian=creatures[crest.guardian].name, habitat=crest.habitat,
                                    **residents.get(crest.guardian, {}))
        if key in landfall:
            if (model.get("frontierShot", {}).get("kind", "") != c.missile
                    or bool(c.missile) != c.is_ranged):
                raise ValueError(f"Ranged profile differs between server and client for {key}")
            if c.missile:
                row["projectile"] = c.missile
            row["landfall"] = landfall[key]
            row["fieldMaps"] = landfall[key]["homes"]
        rows.append(row)
    rows.sort(key=lambda row: row["name"].casefold())
    return rows, list(models.values()), hunting_grounds(profile, creatures, spawns, maps, cave, rows)


def render_portrait(model: dict) -> tuple[int, Path]:
    sys.path.insert(0, str(ROOT / "eloria-assets/tools"))
    import render_creature_qa as renderer
    path = Path(model["path"])
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    signature = hashlib.sha256((digest + PORTRAIT_VERSION).encode()).hexdigest()[:24]
    target = CACHE / f"{signature}.webp"
    if not target.exists():
        document, binary = renderer.read_glb(path)
        names = {clip.get("name", "") for clip in document.get("animations", [])}
        clip = next((name for name in ("Idle_A", "Idle", "idle", "Fighting_Idle") if name in names), None)
        batches = renderer.gather(document, binary, clip=clip, time=.2)
        low, high = renderer.model_bounds(batches)
        centre = (low + high) / 2
        half = (high - low) * .57
        from PIL import Image
        image = renderer.render(batches, PORTRAIT_SIZE * 2, 35, 14,
                                (centre - half, centre + half))
        image = image.resize((PORTRAIT_SIZE, PORTRAIT_SIZE), Image.Resampling.LANCZOS)
        image.save(target, "WEBP", quality=83, method=6)
    return model["index"], target


def build_portraits(models: list[dict]) -> tuple[str, int, int]:
    from PIL import Image
    CACHE.mkdir(parents=True, exist_ok=True)
    columns = 16
    rows = math.ceil(len(models) / columns)
    atlas = Image.new("RGB", (columns * PORTRAIT_SIZE, rows * PORTRAIT_SIZE), "#353c39")
    # Lift studio exposure so dark coats remain legible at table-icon size.
    exposure = [round(255 * (value / 255) ** .82) for value in range(256)] * 3
    # The renderer is read-only and each worker has a distinct output hash.
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = [pool.submit(render_portrait, model) for model in models]
        for count, job in enumerate(as_completed(jobs), 1):
            index, path = job.result()
            with Image.open(path) as image:
                atlas.paste(image.convert("RGB").point(exposure), ((index % columns) * PORTRAIT_SIZE,
                                   (index // columns) * PORTRAIT_SIZE))
            if count % 24 == 0 or count == len(models):
                print(f"Portraits {count}/{len(models)}", flush=True)
    encoded = io.BytesIO()
    atlas.save(encoded, "WEBP", quality=84, method=6)
    return base64.b64encode(encoded.getvalue()).decode(), columns, rows


def guide_payload(date_text, rows, columns, portrait_rows):
    """Use the same fractional percentages as the server selected by load_catalog."""
    from eloria.stats import MAX_SKILL_LEVEL
    from eloria.summoning import combat_percentages
    return {"date": date_text, "playerCap": MAX_SKILL_LEVEL, "columns": columns,
            "portraitRows": portrait_rows, "creatures": rows,
            "callScales": [combat_percentages(level) for level in range(MAX_SKILL_LEVEL + 1)]}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", type=Path, default=DEFAULT_SERVER)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--date", default=date.today().isoformat())
    parser.add_argument("--render-only", action="store_true")
    parser.add_argument("--sync-encyclopedia", action="store_true",
                        help="Update the in-game Bestiary and its portrait atlas")
    parser.add_argument("--sync-frontier", action="store_true",
                        help="Update the review metadata from this server roster")
    args = parser.parse_args()
    rows, models, grounds = load_guide(args.server.resolve())
    if args.sync_frontier:
        sync_frontier(rows)
    atlas, columns, portrait_rows = build_portraits(models)
    if args.sync_encyclopedia:
        sync_encyclopedia(rows, atlas, columns, grounds)
    if args.render_only:
        print(f"Cached {len(models)} current-model portraits.")
        return
    payload = guide_payload(args.date, rows, columns, portrait_rows)
    payload["grounds"] = grounds
    # HTML-safe JSON also handles future authored names containing markup.
    data = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    html = TEMPLATE.read_text(encoding="utf-8").replace("__CREATURE_DATA__", data).replace("__PORTRAIT_ATLAS__", atlas)
    if "__CREATURE_DATA__" in html or "__PORTRAIT_ATLAS__" in html:
        raise RuntimeError("Unresolved template marker")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(html, encoding="utf-8", newline="\n")
    print(f"{len(rows)} creatures, {len(models)} portraits -> {args.output}")
    print(f"Standalone HTML: {args.output.stat().st_size / 1024:.0f} KiB")


if __name__ == "__main__":
    main()
