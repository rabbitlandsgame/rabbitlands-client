"""Frontier actors use compact anatomy-specific rigs and seven native clips."""
import hashlib
import json
from pathlib import Path

from test_native_glb_assets import accessor_rows, glb_document


CLIENT = Path(__file__).resolve().parents[1]


def test_frontier_registry_and_assets():
    registry = json.loads((CLIENT / "data/actors/models.json").read_text(encoding="utf-8"))
    roster = json.loads((CLIENT / "data/actors/frontier.json").read_text(encoding="utf-8"))["creatures"]
    assert len(roster) == len({r["sha256"] for r in roster}) == 200
    assert {r["actorType"] for r in roster} == set(range(800, 1000))
    actions = json.loads((CLIENT / "data/animations/frontier.json").read_text(encoding="utf-8"))
    assert set(actions["loopingClips"]) == {"Idle_A", "Fighting_Idle", "Walk", "Jog"}
    assert len({r["name"].casefold() for r in roster}) == len(roster)
    for row in roster:
        # Stable keys continue to connect saves, spawn tables and native GLBs.
        differs = row.get("formName", row["name"]).lower().replace(" ", "_") != row["type"]
        assert differs == row.get("renamed", False), row["type"]

    assert sum(row["boss"] for row in roster) == 18
    levels = sorted({row["level"] for row in roster})
    assert (len(levels), levels[0], levels[-1]) == (200, 14, 250)
    assert max(b - a for a, b in zip(levels, levels[1:])) <= 5
    for row in roster:
        assert row["attack"] + row["defense"] == 2 * row["level"]
        assert row["landfall"]["gauntlets"]
        assert row["landfall"]["invasion"]
        assert any(event.startswith("Invasion · ") for event in row["landfall"]["events"])
        assert bool(row["landfall"]["homes"]) != row["boss"]
    grounded_gaits = 0
    for row in roster:
        key = row["type"]
        assert registry["actorTypes"][str(row["actorType"])] == key
        model = registry["models"][key]
        assert model["scene"] == model["animationLibrary"]
        assert model["animationMap"] == "res://data/animations/frontier.json"
        assert model["import"]["forwardAxisCorrectionDegreesY"] == 180
        path = CLIENT / model["scene"].removeprefix("res://")
        assert hashlib.sha256(path.read_bytes()).hexdigest() == row["sha256"], key
        doc = glb_document(path)
        assert all("uri" not in obj for obj in doc["images"] + doc["buffers"])
        joints = doc["skins"][0]["joints"]
        names = {doc["nodes"][idx]["name"] for idx in joints}
        assert len(names) == len(joints) <= 64
        assert set(model["attachments"].values()) <= names
        shot = model.get("frontierShot")
        assert bool(shot) == ("projectile" in row) == ("range" in row), key
        if shot:
            assert shot["kind"] == row["projectile"]
            assert shot["bone"] in names and len(shot["offset"]) == 3, key
            if shot["kind"] == "arrow":
                assert row["range"] == 7 and shot["bone"] == "Nock"
            elif shot["kind"] == "bolt":
                assert row["range"] == 6 and shot["bone"].startswith("Grip")
            else:
                assert 6 <= row["range"] <= 8
        assert len(doc["animations"]) == 7
        assert {a["name"] for a in doc["animations"]} == set(actions["actions"].values())

        # All clips must key the same translations so a gait cannot leak its
        # planted-leg offsets into an idle, strike or collapse.
        translation_sets = []
        for animation in doc["animations"]:
            translation_sets.append({
                doc["nodes"][ch["target"]["node"]]["name"]
                for ch in animation["channels"]
                if ch["target"]["path"] == "translation"
            })
        assert all(bones == translation_sets[0] for bones in translation_sets), key
        supports = {
            bone for bone in translation_sets[0]
            if bone.startswith(("Leg", "Fore", "Hind", "Foot"))
        }
        stride = model.get("strideMetresPerSecond")
        assert bool(supports) == bool(stride), key
        # Low, wide stances follow the terrain like the native cave spiders.
        # Keep riders and upright torsos vertical, and leave flyers unbanked.
        follows_slope = any(name.startswith(("Foot", "Fore")) for name in supports) and "ArmL" not in names
        assert model["import"].get("alignToSurface", False) == follows_slope, key
        if supports:
            grounded_gaits += 1
            assert len(supports) >= 2 and 0 < stride["walk"] < stride["run"], key
    assert grounded_gaits == 169


def test_frontier_seams_and_moving_equipment():
    """A texture seam must stay closed when the arm or leg next to it moves."""
    roster = json.loads((CLIENT / "data/actors/frontier.json").read_text(encoding="utf-8"))["creatures"]
    directory = CLIENT / "assets/actors/native/creatures/frontier"
    carriers = grips = 0
    for row in roster:
        key = row["type"]
        path = directory / f"{key}.glb"
        doc = glb_document(path)
        raw = path.read_bytes()
        binary = raw[28 + int.from_bytes(raw[12:16], "little"):]
        joints = doc["skins"][0]["joints"]
        bones = {doc["nodes"][node]["name"]: node for node in joints}
        rigid = set()
        seams = {}
        for part in doc["meshes"][0]["primitives"]:
            points, indices, weights = (
                accessor_rows(doc, binary, part["attributes"][name])
                for name in ("POSITION", "JOINTS_0", "WEIGHTS_0")
            )
            for point, ids, values in zip(points, indices, weights, strict=True):
                # A model may split a vertex for a new normal, material or UV.
                # Its copies must still have the same skin deformation.
                original_ids, original_weights = seams.setdefault(point, (ids, values))
                assert ids == original_ids, (key, point)
                if values != original_weights:
                    assert all(abs(a - b) < .0002 for a, b in zip(values, original_weights)), (key, point)
                if values[0] > .9999:
                    rigid.add(joints[ids[0]])

        # Every held item pivots off its own arm, including the two pincer rigs.
        parents = {}
        for side in ("L", "R"):
            name = "Grip" + side
            if name in bones:
                parents[name] = ("Arm" if "Arm" + side in bones else "Pincer") + side
        carriers += bool(parents)
        grips += len(parents)
        actor = row["actorType"]
        if actor in (889, 987):
            hand, draw = ("R", "L") if actor == 889 else ("L", "R")
            parents["Nock"] = "Grip" + hand
            parents["Draw" + draw] = "Arm" + draw
        if actor == 948:
            parents.update(FlailCoupler="GripL", FlailHead="FlailCoupler")
        if actor == 848:
            parents.update(AugerL="PincerL", AugerR="PincerR")
        if actor in (986, 987):
            parents.update(ShinL="LegL", ShinR="LegR")
        for name, parent in parents.items():
            node = bones[name]
            assert node in doc["nodes"][bones[parent]]["children"], (key, name)
            assert node in rigid, (key, name)
            channel = "translation" if name == "Nock" else "rotation"
            moving_clip = "Jog" if name.startswith("Shin") else "Sword_Attack"
            for animation in doc["animations"]:
                tracks = [ch for ch in animation["channels"]
                          if ch["target"] == {"node": node, "path": channel}]
                assert len(tracks) == 1, (key, name, animation["name"])
                if animation["name"] == moving_clip:
                    sampler = animation["samplers"][tracks[0]["sampler"]]
                    frames = accessor_rows(doc, binary, sampler["output"])
                    assert any(abs(a - b) > .001 for frame in frames
                               for a, b in zip(frame, frames[0])), (key, name)
    assert (carriers, grips) == (113, 127)
