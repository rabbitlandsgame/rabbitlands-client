"""Compare the batched island raster with the independent per-face implementation."""
from pathlib import Path
import sys

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import export_collision as export  # noqa: E402

raster = export.solid_raster


def compare(groups, ground, x0=-3., z1=4.):
    original = export.CE.structural_mask(groups, ground, x0, z1)
    actual = raster.structural_mask(groups, ground, x0, z1)
    np.testing.assert_array_equal(actual, original)
    return actual


@pytest.mark.parametrize("closed", [True, False])
def test_sloped_ground_and_clipped_facets(closed):
    rng = np.random.default_rng(9532)
    for i in range(8):
        ground = rng.uniform(-2., 3., size=(13, 17))
        vertices = rng.uniform(-6., 6., size=(27, 1, 3)) + rng.normal(size=(27, 3, 3))
        if i % 2:
            vertices = vertices.round(1)
        vertices[0, :, 1] = 1.25
        vertices[1, :, 2] = -.5
        vertices[2, :, 0] = -.25
        vertices[3, 1] = vertices[3, 0]
        vertices[4] = vertices[4, 0]
        compare([(vertices, closed)], ground)


@pytest.mark.parametrize("batch_size", [7, 65536])
def test_winding_cancels_and_shared_diagonal_counts_once(monkeypatch, batch_size):
    monkeypatch.setattr(raster, "MAX_PAIRS", batch_size)
    ground = np.zeros((12, 12))
    vertices = np.array([[-3., 4., 4.], [3., 4., 4.], [3., 4., -2.], [-3., 4., -2.]])
    cap = vertices[[[0, 1, 2], [2, 3, 0]]]
    floor = cap[:, ::-1] - [0., 5., 0.]
    body = np.concatenate([cap, floor])
    assert compare([(body, True)], ground).all()
    assert not compare([(body, False)], ground).any()
    assert not compare([(np.concatenate([body, body[:, ::-1]]), True)], ground).any()
    assert compare([(body, True), (body[:, ::-1], True)], ground).all()


@pytest.mark.parametrize("height", [0., .4, -7., 11.])
def test_contact_at_exact_actor_bounds_and_collapsed_faces(height):
    ground = np.full((7, 7), height)
    for h in (height - .5, height + raster.BOTTOM, height + raster.TOP, height + 3.):
        for level in (h, np.nextafter(h, np.inf), np.nextafter(h, -np.inf)):
            triangles = np.zeros((6, 3, 3))
            triangles[:3] = [[-2., level, 3.], [-1., level, 2.], [-2., level, 2.]]
            triangles[3:] = [-.5, height + 1., 3.5]
            compare([(triangles, False)], ground)


def test_diagnostic_rejects_even_one_mismatch(monkeypatch):
    groups = [(np.full((8, 3, 3), 1.), True)]
    ground = np.zeros((10, 10))
    monkeypatch.setattr(raster, "structural_mask", lambda *args: np.ones_like(ground, bool))
    with pytest.raises(export.ExportError, match="reference"):
        export._mask_batch([(1, groups, [], ground, 0., 5., True)])
