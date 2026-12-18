"""Refit the 64 cloth and armor tops for both Human bodies.

Read the pre-fit equipment/variants tree, the three matching original garment
models and the shipped albedo atlases. Write only to a new staging directory.
The upper body uses 4 joint slots, even on UV seams and tiny ornaments.
Reassign weights in the fitted idle pose, then solve back to bind space.
All lengths are in meters. No Blender installation or network access needed.
"""

import argparse
import hashlib
import json
from pathlib import Path
import struct

import numpy as np
from PIL import Image
from scipy.ndimage import minimum_filter, uniform_filter
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

import equipment_authoring as ea
import fit_human_forearms as forearms

SOURCE = "3124a2bec34e432bfb7789f68bd55c0095144d31db6f3b55ac94f98de6eeb0a5"
ATLAS = "91345000cb24e8571e10c4bf3287477951fb69e0469d889a40cc2c8d00aa4985"
LACED = "Eight_Eloria_frontier_shirt_designs__r02_c02.glb"
BLUE = "Eight_Eloria_frontier_shirt_designs__r02_c03.glb"
RIVETED = "Eight_leather_ranger_torso_designs__r02_c03.glb"
DONORS = {
    RIVETED: "4b4a69f9097d3621936967d01f913762dbba7aeda75c6b451edca5c419271bb5",
    LACED: "111c27faba60efa86189c99de2cc1b7764907397519704acfb3a3a90e88e5c85",
    BLUE: "6d542933a72d716d5ce144f9342c7a028d222fa735779e57f512eccbb31f3447",
}
CLIENT = Path(__file__).resolve().parents[2] / "godot-client"
# Collar clearance in millimeters. Unlisted models retain their front opening.
CLEARANCE = {
    "m": {
        184: 14,
        188: 14,
        199: 14,
        200: 18,
        208: 25,
        209: 27,
        212: 28,
        213: 18,
        216: 14,
        221: 26,
        224: 32,
    },
    "f": {
        188: 14,
        201: 16,
        207: 18,
        220: 22,
        226: 20,
        205: 20,
        212: 25,
        217: 24,
        218: 14,
        230: 20,
        245: 20,
        247: 14,
    },
}


def names(doc):
    return [doc["nodes"][n]["name"] for n in doc["skins"][0]["joints"]]


def pose_matrices(doc, reference):
    # Mean of four evenly spaced samples of Idle_Subtle, with the frame
    # expressed relative to spine_03. Bind offsets are already applied.
    mats = np.broadcast_to(np.eye(4), (len(names(doc)), 4, 4)).copy()
    for i, name in enumerate(names(doc)):
        if name in reference:
            mats[i, :3] = np.asarray(reference[name]).reshape(3, 4)
    return mats


def donor_mesh(path):
    doc, raw = ea.read_glb(path)
    part = doc["meshes"][0]["primitives"][0]
    attr = part["attributes"]
    return (
        ea.accessor_array(doc, raw, attr["POSITION"]).astype(float),
        ea.accessor_array(doc, raw, attr["TEXCOORD_0"]),
        ea.accessor_array(doc, raw, part["indices"]).reshape(-1, 3),
    )


def missing_faces(f, donor):
    have = set(map(tuple, np.sort(f, axis=1)))
    return np.asarray([face for face in donor if tuple(sorted(face)) not in have], dtype=f.dtype)


def topology(v, f):
    # Weld only for adjacency and smoothing. UV and normal splits survive export.
    points, w = np.unique(v.round(5), axis=0, return_inverse=True)
    w = w.ravel()
    E = np.sort(w[f][:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2), axis=1)
    edges = np.unique(E, axis=0)
    graph = coo_matrix((np.ones(len(E)), E.T), shape=(len(points), len(points)))
    _, comp = connected_components(graph, directed=False)
    return w, comp[w], edges


def smooth(x, l, r):
    t = np.clip((x - l) / (r - l), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def blend(old, new, weight):
    return old + (new - old) * weight[:, None]


def reopen(p, r, female):
    x, y, z = r.T
    target = np.stack(
        [
            x * (0.75 if female else 0.8),
            1.27 + 0.51 * y - 0.010 * z,
            z * (0.750 if female else 0.775) - 0.015,
        ],
        axis=1,
    )
    # Keep the tie strands in front of their eyelets.
    weight = smooth(y, 0.301, 0.352) * smooth(abs(x), 0.245, 0.128) * smooth(z, -0.230, -0.127)
    weight = np.maximum(weight, smooth(y, 0.323, 0.371) * smooth(abs(x), 0.217, 0.126))
    # Same collar islands in both derived versions.
    return blend(p, target, weight), weight


def shell(p, dz, female):
    x, y, z = p.T
    amp = dz / 1000.0
    f = smooth(abs(x), 0.009, 0.034) * smooth(abs(x), 0.09, 0.055)
    f *= smooth(y, 1.40, 1.45) * smooth(y, 1.512, 1.475)
    f *= smooth(z, -0.04, 0) * smooth(z, 0.08, 0.018)
    if abs(dz) > 16:
        f = smooth(abs(x), 0.0, 0.025) * smooth(abs(x), 0.128, 0.067)
        f *= smooth(y, 1.373, 1.437) * smooth(y, 1.535, 1.475)
        f *= smooth(z, -0.075, -0.007) * smooth(z, 0.105, 0.046)
    bias = 0.30 if not female else 0.43
    change = np.column_stack([np.sign(x) * bias * f, 0.025 * f, f]) * amp
    return p + change


def normals(p, n, pts, f):
    change = np.linalg.norm(p - pts, axis=1) > 1.0e-7
    used = f[np.any(change[f], axis=1)]
    affected = np.unique(used)
    tri = p[f]
    adj = pts[f]
    before = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    after = np.cross(adj[:, 1] - adj[:, 0], adj[:, 2] - adj[:, 0])
    # Apply a local frame rotation to the authored split normals.
    accum = []
    for arr in (before, after):
        out = np.zeros_like(pts)
        for i in range(3):
            np.add.at(out, f[:, i], arr)
        unit = out / np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1.0e-20)
        accum.append(unit)
    a, b = accum
    u = np.cross(a, b)
    t = (a * b).sum(1)
    up = n + np.cross(u, n) + np.cross(u, np.cross(u, n)) / np.maximum(1.0e-7, 1.0 + t[:, None])
    up /= np.maximum(np.linalg.norm(up, axis=1, keepdims=True), 1.0e-12)
    n[affected] = up[affected]
    # Some reconnected triangles use UV corners that no longer had
    # incident faces. Give them an area-weighted normal in the new panel.
    active = np.unique(f)
    missing = active[np.linalg.norm(n[active], axis=1) < 1e-6]
    n[missing] = b[missing]
    assert np.allclose(np.linalg.norm(n[active], axis=1), 1.0, atol=0.001)
    return np.count_nonzero(change)


def seam_binds(attrs, q, factor):
    x, y, z = q.T
    j, w = attrs["JOINTS_0"], attrs["WEIGHTS_0"]
    bones = 77
    k = np.where(factor > 1.0e-5)[0]
    idx = np.arange(len(j))
    orig = np.zeros((len(j), bones))
    new = np.zeros_like(orig)
    np.add.at(orig, (idx[:, None], j), w)
    # Neck weight climbs smoothly from the opening to the nape.
    high = smooth(y, 1.39, 1.515)
    new[:, 5] = 0.58 * high
    new[:, 6] = 0.16 * smooth(y, 1.44, 1.525)
    new[:, 4] = 1 - new[:, 5] - new[:, 6]
    imp = blend(orig, new, factor)
    sel = np.argsort(-imp, axis=1, kind="stable")[:, :4]
    weights = np.take_along_axis(imp, sel, axis=1)
    j[k] = sel[k]
    w[k] = (weights / np.maximum(weights.sum(1)[:, None], 1.0e-10))[k]


def weight_bytes(values):
    # GLTF normalized unsigned bytes. Round with an exact per-row sum.
    assert values.min() > -1.0e-7 and abs(values.sum(1) - 1.0).max() < 0.004
    packed = np.rint(values * 255.0).astype(int)
    packed[np.arange(len(packed)), np.argmax(packed, axis=1)] += 255 - packed.sum(1)
    assert packed.min() >= 0 and packed.max() <= 255
    return packed.astype("u1")


def write_weights(d, b, mesh, w):
    a = d["accessors"][mesh["primitives"][0]["attributes"]["WEIGHTS_0"]]
    view = d["bufferViews"][a["bufferView"]]
    if a["componentType"] == 5126:
        return
    assert a["componentType"] == 5121 and a["normalized"] and not a.get("byteOffset")
    assert not view.get("byteStride") and view["byteLength"] == w.size
    val = weight_bytes(w)
    raw = np.frombuffer(b, "u1", w.size, view.get("byteOffset", 0)).reshape(-1, 4)
    raw[:] = val
    w[:] = val.astype(float) / 255.0


def check_written(fn, d, expected):
    doc, raw = ea.read_glb(fn)
    assert doc == d
    for k, mesh in enumerate(doc["meshes"]):
        part = mesh["primitives"][0]
        data = {
            key: ea.accessor_array(doc, raw, accessor)
            for key, accessor in part["attributes"].items()
        }
        v = data["POSITION"]
        W = data["WEIGHTS_0"]
        assert np.allclose(W[: len(expected[k])], expected[k], atol=2.0e-7)
        assert abs(W.sum(1) - 1.0).max() < 1.0e-5 and W.min() >= 0.0 and W.max() <= 1.0
        assert np.all(np.isfinite(v)) and np.all(np.isfinite(data["NORMAL"]))
        assert data["JOINTS_0"].max() < len(names(d))
        assert ea.accessor_array(doc, raw, part["indices"]).max() < len(v)
        for key, index in part["attributes"].items():
            a = doc["accessors"][index]
            view = doc["bufferViews"][a["bufferView"]]
            assert not view.get("byteStride") and not a.get("byteOffset")
            assert a["count"] == len(v)
            assert (
                view["byteLength"]
                == len(v) * data[key].shape[1] * {5121: 1, 5123: 2, 5126: 4}[a["componentType"]]
            )


def make_dense(j, w, count):
    raw = np.zeros((len(j), count))
    np.add.at(raw, (np.arange(len(j))[:, None], j), w)
    return raw


def sparse4(raw):
    sel = np.argsort(-raw, axis=1, kind="stable")[:, :4]
    weights = np.take_along_axis(raw, sel, axis=1)
    weights /= np.maximum(weights.sum(1, keepdims=True), 1.0e-12)
    return sel, weights


def lining(a, keys):
    v = a["POSITION"]
    j, w = a["JOINTS_0"], a["WEIGHTS_0"]
    x, y, z = v.T.astype(float)
    q = abs(x)
    # Lining follows the same continuous arm field as the original fitted shell.
    h = y
    rows = np.arange(len(q))
    is_left = x > 0
    profile = np.zeros((len(q), len(keys)))
    a = smooth(q, 0.120, 0.248) * smooth(h, 1.254, 1.398)
    elbow = smooth(q, 0.418, 0.526)
    hand = 0.50 * smooth(q, 0.69, 0.751)
    collar = 0.60 * smooth(q, 0.030, 0.182) * smooth(h, 1.25, 1.44)
    neck = 0.52 * smooth(h, 1.393, 1.525) * smooth(q, 0.148, 0.060)
    lower = smooth(h, 1.32, 1.139)
    profile[rows, np.where(is_left, keys.index("upperarm_l"), keys.index("upperarm_r"))] = a * (
        1.0 - elbow
    )
    profile[rows, np.where(is_left, keys.index("lowerarm_l"), keys.index("lowerarm_r"))] = (
        a * elbow * (1.0 - hand)
    )
    profile[rows, np.where(is_left, keys.index("hand_l"), keys.index("hand_r"))] = a * elbow * hand
    profile[rows, np.where(is_left, keys.index("clavicle_l"), keys.index("clavicle_r"))] = (
        collar * (1.0 - a)
    )
    profile[:, keys.index("neck_01")] = neck * (1.0 - a) * (1.0 - collar)
    top = (1.0 - a) * (1.0 - collar) * (1.0 - neck)
    profile[:, keys.index("spine_03")] = top * (1.0 - lower)
    belt = smooth(h, 0.919, 1.047)
    middle = smooth(h, 1.005, 1.15)
    profile[:, keys.index("spine_02")] = top * lower * middle
    profile[:, keys.index("spine_01")] = top * lower * (1.0 - middle) * belt
    profile[:, keys.index("pelvis")] = top * lower * (1.0 - middle) * (1.0 - belt)
    j[:], w[:] = sparse4(profile)


def tailor_cuff(a, f, bones, num):
    """Keep the sleeve opening above the thumb and behind the bent wrist.

    The silhouettes, trim, and flared hems are already in the model. Fit the
    last section along the bind forearm, measuring the radius on referenced
    corners only. The inside of the opening stays wide enough for the wrist.
    """
    v = a["POSITION"]
    p = v.astype(float)
    used = np.unique(f)
    x = np.abs(p[:, 0])
    end = x[used].max()
    if end < 0.64:
        return 0
    delta = p[:, 1:] - [1.439, -0.068]
    radius = np.linalg.norm(delta, axis=1)
    rim = used[x[used] > min(0.709, end - 0.061)]
    extent = np.percentile(radius[rim], 84)
    # Several loose cuff styles have deep inside folds or side flaps.
    # Give their hem the additional space needed behind the pommel.
    trim, shaping = 0.185, 0.516
    if num in (192, 193, 197, 217, 235, 237, 245):
        trim, shaping = 0.210, 0.591
    if num in (216, 239, 241):
        trim, shaping = 0.248, 0.705
    length = trim + 0.17 * max(0, end - 0.795) / 0.11
    length += 0.22 * np.maximum(radius - 0.086, 0)
    v[:, 0] -= np.sign(p[:, 0]) * length * np.maximum(x - 0.497, 0)
    taper = shaping * max(0, 1 - 0.039 / max(extent, 0.001))
    v[:, 1:] -= delta * (taper * np.clip((x - 0.49) / 0.255, 0, 1))[:, None]
    if num == 206:
        # The trailing corners of the mantled cuirass are much longer
        # than the cuff. Bring them back separately, preserving the fold.
        drape = smooth(radius, 0.055, 0.16) * smooth(x, 0.49, 0.65)
        v[:, 0] -= np.sign(p[:, 0]) * 0.092 * drape
        v[:, 1:] -= delta * (0.065 * drape)[:, None]

    # Hanging panels that brush the hip in idle still belong to the
    # sleeve when the arm lifts. Blend across the elbow, preserving all
    # seam duplicates and a little of the original wrist motion.
    mask = x > 0.493
    j, w = a["JOINTS_0"], a["WEIGHTS_0"]
    lower = np.where(p[mask, 0] > 0, bones.index("lowerarm_l"), bones.index("lowerarm_r"))
    weight = 0.94 * smooth(x[mask], 0.493, 0.655)
    dense = make_dense(j[mask], w[mask], len(bones)) * (1 - weight[:, None])
    dense[np.arange(mask.sum()), lower] += weight
    j[mask], w[mask] = sparse4(dense)
    return normals(p, a["NORMAL"], v.astype(float), f)


def tailor_lining(a):
    """Finish the lining inside the cuff, over the hidden end of the hand."""
    v = a["POSITION"]
    # The lining uses separate UVs on each triangle. Transform its
    # split normals with the same deformation as the shared positions.
    mask = np.abs(v[:, 0]) > 0.51
    p = v[mask].astype(float)
    x = np.abs(p[:, 0])
    delta = p[:, 1:] - [1.439, -0.068]
    scale = 1 - 0.327 * (x - 0.51) / 0.24
    n = a["NORMAL"][mask].astype(float)
    n[:, 1:] /= scale[:, None]
    slope = (-0.327 / 0.24) * np.sign(p[:, 0])
    n[:, 0] -= slope * (delta * n[:, 1:]).sum(1)
    n[:, 0] /= 0.721
    a["NORMAL"][mask] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    p[:, 0] -= 0.279 * np.sign(p[:, 0]) * (x - 0.51)
    p[:, 1:] -= delta * (1 - scale[:, None])
    v[mask] = p


def seat_crystals(idle, raw, vertices, faces, components):
    plate = faces[np.all(components[faces] == 12, axis=1)]
    tri = idle[plate]
    centers = tri.mean(1)
    valid = (centers[:, 2] < -0.085) & (centers[:, 1] > 1.095)
    plate = plate[valid]
    tri = tri[valid]
    # The small diamonds had separate skinning and no contact with the back plate.
    side = np.where(
        (vertices[:, 1] > 1.35) & (vertices[:, 2] < -0.235) & (abs(vertices[:, 0]) > 0.133)
    )[0]
    for k in np.unique(components[side]):
        pick = np.flatnonzero(components == k)
        if len(pick) not in (16, 17):
            continue
        old = idle[pick]
        p = old.mean(0)
        sign = np.sign(p[0])
        target = old - p
        target[:, :2] *= 0.85
        target[:, 0] += 0.088 * sign
        target[:, 1] += 1.354
        a, b, c = tri.transpose(1, 0, 2)
        M = np.stack([b[:, :2] - a[:, :2], c[:, :2] - a[:, :2]], axis=2)
        T = np.einsum("jab,ijb->ija", np.linalg.pinv(M), target[:, None, :2] - a[None, :, :2])
        coords = np.concatenate([1.0 - T.sum(2, keepdims=True), T], axis=2)
        Z = np.einsum("ijk,jk->ij", coords, tri[:, :, 2])
        closest = np.argmin(Z + np.maximum(-np.min(coords, axis=2), 0.0) * 9.0, axis=1)
        coeff = np.clip(coords[np.arange(len(target)), closest], 0, 1.0)
        coeff /= coeff.sum(1, keepdims=True)
        x, y, z = (old - p).T
        slope = np.linalg.lstsq(np.column_stack([x, y]), z, rcond=1.0e-8)[0]
        target[:, 2] = (
            Z[np.arange(len(target)), closest] + (z - x * slope[0] - y * slope[1]) * 0.81 - 0.002
        )
        raw[pick] = np.einsum("ik,ikj->ij", coeff, raw[plate[closest]])
        idle[pick] = target


def fixbind(a, d, s, mats, faces):
    v, n = a["POSITION"], a["NORMAL"]
    j, w = a["JOINTS_0"], a["WEIGHTS_0"]
    keys = names(d)
    side = lambda x: np.array(
        [nm.endswith("_" + x) and ("arm" in nm or "hand" in nm) for nm in keys]
    )[j.astype(int)]
    x, y, z = v.T.astype(float)
    arms = side("l") | side("r")
    right = side("r")
    belongs = right == (x[:, None] < 0)
    band = smooth(y, 0.975, 1.128)
    p0 = np.einsum("vs,vsij->vij", w, mats[j])[:, :3]
    idle = np.einsum("vij,vj->vi", p0, np.c_[v, np.ones(len(v))])
    center = (
        smooth(abs(idle[:, 0]), 0.210, 0.096)
        * smooth(abs(x), 0.324, 0.196)
        * smooth(idle[:, 1], 1.181, 1.32)
    )
    remove = np.maximum(smooth(abs(x), 0.193, 0.106), center) * band
    delta = w * arms * (remove[:, None] + (1.0 - remove[:, None]) * (~belongs) * band[:, None])
    lost = delta.sum(1)
    raw = make_dense(j, w - delta, len(keys))
    rows = np.arange(len(v))
    side0 = np.where(idle[:, 0] > 0, keys.index("clavicle_l"), keys.index("clavicle_r"))
    clav = 0.62 * smooth(abs(idle[:, 0]), 0.04, 0.17) * smooth(idle[:, 1], 1.23, 1.44)
    h = smooth(idle[:, 1], 1.412, 1.537) * smooth(abs(idle[:, 0]), 0.148, 0.050)
    raw[rows, side0] += lost * clav
    raw[:, keys.index("spine_03")] += lost * (1.0 - clav) * (1.0 - 0.5 * h)
    raw[:, keys.index("neck_01")] += lost * (1.0 - clav) * 0.5 * h
    # Smooth over the garment surface in its fitted pose, through UV cuts.
    idx, components, edges = topology(v, faces)
    weld = coo_matrix((np.ones(len(idx)), (idx, rows))).tocsr()
    weight = weld @ np.ones((len(idx), 1))
    X = (weld @ idle) / weight
    base = (weld @ raw) / weight
    a1, a2 = edges.T
    strength = 0.067**2 / np.maximum(0.009, np.linalg.norm(X[a1] - X[a2], axis=1)) ** 2
    lap = coo_matrix(
        (np.r_[strength, strength], (np.r_[a1, a2], np.r_[a2, a1])), shape=(len(X), len(X))
    ).tocsr()
    total = lap @ np.ones((len(X), 1))
    u = base.copy()
    for i in range(44):
        u = (base + lap @ u) / (1.0 + total)
    t = smooth(abs(x), 0.539, 0.327)
    k = np.where(t + lost > 1.0e-7)[0]
    if not len(k):
        return 0
    final = blend(raw, u[idx], t)
    if "Crystalward Plate" in d["meshes"][0]["name"]:
        seat_crystals(idle, final, v, faces, components)
    # Clear the back of the neck where sleeves meet the turned-up collar.
    xx, yy, zz = idle.T
    nape = (
        smooth(abs(xx), 0.142, 0.072)
        * smooth(zz, -0.04, -0.080)
        * smooth(yy, 1.341, 1.441)
        * smooth(yy, 1.591, 1.503)
    )
    nape *= smooth(zz, -0.172, -0.114)
    idle[:, 2] -= (0.016 if s == "f" else 0.008) * nape
    # Avoid switching abruptly between the adjacent head and neck when
    # four slots are needed by the spine, shoulder and raised arm.
    h = final[:, keys.index("Head")] * smooth(np.abs(xx), 0.025, 0.091) * smooth(yy, 1.62, 1.494)
    final[:, keys.index("neck_01")] += h
    final[:, keys.index("Head")] -= h
    for side in ["l", "r"]:
        inner = smooth(np.abs(x), 0.445, 0.299) * band
        amount = final[:, keys.index("lowerarm_" + side)] * inner
        final[:, keys.index("upperarm_" + side)] += amount
        final[:, keys.index("lowerarm_" + side)] -= amount
    # Let the seat and thigh share motion through a single spine influence.
    for joint in ("spine_03", "spine_01"):
        amount = final[:, keys.index(joint)] * smooth(yy, 1.158, 1.017)
        final[:, keys.index("spine_02")] += amount
        final[:, keys.index(joint)] -= amount
    # A four-slot yoke needs room for the upper arm at the edge.
    # Fold the mid-spine into the high spine well above the ribs.
    amount = final[:, keys.index("spine_02")] * smooth(yy, 1.205, 1.364)
    final[:, keys.index("spine_03")] += amount
    final[:, keys.index("spine_02")] -= amount
    name = d["meshes"][0]["name"]
    if s == "f" and name in (
        "Riveted Lamellar",
        "Ropecoil Jerkin",
        "Riveted Jerkin",
        "Red Sash Wrap",
        "Laced Field Tunic",
    ):
        fade = (
            smooth(abs(xx), 0.147, 0.088)
            * smooth(zz, -0.041, -0.078)
            * smooth(yy, 1.34, 1.445)
            * smooth(yy, 1.589, 1.529)
        )
        idle[:, 2] -= 0.024 * fade
        idle[:, 1] += 0.009 * fade
        idle[:, 0] += 0.008 * fade * np.sign(xx) * smooth(abs(xx), 0.020, 0.061)
    sel, weights = sparse4(final[k])
    j[k] = sel
    w[k] = weight_bytes(weights).astype(float) / 255.0
    p1 = np.einsum("vs,vsij->vij", w[k], mats[j[k]])[:, :3]
    v[k] = np.linalg.solve(p1[:, :, :3], (idle[k] - p1[:, :, 3])[..., None])[:, :, 0]
    N = np.linalg.solve(p1[:, :, :3], p0[k, :, :3] @ n[k, :, None])[:, :, 0]
    n[k] = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1.0e-12)


def bounds(d, mesh, attrs):
    v = attrs["POSITION"]
    pos = d["accessors"][mesh["primitives"][0]["attributes"]["POSITION"]]
    pos["min"] = v.min(0).astype(float).tolist()
    pos["max"] = v.max(0).astype(float).tolist()


def rejoin(v, a, raw, F):
    # Preserve UV splits. Collapse only the original matching points above the shoulders.
    wedges, _, _ = topology(raw, F)
    edge = np.unique(wedges[raw[:, 1] > 0.244])
    for node in edge:
        k = np.flatnonzero(wedges == node)
        if len(k) <= 1:
            continue
        if np.ptp(v[k], axis=0).max() > 0.063:
            continue
        v[k] = v[k].mean(0)
        jj = a["JOINTS_0"]
        ww = a["WEIGHTS_0"]
        raww = make_dense(jj[k], ww[k], 77).mean(0)
        order = np.argsort(-raww, kind="stable")[:4]
        jj[k] = order
        ww[k] = raww[order] / raww[order].sum()


def repair_uvs(doc, blob, path, faces):
    prim = doc["meshes"][0]["primitives"][0]
    attrs = prim["attributes"]
    u = ea.accessor_array(doc, blob, attrs["TEXCOORD_0"])
    image = np.asarray(Image.open(path.parent / doc["images"][0]["uri"]).convert("RGB"))
    assert image.shape == (1024, 1024, 3)
    a, b = np.tril_indices(17)
    prob = np.stack([b, a - b, 16 - a], axis=1).astype(float) / 16.0
    sample = np.einsum("sd,fdj->fsj", prob, u[faces])
    xy = (sample * 1024).clip(0, 1023).astype(int)
    pix = image[xy[:, :, 1], xy[:, :, 0], 0]
    dark = (pix < 36.0).mean(1)
    mid = ea.accessor_array(doc, blob, attrs["POSITION"])[faces].mean(1)
    damaged = (
        (dark > 0.004)
        & (pix.min(1) < 32.0)
        & ((mid[:, 2] < 0) | (abs(mid[:, 0]) > 0.067) | (mid[:, 1] < 1.144))
    )
    v = ea.accessor_array(doc, blob, attrs["POSITION"])
    valid = faces[damaged].astype(int)
    # Fold only voids in the atlas onto intact tan panels. Keep each UV island
    # independent of its neighbors and preserve the direction of the weave.
    center = u[valid].mean(1)
    UV = u[valid] - center[:, None, :]
    extent = np.ptp(UV, axis=1).max(1)
    UV *= np.minimum(1.0, 0.041 / np.maximum(extent, 1.0e-6))[:, None, None]
    red = image[:, :, 0].astype(float)
    sd = np.sqrt(
        np.clip(uniform_filter(red**2, size=53) - uniform_filter(red, size=53) ** 2, 0.0, 10000.0)
    )
    ok = (
        (minimum_filter(red, 55) > 66)
        & (abs(uniform_filter(red, size=55) - 102) < 15)
        & (sd > 4)
        & (sd < 12)
    )
    ok[:34] = False
    ok[-34:] = False
    ok[:, :34] = False
    ok[:, -34:] = False
    rows = np.column_stack(np.nonzero(ok)[::-1])
    assert len(rows) > 10
    means = uniform_filter(red, size=55)
    # Match the remaining yarn around each damaged panel. Restrict the
    # candidates to material with a clear margin on all sides.
    patch = means[rows[:, 1], rows[:, 0]]
    clean = pix[damaged]
    want = np.clip(np.percentile(clean, 69, axis=1), 94, 108)
    dest = []
    for j, color in enumerate(want):
        near = np.flatnonzero(abs(patch - color) < 2.0)
        if not len(near):
            near = np.argsort(abs(patch - color))[:16]
        dest.append(rows[near[j * 773 % len(near)]])
    dst = np.array(dest) / 1024
    UV += dst[:, None, :]
    new = faces.copy()
    new[damaged] = np.arange(len(v), len(v) + valid.size).reshape(-1, 3)
    updates = {}
    for key, accessor_id in attrs.items():
        raw = ea.accessor_array(doc, blob, accessor_id)
        updates[accessor_id] = np.concatenate(
            (
                raw,
                UV.reshape(-1, 2).astype(raw.dtype) if key == "TEXCOORD_0" else raw[valid.ravel()],
            )
        )
    updates[prim["indices"]] = new.ravel()
    return repack(doc, blob, updates)


def repack(doc, blob, updates):
    blocks = {}
    for k, a in updates.items():
        accessor = doc["accessors"][k]
        assert not accessor.get("byteOffset", 0)
        view = accessor["bufferView"]
        assert view not in blocks
        original = doc["bufferViews"][view]
        assert not original.get("byteStride", 0)
        if accessor.get("normalized"):
            assert accessor["componentType"] == 5121
            a = weight_bytes(a)
        blocks[view] = a.tobytes()
        accessor["count"] = int(len(a))
    out = bytearray()
    for i, row in enumerate(doc["bufferViews"]):
        start = row.get("byteOffset", 0)
        raw = blocks.get(i, blob[start : start + row["byteLength"]])
        out.extend(bytes(-len(out) % 4))
        row.update(byteOffset=len(out), byteLength=len(raw))
        out.extend(raw)
    doc["buffers"][0]["byteLength"] = len(out)
    out.extend(bytes(-len(out) % 4))
    return out


def split_sleeves(doc, blob, expected, sex):
    """Keep only the corners used by each half of a split sleeve.

    The original lining and exposed forearms each carry a complete copy of
    the torso. Group only byte-identical vertices, preserving UV and normal
    splits and material assignment. The exposed layer also needs a wrist
    seam. The backing keeps the original triangle order and mask indices.
    """
    updates = {}
    for index, mesh in enumerate(doc["meshes"][1:], start=1):
        part = mesh["primitives"][0]
        attrs = attributes(doc, blob, mesh)
        corners = ea.accessor_array(doc, blob, part["indices"]).ravel()
        used, remap = np.unique(corners, return_inverse=True)
        rows = np.hstack([np.ascontiguousarray(a[used]).view("u1") for a in attrs.values()])
        _, first, ids = np.unique(rows, axis=0, return_index=True, return_inverse=True)
        order = first.argsort()
        kept = used[first[order]]
        new = order.argsort()[ids.ravel()[remap.ravel()]].astype(corners.dtype)
        smaller = {key: a[kept] for key, a in attrs.items()}
        for key, values in smaller.items():
            assert np.array_equal(values[new], attrs[key][corners])
        if mesh["name"] == "EquipmentForearmSkin":
            # The imported triangles have individual corners. Join them
            # before cutting through both layers of the forearm.
            fitted, faces = forearms.join(smaller, new.reshape(-1, 3), names(doc), sex)
            used, remap = np.unique(faces, return_inverse=True)
            smaller = {key: a[used] for key, a in fitted.items()}
            new = remap.ravel().astype(corners.dtype)
        for key, values in smaller.items():
            updates[part["attributes"][key]] = values
        updates[part["indices"]] = new
        expected[index] = smaller["WEIGHTS_0"].copy()
        bounds(doc, mesh, smaller)
    return repack(doc, blob, updates)


def build(path, dest, num, s, ref, reference):
    d, original = ea.read_glb(path)
    b = bytearray(original)
    mesh = d["meshes"][0]
    part = mesh["primitives"][0]
    attrs = attributes(d, b, mesh)
    v, n, u = attrs["POSITION"], attrs["NORMAL"], attrs["TEXCOORD_0"]
    old_faces = ea.accessor_array(d, b, part["indices"]).reshape(-1, 3)
    female = s == "f"
    p = v.astype(float)
    welded, components, _ = topology(v, old_faces)
    x, y, z = p.T
    f = old_faces
    if ref:
        raw, texture, original_faces = ref
        np.testing.assert_array_equal(u, texture)
        lost = missing_faces(f, original_faces)
        mid = raw[lost].mean(1)
    if num == 237:
        target, weight = reopen(p, raw, female)
        seam_binds(attrs, target, weight)
    else:
        target = shell(p, CLEARANCE[s].get(num, 0), female)
    # Local sculpt adjustments to the checked source meshes.
    if not female and num == 187:
        # Tuck the bottom of the inner band under the green stand collar.
        band = smooth(abs(x), 0.047, 0.007) * smooth(y, 1.437, 1.461) * smooth(y, 1.504, 1.481)
        band *= smooth(z, -0.015, 0.018) * smooth(z, 0.062, 0.036)
        target[:, 2] -= 0.023 * band
        target[:, 1] -= 0.017 * band
    if female and num == 206:
        # The red lining lies over the gold trim. Lower the lining and
        # keep its inner fold behind the rim, including the UV seam.
        inner = np.isin(welded, welded[[363, 364, 365, 366]])
        target[inner, 2] -= 0.013
        target[welded == welded[365], 1] -= 0.008
    if female and num == 205:
        pick = components == 34
        target[pick, 1] -= 0.05
        target[pick, 2] -= 0.015
    if female and num == 217:
        pick = np.isin(components, [4, 20]) & (y > 1.395) & (abs(x) < 0.071) & (z > -0.03)
        tip = smooth(abs(x[pick]), 0.071, 0.027)
        target[pick, 0] += np.sign(x[pick]) * tip * 0.056
        target[pick, 1] -= 0.029 * tip
        target[pick, 2] -= 0.024 * tip
    if not female and num == 209:
        f0 = (
            smooth(abs(x), 0.05, 0.002)
            * smooth(y, 1.382, 1.422)
            * smooth(y, 1.49, 1.45)
            * smooth(z, -0.024, 0.010)
            * smooth(z, 0.080, 0.043)
        )
        target[:, 2] += f0 * 0.042
        target[:, 1] += f0 * 0.001
    if num == 237:
        pick = components == 11
        target[pick, 1] -= 0.002 if female else 0.006
        target[pick, 2] += (0.030 if female else 0.037) - np.abs(x[pick]) * 0.20
        fn = (
            smooth(z, 0.0, 0.055)
            * smooth(z, 0.125, 0.080)
            * smooth(y, 1.412, 1.445)
            * smooth(y, 1.477, 1.455)
            * smooth(abs(x), 0.10, 0.050)
        )
        target[components == 0, 2] += (fn * (0.023 if female else 0.03))[components == 0]
        keep = (mid[:, 1] > 0.339) & (abs(mid[:, 0]) < 0.162)
        keep |= (
            (mid[:, 2] < -0.163)
            & (mid[:, 1] > 0.273)
            & (abs(mid[:, 0]) > 0.145)
            & (abs(mid[:, 0]) < 0.184)
        )
        f = np.vstack((f, lost[keep]))
        rejoin(target, attrs, raw, original_faces)
    if num == 230:
        # Reconnect the back leather panel below each shoulder pad.
        keep = (mid[:, 1] > 0.148) & (mid[:, 2] < -0.089) & (abs(mid[:, 0]) < 0.302)
        f = np.vstack([f, lost[keep]])
    if num == 238:
        keep = (mid[:, 1] > 0.081) & (mid[:, 2] < -0.130) & (abs(mid[:, 0]) < 0.286)
        f = np.vstack([f, lost[keep]])
    if num == 226:
        # The original closed the top with a horizontal cap through the neck.
        cap = (p[f, 0].min(1) < -0.04) & (p[f, 0].max(1) > 0.04) & (p[f, 1].max(1) > 1.443)
        assert cap.sum() == 4
        if female:
            # A second layer of this cap sits just below the red lapels.
            cap |= (p[f, 0].min(1) < -0.022) & (p[f, 0].max(1) > 0.025) & (p[f, 1].min(1) > 1.39)
            assert cap.sum() == 9
        f = f[~cap]
    changed = normals(p, n, target, f)
    v[:] = target
    write_weights(d, b, mesh, attrs["WEIGHTS_0"])
    mats = pose_matrices(d, reference)
    expected = []
    cuff_edits = 0
    for index, layer in enumerate(d["meshes"]):
        arrays = attributes(d, b, layer)
        if index == 0:
            fixbind(arrays, d, s, mats, f)
            cuff_edits = tailor_cuff(arrays, f, names(d), num)
        else:
            # Short sleeves have a separate skin-colored continuation. Use
            # the same elbow field on its edge to keep the opening closed.
            assert layer["name"] in ("EquipmentForearmSkin", "GeneratedArmorBacking")
            if cuff_edits:
                assert layer["name"] == "GeneratedArmorBacking"
                tailor_lining(arrays)
            lining(arrays, names(d))
        write_weights(d, b, layer, arrays["WEIGHTS_0"])
        expected.append(arrays["WEIGHTS_0"].copy())
        bounds(d, layer, arrays)
    if num == 237:
        b = repair_uvs(d, b, path, f)
    elif f is not old_faces:
        b = repack(d, b, {part["indices"]: f.ravel()})
    if len(d["meshes"]) == 3:
        assert d["meshes"][2]["name"] == "EquipmentForearmSkin"
        b = split_sleeves(d, b, expected, "female" if female else "male")
    export(dest, d, b)
    check_written(dest, d, expected)
    return {
        "sha256": sha([dest]),
        "collar_edits": int(changed),
        "cuff_edits": int(cuff_edits),
        "triangle_delta": len(f) - len(old_faces),
    }


def attributes(doc, blob, mesh):
    part = mesh["primitives"][0]
    return {k: ea.accessor_array(doc, blob, v) for k, v in part["attributes"].items()}


def export(path, doc, binary):
    json_data = json.dumps(doc, separators=(",", ":"), ensure_ascii=False).encode()
    json_data += b" " * (-len(json_data) % 4)
    path.parent.mkdir(exist_ok=True, parents=True)
    with path.open("xb") as handle:
        handle.write(
            struct.pack(
                "<4sIII4s", b"glTF", 2, 28 + len(json_data) + len(binary), len(json_data), b"JSON"
            )
        )
        handle.write(json_data)
        handle.write(struct.pack("<I4s", len(binary), b"BIN\0"))
        handle.write(binary)


def sha(files):
    result = hashlib.sha256()
    for path in files:
        result.update(path.read_bytes())
    return result.hexdigest()


def fit(source, donor, stage):
    if not __debug__:
        raise RuntimeError("Run Python with validation enabled")
    equipment = json.loads((CLIENT / "data/actors/equipment.json").read_text(encoding="utf-8"))[
        "models"
    ]
    files = {
        (sex[0], num): Path("human_" + sex) / Path(equipment[f"5:{num}"]["scene"]).name
        for sex in ("male", "female")
        for num in range(184, 248)
    }
    if sha(source / name for name in files.values()) != SOURCE:
        raise ValueError("Expected the pre-fit set of 128 Human torso variants")
    atlases = []
    for s in ("m", "f"):
        path = source / files[s, 237]
        doc, _ = ea.read_glb(path)
        atlases.append(path.parent / doc["images"][0]["uri"])
    if sha(atlases) != ATLAS:
        raise ValueError("The Laced Field Tunic atlas changed")
    for name, digest in DONORS.items():
        if sha([donor / name]) != digest:
            raise ValueError(f"Unexpected original shirt {name}")
    refs = {
        230: donor_mesh(donor / RIVETED),
        237: donor_mesh(donor / LACED),
        238: donor_mesh(donor / BLUE),
    }
    reference = json.loads(
        Path(__file__).with_name("human_torso_idle.json").read_text(encoding="utf-8")
    )
    stage.mkdir(parents=True, exist_ok=False)
    receipt = {}
    for (s, num), name in files.items():
        receipt[name.as_posix()] = build(
            source / name, stage / name, num, s, refs.get(num), reference[s]
        )
    (stage / "torsos.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"Verified {len(receipt)} fitted Human torso variants")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    for folder in ("source", "donor", "stage"):
        cli.add_argument(folder, type=Path)
    args = cli.parse_args()
    fit(args.source, args.donor, args.stage)
