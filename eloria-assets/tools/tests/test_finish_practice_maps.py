"""Practice package, player clearance and floor orientation regressions."""

import json
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import finish_practice_maps as art  # noqa: E402


@pytest.mark.parametrize("degrees", [0, 90, 180, 270])
def test_threshold_points_out_from_the_court(degrees):
    # The texture runs south to north in memory. Compare each chevron's
    # two tips with its centre along the direction of travel.
    width = art.DENSITY * art.INK_SAMPLES * 11
    image = Image.new("L", (width, width))
    art.medallion(ImageDraw.Draw(image), "threshold", 5, 5, 3, degrees)
    y, x = np.nonzero(np.asarray(image))
    a = np.radians(degrees)
    along = x * np.sin(a) + y * np.cos(a)
    across = x * np.cos(a) - y * np.sin(a)
    distance = abs(across - (across.min() + across.max()) / 2)
    middle = along[distance < 4]
    edges = along[distance > distance.max() - 5]
    assert middle.min() > edges.min() + 15
    assert middle.max() > edges.max() + 15


def test_clearance_checks_the_whole_triangle():
    # The player is under a face, away from all three of its vertices.
    grid = np.zeros((6, 6), dtype="u1")
    grid[2, 2] = 13
    vertices = np.array([[0., 2., 0.], [5., 2., 0.], [2., 2., -5.]])
    faces = np.array([[0, 1, 2]])
    with pytest.raises(ValueError, match="overlaps walkable tile"):
        art.check_lane(vertices, faces, grid, "test", 0)
    vertices[:, 1] = 3.1
    art.check_lane(vertices, faces, grid, "test", 0)


def test_scenery_rebuild_protects_other_nodes():
    doc = {
        "scenes": [{"nodes": [0, 1]}],
        "nodes": [{"name": art.GROUP, "children": []}, {"name": "PlacedByHand"}],
    }
    with pytest.raises(ValueError, match="Edited practice group"):
        art.clear_scenery(doc)
    assert doc["nodes"][1]["name"] == "PlacedByHand"


def test_lantern_slate_ridge_and_trim_are_one_occluder():
    folder = art.MAPS / "lantern-reach"
    doc, tail = art.read((folder / "world.glb").read_bytes())
    layout = json.loads((folder / "layout.json").read_bytes())
    grid = np.array(layout["walkGrid"]).reshape(layout["size"], layout["size"])
    before = art.assemble(doc, tail)
    art.wrap_eaves(doc, tail, grid)
    assert art.assemble(doc, tail) == before
    scene = doc["scenes"][doc.get("scene", 0)]
    roofs = {doc["nodes"][i]["name"]: doc["nodes"][i]["mesh"] for i in scene["nodes"]
             if doc["nodes"][i]["name"].startswith("Roof_")}
    assert len(roofs) == 5
    for name in ("Roof_Boathouse", "Roof_Workshop"):
        assert roofs[name] == roofs[name + "_Side"]
        assert len(doc["meshes"][roofs[name]]["primitives"]) == 3
    assert len(doc["meshes"][roofs["Roof_Beacon"]]["primitives"]) == 4


@pytest.mark.parametrize("name", art.PACKAGES)
def test_practice_package(name):
    folder = art.MAPS / name
    world = json.loads((folder / "world.json").read_bytes())
    info = world["practiceGround"]
    raw = (folder / "practice-ground.bin").read_bytes()
    assert info["sha256"] == art.sha(raw)
    width, height = info["size"]
    assert info["channels"] == 4 and len(zlib.decompress(raw)) == 4 * width * height
    plan = json.loads((folder / "source/landscape.json").read_bytes())
    kits = json.loads(art.KIT.read_bytes())
    expected = [kits[row[0]] for row in plan["placements"]]
    retired = set(json.loads(art.ARCHIVE.read_bytes())["retiredMapPrototypes"])
    assert not retired.intersection(expected)
    doc, _ = art.read((folder / "world.glb").read_bytes())
    group, = [node for node in doc["nodes"] if node["name"] == art.GROUP]
    assert expected == [doc["nodes"][i]["extras"]["eloria"]["prototype"] for i in group["children"]]
    assert world["externalMeshes"] == {
        "../_shared/meshes/" + key + ".glb": art.model(key)[0] for key in set(expected)
    }


@pytest.mark.parametrize("name", ["bellwatch", "cinderbank", "reedway"])
def test_distant_scenery_keeps_its_ground_in_original(name):
    folder = art.MAPS / name
    n = json.loads((folder / "layout.json").read_bytes())["size"]
    doc, tail = art.read((folder / "world.glb").read_bytes())
    visible = [doc["nodes"][i] for i in doc["scenes"][doc.get("scene", 0)]["nodes"]]
    names = {node["name"] for node in visible}
    assert not names.intersection({"Scenery_Mill_2", "Scenery_Mill_8", "Scenery_Woodland_10", "Scenery_Woodland_12"})
    meadow, = [node for node in visible if node["name"] in {
        "Scenery_Foundation_0", "Scenery_Landscape_17", "Scenery_WoodlandGround_0"
    }]
    points = np.concatenate([v for v, _ in art.vertices(doc, tail, meadow["mesh"])])
    before = dict(meadow)
    art.extend_outskirts(meadow, points, n)
    assert meadow == before
    world = points * meadow["scale"] + meadow["translation"]
    np.testing.assert_allclose(world[:, 1], points[:, 1])
    np.testing.assert_allclose(world.min(0)[[0, 2]] + world.max(0)[[0, 2]], [n, -n])
    plan = json.loads((folder / "source/landscape.json").read_bytes())
    if name == "bellwatch":
        assert any(asset == "windmill-1" and x > 120 and z > 90 for asset, x, z, *_ in plan["placements"])
    for _, x, north, y, *_ in plan["placements"]:
        if 0 <= x < n and 0 <= north < n:
            continue
        assert world[:, 0].min() < x < world[:, 0].max()
        assert world[:, 2].min() < -north < world[:, 2].max()
        assert y <= world[:, 1].max() + 0.001


def test_outskirts_never_replace_a_foreign_transform():
    with pytest.raises(ValueError, match="Unexpected transform"):
        art.extend_outskirts({"rotation": [0, 0, 0, 1]}, np.array([[0, 0, -120], [120, 1, 0]]), 120)
