"""Qualify the shipped concept models without access to private authoring inputs."""
import hashlib
import io
import json
import math
import struct
import unittest
from pathlib import Path

from PIL import Image

CLIENT = Path(__file__).resolve().parents[1]
DATA = CLIENT / "data/world"
MODELS = CLIENT / "assets/world/isles"
SOURCE = CLIENT.parent / "eloria-assets/source/world_objects/isle-art.json"


def read_glb(raw):
    magic, version, size, n, chunk = struct.unpack_from("<4sIII4s", raw)
    if (magic, version, size, chunk) != (b"glTF", 2, len(raw), b"JSON"):
        raise ValueError("Invalid glTF header")
    doc = json.loads(raw[20:20 + n])
    payload = memoryview(raw)[28 + n:]
    if struct.unpack_from("<I4s", raw, 20 + n) != (len(payload), b"BIN\0"):
        raise ValueError("Invalid embedded buffer")
    return doc, payload


def view(doc, payload, index):
    part = doc["bufferViews"][index]
    offset = part.get("byteOffset", 0)
    return payload[offset:offset + part["byteLength"]]


class IsleArtTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.assets = json.loads(SOURCE.read_bytes())["assets"]
        cls.paths = json.loads((DATA / "isle-art.json").read_bytes())

    def test_shipping_set(self):
        groups = {"D": 34, "E": 20, "H": 40, "T": 24, "V": 40}
        expected = {f"{key}{n:02}" for key, count in groups.items() for n in range(1, count + 1)}
        self.assertEqual(expected, self.assets.keys())
        self.assertEqual(expected, self.paths.keys())
        self.assertEqual({p.name for p in MODELS.glob("*.glb")}, {v["file"] for v in self.assets.values()})
        self.assertTrue((MODELS / ".gdignore").is_file())
        for field in ("sha256", "sourceSha256"):
            self.assertEqual(len(expected), len({v[field] for v in self.assets.values()}))

    def test_own_image_geometry_and_scale(self):
        for key, model in self.assets.items():
            with self.subTest(model=key):
                path = MODELS / model["file"]
                self.assertEqual(self.paths[key], "res://" + path.relative_to(CLIENT).as_posix())
                raw = path.read_bytes()
                self.assertEqual(hashlib.sha256(raw).hexdigest(), model["sha256"])
                doc, payload = read_glb(raw)
                self.assertEqual(len(doc["meshes"]), 1)
                primitive, = doc["meshes"][0]["primitives"]
                self.assertEqual(primitive.get("mode", 4), 4)
                position = doc["accessors"][primitive["attributes"]["POSITION"]]
                indices = doc["accessors"][primitive["indices"]]
                self.assertEqual(indices["count"], model["triangles"] * 3)
                self.assertEqual(indices["componentType"], 5123)
                faces = view(doc, payload, indices["bufferView"])
                self.assertLess(max(v for v, in struct.iter_unpack("<H", faces)), position["count"])
                for lo, hi, size in zip(position["min"], position["max"], model["sizeMetres"]):
                    self.assertAlmostEqual(hi - lo, size, delta=0.0001)
                if key[0] in ("D", "H"):
                    self.assertAlmostEqual(0.0, position["min"][1], places=4)
                image, = doc["images"]
                self.assertNotIn("uri", image)
                with Image.open(io.BytesIO(view(doc, payload, image["bufferView"]))) as paint:
                    self.assertEqual(paint.size, (model["textureSize"],) * 2)
                    paint.verify()

    def test_harvest_and_reward_labels(self):
        data = json.loads((DATA / "objects.json").read_bytes())
        harvest = data["harvestables"]
        found = set()
        for group in (harvest, data["interactives"]):
            for entry in group["models"].values():
                scene = entry.get("scene", "")
                if scene not in self.paths.values():
                    continue
                key = Path(scene).name[:3].upper()
                found.add(key)
                self.assertTrue(entry["imported"])
                self.assertFalse(entry.get("retired"))
                for field in ("triangles", "sha256"):
                    self.assertEqual(entry[field], self.assets[key][field])
                self.assertAlmostEqual(entry["height"], self.assets[key]["sizeMetres"][1], delta=0.0001)
                if key.startswith("H") and int(key[1:]) >= 23:
                    label = entry["label"]
                    self.assertTrue(entry["standsAlone"] and entry["mineralSample"])
                    base = harvest["resources"][label]
                    self.assertEqual(harvest["models"][base], entry)
                    self.assertEqual(harvest["wallVariants"].get(label, [base]), [base])
        self.assertEqual(found, {f"H{i:02}" for i in range(1, 41)} | {f"D{i:02}" for i in range(1, 7)})
        for kind in ("variants", "wallVariants"):
            for label, choices in harvest[kind].items():
                for name in choices:
                    self.assertEqual(label, harvest["models"][name]["label"])

    def test_wall_carving_dimensions(self):
        book = json.loads((DATA / "descent-themes.json").read_bytes())
        carved = set()
        for theme in book["themes"].values():
            for rock in theme["wallRocks"]:
                if "relief" not in rock:
                    continue
                key = rock["asset"]
                self.assertEqual(book["assets"][key], self.paths[key])
                width, _, depth = self.assets[key]["sizeMetres"]
                self.assertEqual(rock["relief"], [width, depth])
                self.assertTrue(rock["align"])
                carved.add(key)
        self.assertEqual(carved, {"D09", "D12", "D16"})

    def test_apron_matches_native_rig(self):
        actor, _ = read_glb((CLIENT / "assets/actors/native/races/stoneborn_female.glb").read_bytes())
        doc, payload = read_glb((MODELS / self.assets["E19"]["file"]).read_bytes())

        def names(model):
            return [model["nodes"][i]["name"] for i in model["skins"][0]["joints"]]

        self.assertEqual(names(doc), names(actor))
        attrs = doc["meshes"][0]["primitives"][0]["attributes"]
        vertices = doc["accessors"][attrs["POSITION"]]["count"]
        for name in ("JOINTS_0", "WEIGHTS_0"):
            self.assertEqual(doc["accessors"][attrs[name]]["count"], vertices)

        def values(name, fmt):
            index = doc["accessors"][attrs[name]]["bufferView"]
            return struct.iter_unpack(fmt, view(doc, payload, index))

        bones = len(names(doc))
        for joints, weights in zip(values("JOINTS_0", "<4H"), values("WEIGHTS_0", "<4f")):
            self.assertLess(max(joints), bones)
            self.assertTrue(all(0 <= w <= 1 and math.isfinite(w) for w in weights))
            self.assertAlmostEqual(1.0, sum(weights), places=5)
