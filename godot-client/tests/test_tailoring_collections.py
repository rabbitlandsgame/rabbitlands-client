"""Keep Tailoring recipe icons and fitted scenes resolvable without an editor import."""
import json
from pathlib import Path
import struct


PROJECT = Path(__file__).resolve().parents[1]


def data(path):
    return json.loads((PROJECT / "data" / path).read_bytes())


def test_tailoring_artwork():
    icons = data("items/atlases.json")["customIcons"]
    recipes = data("manufacturing/recipes.json")["recipes"]
    categories = data("items/categories.json")["categories"]
    wardrobe = data("actors/equipment.json")
    retired = data("assets/retired_procedural_models.json")["retiredEquipmentKeys"]
    models = {row["name"]: (key, row) for key, row in wardrobe["models"].items()
              if "/tailoring_" in row.get("scene", "")}
    assert len(models) == 25
    colors = {f"{color} Cloth" for color in ("Yellow", "Green", "Red", "Blue", "Purple")}
    pieces = {r["output"]: r for r in recipes if r["skill"] == "tailoring"
              and (r["output"] in models or r["output"] in colors)}
    assert set(pieces) == set(models) | colors
    images = set()
    for name, recipe in pieces.items():
        icon = PROJECT / icons[str(recipe["outputImageId"])].removeprefix("res://")
        assert icon.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
        images.add(icon)
        if name in colors:
            assert recipe["outputQuantity"] == 2
            continue
        assert recipe["equipmentOutput"] and categories[name] == "Clothes"
        key, model = models[name]
        assert key not in retired
        for groups in wardrobe["fitGroups"].values():
            assert any(g in model["variants"] for g in groups)
        for sex in ("male", "female"):
            variant = model["variants"][f"canonical_human_{sex}"]
            scene = PROJECT / variant["scene"].removeprefix("res://")
            assert scene.parent.name == f"human_{sex}"
            with scene.open("rb") as stream:
                magic, version, size, length, kind = struct.unpack("<4sIII4s", stream.read(20))
                assert (magic, version, size, kind) == (b"glTF", 2, scene.stat().st_size, b"JSON")
                gltf = json.loads(stream.read(length))
            assert gltf["meshes"] and gltf["images"]
            assert all((scene.parent / im["uri"]).is_file() for im in gltf["images"])
            if key.startswith("3:"):
                assert variant["socket"]["bone"] == "Head"
            else:
                assert len(gltf["skins"][0]["joints"]) == 77
                assert all("WEIGHTS_0" in p["attributes"]
                           for mesh in gltf["meshes"] for p in mesh["primitives"])
    assert len(images) == len(pieces)
