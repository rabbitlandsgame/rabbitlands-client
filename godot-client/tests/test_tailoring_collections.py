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
    assert len(models) == 51
    assert {"Reedfall Boat Hat", "Blue Boat Hat", "Red Boat Hat"} <= models.keys()
    colors = {f"{color} Cloth" for color in ("Yellow", "Green", "Red", "Blue", "Purple")}
    pieces = {r["output"]: r for r in recipes if r["skill"] == "tailoring"
              and (r["output"] in models or r["output"] in colors)}
    assert set(pieces) == set(models) | colors
    images = set()
    scenes = set()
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
            scenes.add(scene)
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
    assert len(scenes) == 2 * len(models)


def test_boat_hat_crowns_are_centered_on_the_head_socket():
    # The side ribbon makes the full bounding box a poor center for the hat.
    # Check the top 18 mm of the crown against the socket instead.
    models = data("actors/equipment.json")["models"]
    for key in ("3:240", "3:245", "3:250"):
        for variant in models[key]["variants"].values():
            path = PROJECT / variant["scene"].removeprefix("res://")
            with path.open("rb") as stream:
                _, _, _, length, _ = struct.unpack("<4sIII4s", stream.read(20))
                doc = json.loads(stream.read(length))
                size, kind = struct.unpack("<I4s", stream.read(8))
                assert kind == b"BIN\0"
                binary = stream.read(size)
            primitive = doc["meshes"][0]["primitives"][0]
            positions = doc["accessors"][primitive["attributes"]["POSITION"]]
            view = doc["bufferViews"][positions["bufferView"]]
            offset = view.get("byteOffset", 0) + positions.get("byteOffset", 0)
            stride = view.get("byteStride", 12)
            points = [struct.unpack_from("<fff", binary, offset + i * stride)
                      for i in range(positions["count"])]
            top = max(y for _, y, _ in points)
            crown = [x for x, y, _ in points if y >= top - .018]
            assert abs((min(crown) + max(crown)) / 2) < .005, path
