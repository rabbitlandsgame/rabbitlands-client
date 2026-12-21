"""Register the fitted field models and reward chests. No model generation."""
from __future__ import annotations

import argparse
import copy
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "godot-client"
SOURCE = "eloria-assets/source/world_objects/isle-art.json"
REGISTRY = CLIENT / "data/world/objects.json"

HARVEST = {
    "Sunleaf": (1, 2, 3), "Mushroom": (4, 5, 6), "Berries": (7, 8, 9), "Seed": (10, 11, 12),
    "Thistle": (13,), "Riverflax": (14,), "Orchid": (15,), "Silverleaf": (16,), "Sage": (17, 18),
    "Lavender": (19, 20), "Blue Berries": (21,), "Peat": (22,), "Coal": (23,), "Copper": (24,),
    "Iron Ore": (25,), "Slate": (26,), "Sulfur": (27,), "Salt": (28,), "Clay": (29,), "Flint": (30,),
    "Verdigris": (31,), "Silver Ore": (32,), "Gold Ore": (33,), "Titanium Ore": (34,), "Quartz": (35,),
    "Crystal": (36,), "Stormglass": (37,), "Ember Crystal": (38,), "Geode": (39,), "Bog Iron": (40,),
}
# Keep the plan's oriented salt pans and clay banks. Unmarked ground and all
# 17 wall resources use the same portable models. Bog iron occurs on the surface.
BANKS = {"Salt", "Clay"}
CHESTS = ("Descent Chest", "Descent Fine Chest", "Descent Ornate Chest")
CACHES = {"serpent_reliquary": "D04", "frozen_coffer": "D05", "gauntlet_strongbox": "D06"}
THEMES = {
    "ssarathi_gauntlet": "serpent_reliquary", "coil_causeway_gauntlet": "serpent_reliquary",
    "whitehorn_gauntlet": "frozen_coffer", "ice_stair_gauntlet": "frozen_coffer",
}


def selected(harvest: dict, label: str) -> bool:
    """Older registration passes still maintain the original imported assets."""
    current = harvest["models"].get(harvest["resources"].get(label), {})
    return current.get("source") == SOURCE and current.get("label") == label


def registry(current: dict) -> dict:
    sys.path.insert(0, str(ROOT / "eloria-assets/tools"))
    try:
        import imported_world_objects as models
    finally:
        sys.path.pop(0)
    catalog = copy.deepcopy(current)
    record = json.loads((ROOT / SOURCE).read_bytes())
    paths = json.loads((CLIENT / "data/world/isle-art.json").read_bytes())
    low, high = models.IMPORTED_TRIANGLE_BAND

    def entry(label, key):
        row = record["assets"][key]
        path = ROOT / record["directory"] / row["file"]
        scene = "res://" + path.relative_to(CLIENT).as_posix()
        measured = models.measure_glb(path)
        if paths[key] != scene or any(row[k] != measured[k] for k in ("sha256", "triangles")):
            raise ValueError(f"{key} does not match its provenance or runtime path")
        if not low <= measured["triangles"] <= high or measured["height"] != row["sizeMetres"][1]:
            raise ValueError(f"{key} exceeds its budget or is not grounded")
        return dict(label=label, imported=True, scene=scene, **measured, source=SOURCE)

    harvest = catalog["harvestables"]
    for label, numbers in HARVEST.items():
        prior = current["harvestables"]
        base = prior["models"][prior["resources"][label]]
        if base["label"] != label:
            raise ValueError(f"Unexpected resource for {label}")
        ids = []
        for number in numbers:
            row = entry(label, f"H{number:02}")
            key = "isle_" + Path(row["scene"]).stem.replace("-", "_")
            row.update(kind=base["kind"], tier=base["tier"], standsAlone=True)
            if len(numbers) > 1:
                row["varyInField"] = True
            if number >= 23:
                row["mineralSample"] = True
            harvest["models"][key] = row
            ids.append(key)
        harvest["resources"][label] = ids[0]
        if label not in BANKS and (len(ids) > 1 or label in harvest["variants"]):
            harvest["variants"][label] = ids
        if numbers[0] >= 23 and label != "Bog Iron":
            harvest["wallVariants"][label] = ids
    for group in ("variants", "wallVariants"):
        models.harvest_variants(harvest, harvest[group])
    rewards = catalog["interactives"]
    for index, label in enumerate(CHESTS, 1):
        rewards["models"][rewards["roles"][label]] = entry(label, f"D{index:02}")
    for key, asset in CACHES.items():
        rewards["models"][key] = entry("Cache", asset)
    rewards["roles"]["Cache"] = "gauntlet_strongbox"
    rewards["cacheThemes"] = THEMES.copy()
    return catalog


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    current = json.loads(REGISTRY.read_bytes())
    result = registry(current)
    if result != current:
        if args.check:
            raise SystemExit("Stale field or reward registry. Run register_isle_art.py --apply.")
        REGISTRY.write_bytes((json.dumps(result, indent=2) + "\n").encode("utf-8"))
    print("Checked 40 harvest models and six reward chests.")


if __name__ == "__main__":
    main()
