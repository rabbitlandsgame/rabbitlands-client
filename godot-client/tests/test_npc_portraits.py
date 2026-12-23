"""Verify the presentation registry against the actual shipped heads and clothing."""
import json
from pathlib import Path
import re

import pytest


CLIENT = Path(__file__).resolve().parents[1]


def actors(name):
    return json.loads((CLIENT / "data/actors" / f"{name}.json").read_text(encoding="utf-8"))


BOOK = actors("npc_portraits")
PEOPLE = BOOK["npcs"]
BASE = actors("npc_characters")["npcs"]
FACES = actors("npc_human_faces")["npcs"]
MODELS = actors("models")["models"]
GEAR = actors("equipment")["models"]
COMMON = ("jaw", "cheekbones", "nose", "face_length", "eye_size", "eye_tilt",
          "eye_spacing", "nose_width", "lip_fullness", "brow_depth")
HUMAN = {"eyelid", "eye_style", "eye_depth", "brow_height", "nose_length", "nose_bridge",
         "nose_tip", "mouth_width", "cupid_bow", "cheek_fullness", "chin_projection",
         "chin_width", "ear_size"}
CLOTH = ("shirt", "trim", "pants", "boots")


def test_every_story_character_and_spawn_alias_has_an_unambiguous_identity():
    assert BOOK["schemaVersion"] == 1
    assert BASE.keys() <= PEOPLE.keys()
    assert FACES.keys() == {k for k, v in PEOPLE.items() if v["model"].startswith("luminous_")}
    identities = {}
    for key, row in PEOPLE.items():
        assert key == key.strip().casefold()
        for role in [row, *row.get("aliases", [])]:
            name = role.get("name", key)
            assert name == name.strip().casefold()
            wire = name.encode("latin1")[:29].decode("latin1").strip()
            pair = wire, role["actorType"]
            assert pair not in identities, (key, pair)
            identities[pair] = key
    assert len(PEOPLE) == 346
    assert len(identities) == 352
    assert identities["woman", 0] == identities["injured woman", 0] == "elen reed"
    assert identities["ostrid hollin", 0] == identities["ostrid hollin", 315]
    assert identities["hanne ashby", 301] == identities["hanne ashby", 349]
    for key, profiles in FACES.items():
        for profile in profiles:
            assert identities[key[:29].strip(), profile["actorType"]] == key


@pytest.mark.parametrize("key,row", PEOPLE.items())
def test_same_body_local_shape_and_valid_clothes(key, row):
    assert row.keys() <= {"actorType", "model", "homeRegion", "aliases", "defaults",
                          "dyes", "style", "shape", "equipmentVisuals"}
    assert row["model"] in MODELS
    if key in BASE:
        assert row["actorType"] == BASE[key]["actorType"]
        assert row["model"] == BASE[key]["model"]
    else:
        assert row["homeRegion"]
    shape = row["shape"]
    assert set(COMMON) <= shape.keys()
    assert all(type(value) is int and 0 <= value <= 100 for value in shape.values())
    if key in FACES:
        assert shape.keys() <= set(COMMON) | HUMAN
        assert len(shape) >= 19
        assert all(p["model"] == row["model"] for p in FACES[key])
        assert "skin" not in row["dyes"]
    else:
        assert set(COMMON) == shape.keys()
        assert row.get("style", {}).keys() <= {"hair", "skin", "eyes"}
    assert set(CLOTH) <= row["dyes"].keys() <= set(CLOTH) | {"skin"}
    assert all(re.fullmatch(r"#[0-9a-f]{6}", value) for value in row["dyes"].values())
    assert row.get("defaults", {}).keys() <= {"skin", "hair", "eyes"}
    worn = row.get("equipmentVisuals", {})
    assert worn.keys() <= {"2", "3", "4", "5", "6"}  # Weapons and hand props remain story items.
    for slot, visual in worn.items():
        spec = GEAR[f"{slot}:{visual}"]
        for fit in [spec, *spec.get("variants", {}).values()]:
            assert (CLIENT / fit["scene"].removeprefix("res://")).is_file()


def test_individual_bone_structure_and_wardrobe_do_not_depend_on_names_or_accessories():
    shapes, dyes, costumes, separates = {}, {}, {}, {}
    everyday = set()
    for key, row in PEOPLE.items():
        base = BASE.get(key, {}).get("equipmentVisuals", {})
        attire = base | row.get("equipmentVisuals", {})
        figures = tuple(row["shape"][field] for field in COMMON)
        colours = tuple(row["dyes"][field] for field in CLOTH)
        layers = tuple(attire.get(slot) for slot in ("5", "4", "6", "2", "3"))
        upper = layers[:2] + (colours[0],)
        for index, signature in ((shapes, figures), (dyes, colours), (separates, upper)):
            assert signature not in index, (key, index.get(signature))
            index[signature] = key
        if any(layers):
            assert layers not in costumes, (key, costumes.get(layers))
            costumes[layers] = key
        else:
            everyday.add(key)
    # Tool belts, apron and satchel use trade attachments. Practice and
    # rescue roles keep their ordinary dyed clothes through the story.
    assert everyday == {"ostrid hollin", "rowan hale", "bryony larch", "nella fenwick",
                        "maud fennick", "elen reed", "liora reed"}
