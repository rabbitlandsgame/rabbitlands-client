"""Riding rat skeleton and authored in-place motion. See source.json for the coordinate system."""

import numpy as np
from scipy import sparse
from scipy.spatial.transform import Rotation

from riding_rat_mesh import smooth, unit


class Rat:
    """Bind-space pivots for four flexing legs, separate ears and a trailing tail."""

    def __init__(self, body, length, path, total):
        self.names = []
        self.parents = []
        self.pivots = []
        self.legs = []
        self.ears = []
        self.tail = []
        self.v = body
        self.length = length
        self.marks = np.linspace(0, total, 11)
        add = self.add
        self.root = add("root", -1, [0.0, 0.0, 0.0])
        self.hips = add("hips", self.root, [0, 0.825, -0.533])
        self.spine = add("spine", self.hips, [0, 1.028, 0.178])
        self.neck = add("neck", self.spine, [0, 1.085, 0.618])
        self.head = add("head", self.neck, [0.001, 1.264, 1.075])
        self.ears.append(add("ear_l", self.head, [0.295, 1.476, 1.108]))
        self.ears.append(add("ear_r", self.head, [-0.250, 1.533, 1.030]))
        for fore in (True, False):
            for side, sign in (("l", 1.0), ("r", -1.0)):
                prefix = ("front_" if fore else "hind_") + side + "_"
                if fore:
                    parent = self.spine
                    pivots = [
                        [0.337, 1.025, 0.655],
                        [0.343, 0.825, 0.656],
                        [0.357, 0.447, 0.442],
                        [0.369, 0.115, 0.682],
                    ]
                else:
                    parent = self.hips
                    pivots = [
                        [0.376, 0.848, -0.752],
                        [0.421, 0.557, -0.433],
                        [0.443, 0.299, -0.951],
                        [0.457, 0.109, -0.844],
                    ]
                limb = []
                for name, point in zip(("scapula" if fore else "thigh", "upper", "lower", "paw"), pivots):
                    point[0] *= sign
                    parent = add(prefix + name, parent, point)
                    limb.append(parent)
                self.legs.append(tuple(limb))
        parent = self.hips
        for i, point in enumerate(path(self.marks)):
            parent = add("tail_%02d" % (i + 1), parent, (point - [2.1, 0, 7]) * 0.0041)
            self.tail.append(parent)
        self.pivots = np.asarray(self.pivots)
        self.n = len(self.names)
        self.rest = self.pivots.copy()
        self.rest[1:] -= self.pivots[self.parents[1:]]

    def add(self, name, parent, pivot):
        self.names.append(name)
        self.parents.append(parent)
        self.pivots.append(pivot)
        return len(self.names) - 1

    def weights(self, graph, parts):
        """Diffuse influences on the surface with fixed toes, face and distal tail."""
        x, y, z = self.v.T
        weights = np.zeros((len(x), self.n))

        def over(bone, mask):
            weights[:] *= 1 - mask[:, None]
            weights[:, bone] += mask

        weights[:, self.hips] = 1.0
        over(self.spine, smooth(-0.655, 0.283, z))
        over(self.neck, smooth(0.256, 0.827, z + 0.33 * (y - 1.15)) * smooth(0.54, 1.05, y))
        over(self.head, smooth(0.630, 1.184, z + 0.20 * (y - 1.36)) * smooth(0.78, 1.115, y))
        for i, j in enumerate(self.ears):
            sign = 1.0 if i == 0 else -1.0
            push = x * sign + (0.066 if sign < 0 else 0)
            ear = smooth(0.198, 0.38, push + 0.5 * (y - 1.54)) * smooth(
                1.298, 1.59, y + 0.32 * (push - 0.26) - (0.049 if sign < 0 else 0.0)
            )
            ear *= smooth(0.775, 0.998, z) * smooth(1.37, 1.23, z)
            over(j, ear)
        for i, (a, j, h, w) in enumerate(self.legs):
            side = x if i % 2 == 0 else -x
            side_mask = smooth(0.11, 0.37, side)
            if i < 2:
                gate = smooth(0.032, 0.47, z) * smooth(1.236, 0.694, z)
                shoulder = smooth(1.297, 0.606, y)
                lower = smooth(0.706, 0.241, y + 0.106 * (z - 0.46))
                cuff = smooth(0.274, 0.099, y - 0.37 * np.maximum(0, z - 0.66))
                upper = smooth(0.996, 0.632, y)
            else:
                gate = smooth(0.182, -0.439, z) * smooth(-1.37, -0.976, z)
                shoulder = smooth(1.257, 0.727, y)
                lower = smooth(0.507, 0.203, y + 0.33 * (z + 0.885))
                cuff = smooth(0.242, 0.096, y - 0.38 * np.maximum(0, z + 0.818))
                upper = smooth(0.794, 0.375, y + 0.23 * (z + 0.555))
            gate = gate * side_mask * shoulder
            toe = (side > 0.16) & (y < 0.52) & (z > -1.2) & ((z > 0) if i < 2 else (z < 0))
            shank = smooth(0.086, 0.20, side) * smooth(0.70, 0.395, y)
            shank *= smooth(0.06, 0.374, z) if i < 2 else smooth(0.0, -0.45, z) * smooth(-1.33, -1.06, z)
            gate = np.maximum(gate, shank)
            local = np.array(
                [(1 - upper) * (1 - lower), upper * (1 - lower), lower * (1 - cuff), lower * cuff]
            ).T
            weights *= 1 - gate[:, None]
            weights[:, [a, j, h, w]] = gate[:, None] * local
            weights[toe & (y < 0.104)] = 0.0
            weights[toe & (y < 0.104), w] = 1.0
        strength = smooth(-1.126, -1.513, z) * smooth(0.978, 0.646, y)
        weights *= 1 - strength[:, None]
        for i, bone in enumerate(self.tail):
            weights[:, bone] = np.interp(self.length, self.marks, np.eye(len(self.marks))[i]) * strength
        # Screened diffusion on the welded, connected surface. A spatial
        # smoothing brush alone would link folded ankle, belly and knee.
        fixed_face = (z > 1.292) & (y > 1.135)
        rigid = fixed_face | (parts > 3)
        weights[rigid] = 0.0
        weights[rigid, self.head] = 1.0
        toe = (y < 0.11) & (abs(x) > 0.162) & (z > -1.21)
        lock = rigid | toe | (self.length > 85)
        src, dst = graph.nonzero()
        size = np.linalg.norm(self.v[dst] - self.v[src], axis=1)
        conductance = (0.062 / np.maximum(size, 0.006)) ** 1.75
        conductance *= np.where(np.maximum(z[src], z[dst]) > 1.0, 0.32, 1.0)
        lap = sparse.csgraph.laplacian(sparse.csr_matrix((conductance, (src, dst)), shape=graph.shape))
        eq = sparse.eye(len(x)) + 1.01 * lap
        free = ~lock
        weights[free] = sparse.linalg.spsolve(
            eq[free][:, free].tocsc(), weights[free] - eq[free][:, lock] @ weights[lock]
        )
        weights[weights < 0.0005] = 0.0
        weights[np.arange(len(x))[:, None], np.argsort(-weights, axis=1, kind="stable")[:, 8:]] = 0.0
        weights /= weights.sum(1)[:, None]
        # The fitted saddle should load the ribs rather than follow a passing
        # elbow. Transfer a little of the limb field to the torso along the
        # girths, respecting the original separation at the folded wrist.
        amount = (
            (1.0 - smooth(0.05, 0.48, z))
            * smooth(-0.553, -0.11, z)
            * smooth(0.225, 0.37, y)
            * smooth(1.38, 1.17, y)
        )
        limbs = weights[:, 7:23]
        share = limbs.sum(1)
        amount *= smooth(0.91, 0.33, share)
        weights[:, self.spine] += share * amount
        limbs *= 1 - amount[:, None]
        domain = (z > -0.72) & (z < 0.86) & (y > 0.225) & (y < 1.345)
        eq = sparse.eye(len(x)) + 0.8 * lap
        weights[domain] = sparse.linalg.spsolve(
            eq[domain][:, domain].tocsc(), weights[domain] - eq[domain][:, ~domain] @ weights[~domain]
        )
        weights[np.arange(len(x))[:, None], np.argsort(-weights, axis=1, kind="stable")[:, 8:]] = 0.0
        weights /= weights.sum(1)[:, None]
        return weights


PI = np.pi
TAU = PI * 2
# Duration, stride length, planted fraction, lift and phase per paw.
# Phase order follows the left and right forepaws, then the hind paws.
GAITS = {
    "Idle_A": (5.6, 0.0, 0.0, 0.0, (0, 0, 0, 0)),
    "Walk": (1.0, 1.15, 0.60, 0.108, (0.00, 0.50, 0.24, 0.74)),
    "Trot": (1.0, 2.55, 0.29, 0.156, (0.00, 0.50, 0.60, 0.10)),
    "Jog": (1.0, 3.22, 0.22, 0.155, (0.00, 0.105, 0.597, 0.487)),
}


def rot(angles):
    return Rotation.from_euler("xyz", angles, degrees=True).as_matrix()


def align(a, b):
    c = np.cross(a, b)
    return Rotation.from_quat(np.r_[c, np.linalg.norm(a) * np.linalg.norm(b) + a @ b]).as_matrix()


def joint(a, b, c, q, t, pole):
    # Solve two rigid links in a moving plane.
    ray = t - q
    dist = np.linalg.norm(ray)
    axis = ray / dist
    up = unit(pole - axis * (pole @ axis))
    u, v = np.linalg.norm(b - a), np.linalg.norm(c - b)
    if not abs(u - v) < dist < u + v:
        raise ValueError((dist, u + v, abs(u - v), q, t))
    along = (u * u - v * v + dist * dist) / (2 * dist)
    return q + axis * along + up * np.sqrt(max(0, u * u - along * along))


def track(rate, a, b):
    if a <= rate < b:
        return np.sin(PI * (rate - a) / (b - a)) ** 2
    return 0.0


def tap(t, c, w):
    return np.exp(-((((t - c + 0.5) % 1 - 0.5) / w) ** 2))


def step(t, length, duty, arc):
    # Uniform backwards velocity for the full stance, then brake, roll
    # over the wrist, swing through and decelerate into the next print.
    if t < duty:
        return length * (duty * 0.5 - t), 0.0, 0.0, 0.0
    r = (t - duty) / (1 - duty)
    dz = length * duty * (smooth(0, 1, r) - 0.5)
    dz -= length * (1 - duty) * (r * (1 - r) ** 15 - (1 - r) * r**15)
    s = np.sin(PI * r) ** 2
    return dz, arc * s, s, s * ((23.0 if arc < 0.14 else 31.0) - 56.0 * r)


def sample(body, clip, f):
    """Sample global joint frames at normalized phase f before the game applies combat."""
    duration, length, duty, high, offset = GAITS[clip]
    rest = body.pivots
    X = rest.copy()
    R = np.repeat(np.eye(3)[None], len(X), axis=0)

    def pose(j, angles):
        k = body.parents[j]
        X[j] = X[k] + R[k] @ body.rest[j]
        R[j] = R[k] @ rot(angles)

    tick = TAU * f
    fast = clip == "Jog"
    waiting = clip == "Idle_A"
    hips, spine, neck, head = body.hips, body.spine, body.neck, body.head
    if waiting:
        breath = np.sin(2 * tick) * 0.004 + np.sin(3 * tick) * 0.001
        X[hips] += [np.sin(tick) * 0.003, breath * 0.6, 0.0]
        glance = track(f, 0.024, 0.39) - 0.79 * track(f, 0.52, 0.94)
        sniff = tap(f, 0.440, 0.014) + 0.75 * tap(f, 0.484, 0.016) + 0.84 * tap(f, 0.846, 0.017)
        R[hips] = rot([0.046 * np.cos(2 * tick), 0.0, 0.17 * np.sin(tick)])
        pose(spine, [-0.15 * np.sin(2 * tick), 0.0, 0.0])
        pose(neck, [7.0 + 1.6 * np.sin(2 * tick) + 1.1 * sniff, 4.2 * glance, -1.45 * glance])
        pose(head, [6.8 - 0.85 * np.cos(3 * tick) - 2.7 * sniff, 5.2 * glance, -2.7 * glance])
        for i, bone in enumerate(body.ears):
            sign = 1.0 - 2.0 * i
            flick = (
                tap(f, 0.174 + i * 0.046, 0.019)
                + tap(f, 0.727 - i * 0.030, 0.012)
                + 0.6 * tap(f, 0.769 - i * 0.028, 0.012)
            )
            pose(
                bone,
                [
                    -10 * flick + 2.6 * glance * sign,
                    sign * (11.0 * flick + 1.9 * np.sin(2 * tick + 0.6 * i)),
                    sign * (-6.0 * flick + 2.2 * sniff),
                ],
            )
    else:
        amp, drop, roll = {
            "Walk": (0.010, 0.010, 0.92),
            "Trot": (0.023, 0.033, 1.35),
            "Jog": (0.023, 0.039, 1.05),
        }[clip]
        cycle = tick if fast else 2 * tick
        bob = -np.cos(cycle - 2.45 if fast else cycle - 2.1)
        X[hips] += [0.012 * np.sin(tick - 1.25), -drop + amp * bob, -0.014 * np.sin(cycle)]
        pitch = 1.72 * np.sin(tick - 0.74) if fast else -0.55 * np.cos(cycle + 0.23)
        R[hips] = rot([pitch, 0.64 * np.cos(tick), roll * np.sin(tick)])
        pose(spine, [-0.81 * pitch, -0.77 * np.cos(tick), -0.62 * roll * np.sin(tick)])
        pose(neck, [(12.7 if fast else 8.9) + 1.55 * np.sin(cycle - 0.3), -0.5 * np.sin(tick), 0.0])
        pose(head, [6.5 + 1.55 * np.cos(cycle - 0.74), 0.88 * np.sin(tick + 0.3), -0.7 * np.sin(tick)])
        for i, bone in enumerate(body.ears):
            sign = 1.0 - 2.0 * i
            pose(
                bone,
                [
                    (-18 if fast else -6) + 4.1 * np.sin(cycle - 2.0 - i * 0.5),
                    sign * 3.5,
                    sign * (-3.1 + 1.8 * np.sin(tick + 0.8 * i)),
                ],
            )
    for i, limb in enumerate(body.legs):
        fore = i < 2
        sign = 1.0 - 2.0 * (i % 2)
        a, b, h, w = limb
        foot = (f + offset[i]) % 1.0
        dz, dy, swing, angle = (0.0, 0.0, 0.0, 0.0) if waiting else step(foot, length, duty, high)
        target = rest[w] + [sign * 0.033 * swing, dy, dz]
        pose(a, [0.0, 0.0, 0.0])
        if fore:
            R[a] = rot([-37.0 * dz, 0.0, sign * 2.1 * swing])
            X[b] = X[a] + R[a] @ body.rest[b]
            X[h] = joint(*rest[[b, h, w]], X[b], target, np.array([sign * 0.038, 0.0, -1.0]))
            R[b] = align(body.rest[h], X[h] - X[b])
            R[h] = align(body.rest[w], target - X[h])
        else:
            R[h] = rot([-85.0 * dz - 12.0 * swing, 0.0, 0.0])
            X[h] = target - R[h] @ body.rest[w]
            X[b] = joint(*rest[[a, b, h]], X[a], X[h], np.array([sign * 0.046, 0.0, 1.0]))
            R[a] = align(body.rest[b], X[b] - X[a])
            R[b] = align(body.rest[h], X[h] - X[b])
        X[w] = target
        R[w] = rot([angle, sign * 4.0 * swing, 0.0])
    for i, j in enumerate(body.tail):
        # Lag travels outwards from the base. Counterbalance the trunk.
        drift = (2.2 if waiting else 3.7) * np.sin(tick - i * 0.65 - 0.81)
        pitch = (0.85 if waiting else 1.15) * np.cos(2 * tick - i * 0.53)
        pose(j, [pitch, drift, 0.0])
        if i == 0:
            R[j] = rot([pitch + (2.4 if fast else 0.0), drift, 0.0])
    return X, R
