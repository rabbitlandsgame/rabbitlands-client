"""Re-cut the fused fingers and short wrists on the 77-joint Human bodies.

Measurements in millimeters relative to the wrist, mirrored across the
character. +X faces the palm, +Y runs toward the fingers and +Z toward
the thumb. Sections follow the joint centers and reference hand profiles.
"""

import numpy as np

import equipment_authoring as ea


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True).clip(min=1e-12)


def ease(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3 - 2 * t)


FINGERS = ["index", "middle", "ring", "pinky", "thumb"]
SECTIONS = 12
CIRCLE = np.arange(SECTIONS) * np.pi / 6
# Knuckle, pad, and distal joint sections measured along each bone.
# Offsets from the center of the joint, cross-section and pigment band.
# An extra row either side of each fold carries the change in direction.
ROWS = [
    (1, -9.2, 0.965, 0.642),
    (1, -4.5, 1.018, 0.602),
    (1, 0, 1.055, 0.557),
    (1, 4.0, 0.977, 0.518),
    (1, 9.0, 0.93, 0.469),
    (2, -7.0, 0.90, 0.353),
    (2, -3.0, 0.945, 0.308),
    (2, 0, 0.953, 0.277),
    (2, 3.0, 0.89, 0.245),
]


class HandCut:
    def __init__(self, names, inv, sex, side):
        self.p = []
        self.uv = []
        self.w = []
        self.f = []
        self.groups = {}
        self.sex = sex
        self.scale = 1.0 if sex == "male" else 0.925
        self.sign = s = 1 if side == "l" else -1
        self.h = names.index("hand_" + side)
        self.a = names.index("lowerarm_" + side)
        self.n = len(names)
        self.joints = np.array(
            [
                [names.index(k + "_" + i + "_" + side) for i in ("01", "02", "03", "04_leaf")]
                for k in FINGERS
            ]
        )
        self.bind = np.linalg.inv(inv[self.h])
        self.ref = (inv[self.h] @ np.linalg.inv(inv[self.joints]))[:, :, :3, 3] * [
            s * 1000,
            1000,
            1000,
        ]

    def put(self, v, w, u):
        self.p.append(v)
        self.w.append(w)
        self.uv.append(u)
        return len(self.p) - 1

    def between(self, a, b, t):
        w = np.zeros(self.n)
        w[a] = 1 - t
        w[b] += t
        return w

    def bridge(self, lower, upper, omit=()):
        for i in range(len(lower)):
            if i in omit:
                continue
            j = (i + 1) % len(lower)
            a, b, c, d = lower[i], lower[j], upper[j], upper[i]
            p = self.p
            if np.linalg.norm(p[a] - p[c]) < np.linalg.norm(p[b] - p[d]):
                self.f.extend([(a, b, c), (c, d, a)])
            else:
                self.f.extend([(a, b, d), (b, c, d)])

    def palm(self):
        # Joint section, depth, breadth, offset to center the palm, wrist
        # weight. The wrist continues under both the shirt and armor cuffs.
        # Cross sections reference both sleeve openings. The shirt ends
        # about 32 mm behind the male wrist and 22 mm behind the female wrist.
        # Move the blend toward the forearm ahead of the hidden end.
        sections = [
            (-108, 11, 14, 3, 2, 0),
            (-81, 22.5, 26.8, 3, 2, 0),
            (-58, 25.8, 31, 2, 2, 0.006),
            (-33, 24.5, 30, 1.4, 1, 0.085),
            (-17, 23.5, 30.5, 0.5, 0, 0.247),
            (-6, 22.3, 31, 0, 0.5, 0.41),
            (4, 21.5, 33, 1, 2, 0.56),
            (22, 22.3, 38, 1.2, 4, 0.81),
            (43, 22.3, 44, 1.0, 7, 0.986),
            (62, 20, 47, 1, 8, 1),
            (78, 17.6, 48, 1, 8, 1),
            (90, 15.8, 49, 2, 8, 1),
        ]
        rings = []
        for row, (y, rx, rz, xc, zc, g) in enumerate(sections):
            ring = []
            for i in range(36):
                t = i * np.pi / 18.0
                # A gently arched back with pads for the thumb and little finger.
                x, z = np.sin(t), np.cos(t)
                spread = ease((y + 5) / 68.0)
                fullness = 0.99 - 0.38 * spread
                xc0 = xc + (2.7 * z * z - 2.5) * spread
                dx = rx * (0.93 + 0.07 * self.scale) * np.sign(x) * abs(x) ** fullness
                dz = rz * (0.58 + 0.42 * self.scale) * np.sign(z) * abs(z) ** (0.98 - 0.12 * spread)
                dx += ease((x - 0.25) / 0.42) * spread * (6.5 * z * z - 0.75)
                dx += ease((x - 0.16) / 0.48) * np.exp(-(((y - 37) / 26) ** 2)) * max(z, 0) * 9
                if x < 0:
                    zc1 = zc + dz
                    spread0 = ease((y + 3) / 93.0)
                    t = np.array([44.0, 20.0, -4.0, -27.0]) * (0.58 + 0.42 * spread0) + np.array(
                        [-4.0, 1.0, 3.0, 4.0]
                    ) * (1 - spread0)
                    peaks = np.exp(-(((zc1 - t) / (3.1 + 2.2 * spread0)) ** 2))
                    dx += (0.76 - 2.55 * peaks.sum()) * ease((y + 18) / 52)
                if row == 10:
                    dx -= ease((x - 0.14) / 0.5) * (0.8 + 0.95 * z * z)
                if row == 9:
                    dx -= ease((x - 0.15) / 0.47) * (0.9 + 0.8 * z * z)
                if y < 0:
                    zc0 = ((-4 * self.sign if self.sex == "male" else 4.5) - zc) * ease((-y + 6) / 51)
                    dx *= 1.0 - 0.059 * ease((-y - 6) / 28) if self.sex == "female" else 1.0
                    dz *= 1.0 - 0.06 * ease((-y - 6) / 28) if self.sex == "female" else 1.0
                else:
                    zc0 = 0.0
                p = np.array([xc0 + dx, y, zc + zc0 + dz])
                w = self.between(self.a, self.h, g)
                if row in (6, 7, 8, 9) and i in (0, 1, 2, 3, 4, 35):
                    gain = [0.09, 0.52, 0.57, 0.19][row - 6] * [0.7, 1.0, 0.83, 0.47, 0.12, 0.1][
                        i if i != 35 else 5
                    ]
                    w *= 1 - gain
                    w[self.joints[4, 0]] = gain
                if row > 9:
                    which = int(np.clip((min(i, 36 - i) - 1.2) // 4, 0, 3))
                    gain = [0.028, 0.155][row - 10]
                    w = self.between(self.h, self.joints[which, 0], gain)
                ring.append(self.put(p, w, (0.5 + 0.5 * x, 0.97 - 0.12 * ease((y - 13) / 82))))
            if row:
                self.bridge(rings[-1], ring, range(3) if row in (6, 7, 8) else ())
            rings.append(ring)
        # Boundary of the three-by-three patch left for the thumb.
        socket = [
            rings[r + 5][i]
            for i, r in [
                (3, 1),
                (3, 2),
                (3, 3),
                (2, 3),
                (1, 3),
                (0, 3),
                (0, 2),
                (0, 1),
                (0, 0),
                (1, 0),
                (2, 0),
                (3, 0),
            ]
        ]
        return rings[-1], socket

    def knuckles(self, palm):
        """Share the webs at the base of each pair of fingers."""
        joins = []
        mids = [44, 20, -4, -27]
        for k in range(4):
            ring = []
            for i, t in enumerate(CIRCLE):
                if k and i in [11, 0, 1]:
                    ring.append(joins[k - 1][{11: 7, 0: 6, 1: 5}[i]])
                    continue
                x, z = np.sin(t), np.cos(t)
                shared = k < 3 and i in [5, 6, 7]
                w = np.zeros(self.n)
                y = self.ref[k, 0, 1]
                if shared:
                    dx = 4 + x * 14
                    dz = 0.5 * (mids[k] + mids[k + 1])
                    y = 0.5 * (y + self.ref[k + 1, 0, 1]) + [-1.0, 2.0, 0][i - 5]
                    w[self.joints[k : k + 2, 0]] = [0.19, 0.26, 0.21][i - 5]
                else:
                    dx = 2.6 + x * (12.4 if x > 0 else 16.4) * self.scale + 0.9 * (k in (0, 3))
                    dz = mids[k] + z * (11.8 if k < 3 else 10.7) * self.scale
                    y += 2 + 1.6 * x
                    w[self.joints[k, 0]] = 0.51 - 0.08 * x
                w[self.h] = 1.0 - w.sum()
                ring.append(self.put(np.array([dx, y, dz]), w, (0.5 + 0.5 * x, 0.784)))
            joins.append(ring)
        bottom = [joins[0][0], joins[0][1]]
        for ring in joins:
            bottom += ring[2:6]
        bottom += joins[3][6:8]
        for ring in reversed(joins):
            bottom += ring[8:12]
        assert len(bottom) == len(palm)
        self.bridge(palm, bottom)
        return joins

    def digit(self, k, section):
        """Retain the joint order including the unweighted terminal leaf."""
        is_thumb = k == 4
        bones = self.joints[k]
        _, b, c, _ = self.ref[k]
        axis = unit(c - b)
        u = unit(np.cross(axis, [0, 0, 1]))
        if is_thumb:
            across = unit(np.cross(axis, [0, 1, 0])) * -1
        else:
            across = unit(np.cross(u, axis))
        pad = unit(np.cross(axis, across))
        girth = [10.88, 11.05, 10.5, 9.4, 13.45][k] * self.scale
        length = np.linalg.norm(c - b)
        # Terminal pulp ends before the helper joint at each tip.
        end = [20.0, 17.6, 16.0, 12.0, 21.0][k] * self.scale
        # Bridge, pads, hinge rings, rounded nail bed and cap.
        rows = [
            (1, -23.0, 1.11, 0.719),
            (1, -15.0, 1.0, 0.691),
            *ROWS,
            (2, 0.38 * end, 0.88, 0.18),
            (2, 0.62 * end, 0.85, 0.118),
            (2, 0.82 * end, 0.689, 0.069),
            (2, 0.95 * end, 0.39, 0.025),
        ]
        if is_thumb:
            rows = [
                (1, -25.0, 1.21, 0.768),
                (1, -16.0, 1.13, 0.701),
                *ROWS,
                (2, 0.38 * end, 0.90, 0.18),
                (2, 0.62 * end, 0.9, 0.118),
                (2, 0.82 * end, 0.729, 0.069),
                (2, 0.95 * end, 0.435, 0.025),
            ]
        pstart = len(self.p)
        for r, (bone, offset, mult, band) in enumerate(rows):
            ring = []
            dt = offset if bone == 1 else offset + length
            center = b + dt * axis
            if not is_thumb:
                # Follow the reference finger fan into the narrower tips.
                center[2] = [46, 21, -5, -29][k] + dt * [0.065, 0.011, -0.02, -0.046][k]
                center[0] += [-0.3, 1, 1.2, 0.25][k]
            direction = CIRCLE if not is_thumb else CIRCLE - np.pi / 12
            for i, t in enumerate(direction):
                x, z = np.sin(t), np.cos(t)
                # Softer pulp, flatter nail beds on the back of the finger.
                depth = (1.0 if x >= 0 else 0.94) * mult
                if dt > length + 2:
                    depth *= 1.0 + (0.14 if x > 0 else -0.065)
                if x < 0 and r in (3, 4, 8, 9):
                    depth *= 1 + 0.06 * abs(x)
                if x > 0 and r in (4, 9):
                    depth *= 1 - 0.095 * abs(x)
                y_off = 0
                if r == 0 and not is_thumb:
                    y_off = 2.7 if k == 3 else 0.0
                point = (
                    center
                    + girth * (pad * depth * np.sign(x) * abs(x) ** 0.92 + across * z * mult)
                    + axis * y_off
                )
                if is_thumb and r < 2:
                    # Curve the thumb into the web and support the index side
                    # of the palm all the way up to the knuckle.
                    section0 = self.p[section[i]]
                    point = point * (0.55 if r == 0 else 0.72) + section0 * (0.45 if r == 0 else 0.28)
                    web = max(0, x) ** 0.85
                    heel = max(0, z) ** 0.8
                    point += np.array(
                        [9.2 * web + 9.7 * heel, 0.1 * web - 0.6, 4.1 * web - 6.5 * heel]
                    ) * (1.0 if r == 0 else 0.78)
                if is_thumb and 2 <= r <= 5:
                    toward = max(0.0, z + 0.3 * x)
                    point += np.array([1.2, -0.6, -3.9]) * toward * [1, 0.72, 0.4, 0.13][r - 2]
                # The inside of a bent finger needs a broader transition.
                # A short ramp folds the pad through itself at a right angle.
                span = 0.5 * (1.0 + x) * girth
                t0 = ease(0.5 + offset / (23 + 2.1 * span if bone == 1 else 20 + 2.4 * span))
                if r < 2 and not is_thumb:
                    alpha = 0.73 if r == 0 else 0.92
                    w = self.between(self.h, bones[0], alpha)
                elif r < 2:
                    w = self.between(self.h, bones[0], 0.56 if r == 0 else 0.84)
                else:
                    w = self.between(bones[bone - 1], bones[bone], t0)
                ring.append(self.put(point, w, (0.5 + 0.5 * x, band)))
            self.bridge(section, ring)
            section = ring
        tip = self.put(
            center + axis * (end - offset) + pad * 0.7,
            self.between(bones[1], bones[2], 1.0),
            (0.5, 0),
        )
        for i in range(12):
            self.f.append((section[i - 1], section[i], tip))
        self.groups[k] = np.arange(pstart, len(self.p))

    def soften(self, p, f, used):
        # Round the thenar pad, wrist and knuckle transitions.
        e = np.unique(f[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2), axis=0)
        joint = (used >= self.groups[4][0]) & (used < self.groups[4][0] + 24)
        palm = used < self.groups[0][0]
        m = np.where(palm, 0.28, 0.108)
        m = np.where(joint, 0.55, m)
        m[used < 36] = 0
        m[(used >= self.groups[4][0] + 24) & (used < self.groups[4][0] + 60)] = 0.205
        for _ in range(3):
            d = np.linalg.norm(p[e[:, 0]] - p[e[:, 1]], axis=1)
            area = 1 / np.maximum(3.0, d) ** 1.5
            t = np.zeros_like(p)
            np.add.at(t, e[:, 0], p[e[:, 1]] * area[:, None])
            q = t / np.bincount(e[:, 0], area)[:, None]
            p = p + (q - p) * m[:, None]
        # Taper the thenar pad out before the flexion crease at the base of the fingers.
        row, arc = np.divmod(used, 36)
        gain = np.interp(row, [5, 6, 7, 8, 9], [0, 3.2, 17.5, 16.3, 0])
        swell = gain * np.exp(-(((arc - 6.20) / 4.41) ** 2))
        p[:, 0] += swell
        p[:, 2] -= 0.13 * swell
        return p

    def build(self):
        palm, socket = self.palm()
        roots = self.knuckles(palm)
        for k, opening in enumerate(roots + [socket]):
            self.digit(k, opening)
        p = np.array(self.p)
        w = np.array(self.w)
        f = np.array(self.f)
        uv = np.array(self.uv)
        # Small swatches sampled on the two existing skin atlases.
        # Keep the chart in the primary UVs. The High head owns UV2.
        if self.sex == "male":
            uv = np.array([0.5459, 0.7197]) + 0.04 * (uv - 0.5)
        else:
            uv = np.array([0.0693, 0.5469]) + 0.04 * (uv - 0.5)
        used, back = np.unique(f, return_inverse=True)
        p = p[used]
        fc = back.reshape(-1, 3)
        p = self.soften(p, fc, used)
        p = (p * [self.sign, 1, 1]) @ self.bind[:3, :3].T / 1000 + self.bind[:3, 3]
        f = back.reshape(-1, 3)
        if self.sign < 0:
            f = f[:, ::-1]
        return p, f, w[used], uv[used]


def append_skin(out, doc, blob, sex):
    """Store the fitted body with the wardrobe and reuse the live skin material.

    All non-hand triangles keep the original attributes and slot numbers.
    This preserves the authored head cut, neck join and skin dye mapping.
    """
    node = next(n for n in doc["nodes"] if n.get("name") == "body")
    prim = doc["meshes"][node["mesh"]]["primitives"][0]
    skin = doc["skins"][node["skin"]]
    names = [doc["nodes"][i]["name"] for i in skin["joints"]]
    inv = (
        ea.accessor_array(doc, blob, skin["inverseBindMatrices"])
        .reshape(-1, 4, 4)
        .transpose(0, 2, 1)
        .astype("f8")
    )
    src = {k: ea.accessor_array(doc, blob, a) for k, a in prim["attributes"].items()}
    f = ea.accessor_array(doc, blob, prim["indices"]).reshape(-1, 3).astype(int)
    hand = np.abs(src["POSITION"][f, 0]) > 0.63
    if np.any(hand != hand[:, 0, None]):
        raise ValueError("Unexpected connection to the torso")
    hand = hand[:, 0]
    used, back = np.unique(f[~hand], return_inverse=True)
    f[~hand] = back.reshape(-1, 3)
    attributes = {k: [v[used]] for k, v in src.items()}
    offset = len(used)
    replacement = []
    for side in ("l", "r"):
        c = HandCut(names, inv, sex, side)
        p, faces, weights, uv = c.build()
        a, b, d = p[faces].transpose(1, 0, 2)
        normal = np.zeros_like(p)
        np.add.at(normal, faces, np.cross(b - a, d - a)[:, None])
        j = np.argsort(-weights, kind="stable", axis=1)[:, :4]
        w = np.take_along_axis(weights, j, axis=1)
        if np.min(w.sum(1)) < 0.99999:
            raise ValueError("Too many influences")
        w /= w.sum(1, keepdims=True)
        attributes["POSITION"].append(p)
        attributes["NORMAL"].append(unit(normal))
        attributes["TEXCOORD_0"].append(uv)
        attributes["JOINTS_0"].append(j)
        attributes["WEIGHTS_0"].append(w)
        replacement.append(faces + offset)
        offset += len(p)
    # Keep the position of each face and neck triangle in the head cut list.
    extra = np.vstack(replacement)
    f[hand] = extra[: hand.sum()]
    f = np.vstack([f, extra[hand.sum() :]])
    if offset >= 65536:
        raise ValueError("Expected a 16-bit Human skin")
    indices = out.accessor(f.astype("<u2").reshape(-1), "SCALAR", target=34963)
    fitted = {}
    for key, rows in attributes.items():
        values = np.vstack(rows).astype(src[key].dtype)
        kind = doc["accessors"][prim["attributes"][key]]["type"]
        fitted[key] = out.accessor(values, kind, target=34962, bounds=key == "POSITION")
    name = "fitted_skin"
    part = dict(attributes=fitted, indices=indices, material=len(out.doc["materials"]))
    out.doc["nodes"][out.doc["scenes"][0]["nodes"][0]]["children"].append(len(out.doc["nodes"]))
    out.doc["nodes"].append(dict(node, name=name, mesh=len(out.doc["meshes"])))
    out.doc["meshes"].append(dict(name=name, primitives=[part]))
    out.doc["materials"].append(dict(name=doc["materials"][prim["material"]]["name"]))
