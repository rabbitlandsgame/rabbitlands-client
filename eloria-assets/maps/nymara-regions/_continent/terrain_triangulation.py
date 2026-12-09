"""Per-square terrain diagonals: which of a 2 m lattice square's two diagonals splits it into the two drawn triangles.

The legacy split is fixed: every square (corners a = (ix, iz), b = (ix + 1, iz), c = (ix, iz + 1), d = (ix + 1, iz + 1))
is cut along its b-c diagonal, so u + v <= 1 is the first triangle (a, c, b) and the rest is (b, c, d). A cliff or a
shoreline that runs along the other (a-d) direction then crosses every fold and draws as a sawtooth of steps: the
teeth under Greenlight's sea wall, the stair-stepped beaches, the striped cliff faces.

Rule steep-diagonal-v2 (2026-12-08): cut a square along a-d instead when
  - the four corners twist by more than TWIST metres (|a + d - b - c|, twice the height the two choices disagree by
    at the centre) and a-d is the diagonal whose ends lie closer in height (|a - d| < |b - c|), so the fold follows
    the contour as a cliff edge or a waterline does; and
  - nobody can stand on the square's ground: both of its legacy triangles are steeper than STEEP_GRADE (the collision
    exporter opens ground no steeper than 0.65).
The second condition makes the rule DRAWN ONLY. export_collision.py keeps sampling the ground on the legacy split
everywhere, so the collision, the served walk grid and every certified server file are the same bit for bit; on the
squares this rule flips, the legacy ground is closed in every raster cell, so no actor, marker or route stands on a
surface that is drawn differently from the one the server walks. (slope-diagonal-v1, the 2026-11-16 prototype, had
only the first condition and changed the collision with it: the walk grid and reach moved, and it was not shipped.)

The choice is a pure function of the resolved heights the bake writes, so two isles that share a border square draw it
the same way. publish_client.py records the rule, its parameters, the flipped-square count and the SHA-256 of the
packed mask in the package manifest's navigation block.

RL_TERRAIN_TRIANGULATION overrides the rule for a run: "legacy" (the fixed u + v <= 1 split, bit for bit, as every
package before 2026-12-08), "steep-diagonal-v2", either followed by ":map,map" to apply it to those maps only.
"""
from __future__ import annotations

import hashlib
import os

import numpy as np

ENV = "RL_TERRAIN_TRIANGULATION"
LEGACY = "legacy-uv-v1"
STEEP = "steep-diagonal-v2"
DEFAULT = STEEP
TWIST = 0.30            # metres: |a + d - b - c| below this keeps the legacy diagonal
MARGIN = 0.05           # metres: a-d must be at least this much closer in height than b-c
STEEP_GRADE = 0.66      # both legacy triangles steeper than this: no ground cell of the square is open (limit 0.65)


def rule_for(region=None):
    """The rule this run applies to `region`: DEFAULT unless the environment names another, or other maps."""
    value = os.environ.get(ENV, "").strip()
    if not value:
        return DEFAULT
    name, _, maps = value.partition(":")
    name = {"legacy": LEGACY}.get(name, name)
    if name not in (LEGACY, STEEP):
        raise ValueError(f"{ENV}={value!r}: the rules are {STEEP!r} and 'legacy'")
    if maps and region is not None and region not in {m.strip() for m in maps.split(",")}:
        return LEGACY if name == STEEP else DEFAULT
    return name


def legacy_grades(heights, cell=2.0):
    """Grade (rise over run) of each square's two legacy triangles, (a, c, b) and (b, c, d)."""
    h = np.asarray(heights, float)
    a, b, c, d = h[:-1, :-1], h[:-1, 1:], h[1:, :-1], h[1:, 1:]
    return np.hypot(b - a, c - a) / cell, np.hypot(d - c, d - b) / cell


def choose(heights, rule=DEFAULT, *, cell=2.0, twist=TWIST, margin=MARGIN):
    """The flip mask, (rows - 1, cols - 1) bool: True where the square is cut along a-d. None for LEGACY."""
    if rule == LEGACY:
        return None
    if rule != STEEP:
        raise ValueError(f"unknown terrain triangulation rule {rule!r}")
    h = np.asarray(heights, float)
    a, b, c, d = h[:-1, :-1], h[:-1, 1:], h[1:, :-1], h[1:, 1:]
    with np.errstate(invalid="ignore"):
        flip = (np.abs(a + d - b - c) > twist) & (np.abs(a - d) + margin < np.abs(b - c))
        first, second = legacy_grades(h, cell)
        flip &= (first > STEEP_GRADE) & (second > STEEP_GRADE)
    return np.where(np.isfinite(a + b + c + d), flip, False)


def record(flip, rule):
    """What a publication states about its drawn triangulation."""
    if flip is None or rule == LEGACY:
        return {"rule": LEGACY, "split": "u + v <= 1 (b-c diagonal) in every square"}
    packed = np.packbits(np.ascontiguousarray(flip, bool), axis=None)
    return {"rule": rule, "twistMetres": TWIST, "marginMetres": MARGIN, "steepGrade": STEEP_GRADE,
            "drawnOnly": True, "collisionSplit": LEGACY, "squares": list(map(int, flip.shape[::-1])),
            "flippedSquares": int(flip.sum()),
            "maskSha256": hashlib.sha256(packed.tobytes() + str(flip.shape).encode()).hexdigest()}


def cell_triangles(rows, cols, nx, flip=None):
    """Vertex indices (n, 6) of the two triangles of each square (rows, cols index the square's a corner) in the
    winding the legacy Terrain_ mesh uses: legacy (a, c, b), (b, c, d); flipped (a, c, d), (a, d, b)."""
    rows, cols = np.asarray(rows), np.asarray(cols)
    a = rows * nx + cols
    legacy = np.stack((a, a + nx, a + 1, a + 1, a + nx, a + nx + 1), axis=-1)
    if flip is None:
        return legacy
    flipped = np.stack((a, a + nx, a + nx + 1, a, a + nx + 1, a + 1), axis=-1)
    return np.where(np.asarray(flip[rows, cols])[..., None], flipped, legacy)


def sample(heights, flip, x, z, x0=0.0, z0=0.0, cell=2.0, *, clip=True):
    """Height and the triangle's (dh/dx, dh/dz) at (x, z) on the drawn triangles. With clip, points beyond the
    lattice clamp onto its edge squares (world_layout.triangle_sample's rule); without, they are NaN."""
    h = np.asarray(heights, float)
    x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float))
    fx, fz = (x - x0) / cell, (z - z0) / cell
    inside = (fx >= 0) & (fz >= 0) & (fx <= h.shape[1] - 1) & (fz <= h.shape[0] - 1)
    if clip:
        fx = np.clip(fx, 0, h.shape[1] - 1.0000001)
        fz = np.clip(fz, 0, h.shape[0] - 1.0000001)
    ix = np.clip(np.floor(np.nan_to_num(fx)).astype(np.int64), 0, h.shape[1] - 2)
    iz = np.clip(np.floor(np.nan_to_num(fz)).astype(np.int64), 0, h.shape[0] - 2)
    u, v = fx - ix, fz - iz
    a, b, c, d = h[iz, ix], h[iz, ix + 1], h[iz + 1, ix], h[iz + 1, ix + 1]
    low = u + v <= 1
    y = np.where(low, a + (b - a) * u + (c - a) * v, d + (c - d) * (1 - u) + (b - d) * (1 - v))
    gx = np.where(low, b - a, d - c)
    gz = np.where(low, c - a, d - b)
    if flip is not None:
        f = np.asarray(flip)[iz, ix]
        upper = u >= v                     # triangle (a, b, d)
        fy = np.where(upper, a + (b - a) * u + (d - b) * v, a + (d - c) * u + (c - a) * v)
        y = np.where(f, fy, y)
        gx = np.where(f, np.where(upper, b - a, d - c), gx)
        gz = np.where(f, np.where(upper, d - b, c - a), gz)
    if not clip:
        y = np.where(inside, y, np.nan)
    return y, gx / cell, gz / cell, inside
