"""Match the glTF camera and texture conventions used by the Bestiary."""
import base64
import importlib.util
import json
from pathlib import Path

import numpy as np
from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "render_creature_qa", ROOT / "eloria-assets/tools/render_creature_qa.py"
)
renderer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(renderer)


def triangle(z, rgb, alpha=1., texture=None, uv=(0., 0.)):
    points = np.array([[-1., -1., z], [1., -1., z], [0., 1., z]])
    return (points, np.tile([0., 0., 1.], (3, 1)), np.tile(uv, (3, 1)),
            np.array([[0, 1, 2]]), texture, np.array(rgb), alpha, np.zeros(3))


def pixel(*batches):
    bounds = (-np.ones(3), np.ones(3))
    return renderer.render(batches, 32, 0, 0, bounds).getpixel((16, 16))


def test_near_surface_wins_independently_of_draw_order():
    near = triangle(.5, [1, 0, 0])
    far = triangle(-.5, [0, 0, 1])
    assert pixel(near, far) == pixel(far, near) == pixel(near)
    assert pixel(near, triangle(-.2, [0, 0, 1], .5)) == pixel(near)
    assert pixel(far, triangle(.2, [1, 0, 0], .5))[0] > 0


def test_blended_triangles_in_one_mesh_are_sorted_far_to_near():
    red = triangle(.5, [1, 1, 1], .5, uv=(.25, .25))
    blue = triangle(-.5, [1, 1, 1], .5, uv=(.75, .25))
    texture = np.array([[[1., 0., 0.], [0., 0., 1.]]])
    mesh = (*[np.concatenate([red[i], blue[i]]) for i in range(3)],
            np.array([[0, 1, 2], [3, 4, 5]]), texture, *red[5:])
    r, _, b = pixel(mesh)
    assert r > b


def test_gltf_uv_origin_is_top_left_and_all_texels_are_reachable():
    texture = np.array([[[1., 0., 0.], [0., 1., 0.]], [[0., 0., 1.], [1., 1., 1.]]])
    for row, v in enumerate((.25, .75)):
        for col, u in enumerate((.25, .75)):
            sample = pixel(triangle(0, [1, 1, 1], texture=texture, uv=(u, v)))
            assert sample == pixel(triangle(0, texture[row, col]))


def test_offline_and_client_portrait_atlases_match():
    book = json.loads((ROOT / "godot-client/data/reference/bestiary.json").read_bytes())
    page = (ROOT / "docs/bestiary/creatures.html").read_bytes()
    path = ROOT / "godot-client/assets/ui/bestiary.webp"
    assert base64.b64encode(path.read_bytes()) in page
    indices = {row["portrait"] for row in book["creatures"]}
    assert indices == set(range(len(indices)))
    cols, size = book["columns"], book["size"]
    with Image.open(path) as atlas:
        assert atlas.size == (cols * size, ((len(indices) + cols - 1) // cols) * size)
        atlas.load()
