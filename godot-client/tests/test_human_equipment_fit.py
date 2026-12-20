"""Geometry contracts for the current Human wardrobe, armor and bow limbs."""

import json
import sys
from pathlib import Path

import numpy as np
import pytest

CLIENT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(CLIENT.parent / "eloria-assets" / "tools"))
import equipment_authoring as ea
from fit_acolyte_pendant import JEWEL


NATIVE = CLIENT / "assets/actors/native"
ITEMS = json.loads((CLIENT / "data/actors/equipment.json").read_text(encoding="utf-8"))["models"]


def surface(doc, blob, part):
    arrays = {k: ea.accessor_array(doc, blob, i) for k, i in part["attributes"].items()}
    faces = ea.accessor_array(doc, blob, part["indices"]).reshape(-1, 3)
    n = len(arrays["POSITION"])
    assert faces.max() < n and all(len(v) == n and np.isfinite(v).all() for v in arrays.values())
    np.testing.assert_allclose(np.linalg.norm(arrays["NORMAL"], axis=1), 1, atol=2e-5)
    return arrays, faces


def headpiece(sex, item):
    config = ITEMS[f"3:{item}"]["variants"][f"canonical_human_{sex}"]
    doc, binary = ea.read_glb(CLIENT / config["scene"].removeprefix("res://"))
    attrs, faces = surface(doc, binary, doc["meshes"][0]["primitives"][0])
    assert config["socket"]["bone"] == "Head" and not any(config["socket"]["rotationDegrees"])
    return attrs["POSITION"] + config["socket"]["offset"], faces


# Identity and expression offsets are sparse. The underlying accessor alone
# is usually an array of zeroes. Read just the float VEC3 morph payloads.
def morph(doc, blob, index):
    delta = ea.accessor_array(doc, blob, index).copy()
    layer = doc["accessors"][index].get("sparse")
    if layer:

        def rows(reader, dtype, width):
            view = doc["bufferViews"][reader["bufferView"]]
            off = view.get("byteOffset", 0) + reader.get("byteOffset", 0)
            return np.frombuffer(blob, dtype=dtype, count=layer["count"] * width, offset=off)

        ids = layer["indices"]
        dtype = {5121: "u1", 5123: "<u2", 5125: "<u4"}[ids["componentType"]]
        delta[rows(ids, dtype, 1)] = rows(layer["values"], "<f4", 3).reshape(-1, 3)
    return delta


@pytest.mark.parametrize("sex", ["male", "female"])
def test_pendant_clearance_including_expression_and_identity_extremes(sex):
    body = ea.load_rig(NATIVE / "races" / f"luminous_{sex}.glb", ("body",))
    origin = body.rest["Head"][:3, 3]
    doc, binary = ea.read_glb(NATIVE / "rl_heads" / f"rl_head_{sex}.glb")
    part = doc["meshes"][0]["primitives"][0]
    attrs, faces = surface(doc, binary, part)
    targets = np.stack([morph(doc, binary, t["POSITION"]) for t in part["targets"]])
    assert len(targets) >= 75 and np.max(targets[:, :, 2]) > 0.002
    # Giving every positive offset full weight at once overestimates how
    # far up and forward any point on a customized face can move.
    high = attrs["POSITION"] - origin + targets.clip(min=0).sum(axis=0)
    hood, triangles = headpiece(sex, 115)
    crystal = hood[triangles[np.isin(triangles, JEWEL).all(axis=1)]]
    assert len(crystal) > 0 and 0.025 < np.ptp(crystal[:, :, 1]) < 0.027
    # A separating plane between each pair of triangles proves a gap.
    # Use only upward/forward normals so the conservative bound applies.
    axes = np.array([[0, t, 1] for t in (0, 0.3, 0.5, 0.8, 1, 1.5, 2)] + [[0, 1, 0]])
    axes /= np.linalg.norm(axes, axis=1)[:, None]
    near = (crystal @ axes.T).min(axis=1)
    for points, indices in [(high, faces), (body.positions - origin, body.faces)]:
        far = (points @ axes.T)[indices].max(axis=1)
        assert (near[None] - far[:, None]).max(axis=2).min() > 0.010


def depths(vertices, faces, x, y):
    """All intersections of the +Z line through x,y with this surface."""
    a, b, c = vertices[faces].transpose(1, 0, 2)
    basis = np.stack([b[:, :2] - a[:, :2], c[:, :2] - a[:, :2]], axis=2)
    valid = np.abs(np.linalg.det(basis)) > 1e-12
    a, b, c = a[valid], b[valid], c[valid]
    u, v = np.linalg.solve(basis[valid], ([x, y] - a[:, :2])[:, :, None])[:, :, 0].T
    hit = (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1.000001)
    return (a[:, 2] * (1 - u - v) + b[:, 2] * u + c[:, 2] * v)[hit]


@pytest.mark.parametrize("sex", ["male", "female"])
def test_headwear_clearance_and_sight_lines(sex):
    head, blob = ea.read_glb(NATIVE / "rl_heads" / f"rl_head_{sex}.glb")
    body = ea.load_rig(NATIVE / "races" / f"luminous_{sex}.glb", ("body",))
    surfaces = {head["materials"][p["material"]]["name"]: p for p in head["meshes"][0]["primitives"]}

    def positions(name):
        return (
            ea.accessor_array(head, blob, surfaces[name]["attributes"]["POSITION"])
            - body.rest["Head"][:3, 3]
        )

    eyes = positions("rl_eye")
    skin = np.vstack([positions("rl_skin"), body.positions - body.rest["Head"][:3, 3]])
    skin = skin[(skin[:, 1] > 0.0) & (skin[:, 1] < 0.12) & (abs(skin[:, 0]) < 0.13)]
    nose = skin[np.argmax(skin[:, 2])]
    for item in (113, 127, 131, 134, 137, 141, 142, 143, 144, 148):
        points, faces = headpiece(sex, item)
        for sign in (-1, 1):
            eye = eyes[eyes[:, 0] * sign > 0]
            x, y, z = (eye.max(axis=0) + eye.min(axis=0)) * 0.5
            for offset in (-0.003, 0, 0.003):
                assert not np.any(depths(points, faces, x, y + offset) > z), (item, sex, sign)
            ear = skin[np.argmax(sign * skin[:, 0])]
            shell = depths(points[:, [2, 1, 0]], faces, ear[2], ear[1]) * sign
            assert len(shell) > 0 and shell.max() > sign * ear[0] + 0.002, (item, sex, sign)
        if item in (141, 142, 143, 148):
            guard = depths(points, faces, *nose[:2])
            assert guard.max() > nose[2] + 0.005, (item, sex)
        if item == 144:
            # Unreferenced collar vertices leave only rivets around the neck.
            assert len(np.unique(faces)) == len(points)


@pytest.mark.parametrize("sex", ["male", "female"])
def test_leather_helm_guard_clears_both_eyes_and_extreme_noses(sex):
    points, faces = headpiece(sex, 134)
    eye = 0.075 if sex == "male" else 0.067
    for y in eye + np.array([-0.004, 0.0, 0.004]):
        assert (depths(points, faces, 0, y) > 0.080).sum() >= 2
        for x in (-0.011, 0.011):
            assert not np.any(depths(points, faces, x, y) > 0.05)

    # Bound the protruding part of the nasal in front of the brow.
    metal = points[faces]
    front = (abs(metal[:, :, 0]) < 0.020) & (metal[:, :, 2] > 0.08)
    guard = metal[front.all(axis=1) & (metal[:, :, 1].min(axis=1) < 0.112)]
    assert len(guard) and 0.052 < guard[:, :, 1].min() < eye - 0.007
    body = ea.load_rig(NATIVE / "races" / f"luminous_{sex}.glb", ("body",))
    origin = body.rest["Head"][:3, 3]
    doc, binary = ea.read_glb(NATIVE / "rl_heads" / f"rl_head_{sex}.glb")
    part = doc["meshes"][0]["primitives"][0]
    attrs, indices = surface(doc, binary, part)
    # Overestimate nose depth and height using every positive morph delta.
    high = attrs["POSITION"] - origin
    for target in part["targets"]:
        high += morph(doc, binary, target["POSITION"]).clip(min=0)
    axes = np.array([[0, t, 1] for t in (0, 0.15, 0.3, 0.51, 0.73, 1, 1.25, 1.7, 2.2, 3, 5, 12)])
    axes /= np.linalg.norm(axes, axis=1)[:, None]
    near = (guard @ axes.T).min(axis=1)
    for v, f in [(high, indices), (body.positions - origin, body.faces)]:
        far = (v @ axes.T)[f].max(axis=1)
        assert all((tri - far).max(axis=1).min() > 0.003 for tri in near)


@pytest.mark.parametrize("sex", ["male", "female"])
def test_hands_have_separate_fingertips_and_one_open_wrist(sex):
    stock, old = ea.read_glb(NATIVE / "races" / f"luminous_{sex}.glb")
    doc, blob = ea.read_glb(NATIVE / "races" / f"luminous_{sex}_shirt.glb")

    def skinned_mesh(d, data, name):
        node = next(n for n in d["nodes"] if n.get("name") == name)
        assert node["skin"] == 0
        (part,) = d["meshes"][node["mesh"]]["primitives"]
        return surface(d, data, part)

    original, reference = skinned_mesh(stock, old, "body")
    a, f = skinned_mesh(doc, blob, "fitted_skin")
    # The production portrait removes named faces by their original slot.
    # Verify *every* non-hand corner, including the entire neck seam.
    untouched = (np.abs(original["POSITION"][reference, 0]) <= 0.63).all(axis=1)
    p = a["POSITION"]
    assert (np.abs(p[f, 0]) <= 0.63).all(axis=1).sum() == untouched.sum()
    assert original.keys() == a.keys()
    for name in a:
        np.testing.assert_array_equal(
            a[name][f[: len(reference)][untouched]], original[name][reference[untouched]]
        )
    bones = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]
    for sign, side in [(1, "l"), (-1, "r")]:
        wrist = p[:, 0] * sign > 0.63
        assert wrist.sum() > 1300
        assert np.all(wrist[f].all(axis=1) == wrist[f].any(axis=1))
        faces = f[wrist[f[:, 0]]]
        edges = faces[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
        assert len(np.unique(edges, axis=0)) == len(edges)
        shared, counts = np.unique(np.sort(edges, axis=1), axis=0, return_counts=True)
        assert counts.max() == 2
        rim = shared[counts == 1]
        assert len(rim) == 36 and len(np.unique(rim)) == 36
        assert np.allclose(p[rim, 0] * sign, 0.642, atol=0.002)
        assert len(faces) - len(shared) + wrist.sum() == 1
        v0, v1, v2 = p[faces].transpose(1, 0, 2)
        area = np.cross(v1 - v0, v2 - v0)
        assert np.min(np.linalg.norm(area, axis=1)) > 1e-8
        assert np.einsum("ij,ij->", area, v0 - p[rim].mean(axis=(0, 1))) > 0
        weights = a["WEIGHTS_0"][wrist]
        assert weights.min() >= 0
        np.testing.assert_allclose(weights.sum(axis=1), 1, atol=1e-6)
        joints = a["JOINTS_0"][wrist]
        uv = a["TEXCOORD_0"][wrist]
        tip = (uv[:, 1] - (0.7197 if sex == "male" else 0.5469)) * 25 + 0.5 < 0.045
        assert tip.sum() == 65
        for digit in ("index", "middle", "ring", "pinky", "thumb"):
            for joint in (1, 2, 3):
                j = bones.index(f"{digit}_0{joint}_{side}")
                assert np.count_nonzero(weights[joints == j] > 0.45) >= 12
            # The fleshy side of the pad blends back toward the middle joint.
            assert np.sum(weights[tip][joints[tip] == j] > 0.85) == 13


@pytest.mark.parametrize("sex", ["male", "female"])
def test_shirt_binding_and_motion_seams(sex):
    doc, b = ea.read_glb(NATIVE / "races" / f"luminous_{sex}_shirt.glb")
    body, src = ea.read_glb(NATIVE / "races" / f"luminous_{sex}.glb")

    def bones(d):
        return [d["nodes"][i]["name"] for i in d["skins"][0]["joints"]]

    assert len(bones(doc)) == 77 and bones(doc) == bones(body)
    np.testing.assert_array_equal(
        ea.accessor_array(doc, b, doc["skins"][0]["inverseBindMatrices"]),
        ea.accessor_array(body, src, body["skins"][0]["inverseBindMatrices"]),
    )
    meshes = {m["name"]: m for m in doc["meshes"]}
    meshes.pop("fitted_skin")
    assert set(meshes) == {
        f"wardrobe_{name}" for name in ("shirt", "pants", "boots", "belt", "tuck", "long_tuck", "shoes")
    }
    positions, weights = [], []
    waist = {}
    for name, mesh in meshes.items():
        for part in mesh["primitives"]:
            a, f = surface(doc, b, part)
            assert "TEXCOORD_1" in a and np.all((a["TEXCOORD_0"] >= 0) & (a["TEXCOORD_0"] <= 1))
            v = a["POSITION"]
            assert len(np.unique(f)) == len(v)
            np.testing.assert_allclose(a["WEIGHTS_0"].sum(axis=1), 1, atol=1e-6)
            influences = np.zeros((len(v), 77))
            np.add.at(influences, (np.arange(len(v))[:, None], a["JOINTS_0"]), a["WEIGHTS_0"])
            positions.append(v)
            weights.append(influences)
            y = v[:, 1]
            if name in ("wardrobe_shirt", "wardrobe_pants", "wardrobe_belt"):
                waist.setdefault(name, set()).update(map(tuple, v[(y > 1.04) & (y < 1.13)]))
            if name == "wardrobe_shirt" and len(v) > 1000:
                # The embroidered cuffs end before the first thumb joint.
                reach = 0.7175 if sex == "male" else 0.7275
                for sign, side in [(-1, "r"), (1, "l")]:
                    x = sign * v[:, 0]
                    assert x.max() == pytest.approx(reach, abs=1e-5)
                    cuff = x > reach - 0.035
                    assert cuff.sum() >= 160
                    wrist = influences[cuff, bones(doc).index("hand_" + side)]
                    arm = influences[cuff, bones(doc).index("lowerarm_" + side)]
                    np.testing.assert_allclose(wrist + arm, 1, atol=1e-6)
                    # The turned edge follows the hand only at the opening.
                    assert wrist.min() < 0.03
                    assert np.diff(wrist[np.argsort(x[cuff])]).min() >= -1e-6
                    tip = 0.09 if sex == "male" else 0.191
                    assert wrist.max() == pytest.approx(tip, abs=0.001)
            if name == "wardrobe_tuck":
                assert 0.94 < y.min() < 0.96
            if name == "wardrobe_long_tuck":
                assert 0.86 < y.min() < 0.88
                assert 1.07 < y.max() < 1.11
            if name == "wardrobe_boots":
                assert y.max() == pytest.approx(0.365 if sex == "male" else 0.384)
            if name == "wardrobe_shoes":
                assert y.max() == pytest.approx(0.219)
            if name == "wardrobe_pants":
                assert mesh["extras"]["targetNames"] == ["Close_Cuff", "High_Greaves"]
                assert len(part["targets"]) == 2 and mesh["weights"] == [0, 0]
                for target in part["targets"]:
                    delta = ea.accessor_array(doc, b, target["POSITION"])
                    assert np.all(delta[y > 0.46] == 0.0) and np.linalg.norm(delta, axis=1).max() < 0.035
                    n = a["NORMAL"] + ea.accessor_array(doc, b, target["NORMAL"])
                    np.testing.assert_allclose(np.linalg.norm(n, axis=1), 1, atol=2e-5)
                    _check_calves(v + delta, f)
                _check_calves(v, f)
    # Both sides of every seam, across garment slots as well as UV charts,
    # must deform identically even if influences are packed in a different order.
    _, first, inverse = np.unique(np.vstack(positions), axis=0, return_index=True, return_inverse=True)
    influences = np.vstack(weights)
    np.testing.assert_allclose(influences, influences[first[inverse.ravel()]], atol=1e-5)
    # Both edges of the 54 mm strap meet the surrounding cloth, including
    # at the back where the waistband rises. Check all the way around.
    middle, rise = (1.08, 0.017) if sex == "male" else (1.073, 0.009)
    for piece, offset in [("wardrobe_shirt", 0.027), ("wardrobe_pants", -0.027)]:
        x, y, z = np.array(list(waist["wardrobe_belt"] & waist[piece])).T
        phi = np.arctan2(0.78 * x, z + 0.012)
        assert np.diff(np.r_[np.sort(phi), phi.min() + 2 * np.pi]).max() < 0.35
        np.testing.assert_allclose(y, middle + rise * (0.5 - 0.5 * np.cos(phi)) + offset, atol=0.0003)


def _check_calves(v, f):
    # A boot-only swap once left empty space from the knees to the shoes.
    # Each calf must be a continuous cylinder with no open edges above the ankle.
    points, inv = np.unique(v, axis=0, return_inverse=True)
    edges = inv[f][:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    edges, counts = np.unique(np.sort(edges, axis=1), axis=0, return_counts=True)
    mid_y = points[edges][:, :, 1].mean(1)
    assert np.all(counts[(mid_y > 0.095) & (mid_y < 0.4191)] == 2)
    for sign in [-1, 1]:
        assert points[points[:, 0] * sign > 0, 1].min() == pytest.approx(0.094)


@pytest.mark.parametrize("sex", ["male", "female"])
def test_legguard_clasps_and_backing(sex):
    # The original shell order is part of the UV repair. Restored triangles
    # are appended to it, in item order from Phoenix through Lion.
    if sex == "male":
        shells = [1023, 1039, 1021, 968, 964, 1088, 1096, 975]
        clasps = [6, 6, 10, 8, 6, 3, 13, 15]
    else:
        shells = [1022, 1042, 1026, 968, 969, 1090, 1097, 975]
        clasps = [6, 5, 6, 8, 4, 1, 12, 15]
    for item, (size, added) in enumerate(zip(shells, clasps), start=195):
        variant = ITEMS[f"4:{item}"]["variants"][f"canonical_human_{sex}"]
        doc, blob = ea.read_glb(CLIENT / variant["scene"].removeprefix("res://"))
        bones = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]
        assert len(bones) == 77
        assert [m["name"] for m in doc["meshes"][1:]] == [
            "ReconstructedInseams",
            "GeneratedLegBacking",
            "GeneratedLegBackingWithBoots",
        ]
        for i, mesh in enumerate(doc["meshes"]):
            part = mesh["primitives"][0]
            a = {k: ea.accessor_array(doc, blob, index) for k, index in part["attributes"].items()}
            faces = ea.accessor_array(doc, blob, part["indices"]).reshape(-1, 3)
            assert len(np.unique(np.sort(faces, axis=1), axis=0)) == len(faces)
            used = np.unique(faces)
            assert used.max() < len(a["POSITION"]) and all(np.isfinite(v).all() for v in a.values())
            np.testing.assert_allclose(np.linalg.norm(a["NORMAL"][used], axis=1), 1, atol=2e-5)
            assert a["JOINTS_0"].max() < len(bones) and a["WEIGHTS_0"].min() >= 0
            np.testing.assert_allclose(a["WEIGHTS_0"].sum(axis=1), 1, atol=1e-6)
            if i:
                continue
            restored = faces[size:]
            fastening = sex == "male" and item == 198
            assert len(restored) == added + (2 if fastening else 0)
            points = a["POSITION"][restored]
            assert points[:, :, 1].min() > 0.770
            assert np.linalg.norm(points - np.roll(points, 1, axis=1), axis=2).max() < 0.125
            uv = a["TEXCOORD_0"][restored]
            assert uv.min() >= 0 and uv.max() <= 1
            assert np.abs(np.linalg.det(np.diff(uv, axis=1))).min() > 1e-8
            rigid = np.unique(restored[:added])
            assert np.all(a["JOINTS_0"][rigid, 0] == bones.index("pelvis"))
            assert np.all(a["WEIGHTS_0"][rigid, 0] == 1)
            if fastening:
                # The strap on one side can flex, but it must not span both legs.
                strap = np.unique(restored[added:])
                assert len(strap) == 4 and np.ptp(a["POSITION"][strap, 0]) < 0.125
                assert np.all(a["JOINTS_0"][strap, 0] == bones.index("pelvis"))
                assert np.all(a["WEIGHTS_0"][strap, 0] > 0.60)


def lower_garment(sex, key):
    config = ITEMS[key]["variants"][f"canonical_human_{sex}"]
    path = CLIENT / config["scene"].removeprefix("res://")
    doc, blob = ea.read_glb(path)
    names = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]
    assert len(names) == 77 and len(doc["skins"]) == 1
    pieces = []
    for mesh in doc["meshes"]:
        attrs, f = surface(doc, blob, mesh["primitives"][0])
        assert np.diff(np.sort(f, axis=1), axis=1).min() > 0
        assert attrs["JOINTS_0"].max() < len(names)
        np.testing.assert_allclose(attrs["WEIGHTS_0"].sum(1), 1, atol=1e-6)
        pieces.append((attrs, f))
    a, f = pieces[0]
    assert len(np.unique(f)) == len(a["POSITION"])
    a0, b, c = a["POSITION"][f].transpose(1, 0, 2)
    assert np.linalg.norm(np.cross(b - a0, c - a0), axis=1).min() > 1e-10
    return names, pieces, path.parent / doc["images"][0]["uri"]


@pytest.mark.parametrize("sex", ["male", "female"])
def test_sabatons_contact_and_rolled_opening(sex):
    for number in range(107, 115):
        names, pieces, _ = lower_garment(sex, f"6:{number}")
        assert len(pieces) == 3
        for i, (a, faces) in enumerate(pieces):
            p, w = a["POSITION"], a["WEIGHTS_0"]
            joints = np.asarray(names)[a["JOINTS_0"]]
            assert not np.any(w[joints == "root"])
            left = np.sum(w * np.char.endswith(joints, "_l"), axis=1)
            # A shared corner on opposite sides stretches through the opening.
            assert np.ptp(left[faces], axis=1).max() < 1e-6
            if i:
                continue
            for side, select in (("l", left > 0.99), ("r", left < 0.01)):
                rim = select & (p[:, 1] > 0.303)
                heel = select & (p[:, 1] < 0.035) & (p[:, 2] < -0.046)
                assert rim.sum() > 340
                assert np.ptp(p[rim, 0]) > 0.139 and np.ptp(p[rim, 2]) > 0.175
                assert np.allclose((w[rim] * (joints[rim] == "calf_" + side)).sum(1), 1)
                assert -0.008 < p[heel, 1].min() < 0.001
                assert np.allclose((w[heel] * (joints[heel] == "foot_" + side)).sum(1), 1)
                assert np.max(w * (joints == "ball_" + side)) > 0.95


@pytest.mark.parametrize("sex", ["male", "female"])
def test_lower_garment_seams_and_materials(sex):
    from PIL import Image
    from fit_human_lower_gear import islands, sample_atlas

    for key in ("4:191", "4:237", "6:225", "6:243"):
        names, pieces, atlas = lower_garment(sex, key)
        a, faces = pieces[0]
        p = a["POSITION"]
        x, y, z = p[faces].mean(1).T
        if key == "6:243":
            # The embossed arch must be in front of its backing, on the left shin.
            (arch,) = [f for f in islands(p, faces) if len(f) == 128]
            (plate,) = [f for f in islands(p, faces) if len(f) == 236]
            assert x[arch].min() > 0.0 and z[arch].mean() - z[plate].mean() > 0.057
            continue
        if key == "4:237":
            # Count physical edges across the UV seams in the leather.
            _, weld = np.unique(p.round(5), axis=0, return_inverse=True)
            pairs = weld.ravel()[faces][:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
            _, n = np.unique(np.sort(pairs, axis=1), axis=0, return_counts=True)
            assert np.count_nonzero(n == 1) < 155
            patch = ((y < 0.90) & (z < 0.077)) | ((z < -0.070) & (y < 0.974))
            limit = 320
        elif key == "4:191":
            # Each pleat hangs from the pelvis and follows just one thigh.
            flaps = [
                np.unique(faces[f]) for f in islands(p, faces) if len(f) == 160 and z[f].mean() > 0.06
            ]
            assert len(flaps) == 2
            sides = set()
            for v in flaps:
                bound = np.asarray(names)[a["JOINTS_0"][v]][a["WEIGHTS_0"][v] > 0]
                assert "pelvis" in bound and len(np.unique(bound)) == 2
                sides.update(bound)
            assert sides == {"pelvis", "thigh_l", "thigh_r"}
            # A recessed red fold shields the plain seam under the split.
            (insert,) = [f for f in islands(p, faces) if len(f) == 96 and z[f].max() < -0.06]
            v = np.unique(faces[insert])
            assert np.ptp(p[v, 1]) > 0.21 and p[v, 0].min() < -0.05 and p[v, 0].max() > 0.05
            bound = np.asarray(names)[a["JOINTS_0"][v]][a["WEIGHTS_0"][v] > 0]
            assert set(bound) == sides
            patch = (y > 0.72) & (y < 1.03) & (z < -0.095) & (abs(x) < 0.117)
            limit = 70
        else:
            patch = (y > 0.058) | (z > 0.018)
            limit = 70
        with Image.open(atlas) as texture:
            rgb = sample_atlas(np.asarray(texture), a["TEXCOORD_0"], faces[patch])
        assert np.count_nonzero(rgb.max(2) < 39) < limit, key


@pytest.mark.parametrize("sex", ["male", "female"])
def test_torso_skins_and_seams(sex):
    body, source = ea.read_glb(NATIVE / "races" / f"luminous_{sex}.glb")
    body_skin = body["skins"][0]
    bones = [body["nodes"][i]["name"] for i in body_skin["joints"]]
    binds = ea.accessor_array(body, source, body_skin["inverseBindMatrices"])
    reference = CLIENT.parent / "eloria-assets/tools/human_torso_idle.json"
    idle = json.loads(reference.read_text(encoding="utf-8"))[sex[0]]
    pose = np.stack([np.asarray(idle.get(name, np.eye(4)[:3])).reshape(3, 4) for name in bones])
    # Shell triangle counts after reopening the Sashed top and restoring
    # original panels on the Riveted, Laced and Tattered pieces.
    repaired = {226: (1391, 1388), 230: (1341, 1341), 237: (1520, 1521), 238: (1527, 1528)}
    for item in range(184, 248):
        variant = ITEMS[f"5:{item}"]["variants"][f"canonical_human_{sex}"]
        doc, blob = ea.read_glb(CLIENT / variant["scene"].removeprefix("res://"))
        skin = doc["skins"][0]
        assert [doc["nodes"][i]["name"] for i in skin["joints"]] == bones
        np.testing.assert_allclose(ea.accessor_array(doc, blob, skin["inverseBindMatrices"]), binds,
                                   atol=1e-6)
        names = ["GeneratedArmorBacking"]
        if item in (210, 211, 232, 234, 238, 242):
            names.append("EquipmentForearmSkin")
        assert [m["name"] for m in doc["meshes"][1:]] == names
        for index, mesh in enumerate(doc["meshes"]):
            part, = mesh["primitives"]
            a = {k: ea.accessor_array(doc, blob, i) for k, i in part["attributes"].items()}
            f = ea.accessor_array(doc, blob, part["indices"]).reshape(-1, 3)
            p, w, j = a["POSITION"], a["WEIGHTS_0"], a["JOINTS_0"]
            used = np.unique(f)
            assert f.max() < len(p) and j.max() < len(bones) and w.min() >= 0
            assert all(len(arr) == len(p) and np.isfinite(arr).all() for arr in a.values())
            np.testing.assert_allclose(np.linalg.norm(a["NORMAL"][used], axis=1), 1, atol=2e-5)
            np.testing.assert_allclose(w.sum(axis=1), 1, atol=1e-6)
            uv = a["TEXCOORD_0"][used]
            assert uv.min() >= 0 and uv.max() <= 1
            vertices = np.c_[p, np.ones(len(p))]
            posed = np.einsum("vbij,vb,vj->vi", pose[j], w, vertices)
            if not index:
                # Split corners can have different UVs and normals, but their
                # positions must agree when the arms lower from bind to idle.
                _, first, ids = np.unique(p, axis=0, return_index=True, return_inverse=True)
                np.testing.assert_allclose(posed, posed[first[ids.ravel()]], atol=1e-6)
                if item in repaired:
                    assert len(f) == repaired[item][int(sex == "female")]
                continue
            assert len(used) == len(p), (sex, item, "unused backing vertices")
            # A misbound wrist or elbow tears a lining triangle into a spike.
            a0, a1 = f[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2).T
            rest = np.linalg.norm(p[a0] - p[a1], axis=1)
            length = np.linalg.norm(posed[a0] - posed[a1], axis=1)
            assert np.max(length / np.maximum(rest, 0.006)) < 1.8, (sex, item, mesh["name"])


@pytest.mark.parametrize("sex", ["male", "female"])
def test_rolled_sleeves_follow_the_wrist(sex):
    doc, data = ea.read_glb(NATIVE / "races" / f"luminous_{sex}_shirt.glb")
    skin = next(m for m in doc["meshes"] if m["name"] == "fitted_skin")
    hand, _ = surface(doc, data, skin["primitives"][0])
    lookup = {tuple(p): i for i, p in enumerate(hand["POSITION"])}
    for item in (210, 211, 232, 234, 238, 242):
        variant = ITEMS[f"5:{item}"]["variants"][f"canonical_human_{sex}"]
        d, blob = ea.read_glb(CLIENT / variant["scene"].removeprefix("res://"))
        mesh = next(m for m in d["meshes"] if m["name"] == "EquipmentForearmSkin")
        arm, f = surface(d, blob, mesh["primitives"][0])
        edges = f[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
        wrist = edges[np.abs(arm["POSITION"][edges, 0]).min(axis=1) > 0.59]
        boundary, count = np.unique(np.sort(wrist, axis=1), axis=0, return_counts=True)
        assert count.max() == 2 and len(np.unique(wrist, axis=0)) == len(wrist)
        seam = boundary[(count == 1) & (np.abs(arm["POSITION"][boundary, 0]).min(axis=1) > 0.65)]
        ids, degree = np.unique(seam, return_counts=True)
        assert len(ids) == 72 and np.all(degree == 2)
        assert (arm["POSITION"][ids, 0] > 0.70).sum() == 36
        # Identical positions, normals, UVs, and joint weights on both
        # sides of the seam keep it closed through any bend or skin dye.
        match = [lookup[tuple(p)] for p in arm["POSITION"][ids]]
        for key in arm:
            np.testing.assert_array_equal(arm[key][ids], hand[key][match], err_msg=f"{item} {key}")


def check_handle(points, faces, visual):
    edges = faces[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    first, second = points[edges].transpose(1, 0, 2)
    for y in np.arange(-35, 47, 8) / 1000:
        crosses = (first[:, 1] < y) != (second[:, 1] < y)
        a, b = first[crosses], second[crosses]
        t = (y - a[:, 1]) / (b[:, 1] - a[:, 1])
        section = (a + (b - a) * t[:, None])[:, [0, 2]]
        grip = section[np.linalg.norm(section, axis=1) < 0.021]
        assert len(grip) and np.ptp(grip, axis=0).max() > 0.016, (visual, y)
        assert (grip.min(0) < 0).all() and (grip.max(0) > 0).all(), (visual, y)


def test_every_rigid_weapon_has_a_handle_through_the_palm():
    from fit_weapon_grips import FITS

    assert set(FITS) == set(range(114, 194)) - {164, 165, 170, 183, 188}
    paired = 0
    # The imported pickaxe comes pre-fitted, outside the older fit table.
    for visual in [*FITS, 194]:
        model = ITEMS[f"0:{visual}"]
        other = ITEMS.get(f"1:{visual + 46}")
        if other:
            assert other["scene"] == model["scene"]
            paired += 1
        doc, binary = ea.read_glb(CLIENT / model["scene"].removeprefix("res://"))
        assert len(doc["meshes"]) == len(doc["images"]) == 1
        attrs, faces = surface(doc, binary, doc["meshes"][0]["primitives"][0])
        points = attrs["POSITION"].astype(float)
        a, b, c = points[faces].transpose(1, 0, 2)
        assert np.linalg.norm(np.cross(b - a, c - a), axis=1).min() > 0
        # The staff socket slides 10 cm along the haft. Sample the whole
        # span of the four fingers, including shafts with long triangles.
        points[:, 1] += model["socket"]["offset"][2]
        check_handle(points, faces, visual)
    assert paired == 33


@pytest.mark.parametrize("visual", [139, 166, 167])
def test_crossbow_shot_carries_string_and_releases_one_bolt(visual):
    from fit_weapon_grips import CROSSBOWS, GRIP_MM, area, connected_parts, rail_frame

    model = ITEMS[f"0:{visual}"]
    doc, data = ea.read_glb(CLIENT / model["scene"].removeprefix("res://"))
    mesh, = doc["meshes"]
    part, = mesh["primitives"]
    assert mesh["extras"]["targetNames"] == ["Empty", "Fired"]
    assert mesh["weights"] == [0, 0]
    attr, faces = surface(doc, data, part)
    p = attr["POSITION"].astype(float)
    islands = connected_parts(p, faces)
    angles, _, _, _, throw, arms, string, ties, bolt = CROSSBOWS[visual]
    basis = rail_frame(angles)
    rail = p @ basis.T * GRIP_MM
    nocked = np.isin(islands, bolt)
    assert rail[nocked, 2].max() > 580.0
    original = area(p, faces)
    poses = []
    for target in part["targets"]:
        moved = p + morph(doc, data, target["POSITION"])
        normal = attr["NORMAL"] + morph(doc, data, target["NORMAL"])
        np.testing.assert_allclose(np.linalg.norm(normal, axis=1), 1, atol=2e-5)
        poses.append(moved)
        # Even a partial reload must not invert the point or any string.
        for t in [.25, .5, .75, 1.0]:
            sample = p + t * (moved - p)
            assert np.all((original * area(sample, faces)).sum(1) > 0)
        assert (moved[nocked] @ basis[2] * GRIP_MM).max() < 530
    empty, fired = poses
    np.testing.assert_array_equal(empty[~nocked], p[~nocked])
    np.testing.assert_array_equal(fired[nocked], empty[nocked])
    dr = (fired - empty) @ basis.T * GRIP_MM
    # Both hands must stay put as the limbs spring forward.
    np.testing.assert_array_equal(dr[rail[:, 2] < 165], 0)
    np.testing.assert_allclose(dr[np.isin(islands, ties), 2], throw, atol=.001)
    for island in arms + string:
        assert dr[islands == island, 2].max() > 20
    for island in string:
        assert abs(dr[islands == island, 2].max() - throw) < 3.0


def test_quiver_arrow_keeps_the_imported_islands_and_flight_origin(tmp_path):
    import fit_quiver_arrow

    source = NATIVE / "equipment" / "quiver_arrow.glb"
    rebuilt = tmp_path / source.name
    fit_quiver_arrow.fit(rebuilt)
    doc, blob = ea.read_glb(source)
    a, faces = surface(doc, blob, doc["meshes"][0]["primitives"][0])
    candidate, data = ea.read_glb(rebuilt)
    b, triangles = surface(candidate, data, candidate["meshes"][0]["primitives"][0])
    np.testing.assert_array_equal(triangles, faces)
    for key in ("POSITION", "NORMAL", "TEXCOORD_0"):
        np.testing.assert_allclose(a[key], b[key], atol=1e-5)
    # Vertex color retains the wood, feather and steel, without requiring
    # the quiver and spear textures on every client that draws a missile.
    assert not doc.get("images") and not doc.get("skins")
    assert a["COLOR_0"].min() >= 0 and a["COLOR_0"].max() <= 1
    shaft, feather, point = np.split(a["POSITION"], [127, 253])
    assert len(point) == 263
    assert np.all(faces[:94] < 127) and np.all((faces[94:181] >= 127) & (faces[94:181] < 253))
    assert len(faces) == 441 and np.all(faces[181:] >= 253)
    assert shaft[:, 2].max() == pytest.approx(0.0, abs=1e-6)
    # Room for the fingertips at the nock, transitioning to the wider
    # collar at 43 mm and the shaft where it meets the point.
    width = np.linalg.norm(shaft[:, :2], axis=1)
    assert 0.005 < width[shaft[:, 2] > -0.023].max() < 0.0067
    assert 0.008 < width[shaft[:, 2] < -0.040].max() < 0.009
    assert 0.005 < width[shaft[:, 2] < -0.740].max() < 0.006
    assert feather[:, 2].max() < -0.065 and np.ptp(feather[:, 1]) > 0.038
    assert 0.010 < point[:, 2].max() - shaft[:, 2].min() < 0.014
    assert point[:, 2].min() == pytest.approx(-0.84034, abs=1e-5)
    assert np.median(a["COLOR_0"][:127]) < np.median(a["COLOR_0"][127:253])


def test_catalog_covers_current_wardrobe_and_equipped_bows():
    catalog = json.loads((CLIENT / "data/actors/native_asset_catalog.json").read_text(encoding="utf-8"))
    validation = catalog["validation"]
    assert validation["files"] == len(validation["results"])
    for path in (NATIVE / "races").glob("luminous_*_shirt.glb"):
        doc, _ = ea.read_glb(path)
        row = validation["results"][path.relative_to(CLIENT.parent).as_posix()]
        assert row["meshes"] == len(doc["meshes"]) and row["skins"] == 1
    for item in (164, 165, 170, 183, 188):
        assert "idleSocket" not in ITEMS[f"0:{item}"]
        path = CLIENT / ITEMS[f"0:{item}"]["scene"].removeprefix("res://")
        row = catalog["equipment"][path.stem]
        assert row["part"] == 0 and row["visual"] == item
        assert row["path"] == path.relative_to(CLIENT.parent).as_posix()
        assert row["bytes"] == path.stat().st_size
        assert validation["results"][row["path"]]["meshes"] == (1 if item == 170 else 2)


@pytest.mark.parametrize(
    "name,grip,tips",
    [
        (
            "amberwood_longbow",
            -0.0203,
            [(0.58, 0.0973), (0.554359, 0.149454), (0.485215, 0.232248), (0.345791, 0.304351)],
        ),
        (
            "sunmane_recurve_bow",
            -0.0315,
            [(0.58, 0.0895), (0.551366, 0.140011), (0.476676, 0.219576), (0.318993, 0.285600)],
        ),
        (
            "amberwood_branch_bowblade",
            0.0,
            [(0.58, 0.108), (0.5564316, 0.1563422), (0.4894348, 0.2387869), (0.3563404, 0.3123741)],
        ),
        (
            "folding_crescent_bow",
            0.0,
            [(0.58, 0.124), (0.557451, 0.1598489), (0.4861596, 0.233695), (0.3362065, 0.2973847)],
        ),
        (
            "living_vine_bow",
            0.0,
            [(0.58, 0.121), (0.5566859, 0.1572094), (0.4840767, 0.2305164), (0.3289126, 0.2922799)],
        ),
    ],
)
def test_draw_keeps_a_rigid_grip_and_both_notches_inside_the_wood(name, grip, tips):
    doc, binary = ea.read_glb(NATIVE / "equipment" / (name + ".glb"))
    limbs, *rest = doc["meshes"]
    assert [mesh["name"] for mesh in rest] == ([] if name == "amberwood_branch_bowblade" else ["RestString"])
    assert limbs["extras"]["targetNames"] == ["Draw_1", "Draw_2", "Draw_3"]
    p = limbs["primitives"][0]
    a, faces = surface(doc, binary, p)
    v = a["POSITION"]
    center = np.abs(v[:, 1]) < 0.08
    # Check the bore even where long faces span most of the hand.
    check_handle(v - [grip, 0, 0], faces, name)
    assert center.sum() > (40 if name == "amberwood_branch_bowblade" else 100)
    handle = v[np.abs(v[:, 1]) < 0.045]
    radius = np.hypot(handle[:, 0] - grip, handle[:, 2])
    # The crescent grip has a carved channel down one face.
    assert len(handle) >= (20 if grip == 0 else 61)
    assert radius.min() > (0.006 if name == "folding_crescent_bow" else 0.009)
    assert radius.max() < (0.014 if grip > -0.03 else 0.016)
    poses = [v]
    for target in p["targets"]:
        pos = v + ea.accessor_array(doc, binary, target["POSITION"])
        np.testing.assert_array_equal(pos[center], v[center])
        normals = a["NORMAL"] + ea.accessor_array(doc, binary, target["NORMAL"])
        np.testing.assert_allclose(np.linalg.norm(normals, axis=1), 1, atol=2e-5)
        assert np.ptp(pos[:, 1]) < np.ptp(poses[-1][:, 1])
        poses.append(pos)
    for points, (y, back), depth in zip(poses, tips, [tips[0][1], 0.32, 0.55, 0.77]):
        assert abs(np.hypot(y, back - depth) - 0.58) < 1.0e-6
        for sign in (-1, 1):
            z = depths(points, faces, grip + back, sign * y)
            assert z.min() < 0 < z.max()
