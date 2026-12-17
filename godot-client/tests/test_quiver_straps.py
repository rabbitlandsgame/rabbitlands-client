"""Check the native quiver fits and their independent armor and cape shapes."""

import json
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np
import pytest

CLIENT = Path(__file__).resolve().parents[1]
ASSETS = CLIENT.parent / "eloria-assets"
sys.path.insert(0, str(ASSETS / "tools"))
import equipment_authoring as ea

SOURCE = ASSETS / "source/quivers"
NATIVE = CLIENT / "assets/actors/native"
QUIVERS = json.loads((SOURCE / "catalog.json").read_bytes())["assets"]
CATALOG = json.loads((CLIENT / "data/actors/equipment.json").read_bytes())


def primitives(path):
    doc, blob = ea.read_glb(path)
    part = doc["meshes"][0]["primitives"][0]
    arrays = {k: ea.accessor_array(doc, blob, i) for k, i in part["attributes"].items()}
    triangles = ea.accessor_array(doc, blob, part["indices"]).reshape(-1, 3)
    return doc, blob, part, arrays, triangles


@lru_cache
def body_measurements(race):
    rig = ea.load_rig(NATIVE / "races" / (race + ".glb"))
    height = rig.origin("Head")[1] / 1.568490028858185
    return rig.origin("upperarm_r")[1] - rig.origin("pelvis")[1] - 0.05 * height


def lengths(points, triangles):
    return np.linalg.norm(points[triangles] - points[np.roll(triangles, 1, axis=1)], axis=2)


@pytest.mark.parametrize("entry", QUIVERS, ids=lambda row: row["id"])
def test_quiver_strap_and_case(entry):
    _, _, _, original, indices = primitives(SOURCE / (entry["id"] + ".glb"))
    # The catalog provides the long axis of the case and the direction of
    # the original loop. Everything below its start stays on the rigid case.
    top, bottom = np.array(entry["top"]), np.array(entry["bottom"])
    length = np.linalg.norm(top - bottom)
    axis = (top - bottom) / length
    loop = np.array(entry["loop"]) - axis * np.dot(axis, entry["loop"])
    across = (original["POSITION"] - 0.5 * (top + bottom)) @ (loop / np.linalg.norm(loop))
    case = across < length * entry.get("strapStart", 0.17) - 1e-6
    assert case.mean() > 0.45

    variants = CATALOG["models"][f"8:{entry['visual']}"]["variants"]
    assert len(CATALOG["fitGroups"]) == 16
    for race, groups in CATALOG["fitGroups"].items():
        path = CLIENT / variants[groups[0]]["scene"].removeprefix("res://")
        assert path.name == entry["id"] + ".glb" and path.parent.name == race
        doc, blob, part, arrays, triangles = primitives(path)
        np.testing.assert_array_equal(indices, triangles)
        np.testing.assert_array_equal(original["TEXCOORD_0"], arrays["TEXCOORD_0"])
        joints = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]
        weights = arrays["WEIGHTS_0"]
        assert weights.min() >= 0 and arrays["JOINTS_0"].max() < len(joints)
        np.testing.assert_allclose(weights.sum(1), 1.0, atol=2e-6)
        spine = (weights * (arrays["JOINTS_0"] == joints.index("spine_03"))).sum(1)
        np.testing.assert_allclose(spine[case], 1.0, atol=2e-6)
        assert (spine[~case] < 0.9).sum() >= 25

        mesh = doc["meshes"][0]
        assert mesh["extras"]["targetNames"] == ["Cape_Clearance", "Armor_Clearance"]
        points = arrays["POSITION"]
        normal = arrays["NORMAL"]
        assert np.isfinite(points).all()
        np.testing.assert_allclose(np.linalg.norm(normal, axis=1), 1.0, atol=2e-5)
        deltas = []
        for target in part["targets"]:
            shift = ea.accessor_array(doc, blob, target["POSITION"])
            turned = normal + ea.accessor_array(doc, blob, target["NORMAL"])
            np.testing.assert_allclose(np.linalg.norm(turned, axis=1), 1.0, atol=2e-5)
            assert np.isfinite(shift).all()
            # The front follows the individual worn layers at runtime.
            np.testing.assert_array_equal(shift[points[:, 2] > 0.06], 0.0)
            deltas.append(shift)

        cape, armor = deltas
        # The cape tilts the case. Its opening may come closer to the
        # shoulder while the lower end moves away from the gathered folds.
        height = points[case, 1]
        offset = cape[case, 2]
        assert offset.mean() < -0.02
        assert offset[height.argmin()] < offset[height.argmax()] - 0.04
        # Armor adds a pure translation and cannot bend the seated arrows.
        np.testing.assert_allclose(armor[case, :2], 0.0, atol=1e-6)
        assert np.ptp(armor[case, 2]) < 1e-6 and armor[case, 2].max() < -0.05
        scale = body_measurements(race) * entry.get("caseScale", 1.0) / length
        reference = np.maximum(lengths(original["POSITION"], triangles) * scale, 0.001)
        # Bound the long diagonals of sparse strap panels at the two case
        # attachments, including the combined morph the artist never sees alone.
        for surface, limit in [
            (points, 3.8),
            (points + cape, 4.2),
            (points + armor, 4.9),
            (points + cape + armor, 5.4),
        ]:
            assert np.max(lengths(surface, triangles) / reference) < limit, path
