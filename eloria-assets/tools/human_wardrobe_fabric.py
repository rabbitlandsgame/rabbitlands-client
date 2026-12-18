"""Paint and fit the imported Human shirts in their bind space, in meters."""

import cv2
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.spatial import cKDTree

TAU = 2 * np.pi


def smooth(a, b, x):
    u = np.clip((x - a) / (b - a), 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)


def line(x, width):
    return np.exp(-((x / width) ** 2))


def piping(d, run, width):
    t = d / width
    v = 0.48 - 0.21 * line(t - 0.92, 0.06) - 0.14 * line(t - 0.18, 0.067)
    v += 0.41 * line(t - 0.80, 0.052) + 0.17 * line(t - 0.072, 0.083)
    v += 0.10 * line(t - 0.34, 0.067)
    diamond = np.abs(np.abs((run / 0.021 + 0.5) % 1 - 0.5) * 2.0 + np.abs(t - 0.496) * 4.95 - 1.0)
    v += 0.34 * line(diamond, 0.23)
    v += 0.16 * line(t - 0.51, 0.10) * line((run / 0.021 + 0.5) % 1 - 0.5, 0.084)
    v += 0.35 * line(t - 0.214, 0.048) * smooth(-0.3, 0.35, np.sin(TAU * run / 0.006))
    v -= 0.15 * line(t - 0.08, 0.06)
    return v


def trim(value, distance, along, width):
    fading = smooth(width + 0.001, width - 0.0006, distance)
    shadow = -0.19 * line(distance - width - 0.0009, 0.0024) + 0.08 * line(
        distance - width - 0.004, 0.0019
    )
    flat = value * (1 - fading) + piping(distance, along, width) * fading
    return flat + shadow


def panel_height(y, z, front):
    return y + (0.030 - z if front else z + 0.092) * 0.42 * smooth(1.32, 1.48, y)


def collar(sex, front, x, y):
    if sex == "male":
        rim = [
            [0, 1.397, 0.083],
            [0.008, 1.419, 0.07],
            [0.016, 1.450, 0.05],
            [0.030, 1.464, 0.034],
            [0.057, 1.488, 0.010],
            [0.069, 1.505, -0.024],
            [0.069, 1.508, -0.057],
            [0.060, 1.502, -0.083],
            [0.04, 1.500, -0.099],
            [0.0, 1.497, -0.106],
        ]
    else:
        rim = [
            [0.0, 1.425, 0.04],
            [0.013, 1.434, 0.029],
            [0.024, 1.460, 0.013],
            [0.036, 1.495, -0.004],
            [0.050, 1.510, -0.03],
            [0.052, 1.508, -0.057],
            [0.041, 1.505, -0.077],
            [0.028, 1.502, -0.086],
            [0.0, 1.500, -0.089],
        ]
    k = np.array(rim)
    rx, ry, rz = PchipInterpolator(np.arange(len(k)), k)(np.linspace(0, len(k) - 1, 1401)).T
    select = (rz >= -0.045) if front else (rz < -0.014)
    rx, ry = rx[select], panel_height(ry, rz, front)[select]
    run = np.r_[0, np.cumsum(np.hypot(np.diff(rx), np.diff(ry)))]
    d, idx = cKDTree(np.c_[rx, ry]).query(np.c_[np.abs(x).ravel(), y.ravel()])
    return d.reshape(x.shape), run[idx].reshape(x.shape)


def trunk(sex, front, x, y):
    a = abs(x)
    waist = 1.10 if sex == "male" else 1.114
    base = 0.942 - 0.19 * smooth(0.105, 0.22, a)
    base -= 0.16 * line(y - waist - 0.009, 0.017)
    base -= 0.24 * line(a - 0.166, 0.045) * line(y - 1.312, 0.074)
    base -= 0.056 * line(y - 1.52, 0.08)
    s = a + 0.014 * np.sin(32 * y + 7 * x)
    for at, slope, reach in [
        (1.137, 0.084, 0.128),
        (1.176, -0.16, 0.11),
        (1.246, 0.26, 0.097),
        (1.291, 0.44, 0.073),
        (1.422, -0.59, 0.103),
        (1.469, -0.4, 0.093),
    ]:
        turn = y - at - (s - 0.12) * slope + 0.017 * np.sin(14 * x + at * 17.0)
        fold = line(turn, 0.009) - 0.66 * line(turn - 0.014, 0.012)
        base -= 0.119 * fold * line((a - 0.154), reach)
    for phase in [0.0, 2.4, 4.8]:
        tuck = a - (0.052 + phase * 0.013) + 0.019 * np.sin(phase + 9.0 * y + 8 * x)
        base -= 0.092 * (line(tuck, 0.006) - 0.68 * line(tuck + 0.011, 0.011)) * line(y - waist, 0.078)
    gather = y - 1.054 + 0.014 * np.sin(x * 27.0) - 0.009 * np.cos(x * 48.0)
    base -= 0.135 * (line(gather, 0.010) - 0.60 * line(gather - 0.012, 0.013)) * line(x, 0.145)
    base -= (
        0.09
        * (line(gather + 0.018, 0.008) - 0.62 * line(gather + 0.029, 0.009))
        * line(x - 0.067, 0.084)
    )
    # Shoulder yoke and long seams running into the sleeves.
    yoke = 1.424 if front else 1.397
    seam = y - yoke - (a - 0.135) * 0.40
    ridge = line(seam, 0.0021) - 0.44 * line(seam - 0.004, 0.0028)
    base -= (0.18 * ridge + 0.07 * smooth(-0.001, 0.001, seam)) * smooth(0.065, 0.106, a)
    base += 0.10 * line(seam + 0.004, 0.0011) * smooth(0.06, 0.10, a) * np.cos(800 * x)
    # Center front placket, with two crossed ties.
    if front:
        top = 1.395 if sex == "male" else 1.425
        bottom = top - 0.090
        h = y - bottom
        w = 0.018 + 0.008 * smooth(0.067, 0.117, h)
        edge = np.maximum(a - w, -h + 0.68 * a)
        band = smooth(0.002, -0.0005, edge) * smooth(0.138, 0.096, h)
        fold = (
            0.66
            - 0.28 * line(x, 0.0025)
            - 0.18 * line(edge + 0.001, 0.0016)
            + 0.22 * line(edge + 0.004, 0.001)
        )
        fold += 0.055 * np.cos(355 * x)
        base = base * (1 - band) + fold * band
    d, arc = collar(sex, front, x, y)
    base = trim(base, d, arc, 0.023)
    if front:
        for yc in [bottom + 0.035, bottom + 0.059, bottom + 0.083]:
            rivet = np.hypot(a - 0.012, y - yc)
            base -= 0.30 * line(rivet, 0.0046)
            base += 0.37 * line(rivet - 0.0031, 0.0011)
        for slope in [-1.0, 1.0]:
            for yc in [bottom + 0.047, bottom + 0.071]:
                chord = y - yc - slope * x
                limit = smooth(0.014, 0.010, a)
                base -= 0.32 * line(chord + 0.002, 0.0036) * limit
                base += 0.43 * line(chord, 0.0019) * limit
        base += 0.056 * line(y - 1.385, 0.042) * line(x, 0.112)
    return 0.882 + (base - 0.882) * smooth(0.189, 0.135, a)


CUFF = {"male": 0.717, "female": 0.727}


def sleeve(sex, x, theta):
    end = CUFF[sex]
    d = end - x
    run = (theta + np.pi) * 0.045
    base = 0.92 - 0.092 * smooth(0.30, 0.18, x)
    base -= 0.138 * line(d, 0.097)
    base -= 0.069 * line(x - 0.446, 0.066)
    base -= 0.094 * line(theta + 2.2, 0.72)
    for u, a, b in [
        (0.069, 0.013, 0.0),
        (0.105, 0.022, 1.0),
        (0.175, 0.025, 5.0),
        (0.25, 0.031, 2.0),
        (0.308, 0.024, 3.0),
        (0.381, 0.037, 1.4),
    ]:
        h = d - u - a * np.cos(theta + b) - 0.005 * np.sin(3 * theta)
        base -= (
            0.141
            * (line(h, 0.0072) - 0.83 * line(h - 0.012, 0.011))
            * (0.75 + 0.25 * np.sin(2 * theta + u * 20))
        )
    base -= 0.19 * line(d - 0.054, 0.004) - 0.09 * line(d - 0.064, 0.0044)
    # Cuff and narrow woven armhole seam.
    base = trim(base, np.abs(d - 0.017) + 0.003, run, 0.034)
    base -= 0.21 * line(d - 0.04, 0.002)
    base += 0.20 * line(d - 0.043, 0.0011)
    join = x - 0.246 - 0.014 * np.sin(theta)
    base -= 0.135 * line(join, 0.0027) - 0.074 * line(join + 0.005, 0.0023)
    return 0.882 + (base - 0.882) * smooth(0.222, 0.259, x)


def atlas(sex):
    j, i = np.mgrid[0:512, 0:512] + 0.5
    x = (i - 256) / 910.0
    y = 1.61 - j / 830.0
    top = np.hstack([trunk(sex, front, x, y) for front in (True, False)])
    j, i = np.mgrid[0:512, 0:1024] + 0.5
    bottom = sleeve(sex, 0.11 + i / 1500.0, ((j - 53) / 390.0 - 0.5) * TAU)
    value = np.vstack([top, bottom])
    j, i = np.mgrid[0:1024, 0:1024]
    woven = 0.009 * (np.sin(i * 2.34 + j * 0.17) + np.sin(j * 3.01 - i * 0.39)) + 0.006 * np.sin(
        0.49 * i + 0.07 * j
    )
    value += woven
    pic = np.round(np.clip(value, 0.0, 1.0) * 255).astype("uint8")
    ok, b = cv2.imencode(".png", pic, [cv2.IMWRITE_PNG_COMPRESSION, 9])
    if not ok:
        raise ValueError("Failed to encode the shirt atlas")
    return b.tobytes()


def charts(points, faces, sex):
    # Derive the cloth coordinates from the original rest pose. Each seam
    # duplicates the entire skinned vertex, leaving the surface continuous.
    c = points[faces].mean(1)
    which = np.where((np.abs(c[:, 0]) > 0.204) & (c[:, 1] > 1.22), 2, (c[:, 2] < -0.032).astype(int))
    x, y, z = points.T
    radius = np.abs(x)
    if sex == "male":
        mid_y = np.interp(radius, [0.20, 0.27, 0.44, 0.57, 0.70], [1.424, 1.432, 1.412, 1.417, 1.434])
        mid_z = -0.068
    else:
        mid_y = np.interp(radius, [0.20, 0.27, 0.44, 0.57, 0.70], [1.415, 1.422, 1.438, 1.441, 1.435])
        mid_z = -0.059
    theta = np.arctan2(z - mid_z, y - mid_y)
    turn = theta[faces]
    wrap = (which == 2) & (np.ptp(turn, axis=1) > np.pi)
    ids = np.broadcast_to(which[:, None], faces.shape).copy()
    ids[wrap] += turn[wrap] < 0
    keys, idx = np.unique(np.c_[faces.ravel(), ids.ravel()], axis=0, return_inverse=True)
    indices, k = keys.T
    hand = k >= 2
    xx, yy, zz = points[indices].T
    u = np.where(hand, (np.abs(xx) - 0.11) * 1500, 256 + k * 512 + xx * 910)
    vy = np.where(k == 0, panel_height(yy, zz, True), panel_height(yy, zz, False))
    v = np.where(
        hand,
        np.minimum(1018, 512 + 53 + 390 * (0.5 + theta[indices] / TAU + (k == 3))),
        (1.61 - vy) * 830,
    )
    uv = np.column_stack([u, v]) / 1024
    uv[~hand, 1] = np.minimum(505 / 1024, uv[~hand, 1])
    return indices, idx.ravel().astype("<u2"), uv.astype("<f4")


def split_junctions(points, faces):
    # At a T-junction the long edge on one panel passes over a vertex on
    # its neighbor. Bending opens the seam. Give the vertex to both sides.
    unique, ids = np.unique(points.round(7), axis=0, return_inverse=True)
    welded = ids[faces]
    edges = np.sort(welded[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2), axis=1)
    e, idx, count = np.unique(edges, axis=0, return_index=True, return_counts=True)
    border = e[count == 1]
    adj = {}
    for a, b in border:
        adj.setdefault(a, set()).add(b)
        adj.setdefault(b, set()).add(a)
    src = dict(zip(welded.ravel(), faces.ravel()))
    result = faces.copy()
    extra = []
    for (a, b), pos in zip(border, idx[count == 1]):
        for middle in adj[a] & adj[b]:
            high = unique[b] - unique[a]
            vec = unique[middle] - unique[a]
            if high @ high < 1.0e-8:
                continue
            fraction = (vec @ high) / (high @ high)
            if not 0.001 < fraction < 0.999 or np.linalg.norm(vec - fraction * high) > 3.0e-7:
                continue
            tri = pos // 3
            i, j, k = np.roll(faces[tri], -int(pos % 3))
            if not np.array_equal(faces[tri], result[tri]):
                continue
            result[tri] = [i, src[middle], k]
            extra.append([src[middle], j, k])
    return np.vstack([result, extra]) if extra else result


def cloth_fit(points, sex):
    # Ease the cap of the sleeve over the skin islands at the humerus seam.
    # Give the female shirt hem and the top of the belt the same clearance
    # from the skin. All UV duplicates receive the same displacement.
    x, y, z = points.T
    a = abs(x)
    cap = smooth(0.126, 0.18, a) * smooth(0.285, 0.205, a) * smooth(1.26, 1.36, y)
    axis = np.column_stack(
        [
            np.zeros_like(x),
            y - (1.424 if sex == "male" else 1.415),
            z + (0.058 if sex == "male" else 0.054),
        ]
    )
    radial = axis / np.maximum(0.03, np.linalg.norm(axis, axis=1, keepdims=True))
    fitted = points + 0.005 * cap[:, None] * radial
    if sex == "female":
        hem = smooth(1.063, 1.091, y) * smooth(1.138, 1.110, y)
        axis = np.column_stack([x, np.zeros_like(y), z - 0.02])
        radial = axis / np.maximum(0.06, np.linalg.norm(axis, axis=1, keepdims=True))
        reach = 0.0045 + 0.0045 * smooth(0.078, 0.026, a) * smooth(0.070, 0.095, z)
        fitted += (reach * hem)[:, None] * radial
    return fitted


def cloth_normals(points, normals, sex):
    # Apply the inverse transpose of the cloth adjustment to authored
    # normals, retaining the original smoothing groups across the new charts.
    active = (np.abs(points[:, 0]) > 0.126) & (np.abs(points[:, 0]) < 0.285) & (points[:, 1] > 1.26)
    if sex == "female":
        active |= (points[:, 1] > 1.063) & (points[:, 1] < 1.138)
    location = points[active].astype(float)
    step = 0.00001
    jacobian = np.stack(
        [
            (cloth_fit(location + d, sex) - cloth_fit(location - d, sex)) / (step * 2)
            for d in np.eye(3) * step
        ],
        axis=1,
    )
    directions = np.linalg.solve(jacobian, normals[active, :, None])[:, :, 0]
    fitted = normals.copy()
    fitted[active] = directions / np.linalg.norm(directions, axis=1, keepdims=True)
    return fitted
