"""Fit the original quiver loops in the wearer's local bind space.

Axes and attachment measurements refer to the imported quivers in catalog.json.
The loop coordinate t increases from the shoulder stud, over the chest and back
around the waist to the lower stud. All spatial distances are in meters.
"""

from dataclasses import dataclass

import numpy as np
from scipy.interpolate import CubicSpline
from scipy.ndimage import gaussian_filter1d, median_filter
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components


@dataclass(frozen=True)
class Loop:
    original: np.ndarray
    faces: np.ndarray
    fixed: np.ndarray
    along: np.ndarray
    across: np.ndarray
    depth: np.ndarray
    blend: np.ndarray
    t: np.ndarray
    radial_offset: np.ndarray
    side_axis: np.ndarray
    length: float
    scale: float
    stature: float
    shoulder_y: float
    pelvis_y: float


@dataclass(frozen=True)
class Pattern:
    width: float
    apex: float
    hip: float
    # How far along the case cross-section the leather starts to flex, and
    # how much of it can bend. Both pairs are ordered top, bottom.
    starts: tuple[float, float]
    spans: tuple[float, float]
    # Attachment position relative to the pelvis, then the end of the wrap.
    anchor: tuple[float, float, float]
    join: float
    # Case placement in a shirt, setback and pitch (radians) over a cape.
    inset: float
    setback: float
    pitch: float


# Keep these in visual ID order. In particular the wide Skirmisher case
# uses a different start for the leather than the narrow Bodkin case.
PATTERNS = {
    "basic": Pattern(
        0.89,
        0.195,
        0.754,
        (0.182, 0.176),
        (0.215, 0.300),
        (-0.054, 0.091, -0.286),
        0.890,
        0.077,
        0.078,
        0.143,
    ),
    "hunter": Pattern(
        0.72,
        0.194,
        0.807,
        (0.207, 0.186),
        (0.274, 0.186),
        (0.134, 0.156, -0.24),
        0.850,
        -0.008,
        0.083,
        0.145,
    ),
    "bodkin": Pattern(
        0.89,
        0.151,
        0.783,
        (0.180, 0.183),
        (0.200, 0.305),
        (-0.046, 0.092, -0.196),
        0.876,
        -0.010,
        0.083,
        0.135,
    ),
    "farshot": Pattern(
        1.0,
        0.152,
        0.800,
        (0.173, 0.172),
        (0.166, 0.188),
        (0.127, 0.133, -0.161),
        0.856,
        -0.011,
        0.112,
        0.174,
    ),
    "skirmisher": Pattern(
        0.74,
        0.187,
        0.787,
        (0.413, 0.370),
        (0.386, 0.354),
        (0.157, 0.213, -0.253),
        0.815,
        -0.013,
        0.088,
        0.140,
    ),
    "ember": Pattern(
        0.90,
        0.153,
        0.764,
        (0.21, 0.21),
        (0.220, 0.191),
        (-0.071, 0.081, -0.201),
        0.851,
        -0.005,
        0.087,
        0.150,
    ),
    "frost": Pattern(
        0.90,
        0.171,
        0.821,
        (0.219, 0.189),
        (0.334, 0.224),
        (0.132, 0.149, -0.228),
        0.879,
        -0.011,
        0.092,
        0.146,
    ),
    "arcane": Pattern(
        0.91,
        0.147,
        0.826,
        (0.206, 0.211),
        (0.332, 0.256),
        (0.072, 0.147, -0.161),
        0.890,
        -0.025,
        0.104,
        0.17,
    ),
}


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def fade(a, b, x):
    u = ((x - a) / (b - a)).clip(0, 1)
    return u * u * (3 - 2 * u)


def sections(loop):
    """Cut the source loop through edges to measure the leather between decorations."""
    t = loop.t
    k = loop.blend
    coords = np.stack((loop.radial_offset, loop.depth * loop.scale), axis=1)
    cols = loop.faces
    active = (k[cols].min(axis=1) > 0.998) & (np.ptp(t[cols], axis=1) < 0.27)
    slots = cols[active]
    edges = np.unique(
        np.sort(np.stack([slots, np.roll(slots, 1, axis=1)], -1).reshape(-1, 2), 1), axis=0
    )
    x0, x1 = edges.T
    res = []
    for ti in np.arange(0.056, 0.91, 0.004):
        mask = (t[x0] <= ti) != (t[x1] <= ti)
        a, b = x0[mask], x1[mask]
        if len(a) < 4:
            continue
        u = (ti - t[a]) / (t[b] - t[a])
        pts = coords[a] + u[:, None] * (coords[b] - coords[a])
        _, y = np.linalg.eigh(np.cov(pts.T))
        side = y[:, -1]
        out = np.array([-side[1], side[0]])
        mat = np.array([side, out]).T
        h = pts @ mat
        r = (h.max(0) + h.min(0)) * 0.5
        c = r @ mat.T
        res.append([ti, *c, *np.ptp(h, 0), np.arctan2(-side[1], side[0]), len(h)])
    if len(res) < 30:
        raise ValueError("Not enough sections to unwrap the strap")
    res = np.array(res)
    a = np.unwrap(res[:, 5] * 2) / 2
    a -= np.pi * np.floor(np.median(a) / np.pi)
    res[:, 5] = a
    return res


def band(loop, pattern):
    sec = sections(loop)
    t = loop.t
    xm, ym, roll = [
        np.interp(t, sec[:, 0], gaussian_filter1d(median_filter(sec[:, k], size=7), 4.7))
        for k in (1, 2, 5)
    ]
    h = loop.radial_offset - xm
    z = loop.scale * loop.depth - ym
    side = h * np.cos(roll) - z * np.sin(roll)
    out = h * np.sin(roll) + z * np.cos(roll)
    return side * pattern.width, out * 0.79


def frame(pattern, ts, loop):
    """Use a curved shoulder path to initialize the contact search on the body."""
    y = float(loop.shoulder_y)
    v = float(loop.stature)
    apex = pattern.apex
    hip = pattern.hip
    knots = [
        apex - 0.146,
        apex - 0.075,
        apex - 0.039,
        apex,
        apex + 0.044,
        apex + 0.086,
        (apex + 0.40) * 0.54,
        0.401,
        0.472,
        0.583,
        0.64,
        0.705,
        hip,
        hip + 0.047,
        hip + 0.123,
    ]
    shape = (
        np.array(
            [
                [-128, -38, -187],
                [-132, 9, -141],
                [-133, 31, -102],
                [-132, 43, -57],
                [-126, 37, -10],
                [-108, 10, 43],
                [-97, -45, 86],
                [-71, -107, 122],
                [-25, -166, 132],
                [66, -266, 122],
                [106, -303, 101],
                [142, -348, 58],
                [153, -393, -8],
                [141, -416, -80],
                [55, -457, -167],
            ]
        )
        * 0.001
    )
    p = CubicSpline(knots, shape, bc_type="natural")(ts)
    p = p * v + np.array([0, y, 0])
    ray = np.array(
        [
            [0.0, 0.32, -0.94],
            [-0.15, 0.75, -0.65],
            [-0.14, 0.90, -0.31],
            [-0.1, 1.0, 0.0],
            [-0.12, 0.91, 0.43],
            [-0.19, 0.65, 0.72],
            [-0.32, 0.45, 0.89],
            [-0.24, 0.18, 0.95],
            [-0.03, 0.014, 0.99],
            [0.22, 0.0, 0.95],
            [0.57, 0.0, 0.72],
            [0.81, 0.0, 0.53],
            [1.0, 0.0, 0.0],
            [0.74, 0.0, -0.67],
            [0.32, 0.0, -0.95],
        ]
    )
    outer = unit(CubicSpline(knots, ray, bc_type="natural")(ts))
    return p, outer


def refine(rig, line, ray, ts, v):
    # Intersect the body across both edges of the leather and the center line.
    tris = rig.positions[rig.faces]
    use = (
        (abs(tris[:, :, 0]).min(1) < 0.227 * v)
        & (tris[:, :, 1].min(1) < 1.55 * v)
        & (tris[:, :, 1].max(1) > 0.88 * v)
    )
    a, b, c = tris[use].transpose(1, 0, 2)
    ab, ac = b - a, c - a
    tangent = unit(np.gradient(line, axis=0))
    side = unit(np.cross(tangent, ray))
    shifts = []
    for t, p, axis, x in zip(ts, line, ray, side):
        if t < 0.086 or t > 0.824:
            shifts.append(0.0)
            continue
        pts = p + np.linspace(-0.022, 0.022, 5)[:, None] * v * x
        h = np.cross(axis, ac)
        den = (ab * h).sum(-1)
        den = np.where(abs(den) < 1.0e-10, np.inf, den)
        u = (pts @ h.T - (a * h).sum(-1)) / den
        q = np.cross(ab, axis)
        w = (pts @ q.T - (a * q).sum(-1)) / den
        g = np.cross(ab, ac)
        dist = (pts @ g.T - (a * g).sum(-1)) / den
        good = (u >= 0) & (w >= 0) & (u + w < 1) & (dist > -0.135 * v) & (dist < 0.096 * v)
        depths = np.max(np.where(good, dist, -np.inf), axis=1)
        shifts.append(
            np.clip(np.max(depths) + 0.014 * v, -0.051 * v, 0.065 * v)
            if np.isfinite(depths).any()
            else 0.0
        )
    shifts = np.array(shifts)
    main = gaussian_filter1d(shifts, 7.1)
    corrected = main + gaussian_filter1d(np.maximum(shifts - main, 0), 3) * 0.80
    return gaussian_filter1d(line + ray * corrected[:, None], 2.0, axis=0)


def groups(loop):
    v, idx = np.unique(loop.original.round(6), axis=0, return_inverse=True)
    idx = idx.reshape(-1)
    f = idx[loop.faces]
    m = coo_matrix(
        (np.ones(f.size), (f.ravel(), np.roll(f, 1, axis=1).ravel())), shape=(len(v), len(v))
    )
    return connected_components(m, directed=False)[1][idx]


def attachments(pattern, loop):
    k = loop.blend
    z = loop.t
    length = loop.length
    u, v = loop.along / length, loop.across / length
    area = fade(-0.140, 0.140, u)
    upper, lower = pattern.starts
    start = lower + (upper - lower) * area
    span_head, span_tail = pattern.spans
    span = span_tail + (span_head - span_tail) * area
    f = np.clip((v - start) / span, 0, 1)
    blend = np.minimum(k, f * 0.68 + 0.32 * f * f * (3 - 2 * f))
    # On Hunter's flatter loop a whole row of leather is nearly parallel
    # to the case. Keep the points at its chest buckle on the strap.
    if pattern is PATTERNS["hunter"]:
        blend = np.maximum(blend, k * fade(0.326, 0.42, z) * fade(0.78, 0.67, z))
    labels = groups(loop)
    for c in np.unique(labels):
        m = labels == c
        if v[m].max() < 0.289 or u[m].min() > 0.65:
            blend[m] = 0.0
    return blend, area, v - start


def lower_band(pattern, rig, loop, fit, under, side, thickness, offset):
    """Lay the continuous lower section around the waist to the case stud."""
    t = loop.t
    h = loop.stature
    female = rig.source_slug.endswith("female")
    y = loop.pelvis_y
    x0, dy, rear = pattern.anchor
    join = pattern.join
    anchor_z = rear + 0.013 * female + offset

    fraction = np.clip((t - 0.542) / (join - 0.542), 0, 1)
    # Start wrapping sooner on designs with a lower buckle.
    wraps = pattern.anchor[0] < 0.0
    twist = 0.05 if wraps else 0.0
    ramp = np.array([0.0, 0.155, 0.273, 0.390, 0.502, 0.617, 0.728, 0.825, 0.93, 1.0])
    back_x = 0.150 if wraps else 0.161
    frac = fraction + twist * np.sin(fraction * np.pi)
    # Upper and lower corners use the same thickness as the original strap.
    row = np.array(
        [
            [0.032, 0.314, 0.127],
            [0.081, 0.262, 0.118],
            [0.123, 0.206, 0.080],
            [0.154, 0.170, 0.026],
            [0.162, 0.151, -0.027],
            [0.153, 0.138, -0.089],
            [back_x - 0.010, 0.123, -0.134],
            [0.67 * back_x + 0.33 * x0, 0.46 * 0.123 + 0.54 * dy, (anchor_z - 0.123) * 0.52],
            [0.30 * back_x + 0.70 * x0, dy, (anchor_z * 0.86 - 0.02)],
            [x0, dy, anchor_z],
        ]
    )
    if under:
        row[4:9, 0] += [0.008, 0.052, 0.090, 0.080, 0.033]
        row[5:9, 2] = [-0.119, -0.213, -0.279, min(-0.278, anchor_z)]
    theta = np.array([1.42, 1.11, 0.72, 0.31, -0.06, -0.30, -0.62, -0.95, -1.26, -1.51])
    rad = np.stack([np.cos(theta), np.zeros(len(theta)), np.sin(theta)], axis=1)
    if not under and not wraps:
        rad[6:] = [1.0, 0.0, 0.0]
    curve = CubicSpline(ramp, row, bc_type="natural")
    point = curve(frac)
    point[:, 0] += 0.010 * fade(0.19, 0.385, frac) * fade(0.736, 0.483, frac)
    if pattern is PATTERNS["hunter"]:
        # Hunter's sparse side panels bridge the turn in long chords.
        point[:, 0] += 0.017 * fade(0.30, 0.51, frac) * fade(0.773, 0.552, frac)
        point[:, 2] += 0.039 * fade(0.111, 0.331, frac) * fade(0.64, 0.371, frac)
        point[:, 0] += 0.016 * fade(0.06, 0.33, frac) * fade(0.615, 0.35, frac)
    else:
        point[:, 2] += 0.008 * fade(0.0, 0.326, frac) * fade(0.62, 0.45, frac)
        point[:, 0] += 0.006 * fade(0.09, 0.31, frac) * fade(0.705, 0.37, frac)
    if pattern is PATTERNS["arcane"]:
        point[:, 2] -= 0.015 * fade(0.51, 0.72, frac)
    if under and pattern is PATTERNS["ember"]:
        # Allow the brass tip to turn outside the gathered fabric.
        point[:, 0] += 0.019 * fade(0.42, 0.62, frac) * fade(0.901, 0.68, frac)
        point[:, 2] -= 0.015 * fade(0.50, 0.68, frac) * fade(0.92, 0.74, frac)
    # Match each tab's own height as the strap returns to its fixture.
    point[:, 1] += (dy - 0.11) * 0.7 * fade(0.11, 0.75, frac) * fade(1.0, 0.735, frac)
    tangent = unit(curve(frac, 1))
    across = unit(np.cross(tangent, unit(CubicSpline(ramp, rad)(frac))))
    norm = unit(np.cross(across, tangent))
    warped = point * h + [0.0, y, 0.0] + across * side[:, None] + norm * thickness[:, None]
    # Keep the neutral fit over the chest.
    blend = fade(0.539, 0.63, t)
    return fit + (warped - fit) * blend[:, None]


def tension(points, cape, armor, loop, use):
    """Bound tension for all four combinations of quiver, cover and plate.

    Solve on welded source edges. A fully extended armor shape is added to
    *either* cape setting, so it must satisfy both sets of lengths at once.
    """
    src, idx, weld = np.unique(
        loop.original.round(6), axis=0, return_inverse=True, return_index=True
    )
    weld = weld.ravel()
    tri = weld[loop.faces]
    edges = np.unique(np.sort(tri[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2), axis=1), axis=0)
    active = use[idx] > 0.000001
    edge = edges[active[edges].any(1)]
    p = points[idx].copy()
    c = cape[idx].copy()
    h = armor[idx].copy()
    a, b = edge.T
    original = loop.scale * np.linalg.norm(src[a] - src[b], axis=1)
    rest = np.maximum(0.001, original)
    # Shortest curve is around the bare chest. The ends of the lower belt
    # have the least slack when both armor and a full cloak are fitted.
    outside = fade(0.56, 0.678, loop.t[idx][edge].min(1))
    inner = 3.77 * rest
    broad = rest * (3.78 + 1.064 * outside)
    pressed = rest * (3.89 + 1.476 * outside)
    # Keep the front of the leather identical on every variant.
    share = fade(0.057, 0.027, p[:, 2] / loop.stature)
    m = active * share
    weight = active * (0.20 + 0.80 * share)
    for iteration in range(310):
        adjustments = np.zeros((3, len(p), 3))
        count = np.zeros((3, len(p)))
        violations = 0
        for cap, suit in [(0, 0), (1, 0), (0, 1), (1, 1)]:
            limit = inner if not suit else (pressed if cap else broad)
            x = p + c * cap + h * suit
            diff = x[a] - x[b]
            length = np.sqrt(np.sum(diff * diff, axis=1))
            mask = length > limit + 0.00001
            if not mask.any():
                continue
            violations += mask.sum()
            u, v = a[mask], b[mask]
            strength = weight * (1.0 if not suit else 0.045)
            mobile = strength + (cap + suit) * m
            corr = diff[mask] * (1.0 - limit[mask] / length[mask])[:, None]
            corr /= (mobile[u] + mobile[v])[:, None]
            for j, leverage in [(0, strength), (1, m * cap), (2, m * suit)]:
                if (j == 1 and not cap) or (j == 2 and not suit):
                    continue
                np.add.at(adjustments[j], u, -corr * leverage[u, None])
                np.add.at(adjustments[j], v, corr * leverage[v, None])
                count[j] += np.bincount(np.r_[u, v], minlength=len(p))
        if not violations:
            break
        dp, dc, dh = 0.971 * adjustments / np.maximum(count[..., None], 1.0)
        p += dp
        c += dc
        h += dh
    c *= fade(0.057, 0.048, p[:, 2] / loop.stature)[:, None]
    h *= fade(0.057, 0.048, p[:, 2] / loop.stature)[:, None]
    return p[weld], c[weld], h[weld]


@dataclass
class FittedSling:
    points: np.ndarray
    joints: np.ndarray
    weights: np.ndarray
    strap: np.ndarray
    cape: np.ndarray
    armor: np.ndarray
    setback: float
    pitch: float


def fit_strap(name: str, rig, loop: Loop, cape_tilt: float = 0.0) -> FittedSling:
    """Return skin, positions and two additive offsets using the same seams."""
    pattern = PATTERNS[name]
    t, k, h = loop.t, loop.blend, loop.stature
    use, over, progress = attachments(pattern, loop)
    ts = np.linspace(0, 1, 241)
    p, r = frame(pattern, ts, loop)
    p = refine(rig, p, r, ts, h)
    high = fade(0.29, 0.17, ts)
    rise = (0.005 + 0.013 * high) * fade(0.29, 0.22, ts)
    p[:, 1] += (rise * 0.22 - 0.008 * fade(0.31, 0.233, ts)) * h
    male = rig.source_slug.endswith("_male")
    if male:
        p[:, 1] += 0.017 * h * fade(0.395, 0.284, ts) * fade(0.02, 0.13, ts)
        p[:, 2] += 0.009 * h * fade(0.163, 0.298, ts) * fade(0.452, 0.347, ts)
    else:
        p[:, 1] += 0.003 * h * fade(0.338, 0.24, ts)
        p[:, 2] -= 0.009 * h * fade(0.185, 0.307, ts) * fade(0.437, 0.33, ts)
    p[:, 2] += 0.0047 * h * fade(0.269, 0.420, ts) * fade(0.565, 0.49, ts)
    # Bring the bridge around the outside of the clavicle in a continuous turn.
    p[:, 1] -= 0.002 * h * fade(0.344, 0.29, ts) * fade(0.115, 0.237, ts)
    p[:, 0] -= 0.007 * h * fade(0.31, 0.22, ts)
    p[:, 2] -= h * (
        0.012 * fade(0.48, 0.345, ts) * fade(0.185, 0.274, ts)
        + 0.007 * fade(0.481, 0.61, ts) * fade(0.76, 0.682, ts)
    )
    cs = CubicSpline(ts, p)
    tangent = unit(cs(t, 1))
    d = unit(np.cross(tangent, CubicSpline(ts, r)(t)))
    n = unit(np.cross(d, tangent))
    a, b = band(loop, pattern)
    fit = cs(t) + d * a.clip(-0.052, 0.052)[:, None] + n * b.clip(-0.026, 0.028)[:, None]
    rear = fade(0.0, 0.115, t) * fade(0.972, 0.841, t)
    use *= rear
    fixed = loop.fixed.copy()
    dz = pattern.inset * h
    if pattern is PATTERNS["basic"]:
        # The studded tab on Basic extends a hand's width in front of the case.
        # Compress just the angle of the loose leather above its fastener.
        tab = fade(-0.137, -0.235, (fixed[:, 2] - 0.014 * (not male) * h) / h)
        fixed[:, 2] += tab * dz
    else:
        fixed[:, 2] += dz
    alpha = np.sin(np.pi * use)
    vdir = loop.side_axis
    interval = loop.length * loop.scale * progress
    out = (
        fixed
        + use[:, None] * (fit - fixed)
        - vdir * 0.71 * interval[:, None] * alpha[:, None] * (1.0 - use[:, None])
    )
    out[:, 1] += alpha * (over * 0.038 + 0.005) * h
    out[:, 2] -= alpha * ((1.0 - over) * 0.054 - 0.010) * h
    setback = pattern.setback - (0.017 if not male else 0.0)
    angle = pattern.pitch - (0.021 if not male else 0.0)
    if cape_tilt:
        # Preserve the catalog's extra clearance for a flared hem. Increase
        # the pitch about the top seam so the opening stays at the shoulder.
        extra = np.deg2rad(cape_tilt) - angle
        setback += 0.38 * np.sin(extra)
        angle = np.deg2rad(cape_tilt)
    pivot = np.array([0.0, loop.pelvis_y + 0.11 * h, -0.208 * h])
    R = np.array(
        [[1.0, 0.0, 0.0], [0.0, np.cos(angle), -np.sin(angle)], [0.0, np.sin(angle), np.cos(angle)]]
    )
    shift = (fixed - pivot) @ R.T + pivot - fixed
    shift[:, 2] -= h * setback
    if pattern is PATTERNS["basic"]:
        shift[:, 2] *= 0.72 + 0.28 * tab
    cap = out + (1.0 - use[:, None]) * shift
    lower = fade(0.54, 0.648, t) * (use > 0)
    waist = lower_band(pattern, rig, loop, fit, False, a, b, dz / h)
    heavy = lower_band(pattern, rig, loop, fit, True, a, b, dz / h - setback)
    # The lower attachment stays rigid at its stud.
    allow = np.minimum(k, fade(0.0, 0.073, progress))
    use += lower * (allow - use)
    out += (fixed + (waist - fixed) * allow[:, None] - out) * lower[:, None]
    point = fixed + shift
    cap += (point + (heavy - point) * allow[:, None] - cap) * lower[:, None]
    out[k == 0] = fixed[k == 0]
    rear_band = fade(0.59, 0.684, t) + fade(0.5, 0.38, t)
    cap_delta = (cap - out) * (fade(0.056, 0.01, out[:, 2]) * rear_band)[:, None]
    cap_delta[use == 0] = shift[use == 0]
    wanted = ["pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r"]
    j, w = rig.weights_for(p, wanted)
    ww = np.zeros((len(p), len(rig.joint_names)))
    np.add.at(ww, (np.arange(len(p))[:, None], j), w)
    ww = gaussian_filter1d(ww, 7.7, axis=0)
    cw = np.maximum(CubicSpline(ts, ww)(t), 0.0)
    # The chest follows the wearer. By the time the lower band passes
    # the hip, rotate it with the case so a bow draw cannot pull it through
    # the gathered back of the cape.
    body = fade(0.075, 0.174, t) * fade(0.72, 0.62, t)
    cw *= body[:, None]
    cw[:, rig.joint_names.index("spine_03")] += 1.0 - body
    m = cw * use[:, None]
    m[:, rig.joint_names.index("spine_03")] += 1.0 - use
    _, ii, inv = np.unique(loop.original.round(6), axis=0, return_index=True, return_inverse=True)
    inv = inv.ravel()
    out, m, cap_delta = out[ii][inv], m[ii][inv], cap_delta[ii][inv]
    j = m.argsort(1)[:, -4:]
    w = np.take_along_axis(m, j, axis=1)
    roll = fade(0.40, 0.88, use) * fade(0.01, -0.115, out[:, 2] / h) * fade(0.27, 0.18, t)
    cap_delta[:, 1] += h * roll * 0.019
    cap_delta[:, 2] -= h * roll * 0.016
    offset = cap_delta * fade(0.056, 0.01, out[:, 2])[:, None]
    # Full plate moves the rigid case another 107 mm. Ease the offset
    # along the shoulder and around the waist, leaving the chest neutral.
    roof = fade(0.082, 0.127, t) * fade(0.344, 0.171, t)
    case = fade(-0.026, -0.194, out[:, 2] / h)
    loose = fade(0.01, 0.85, use)
    cover = 1.0 - (1.0 - case) * loose
    opening = fade(0.056, 0.004, out[:, 2] / h)
    down = fade(1.284, 1.130, out[:, 1] / h)
    armor = np.column_stack(
        (0.082 * down * (1.0 - cover), 0.059 * roof * loose * (1.0 - case * 0.198), -0.107 * cover)
    )
    armor[:, 2] -= 0.045 * roof * loose * (1.0 - case)
    if pattern is PATTERNS["hunter"]:
        armor[:, 0] += 0.033 * down * (1.0 - cover) * fade(0.01, -0.032, out[:, 2] / h)
    armor *= opening[:, None] * h
    armor = armor[ii][inv]
    out, offset, armor = tension(out, offset, armor, loop, use)
    return FittedSling(
        points=out,
        joints=j,
        weights=w / w.sum(1, keepdims=True),
        strap=use,
        cape=offset,
        armor=armor,
        setback=setback * h,
        pitch=np.rad2deg(angle),
    )
