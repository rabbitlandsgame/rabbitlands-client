"""Station indexing shared by the lining, woven trim, pins and outer fabric."""

import numpy as np


def make_grid():
    rows, cols = 63, 37
    idx = np.arange(rows * cols).reshape(rows, cols)
    X, Y = np.meshgrid(np.arange(cols - 1), np.arange(rows - 1))
    a = idx[:-1, :-1]
    cells = np.stack([a, a + 1, a + cols, a + cols + 1], axis=2)
    vertical = (X < 2) | (X >= cols - 3)
    horizontal = ((Y < 1) | (Y >= rows - 3)) & ~vertical
    c = np.unique(cells[~(vertical | horizontal)])
    v = np.unique(cells[vertical])
    h = np.unique(cells[horizontal])
    edge = np.unique(np.concatenate([idx[0], idx[-1], idx[:, 0], idx[:, -1]]))
    full = np.arange(idx.size)
    return [c, np.r_[v, h, np.arange(idx.size, idx.size + 444)], np.r_[edge, -full - 1]]


maps = make_grid()
ref = np.concatenate(maps)
stations = np.where(ref >= 0, ref, -1 - ref)
total = stations.max() + 1
pins = np.arange(2331, total)
num = 2331


def fit(geometry, rider=False):
    v, j, w, uv, fs = geometry
    assert len(v) == len(ref)
    loc = np.zeros((total, 3))
    norm = np.zeros_like(loc)
    loc[ref[ref >= 0]] = v[ref >= 0]
    assert abs(loc[ref[ref >= 0]] - v[ref >= 0]).max() < 1e-6
    norm[:num] = (loc[:num] - v[-num:]) / 0.0034
    assert np.max(abs(np.linalg.norm(norm[:num], axis=1) - 1)) < 1.0e-4
    f = fs[1]
    f = f[ref[f[:, 0]] >= num]
    r, s, t = v[f].transpose(1, 0, 2)
    face = np.cross(t - r, s - r)
    for i in range(3):
        np.add.at(norm, ref[f[:, i]], face)
    assert np.min(np.linalg.norm(norm[pins], axis=1)) > 1.0e-8
    norm /= np.linalg.norm(norm, axis=1)[:, None]
    if rider:
        # The seated yoke blends both collarbones at the center.
        bones, weights = j, w
    else:
        # Give the upper anchor four stable body-owned slots. Use one torso joint
        # plus the adjacent collarbone, neck and head, including in mirrored sets.
        body = (np.sum(w * (j < 12), axis=1) < 1.0e-7) & (stations >= 37 * 40)
        flat = np.zeros((len(w), 17))
        np.add.at(flat, (np.arange(len(w))[:, None], j), w)
        side = flat[:, 13] >= flat[:, 14]
        side = np.where(
            (flat[:, 13] + flat[:, 14]) < 1.0e-7, loc[stations, 0] >= 0.0, side
        )
        bones = np.zeros_like(j)
        weights = np.zeros_like(w)
        bones[:, :4] = np.stack(
            (
                np.full(len(w), 12),
                np.where(side, 13, 14),
                np.full(len(w), 15),
                np.full(len(w), 16),
            ),
            1,
        )
        weights[:, :4] = np.take_along_axis(flat, bones[:, :4], axis=1)
        weights[~body] = w[~body]
        bones[~body] = j[~body]
        assert np.max(abs(np.sum(weights, axis=1) - 1)) < 1.0e-5
    weights = np.rint(weights * 8192).astype(int)
    highest = np.argmax(weights, axis=1)
    weights[np.arange(len(w)), highest] += 8192 - weights.sum(1)
    weights = weights.astype("f") / 8192
    start = 0
    result = []
    for faces, id in zip(fs, maps):
        sl = slice(start, faces.max() + 1)
        assert sl.stop - sl.start == len(id)
        result.append(
            (
                id.astype("i"),
                uv[sl].astype("f"),
                (faces - start).astype("i"),
                bones[sl].astype("i"),
                weights[sl].astype("f"),
            )
        )
        start = sl.stop

    def snap(a, k):
        return (np.rint(a * k) / k).astype("f")

    return (snap(loc, 16384), snap(norm, 4096), result)
