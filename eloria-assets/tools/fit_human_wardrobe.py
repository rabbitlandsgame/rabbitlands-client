"""Fit the current Human wardrobe to both 77-joint bodies.

Stage luminous_male.glb, luminous_female.glb and the fitted
luminous_female_shirt.glb from 25fc16ae in one input directory.
Write both fitted resources and a receipt to a new directory.
All geometry and chart measurements are in meters in the original bind pose.
"""

import argparse
import copy
import hashlib
import json
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

import equipment_authoring as ea
import fit_human_hands as hands
import human_wardrobe_fabric as shirt
import human_wardrobe_leather as leather

SHIRT_PARTS = {"wardrobe_shirt", "wardrobe_tuck", "wardrobe_long_tuck"}
COLLAR = "21824f2f58e3ce92dc226302ebcb60e8e569163b5a735fa47ab19b3fc9aa0cb9"
BODIES = {
    "1cc5bd8cd2761e71f711dc33aabd500ea88cb918c0806223991cb5bd87bb2d75": "male",
    "3a8ff81e9f152102ee1e57d892759c0a8e69ab49064ab8e473f5cb9ed3e8fc94": "female",
}


def get_node(doc, name):
    return next(n for n in doc["nodes"] if n.get("name") == name and "mesh" in n)


def attributes(doc, blob, primitive):
    return {k: ea.accessor_array(doc, blob, v) for k, v in primitive["attributes"].items()}


def partition(attrs, faces, d):
    """Cut across the source faces. Share the very same corners on both sides."""
    side = d[faces] >= 0
    lower = [faces[~side.any(1)]]
    upper = [faces[side.all(1)]]
    split = {}
    extra = [[], []]
    for face in faces[side.any(1) & ~side.all(1)]:
        polygons = [[], []]
        for i, b in enumerate(face):
            a = face[i - 1]
            if (d[a] < 0) != (d[b] < 0):
                edge = tuple(sorted([a, b]))
                cut = split.setdefault(edge, len(d) + len(split))
                for polygon in polygons:
                    polygon.append(cut)
            polygons[int(d[b] >= 0)].append(b)
        for dest, polygon in zip(extra, polygons):
            for i in range(2, len(polygon)):
                dest.append([polygon[0], polygon[i - 1], polygon[i]])
    if not split:
        raise ValueError("No surface at waist or cuff")
    l, r = np.asarray(list(split)).T
    u = (d[l] / (d[l] - d[r]))[:, None]
    assert np.all((u > 0) & (u < 1))
    p, q = attrs["JOINTS_0"], attrs["WEIGHTS_0"]
    total = np.zeros((len(l), int(p.max()) + 1))
    for ids, w in [(l, 1 - u), (r, u)]:
        np.add.at(total, (np.arange(len(l))[:, None], p[ids]), q[ids] * w)
    joint = np.argsort(-total, axis=1, kind="stable")[:, :4]
    weight = np.take_along_axis(total, joint, axis=1)
    updated = {}
    for k, a in attrs.items():
        if k == "JOINTS_0":
            value = joint
        elif k == "WEIGHTS_0":
            value = weight / weight.sum(1, keepdims=True)
        else:
            value = (1 - u) * a[l] + u * a[r]
            if k == "NORMAL":
                value /= np.linalg.norm(value, axis=1, keepdims=True)
        updated[k] = np.vstack([a, value.astype(a.dtype)])
    return updated, np.vstack([*lower, extra[0]]), np.vstack([*upper, extra[1]])


def tuck(attrs, faces, sex, low_belt=False):
    """Extend the shirt under an equipped belt, leaving the original shirt intact."""
    points = attrs["POSITION"]
    # Follow the lower shirt contour. Resample where long faces cross the side seam.
    loop, _, _ = partition(attrs, faces, points[:, 1].astype(float) - 1.136)
    lip = loop["POSITION"][len(points) :]
    male = sex == "male"
    center = -0.01 if male else 0.022
    angle = np.arctan2(0.737 * lip[:, 0], lip[:, 2] - center)
    count = 80
    theta = np.linspace(-np.pi, np.pi, count, endpoint=False)

    def sample(v):
        return np.interp(theta, angle, v, period=2 * np.pi)

    front = np.cos(theta)
    # Roll the shirt hem under the waistband. Both equipped waistlines are
    # lower in front. Put the last row well behind the belt.
    top = np.column_stack([sample(lip[:, 0]), sample(lip[:, 2])])
    if low_belt:
        # The knee-length legguards have a wide, low belt. Hold the fabric
        # out over the hips until it curves in behind the metal.
        bottom = (0.951 if male else 0.947) + 0.042 * (1 - front)
        bottom -= 0.018 * shirt.smooth(-0.16, 0.62, front)
        waistband = (1.080 if male else 1.073) + (0.017 if male else 0.009) * (0.5 - 0.5 * front)
    else:
        bottom = (0.997 if male else 0.988) + 0.038 * (1 - front)
        bottom -= 0.007 * np.sin(theta) ** 2
    points_out = []
    for drop, expand in [
        (0.0, -0.014),
        (0.17, -0.006),
        (0.37, 0.002),
        (0.57, 0.003),
        (0.72, 0.003),
        (0.864, 0.0),
        (0.963, -0.004),
        (1.0, -0.009),
        (1.10, -0.016),
        (1.29, -0.028),
    ]:
        y = 1.137 + (bottom - 1.137) * drop
        # Match the existing fabric at the top and ease the lower hem to
        # the measured hips. Continue the small fabric folds into the hem.
        widths = [0.160, 0.154, 0.145, 0.142] if male else [0.164, 0.151, 0.135, 0.124]
        back = [-0.141, -0.129, -0.112, -0.109] if male else [-0.127, -0.099, -0.076, -0.075]
        fore = [0.094, 0.095, 0.100, 0.108] if male else [0.109, 0.112, 0.117, 0.121]
        yy = [0.99, 1.04, 1.08, 1.123]
        width, behind, ahead = [np.interp(y, yy, a) for a in (widths, back, fore)]
        r = expand + 0.0019 * np.sin(11 * theta + y * 9) + 0.0013 * np.sin(23 * theta - 5 * y)
        x = (width + r) * np.sin(theta)
        z = (ahead + behind) * 0.5 + (0.5 * (ahead - behind) + r) * front
        if low_belt:
            # Follow the V of the rigid belt. Its side plates come up
            # higher than the center, particularly on Phoenix legguards.
            side = shirt.smooth(0.92, 0.41, front) * shirt.smooth(-0.36, 0.12, front)
            roll = side * shirt.smooth(1.058, 0.979, y)
            x -= 0.014 * roll * np.sin(theta)
            z -= 0.027 * roll
        f = shirt.smooth(0.1, 0.62, drop)
        x = x * f + (top[:, 0] + expand * np.sin(theta)) * (1 - f)
        z = z * f + (top[:, 1] + expand * front) * (1 - f)
        if low_belt:
            # The legguard sits on the hips below the wearer's belt. Fold
            # the upper edge into the leather and keep the low V intact.
            band = shirt.smooth(waistband - 0.057, waistband - 0.017, y)
            x *= 1.0 - 0.146 * band
            z = center + (z - center) * (1.0 - 0.202 * band)
            y = np.minimum(y, waistband + (y - waistband) * 0.22)
        points_out.append(np.column_stack([x, y, z]))
    pos = np.stack(points_out)
    across = np.roll(pos, -1, axis=1) - np.roll(pos, 1, axis=1)
    normal = np.cross(np.gradient(pos, axis=0), across).reshape(-1, 3)
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    rings = np.arange(len(pos) * count).reshape(-1, count)
    a, b = rings[:-1].ravel(), np.roll(rings[:-1], -1, axis=1).ravel()
    panels = np.vstack([np.column_stack([a, a + count, b]), np.column_stack([b, a + count, b + count])])
    pos = pos.reshape(-1, 3)
    return transfer(attrs, faces, pos, normal), panels


def transfer(attrs, faces, pos, normal):
    points = attrs["POSITION"]
    weight = attrs["WEIGHTS_0"]
    joint = attrs["JOINTS_0"]
    # Transfer the closest skin influences from the original clothing.
    ids = np.unique(faces)
    dist, idx = cKDTree(points[ids]).query(pos, k=6)
    factor = 1.0 / np.maximum(0.0003, dist) ** 2
    index = ids[idx]
    total = np.zeros((len(pos), int(joint.max()) + 1))
    np.add.at(
        total, (np.arange(len(pos))[:, None, None], joint[index]), weight[index] * factor[:, :, None]
    )
    j = np.argsort(-total, axis=1, kind="stable")[:, :4]
    w = np.take_along_axis(total, j, axis=1)
    return {
        "POSITION": pos.astype("<f4"),
        "NORMAL": normal.astype("<f4"),
        "TEXCOORD_0": attrs["TEXCOORD_0"][index[:, 0]],
        "JOINTS_0": j.astype(joint.dtype),
        "WEIGHTS_0": (w / w.sum(1, keepdims=True)).astype("<f4"),
    }


def sleeve_centers(x, side, male):
    # The thumbs lie toward +Z. The wrist bones share a height, but the
    # forearm sections turn slightly on the way into the hand.
    y = 1.4365 + 0.002 * shirt.smooth(0.676, 0.745, x)
    z = -0.068 + (-0.004 * side if male else 0.004) * shirt.smooth(0.75, 0.714, x)
    return y, z


def set_cuff_weights(attrs, names):
    """Blend the sleeve with the same hand weights as the wrist inside it."""
    joint = attrs["JOINTS_0"]
    weight = attrs["WEIGHTS_0"]
    for sign, side in [(-1, "r"), (1, "l")]:
        distance = sign * attrs["POSITION"][:, 0]
        ids = np.flatnonzero(distance > 0.568)
        x = distance[ids]
        use = shirt.smooth(0.568, 0.604, x)
        hand = np.interp(
            x,
            [0.669, 0.692, 0.717, 0.733, 0.744, 0.754],
            [0.0, 0.006, 0.085, 0.247, 0.41, 0.56],
        )
        total = np.zeros((len(ids), len(names)))
        np.add.at(total, (np.arange(len(ids))[:, None], joint[ids]), weight[ids] * (1 - use[:, None]))
        total[:, names.index("hand_" + side)] += use * hand
        total[:, names.index("lowerarm_" + side)] += use * (1.0 - hand)
        keep = np.argsort(-total, axis=1, kind="stable")[:, :4]
        part = np.take_along_axis(total, keep, axis=1)
        joint[ids] = keep
        weight[ids] = part / part.sum(1, keepdims=True)


def rolled_cuffs(attrs, faces, sex, names):
    """Turn the embroidered band over the sleeve and inside the wrist."""
    male = sex == "male"
    original = 0.710 if male else 0.744
    end = shirt.CUFF[sex] - 0.007
    radius = np.array([0.024, 0.0293]) if male else np.array([0.023, 0.0277])

    def sleeve(p):
        # Ease the compressed folds out over the wrist, then turn the
        # original hem under the band. Leave the weave near the elbow alone.
        side = np.sign(p[:, 0])
        x = abs(p[:, 0])
        span = 0.124 if male else 0.132
        turn = shirt.smooth(original - span, original + 0.019, x)
        d = x - (original - end + 0.020) * turn
        y, z = sleeve_centers(d, side, male)
        center = np.column_stack([y, z])
        offset = p[:, 1:] - center
        margin = 0.0067 + 0.0021 * shirt.smooth(0.659, 0.607, d)
        length = np.linalg.norm(offset / (radius + margin[:, None]), axis=1).clip(0.01)
        width = 0.057 + 0.19 * shirt.smooth(end - 0.035, 0.613, d)
        full = 1.0 + width * np.tanh((length - 1.0) * 0.32 / width)
        outer = center + offset * (full / length)[:, None]
        target = np.column_stack([side * d, outer])
        return p + (target - p) * shirt.smooth(0.558, 0.654 if male else 0.659, x)[:, None]

    attrs = tailor(attrs, faces, sleeve)
    count = 32
    theta = np.arange(count) * 2 * np.pi / count
    band = np.array(
        [
            [-0.036, -0.007],
            [-0.032, 0.0025],
            [-0.028, 0.0045],
            [-0.012, 0.004],
            [0.003, 0.005],
            [0.007, 0.002],
            [0.0075, -0.003],
            [0.004, -0.014],
        ]
    )
    x, ease = band.T
    rings = np.arange(len(x) * count).reshape(-1, count)
    a, b = rings[:-1].ravel(), np.roll(rings[:-1], -1, axis=1).ravel()
    strip = np.vstack([np.column_stack([a, b, a + count]), np.column_stack([b, b + count, a + count])])
    arrays = {k: [v] for k, v in attrs.items()}
    panels = [faces]
    for side in [-1, 1]:
        cy, cz = sleeve_centers(end + x, side, male)
        y = cy[:, None] + (radius[0] + 0.008 + ease)[:, None] * np.cos(theta)
        z = cz[:, None] + (radius[1] + 0.009 + ease)[:, None] * np.sin(theta)
        p = np.stack([np.broadcast_to(side * (end + x[:, None]), y.shape), y, z], axis=-1)
        tangent = np.roll(p, -1, axis=1) - np.roll(p, 1, axis=1)
        n = side * np.cross(tangent, np.gradient(p, axis=0))
        n /= np.linalg.norm(n, axis=-1, keepdims=True)
        values = transfer(attrs, faces, p.reshape(-1, 3), n.reshape(-1, 3))
        offset = sum(map(len, arrays["POSITION"]))
        panels.append((strip if side > 0 else strip[:, ::-1]) + offset)
        for key in arrays:
            arrays[key].append(values[key])
    cloth = {k: np.vstack(values) for k, values in arrays.items()}
    set_cuff_weights(cloth, names)
    return cloth, np.vstack(panels)


def calf_panel(attrs, pants, boots, sex):
    # Continue a closed trouser loop down inside equipped boots. The ankle
    # boots expose the whole calf. Tall greaves need the fabric behind the plate.
    height = 0.419
    male = sex == "male"
    a, _, upper = partition(attrs, pants, attrs["POSITION"][:, 1].astype(float) - height)
    ids = np.arange(len(attrs["POSITION"]), len(a["POSITION"]))
    faces = [upper]
    # From the measured boot shaft and trouser contour, in millimeters.
    rows = (
        np.array(
            [
                [389, 59, 65, -70],
                [356, 56, 62, -72],
                [316, 50, 58, -74],
                [274, 44, 54, -76],
                [232, 39, 48, -78],
                [198, 35, 44, -77],
                [171, 33, 42, -71],
                [149, 32, 39, -66],
                [120, 27, 36, -63],
                [94, 25, 31, -58],
            ],
            dtype=float,
        )
        * 0.001
    )
    for side in [-1, 1]:
        ring = ids[side * a["POSITION"][ids, 0] > 0]
        _, first = np.unique(a["POSITION"][ring], axis=0, return_index=True)
        ring = ring[first]
        p = a["POSITION"][ring]
        theta = np.arctan2((p[:, 0] - side * 0.092) * 1.08, p[:, 2] + (0.069 if male else 0.052))
        order = theta.argsort()
        ring = ring[order]
        theta = theta[order]
        contours = [a["POSITION"][ring]]
        for h, w, depth, mid in rows:
            ripple = 0.0012 * np.sin(5 * theta + h * 21) + 0.001 * np.cos(8 * theta - 5 * h)
            x = side * 0.092 + (w + ripple) * np.sin(theta)
            z = mid + (0.0 if male else 0.017) + (depth + ripple) * np.cos(theta)
            contours.append(np.column_stack([x, np.full_like(x, h), z]))
        pos = np.stack(contours)
        normal = np.cross(np.gradient(pos, axis=0), np.roll(pos, -1, axis=1) - np.roll(pos, 1, axis=1))
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        extra = transfer(
            attrs, np.vstack([pants, boots]), pos[1:].reshape(-1, 3), normal[1:].reshape(-1, 3)
        )
        first = len(a["POSITION"])
        a = {k: np.vstack([arr, extra[k]]) for k, arr in a.items()}
        rings = np.vstack([ring, np.arange(first, len(a["POSITION"])).reshape(-1, len(ring))])
        i, j = rings[:-1].ravel(), np.roll(rings[:-1], -1, axis=1).ravel()
        k, l = rings[1:].ravel(), np.roll(rings[1:], -1, axis=1).ravel()
        faces.extend([np.column_stack([i, k, j]), np.column_stack([j, k, l])])
    return a, np.vstack(faces)


def short_boot(attrs, faces, sex):
    # Preserve heel and toe. Taper the upper ankle to pass inside the
    # trouser cuff, including the turn from heel contact to push-off.
    a, short, _ = partition(attrs, faces, attrs["POSITION"][:, 1].astype(float) - 0.219)

    def taper(p):
        x, y, z = p.T
        mid_x = np.sign(x) * 0.091
        mid_z = -0.052 if sex == "male" else -0.037
        front = shirt.smooth(mid_z - 0.014, mid_z + 0.029, z)
        cuff = shirt.smooth(0.067, 0.138, y)
        return np.column_stack(
            [x - (x - mid_x) * 0.27 * cuff, y, z - (z - mid_z) * (0.20 + 0.22 * front) * cuff]
        )

    return tailor(a, short, taper), short


def tailor(a, faces, taper):
    points = a["POSITION"].copy()
    normals = a["NORMAL"].copy()
    ids = np.unique(faces)
    p = points[ids].astype(float)
    h = 0.00001
    jac = np.stack([(taper(p + e) - taper(p - e)) / (2 * h) for e in np.eye(3) * h], axis=1)
    n = np.linalg.solve(jac, normals[ids, :, None])[:, :, 0]
    normals[ids] = n / np.linalg.norm(n, axis=1, keepdims=True)
    points[ids] = taper(p)
    return dict(a, POSITION=points, NORMAL=normals)


def sections(doc, b, sex, neckline):
    names = ["wardrobe_shirt", "wardrobe_pants", "wardrobe_boots"]
    src = [doc["meshes"][get_node(doc, name)["mesh"]]["primitives"][0] for name in names]
    if not all(p["attributes"] == src[0]["attributes"] for p in src):
        raise ValueError("Expected a shared wardrobe vertex buffer")
    attrs = attributes(doc, b, src[0])
    groups = [ea.accessor_array(doc, b, p["indices"]).reshape(-1, 3) for p in src]
    # The original skin surface includes a handful of tiny waist faces.
    # These share their corners with the cloth. Reassign them before
    # cutting the panels, or hiding the skin will leave pinholes.
    body = doc["meshes"][get_node(doc, "body")["mesh"]]["primitives"][0]
    if body["attributes"] != src[0]["attributes"]:
        raise ValueError("Expected skin and cloth to share their vertex buffer")
    skin = ea.accessor_array(doc, b, body["indices"]).reshape(-1, 3)
    height = attrs["POSITION"][skin, 1].mean(axis=1)
    waist = skin[(height > 1.0) & (height < 1.19)]
    if len(waist) != (1 if sex == "male" else 22):
        raise ValueError("Unexpected waist coverage")
    groups.append(waist)
    shirt_primitive = src[0]
    if neckline:
        ref, blob = neckline
        shirt_primitive = ref["meshes"][get_node(ref, names[0])["mesh"]]["primitives"][0]
        shirt_attrs = attributes(ref, blob, shirt_primitive)
        offset = len(attrs["POSITION"])
        groups[0] = ea.accessor_array(ref, blob, shirt_primitive["indices"]).reshape(-1, 3) + offset
        attrs = {k: np.vstack([v, shirt_attrs[k]]) for k, v in attrs.items()}
    points = attrs["POSITION"]
    faces = shirt.split_junctions(points, np.vstack(groups))
    middle = 1.080 if sex == "male" else 1.073

    def belt_line(a):
        x, y, z = a["POSITION"].astype(float).T
        rise = (0.017 if sex == "male" else 0.009) * (
            0.5 - 0.5 * np.cos(np.arctan2(x * 0.78, z + 0.012))
        )
        return y - (middle + rise)

    # The source material boundaries cut through the buckle, the collar
    # and both calves. Slice both sides of the belt on the same contour.
    attrs, lower, upper = partition(attrs, faces, belt_line(attrs) - 0.027)
    shirt_panel = (shirt_primitive, attrs, upper)
    attrs, boots, legs = partition(
        attrs, lower, attrs["POSITION"][:, 1].astype(float) - (0.365 if sex == "male" else 0.384)
    )
    tuck_panel = (src[0], *tuck(attrs, faces, sex))
    long_panel = (src[0], *tuck(attrs, faces, sex, low_belt=True))
    attrs, pants, belt = partition(attrs, legs, belt_line(attrs) + 0.027)
    pant_attrs, calves = calf_panel(attrs, pants, boots, sex)
    return {
        "wardrobe_shirt": shirt_panel,
        "wardrobe_pants": (src[1], pant_attrs, calves),
        "wardrobe_boots": (src[2], attrs, boots),
        "wardrobe_belt": (src[2], attrs, belt),
        "wardrobe_tuck": tuck_panel,
        "wardrobe_long_tuck": long_panel,
        "wardrobe_shoes": (src[2], *short_boot(attrs, boots, sex)),
    }


def inside_boot(points, sex, plate):
    x, y, z = points.T
    h = np.array([0.094, 0.120, 0.149, 0.171, 0.198, 0.232, 0.274, 0.316, 0.356, 0.389, 0.419, 0.46])
    mid = np.interp(
        y,
        h,
        [
            -0.058,
            -0.063,
            -0.066,
            -0.071,
            -0.077,
            -0.078,
            -0.076,
            -0.074,
            -0.072,
            -0.070,
            -0.069,
            -0.062,
        ],
    )
    if sex == "female":
        mid += 0.017
    axis = np.sign(x) * 0.092
    width = np.interp(y, h, [0, 0.03, 0.16, 0.2, 0.20, 0.20, 0.18, 0.17, 0.16, 0.14, 0.08, 0])
    depth = np.interp(y, h, [0, 0.03, 0.13, 0.18, 0.18, 0.17, 0.17, 0.16, 0.17, 0.14, 0.08, 0])
    fore = (
        np.interp(y, h, [0, 0.001, 0.008, 0.019, 0.019, 0.017, 0.014, 0.004, 0.001, 0.001, 0.002, 0])
        if plate
        else 0.0
    )
    return np.column_stack([x - width * (x - axis), y, z - depth * (z - mid) - fore])


def garment(out, name, node, panels, doc, texture, sex):
    mesh = {"name": name, "primitives": []}
    out.doc["nodes"][out.doc["scenes"][0]["nodes"][0]]["children"].append(len(out.doc["nodes"]))
    out.doc["nodes"].append(dict(node, name=name, mesh=len(out.doc["meshes"])))
    out.doc["meshes"].append(mesh)
    for p, attrs, faces in panels:
        if name == "wardrobe_shirt" and np.max(np.abs(attrs["POSITION"][faces, 0])) > 0.65:
            names = [doc["nodes"][i]["name"] for i in doc["skins"][node["skin"]]["joints"]]
            attrs, faces = rolled_cuffs(attrs, faces, sex, names)
        points, normals = attrs["POSITION"], attrs["NORMAL"]
        if name in SHIRT_PARTS or name == "wardrobe_belt":
            normals = shirt.cloth_normals(points, normals, sex)
            points = shirt.cloth_fit(points, sex).astype("<f4")
        if name in SHIRT_PARTS:
            sel, idx, uv = shirt.charts(points, faces, sex)
        else:
            sel, idx, uv = leather.lower_charts(points, faces, sex, name)
        fitted = {}
        for key, a in p["attributes"].items():
            if key == "POSITION":
                values = points
            elif key == "NORMAL":
                values = normals
            else:
                values = attrs[key]
            fitted["TEXCOORD_1" if key == "TEXCOORD_0" else key] = out.accessor(
                values[sel], doc["accessors"][a]["type"], target=34962, bounds=key == "POSITION"
            )
        fitted["TEXCOORD_0"] = out.accessor(uv, "VEC2", target=34962)
        mat = copy.deepcopy(doc["materials"][p["material"]])
        pbr = mat["pbrMetallicRoughness"]
        pbr["baseColorTexture"] = {"index": texture}
        if name in ["wardrobe_boots", "wardrobe_belt", "wardrobe_shoes"]:
            pbr["roughnessFactor"] = 0.585
        mesh["primitives"].append(
            dict(
                p,
                attributes=fitted,
                indices=out.accessor(idx, "SCALAR", target=34963),
                material=len(out.doc["materials"]),
            )
        )
        if name == "wardrobe_pants":
            mesh["weights"] = [0.0, 0.0]
            mesh["extras"] = {"targetNames": ["Close_Cuff", "High_Greaves"]}
            targets = []
            for plate in [False, True]:
                fitted_calf = tailor(attrs, faces, lambda q: inside_boot(q, sex, plate))
                targets.append(
                    {
                        k: out.accessor(
                            (fitted_calf[k] - attrs[k])[sel],
                            "VEC3",
                            target=34962,
                            bounds=k == "POSITION",
                        )
                        for k in ["POSITION", "NORMAL"]
                    }
                )
            mesh["primitives"][0]["targets"] = targets
        out.doc["materials"].append(mat)


def fit(body, collar, output):
    if output.exists():
        raise FileExistsError(output)
    sex = BODIES.get(sha(body))
    if not sex:
        raise ValueError("Expected the original Human body")
    doc, b = ea.read_glb(body)
    node = get_node(doc, "wardrobe_shirt")
    if len(doc["skins"][node["skin"]]["joints"]) != 77:
        raise ValueError("Incompatible Human skeleton")
    root = doc["scenes"][0]["nodes"][0]
    out = ea.EquipmentGLB("Rabbit Lands fitted Human wardrobe")
    out.doc["nodes"] = copy.deepcopy(doc["nodes"][: root + 1])
    out.doc["nodes"][root]["children"] = [n for n in doc["nodes"][root]["children"] if n < root]
    out.doc["scenes"] = doc["scenes"]
    skin = doc["skins"][node["skin"]]
    ids = ea.accessor_array(doc, b, skin["inverseBindMatrices"])
    out.doc["skins"] = [dict(skin, inverseBindMatrices=out.accessor(ids.reshape(-1, 16), "MAT4"))]
    neckline = None
    if sex == "female":
        if sha(collar) != COLLAR:
            raise ValueError("Expected the fitted female neckline")
        neckline = ea.read_glb(collar)
    items = sections(doc, b, sex, neckline)
    lower = out.texture(leather.atlas(sex))
    upper = out.texture(shirt.atlas(sex))
    for name, panel in items.items():
        cloth = name in SHIRT_PARTS
        partnode = get_node(doc, "wardrobe_shirt" if cloth else "wardrobe_boots")
        ref = doc
        panels = [panel]
        if neckline and name == "wardrobe_shirt":
            ref, blob = neckline
            partnode = get_node(ref, name)
            for t in ref["meshes"][partnode["mesh"]]["primitives"][1:]:
                a = attributes(ref, blob, t)
                f = ea.accessor_array(ref, blob, t["indices"]).reshape(-1, 3)
                panels.append((t, a, shirt.split_junctions(a["POSITION"], f)))
        garment(out, name, partnode, panels, ref, upper if cloth else lower, sex)
    hands.append_skin(out, doc, b, sex)
    out.write(output)


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("stage", type=Path)
    args = parser.parse_args()
    collar = args.source / "luminous_female_shirt.glb"
    sources = {sex: args.source / f"luminous_{sex}.glb" for sex in ("male", "female")}
    if sha(collar) != COLLAR or any(BODIES.get(sha(path)) != sex for sex, path in sources.items()):
        parser.error("Expected the two original bodies and fitted neckline from client 25fc16ae")
    args.stage.mkdir(parents=True, exist_ok=False)
    receipt = {
        "inputs": {f.name: sha(f) for f in [*sources.values(), collar]},
        "outputs": {},
        "tools": {
            p.name: sha(p)
            for p in map(
                Path, [__file__, hands.__file__, shirt.__file__, leather.__file__, ea.__file__]
            )
        },
    }
    for sex, body in sources.items():
        target = args.stage / f"luminous_{sex}_shirt.glb"
        fit(body, collar, target)
        receipt["outputs"][target.name] = sha(target)
        print(target.name, sha(target))
    (args.stage / "wardrobe.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
