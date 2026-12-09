"""terrain_triangulation.py: the drawn-only diagonal choice (steep-diagonal-v2) and its sampling."""
from __future__ import annotations

from pathlib import Path
import sys

import numpy as np
import pytest

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE))
import terrain_triangulation as TT


def cliff(rows=12, cols=12, seed=3):
    """A cliff running along the a-d direction over gently rolling ground."""
    rng = np.random.default_rng(seed)
    z, x = np.mgrid[0:rows, 0:cols].astype(float)
    return 6.0 * np.clip((x - z) * 0.9, -1.0, 1.0) + rng.normal(0.0, 0.05, (rows, cols))


def test_legacy_is_the_fixed_split():
    h = cliff()
    assert TT.choose(h, TT.LEGACY) is None
    rows, cols = np.nonzero(np.ones((h.shape[0] - 1, h.shape[1] - 1), bool))
    tri = TT.cell_triangles(rows, cols, h.shape[1], None)
    a = rows * h.shape[1] + cols
    assert np.array_equal(tri, np.stack((a, a + h.shape[1], a + 1, a + 1, a + h.shape[1], a + h.shape[1] + 1), axis=-1))
    assert TT.record(None, TT.LEGACY)["rule"] == TT.LEGACY


def test_only_squares_nobody_can_stand_on_are_flipped():
    h = cliff()
    flip = TT.choose(h, TT.STEEP)
    assert flip.shape == (h.shape[0] - 1, h.shape[1] - 1) and flip.any()
    first, second = TT.legacy_grades(h)
    assert np.all(first[flip] > 0.65) and np.all(second[flip] > 0.65)
    a, b, c, d = h[:-1, :-1], h[:-1, 1:], h[1:, :-1], h[1:, 1:]
    assert np.all(np.abs(a - d)[flip] < np.abs(b - c)[flip])
    # walkable ground with any twist keeps the legacy diagonal
    gentle = np.zeros((6, 6)); gentle[::2, ::2] = 0.9
    assert not TT.choose(gentle, TT.STEEP).any()


def test_flipped_triangles_cover_the_square_with_the_legacy_winding():
    h = cliff()
    flip = TT.choose(h, TT.STEEP)
    nx = h.shape[1]
    rows, cols = np.nonzero(np.ones_like(flip))
    tri = TT.cell_triangles(rows, cols, nx, flip).reshape(-1, 2, 3)
    gx, gz = np.meshgrid(np.arange(nx) * 2.0, np.arange(h.shape[0]) * 2.0)
    px, pz = gx.ravel(), gz.ravel()
    p0, p1, p2 = (np.stack([px[tri[..., k]], pz[tri[..., k]]], -1) for k in range(3))
    e1, e2 = p1 - p0, p2 - p0
    signed = e1[..., 0] * e2[..., 1] - e1[..., 1] * e2[..., 0]           # twice the plan area, sign = winding
    assert np.allclose(np.abs(signed), 4.0) and len(np.unique(np.sign(signed))) == 1
    flipped = tri[flip.ravel()]
    a = (rows * nx + cols)[flip.ravel()]
    assert np.all((flipped == a[:, None, None]).any(axis=2))             # both triangles hold corner a (the a-d cut)


def test_sample_is_the_drawn_surface():
    h = cliff()
    flip = TT.choose(h, TT.STEEP)
    gx, gz = np.meshgrid(np.arange(h.shape[1]) * 2.0, np.arange(h.shape[0]) * 2.0)
    y, _gx, _gz, inside = TT.sample(h, flip, gx, gz, 0.0, 0.0, 2.0)
    assert inside.all() and np.allclose(y, h)                            # every lattice point keeps its height
    nx = h.shape[1]
    rows, cols = np.nonzero(np.ones_like(flip))
    tri = TT.cell_triangles(rows, cols, nx, flip).reshape(-1, 3)
    cx = gx.ravel()[tri].mean(axis=1); cz = gz.ravel()[tri].mean(axis=1); cy = h.ravel()[tri].mean(axis=1)
    assert np.allclose(TT.sample(h, flip, cx, cz, 0.0, 0.0, 2.0)[0], cy)  # and every triangle's centroid lies on it
    legacy = TT.sample(h, None, cx, cz, 0.0, 0.0, 2.0)[0]
    assert np.abs(legacy - cy).max() > 0.1                               # which the fixed split does not draw


def test_record_and_override(monkeypatch):
    h = cliff()
    flip = TT.choose(h, TT.STEEP)
    r = TT.record(flip, TT.STEEP)
    assert r["drawnOnly"] is True and r["collisionSplit"] == TT.LEGACY and r["flippedSquares"] == int(flip.sum())
    assert r["maskSha256"] == TT.record(flip.copy(), TT.STEEP)["maskSha256"]
    monkeypatch.delenv(TT.ENV, raising=False)
    assert TT.rule_for("greenlight") == TT.DEFAULT
    monkeypatch.setenv(TT.ENV, "legacy")
    assert TT.rule_for("greenlight") == TT.LEGACY
    monkeypatch.setenv(TT.ENV, "steep-diagonal-v2:landfall")
    assert TT.rule_for("landfall") == TT.STEEP and TT.rule_for("greenlight") == TT.LEGACY
    monkeypatch.setenv(TT.ENV, "nonsense")
    with pytest.raises(ValueError):
        TT.rule_for("landfall")
