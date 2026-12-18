"""Adjust the lining, yoke and hem for the saddle without changing their topology."""

import numpy as np
from scipy.ndimage import map_coordinates
from scipy.ndimage import gaussian_filter as gf, maximum_filter
from scipy.sparse import csr_matrix
from scipy.spatial import cKDTree
from capture import point, Skin, View, CHORD, blend, closest, fade, frame, m4, vel
from tailor import (
    quads,
    pin_fit,
    settle,
    collar_diagonals,
    ease_lining,
    neck_lift,
    pattern,
    retopo,
    refine,
    smooth_stress,
    support_pass,
    unit,
)
from stations import num, stations, total

mounts = "moor_pony crystalback_tortoise golden_plains_horse rabbit jadefeather_raptor giant_rat lantern_stag cave_salamander cheetah moor_pony-upper".split()


def riding(sex, id, names=mounts, step=1):
    slot = "rider"
    garment = 184 if id else 0
    return frame(sex, garment, ",".join(names), step, slot)


def palette(sex, id, M):
    sk = Skin(f"{sex}-{id}-cape-0")
    return (m4(M[:, sk.bone]) @ sk.bind)[:, :, :3]


def dense(garment):
    p, n, parts = garment
    j = np.vstack([x[3] for x in parts])
    w = np.vstack([x[-1] for x in parts])
    W = np.zeros((total, 17))
    W[stations[:, None], j] = w
    assert abs(W.sum(1) - 1.0).max() < 1.0e-5
    return p.astype(float), n.astype(float), W


def pose(p, w, L):
    base = (w[:, :, None] * np.c_[p, np.ones(len(p))][:, None, :]).reshape(len(p), -1)
    return (
        (L.transpose(0, 2, 1, 3).reshape(-1, 68) @ base.T)
        .reshape(len(L), 3, len(p))
        .transpose(0, 2, 1)
    )


grid = np.arange(num).reshape(63, 37)
e1 = np.r_[grid[:-1, :].ravel(), grid[:, :-1].ravel(), grid[:-1, 1:].ravel()]
e2 = np.r_[grid[1:, :].ravel(), grid[:, 1:].ravel(), grid[1:, :-1].ravel()]


def sparse(W):
    j, w = closest(W)
    r = np.zeros_like(W)
    r[np.arange(len(r))[:, None], j] = w
    return r


def soften(p, w, sy, sx, end=1.055):
    sm = gf(w[:num].reshape(63, 37, 17), (sy, sx, 0), mode="nearest").reshape(-1, 17)
    t = fade(end, end - 0.18, p[:num, 1])
    ww = w.copy()
    ww[:num] += (sm - w[:num]) * t[:, None]
    return sparse(ww)


def riding_fit(sex, id, garment):
    p, n, w = dense(garment)
    g = grid
    sw = soften(p, w, 3.7, 3.20, 1.347)
    # Let the nape turn with the head.
    x, y, z = p.T
    hi = fade(1.386, 1.555, y) * fade(0.163, 0.077, abs(x)) * fade(0.0, -0.06, z)
    add = hi * 0.30
    w2 = sw.copy()
    w2[:, 16] += add * (w2[:, 15] + w2[:, 12])
    w2[:, 12] *= 1.0 - add
    w2[:, 15] *= 1.0 - add
    rise = fade(1.02, 1.23, y) * fade(1.469, 1.35, y) * 0.011
    s = pattern(bool(id))[4]
    off = np.stack(
        [np.zeros_like(s), np.sin(s.clip(0) / CHORD), -np.cos(s.clip(0) / CHORD)], -1
    )
    p[:num] += off.reshape(-1, 3) * rise[:num, None]
    p[:num, 2] -= 0.009 * hi[:num]
    # Preserve the swing. Ease only the central fold away from the hindquarters.
    if id:
        hem = fade(0.232, 0.061, abs(x)) * fade(0.711, 0.393, y)
        p[:num, 2] -= 0.018 * hem[:num]
        p[:num, 1] += 0.0045 * hem[:num]
    # Keep the turning jaw clear of the standing collar.
    a = pattern(bool(id))[0]
    h = fade(44, 62, np.arange(63))[:, None]
    opening = h * fade(0.16, 0.44, abs(a)) * fade(1.0, 0.47, abs(a))
    p[:num, 0] += (opening * np.sign(a) * (0.019 if sex == "male" else 0.012)).ravel()
    p[:num, 1] -= opening.ravel() * (0.012 if sex == "male" else 0.006)
    # Ease the shoulder transition.
    s2 = gf(w2[g], (2.52, 2.54, 0), mode="nearest")
    active = fade(41, 52, np.arange(63))[:, None, None]
    wb = blend(w2[g], s2, active * 0.9).reshape(-1, 17)[:, 12:]
    share = w2[:num, 12:].sum(1)
    w2[:num, 12:] = wb * (share / np.maximum(1.0e-8, wb.sum(1)))[:, None]
    # Test shoulder contact across the mounted gaits, with and without reins.
    active = np.arange(30 * 37, num)
    M = np.vstack(
        [riding(sex, id, mounts[:-1], 107), riding(sex, id, ["moor_pony-upper"], 18)]
    )
    L = palette(sex, id, M)
    shot = View(sex, 0.004)
    count = len(M) - 40
    O = shot.outer(sex, id, M, False, False)
    O[:count] = shot.outer(sex, id, M[:count], True, False)
    offset = np.zeros_like(s)
    for it in range(3):
        under = p[g] + off * offset[..., None]
        P = pose(under.reshape(-1, 3)[active], w2[active], L)
        lift = support_pass(P, shot, O, active, g.shape, 0.0068)
        offset += (
            gf(maximum_filter(lift, (3, 3)), (1.28, 1.09)) * 0.91 + lift * 0.14
        ) * fade(-0.28, -0.15, s)
    p[:num] += off.reshape(-1, 3) * offset.reshape(-1, 1)
    # Weight short edges strongly across the under-folds of the binding.
    ii = (e1 >= 42 * 37) & (e2 >= 42 * 37)
    qa, qb = e1[ii], e2[ii]
    lengths = np.maximum(0.004, np.linalg.norm(p[qa] - p[qb], axis=1))
    values = (0.01 / lengths) ** 2
    smooth = csr_matrix(
        (np.r_[values, values], (np.r_[qa, qb], np.r_[qb, qa])), shape=(num, num)
    )
    mass = np.asarray(smooth.sum(axis=1))
    v = w2[:num, 12:].copy()
    u = v.copy()
    for _ in range(9):
        v = (u * 0.40 + smooth @ v) / (0.4 + mass)
    blend_weight = fade(42, 46, np.arange(num) // 37)
    m = blend(u, v, blend_weight[:, None])
    w2[:num, 12:] = m * (share / np.maximum(1.0e-8, m.sum(1)))[:, None]
    n[:num] = unit(
        np.cross(np.gradient(p[g], axis=0), np.gradient(p[g], axis=1))
    ).reshape(-1, 3)
    p, n = [a.astype("f").astype(float) for a in (p, n)]
    w = relax(sex, id, p, n, sparse(w2).astype("f").astype(float))
    return seated_tabs(sex, id, p, w.astype("f").astype(float))


def relax(sex, id, p, n, w):
    # Limit stretch above the last free cloth row.
    M = riding(sex, id, ["moor_pony-upper"], 3)
    L = palette(sex, id, M)[:, :, 0:3]
    own = w[:, :12].sum(1) < 0.215
    share = w[:, 12:].sum(1)
    a, b = e1[own[e1] & own[e2]], e2[own[e1] & own[e2]]
    assert np.min(a) >= 37 * 32
    for it in range(15):
        if it == 0:
            active = np.arange(len(a))
        aa, bb = a[active], b[active]
        v, e = np.unique(np.stack((aa, bb)), return_inverse=True)
        e = e.reshape(2, -1)
        peak = np.zeros_like(aa, dtype=float)
        for z in [0.0, 0.0034]:
            P = p[v] - n[v] * z
            base = np.maximum(0.0044, np.linalg.norm(P[e[0]] - P[e[1]], axis=1))
            u = pose(P, w[v], L)
            dist = np.linalg.norm(u[:, e[0]] - u[:, e[1]], axis=-1)
            peak = np.maximum(peak, dist.max(0) / base)
        bad = peak > 1.668
        if not bad.any():
            break
        pull = np.clip(
            0.51 * (peak[bad] - 1.61) / np.maximum(0.04, peak[bad] - 1.0), 0.0, 0.46
        )[:, None]
        u, v = aa[bad], bb[bad]
        d = (w[v] - w[u]) * pull
        err = np.zeros_like(w)
        count = np.zeros(len(w))
        np.add.at(err, u, d)
        np.add.at(err, v, -d)
        np.add.at(count, u, 1.0)
        np.add.at(count, v, 1.0)
        w[:, 12:] += err[:, 12:] / np.maximum(1.0, count)[:, None]
        w[:, 12:] *= (share / np.maximum(1.0e-8, w[:, 12:].sum(1)))[:, None]
        active = np.flatnonzero((count[a] + count[b]) > 0)
    return sparse(w)


def seated_tabs(sex, item, p, w):
    """Keep both tabs in contact, then leave room for the moving upper body."""
    u, s, _, _, S, _, _, _ = pattern(bool(item))
    S = neck_lift(sex, u, S)
    side = fade(0.29, 0.665, abs(u))
    reach = fade(0.143, 0.31, S) * side
    grid = np.arange(num).reshape(63, 37)
    ids = np.arange(41 * 37, num)
    travel = riding(sex, item, mounts[:-1], 148)
    M = np.vstack([travel, riding(sex, item, ["moor_pony-upper"], 24)])
    L = palette(sex, item, M)
    nat = View(sex, 0.0025)
    O = nat.outer(sex, item, M, False, False)
    O[: len(travel)] = nat.outer(sex, item, travel, True, False)
    y = p[grid].copy()
    advance = (0.026 if sex == "male" else 0.022) if item else 0.002
    y += (
        advance
        * np.stack(
            [
                np.zeros_like(S),
                np.cos(S.clip(0.0) / CHORD),
                np.sin(S.clip(0.0) / CHORD),
            ],
            -1,
        )
        * reach[..., None]
    )
    direction = np.stack(
        [np.zeros_like(S), np.sin(S.clip(0.0) / CHORD), -np.cos(S.clip(0.0) / CHORD)],
        -1,
    )
    center = fade(0.12, 0.235, S) * fade(0.66, 0.27, abs(u))
    angles = collar_diagonals(S)
    t = np.broadcast_to(np.arange(len(M))[:, None], (len(M), len(ids)))
    z = np.zeros_like(S)
    lift = np.zeros_like(S)

    def motion(q):
        return pose(q.reshape(-1, 3)[ids], w[ids], L)

    for it in range(6):
        P = motion(y + direction * z[..., None])
        across, along, depth = [
            d.reshape(t.shape) for d in vel(P.reshape(-1, 3), nat.yc)
        ]
        gap = depth - map_coordinates(
            O,
            [t, (across - nat.x[0]) / nat.step, (along - nat.s[0]) / nat.step],
            order=1,
        )
        val = np.min(gap, axis=0)
        lift.ravel()[ids] = np.clip(0.0037 - val, -0.014, 0.009)
        press = support_pass(P, nat, O, ids, S.shape, 0.0028, angles)
        z += (
            gf(lift * reach, (0.85, 0.88)) * 0.83
            + gf(press * reach, (0.96, 0.9)) * 0.83
        )
        z = np.clip(gf(z, (0.56, 0.56)), -0.054, 0.025)
    panel = y + direction * z[..., None]
    for _ in range(2):
        new = smooth_stress(panel, S)
        panel = blend(panel, new, fade(0.145, 0.195, S)[..., None])
    # A wave or a spell can bring an arm across the chest. Fit to the torso
    # throughout the gesture without pushing the garment out past the hand.
    ids = np.arange(22 * 37, num)

    def clear_motion(panel, view, moves, skin, attempts):
        bones = palette(sex, item, moves)
        for _ in range(attempts):
            q = pose(panel.reshape(-1, 3)[ids], w[ids], bones)
            lift = support_pass(q, view, skin, ids, S.shape, 0.0033, angles)
            if lift.max() < 0.0003:
                break
            close = gf(lift, (0.91, 0.9)) * 1.22 + 0.32 * lift
            broad = gf(maximum_filter(lift, (3, 3)), (1.41, 1.22)) * 1.10 + 0.16 * lift
            panel += (
                direction
                * (blend(close, broad, center) * fade(-0.33, -0.23, S))[..., None]
            )
        return panel

    M = np.vstack([travel, riding(sex, item, ["moor_pony-upper"], 4)])
    O = nat.outer(sex, item, M, False, False)
    O[: len(travel)] = nat.outer(sex, item, travel, True, False)
    panel = clear_motion(panel, nat, M, O, 5)
    panel = ease_lining(panel, S)
    panel = clear_motion(panel, nat, M, O, 6)
    # Also check the quickest changes of direction between the fine samples.
    live = View(sex, 0.005)
    poses = riding(sex, item, ["moor_pony-upper"])
    panel = clear_motion(
        panel, live, poses, live.outer(sex, item, poses, False, False), 5
    )
    panel = finish_clearance(sex, item, panel, w, S, direction)
    j, weight = closest(w[:num])
    checks = np.vstack((travel, poses))
    panel = refine(sex, item, panel, j, weight, u, s, S, checks, "saddle")
    # The reins hold the upper arms well forward. A single clearance
    # envelope for all spells and attacks leaves the rider's tabs floating.
    # Settle the same tabs on the coat for travel, sharing edges and pins.
    travel_cut = settle(sex, item, panel, j, weight, u, s, S, travel)
    travel_cut = refine(sex, item, travel_cut, j, weight, u, s, S, travel, "saddle")
    _, pins = pin_fit(sex, item, panel, j, weight, u, s, S, M[:1], (travel_cut,))
    return (
        retopo(panel, j, weight, u, s, S, pins, False),
        retopo(travel_cut, j, weight, u, s, S, pins, False),
    )


def finish_clearance(sex, item, panel, w, S, direction):
    """Check between the fitting poses on the actual shoulder triangles."""
    faces = np.arange(num).reshape(S.shape)[22:-1, :-1].ravel()
    triangles = quads(
        faces, faces + 1, faces + 37, faces + 38, collar_diagonals(S)[22:].ravel()
    )
    active = np.arange(22 * 37, num)
    live = View(sex, 0.005)
    # Check more densely during each transition between standstill, a walk
    # and the faster gaits. The start of each clip has the greatest change.
    movement = riding(sex, item, mounts[:-1])
    tick = np.arange(len(movement)) % 90
    samples = movement[(tick % 18 == 0) | ((tick <= 12) & (tick % 4 == 0))]
    actions = riding(sex, item, ["moor_pony-upper"])
    L = palette(sex, item, np.vstack((samples, actions)))
    O = np.vstack(
        (
            live.outer(sex, item, samples, True, False),
            live.outer(sex, item, actions, False, False),
        )
    )
    # A few millimeters of fabric around a high collar can fold through
    # itself where adjacent rows turn sharply. Share the rise along both
    # rows before pressing the yoke back onto its supports.
    for _ in range(12):
        eased = ease_lining(panel, S, 1)
        if eased is panel:
            break
        loss = ((panel - eased) * direction).sum(-1)
        lift = gf(maximum_filter(loss, 3), (1.0, 0.85))
        panel = eased + direction * (0.76 * lift.clip(0))[..., None]
    for iteration in range(8):
        p = pose(panel.reshape(-1, 3)[active], w[active], L)
        depth = live.depth(p, triangles - active[0])[0]
        a, b, c = np.nonzero((depth > 0) & (O > 0) & (depth < O + 0.0017))
        if not len(a):
            break
        goal = point(live.x[b], live.s[c], depth[a, b, c], live.yc)
        move = np.zeros(num)
        for shot in np.unique(a):
            # A corner can be considerably further away than the nearest
            # vertices of the adjacent panel. Use the whole supporting face.
            loc = a == shot
            verts = p[shot, triangles - active[0]]
            center = verts.mean(1)
            _, idx = cKDTree(center).query(goal[loc], k=12)
            u, v, z = verts[idx].transpose(2, 0, 1, 3)
            area = np.cross(v - u, z - u)
            q = goal[loc, None, :]
            axis = unit(area)
            dist = abs(((q - u) * axis).sum(-1))
            for start, end in [(u, v), (v, z), (z, u)]:
                distance = (np.cross(unit(end - start), q - start) * axis).sum(-1)
                dist += np.maximum(0.0, -distance)
            owners = idx[np.arange(len(u)), dist.argmin(1)]
            press = (
                O[a[loc], b[loc], c[loc]] - depth[a[loc], b[loc], c[loc]] + 0.0025
            ).clip(0, 0.012)
            np.maximum.at(move, triangles[owners], press[:, None])
        mm = move.reshape(S.shape)
        correction = 0.05 * mm + 1.19 * gf(maximum_filter(mm, 3), (1.49, 1.38))
        panel += direction * (correction * fade(-0.33, -0.23, S))[..., None]
    return panel
