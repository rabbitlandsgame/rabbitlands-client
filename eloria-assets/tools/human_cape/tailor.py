"""Fit the existing cape cut and yoke, then construct the three skinned surfaces."""

from functools import lru_cache

import numpy as np
from scipy.interpolate import PchipInterpolator, RegularGridInterpolator
from scipy.ndimage import (
    distance_transform_edt,
    gaussian_filter as gf,
    gaussian_filter1d as gf1,
    maximum_filter,
    map_coordinates,
)
from scipy.sparse import csr_matrix
from scipy.spatial import cKDTree

from capture import (
    CHORD,
    Contact,
    postures,
    Skin,
    View,
    blend,
    closest,
    fade,
    frame,
    m4,
    point,
    pose_palette,
    skin_targets,
    stage,
    vel,
    yc_of,
)


NECK_WIDTH = 0.265


def neck_lift(sex, u, stations):
    # Begin the lift at the start of the shoulder curve. Starting inside
    # the flat nape changes the triangle diagonals on only one body.
    if sex == "female":
        return stations + 0.014 * fade(0.024, 0.145, stations) * fade(
            0.70, NECK_WIDTH, abs(u)
        )
    return stations


def geometry(sex, id):
    layers = [Skin(f"{sex}-{id}-cape-{k}") for k in range(3)]
    v = np.vstack([s.v for s in layers])
    w = np.vstack(
        [(s.w[:, :, None] * (s.j[:, :, None] == np.arange(17))).sum(1) for s in layers]
    )
    return v, w


def skinning(v, weights):
    x, y, z = v.T
    curtain = np.zeros_like(weights)
    cloth = weights[:, :12].sum(1)
    # Ease into the first cape control under the shoulder blades.
    curtain[:, :12] = (
        weights[:, :12]
        / np.maximum(1.0e-8, cloth[:, None])
        * fade(1.406, 1.126, y)[:, None]
    )
    take = 1.0 - curtain[:, :12].sum(1)
    neck = take * 0.117 * fade(1.393, 1.520, y) * fade(0.137, 0.037, abs(x))
    head = take * 0.16 * fade(1.43, 1.505, y) * fade(0.144, 0.062, abs(x))
    clav = (
        (take - head - neck) * 0.73 * fade(1.336, 1.503, y) * fade(0.038, 0.149, abs(x))
    )
    curtain[:, 12] = take - neck - clav - head
    curtain[:, 16] = head
    curtain[:, 13] = clav * (x > 0)
    curtain[:, 14] = clav * (x < 0)
    curtain[:, 15] = neck
    j, w = closest(curtain)
    return j, w


@lru_cache()
def pattern(armor):
    # Keep the width, the rounded low point and the overall swing of the source cut.
    sex = "male"
    id = 184 if armor else 0
    v, w = geometry(sex, id)
    _, i = np.unique(np.round(v, 5), axis=0, return_index=True)
    v = v[i]
    w = w[i]
    w = w / w.sum(1)[:, None]
    h = np.arange(0.39, 1.445, 0.04)
    widths = [np.percentile(np.abs(v[abs(v[:, 1] - a) < 0.064, 0]), 99) for a in h]
    width = PchipInterpolator(
        np.r_[0.26, 0.33, h, 1.51, 1.62],
        np.r_[0.354, 0.39, gf1(widths, 1.0), 0.167, 0.157],
    )
    u0 = np.linspace(-1, 1, 37)
    s0 = np.r_[
        np.linspace(-1.063, -0.252, 25, endpoint=False),
        np.linspace(-0.252, -0.014, 11, endpoint=False),
        np.linspace(-0.014, 0.322, 27),
    ]
    u, s = np.meshgrid(u0, s0)
    s[0] += 0.074 * u[0] ** 2
    y = 1.345 + s + 0.074 * u**2 * fade(-0.864, -1.063, s)
    y[0] -= 0.074 * u[0] ** 2
    # Follow the long curve over each shoulder with more samples than
    # the short spans across the nape and the tips of the front tabs.
    # Leave the spacing and silhouette of the free drape unchanged.
    u += 0.078 * np.sin(2.0 * np.pi * u) * fade(0.015, 0.28, s)
    # Map material stations to the source collar and the surface below it.
    H = np.where(s < 0, y, 1.345 + 0.20 * np.sin(np.minimum(s / 0.322 * 1.35, 1.36)))
    U = np.abs(u)
    # Scoop the nape below the head's turn and take the shoulder seam
    # around the collar, so a raised bow never draws the braid up the jaw.
    # Bring the middle of the braid up to the base of the collar. Leave
    # a little more room for a high cuirass than for the shirt.
    nape = 0.123 if armor else 0.132
    top = (
        nape + (0.344 - nape) * fade(NECK_WIDTH, 0.759, U) - 0.028 * fade(0.81, 1.0, U)
    )
    S = np.where(s >= 0, s * top / 0.322, y - 1.345)
    X = u * width(H)
    X *= 1.0 + 0.015 * fade(-0.09, 0.14, S) - 0.157 * fade(0.134, 0.367, S)
    X += (0.042 - 0.016 * fade(0.60, 1.0, U)) * u * fade(0.001, 0.170, S)
    # Transfer the authored skin to the repaired fabric, averaging across seams.
    d, k = cKDTree(v[:, 0:2]).query(np.column_stack([X.flat, H.flat]), k=32)
    sig = np.maximum(0.029, d[:, 3:4] * 0.82)
    prob = np.exp(-0.5 * (d / sig) ** 2)
    prob /= prob.sum(1, keepdims=True)
    W = np.einsum("ij,ijk->ik", prob, w[k])
    W = gf(W.reshape((*u.shape, 17)), (0.85, 0.85, 0)).reshape(-1, 17)
    j, wt = skinning(np.column_stack([X.flat, H.flat, H.flat]), W)
    return u, s, X, H, S, j, wt, width


def support(sex, id):
    step = 0.005
    shot = View(sex, step)
    M = frame(sex, id, "idle,walk,run,combat_idle", 4)
    rear = shot.outer(sex, id, M, False, False)
    # Mirror across the spine and fit an envelope across the left and right sides.
    side = np.maximum(rear, rear[:, ::-1])
    shoulders = shot.outer(sex, id, M[:4], True, False).max(0)
    shoulders = np.maximum(shoulders, shoulders[::-1])
    idle = np.maximum(
        side[:4].max(0), shoulders * fade(-0.235, -0.075, shot.s)[None, :]
    )
    moving = np.percentile(side, 85, axis=0)
    envelope = np.maximum(idle, (moving + idle) * 0.50) * 0.66 + idle * 0.34
    mask = envelope == 0
    envelope = envelope[
        tuple(distance_transform_edt(mask, return_distances=False, return_indices=True))
    ]
    env = gf(maximum_filter(envelope, size=(4, 4)), (3.15, 2.45))
    across, up = np.meshgrid(shot.x, shot.s, indexing="ij")
    margin = blend(0.013, 0.0045, fade(0.087, 0.218, up))
    # Carry the widest back reach down past the waist.
    limit = np.max(
        np.where(
            (up < 0.12) & (up > -0.266), env * np.cos(np.maximum(0, up) / CHORD), 0
        ),
        axis=1,
    )
    limit = gf1(maximum_filter(limit, size=25), 3.5)
    rearline = limit[:, None] - 0.016 * fade(0.0, -0.295, up)
    env = np.maximum(env, blend(rearline, env, fade(0.0, 0.135, up)))
    env = gf(env, (1.8, 2.0))
    full = maximum_filter(idle, size=(3, 4))
    env = np.maximum(env, gf(full, (1.05, 1.25)))
    return RegularGridInterpolator((shot.x, shot.s), env + margin)


def unit(a):
    return a / np.maximum(1.0e-9, np.linalg.norm(a, axis=-1, keepdims=True))


def quads(a, b, c, d, flip=None):
    # Split along the shorter arc as each side of the collar wraps forward.
    # A uniform diagonal doubles back over the neckline on one shoulder.
    # Keep the front face clockwise for Godot, in both the pressure test and
    # the real garment. The original cut keeps its own topology.
    if flip is None:
        first = np.stack([a, b, c], 1)
        second = np.stack([b, d, c], 1)
    else:
        first = np.stack([a, b, np.where(flip, d, c)], 1)
        second = np.stack([np.where(flip, a, b), d, c], 1)
    return np.vstack([first, second])


def collar_diagonals(stations):
    return (stations[1:, 1:] < stations[1:, :-1]) & (stations[1:, 1:] > 0)


def support_pass(P, grid, O, active, size, gap, flip=None, shares=None):
    rows, cols = size
    # Rasterize the visible side of this layer, sampling between garment vertices.
    i = np.arange(rows * cols, dtype=int).reshape(size)[:-1, :-1].ravel()
    if flip is not None:
        flip = flip.ravel()[i >= active[0]]
    k = i[i >= active[0]] - active[0]
    faces = quads(k, k + 1, k + cols, k + cols + 1, flip)
    C, _ = grid.depth(P, faces)
    a, b, c = np.nonzero((C > 0) & (O > 0) & (O + gap > C))
    parts = len(shares[0]) if shares is not None else 1
    out = np.zeros((parts, rows * cols))
    # Distribute the response over the supporting patch to preserve the folds.
    if len(a):
        locations = point(grid.x[b], grid.s[c], C[a, b, c], grid.yc)
        e = np.clip(O[a, b, c] + gap - C[a, b, c], 0, 0.028)
        for t in np.unique(a):
            pick = a == t
            d, idx = cKDTree(P[t]).query(locations[pick], k=4)
            load = e[pick, None] * fade(0.029, 0.009, d)
            if shares is None:
                np.maximum.at(out[0], active[idx], load)
            else:
                for part, fraction in zip(out, shares[t]):
                    np.maximum.at(part, active[idx], load * fraction)
    return out.reshape(size if shares is None else (parts, *size))


def safety(sex, id, outer, j, w, S):
    grid = View(sex, 0.005)
    M = frame(sex, id, "idle,walk,run,combat_idle,attack_primary,attack_secondary", 4)
    M = np.vstack(
        [
            M,
            frame(sex, id, "attack_primary,attack_secondary", 2, "melee"),
            frame(sex, id, "run", 4, "bow"),
        ]
    )
    O = grid.outer(sex, id, M, False, False)
    O[:4] = grid.outer(sex, id, M[:4], True, False)
    # A hand or elbow may swing past the drape. Only the back, neck and shoulders support it.
    off = np.stack(
        [np.zeros_like(S), np.sin(S.clip(0) / CHORD), -np.cos(S.clip(0) / CHORD)], -1
    )
    layer = Skin(f"{sex}-{id}-cape-0")
    layer.j = j
    layer.w = w
    step = grid.step
    total = np.zeros_like(S)
    active = np.nonzero(S.ravel() > -0.39)[0]
    enlarged = maximum_filter(O, (1, 3, 3))
    grd = gf(enlarged, (0, 0.6, 0.6)) * 0.24 + O * 0.76
    T = np.broadcast_to(np.arange(len(M))[:, None], (len(M), len(active)))
    for it in range(3):
        layer.v = (outer + off * total[..., None]).reshape(-1, 3)
        P = layer.motion(M, active)
        x, s, r = [b.reshape(T.shape) for b in vel(P.reshape(-1, 3), grid.yc)]
        O1 = map_coordinates(
            grd, [T, (x - grid.x[0]) / step, (s - grid.s[0]) / step], order=1
        )
        short = (O1 - r).clip(-0.042, 0.042)
        want = 0.001 + 0.004 * fade(0.283, 0.151, S)
        deficit = np.zeros(S.size)
        deficit[active] = np.max(short, axis=0) + want.ravel()[active]
        d = deficit.reshape(S.shape)
        d = np.maximum(0.0, d)
        d = np.maximum(d, 0.45 * d[:, ::-1])
        mx = maximum_filter(d, size=(3, 3))
        move = gf(0.77 * d + 0.23 * mx, (1.38, 1.08))
        total += move * (1.04 if it == 0 else 0.90) * fade(-0.39, -0.229, S)
        total = np.minimum(total, 0.039)
    for it in range(2):
        layer.v = (outer + off * total[..., None]).reshape(-1, 3)
        P = layer.motion(M, active)
        loss = support_pass(P, grid, O, active, S.shape, 0.003)
        lift = gf(maximum_filter(loss, (3, 3)), (1.28, 1.13))
        total += lift * fade(-0.39, -0.225, S)
    return outer + off * total[..., None]


def shoulder_skin(sex, id, J, W, S, X, target):
    # Reduce slip on the pins by regressing the local surface's motion against
    # the existing shoulder, neck and spine palette, with a smooth neutral prior.
    selected = S.ravel() > 0.0001
    layer = Skin(f"{sex}-{id}-cape-0")
    poses = np.vstack(
        [
            frame(
                sex, id, "idle,walk,run,combat_idle,attack_primary,attack_secondary", 4
            ),
            frame(sex, id, "combat_idle,attack_primary,attack_secondary", 3, "melee"),
            frame(sex, id, "ranged_draw,ranged_hold,ranged_attack", 3, "draw"),
        ]
    )
    pressed = target.reshape(-1, 3)[selected]
    targets = []
    for name in skin_targets(sex, id):
        source = Skin(name)
        ids = np.flatnonzero(
            (source.v[:, 1] > 1.178)
            & (abs(source.v[:, 0]) < 0.392)
            & (source.v[:, 2] > -0.307)
        )
        if len(ids) < 3:
            continue
        p = source.motion(poses, ids)
        faces = np.full(len(source.v), -1, dtype=int)
        faces[ids] = np.arange(len(ids))
        f = faces[source.f]
        f = f[np.min(f, 1) >= 0]
        # Densify only sparse metal shoulder and neckline triangles.
        if len(f) < 10000:
            t = p[:, f].mean(2)
            e = np.unique(
                np.sort(
                    np.concatenate([f[:, [0, 1]], f[:, [0, 2]], f[:, [1, 2]]]), axis=1
                ),
                axis=0,
            )
            e = e[np.linalg.norm(p[0, e[:, 0]] - p[0, e[:, 1]], axis=1) > 0.015]
            p = np.concatenate([p, t, p[:, e].mean(2)], axis=1)
        targets.append(p)
    body = np.concatenate(targets, axis=1)
    ref = body[:4].mean(0)
    d, idx = cKDTree(ref).query(pressed, k=18)
    prob = np.exp(-0.5 * (d**2 - d[:, :1] ** 2) / (0.014**2))
    prob /= prob.sum(1, keepdims=True)
    delta = body - ref
    # sparse correspondence transposed for all motion samples
    mat = csr_matrix(
        (prob.ravel(), (np.repeat(np.arange(len(d)), d.shape[1]), idx.ravel())),
        shape=(len(d), len(ref)),
    )
    movement = (mat @ delta.transpose(1, 0, 2).reshape(len(ref), -1)).reshape(
        len(d), len(poses), 3
    )
    source = m4(poses[:, layer.bone]) @ layer.bind
    source = source @ np.linalg.inv(source[:4].mean(0))
    mask = X.ravel()[selected] > 0
    yoke = [13, 14, 15, 16]
    differences = (
        np.einsum(
            "tkij,vj->vtki",
            source[:, yoke, :3],
            np.column_stack((pressed, np.ones(len(pressed)))),
        )
        - pressed[:, None, None, :]
    )
    differences[:, :, 1, :] = np.where(
        mask[:, None, None], differences[:, :, 0, :], differences[:, :, 1, :]
    )
    A = differences[:, :, 1:, :].transpose(0, 1, 3, 2).reshape(len(d), -1, 3)
    prior = np.column_stack(
        [(W[selected] * np.isin(J[selected], b)).sum(1) for b in [[13, 14], 15, 16]]
    )
    ridge = len(poses) * 0.013**2
    lhs = A.transpose(0, 2, 1) @ A + np.eye(3) * ridge
    rhs = (
        A.transpose(0, 2, 1) @ movement.reshape(len(d), -1, 1)
        + ridge * prior[..., None]
    )
    co = np.linalg.solve(lhs, rhs)[..., 0]
    co = np.clip(co, 0, [0.95, 0.48, 0.49])
    for _ in range(5):
        for k, hi in enumerate([0.95, 0.48, 0.49]):
            co[:, k] = np.clip(
                co[:, k] + (rhs[:, k, 0] - (lhs[:, k] * co).sum(-1)) / lhs[:, k, k],
                0.0,
                hi,
            )
        co /= np.maximum(1.0, co.sum(1))[:, None]
    grid = np.zeros((*S.shape, 3))
    grid.reshape(-1, 3)[selected] = co
    fit = gf((grid + grid[:, ::-1]) * 0.50, (1.68, 1.37, 0)).reshape(-1, 3)[selected]
    fit[:, 0] *= fade(0.021, 0.098, abs(X.ravel()[selected]))
    coeff = blend(prior, fit, (fade(0.04, 0.147, S.ravel()[selected]) * 0.99)[:, None])
    values = np.zeros((len(J), 17))
    np.put_along_axis(values, J, W, 1)
    i = np.flatnonzero(selected)
    values[i, 13] = coeff[:, 0] * mask
    values[i, 14] = coeff[:, 0] * ~mask
    values[i, 15:17] = coeff[:, 1:]
    values[i, 12] = np.clip(1.0 - values[i, :12].sum(1) - coeff.sum(1), 0.0, 1.0)
    return closest(values)


def seating(sex, id, outer, j, w, S):
    # Test separately from the first drape. Include the frames between the keys
    # and the shoulder raises of a shield, cut, draw and release.
    M = np.vstack(
        [
            frame(
                sex, id, "idle,walk,run,combat_idle,attack_primary,attack_secondary", 1
            ),
            frame(sex, id, "attack_primary,attack_secondary", 1, "melee"),
            frame(sex, id, "idle,walk,run,combat_idle", 4, "melee"),
        ]
    )
    g = View(sex, 0.004)
    O = g.outer(sex, id, M, False, False)
    O[:16] = g.outer(sex, id, M[:16], True, False)
    off = np.stack(
        [np.zeros_like(S), np.sin(S.clip(0) / CHORD), -np.cos(S.clip(0) / CHORD)], -1
    )
    layer = Skin(f"{sex}-{id}-cape-0")
    layer.j = j
    layer.w = w
    active = np.flatnonzero(S.ravel() > -0.375)
    total = np.zeros_like(S)
    T = np.broadcast_to(np.arange(len(M))[:, None], (len(M), len(active)))
    layer.v = outer.reshape(-1, 3)
    P = layer.motion(M, active)
    x, s, r = [b.reshape(T.shape) for b in vel(P.reshape(-1, 3), g.yc)]
    depth = map_coordinates(
        O, [T, (x - g.x[0]) / g.step, (s - g.s[0]) / g.step], order=1
    )
    short = np.max((depth - r), axis=0)
    weight = fade(0.181, 0.312, S)
    room = np.zeros_like(S)
    room.ravel()[active] = np.clip(-short - 0.004, 0, 0.018)
    reduce = gf(room, (1.35, 1.22)) * weight
    total -= reduce * 0.93
    for it in range(3):
        layer.v = (outer + off * total[..., None]).reshape(-1, 3)
        P = layer.motion(M, active)
        lift = support_pass(P, g, O, active, S.shape, 0.0033)
        smooth = gf(maximum_filter(lift, (3, 3)), (1.34, 1.04))
        total += (smooth * 0.95 + lift * 0.12) * fade(-0.37, -0.236, S)
    return outer + off * total[..., None]


def clearance(sex, id, outer, j, w, S):
    # On an archer the drawing shoulder rises and rotates forward as the
    # bow arm opens. Solve a continuous additional correction for that aim.
    M = frame(sex, id, "ranged_draw,ranged_hold,ranged_attack", 1, "draw")
    g = View(sex, 0.004)
    O = g.outer(sex, id, M, False, False)
    off = np.stack(
        [np.zeros_like(S), np.sin(S.clip(0) / CHORD), -np.cos(S.clip(0) / CHORD)], -1
    )
    layer = Skin(f"{sex}-{id}-cape-0")
    layer.j = j
    layer.w = w
    active = np.flatnonzero(S.ravel() > -0.38)
    total = np.zeros_like(S)
    for it in range(4):
        layer.v = (outer + off * total[..., None]).reshape(-1, 3)
        P = layer.motion(M, active)
        lift = support_pass(P, g, O, active, S.shape, 0.0036)
        if lift.max() < 0.00025:
            break
        smooth = gf(maximum_filter(lift, (3, 3)), (1.65, 1.42))
        total += (smooth * 1.09 + lift * 0.08) * fade(-0.38, -0.248, S)
    return outer + off * total[..., None]


def fastening(sex, item, outer, joints, weights, u, s, stations):
    """Seat the two clasps after the moving shoulder envelopes are known.

    Work along the angular coordinate of the *posed* cloth. A single offset
    in model space moves a pin through the breastplate when a collar is high.
    Keep about one lining thickness between the outside and its support.
    """
    view = View(sex, 0.0025)
    poses = frame(sex, item, "idle,walk,run,combat_idle")
    support = view.outer(sex, item, poses, False, False)
    support[:16] = view.outer(sex, item, poses[:16], True, False)
    shell = Skin(f"{sex}-{item}-cape-0")
    shell.j, shell.w = joints, weights
    active = np.flatnonzero(s.ravel() > 0.084)
    times = np.broadcast_to(np.arange(len(poses))[:, None], (len(poses), len(active)))
    bind = np.einsum("ij,ijkl->ikl", weights, pose_palette(sex, item)[joints])
    inverse = np.linalg.inv(bind[:, :3, :3])
    posed = np.einsum(
        "vij,vj->vi",
        bind[:, :3],
        np.column_stack([outer.reshape(-1, 3), np.ones(u.size)]),
    )
    x, angle, radius = [v.reshape(stations.shape) for v in vel(posed, view.yc)]
    # Allow the clasp to sit on the chest, clear of the standing collar.
    # The narrower shoulder needs a wider turn. Dimensions are measured
    # along the projected shoulder arc, in meters.
    if sex == "female":
        tab, spread, start, end = 0.039, 0.026, 0.55, 0.85
    else:
        tab, spread, start, end = 0.047, 0.019, 0.562, 0.815
    if not item:
        tab, spread, start, end = (
            0.073 - 0.037 * fade(0.827, 1.0, abs(u)),
            -0.018 - 0.026 * fade(1.0, 0.65, abs(u)),
            0.39,
            0.60,
        )
    extend = fade(0.137, 0.309, stations) * fade(start, end, abs(u))
    angle += np.minimum(tab * extend, np.maximum(0.0, 0.403 - angle))
    x += np.sign(x) * spread * extend
    falloff = fade(0.175, 0.30, stations) * fade(0.34, 0.685, abs(u))
    pull = np.zeros_like(stations)

    def project(offset):
        coords = point(x.ravel(), angle.ravel(), (radius - offset).ravel(), view.yc)
        home = np.einsum("vij,vj->vi", inverse, coords - bind[:, :3, 3]).reshape(
            outer.shape
        )
        return np.where((s > 0.04)[..., None], home, outer)

    total = np.zeros_like(stations)
    panel = project(total)
    for iteration in range(6):
        shell.v = finish(panel, joints, weights, u, s)[0].reshape(-1, 3)
        moved = shell.motion(poses, active)
        across, along, depth = [
            a.reshape(times.shape) for a in vel(moved.reshape(-1, 3), view.yc)
        ]
        gap = depth - map_coordinates(
            support,
            [times, (across - view.x[0]) / view.step, (along - view.s[0]) / view.step],
            order=1,
        )
        ease = np.minimum(np.min(gap, axis=0) + 0.0007, np.mean(gap[:16], axis=0))
        pull.ravel()[active] = np.clip(ease - 0.0038, -0.011, 0.015)
        change = gf(pull * falloff, (0.95, 0.9))
        if iteration > 0:
            pressure = support_pass(
                moved, view, support, active, stations.shape, 0.0022
            )
            change -= gf(pressure, (0.95, 0.85)) * falloff * 0.5
        total = gf(np.clip(total + 0.85 * change, -0.019, 0.057), (0.55, 0.55))
        panel = project(total)
    panel = blend(panel, gf(panel, (1.22, 1.2, 0)), falloff[..., None] * 0.61)
    notch = fade(0.053, 0.18, stations) * fade(0.685, 0.44, abs(u))
    return blend(panel, gf(panel, (1.1, 1.2, 0)), notch[..., None] * 0.90)


@lru_cache()
def activity_clips():
    # Derive the action list from the first garment. Missing captures on any
    # other outfit will then fail the bake instead of changing its envelope.
    names = sorted(
        p.stem.removeprefix("male-0-")
        for p in (stage() / "activity").glob("male-0-*.bin")
    )
    if len(names) != 31:
        raise ValueError("Incomplete activity captures")
    return names


def smooth_stress(outer, stations):
    """Ease sharply bent pairs of triangles near the trim without flattening the long folds."""
    a, b, c, d = outer[:-1, :-1], outer[:-1, 1:], outer[1:, :-1], outer[1:, 1:]

    def cosine(first, second):
        return (unit(first) * unit(second)).sum(-1)

    flip = collar_diagonals(stations)[..., None]
    first = unit(np.where(flip, np.cross(a - b, d - b), np.cross(c - a, b - a)))
    second = unit(np.where(flip, np.cross(d - c, a - c), np.cross(b - d, c - d)))
    rough = fade(0.85, 0.39, cosine(first, second))
    # Test both faces sharing each seam. On the mirrored tab, the winding
    # switches which side of the diagonal touches a vertical edge.
    hinge = fade(0.60, 0.0, cosine(second[:-1], first[1:]))
    rough[:-1] = np.maximum(rough[:-1], hinge)
    rough[1:] = np.maximum(rough[1:], hinge)
    left = np.where(flip, second, first)
    right = np.where(flip, first, second)
    hinge = fade(0.60, 0.0, cosine(right[:, :-1], left[:, 1:]))
    rough[:, :-1] = np.maximum(rough[:, :-1], hinge)
    rough[:, 1:] = np.maximum(rough[:, 1:], hinge)
    mask = np.zeros_like(stations)
    for i in range(2):
        for j in range(2):
            face = mask[i : i + rough.shape[0], j : j + rough.shape[1]]
            np.maximum(rough, face, out=face)
    influence = gf(maximum_filter(mask, (2, 2)), (0.65, 0.65)) * fade(
        0.08, 0.17, stations
    )
    return blend(
        outer, gf(outer, (0.82, 0.82, 0), mode="nearest"), influence[..., None] * 0.85
    )


def yoke_faces(stations):
    rows, cols = stations.shape
    i = np.arange(rows * cols).reshape(rows, cols)[40:-1, :-1].ravel()
    return quads(
        i, i + 1, i + cols, i + cols + 1, collar_diagonals(stations)[40:].ravel()
    )


def face_normals(points, faces):
    a, b, c = points[faces].transpose(1, 0, 2)
    return unit(np.cross(c - a, b - a))


def ease_lining(panel, stations, passes=3):
    """Ease sharp turns where the inside fold can cross the outside."""
    faces = yoke_faces(stations)
    for _ in range(passes):
        n = unit(
            np.cross(np.gradient(panel, axis=0), np.gradient(panel, axis=1))
        ).reshape(-1, 3)
        p = panel.reshape(-1, 3)
        mask = np.zeros(len(p))
        for layer in (p, p - 0.0034 * n):
            directions = face_normals(layer, faces)
            alignment = (directions[:, None] * n[faces]).sum(-1)
            np.maximum.at(mask, faces, fade(0.27, -0.22, alignment))
        if mask.max() < 0.005:
            break
        mask = gf(maximum_filter(mask.reshape(stations.shape), 3), 0.64)
        relaxed = gf(panel, (0.85, 0.85, 0), mode="nearest")
        panel = blend(panel, relaxed, 0.72 * mask[..., None])
    return panel


def line_yoke(outer, normal, stations):
    """The lining is reconstructed from the normal. Keep this offset inside
    every touching panel, including both triangles of each rolled corner.
    """
    faces = yoke_faces(stations)
    p = outer.reshape(-1, 3)
    n = normal.reshape(-1, 3)
    outside = face_normals(p, faces)
    for _ in range(9):
        inside = face_normals(p - 0.0034 * n, faces)
        a, b = [(surface[:, None] * n[faces]).sum(-1) for surface in (outside, inside)]
        angle = np.minimum(a, b)
        if angle.min() > 0.18:
            break
        i, j = np.nonzero(angle < 0.27)
        face = np.where((a[i, j] < b[i, j])[:, None], outside[i], inside[i])
        move = np.zeros_like(n)
        np.add.at(move, faces[i, j], face * (0.27 - angle[i, j, None]) * 0.72)
        n = unit(n + move)
    return (p - 0.0034 * n).reshape(outer.shape)


def normal_direction(stations):
    return np.stack(
        [
            np.zeros_like(stations),
            np.sin(stations.clip(0) / CHORD),
            -np.cos(stations.clip(0) / CHORD),
        ],
        -1,
    )


def bow_sweeps(sex, item):
    """Return the actual weight at every tick of raising or lowering a bow."""
    actions = (
        "ranged_draw",
        "ranged_hold",
        "ranged_attack",
        "idle",
        "walk",
        "run",
        "combat_idle",
    )
    for clip in actions:
        action = ",".join(f"{clip}-{hz}" for hz in (30, 60, 120))
        poses = frame(sex, item, action, 1, "transfer")
        t = np.concatenate(
            [
                np.fromfile(stage() / "transfer" / f"{sex}-{item}-{name}.weights", "<f")
                for name in action.split(",")
            ]
        )
        if len(t) != len(poses) or not np.all((t >= 0.0) & (t <= 1.0)):
            raise ValueError(f"Invalid bow contact weights for {sex} {item} {action}")
        yield poses, t


def bow_transfer(sex, item, rest, draw, joints, weights, u, s, stations):
    """Fit the crossfade in both directions, including the first stride after a shot.

    A surface safe at either end can cut across the shoulder midway through
    a turn. Solve on the interpolated vertices. Split each correction between
    the two shapes in proportion to its influence at that tick. Give the
    raised shape more of the load so a draw does not puff up a relaxed yoke.
    """
    view = View(sex, 0.0025)
    layer = Skin(f"{sex}-{item}-cape-0")
    layer.j, layer.w = joints, weights
    active = np.flatnonzero(stations.ravel() > -0.35)
    flip = collar_diagonals(stations)
    offset = normal_direction(stations)
    panel = np.stack([rest, draw])
    correction = np.zeros(panel.shape[:-1])
    for poses, t in bow_sweeps(sex, item):
        target = view.outer(sex, item, poses, False, False)
        shares = (
            np.column_stack([1.0 - t, 2.0 * t]) / ((1.0 - t) ** 2 + 2.0 * t**2)[:, None]
        )
        amount = np.zeros_like(correction)
        for _ in range(7):
            surfaces = []
            for shape in panel + offset * amount[..., None]:
                layer.v = finish(shape, joints, weights, u, s)[0].reshape(-1, 3)
                surfaces.append(layer.motion(poses, active))
            pressed = blend(*surfaces, t[:, None, None])
            lift = support_pass(
                pressed, view, target, active, s.shape, 0.002, flip, shares
            )
            if lift.max() < 0.00015:
                break
            amount += (1.19 * gf(lift, (0, 1.02, 0.89)) + 0.35 * lift) * fade(
                -0.35, -0.225, stations
            )
        correction = np.maximum(correction, amount)
    for i in range(2):
        if correction[i].max() > 0:
            shape = panel[i] + offset * correction[i, ..., None]
            # Smooth only the new contact. Reworking the entire shoulder
            # here would undo clearance at the opposite corner.
            local = fade(0.0, 0.005, gf(correction[i], (1.15, 1.05)))
            eased = ease_lining(smooth_stress(shape, stations), stations, 2)
            panel[i] = blend(shape, eased, local[..., None])
    return panel


def contact_cases(pose):
    if pose == "stock":
        return [
            ("stock", f"{weapon}-{action}")
            for weapon in (139, 166, 167, 168, 185)
            for action in (
                "idle",
                "walk",
                "run",
                "combat_idle",
                "ranged_draw",
                "ranged_hold",
                "ranged_attack",
            )
        ]
    if pose == "draw":
        cases = [
            (slot, action)
            for slot in ("draw", "armed")
            for action in ("ranged_draw", "ranged_hold", "ranged_attack")
        ]
    elif pose == "reach":
        cases = [
            (slot, action)
            for slot in ("base", "melee")
            for action in ("attack_primary", "attack_secondary")
        ]
        cases += [("activity", action) for action in activity_clips()]
    else:
        cases = [
            (slot, action)
            for slot in ("base", "melee")
            for action in ("idle", "walk", "run", "combat_idle")
        ]
    if pose != "draw":
        # Also account for the weight transfer out of idle.
        cases += [
            ("armed" if slot == "melee" else "playback", action)
            for slot, action in cases
        ]
    if pose == "reach":
        cases += [
            ("flurry", prefix + action)
            for prefix in ("", "play-")
            for action in ("attack_flurry", "attack_flurry_secondary")
        ]
    if pose != "draw":
        # Both blades can lead. Include the left-hand return as well
        # as the stance and the transition into the attacking guard.
        grips = (
            (
                "attack_primary",
                "attack_secondary",
                "attack_flurry",
                "attack_flurry_secondary",
            )
            if pose == "reach"
            else ("idle", "walk", "run", "combat_idle")
        )
        # Include two blades, the greatsword and the widely spaced pole grip.
        cases += [
            (slot, prefix + action)
            for slot in ("paired", "heavy", "pole")
            for prefix in ("", "play-")
            for action in grips
        ]
    return cases


def fitting_poses(sex, item, pose):
    if pose == "idle":
        cases = [
            (slot, "idle")
            for slot in ("base", "melee", "bow", "paired", "heavy", "pole")
        ]
    else:
        cases = contact_cases(pose)
    return np.vstack([frame(sex, item, action, 1, slot) for slot, action in cases])


def detail_clearance(sex, item, outer, joints, weights, u, s, stations, pose="travel"):
    """Catch small studs and collar tips that can pass between the main grid's rays.

    Use full-rate clips on a finer grid and sample the rolled edge itself. Batch
    by action so memory use doesn't depend on the number of reference poses.
    """
    view = View(sex, 0.0025)
    layer = Skin(f"{sex}-{item}-cape-0")
    layer.j, layer.w = joints, weights
    active = np.flatnonzero(stations.ravel() > -0.36)
    cases = contact_cases(pose)
    direction = normal_direction(stations)
    collar = fade(0.06, 0.16, stations) * fade(0.71, 0.526, abs(u))
    fade_out = fade(-0.355, -0.235, stations)
    flip = collar_diagonals(stations)

    def project(panel):
        correction = np.zeros_like(stations)
        for slot, action in cases:
            poses = frame(sex, item, action, 1, slot)
            target = view.outer(
                sex,
                item,
                poses,
                action == "idle" or (pose == "stock" and action.endswith("-idle")),
                False,
            )
            amount = np.zeros_like(stations)
            for _ in range(13):
                tested = panel + direction * amount[..., None]
                layer.v = finish(tested, joints, weights, u, s)[0].reshape(-1, 3)
                pressed = layer.motion(poses, active)
                lift = support_pass(
                    pressed,
                    view,
                    target,
                    active,
                    stations.shape,
                    0.003 if pose == "travel" else 0.0034,
                    flip,
                )
                if lift.max() < 0.00015:
                    break
                # Spread contact further along the neckline than at the fasteners.
                # A narrow response at the inner turn leaves a crease on high collars.
                close = 1.05 * gf(lift, (0.87, 0.80)) + 0.38 * lift
                broad = (
                    1.16 * gf(maximum_filter(lift, (4, 3)), (1.55, 1.15)) + 0.10 * lift
                )
                # Ensure contact on one of the small teeth along a rolled
                # edge still lifts its neighbors when the edge runs steeply.
                edge = fade(0.259, 0.314, stations)
                spread = np.maximum(collar, edge * 0.11)
                amount += blend(close, broad, spread) * fade_out * (1.0 + 0.26 * edge)
            correction = np.maximum(correction, amount)
        return panel + direction * correction[..., None]

    result = project(outer)
    relaxed = smooth_stress(smooth_stress(result, stations), stations)
    relaxed = ease_lining(relaxed, stations, 2)
    if pose == "travel":
        # Gather unsupported front fabric under each clasp. Keep both
        # edges clear. Check against the moving torso again below.
        _, pins = pin_fit(sex, item, relaxed, joints, weights, u, s, stations=stations)
        p = finish(relaxed, joints, weights, u, s)[0]
        support = frame(sex, item, "idle,walk,run,combat_idle", 4)
        target = view.outer(sex, item, support, False, False)
        target[:4] = view.outer(sex, item, support[:4], True, False)
        layer.v = p.reshape(-1, 3)
        indices = np.array([r * u.shape[1] + c for r, c in pins])
        points = layer.motion(support, indices)
        x, arc, radius = [
            a.reshape(len(support), -1) for a in vel(points.reshape(-1, 3), view.yc)
        ]
        heights = map_coordinates(
            target,
            [
                np.arange(len(support))[:, None] * np.ones_like(x),
                (x - view.x[0]) / view.step,
                (arc - view.s[0]) / view.step,
            ],
            order=1,
        )
        lift = np.min(radius - heights, axis=0)
        for (r, c), amount in zip(pins, np.clip(lift - 0.005, 0, 0.014)):
            panel_dist = np.linalg.norm(p - p[r, c], axis=2)
            field = (
                np.exp(-((panel_dist / 0.035) ** 2))
                * amount
                * fade(0.184, 0.245, stations)
            )
            relaxed -= normal_direction(stations + 0.045) * field[..., None]
    if np.max(np.abs(relaxed - result)) < 0.00004:
        return result
    return project(relaxed)


def settle(sex, item, panel, j, w, u, s, stations, riding_poses=None):
    """Let the cloth fall onto the shoulders while both arms are at ease."""
    view = View(sex, 0.0025)
    riding = riding_poses is not None
    poses = riding_poses if riding else fitting_poses(sex, item, "idle")[::2]
    support = view.outer(sex, item, poses, True, False)
    shell = Skin(f"{sex}-{item}-cape-0")
    shell.j, shell.w = j, w
    mask = fade(0.05, 0.17, s) * fade(0.18, 0.56, abs(u))
    # Shift the fabric through the plane of the shoulder. Preserve the opening and use the same skin as a moving cape.
    reference = (
        (m4(poses[:, shell.bone]) @ shell.bind).mean(0)
        if riding
        else pose_palette(sex, item)
    )
    bind = np.einsum("ij,ijkl->ikl", w, reference[j])
    inverse = np.linalg.inv(bind[:, :3, :3])
    points = np.einsum(
        "vij,vj->vi", bind[:, :3], np.c_[panel.reshape(-1, 3), np.ones(u.size)]
    )
    x, arc, radius = vel(points, view.yc)
    axes = np.c_[
        np.zeros_like(x), np.sin(arc.clip(0) / CHORD), -np.cos(arc.clip(0) / CHORD)
    ]
    normal = np.einsum("vij,vj->vi", inverse, axes).reshape(panel.shape)
    active = np.arange(36 * 37, u.size)
    times = np.arange(len(poses))[:, None] + np.zeros((1, len(active)))
    flip = collar_diagonals(stations)

    def posed(outer):
        shell.v = finish(outer, j, w, u, s, not riding)[0].reshape(-1, 3)
        return shell.motion(poses, active)

    result = panel.copy()
    correction = np.zeros_like(s)
    for _ in range(6):
        deformed = posed(result)
        across, along, depth = [
            a.reshape(times.shape) for a in vel(deformed.reshape(-1, 3), view.yc)
        ]
        gap = depth - map_coordinates(
            support,
            [times, (across - view.x[0]) / view.step, (along - view.s[0]) / view.step],
            order=1,
        )
        change = np.zeros_like(s)
        change.flat[active] = np.clip(0.0046 - np.min(gap, axis=0), -0.014, 0.014)
        correction = gf(
            correction + 0.92 * gf(change, (0.91, 0.87)), (0.51, 0.51)
        ).clip(-0.036, 0.013)
        result = panel + normal * (correction * mask)[..., None]
    for it in range(9):
        if it in (0, 3):
            result = ease_lining(result, stations, 5)
        deformed = posed(result)
        lift = support_pass(
            deformed, view, support, active, stations.shape, 0.0038, flip
        )
        if lift.max() < 0.0001:
            break
        lift = gf(lift, (0.88, 0.84)) * 1.15 + 0.34 * lift
        result += normal * (lift * fade(0.01, 0.08, s))[..., None]
    return result


def lined_shell(panel, j, w, u, s, stations, roll):
    outer, _, _, _, _, _, normals = finish(panel, j, w, u, s, roll)
    if roll:
        normals = unit(np.cross(np.gradient(outer, axis=0), np.gradient(outer, axis=1)))
    return outer, line_yoke(outer, normals, stations)


def relieve_folds(panel, j, w, u, s, stations, roll):
    # Follow the trim after rolling. Even if the outer weave clears a
    # tight corner, the corresponding inside edge can still turn under it.
    faces = yoke_faces(stations)
    for _ in range(7):
        shell = lined_shell(panel, j, w, u, s, stations, roll)
        normals = ((shell[0] - shell[1]) / 0.0034).reshape(-1, 3)
        mask = np.zeros(len(normals))
        for layer in shell:
            v = layer.reshape(-1, 3)
            n = face_normals(v, faces)
            align = (n[:, None] * normals[faces]).sum(-1)
            np.maximum.at(mask, faces, fade(0.19, -0.07, align))
        if mask.max() < 0.01:
            break
        local = gf(maximum_filter(mask.reshape(u.shape), 3), 0.66)
        panel = blend(
            panel, gf(panel, (0.97, 0.98, 0), mode="nearest"), 0.77 * local[..., None]
        )
    return panel


def refine(sex, item, panel, j, w, u, s, stations, moves, pose, soften=False):
    """Seat the lining against the actual triangles between the radial samples.

    Rigid chest details support the fabric. A sleeve can pass over a clasp,
    so limit the lift from the arm, especially near the fixed end. Aiming
    one arm forward requires more clearance than riding with the reins.
    """
    roll = pose != "saddle"
    faces = yoke_faces(stations)
    axis = normal_direction(stations)
    front = fade(0.145, 0.30, stations)
    toward = axis.copy()
    toward[:, :, 0] = (
        -np.sign(u) * fade(0.060, 0.16, abs(panel[:, :, 0])) * (0.35 + 0.33 * front)
    )
    toward = unit(toward)
    maximum = {
        "travel": 0.034,
        "reach": 0.021,
        "draw": 0.045,
        "stock": 0.033,
        "saddle": 0.012,
        "idle": 0.0,
    }[pose]
    limit = maximum * (1.1 - 0.55 * front) * fade(0.34, 0.68, abs(u))
    region = "all" if pose == "idle" else "torso"

    def surface(p):
        return lined_shell(p, j, w, u, s, stations, roll)

    def support(poses):
        return Contact(sex, item, poses, region, j, w, faces, axis)

    def press(sample, shell, gap):
        amount = sample.check(shell, gap).max(0)
        result = np.zeros(u.size)
        np.maximum.at(result, faces, amount[:, None])
        return result.reshape(u.shape)

    def project(p, poses, sleeves):
        core = support(poses)
        if sleeves:
            arm = Contact(sex, item, poses, "sleeve", j, w, faces, toward)
        used = np.zeros_like(u)
        for step in range(11):
            if step in (0, 4, 8):
                p = relieve_folds(p, j, w, u, s, stations, roll)
            shell = surface(p)
            a = press(core, shell, 0.0009)
            shift = np.zeros_like(u)
            if sleeves:
                b = press(arm, shell, 0.0007)
                # Spread the contact across the surrounding panel to
                # keep the braid free of dimples and short spikes.
                broad = 1.22 * gf(maximum_filter(b, (4, 5)), (2.0, 2.52)) + 0.04 * b
                shift = np.minimum(broad.clip(0, 0.012), (limit - used).clip(0))
                used += shift
            if a.max() < 0.00008 and shift.max() < 0.00008:
                break
            peak = gf(maximum_filter(a, 3), (1.29, 1.16)) * 1.14 + 0.17 * a
            p = p + axis * peak.clip(0, 0.011)[..., None] + toward * shift[..., None]
        return relieve_folds(p, j, w, u, s, stations, roll)

    # Work on a small spread of postures first. Then test the actual
    # frames in batches. Only keep those responsible for peak pressure.
    if soften:
        # Ease over the small crests of a pauldron. Let the outside
        # settle at the same time, stopping it at the lining clearance.
        # Restrict smoothing to movement normal to the garment so the
        # weave does not shrink around the fastener.
        sampled = support(postures(sex, moves, 24))
        mask = fade(0.075, 0.167, s) * fade(0.31, 0.60, abs(u))
        for _ in range(12):
            bend = gf(panel, (1.0, 1.12, 0), mode="nearest") - panel
            curve = (bend * axis).sum(-1) - 0.00135
            step = mask * np.clip(curve * 0.81, -0.002, 0.003)
            target = panel + step[..., None] * axis
            lift = press(sampled, surface(target), 0.0011)
            stop = np.maximum(lift, gf(maximum_filter(lift, 3), (1.24, 1.16)) * 0.89)
            panel += ((step + stop).clip(-0.002, 0.003))[..., None] * axis
        panel = project(panel, sampled.poses, False)
    else:
        panel = project(panel, postures(sex, moves, 48), maximum > 0)
    for _ in range(2):
        shell = surface(panel)
        values = np.vstack(
            [
                support(moves[k : k + 64]).check(shell, 0.00038)
                for k in range(0, len(moves), 64)
            ]
        )
        high = values.max(0)
        if high.max() < 0.00006:
            break
        indices, counts = np.unique(
            values[:, high > 0.00005].argmax(0), return_counts=True
        )
        selected = indices[np.argsort(-counts)[:64]]
        panel = project(panel, moves[selected], False)
        if high.max() < 0.001:
            break
    return panel


def clasp_plane(x, n, tangent, triangles, final=False):
    """Fit a seat to the cloth under the rim, including the rolled braid.

    Averaging the neighboring vertex normals can turn a clasp into a seam.
    Sample both the recessed ring and the outer lip of the stamping instead.
    Work in millimeters relative to the fastener's center.
    """
    around = (triangles - x) * 1000.0
    distance = np.linalg.norm(around, axis=-1)
    patch = around[(distance < 34.0).any(1)]
    angle = np.arange(20) * (np.pi / 10.0)
    circle = np.stack((np.cos(angle), np.sin(angle)), 1)
    samples = np.vstack([r * circle for r in (8.0, 12.0, 16.6)])

    def heights(axis, patch=patch, samples=samples):
        y = unit(np.cross(axis, tangent))
        u = np.cross(y, axis)
        a, b, c = (patch @ np.stack((u, y, axis), 1)).transpose(1, 0, 2)
        b, c = b - a, c - a
        det = b[:, 0] * c[:, 1] - b[:, 1] * c[:, 0]
        valid = np.abs(det) > 1.0e-5
        det = np.where(valid, det, 1.0)
        dx, dy = (samples[:, None] - a[None, :, :2]).transpose(2, 0, 1)
        p = (dx * c[:, 1] - dy * c[:, 0]) / det
        q = (dy * b[:, 0] - dx * b[:, 1]) / det
        inside = (p >= -1.0e-5) & (q >= -1.0e-5) & (p + q < 1.00001) & valid
        h = np.max(
            np.where(inside, a[:, 2] + p * b[:, 2] + q * c[:, 2], -100.0), axis=1
        )
        return h, u, y

    initial = n
    for _ in range(3):
        h, u, y = heights(n)
        h = np.where(h < -60, 0, h)
        # Give a little extra weight to a raised seam.
        factor = 1.0 + 1.6 * (h > 1.0)
        system = samples.T * factor
        slope = np.linalg.solve(system @ samples + 620 * np.eye(2), system @ h)
        n = unit(n - u * slope[0] - y * slope[1] + 0.21 * initial)
    h, _, _ = heights(n)
    gap = np.max(h.reshape(3, -1) - np.array([[3.3], [0.8], [1.9]]), axis=0)
    cost = 2.0 * max(0, gap.max()) + 5.0 * np.maximum(gap, 0.0).mean()
    cost += 1.7 * np.sum(h < -60.0) + 0.35 * np.mean(np.abs(h.clip(-10, 10)))
    width = 1.0
    if final:
        # Narrow tabs and tall standing collars have less room for the
        # stamping. Check the actual relief against the forward-facing fold
        # beyond the seat too, without letting that fold tilt the fastener.
        far = around[(distance < 118.0).any(1)]
        depth = far @ n
        near = far - depth[:, :, None] * n
        shadow = (np.linalg.norm(near, axis=-1).min(1) < 38.0) & (depth.max(1) > -32.0)
        rim = np.vstack(
            [r * circle for r in (17.1, 16.6, 15.0, 13.0, 12.0, 9.9, 7.0, 3.0)]
        )
        relief = np.array([3.0, 4.0, 3.0, 2.0, 3.5, 5.0, 7.0])[:, None]
        for width in (1.0, 0.94, 0.87, 0.80, 0.73):
            profile = heights(n, far[shadow], rim * width)[0].reshape(-1, 20)
            clipped = profile[1:] - relief - np.clip(gap.max(), 0.0, 2.65)
            if np.min(profile[0]) > -32.0 and clipped.max() <= 0.04:
                break
        else:
            cost += 7.0 * np.sum(profile[0] <= -32.0)
            cost += 1.8 * np.sum(clipped > 0.04) + 0.36 * max(0.0, clipped.max())
        cost += 64.0 * (1.0 - width)
    return n, cost, gap, width


def pin_fit(sex, item, panel, j, w, u, s, stations, mounted_pose=None, variants=()):
    """Find a supported patch for each clasp. Use these same vertices in every pose."""
    outer, _, _, _, _, _, N = finish(panel, j, w, u, s, mounted_pose is None)
    rows, cols = u.shape
    mounted = mounted_pose is not None
    # Start at the broadest part of the tab. For a tall collar the neighboring
    # patch can face almost sideways or the rim can straddle the braid.
    candidates = [(rows - r, c) for r in (4, 3, 5) for c in (4, 3, 5, 6)]
    r, c = np.array(candidates).T
    r, c = np.tile(r, 2), np.concatenate([c, cols - 1 - c])
    ids = r * cols + c
    x = outer[r, c]
    n = unit(gf(N, (1.0, 1.0, 0))[r, c])
    triangles = outer.reshape(-1, 3)[yoke_faces(stations)]
    penalty = np.zeros(len(r))
    width = np.ones(len(r))
    final = bool(len(variants)) or mounted_pose is not None
    for i, (row, col) in enumerate(zip(r, c)):
        tangent = outer[row, col + 2] - outer[row, col - 2]
        n[i], penalty[i], _, width[i] = clasp_plane(
            x[i], n[i], tangent, triangles, final
        )
    front = x[:, 2].copy()
    for variant in variants:
        other, *_, normals = finish(variant, j, w, u, s, not mounted)
        front = np.minimum(front, other[r, c, 2])
        averaged = unit(gf(normals, (1.0, 1.0, 0))[r, c])
        triangles = other.reshape(-1, 3)[yoke_faces(stations)]
        for i, (row, col) in enumerate(zip(r, c)):
            tangent = other[row, col + 2] - other[row, col - 2]
            axis, cost, _, size = clasp_plane(
                other[row, col], averaged[i], tangent, triangles, True
            )
            width[i] = min(width[i], size)
            cost += 12.0 * max(0, 1.0 - axis @ n[i])
            penalty[i] = max(penalty[i], 0.85 * cost)
    margin = np.min(
        np.linalg.norm(outer[-1, None, :, :] - x[:, None], axis=-1), axis=-1
    )
    edge = np.vstack((outer[:, 0], outer[:, -1]))
    lateral = np.min(np.linalg.norm(edge[None, :, :] - x[:, None], axis=-1), axis=-1)
    margin = np.minimum(margin, lateral - 0.004)
    view = View(sex, 0.0025)
    target = frame(sex, item, "idle", 16) if mounted_pose is None else mounted_pose
    O = view.outer(sex, item, target, True, False)[0]
    i, k = np.nonzero(O)
    surface = cKDTree(point(view.x[i], view.s[k], O[i, k], view.yc))
    probe = Skin(f"{sex}-{item}-cape-0")
    # At ease the tabs fall in against the chest. Judge the pin height
    # and support in that position, after posing the skin on the wearer.
    relaxed, facing = outer, N
    if variants:
        relaxed, *_, facing = finish(variants[-1], j, w, u, s, not mounted)
    probe.v = relaxed.reshape(-1, 3) - 0.002 * facing.reshape(-1, 3)
    probe.j, probe.w = j, w
    centers = probe.motion(target, ids)[0]
    gap = surface.query(centers)[0]
    # Use millimeters. Penalize a sideways, nearly horizontal or overhanging pin.
    cost = (
        3200.0 * gap
        + 1.75 * penalty
        + 10 * np.abs(n[:, 0]) ** 2
        + 21 * (0.60 - n[:, 2]).clip(0)
        + 5000 * (0.018 - margin).clip(0)
    )
    if mounted_pose is None:
        cost += 44 * np.abs(n[:, 0]) ** 2 + 12 * (0.78 - n[:, 2]).clip(0)
        if final:
            # The shared stamping can tilt over the shoulder even if it
            # faces forward at rest. Leave room for its entire 17 mm rim
            # in the deepest of the raised-arm poses.
            cost[front < 0.010] = np.inf
    else:
        # A flat patch high on the shoulder can be nearer the armor than
        # the front of the tab. Keep the whole rim forward of the crest.
        front = np.minimum(front, relaxed[r, c, 2])
        cost += 4600 * (0.038 - front).clip(0) + 84 * (0.62 - n[:, 2]).clip(0)
        cost[front < 0.022] = np.inf
    cost += abs(np.minimum(r - (rows - 4), 0)) * 4 + abs(
        np.minimum(c, cols - 1 - c) - 4
    )
    pair = cost[: len(candidates), None] + cost[None, len(candidates) :]
    # Prefer a matched pair on symmetric shoulders.
    a, b = np.array(candidates).T
    pair += 4.0 * abs(a[:, None] - a[None, :]) + 5.0 * abs(b[:, None] - b[None, :])
    # The mesh is asymmetric even when the pattern grid lines up. Match
    # the fronts in space, allowing some give for a raised shoulder plate.
    left_seat, right_seat = np.split(centers, 2)
    offset = np.abs(left_seat[:, None] - right_seat[None] * [-1, 1, 1])
    pair += 3200 * np.maximum(0, offset[..., 1] - 0.003)
    pair += 1100 * offset[..., 0] + 440 * offset[..., 2]
    if mounted:
        pair += 4800 * np.maximum(0, offset[..., 1] - 0.002)
    if not np.isfinite(pair).any():
        raise ValueError(f"No forward-facing clasps on {sex} {item}")
    left, right = np.unravel_index(pair.argmin(), pair.shape)
    score = pair[left, right]
    pair = [candidates[left], (candidates[right][0], cols - 1 - candidates[right][1])]
    if not final:
        return score, pair
    # Both clasps keep the same diameter through the entire shoulder motion.
    size = min(width[left], width[len(candidates) + right])
    return score, [(row, col, size) for row, col in pair]


def shoulder_panel(sex, id, riding=False):
    armor = id != 0
    u, s, X, H, S, j, w, width = pattern(armor)
    # Keep the upper corners above the shoulder blades. The pinned ends
    # need a little more width to turn past the neck.
    pinch = 0.13 if armor else 0.18
    # Keep the cached pattern intact across all suits assigned to this worker.
    X = X * (1.0 - pinch * fade(-0.19, 0.07, S) * (1.0 - 0.78 * fade(0.175, 0.309, S)))
    X = X * (
        1.0
        - (0.105 if sex == "female" else 0.075)
        * fade(0.87, 1.27, H)
        * fade(0.29, 0.095, S)
    )
    if sex == "female":
        X = X * (1.0 - 0.060 * fade(0.9, 1.47, H))
    S = neck_lift(sex, u, S)
    # A seated rider has a separate neck opening and moves the shoulders
    # forward to hold the reins. Leave that allowance to riding_fit.
    if not riding:
        # Let the inside edge skirt the jaw and the ear as the head turns
        # against a raised shoulder. Keep the free corner and hem in place.
        margin = 0.029 if armor else (0.016 if sex == "female" else 0.025)
        edge = fade(0.07, 0.195, S) * fade(0.35, 0.26, S)
        X += (
            np.sign(u)
            * margin
            * edge
            * fade(0.21, 0.47, abs(u))
            * fade(1.0, 0.56, abs(u))
        )
    env = support(sex, id)
    st = yc_of(sex)
    # Gathered folds. Carry the reference cut's depth and silhouette below the belt.
    U = np.abs(u)
    near = fade(-0.421, -0.135, s)
    drape = blend(0.065, 1.0, fade(0.291, -0.091, s))
    phase = (u + np.sin(5.0 * u + s) * 0.047) * 18.3 + 0.76 * np.sin(5.7 * s + 5.0 * u)
    ridges = (
        0.0127 * np.cos(phase)
        + 0.0032 * np.sin(phase * 2.1)
        + 0.008 * np.sin(u * 9.3 + s * 5.5)
    ) * drape
    radius = env((X.clip(-0.239, 0.239), np.clip(S, -0.494, 0.36))) + ridges * 0.82
    radius -= (
        (0.014 if id else 0.018)
        * fade(0.86, 1.0, s / 0.322)
        * fade(0.082, 0.117, abs(X))
    )
    radius += 0.005 * fade(0.110, 0.172, S) * fade(0.17, 0.05, abs(X))
    radius += 0.005 * fade(0.70, 0.98, U) * fade(-0.29, 0.10, S) * fade(0.29, 0.18, S)
    radius += 0.004 * fade(0.08, 0.16, S) * fade(0.21, 0.115, abs(X))
    radius -= 0.013 * (0.77 + 0.23 * fade(0.020, 0.207, S)) + 0.006 * fade(
        0.151, 0.054, abs(X)
    ) * fade(0.024, 0.142, S)
    radius -= 0.020 * fade(0.213, 0.319, S) + 0.004 * fade(0.09, 0.238, S)
    radius += (
        0.0035
        * np.cos(44.0 * u + 1.3 * S)
        * fade(0.16, 0.232, S)
        * fade(0.347, 0.287, S)
    )
    radius += 0.003 * fade(0.06, 0.136, S) * fade(0.24, 0.15, S)
    target = point(
        X.ravel(), np.asarray(S).ravel(), np.asarray(radius).ravel(), st
    ).reshape((*u.shape, 3))
    j, w = shoulder_skin(sex, id, j, w, S, X, target)
    # Use the original tail depth, flare, and hem arc.
    frame0 = pose_palette(sex, id)
    B = np.einsum("ij,ijkl->ikl", w, frame0[j])
    vfit = np.linalg.solve(
        B[:, :3, :3], (target.reshape(-1, 3) - B[:, :3, 3])[..., None]
    )[..., 0].reshape(target.shape)
    home, _ = geometry(sex, id)
    h = np.arange(0.29, 1.34, 0.047)
    z = gf1(np.array([np.median(home[abs(home[:, 1] - y) < 0.046, 2]) for y in h]), 1.2)
    below = np.stack((X, H, np.interp(H, h, z) - ridges + 0.024 * U**2), -1)
    outer = blend(below, vfit, near[:, :, None])
    # A twist-free roll over the collar, easing into the long drape.
    smooth = gf(outer, (1.2, 1.0, 0))
    outer = blend(outer, smooth, fade(-0.12, 0.117, S)[..., None] * 0.88)
    outer = safety(sex, id, outer, j, w, S)
    outer = seating(sex, id, outer, j, w, S)
    # On the lighter shirt the middle panel can settle into the small of the back
    # when the live cloth takes over. Give that fold a little breathing room.
    if sex == "female" and id == 0:
        outer[:, :, 2] -= 0.015 * np.exp(
            -((X / 0.108) ** 2) - ((S + 0.206) / 0.11) ** 2
        )
    return outer, j, w, u, s, S, X


def finish(outer, j, w, u, s, roll=True):
    U = abs(u)
    # Shape the hem and outline with a shallow rolled edge.
    edge = np.minimum.reduce([np.minimum(1.0 - U, 1.0) * 0.30, (s[-1] - s), (s - s[0])])
    N = unit(np.cross(np.gradient(outer, axis=0), np.gradient(outer, axis=1)))
    if roll:
        outer = (
            outer + N * (0.003 * np.exp(-(((edge - 0.002) / 0.009) ** 2)))[:, :, None]
        )
    inner = outer - 0.0034 * N
    return outer, inner, j, w, u, s, N


def retopo(outer, j, w, u, s, stations=None, pins=None, roll=True):
    outer, inner, j, w, u, s, N = finish(outer, j, w, u, s, roll)
    if stations is not None:
        # The trim is rolled toward the viewer. Its final tangents
        # determine which way the lining must turn at the edge.
        normal = N
        if roll:
            normal = unit(
                np.cross(np.gradient(outer, axis=0), np.gradient(outer, axis=1))
            )
        inner = line_yoke(outer, normal, stations)
    rows, cols = u.shape
    idx = np.arange(u.size).reshape(u.shape)
    # Logical front-facing triangles are clockwise in Godot.
    a = idx[:-1, :-1].ravel()
    b = a + 1
    c = a + cols
    d = c + 1

    flip = collar_diagonals(stations).ravel() if stations is not None else None
    f = quads(a, b, c, d, flip)
    X, Y = np.meshgrid(np.arange(cols), np.arange(rows))
    mesh_uv = lambda x, y: np.stack([x, y], -1).reshape(-1, 2) / 1024.0

    def ping(x, n):
        return 1.0 - abs((x / n) % 2.0 - 1.0)

    basic = mesh_uv(513.0 + 24 * ping(X, 4), 757.0 + 20 * ping(Y, 5))
    # Cut the existing braid as a continuous mirrored repeat for all four sides.
    strip_v = mesh_uv(
        560.0 + 15.0 * np.minimum(2, np.minimum(X, cols - 1 - X)) * 0.5,
        137.0 + 33.0 * ping(Y, 4),
    )
    strip_h = mesh_uv(
        560.0 + 15.0 * np.minimum(1, np.minimum(Y, (rows - 1 - Y) * 0.5)),
        137.0 + 33.0 * ping(X, 4),
    )
    vertical = (X[:-1, :-1] < 2) | (X[:-1, :-1] >= cols - 3)
    horizontal = ((Y[:-1, :-1] < 1) | (Y[:-1, :-1] >= rows - 3)) & ~vertical
    cols_outer = np.tile(~(vertical | horizontal).ravel(), 2)
    verts = np.vstack([outer.reshape(-1, 3), inner.reshape(-1, 3)])
    joints = np.vstack([j, j])
    weights = np.vstack([w, w])

    def compact(faces, uv):
        ids, inv = np.unique(faces, return_inverse=True)
        return (
            verts[ids],
            joints[ids],
            weights[ids],
            uv[ids % u.size],
            inv.reshape(-1, 3),
        )

    groups = [compact(f[cols_outer], basic)]
    va = compact(f[np.tile(vertical.ravel(), 2)], strip_v)
    ha = compact(f[np.tile(horizontal.ravel(), 2)], strip_h)
    offset = len(va[0])
    groups.append(
        (
            *[np.vstack((va[i], ha[i])) for i in range(4)],
            np.vstack((va[-1], ha[-1] + offset)),
        )
    )

    # The pins use the tint of the original woven edging. Their stamped rims
    # and recessed centers are on the same surface with the same four anchors.
    def pinned(group, row, column, size=1.0):
        x = outer[row, column]
        n = unit(gf(N, (1.0, 1.0, 0))[row, column])
        tangent = unit(outer[row, column + 2] - outer[row, column - 2])
        rise = 0.0
        if stations is not None:
            triangles = outer.reshape(-1, 3)[yoke_faces(stations)]
            n, _, pressure, _ = clasp_plane(x, n, tangent, triangles)
            rise = np.clip(pressure.max(), 0.0, 2.65) + 0.28
        y = unit(np.cross(n, tangent))
        xdir = unit(np.cross(y, n))
        count = 20
        theta = np.arange(count) * (2 * np.pi / count)
        dirs = np.cos(theta)[:, None] * xdir + np.sin(theta)[:, None] * y
        xy = np.stack((np.cos(theta), np.sin(theta)), 1)
        rim = []
        tex = []
        rings = [
            (15, -2, 435, 327),
            (17, 1, 435, 327),
            (16.6, 3, 539, 916),
            (15.0, 4, 539, 916),
            (13.0, 3.0, 176, 995),
            (12.0, 2.0, 176, 995),
            (11.0, 3.5, 268, 549),
            (9.5, 4.6, 268, 549),
            (8.7, 4.4, 435, 327),
            (7.0, 5.0, 261, 604),
            (3.0, 7.0, 539, 916),
        ]
        for ix, (r, height, u0, v0) in enumerate(rings):
            radius = np.full(count, float(r))
            if ix in (6, 7):
                radius += 0.7 * np.cos(theta * 5)
            if ix >= 8:
                radius *= 0.94 + 0.16 * np.cos(4.0 * theta)
            if ix > 0:
                height += rise
            rim.append(x + dirs * radius[:, None] * (0.001 * size) + n * 0.001 * height)
            tex.append((np.array([u0, v0]) + xy * 2.5) / 1024.0)
        rim = np.vstack([*rim, x + n * (0.0075 + rise * 0.001), x - n * 0.002])
        tex = np.vstack(
            [*tex, [539.0 / 1024.0, 916.0 / 1024.0], [435.0 / 1024.0, 327.0 / 1024.0]]
        )
        faces = []
        for i in range(count):
            a = i
            b = (i + 1) % count
            faces.append([len(rim) - 1, a, b])
            for k in range(1, len(rings)):
                faces.extend([[a, a + count, b], [b, a + count, b + count]])
                a += count
                b += count
            faces.append([a, len(rim) - 2, b])
        jj = np.tile(j[row * cols + column], (len(rim), 1))
        ww = np.tile(w[row * cols + column], (len(rim), 1))
        return (
            *[np.vstack((group[t], v)) for t, v in enumerate((rim, jj, ww, tex))],
            np.vstack((group[-1], np.asarray(faces) + len(group[0]))),
        )

    if pins is None:
        pins = [(rows - 3, 4), (rows - 3, cols - 5)]
    for pin in pins:
        groups[1] = pinned(groups[1], *pin)
    ring = np.concatenate([idx[0, :-1], idx[:-1, -1], idx[-1, :0:-1], idx[:0:-1, 0]])
    nxt = np.roll(ring, -1)
    wall = quads(nxt, ring, nxt + u.size, ring + u.size)
    groups.append(compact(np.vstack([f[:, ::-1] + u.size, wall]), basic))
    return (
        *[
            np.vstack([g[q] for g in groups])
            .astype("i" if q == 1 else "f")
            .astype(int if q == 1 else float)
            for q in range(4)
        ],
        [
            g[-1] + off
            for g, off in zip(groups, np.cumsum([0] + [len(g[0]) for g in groups]))
        ],
    )
