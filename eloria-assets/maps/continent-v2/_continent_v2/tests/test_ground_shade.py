"""The island contact and shelf maps are ground-aligned data shared across chunks."""
import hashlib
import json
from pathlib import Path
import sys
from types import SimpleNamespace
import zlib

import numpy as np
import pytest

V2 = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(V2))
import ground_shade as shade  # noqa: E402


def unpack(path, field):
    blob = path.read_bytes()
    assert hashlib.sha256(blob).hexdigest() == field["sha256"]
    w, h = field["size"]
    assert 0 < max(w, h) <= 4096
    pixels = np.frombuffer(zlib.decompress(blob), np.uint8)
    if "channels" in field:
        return pixels.reshape(h, w, field["channels"])
    return pixels.reshape(h, w)


def terrain(heights):
    return SimpleNamespace(doc={"terrain": {"cellMetres": 2.0, "origin": [-6, -4]}}, height=heights,
                           translation=np.asarray([400, 0, 260]))


def test_slope_lighting_is_continuous_on_banks_and_creased_at_a_drop():
    lattice = np.tile(np.array([0.6, 0.8, 0.0]), (3, 3, 1))
    lattice[2, 1:] = [0, 1, 0]
    points = np.array([[102., 6., 242.], [102., 6., 242.], [103., 7., 243.], [104., 99., 244.]])
    faces = np.array([[0., 1., 0.], [0.8, 0.6, 0.], [0., 1., 0.], [1., 0., 0.]])
    normals = shade.surface_normals(points, faces, lattice, [100., 240.], 2.)
    np.testing.assert_allclose(normals[0], normals[1])
    np.testing.assert_allclose(normals[0], [0.6, 0.8, 0.0])
    assert 0.0 < normals[2, 0] < normals[1, 0]
    np.testing.assert_allclose(normals[3], faces[3])
    np.testing.assert_allclose(np.linalg.norm(normals, axis=1), 1.0)
    np.testing.assert_allclose(normals[1:], shade.surface_normals(
        points[1:], faces[1:], lattice, [100., 240.], 2.))


def test_contact_follows_instance_over_sloping_ground_and_skips_walk_surfaces(tmp_path):
    # The floor rises 0.5 m per metre. Put the first foot just above y=3.
    island = terrain(np.broadcast_to(np.arange(9.0), (7, 9)))
    points = np.array([[0, 0, 0], [0, 0.18, 0], [0, 0.6, 0], [0, 4, 0]], dtype=float)
    island.modules = SimpleNamespace(S=SimpleNamespace(GR=SimpleNamespace(accessor=lambda *args: points)))
    doc = {"nodes": [{"children": [1, 2, 3, 4]}, {"mesh": 0}, {"mesh": 0, "name": "Walk_inlay"},
                     {"mesh": 0}, {"mesh": 0}],
           "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}]}
    matrices = np.tile(np.eye(4), (5, 1, 1))
    matrices[1:, :3, 3] = [[0.25, 3.13, 0.25], [-5, 0.5, -3], [9, 40, 7], [35, 3, 0]]
    info = shade.write(tmp_path, island, doc, None, matrices, [0])
    field = unpack(tmp_path / shade.FILENAME, info)
    assert info["origin"] == [394, 256]
    assert info["extent"] == [16, 12]
    assert field.shape == (24, 32)
    assert field[8, 12] == field.max() and field[8, 12] > field[8, 13] > field[8, 14] > 0
    assert field[2, 2] == field[22, 30] == 0
    # Duplicate geometry must not multiply the shade.
    assert shade.write(tmp_path, island, doc, None, matrices, [0, 1]) == info


def test_shore_depth_on_vertex_centres_and_channel_smoothing(tmp_path):
    heights = np.full((55, 81), -16.0, np.float32)
    heights[:, :20] = 2.0
    heights[:, 20] = -0.45
    heights[:, 21:45] = -4.0
    info = shade.sea_bed(tmp_path, terrain(heights))
    result = unpack(tmp_path / "sea-bed.bin", info)
    assert info["origin"] == [393, 255]
    assert info["extent"] == [162, 110]
    assert result.shape == (*heights.shape, 2)
    assert int(info["channels"]) == 2
    # The swash straddles the sea cut without painting unrelated land.
    coast = result[0, :, 1]
    assert coast[0] == 0 < coast[18] < coast[19] < 128 < coast[20] < coast[21] < 255 == coast[-1]
    result = result[..., 0]
    assert (result[0, :20] == 0).all() and result[0, 20] == 9
    assert 80 < result[0, 44] < result[0, 45] < 255 == result[0, -1]
    assert int(result[0, 45]) - int(result[0, 44]) < 20


def test_inland_depth_tracks_slope_and_highest_overlap_in_continent_frame(tmp_path):
    # 6 m above sea level. A descending ribbon crosses a pond at y=7.
    heights = np.full((8, 9), 6.0)
    lake = np.array([[394, 7, 256], [394, 7, 270], [410, 7, 256]])
    river = np.array([[396, 9, 258], [404, 6, 258], [396, 9, 266]])
    clipped = np.array([[430, 9, 255], [436, 6, 258], [435, 9, 266]])
    info = shade.sea_bed(tmp_path, terrain(heights), [river, lake, lake[::-1], clipped, lake * 0])
    result = unpack(tmp_path / "sea-bed.bin", info)
    assert not result[..., 1].any()
    result = result[..., 0]
    assert result[1, :6].tolist() == [20, 60, 45, 30, 20, 20]
    assert result[0, -1] == result[-1, 0] == 20
    assert result[-1, -1] == 0


CATALOG = V2.parents[3] / "godot-client/world_authoring/continent-v2/territories.json"


@pytest.mark.parametrize("region", [row["id"] for row in json.loads(CATALOG.read_bytes())["entries"]])
def test_ground_fields_ship_with_their_streaming_frames(region):
    territory = V2.parent / region / "client"
    manifest = json.loads((territory / "world.json").read_bytes())
    chunks = manifest["streamingChunks"]["chunks"]
    assert chunks
    # Inland places without a water surface need no depth texture.
    wet = any((b"Water_" + region.encode() + b"_") in (territory / item["manifest"]).with_name("world.glb").read_bytes()
              for item in chunks)
    assert ("seaBed" in manifest) == wet
    fields = {"groundShade": shade.FILENAME}
    if wet:
        fields["seaBed"] = "sea-bed.bin"
    for key, filename in fields.items():
        data = unpack(territory / filename, manifest[key])
        assert data.ndim == (3 if key == "seaBed" else 2)
        assert data.max() > data.min()
    for cell in chunks:
        chunk = json.loads((territory / cell["manifest"]).read_bytes())
        for key in ("groundShade", "seaBed"):
            assert chunk.get(key) == manifest.get(key)
