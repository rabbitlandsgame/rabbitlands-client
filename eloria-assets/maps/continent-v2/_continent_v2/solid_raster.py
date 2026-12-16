"""Bounded, vectorised version of collision_export.structural_mask for the island group.

The unit of work is a (triangle, potentially intersecting half-cell) pair.
Test a batch at once, keeping the reference box, tolerances, half-open winding
rule and per-mesh winding accumulator. No approximation, welding or culling
based on distance to the player. export_collision --verify-solids compares
each placement to the scalar reference before it joins the terrain mask.
"""
from __future__ import annotations

import numpy as np

import collision_export as reference

CELL = reference.CELL
TOP = reference.ACTOR_HEIGHT
BOTTOM = reference.ACTOR_FLOOR_CLEARANCE
HALF = np.array([CELL / 2, (TOP - BOTTOM) / 2, CELL / 2])
MAX_PAIRS = 65536


def _pairs(tris, surface, x0, z1):
    """Reference _window with 0.25 m margin, lazily expanded in row-major order.

    Work even if a single face spans more than MAX_PAIRS. Avoid creating a
    triangles x floor tensor or a meshgrid per triangle.
    """
    shape = surface.shape
    low, high = tris.min(axis=1), tris.max(axis=1)
    x = np.ceil((low[:, 0] - .25 - x0) / CELL - .5).clip(0, shape[1]).astype(np.intp)
    y = np.ceil((z1 - high[:, 2] - .25) / CELL - .5).clip(0, shape[0]).astype(np.intp)
    right = (np.floor((high[:, 0] + .25 - x0) / CELL - .5) + 1).clip(0, shape[1]).astype(np.intp)
    end = (np.floor((z1 - low[:, 2] + .25) / CELL - .5) + 1).clip(0, shape[0]).astype(np.intp)
    width = right - x
    stops = np.cumsum(width * (end - y))
    starts = np.r_[0, stops[:-1]]
    for first in range(0, stops[-1], MAX_PAIRS):
        index = np.arange(first, min(first + MAX_PAIRS, stops[-1]))
        face = np.searchsorted(stops, index, side="right")
        row, col = np.divmod(index - starts[face], width[face])
        row += y[face]
        col += x[face]
        floor = surface[row, col]
        # The reference also checks each face against the extrema of its
        # *whole* floor window. Reconstructing the top/bottom with centre
        # +/- half-height can differ by one ULP at exact contact.
        firsts = np.r_[0, np.flatnonzero(face[1:] != face[:-1]) + 1]
        lows = np.minimum.reduceat(floor, firsts)
        highs = np.maximum.reduceat(floor, firsts)
        for i in (0, -1):
            f = face[i]
            if starts[f] < first or stops[f] > first + len(index):
                window = surface[y[f]:end[f], x[f]:right[f]]
                lows[i], highs[i] = window.min(), window.max()
        ks = face[firsts]
        touches = (high[ks, 1] >= lows + BOTTOM) & (low[ks, 1] <= highs + TOP)
        above = high[ks, 1] > lows + TOP * .5
        repeats = np.diff(np.r_[firsts, len(face)])
        yield (face, row, col, low[face], high[face], floor,
               np.repeat(touches, repeats), np.repeat(above, repeats))


def _overlap(tris, cx, cy, cz):
    """Separating axes after the three coordinate axes have passed."""
    edges = np.roll(tris, -1, axis=1) - tris
    axes = [np.cross(edges[:, 0], edges[:, 1])]
    axes.extend(np.cross(edge, axis) for edge in edges.transpose(1, 0, 2) for axis in np.eye(3))
    possible = np.ones(len(tris), dtype=bool)
    for axis in axes:
        if not possible.any():
            break
        projections = (tris @ axis[:, :, None])[:, :, 0]
        center = cx * axis[:, 0] + cy * axis[:, 1] + cz * axis[:, 2]
        radius = (np.abs(axis)[:, None, :] @ HALF)[:, 0]
        short = (axis[:, None, :] @ axis[:, :, None])[:, 0, 0] < 1e-18
        possible &= short | ((projections.min(axis=1) - center <= radius + 1e-9)
                             & (projections.max(axis=1) - center >= -radius - 1e-9))
    return possible


def _crossings(tris, gx, gz, floor):
    """Signed vertical ray above the actor midpoint, including a shared edge once."""
    a, b, c = tris.transpose(1, 0, 2)
    normal = np.cross(b - a, c - a)
    live = np.abs(normal[:, 1]) >= 1e-10
    result = np.zeros(len(tris), dtype=np.int16)
    if not live.any():
        return result
    normal, a = normal[live], a[live]
    gx, gz = gx[live], gz[live]
    hit = a[:, 1] - (normal[:, 0] * (gx - a[:, 0]) + normal[:, 2] * (gz - a[:, 2])) / normal[:, 1]
    inside = hit > floor[live] + TOP * .5
    vertices = tris[live, :, ::2].copy()
    # Positive normal.y means clockwise in x,z.
    flip = normal[:, 1] > 0
    vertices[flip] = vertices[flip][:, [0, 2, 1]]
    for i in range(3):
        start = vertices[:, i]
        edge = vertices[:, (i + 1) % 3] - start
        side = edge[:, 0] * (gz - start[:, 1]) - edge[:, 1] * (gx - start[:, 0])
        inclusive = (edge[:, 1] > 0) | ((edge[:, 1] == 0) & (edge[:, 0] < 0))
        inside &= (side > 1e-9) | ((np.abs(side) <= 1e-9) & inclusive)
    result[live] = np.where(flip, 1, -1) * inside
    return result


def structural_mask(groups, surface, x0, z1):
    """One placement's contact and interior occupancy, in the original half-cell frame."""
    blocked = np.zeros(surface.shape, dtype=bool)
    for triangles, closed in groups:
        if not len(triangles):
            continue
        # The exporter places meshes in double precision. Keep reference
        # arithmetic for other callers and for very small meshes.
        if surface.dtype != np.float64 or triangles.dtype != np.float64 or len(triangles) < 4:
            blocked |= reference.structural_mask([(triangles, closed)], surface, x0, z1)
            continue
        region = reference._window(triangles.reshape(-1, 3), surface.shape, x0, z1)
        ground = surface[region]
        if (not ground.size or triangles[:, :, 1].max() < ground.min() + BOTTOM
                or triangles[:, :, 1].min() > ground.max() + TOP):
            continue
        winding = np.zeros(surface.shape, dtype=np.int16) if closed else None
        for face, r, c, low, high, floor, touches, above in _pairs(triangles, surface, x0, z1):
            cx = x0 + (c + .5) * CELL
            cz = z1 - (r + .5) * CELL
            cy = floor + (BOTTOM + TOP) * .5
            test = (touches & ~blocked[r, c]
                    & (cx + HALF[0] >= low[:, 0]) & (cx - HALF[0] <= high[:, 0])
                    & (cy + HALF[1] >= low[:, 1]) & (cy - HALF[1] <= high[:, 1])
                    & (cz + HALF[2] >= low[:, 2]) & (cz - HALF[2] <= high[:, 2]))
            if test.any():
                hit = _overlap(triangles[face[test]], cx[test], cy[test], cz[test])
                blocked[r[test][hit], c[test][hit]] = True
            if closed:
                above &= ~blocked[r, c]
                if above.any():
                    contribution = _crossings(triangles[face[above]], cx[above], cz[above], floor[above])
                    # Several faces can meet one cell. Fancy-index addition
                    # alone would drop all but one of their contributions.
                    np.add.at(winding, (r[above], c[above]), contribution)
        if closed:
            blocked |= winding != 0
    return blocked
