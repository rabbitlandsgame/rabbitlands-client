"""Bake sparse mount weights from sample_mount_skins.gd (NumPy + SciPy).

Fit the edge lengths and tangents of the rendered surface across the
game's poses. Neighbours can lend a joint across a hard assignment.
Keep the original skin stride, seam splits, materials and bone order.
Validate the packed result against the full set of recorded matrices.
"""

import argparse
import base64
import hashlib
import json
import os
import zlib
from pathlib import Path

# Small matrix blocks are faster on a single thread. Set before importing NumPy.
for var in ("OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "OMP_NUM_THREADS"):
    os.environ[var] = "1"

import numpy as np
from numpy.linalg import norm
from scipy.optimize import minimize
from scipy.sparse import csr_matrix


def capture(folder, name, entry):
    n = entry["vertices"]
    dim = entry["width"]
    with (folder / (name + ".meshbin")).open("rb") as f:
        v = np.fromfile(f, "<f4", n * 3).reshape(n, 3)
        b = np.fromfile(f, "<i4", n * dim).reshape(n, dim)
        w = np.fromfile(f, "<f4", n * dim).reshape(n, dim)
        tris = np.fromfile(f, "<i4").reshape(-1, 3)
    matrices = np.fromfile(folder / (name + ".poses"), "<f4").reshape(
        384 + 11 * 124, len(entry["names"]), 4, 3
    )
    # Solve once per distinct vertex, including atlas seams.
    _, ids, inverse = np.unique(v, axis=0, return_index=True, return_inverse=True)
    ix = inverse.ravel()
    triangles = ix[tris]
    edges = np.stack([triangles[:, [0, 1]], triangles[:, [1, 2]], triangles[:, [2, 0]]], 1)
    edges = np.unique(np.sort(edges.reshape(-1, 2), axis=1), axis=0)
    return v[ids], b[ids], w[ids], ix, edges, matrices


def sample(matrices):
    # Four paces, then the preparation, impact, recovery and release of
    # each attack. Outliers in the remaining frames feed back into the fit.
    cuts = matrices[384:].reshape(11, 124, *matrices.shape[1:])
    beats = cuts[:, [12, 39, 44, 49, 57, 65, 75, 105]]
    return np.concatenate([matrices[:384:16], beats.reshape(-1, *matrices.shape[1:])])


def positions(t, v, b, w):
    # Linear skinning. Pre-multiply the bind vector by each bone's weight.
    buf = np.zeros((len(v), t.shape[1], 4), np.float32)
    h = np.column_stack([v, np.ones(len(v), np.float32)])
    for j in range(b.shape[1]):
        buf[np.arange(len(v)), b[:, j]] += h * w[:, j, None]
    m = buf.reshape(len(v), -1)
    return np.stack([m @ t[:, :, :, d].reshape(len(t), -1).T.copy() for d in range(3)], -1).transpose(
        1, 0, 2
    )


def movable(count, a, c, ratio, x):
    severity = np.maximum(ratio.max(0) - 1.50, 0.53 - ratio.min(0))
    score = np.zeros(count)
    for end in (a, c):
        np.maximum.at(score, end, severity)
    mask = include_neighbours(score > 0, a, c)
    return mask & ((x[:, :, 1].min(0) > 0.055) | (score > 0.62))


def include_neighbours(mask, a, c):
    adj = mask[a] | mask[c]
    mask[a[adj]] = True
    mask[c[adj]] = True
    return mask


def basis_reference(V, B, W, a, c, X):
    # Predict tangents with the original rotation field. Give both
    # endpoints equal influence, even across a hard bind boundary.
    field = np.zeros((len(V), X.shape[1]))
    for j in range(B.shape[1]):
        field[np.arange(len(V)), B[:, j]] += W[:, j]
    T = (field @ X[:, :, :3].transpose(1, 0, 2, 3).reshape(X.shape[1], -1)).reshape(len(V), len(X), 3, 3)
    dirs = np.einsum("vi,vfij->vfj", V[a] - V[c], T[a] + T[c])
    return dirs / norm(dirs, axis=2)[:, :, None].clip(1.0e-7)


def basis(v, b, w, src, mask):
    # each column of the deformation matrix corresponds to a nonzero component
    live = (w > 0) & mask[:, None]
    u, t = np.nonzero(live)
    P = np.column_stack([v[u], np.ones(len(u))])
    point = np.einsum("vi,vfij->vfj", P, src.transpose(1, 0, 2, 3)[b[u, t]]).copy()
    return u, t, point


def objective(q, v, b, w, a, c, src, X, s, mask):
    """Loss and analytic gradient on a local set of active influences."""
    foot = X[:, :, 1].min(0)
    u, t, Y = basis(v, b, w, src, mask)
    r = np.where(mask[a] | mask[c])[0]
    p, h = a[r], c[r]
    length = s[r]
    ar = np.unique(np.r_[p, h])
    value = X[:, ar, :].transpose(1, 0, 2).copy()
    ix = np.searchsorted(ar, u)
    head = np.searchsorted(ar, p)
    tail = np.searchsorted(ar, h)
    m = len(ar)
    e = len(r)
    nf = len(src)
    diff = csr_matrix(
        (np.r_[np.ones(e), -np.ones(e)], (np.tile(np.arange(e), 2), np.r_[head, tail])), shape=(e, m)
    )
    back = diff.T.tocsr()
    take = csr_matrix((np.ones(len(u)), (ix, np.arange(len(u)))), shape=(m, len(u)))
    raw = np.array(w[u, t], float)
    sums = np.bincount(ix, raw)
    raw /= sums[ix]
    # Move relative to each vertex's old target. Penalize weight shifts and contour drift.
    Y = Y - value[ix]
    wt = q.get("wt", 0.29)
    shift = q.get("shift", 0.104)
    move = (1.0 + 3.0 * np.maximum(0.0, 1.0 - foot[ar].clip(0.0) / 0.058))[:, None] / shift
    scale = length.clip(0.013, 0.09)
    ref = length / scale
    kappa = q.get("bias", 1.4)
    drift = q.get("drift", 0.008)
    source_b, source_w = q["input"]
    axis = basis_reference(v, source_b, source_w, p, h, src)

    def fun(y):
        # Normalize each vertex separately. Accumulate edge forces at
        # both ends before differentiating through that normalization.
        n = np.maximum(0.0001, np.bincount(ix, y, minlength=m))
        z = y / n[ix]
        offset = take @ (Y.reshape(len(u), -1) * z[:, None])
        raw_edges = (diff @ (value.reshape(m, -1) + offset)).reshape(e, nf, 3)
        length = np.sqrt(np.einsum("ijk,ijk->ij", raw_edges, raw_edges) + 1.0e-14)
        strain = length / scale[:, None]
        rn = ref[:, None]
        extension = np.maximum(0.0, strain - 1.30 * rn)
        fold = np.minimum(0.0, strain - 0.61 * rn)
        bend = strain - rn
        # Cap outliers over all the sampled strides
        e2 = extension**2 + 0.44 * fold**2 + drift * bend**2
        axial = np.einsum("ijk,ijk->ij", raw_edges, axis) / scale[:, None]
        fold2 = np.minimum(0.0, axial - 0.33 * rn)
        e2 += 0.52 * fold2**2
        total = 1.0 / nf + kappa * e2
        cost = np.sum((1.0 / nf + 0.5 * kappa * e2) * e2)
        grad = total * (extension + 0.44 * fold + drift * bend) / (length * scale[:, None])
        if q.get("refine"):
            excess = np.maximum(0.0, strain / rn - 1.70)
            cost += np.sum(excess**2) * 72.0
            grad += 72.0 * excess / (length * scale[:, None] * rn)
        valueg = back @ (
            (
                grad[:, :, None] * raw_edges + (0.52 * total * fold2 / scale[:, None])[:, :, None] * axis
            ).reshape(e, -1)
        )
        dev = z - raw
        novel = offset * move
        cost += wt * (dev @ dev) + np.sum(novel * novel) / nf
        valueg += novel * move / nf
        # Keep the support height of each toe.
        cut = np.minimum(0.0, offset[:, 1::3] + np.maximum(0.001, value[:, :, 1] - 0.003))
        cost += np.sum(cut * cut) * 1.0e4
        valueg[:, 1::3] += cut * 1.0e4
        gf = np.einsum("ij,ij->i", valueg[ix], Y.reshape(len(u), -1)) + wt * dev
        gr = (gf - np.bincount(ix, gf * z, minlength=m)[ix]) / n[ix]
        return cost, 2.0 * gr

    return fun, (q["seed"][u, t] if "seed" in q else raw), u, t


def expand(mask, v, b, w, a, c, s, init):
    # Let a vertex borrow up to three local joints. Stronger, nearer
    # neighbours matter most along highly distorted edges.
    wide = b.shape[1] + 3
    links = [{} for _ in v]
    ratio = np.clip((np.maximum(init.max(0), 1.0 / init.min(0).clip(0.25)) - 1.25), 0.1, 1.5)
    for i, j, x, r in zip(a, c, s, ratio):
        if not (mask[i] or mask[j]):
            continue
        for u, z in ((i, j), (j, i)):
            if not mask[u]:
                continue
            for bi, wt in zip(b[z], w[z]):
                if wt > 0.05:
                    links[u][bi] = links[u].get(bi, 0.0) + wt * r / max(0.035, x)
    B = np.zeros((len(v), wide), int)
    W = np.zeros((len(v), wide))
    B[:, : b.shape[1]] = b
    W[:, : w.shape[1]] = w
    for i in np.flatnonzero(mask):
        existing = set(b[i][w[i] > 0])
        candidates = sorted(((r, j) for j, r in links[i].items() if j not in existing), reverse=True)
        holes = np.flatnonzero(W[i] == 0.0)
        for t, (_, name) in zip(holes, candidates[:3]):
            B[i, t] = name
            W[i, t] = 1.0e-12
    return B, W


def optimise(config, v, b, w, a, c, src, X, s, mask):
    fn, seed, u, t = objective(config, v, b, w, a, c, src, X, s, mask)
    result = minimize(
        fn,
        seed,
        method="L-BFGS-B",
        jac=True,
        bounds=[(0.0, 2.0)] * len(seed),
        options={"maxiter": config.get("iters", 135), "ftol": 1e-8, "maxcor": 8},
    )
    y = result.x
    z = y / np.bincount(u, y)[u]
    w1 = w.copy().astype(float)
    w1[u, t] = z
    if not np.isfinite(w1).all():
        raise ValueError("Invalid solution")
    return w1


def fit(v, bind, weights, edges, matrices):
    a, c = edges.T
    # Start with all ordinary strides and attacks, then concentrate on the
    # smaller neighbourhoods responsible for the most overstretched edges.
    rest = v.astype(float) * norm(matrices[0, 0, 0])
    s = norm(rest[a] - rest[c], axis=1)
    use = s > 0.002
    src = sample(matrices)
    points = positions(src, v, bind, weights)
    ratio = norm(points[:, a[use]] - points[:, c[use]], axis=2) / s[use]
    mask = movable(len(v), a[use], c[use], ratio, points)
    config = dict(input=(bind, weights))
    U, W = patch(
        config,
        mask,
        v,
        bind,
        weights,
        a[use],
        c[use],
        src.astype(float),
        points.astype(float),
        s[use],
        ratio,
    )
    s = norm(v[a] - v[c], axis=1) * norm(matrices[0, 0, 0])
    valid = s > 0.005
    a = a[valid]
    c = c[valid]
    s = s[valid]
    # Tighten the tail of the distribution. Measure every sample after
    # each pass and include each offending edge's own worst frame.
    for tolerance, threshold, context, cycles, penalty, drift in [
        (1.82, 1.76, 1.61, 2, 1.2, 0.05),
        (1.77, 1.735, 1.48, 4, 0.8, 0.044),
    ]:
        for _ in range(cycles):
            peak, at, _ = measure(v, U, W, matrices, a, c, s)
            if peak.max() < tolerance:
                break
            mask = np.zeros(len(v), bool)
            mask[a[peak > threshold]] = True
            mask[c[peak > threshold]] = True
            mask = include_neighbours(mask, a, c)
            selected = matrices[np.unique(at[(peak > context) & (mask[a] | mask[c])])]
            frames = np.concatenate([src[::2], selected])
            x = positions(frames, v, U, W)
            ratio = norm(x[:, a] - x[:, c], axis=2) / s
            mask &= x[:, :, 1].min(0) > 0.036
            config.update(wt=penalty, shift=drift, bias=0.95, drift=0.015, iters=145, refine=True)
            U, W = patch(config, mask, v, U, W, a, c, frames, x, s, ratio)
    return U, W


def patch(config, mask, v, b, w, a, c, src, x, s, ratio):
    if not mask.any():
        return b, w
    B, Z = expand(mask, v, b, w, a, c, s, ratio)
    first = optimise(config, v, B, Z, a, c, src, x, s, mask)
    # Refit with the original four/eight influence budget.
    pick = np.argsort(-first, axis=1)[:, : b.shape[1]]
    C, D = np.take_along_axis(B, pick, axis=1), np.take_along_axis(Z, pick, axis=1)
    seed = np.take_along_axis(first, pick, axis=1)
    seed /= seed.sum(1, keepdims=True)
    active = mask & ((D > 0).sum(1) > 1)
    result = optimise(dict(config, seed=seed), v, C, D, a, c, src, x, s, active)
    C[~mask] = b[~mask]
    result[~mask] = w[~mask]
    return C, result


def measure(v, b, w, series, a, c, s):
    peak = np.zeros(len(a))
    at = np.zeros(len(a), int)
    low = []
    for l in range(0, len(series), 80):
        y = positions(series[l : l + 80], v, b, w)
        r = norm(y[:, a] - y[:, c], axis=2) / s
        worst = r.max(0)
        at[worst > peak] = r.argmax(0)[worst > peak] + l
        peak = np.maximum(peak, worst)
        low.extend(y[:, :, 1].min(1))
    return peak, at, np.array(low)


def records(v, bind, weights, ix, joints, weights_new, names, prune=0.00025):
    # Treat each quantized position as one point despite UV seams, and
    # require exactly the same sum even with eight influences.
    n = len(v)
    assert n < 65536

    def array(b, w):
        f = np.zeros((n, len(names)))
        for z in range(b.shape[1]):
            f[np.arange(n), b[:, z]] += w[:, z]
        return f

    base = array(bind, weights)
    fitted = array(joints, weights_new)
    changed = abs(fitted - base).max(1) > prune
    slots = np.where(changed[ix])[0]
    uv = ix[slots]
    ordered = np.argsort(-weights_new, axis=1, kind="stable")
    w = np.take_along_axis(weights_new, ordered, axis=1)
    b = np.take_along_axis(joints, ordered, axis=1)
    # Godot stores unsigned 16-bit weights. An unchanged eight-slot row
    # can lose one count per slot on import. Check the integer budget on
    # those rows and keep the tighter bound on every edited row.
    assert np.min(w) >= 0.0
    assert np.all(abs(w[changed].sum(1) - 1.0) < 1.0e-4)
    native = np.rint(w[~changed] * 65535).sum(1)
    assert np.all(abs(native - 65535) <= w.shape[1])
    summed = np.rint(w.cumsum(1) * (65535 / w.sum(1, keepdims=True))).astype(int)
    q = np.diff(summed, axis=1, prepend=0)
    b[q == 0] = 0
    assert np.min(q) >= 0 and np.all(q.sum(1) == 65535)
    blob = np.column_stack([slots, b[uv], q[uv]]).astype("<u2").tobytes()
    item = {
        "vertices": len(ix),
        "influences": b.shape[1],
        "changed": len(slots),
        "positions": hashlib.sha256(v[ix].astype("<f4").tobytes()).hexdigest(),
        "bindings": hashlib.sha256("|".join(names).encode()).hexdigest(),
        "rows": base64.b64encode(zlib.compress(blob, 9)).decode("ascii"),
    }
    new = np.where(changed[:, None], b, bind), np.where(changed[:, None], q / 65535, weights)
    return item, new


def check(name, v, b, w, packed, edges, matrices):
    a, c = edges.T
    s = norm(v[a] - v[c], axis=1) * norm(matrices[0, 0, 0])
    mask = s > 0.005
    args = matrices, a[mask], c[mask], s[mask]
    before, _, low = measure(v, b, w, *args)
    after, _, fitted = measure(v, *packed, *args)
    delta = abs(low - fitted).max()
    print(
        f"{name}: maximum stretch {before.max():.3f} to {after.max():.3f}, largest floor change {1000*delta:.3f} mm",
        flush=True,
    )
    if not np.isfinite(after).all() or after.max() >= 1.85 or delta > 0.001:
        raise ValueError(f"Inspect {name} before using this fit")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    index = json.loads((args.samples / "mounts.json").read_text(encoding="utf-8"))
    out = {}
    for name, entry in index.items():
        v, b, w, ix, edges, matrices = capture(args.samples, name, entry)
        U, W = fit(v, b, w, edges, matrices)
        row, packed = records(v, b, w, ix, U, W, entry["names"])
        check(name, v, b, w, packed, edges, matrices)
        out[name] = row
    args.destination.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
