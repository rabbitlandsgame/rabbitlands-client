"""Independently verify the groom fit and animation on both native heads."""

from hashlib import sha256
import json
from pathlib import Path

import numpy as np
import pytest
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

from test_human_equipment_fit import ea, morph, surface


CLIENT = Path(__file__).resolve().parents[1]
COMPAT = json.loads((CLIENT / "data/actors/rl_head_skin_compatibility.json").read_bytes())["heads"]
HEADS = CLIENT / "assets/actors/native/rl_heads"


def exterior(sex, doc, blob):
    """Hash the fitted neck, face, eyes and lashes, including every identity
    and corrective. Exclude only the adjustable interior of the mouth.
    The original hashes were measured before fitting the teeth and jaw.
    """
    digest = sha256()
    for lod, mesh in enumerate(doc["meshes"]):
        for part in mesh["primitives"]:
            material = doc["materials"][part["material"]]["name"]
            attrs = part["attributes"]
            shared = slice(None)
            if material == "rl_skin" and lod < 2:
                pos = ea.accessor_array(doc, blob, attrs["POSITION"])
                uv = ea.accessor_array(doc, blob, attrs["TEXCOORD_0"])
                lo, hi = (0.06, 0.21) if sex == "female" else (0, 0.156)
                inside = (uv[:, 0] > lo) & (uv[:, 0] < hi) & (uv[:, 1] < 0.21)
                # The seam contains two coincident vertices. Include both.
                shared = ~inside | (cKDTree(pos[~inside]).query(pos)[0] < 1e-6)
                assert 100 < np.count_nonzero(~shared) < 450
            for field, index in list(sorted(attrs.items())) + [("indices", part["indices"])]:
                if material == "rl_mouth" and field in ("POSITION", "NORMAL", "COLOR_0"):
                    continue
                values = ea.accessor_array(doc, blob, index)
                if material == "rl_skin" and field == "POSITION":
                    values = values[shared]
                digest.update(values.tobytes())
            for name, target in zip(mesh["extras"]["targetNames"], part["targets"], strict=True):
                for key, index in sorted(target.items()):
                    if name == "ex_jaw_open" and material == "rl_mouth":
                        continue
                    values = morph(doc, blob, index)
                    if name == "ex_jaw_open" and key == "POSITION" and material == "rl_skin":
                        values = values[shared]
                    digest.update(values.tobytes())
    return digest.hexdigest()


@pytest.mark.parametrize("sex", ["male", "female"])
def test_shared_exterior_and_pinned_mouth(sex):
    path = HEADS / f"rl_head_{sex}.glb"
    doc, blob = ea.read_glb(path)
    assert sha256(path.read_bytes()).hexdigest() == COMPAT[sex]["shipped_head_sha256"]
    assert exterior(sex, doc, blob) == COMPAT[sex]["mouth_fit"]["exterior_sha256"]


@pytest.mark.parametrize("sex", ["male", "female"])
@pytest.mark.parametrize("lod", [0, 1])
def test_jaw_motion(sex, lod):
    doc, blob = ea.read_glb(HEADS / f"rl_head_{sex}.glb")
    mesh = doc["meshes"][lod]
    mouth = next(p for p in mesh["primitives"] if doc["materials"][p["material"]]["name"] == "rl_mouth")
    attrs, faces = surface(doc, blob, mouth)
    target = mouth["targets"][mesh["extras"]["targetNames"].index("ex_jaw_open")]
    delta = morph(doc, blob, target["POSITION"])
    normals = attrs["NORMAL"] + morph(doc, blob, target["NORMAL"])
    np.testing.assert_allclose(np.linalg.norm(normals, axis=1), 1, atol=2e-5)

    # Join only coincident points to locate the separate teeth on the imported proxy.
    pts = attrs["POSITION"]
    ids = np.unique(pts, axis=0, return_inverse=True)[1].ravel()
    tri = ids[faces]
    edges = coo_matrix((np.ones(tri.size), (tri.ravel(), np.roll(tri, 1, axis=1).ravel())))
    count, labels = connected_components(edges, directed=False)
    pieces = [labels[ids] == i for i in range(count)]
    teeth = [mask for mask in pieces if mask.sum() < 40]
    fixed = [mask for mask in teeth if not np.any(delta[mask])]
    moving = [mask for mask in teeth if np.any(delta[mask])]
    assert len(fixed) == len(moving) == 16
    upper, lower = np.logical_or.reduce(fixed), np.logical_or.reduce(moving)
    assert pts[upper, 1].mean() > pts[lower, 1].mean()
    assert delta[lower, 1].mean() < -0.019
    # At full travel the entire lower arch should move as a single rigid unit.
    a = pts[lower].astype(float)
    b = a + delta[lower]
    u, _, vt = np.linalg.svd((a - a.mean(0)).T @ (b - b.mean(0)))
    assert np.linalg.det(u @ vt) > 0.9999
    np.testing.assert_allclose((a - a.mean(0)) @ u @ vt, b - b.mean(0), atol=3e-7)
    tongue = [mask for mask in pieces if 250 < mask.sum() < 280]
    assert len(tongue) == 1 - lod
    if tongue:
        assert -0.016 < delta[tongue[0], 1].mean() < -0.009
