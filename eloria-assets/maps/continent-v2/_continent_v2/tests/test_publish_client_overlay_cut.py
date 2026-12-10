"""Overlay faces are cut by whole cells, as the terrain is; a road's faces one cell further.

publish_client.py cuts the Terrain_ mesh by cell: a 2 m cell belongs to the territory whose ownership polygon holds
the cell's centre. The authored overlays (the base ground, patches, roads) were cut by the polygon at each face's own
centre instead. Along a border that runs at a slant through the lattice the two disagree in half of every border
cell: the triangle beyond the line went to the neighbour, who has no cell there, so nobody drew it. In game that was
a row of triangular holes in the base ground along every slanted isle border, with the bare terrain's own paint in
them, and a road that crossed the border lost its bed in each (pinebrow R41 at landfall, 2026-12-09).

cell_owner_at gives a face the owner of the cell it lies in. cells_and_neighbours grows the owned cells by one ring
for a road's faces, so the road field baked from them still covers the road at the last owned ground.

    python -m pytest eloria-assets/maps/continent-v2/_continent_v2/tests/test_publish_client_overlay_cut.py -q
"""
from __future__ import annotations

from pathlib import Path
import sys

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import publish_client as PC  # noqa: E402

CELL = PC.CELL
ORIGIN = (100.0, -40.0)
NX = NZ = 24


def slanted_territory():
    """Cells whose centre lies under a slanted border, as open_territory's cell_inside, and the polygon test."""
    def inside(x, z):
        return (np.asarray(z, float) - ORIGIN[1]) < 0.37 * (np.asarray(x, float) - ORIGIN[0]) + 13.3
    gx, gz = np.meshgrid(ORIGIN[0] + np.arange(NX) * CELL, ORIGIN[1] + np.arange(NZ) * CELL)
    return inside, inside(gx + CELL / 2, gz + CELL / 2), gx, gz


def cell_triangle_centres(gx, gz):
    """The centres of the two triangles of every cell (the legacy u + v <= 1 split)."""
    third = CELL / 3
    return (np.stack([gx + third, gx + 2 * third]), np.stack([gz + third, gz + 2 * third]))


def test_every_triangle_of_an_owned_cell_is_kept_and_none_of_another():
    inside, cell_inside, gx, gz = slanted_territory()
    owner = np.where(cell_inside, 0, -1)
    tx, tz = cell_triangle_centres(gx, gz)
    kept = PC.cell_owner_at(owner, ORIGIN, tx, tz) >= 0
    assert (kept == cell_inside[None]).all()
    # The polygon at the face's centre, the cut before, drops or adds a triangle in border cells.
    by_polygon = inside(tx, tz)
    dropped = cell_inside[None] & ~by_polygon
    added = ~cell_inside[None] & by_polygon
    assert dropped.any() and added.any()


def test_points_outside_the_grid_have_no_owner():
    owner = np.zeros((NZ, NX), int)
    x = np.array([ORIGIN[0] - 0.01, ORIGIN[0] + NX * CELL + 0.01, ORIGIN[0] + 1.0, ORIGIN[0] + 1.0])
    z = np.array([ORIGIN[1] + 1.0, ORIGIN[1] + 1.0, ORIGIN[1] - 0.01, ORIGIN[1] + NZ * CELL + 0.01])
    assert (PC.cell_owner_at(owner, ORIGIN, x, z) == -1).all()
    assert PC.cell_owner_at(owner, ORIGIN, np.array([ORIGIN[0]]), np.array([ORIGIN[1]]))[0] == 0


def test_a_road_keeps_one_ring_of_cells_past_the_border():
    _inside, cell_inside, _gx, _gz = slanted_territory()
    near = PC.cells_and_neighbours(cell_inside)
    assert (near[cell_inside]).all()
    ring = near & ~cell_inside
    assert ring.any()
    rows, cols = np.nonzero(ring)
    for row, col in zip(rows, cols):
        block = cell_inside[max(row - 1, 0):row + 2, max(col - 1, 0):col + 2]
        assert block.any(), (row, col)
    # Exactly one ring: every cell beside an owned cell, and no cell two away from all of them.
    rows, cols = np.nonzero(~near)
    for row, col in zip(rows, cols):
        assert not cell_inside[max(row - 1, 0):row + 2, max(col - 1, 0):col + 2].any(), (row, col)
    assert not cell_inside.all() and not PC.cells_and_neighbours(np.zeros((4, 4), bool)).any()


def test_ground_regions_lose_their_clip_only_while_the_overlays_are_built():
    """A patch is painted on whole owned cells: its clip polygon (the ownership line) would cut every border cell
    in two, and the half beyond the line is nobody else's to paint."""
    clip = [[0.0, 0.0], [10.0, 0.0], [0.0, 10.0]]
    document = {"groundRegions": [{"id": "sand", "clipPolygon": clip}, {"id": "court"}]}
    with PC.ground_cut_by_cells(document):
        assert all("clipPolygon" not in region for region in document["groundRegions"])
    assert document == {"groundRegions": [{"id": "sand", "clipPolygon": clip}, {"id": "court"}]}
    try:
        with PC.ground_cut_by_cells(document):
            raise RuntimeError("export failed")
    except RuntimeError:
        pass
    assert document["groundRegions"][0]["clipPolygon"] is clip
