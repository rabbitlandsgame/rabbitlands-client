"""Fit Human sabatons, greaves, boots and legwear to the Human gait.

Source and stage are equipment/variants directories. Supply the original
Cavalry Leggings GLB as donor. Only its triangle connectivity is used.
The staged pieces still reference the unchanged equipment/textures folder.
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

import equipment_authoring as ea
from fit_human_legguards import panels, restore_normals, sha, smooth


SOURCE = "37fd36d500ad77742ebf1ed0097f7f9471b51f84bde9b3ce608fc4d85a7d98d7"
DONOR = "1b08fc26cb2d6722cfd41fcaaed47409b1712309033aa3000f1ffb2bce5de76b"
FILES = {
    **{106 + i: f"legendary_sabatons_{i:02d}.glb" for i in range(1, 9)},
    191: "ceremonial_knight_greaves_05.glb",
    225: "frontier_boots_02.glb",
    237: "sunmane_steppe_legwear_03.glb",
    243: "knightly_greaves_04.glb",
}


def deform(points, normals, transform, subset=slice(None)):
    # Transport normals using the inverse transpose of the local deformation.
    p = points[subset].astype(float)
    step = 1e-6
    jac = np.stack([(transform(p + d) - transform(p - d)) / (2 * step) for d in step * np.eye(3)], axis=1)
    if np.min(np.linalg.det(jac)) <= 0:
        raise ValueError("Folded fit")
    normal = np.linalg.solve(jac, normals[subset, :, None])[:, :, 0]
    normals[subset] = normal / np.maximum(1e-12, np.linalg.norm(normal, axis=1, keepdims=True))
    points[subset] = transform(p)


def components(faces, count):
    edges = faces[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    graph = coo_matrix((np.ones(len(edges)), edges.T), shape=(count, count))
    return connected_components(graph, directed=False)[1]


def islands(points, faces):
    # Weld across UV seams for classification only.
    unique, weld = np.unique(points.round(5), axis=0, return_inverse=True)
    corners = weld.ravel()[faces]
    piece = components(corners, len(unique))[corners[:, 0]]
    return [np.flatnonzero(piece == i) for i in np.unique(piece)]


def side(a, names):
    sign = np.array([1 if k.endswith("_l") else -1 if k.endswith("_r") else 0 for k in names])
    return (sign[a["JOINTS_0"]] * a["WEIGHTS_0"]).sum(1)


def append_panel(a, faces, p, normal, uv, tri, joints, weights):
    added = {"POSITION": p, "NORMAL": normal, "TEXCOORD_0": uv, "JOINTS_0": joints, "WEIGHTS_0": weights}
    offset = len(a["POSITION"])
    for name, data in added.items():
        a[name] = np.vstack((a[name], data.astype(a[name].dtype)))
    return np.vstack((faces, tri + offset))


def packed(weights):
    rates = np.rint(255 * weights).astype(int)
    rates[np.arange(len(rates)), rates.argmax(1)] += 255 - rates.sum(1)
    if rates.min() < 0 or rates.max() > 255:
        raise ValueError("Invalid skin")
    return rates.astype(np.uint8)


def write_surface(doc, part, a, faces, replacements):
    # Compact after deleting a fragment, restoring triangles or splitting
    # an island. Preserve the exact component types of the original streams.
    used, remap = np.unique(faces.ravel(), return_inverse=True)
    if len(used) > 65535:
        raise ValueError("Expected a 16-bit index buffer")
    restore_normals(a["POSITION"], a["NORMAL"], faces)
    replacements[part["indices"]] = remap.astype("<u2")
    for name, index in part["attributes"].items():
        arr = a[name][used]
        spec = doc["accessors"][index]
        if name == "POSITION":
            spec.update(min=arr.min(0).tolist(), max=arr.max(0).tolist())
        if name == "WEIGHTS_0" and spec.get("normalized"):
            arr = packed(arr)
        replacements[index] = arr
    # Shells use normalized bytes. Linings keep the full float weights,
    # including very small toe influences during ankle flexion.
    joints = replacements[part["attributes"]["JOINTS_0"]]
    joints[replacements[part["attributes"]["WEIGHTS_0"]] == 0] = 0


def save(path, doc, blob, replacements):
    views = {}
    for index, arr in replacements.items():
        acc = doc["accessors"][index]
        view_id = acc["bufferView"]
        view = doc["bufferViews"][view_id]
        if view_id in views or view.get("byteStride") or acc.get("byteOffset"):
            raise ValueError("Expected separate, tightly packed streams")
        if view["byteLength"] * len(arr) != arr.nbytes * acc["count"]:
            raise ValueError("Unexpected component width")
        acc["count"] = len(arr)
        views[view_id] = arr.tobytes()
    writer = ea.EquipmentGLB()
    writer.doc = doc
    for i, view in enumerate(doc["bufferViews"]):
        start = view.get("byteOffset", 0)
        data = views.get(i, blob[start : start + view["byteLength"]])
        view.update(byteOffset=len(writer.binary), byteLength=len(data))
        writer.binary.extend(data)
        writer.binary.extend(bytes(-len(data) % 4))
    writer.write(path)
    actual, binary = ea.read_glb(path)
    for i in range(len(doc["accessors"])):
        np.testing.assert_array_equal(
            ea.accessor_array(actual, binary, i), ea.accessor_array(doc, writer.binary, i)
        )


# Millimeters at calf level. The crest, width and inside depth vary with
# the armor. Atlas patches are leather, bronze/shadow, plate, glint, lining.
PALETTES = [
    [[229, 537], [19, 12], [621, 887], [390, 397], [621, 754]],
    [[908, 96], [404, 446], [1006, 215], [145, 915], [908, 96]],
    [[635, 334], [159, 12], [1006, 663], [1006, 663], [334, 334]],
    [[803, 838], [810, 264], [1006, 691], [26, 1006], [929, 579]],
    [[488, 390], [145, 12], [278, 12], [656, 180], [467, 12]],
    [[1006, 411], [761, 586], [96, 565], [327, 19], [467, 859]],
    [[908, 677], [551, 12], [12, 775], [1006, 803], [614, 215]],
    [[691, 411], [54, 348], [411, 1006], [1006, 516], [691, 411]],
]


def rolled_rim(n, sex):
    width, depth, front = [
        (78, 96, 14),
        (75, 92, 11),
        (78, 98, 18),
        (81, 99, 21),
        (75, 94, 19),
        (74, 91, 15),
        (80, 94, 10),
        (77, 92, 18),
    ][n - 107]
    return np.array([width, depth]) * 0.001, (-0.054 if sex == "female" else -0.068), front * 0.001


def crest(theta, front):
    return 0.316 + np.where(np.cos(theta) >= 0.0, front, 0.010) * np.cos(theta) ** 2


def shape_to_rim(n, sex, p, normal, side):
    dims, z, front = rolled_rim(n, sex)
    for hand in [-1.0, 1.0]:
        ring = (side == hand) & (p[:, 1] >= 0.3198)
        upper = (side == hand) & (p[:, 1] > 0.196)
        top = p[ring][:, [0, 2]].astype(float)
        span = np.ptp(top, axis=0) * 0.5
        center = top.min(0) + span

        def reshape(q):
            coords = (q[:, [0, 2]] - center) / span
            reach = np.sqrt(np.sum(coords * coords, axis=1))
            w = smooth(0.196, 0.32, q[:, 1])
            # Roll the cut edge under the binding. Some of the original
            # thickness separates overlapping plates and leaves.
            adjusted = coords * dims * (0.067 + 0.921 / np.maximum(reach, 0.49))[:, None]
            adjusted += np.array([0.092 * hand, z])
            y = q[:, 1] + crest(np.arctan2(coords[:, 0], coords[:, 1]), front) - 0.32
            return q + (np.c_[adjusted[:, 0], y, adjusted[:, 1]] - q) * w[:, None]

        deform(p, normal, reshape, upper)


def facing(n, sex, count=28):
    dims, z, front = rolled_rim(n, sex)
    palette = np.asarray(PALETTES[n - 107])
    # radius, elevation (mm) as the leather binding turns over the rim.
    path = (
        np.array(
            [
                [-5.0, -15.0],
                [1.5, -12.0],
                [3.0, -9.0],
                [3.0, -2.0],
                [0.0, 1.5],
                [-5.0, 1.5],
                [-13.0, -2.0],
                [-23.0, -23.0],
                [-42.0, -65.0],
            ]
        )
        * 0.001
    )
    tones = [0, 3, 2, 3, 2, 1, 0, 4]
    pts = []
    norms = []
    coords = []
    sign = []
    faces = []
    a = np.linspace(0, 2 * np.pi, count + 1)
    radius = np.c_[np.sin(a), np.cos(a)]
    levels = crest(a, front)
    for hand in [1.0, -1.0]:
        rows = []
        for dx, dy in path:
            xz = radius * (dims + dx) + np.array([hand * 0.092, z])
            rows.append(np.c_[xz[:, 0], levels + dy, xz[:, 1]])
        for j, key in enumerate(tones):
            start = len(pts)
            p = np.concatenate([rows[j], rows[j + 1]])
            around = np.roll(rows[j][:-1], -1, axis=0) - np.roll(rows[j][:-1], 1, axis=0)
            nor = np.cross(around, (rows[j + 1] - rows[j])[:-1])
            nor /= np.linalg.norm(nor, axis=1, keepdims=True)
            uv = palette[key] + np.c_[8.0 * np.cos(np.tile(a, 2) * 2), np.repeat([-4.0, 4.0], count + 1)]
            pts.extend(p)
            norms.extend(np.tile(np.vstack([nor, nor[:1]]), (2, 1)))
            coords.extend(uv / 1024.0)
            sign.extend([hand] * len(p))
            for i in range(start, start + count):
                k = i + count + 1
                faces.extend([[i, i + 1, k], [k, i + 1, k + 1]])
    return tuple(map(np.asarray, [pts, norms, coords, sign, faces]))


def level_sole(points, normal, side, floors):
    # Follow the lower envelope of each boot, including the slant
    # across its width. Keep the original ground allowance and roll
    # the heel upward at its trailing edge for the running stride.
    for sign, floor in floors.items():
        contact = points[(side == sign) & (points[:, 1] < 0.045)]

        def adjust(p):
            delta = p[:, None, [0, 2]] - contact[None, :, [0, 2]]
            rise = contact[None, :, 1] - floor + 1.64 * np.sum(delta * delta, axis=-1)
            lip = 0.014 * smooth(-0.125, -0.174, p[:, 2])
            depth = np.clip(rise.min(1) * 0.875 - lip, 0.0, 0.033)
            influence = smooth(0.135, 0.038, p[:, 1]) * smooth(0.124, 0.014, p[:, 2])
            result = p.copy()
            result[:, 1] -= depth * influence
            return result

        deform(points, normal, adjust, (side == sign) & (points[:, 1] < 0.136))


def sabatons(n, sex, mesh, a, faces, names):
    p, normal = a["POSITION"], a["NORMAL"]
    r = np.sign(side(a, names))
    if r.min() != -1 or r.max() != 1 or np.any(r == 0) or np.ptp(r[faces], axis=1).any():
        raise ValueError("Mixed boot sides")
    shell = mesh == 0
    if n == 107 and shell:
        loose = (p[faces, 1].min(1) > 0.294) & (p[faces, 2].min(1) > 0.03)
        if loose.sum() != 4:
            raise ValueError("Unexpected Phoenix cuff")
        faces = faces[~loose]

    def contour(p):
        # Lower the heel and draw the sole onto the foot. Preserve the
        # toe turn and leave room at the front of the Phoenix shin plate.
        p = p.copy()
        x, y, z = p.T
        if shell:
            x[:] = x - (x - r * 0.0894) * 0.125 * smooth(0.268, 0.053, y)
            allowance = 0.033 if n < 111 else 0.024
            distance = np.maximum(y + 0.003, 0.0) * 0.82
            depth = distance / (1 + (distance / allowance) ** 4) ** 0.25
            y[:] = y - depth * smooth(0.051, -0.081, z) * smooth(0.151, 0.034, y)
            z[:] = z * (1.0 - (0.219 + 0.045 * smooth(0.01, -0.10, z)) * smooth(0.269, 0.07, y))
            y[:] = y + 0.019 * smooth(0.080, 0.191, z) * smooth(0.112, 0.032, y)
            if n == 107:
                z[:] = z + 0.032 * smooth(0.096, 0.218, y) * smooth(-0.115, -0.017, z)
        else:
            inner = smooth(0.238, 0.076, y)
            x[:] = x - (x - r * 0.0894) * 0.29 * inner
            z[:] = z - (z + 0.048) * 0.47 * inner
            y[:] = y * (1.0 - 0.34 * smooth(0.145, 0.065, y)) + 0.022 * smooth(0.159, 0.009, y)
            if mesh == 2:
                # The covered variant tucks under trousers. The open
                # variant needs its full upper section above the rim.
                center = np.c_[
                    r * 0.089, np.full(len(r), 0.190), np.full(len(r), -0.040 if n == 113 else -0.053)
                ]
                scale = [0.7, 0.86, 0.71] if n in (108, 109) else [0.82, 0.90, 0.79]
                p = center + (p - center) * scale
        return p

    if shell:
        floors = {sign: p[r == sign, 1].min() for sign in (-1, 1)}
    deform(p, normal, contour)
    if shell:
        level_sole(p, normal, r, floors)
        shape_to_rim(n, sex, p, normal, r)
    # Lock the rim to the shin. Bend the forefoot independently of the
    # heel and move the ankle flexion into the articulated ankle plates.
    calf = smooth(0.051, 0.232, p[:, 1])
    toe = (1.0 - calf) * smooth(0.04, 0.16, p[:, 2])
    a["WEIGHTS_0"][:] = np.column_stack([calf, 1.0 - calf - toe, toe, np.zeros(len(p))])
    for j, name in enumerate(["calf_", "foot_", "ball_"]):
        a["JOINTS_0"][:, j] = np.where(r > 0, names.index(name + "l"), names.index(name + "r"))
    if not shell:
        return faces
    extra, normals, uv, hands, triangles = facing(n, sex)
    joints = np.zeros((len(extra), 4), int)
    joints[:, 0] = np.where(hands > 0, names.index("calf_l"), names.index("calf_r"))
    return append_panel(
        a, faces, extra, normals, uv, triangles, joints, np.tile([1.0, 0.0, 0.0, 0.0], (len(extra), 1))
    )


def cathedral(a, faces, sex):
    # On the left leg the raised tracery sat behind the broad backing
    # plate. Separate the two at the knee while preserving the ankle.
    p = a["POSITION"]
    pieces = islands(p, faces)
    for size in (128, 236):
        (group,) = [indices for indices in pieces if len(indices) == size]
        idx = np.unique(faces[group])

        def adjust(q):
            dst = q.copy()
            w = smooth(0.245, 0.421, q[:, 1])
            if size == 128:
                dst[:, 0] += 0.013 * w
                dst[:, 2] += 0.025 * w
            else:
                dst[:, 2] -= 0.016 * w * smooth(-0.084, -0.024, q[:, 2] + (0.021 if sex == "male" else 0.0))
            return dst

        deform(p, a["NORMAL"], adjust, idx)


def remap(a, faces, new_uv, dirty):
    # Keep adjacent clean triangles unchanged. Split only the seam
    # corners used by both clean and damaged parts of the island.
    changed = np.unique(faces[dirty])
    dup = np.intersect1d(changed, faces[~dirty])
    count = len(a["POSITION"])
    mapping = np.arange(count)
    mapping[dup] = count + np.arange(len(dup))
    for name, data in a.items():
        a[name] = np.vstack((data, data[dup]))
    a["TEXCOORD_0"][mapping[changed]] = new_uv[changed]
    faces[dirty] = mapping[faces[dirty]]


def sample_atlas(tex, u, f, steps=17):
    s, t = np.mgrid[0:steps, 0:steps]
    cols = s + t < steps
    weights = (np.stack((s[cols], t[cols], steps - 1 - s[cols] - t[cols]), axis=1) + 0.43) / (
        steps - 1 + 1.29
    )
    sample = np.clip(np.einsum("st,vtu->vsu", weights, u[f]), 0.0, 0.999999)
    y = (tex.shape[0] * sample[:, :, 1]).astype(int)
    x = (tex.shape[1] * sample[:, :, 0]).astype(int)
    return tex[y, x]


def slouch(a, f, tex):
    p, u = a["POSITION"], a["TEXCOORD_0"]
    sample = sample_atlas(tex, u, f)
    black = (sample.max(2) < 43).mean(1)
    region = p[f].mean(1)
    # Keep the intentional dark heel. Match the missing leather on the
    # shaft and toe to the closest intact patch of the same boot.
    dirty = (black > 0.009) & ((region[:, 1] > 0.058) | (region[:, 2] > 0.018))
    g = np.unique(f[dirty])
    lbl = components(f[dirty], len(p))
    centers = np.array(
        [[108.0, 165.0], [385.0, 647.0], [733.0, 140.0], [803.0, 644.0], [184.0, 363.0], [922.0, 582.0]]
    )
    y, x = np.mgrid[-14:14, -14:14]
    panels = tex[centers[:, 1, None, None].astype(int) + y, centers[:, 0, None, None].astype(int) + x]
    target = panels.mean((1, 2))
    new = u.astype(float).copy()
    for i in np.unique(lbl[g]):
        sel = g[lbl[g] == i]
        pts = u[sel] * 1024
        low, high = pts.min(0), pts.max(0)
        extent = high - low
        scale = min(1.35, 24.0 / max(1.0, extent.max()))
        raw = sample[(lbl[f] == i).any(1)].reshape(-1, 3)
        good = raw[raw.max(1) > 56]
        base = (
            centers[np.argmin(np.linalg.norm(np.median(good, 0) - target, axis=1))]
            if len(good)
            else centers[0]
        )
        new[sel] = (base + (pts - 0.5 * (low + high)) * scale) / 1024.0
    remap(a, f, new, dirty)


def cavalry(a, f, tex, donor, names):
    v, u = a["POSITION"], a["TEXCOORD_0"]
    original, triangles = panels(*ea.read_glb(donor))
    if not np.array_equal(original, u):
        raise ValueError("Mismatched Cavalry Leggings UVs")
    # Restore the missing leather at the back and side seams without
    # stretching a single triangle across independently moving thighs.
    have = {tuple(sorted(x)) for x in f}
    missing = np.array([t for t in triangles if tuple(sorted(t)) not in have])
    sid = side(a, names)
    add = missing[np.ptp(sid[missing], 1) < 0.77]
    if len(add) != 71:
        raise ValueError("Unexpected seam topology")
    faces = np.vstack((f, add))
    restore_normals(v, a["NORMAL"], faces)
    center = v[faces].mean(1)
    dirty = (sample_atlas(tex, u, faces).max(2) < 40).mean(1) > 0.039
    dirty &= ((center[:, 1] < 0.90) & (center[:, 2] < 0.077)) | (
        (center[:, 2] < -0.070) & (center[:, 1] < 0.974)
    )
    repair = faces[dirty]
    ids = components(repair, len(v))
    changed = np.unique(repair)
    new = u.copy().astype(float)
    for patch in np.unique(ids[changed]):
        idx = changed[ids[changed] == patch]
        p = u[idx].astype(float) * 1024.0
        span = np.ptp(p, 0)
        c0 = np.min(p, 0) + span * 0.5
        size = np.array([66.0, 104.0])
        scale = min(1.3, np.min(size / np.maximum(span, 1.0e-6)))
        new[idx] = (
            np.array([331, 739]) + (p - c0) * scale + (0.5 * np.sin(c0)) * (size - span * scale)
        ) / 1024.0
    remap(a, faces, new, dirty)
    return faces


def waistband(q):
    t = smooth(0.838, 0.995, q[:, 1])
    return q * np.stack([1.0 - 0.166 * t, 1.0 - 0.014 * t, 1.0 - 0.263 * t], 1)


def pleats(sex):
    # Two independently skinned, overlapping flaps. Pin the top beneath
    # the buckle and carry the lower section over the raised thigh.
    pos = []
    uv = []
    tri = []
    thigh = []
    w = []
    for sign in [-1.0, 1.0]:
        rows = [0.917, 0.903, 0.885, 0.857, 0.832, 0.801, 0.771, 0.734, 0.700]
        widths = [0.051, 0.058, 0.061, 0.068, 0.071, 0.076, 0.083, 0.082, 0.078]
        for i, (y, edge) in enumerate(zip(rows, widths)):
            t = i / 8.0
            for j in range(11):
                u = j / 10
                x = sign * (-(0.018 + 0.034 * t**1.25) * (1 - u) + u * edge)
                z = (
                    0.136
                    + 0.013 * t
                    - 0.026 * (sex == "male")
                    - 0.024 * u * u
                    + 0.0025 * np.cos(np.pi * j * 0.6)
                )
                z += 0.004 * sign * (1.0 - 0.75 * u)
                h = y + 0.023 * u * u * t**5
                pos.append([x, h, z])
                uv.append([298 + 66 * t, 722 + 68 * u])
                w.append(min(0.973, 0.34 + 0.637 * t**1.42 + 0.081 * 4.0 * t * (1 - t) * u))
                thigh.append(sign)
                if i and j:
                    a = len(pos) - 1
                    for face in [[a - 12, a - 1, a - 11], [a - 1, a, a - 11]]:
                        tri.append(face if sign > 0 else face[::-1])
    return np.array(pos), np.array(uv) / 1024, np.array(tri), np.array(thigh), np.array(w)


def rear_belt(sex):
    # Continue the gold-stamped leather around the back. Two depth
    # profiles follow the hip at the lower and upper edges of the belt.
    low = [0.154, 0.154, 0.155, 0.154, 0.150, 0.145, 0.130, 0.101, 0.061]
    high = [0.139, 0.139, 0.138, 0.137, 0.133, 0.121, 0.106, 0.090, 0.063]
    if sex == "male":
        low = [0.168, 0.169, 0.170, 0.169, 0.164, 0.158, 0.140, 0.117, 0.075]
        high = [0.162, 0.161, 0.159, 0.154, 0.149, 0.141, 0.119, 0.094, 0.066]
    pos = []
    uv = []
    tri = []
    thigh = []
    rows = [
        (0.997, -0.006, 728),
        (1.002, 0.002, 730),
        (1.008, 0.004, 732),
        (1.041, 0.004, 747),
        (1.046, 0.002, 749),
        (1.049, -0.006, 751),
    ]
    for row, (y, offset, u) in enumerate(rows):
        t = (y - 0.997) / 0.052
        for i, x in enumerate(np.arange(-8, 9) * 0.019):
            j = abs(i - 8)
            z = 0.006 - (1.0 - t) * low[j] - t * high[j] - offset
            height = y - 0.013 * (x / 0.15) ** 2
            pos.append([x, height, z])
            uv.append([u, 297.0 + [0, 11, 22, 11, 0, -11, -22, -11, 0][j]])
            thigh.append(0.167 - 0.101 * t)
            if row and i:
                k = len(pos) - 1
                tri.extend([[k - 18, k - 1, k - 17], [k - 1, k, k - 17]])
    return np.array(pos), np.array(uv) / 1024.0, np.array(tri), np.array(thigh)


def recess_inseam(points):
    # Hide the shared seam under the fabric without changing the mail,
    # the side plates or the front of the skirt.
    p = points.copy()
    x, y, z = points.T
    pull = (1.0 - smooth(0.015, 0.069, abs(x))) * smooth(0.032, 0.151, -z)
    pull *= smooth(0.726, 0.824, y) * (1.0 - smooth(0.919, 0.995, y))
    p[:, 2] += pull * 0.025
    return p


def back_pleat(sex):
    # The two halves of the split skirt travel with opposite thighs.
    # Run one recessed pleat behind the split, with a little overlap
    # at the top and a free edge above the gold scallops.
    pos = []
    uv = []
    tri = []
    weights = []
    rows = [
        (0.943, 0.130, 0.138, 0.031, 0.81),
        (0.906, 0.144, 0.135, 0.036, 0.72),
        (0.873, 0.131, 0.120, 0.039, 0.51),
        (0.839, 0.111, 0.099, 0.047, 0.32),
        (0.804, 0.098, 0.094, 0.055, 0.25),
        (0.769, 0.093, 0.095, 0.058, 0.19),
        (0.722, 0.091, 0.100, 0.059, 0.14),
    ]
    for row, (y, female_z, male_z, width, pelvis) in enumerate(rows):
        for i in range(9):
            x = i * 0.25 - 1.0
            z = -(male_z if sex == "male" else female_z)
            h = y + (0.013 * x**2 if row == len(rows) - 1 else 0.0)
            pos.append([width * x + 0.003, h, z + 0.009 * x**2 + 0.001 * (i % 2)])
            uv.append([299 + 62 * (1.018 - h) / 0.305, 757 + x * 31])
            left = 0.5 + 0.43 * x
            weights.append([(1.0 - pelvis) * left, pelvis, (1.0 - pelvis) * (1.0 - left), 0.0])
            if row and i:
                k = len(pos) - 1
                tri.extend([[k - 10, k - 9, k - 1], [k - 1, k - 9, k]])
    return np.array(pos), np.array(uv) / 1024.0, np.array(tri), np.array(weights)


def lion(a, faces, sex, names):
    p = a["POSITION"]
    keep = np.ones(len(faces), bool)
    for idx in islands(p, faces):
        pts = p[faces[idx].ravel()]
        if (
            len(idx) <= 8
            and np.max(pts[:, 1]) < 0.799
            and np.min(pts[:, 1]) > 0.56
            and np.max(np.abs(pts[:, 0])) < 0.08
            and np.min(pts[:, 2]) > 0.042
        ):
            keep[idx] = False
    if (~keep).sum() != 11:
        raise ValueError("Unexpected torn hem")
    faces = faces[keep]
    # Borrow the intact pleats on the same atlas. Preserve the heraldry,
    # flanking gold trim and the mail showing below the skirt.
    x, y, z = p[faces].mean(1).T
    rear = (y > 0.713) & (z < -0.089) & (abs(x) < np.where(y > 0.96, 0.118, 0.123)) & (y < 1.051)
    lower = (y > 0.738) & (y < 0.85) & (abs(x) < 0.055) & (z > 0.03)
    uv = a["TEXCOORD_0"].copy()
    for mask in [rear, lower]:
        idx = np.unique(faces[mask])
        h = p[idx, 1]
        strip = (
            299 + 62 * np.clip((1.018 - h) / 0.305, -0.05, 1.05)
            if mask is rear
            else 343 - 40 * np.clip((h - 0.74) / 0.113, -0.08, 1.09)
        )
        uv[idx] = np.c_[strip, 720 + np.minimum(73.0, np.abs(p[idx, 0]) * 513)] / 1024.0
    remap(a, faces, uv, rear | lower)
    pos, uv, tri, sign, pct = pleats(sex)
    normals = np.zeros_like(pos)
    restore_normals(pos, normals, tri)
    joints = np.zeros((len(sign), 4), int)
    joints[:, 0] = np.where(sign > 0, names.index("thigh_l"), names.index("thigh_r"))
    joints[:, 1] = names.index("pelvis")
    weights = np.c_[pct, 1.0 - pct, np.zeros((len(pos), 2))]
    faces = append_panel(a, faces, pos, normals, uv, tri, joints, weights)
    pos, uv, tri, weights = back_pleat(sex)
    normals = np.zeros_like(pos)
    restore_normals(pos, normals, tri)
    joints = np.tile([names.index(k) for k in ("thigh_l", "pelvis", "thigh_r")] + [0], (len(pos), 1))
    faces = append_panel(a, faces, pos, normals, uv, tri, joints, weights)
    pos, uv, tri, pct = rear_belt(sex)
    normals = np.zeros_like(pos)
    restore_normals(pos, normals, tri)
    left = np.clip(0.5 + pos[:, 0] / 0.14, 0.0, 1.0)
    weights = np.c_[pct * left, 1.0 - pct, pct * (1.0 - left), np.zeros(len(pos))]
    joints = np.tile([names.index(k) for k in ("thigh_l", "pelvis", "thigh_r")] + [0], (len(pos), 1))
    return append_panel(a, faces, pos, normals, uv, tri, joints, weights)


def fit_file(file, target, tex_path, sex, n, donor):
    doc, blob = ea.read_glb(file)
    names = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]
    replacements = {}
    receipt = {}
    for handle, mesh in enumerate(doc["meshes"]):
        inseam = n == 191 and mesh["name"] == "ReconstructedInseams"
        if handle and n >= 115 and not (inseam or (n == 237 and handle >= 2)):
            continue
        (part,) = mesh["primitives"]
        a = {k: ea.accessor_array(doc, blob, i).copy() for k, i in part["attributes"].items()}
        faces = ea.accessor_array(doc, blob, part["indices"]).reshape(-1, 3).astype(int)
        original = len(faces)
        if n < 115:
            faces = sabatons(n, sex, handle, a, faces, names)
        elif inseam:
            # One line of the original male inseam uses an endpoint
            # twice per triangle. Discard only the collapsed faces.
            collapsed = (np.diff(np.sort(faces, axis=1), axis=1) == 0).any(1)
            if collapsed.sum() != (15 if sex == "male" else 0):
                raise ValueError("Unexpected inseam topology")
            faces = faces[~collapsed]
            deform(a["POSITION"], a["NORMAL"], recess_inseam)
        elif n == 191:
            faces = lion(a, faces, sex, names)
        elif n == 243:
            cathedral(a, faces, sex)
        elif n == 237 and handle >= 2:
            deform(a["POSITION"], a["NORMAL"], waistband)
        else:
            with Image.open(tex_path) as img:
                tex = np.asarray(img.convert("RGB"))
            if n == 225:
                slouch(a, faces, tex)
            elif n == 237:
                faces = cavalry(a, faces, tex, donor, names)
        write_surface(doc, part, a, faces, replacements)
        receipt[mesh["name"]] = {"before": original, "after": len(faces)}
    save(target, doc, blob, replacements)
    return {"surfaces": receipt, "sha256": sha([target])}


def inputs(source):
    for sex in ("female", "male"):
        for n, filename in FILES.items():
            path = Path("human_" + sex) / filename
            file = source / path
            doc, _ = ea.read_glb(file)
            atlas = file.parent / doc["images"][0]["uri"]
            yield path, atlas, sex, n


def fit(source, donor, stage):
    files = list(inputs(source))
    if (
        sha(p for path, atlas, _, _ in files for p in (source / path, atlas)) != SOURCE
        or sha([donor]) != DONOR
    ):
        raise ValueError("Expected the original fitted gear, atlases and Cavalry Leggings donor")
    stage.mkdir(parents=True, exist_ok=False)
    receipt = {}
    for path, atlas, sex, n in files:
        receipt[path.as_posix()] = fit_file(source / path, stage / path, atlas, sex, n, donor)
    (stage / "lower_gear.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(len(receipt), "Human boot and legwear variants staged")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    for param in ("source", "donor", "stage"):
        cli.add_argument(param, type=Path)
    args = cli.parse_args()
    fit(args.source, args.donor, args.stage)
