"""Read the posed geometry recorded by tools/cape_fit/capture.gd.

All distances are meters. Poses are expressed in a frame that moves with
the spine. Longitude runs up the back then around the shoulder to the front.
"""

import ctypes as ct
import json
import os
from pathlib import Path
from functools import lru_cache

import numpy as np
from scipy.sparse import csr_matrix

CHORD = 0.158


def stage():
    return Path(os.environ["RL_CAPE_STAGE"])


def m4(x):
    return np.concatenate(
        [x, np.broadcast_to([0, 0, 0, 1], x.shape[:-2] + (1, 4))], axis=-2
    )


class Skin:
    def __init__(self, name, folder="base"):
        path = stage() / folder / (name + ".dat")
        with path.open("rb") as fd:

            def read(shape, dtype="<f4"):
                return np.fromfile(fd, dtype, np.prod(shape)).reshape(shape)

            n, nf, nj, stride = read((4,), "<i4")
            self.v = read((n, 3)).astype(float)
            self.normal = read((n, 3)).astype(float)
            self.uv = read((n, 2)).astype(float)
            self.j = read((n, stride), "<i4")
            self.w = read((n, stride)).astype(float)
            self.f = read((nf // 3, 3), "<i4")
            x = read((nj, 13))
            self.bone = x[:, 0].copy().view("<i4").astype(int)
            self.bind = m4(x[:, 1:].reshape(-1, 3, 4).astype(float))
            assert (self.bone >= 0).all() and not fd.read()
            assert self.w.shape == self.j.shape and self.w.sum(1).min() > 0.999

    def weighted_bind(self, ids):
        w = self.w[ids]
        j = self.j[ids]
        h = (
            self.bind[j]
            @ np.column_stack([self.v[ids], np.ones(len(ids))])[:, None, :, None]
        )[:, :, :, 0]
        return self.bone[j], h * w[:, :, None]

    def motion(self, poses, ids=None):
        if ids is None:
            ids = np.arange(len(self.v))
        j, h = self.weighted_bind(ids)
        rows = np.broadcast_to(np.arange(len(j))[:, None, None], h.shape).ravel()
        cols = (4 * j[:, :, None] + np.arange(4)).ravel()
        a = csr_matrix((h.ravel(), (rows, cols)), shape=(len(j), poses.shape[1] * 4))
        m = poses.transpose(1, 3, 0, 2).reshape(-1, len(poses) * 3)
        return (a @ m.astype("f8")).reshape(len(j), len(poses), 3).transpose(1, 0, 2)


@lru_cache
def rig(sex):
    info = json.loads((stage() / "base" / (sex + ".json")).read_text())
    rest = m4(np.asarray(info["rest"]).reshape(-1, 3, 4))
    return info["names"], rest


def frame(sex, id, actions="idle", step=1, slot="base"):
    names, _ = rig(sex)
    clips = [
        np.fromfile(stage() / slot / f"{sex}-{id}-{a}.bin", "<f").reshape(
            -1, len(names), 3, 4
        )[::step]
        for a in actions.split(",")
    ]
    src = np.vstack(clips).astype("f8")
    cape = Skin(f"{sex}-{id}-cape-0")
    spin = names.index("spine_03")
    inverse = np.linalg.inv(m4(src[:, spin]) @ cape.bind[12])
    return (inverse[:, None] @ m4(src))[:, :, :3]


def below_jaw(sex, positions):
    # Keep the nape up to the hairline, but stop at the throat in front.
    # Otherwise a turning chin registers as the shoulder on the other
    # side of the neck, lifting the draw correction over the lower face.
    names, rest = rig(sex)
    neck = rest[names.index("neck_01"), :3, 3]
    to_head = rest[names.index("Head"), :3, 3] - neck
    along = ((positions - neck) @ to_head) / (to_head @ to_head)
    limit = 1.509 if sex == "female" else 1.522
    return (positions[:, 1] < limit) & (along < 0.6)


def skin_targets(sex, id):
    prefix = f"{sex}-{id}-torso-" if id else f"{sex}-wardrobe_shirt-"
    names = [p.stem for p in sorted((stage() / "base").glob(prefix + "*.dat"))]
    if not names:
        raise ValueError(f"Missing captured torso {sex}-{id}")
    if not id:
        names.extend([sex + "-body-0", sex + "-wardrobe_belt-0"])
    return names


def angle(v, yc=1.345):
    return np.arctan2(v[..., 1] - yc, -v[..., 2])


def radius(v, yc=1.345):
    return np.hypot(v[..., 1] - yc, v[..., 2])


def clamp(x):
    return np.clip(x, 0, 1)


def blend(a, b, t):
    return a * (1 - t) + b * t


def fade(a, b, x):
    f = clamp((x - a) / (b - a))
    return f * f * (3 - 2 * f)


def vel(v, yc=1.345):
    return (
        v[:, 0],
        np.where(v[:, 1] < yc, v[:, 1] - yc, CHORD * angle(v, yc)),
        np.where(v[:, 1] < yc, -v[:, 2], radius(v, yc)),
    )


def point(x, s, r, yc=1.345):
    return np.stack(
        (
            x,
            np.where(s <= 0, yc + s, yc + r * np.sin(s / CHORD)),
            np.where(s <= 0, -r, -r * np.cos(s / CHORD)),
        ),
        1,
    )


def yc_of(sex):
    return 1.345 if sex == "male" else 1.307


def pose_palette(sex, id):
    source = Skin(f"{sex}-{id}-cape-0")
    poses = m4(frame(sex, id)[:, source.bone]) @ source.bind
    return poses.mean(0)


def closest(skin):
    t = np.argsort(-skin, axis=1)[:, :8]
    w = np.take_along_axis(skin, t, 1)
    w /= np.sum(w, axis=1)[:, None]
    return t, w


def _library():
    filename = "cape_depth.dll" if os.name == "nt" else "cape_depth.so"
    return stage().resolve() / filename


@lru_cache
def _contact_kernel():
    lib = ct.CDLL(str(_library()))
    lib.contact.argtypes = [ct.c_int] * 5 + [ct.c_double] + [ct.c_void_p] * 6
    lib.contact.restype = None
    return lib.contact


def pressure(panel, seams, body, faces, directions, gap):
    """Distance each posed triangle needs to move along its outward direction."""
    p = np.ascontiguousarray(panel, np.float64)
    idx = np.ascontiguousarray(seams, np.int32)
    targets = np.ascontiguousarray(body, np.float64)
    f = np.ascontiguousarray(faces, np.int32)
    axes = np.ascontiguousarray(directions, np.float64)
    for v, tri in ((p, idx), (targets, f)):
        if (
            v.ndim != 3
            or v.shape[-1] != 3
            or tri.ndim != 2
            or tri.shape[1] != 3
            or not len(tri)
            or tri.min() < 0
            or tri.max() >= v.shape[1]
            or not np.isfinite(v).all()
        ):
            raise ValueError("Invalid triangles for cape contact")
    out = np.zeros((len(p), len(idx)))
    if (
        len(p) != len(targets)
        or axes.shape != (*out.shape, 3)
        or not np.isfinite(axes).all()
        or gap < 0
        or not np.isfinite(gap)
    ):
        raise ValueError("Invalid contact samples")
    _contact_kernel()(
        len(p),
        p.shape[1],
        len(idx),
        targets.shape[1],
        len(f),
        gap,
        p.ctypes.data,
        idx.ctypes.data,
        targets.ctypes.data,
        f.ctypes.data,
        axes.ctypes.data,
        out.ctypes.data,
    )
    return out


def garment_patch(sex, item, poses, region):
    """Pose just the triangles under the cape. Moving arms may cross over a clasp.

    Assign triangles on the seams to the sleeve so a raised arm cannot pull
    the entire front of the garment off the chest.
    """
    names, _ = rig(sex)
    limbs = np.array(
        [key.startswith(("upperarm_", "lowerarm_", "hand_")) for key in names]
    )
    groups = []
    points = []
    start = 0
    for name in skin_targets(sex, item):
        sk = Skin(name)
        keep = (sk.v[:, 1] > 0.94) & (abs(sk.v[:, 0]) < 0.39)
        torso = np.sum(limbs[sk.bone[sk.j]] * sk.w, axis=1) < 0.49
        if "body-0" in name:
            keep &= below_jaw(sex, sk.v)
        faces = sk.f[keep[sk.f].all(1)]
        if region != "all":
            faces = faces[torso[faces].all(1) == (region == "torso")]
        if not len(faces):
            continue
        idx, f = np.unique(faces, return_inverse=True)
        groups.append(f.reshape(-1, 3) + start)
        points.append(sk.motion(poses, idx))
        start += len(idx)
    if not groups:
        raise ValueError(f"No {region} under cape {sex}-{item}")
    return np.concatenate(points, axis=1), np.vstack(groups)


def postures(sex, poses, count):
    return poses[posture_indices(sex, poses, count)]


def posture_indices(sex, poses, count):
    """Sample the largest remaining change of head, collar or upper arm in spine space."""
    if len(poses) <= count:
        return np.arange(len(poses))
    names, _ = rig(sex)
    bones = [
        names.index(k)
        for k in ("Head", "clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r")
    ]
    spine = names.index("spine_03")
    local = np.linalg.inv(m4(poses[:, [spine]])) @ m4(poses[:, bones])
    # Measure a rotation on a 10 cm lever.
    local[:, :, :3, :3] *= 0.10
    values = local.reshape(len(poses), -1)
    select = [0]
    distance = np.full(len(poses), np.inf)
    for _ in range(1, count):
        distance = np.minimum(distance, ((values - values[select[-1]]) ** 2).sum(-1))
        if distance.max() < 0.003**2:
            break
        select.append(distance.argmax())
    return np.asarray(select)


@lru_cache
def depth_kernel():
    lib = ct.CDLL(str(_library()))
    lib.depth.argtypes = [ct.c_int] * 5 + [ct.c_double] * 5 + [ct.c_void_p] * 4
    lib.depth.restype = None
    return lib.depth


class Contact:
    """One group of posed garment triangles, reused through a local fitting pass."""

    def __init__(self, sex, item, poses, region, joints, weights, faces, direction):
        self.surface = garment_patch(sex, item, poses, region)
        self.panel = Skin(f"{sex}-{item}-cape-0")
        self.panel.j, self.panel.w = joints, weights
        self.poses = poses
        self.active = np.arange(faces.min(), len(weights))
        self.faces = faces - self.active[0]
        # Transform differences, not absolute positions, to get the axis
        # of the search in each pose. Share one axis across each triangle.
        axes = self.move(direction) - self.move(np.zeros_like(direction))
        self.axes = axes[:, self.faces].mean(2)

    def move(self, points):
        self.panel.v = points.reshape(-1, 3)
        return self.panel.motion(self.poses, self.active)

    def check(self, shell, gap):
        return np.maximum(
            *[
                pressure(self.move(layer), self.faces, *self.surface, self.axes, gap)
                for layer in shell
            ]
        )


class View:
    """A garment depth atlas with parallel rays below the shoulder and radial rays above it."""

    def __init__(self, sex, step=0.005):
        self.yc = yc_of(sex)
        self.step = step
        self.x = np.arange(-round(0.30 / step), round(0.30 / step) + 1) * step
        self.s = np.arange(-round(0.52 / step), round(0.41 / step) + 1) * step

    def depth(self, V, f):
        if (
            V.ndim != 3
            or V.shape[-1] != 3
            or f.ndim != 2
            or f.shape[-1] != 3
            or np.min(f) < 0
            or np.max(f) >= V.shape[1]
            or not np.isfinite(V).all()
        ):
            raise ValueError("Invalid triangles for cape depth sampling")
        p = np.ascontiguousarray(V, np.float64)
        t = np.ascontiguousarray(f, np.int32)
        a = np.zeros((len(V), len(self.x), len(self.s)))
        b = np.ones_like(a)
        depth_kernel()(
            len(V),
            len(self.x),
            len(self.s),
            V.shape[1],
            len(f),
            CHORD,
            self.step,
            self.yc,
            self.x[0],
            self.s[0],
            p.ctypes.data,
            t.ctypes.data,
            a.ctypes.data,
            b.ctypes.data,
        )
        return a, b

    def outer(self, sex, id, mats, arms=True, head=True):
        names, _ = rig(sex)
        layers = []
        for name in skin_targets(sex, id):
            s = Skin(name)
            # Source straps and shoulder pads have independent coverage.
            limb = np.array(
                [
                    any(x in nm for x in ["upperarm", "lowerarm", "hand_"])
                    for nm in names
                ]
            )
            w = np.sum(limb[s.bone[s.j]] * s.w, axis=1)
            keep = (s.v[:, 1] > 0.67) & (abs(s.v[:, 0]) < 0.470)
            if not arms:
                keep &= w < 0.49
            if not head and "body-0" in name:
                keep &= below_jaw(sex, s.v)
            idx = np.flatnonzero(keep)
            k = np.full(len(s.v), -1, dtype=int)
            k[idx] = np.arange(len(idx))
            f = k[s.f]
            f = f[f.min(1) >= 0]
            if not len(f):
                continue
            V = s.motion(mats, idx)
            layers.append(self.depth(V, f)[0])
        return np.maximum.reduce(layers)
