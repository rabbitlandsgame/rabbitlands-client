"""Dress the nine private practice maps and bake their route and inlay fields.

Inputs beside each world's existing package are layout.json and source/landscape.json.
Coordinates are metres east and north. Placement rows give a kit name, east,
north, elevation, counterclockwise degrees and uniform scale. Only references to
existing shared prototypes are appended to the GLB. Rooted trees, rock groups and a mill
replace the old placeholder stands, hollow shore shells and flat mill block. Fit the static stonework
without changing original buffers, gate actions, navigation or collision.

Run python eloria-assets/tools/finish_practice_maps.py --check (or --apply,
then refresh map backgrounds). Requires numpy, scipy and Pillow.
"""

import argparse
import hashlib
import json
import math
import struct
import zlib
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter, maximum_filter

MAPS = Path(__file__).resolve().parents[1] / "maps"
KIT = Path(__file__).with_name("practice_kits.json")
POOL = MAPS / "_shared/meshes"
ARCHIVE = MAPS.parents[1] / "godot-client/data/assets/retired_procedural_models.json"
PACKAGES = (
    "lantern-reach",
    "bellwatch",
    "stillglass",
    "reedway",
    "cinderbank",
    "echo_court",
    "wayfarer_bastion",
    "lantern_exchange",
    "waystone_yard",
)
GROUP = "PracticeScenery"
DENSITY = 12
INK_SAMPLES = 3


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def read(raw):
    if raw[:4] != b"glTF" or raw[16:20] != b"JSON":
        raise ValueError("Not a static world GLB")
    end = 20 + struct.unpack_from("<I", raw, 12)[0]
    return json.loads(raw[20:end]), raw[end:]


def assemble(doc, tail):
    blob = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    blob += b" " * (-len(blob) % 4)
    return struct.pack("<4sIII4s", b"glTF", 2, 20 + len(blob) + len(tail), len(blob), b"JSON") + blob + tail


def clear_scenery(doc):
    """Only replace our own contiguous group of leaf references."""
    nodes = doc["nodes"]
    roots = doc["scenes"][doc.get("scene", 0)]["nodes"]
    for i in roots:
        if nodes[i].get("name") != GROUP:
            continue
        end = list(range(i + 1, len(nodes)))
        if (
            roots[-1] != i
            or nodes[i].get("children") != end
            or not all(
                n.get("extras", {}).get("eloria", {}).get("prototype") and "children" not in n
                for n in nodes[i + 1 :]
            )
        ):
            raise ValueError("Edited practice group, refusing to replace")
        roots.pop()
        del nodes[i:]
        break


def vertices(doc, tail, mesh):
    def array(ix):
        entry = doc["accessors"][ix]
        v = doc["bufferViews"][entry["bufferView"]]
        dtype = np.dtype({5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[entry["componentType"]])
        width = {"SCALAR": 1, "VEC3": 3}[entry["type"]]
        stride = v.get("byteStride", width * dtype.itemsize)
        if "sparse" in entry or v["buffer"] != 0:
            raise ValueError("Expected a local static mesh")
        start = 8 + v.get("byteOffset", 0) + entry.get("byteOffset", 0)
        return np.ndarray((entry["count"], width), dtype, tail, start, (stride, dtype.itemsize))

    for prim in doc["meshes"][mesh]["primitives"]:
        p = array(prim["attributes"]["POSITION"])
        indices = array(prim["indices"]) if "indices" in prim else np.arange(len(p))
        yield p, indices.reshape(-1, 3)


@lru_cache(None)
def model(key):
    if len(key) != 64 or any(c not in "abcdef0123456789" for c in key):
        raise ValueError("Invalid practice model identity")
    file = POOL / (key + ".glb")
    raw = file.read_bytes()
    doc, tail = read(raw)
    if len(doc["meshes"]) != 1:
        raise ValueError(f"Expected a single pooled mesh in {file}")
    return sha(raw), list(vertices(doc, tail, 0))


def place(doc, plan, kits, grid):
    """Require headroom over every playable tile, including initially
    closed gates. A branch may overhang high above the path."""
    members = []
    nodes = doc["nodes"]
    doc["scenes"][doc.get("scene", 0)]["nodes"].append(len(nodes))
    nodes.append({"name": GROUP, "children": members})
    named = {}
    points = []
    for i, (name, x, north, y, degrees, scale) in enumerate(plan["placements"]):
        key = kits[name]
        digest, parts = model(key)
        named[f"../_shared/meshes/{key}.glb"] = digest
        if not 0.1 <= scale <= 3.0 or not all(math.isfinite(a) for a in [x, north, y, degrees]):
            raise ValueError(f"Invalid placement {i}")
        a = math.radians(degrees)
        t = math.cos(a)
        s = math.sin(a)
        pos = [x, y, -north]
        basis = np.array([[t, 0, -s], [0, 1, 0], [s, 0, t]]) * scale
        for p, faces in parts:
            world = p @ basis + pos
            check_lane(world, faces, grid, name, i)
            points.append(world)
        members.append(len(nodes))
        nodes.append(
            {
                "name": f"Scenery_{name}_{i:03d}",
                "translation": pos,
                "rotation": [0, math.sin(a / 2), 0, math.cos(a / 2)],
                "scale": [scale] * 3,
                "extras": {"eloria": {"prototype": key}},
            }
        )
    return dict(sorted(named.items())), points


def check_lane(p, faces, grid, name, index):
    # Project triangles through the player-height band onto a local patch
    # of the server lattice. Cells are centred on whole metres.
    x, z = p[:, 0], -p[:, 2]
    x0 = max(0, math.floor(x.min()))
    z0 = max(0, math.floor(z.min()))
    h, w = grid.shape
    window = grid[z0 : min(h, max(0, math.ceil(z.max() + 1))), x0 : min(w, max(0, math.ceil(x.max() + 1)))]
    if not window.any():
        return
    surface = window.max() * 0.2 - 2.2
    close = p[:, 1] <= surface + 2.2
    low = faces[np.any(close[faces], axis=1)]
    if not len(low):
        return
    h, w = window.shape
    mask = Image.new("L", (w * DENSITY, h * DENSITY))
    draw = ImageDraw.Draw(mask)
    pts = np.floor(np.stack((x - x0 + 0.5, z - z0 + 0.5), axis=1) * DENSITY).astype(int)
    for tri in pts[low]:
        draw.polygon(tri.reshape(-1).tolist(), fill=1)
    blocked = np.asarray(mask).reshape(h, DENSITY, w, DENSITY).any(axis=(1, 3)) & (window > 0)
    if blocked.any():
        j, i = np.argwhere(blocked)[0]
        raise ValueError(f"{name} #{index} overlaps walkable tile ({x0+i},{z0+j})")


def floor_tiles(doc, tail, grid):
    """Use visible ground even under solid props. The collision grid omits
    the grounded ferry, ranges and workshop furniture. Each floor triangle
    belongs to a metre tile. Ignore foundation skirts and vertical risers."""
    floor = np.zeros(grid.shape, dtype=bool)
    for node in doc["nodes"]:
        if not node["name"].startswith("Walk_"):
            continue
        for p, faces in vertices(doc, tail, node["mesh"]):
            t = p[faces]
            normal = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
            top = (abs(normal[:, 1]) > 1.0e-5) & (t[:, :, 1].min(axis=1) > 0.32)
            surface = t[top][:, :, [0, 2]] * [1, -1]
            tile = np.rint(surface.mean(axis=1)).astype(int)
            if np.any(abs(surface - tile[:, None]) > 0.501) or np.any(tile < 0) or np.any(tile >= len(grid)):
                raise ValueError(f"Unexpected practice floor geometry in {node['name']}")
            floor[tile[:, 1], tile[:, 0]] = True
    if np.any((grid > 0) & ~floor):
        raise ValueError("A walkable practice tile has no visible floor")
    return floor


def medallion(draw, kind, x, z, r, turn):
    # All nine seals are drawn in the floor plane. Their cuts and inlays
    # go in separate channels so the client can shade both like worn stone.
    cx, cz = (x + 0.5) * DENSITY * INK_SAMPLES, (z + 0.5) * DENSITY * INK_SAMPLES
    unit = r * DENSITY * INK_SAMPLES

    def point(u, v, a=0.0):
        a = math.radians(a + turn)
        return (
            round(cx + unit * (math.cos(a) * u + math.sin(a) * v)),
            # The field is sampled at (x, -z). A row further down in
            # the mask is a metre further north on the server.
            round(cz + unit * (math.cos(a) * v - math.sin(a) * u)),
        )

    def circle(radius, width=0.03, angle=0, u=0, v=0, fill=None):
        a, b = point(u, v, angle)
        l = round(unit * radius)
        draw.ellipse((a - l, b - l, a + l, b + l), fill, 255, max(1, round(width * unit)))

    def line(points, w=0.04, a=0, fill=None):
        p = [point(*q, a) for q in points]
        if fill is not None:
            draw.polygon(p, fill)
        draw.line(p, 255, width=max(1, round(w * unit)), joint="curve")

    def diamond(y, h, b, angle=0, solid=True):
        line([(0, y + h), (b, y), (0, y - h), (-b, y), (0, y + h)], 0.028, angle, 255 if solid else None)

    if kind == "threshold":
        # A pair of chevrons marks the actual gate.
        for v in (-0.26, 0.18):
            line([(-0.68, v - 0.14), (0, v + 0.18), (0.68, v - 0.14)], 0.1)
        return
    circle(0.99, 0.024)
    circle(0.914, 0.015)
    if kind != "sand":
        for a in range(0, 360, 15):
            if a % 45:
                circle(0.0135, 0.014, a, 0, 0.944, 255)
    if kind == "satellite":
        for a in range(0, 360, 90):
            diamond(0.69, 0.17, 0.093, a)
            line(
                [(-0.22, 0.43), (-0.22, 0.56), (-0.44, 0.56), (-0.56, 0.44), (-0.56, 0.22), (-0.43, 0.22)],
                0.039,
                a,
            )
        circle(0.36, 0.043)
        return
    for a in range(0, 360, 45):
        diamond(0.935, 0.059, 0.077, a)
    if kind == "sand":  # Lantern Reach, the beacon
        for a in range(0, 360, 45):
            diamond(0.55, 0.28, 0.10, a)
        circle(0.30, 0.06)
        circle(0.14, fill=255)
    elif kind == "watch":  # The watch bell, clapper and peal
        line(
            [
                (-0.52, -0.32),
                (-0.36, 0),
                (-0.30, 0.34),
                (-0.14, 0.47),
                (0.14, 0.47),
                (0.30, 0.34),
                (0.36, 0),
                (0.52, -0.32),
                (-0.52, -0.32),
            ],
            0.052,
        )
        line([(-0.34, -0.21), (0.34, -0.21)], 0.026)
        diamond(0.13, 0.145, 0.083)
        circle(0.104, 0.050, 0, 0, -0.46)
        circle(0.104, 0.044, 0, 0, 0.57)
        for t in [-1, 1]:
            for r in [0.48, 0.63]:
                line([(t * r, 0.43), (t * (r + 0.11), 0.26), (t * (r + 0.14), 0.06)], 0.045)
    elif kind == "glass":  # Stillglass, an eight-facet lens
        for a in range(0, 360, 45):
            line([(0, 0.42), (0.15, 0.51), (0, 0.83), (-0.15, 0.51), (0, 0.42)], 0.04, a)
        circle(0.37, 0.045)
        diamond(0, 0.29, 0.24, 0, False)
    elif kind == "range":  # Caravan wheel
        circle(0.76, 0.063)
        circle(0.18, 0.08)
        for a in range(0, 360, 45):
            line([(0, 0.16), (0, 0.76)], 0.081, a)
    elif kind == "forge":  # Workshop cog
        circle(0.61, 0.095)
        for a in range(0, 360, 36):
            line([(-0.11, 0.57), (-0.11, 0.75), (0.11, 0.75), (0.11, 0.57)], 0.071, a)
        diamond(0, 0.34, 0.32, 0, False)
    elif kind == "echo":
        for a in range(0, 360, 120):
            diamond(0.51, 0.31, 0.148, a, False)
            line([(-0.32, 0.596), (-0.28, 0.266), (-0.55, 0.076)], 0.05, a)
        circle(0.13, 0.075)
    elif kind == "fort":  # Quartermaster's shield
        line(
            [
                (-0.53, 0.39),
                (0, 0.61),
                (0.53, 0.39),
                (0.46, -0.18),
                (0, -0.67),
                (-0.46, -0.18),
                (-0.53, 0.39),
            ],
            0.08,
        )
        line([(0, 0.6), (0, -0.55)], 0.07)
        line([(-0.49, 0.18), (0.49, 0.18)], 0.053)
        for a in range(0, 360, 90):
            diamond(0.733, 0.08, 0.067, a)
    elif kind == "bazaar":  # Hanging scales
        line([(0, 0.51), (0, -0.46), (-0.23, -0.58), (0.23, -0.58), (0, -0.46)], 0.06)
        line([(-0.54, 0.29), (0, 0.4), (0.54, 0.29)], 0.072)
        diamond(0.54, 0.14, 0.12)
        for x in [-0.49, 0.49]:
            line(
                [
                    (x - 0.213, -0.16),
                    (x, 0.26),
                    (x + 0.213, -0.16),
                    (x, -0.31),
                    (x - 0.213, -0.16),
                    (x + 0.213, -0.16),
                ]
            )
    elif kind == "knot":  # Four interlocked roads
        for a in range(0, 360, 90):
            line(
                [
                    (0.38, 0.11),
                    (-0.32, 0.11),
                    (-0.42, 0.42),
                    (-0.12, 0.76),
                    (0.12, 0.76),
                    (0.42, 0.42),
                    (0.12, 0.11),
                    (0.12, -0.14),
                ],
                0.062,
                a,
            )
    else:
        raise ValueError(kind)


def paint(plan, surface, points):
    # The map's GLB and the server agree that X grows east and -Z north.
    h, w = surface.shape
    size = w * DENSITY, h * DENSITY
    road = Image.new("L", size)
    line = Image.new("L", tuple(side * INK_SAMPLES for side in size))
    stroke = ImageDraw.Draw(road)
    design = ImageDraw.Draw(line)
    for radius, *lane in plan["paths"]:
        xy = [(round((x + 0.5) * DENSITY), round((z + 0.5) * DENSITY)) for x, z in lane]
        n = round(radius * DENSITY)
        stroke.line(xy, 255, width=2 * n, joint="curve")
        for x, z in xy:
            stroke.ellipse((x - n, z - n, x + n, z + n), 255)
    for x, z, r, kind, yaw in plan["inlays"]:
        if kind != "threshold":
            a, b = (x + 0.5) * DENSITY, (z + 0.5) * DENSITY
            width = (r + 0.57) * DENSITY
            stroke.ellipse((a - width, b - width, a + width, b + width), 255)
        medallion(design, plan["palette"]["seal"] if kind == "seal" else kind, x, z, r, yaw)
    floor = surface.repeat(DENSITY, 0).repeat(DENSITY, 1)
    # Hold a hard value step at the ground edge even when the
    # pavement and the water have similar hues. Include the walls' shade.
    d = distance_transform_edt(floor) / DENSITY
    depth = distance_transform_edt(~floor) / DENSITY
    line = line.resize(size, Image.Resampling.BOX)
    ink = np.asarray(line, dtype="f") / 255.0
    road = np.asarray(road, dtype="f") / 255.0
    soft = gaussian_filter(road, DENSITY * 0.43)
    walk = soft
    cut = maximum_filter(ink, 5)
    if plan["palette"]["seal"] not in ("watch", "sand", "forge", "range"):
        # Double border, with a darker incision either side of the gilt.
        ring = np.minimum(abs(d - 0.72), abs(d - 1.04))
        edge = np.clip((0.27 - ring) * 8, 0, 1)
        cut = np.maximum(cut, edge)
        ink = np.maximum(ink, np.clip((0.145 - ring) * 9, 0, 1))
        arc = np.abs(soft - 0.57)
        cut = np.maximum(cut, 0.83 * np.clip((0.235 - arc) * 12, 0, 1))
        ink = np.maximum(ink, 0.84 * np.clip((0.122 - arc) * 14, 0, 1))
    # Shadows from the actual kit and the original map props.
    field = np.zeros(floor.shape, dtype="f")
    feet = np.zeros_like(field)
    for p in points:
        i, j = np.floor((p[:, [0, 2]] * [1, -1] + 0.5) * DENSITY).astype(int).T
        k = (i >= 0) & (j >= 0) & (i < field.shape[1]) & (j < field.shape[0])
        level = p[k, 1]
        np.maximum.at(field, (j[k], i[k]), np.clip(1.24 - level * 0.115, 0.15, 1))
        np.maximum.at(feet, (j[k], i[k]), np.clip((1.94 - level) * 0.78, 0, 1))
    hard = gaussian_filter(maximum_filter(feet, 7), DENSITY * 0.24)
    cast = gaussian_filter(maximum_filter(field, DENSITY), DENSITY * 0.94)
    shadow = np.clip(0.78 * hard + 0.60 * cast + 0.54 * np.exp(-d / 0.85), 0, 1)
    # Share the same field with the surrounding sea. Red fades offshore
    # and alpha carries the reef and cliff shadows beneath the waves.
    track = np.where(floor, walk, np.exp(-depth / 4))
    shade = np.where(floor, shadow, np.minimum(1, 0.79 * hard + 0.68 * cast))
    mask = np.stack((track, gaussian_filter(cut, 0.54), gaussian_filter(ink, 0.46), shade), axis=2)
    return (np.clip(mask, 0, 1) * 255).round().astype("u1").tobytes()


def roof_panel(doc, house, layers):
    """One occluder for the ridge, tiles and trim, retaining every material.
    Keep the original nodes and buffer storage for repeatable rebuilds."""
    nodes = doc["nodes"]
    roots = doc["scenes"][doc.get("scene", 0)]["nodes"]
    named = {node["name"]: i for i, node in enumerate(nodes)}
    title = "Roof_" + house
    parts = [named[f"{title}_{layer}"] for layer in layers]
    surfaces = []
    for i in parts:
        if nodes[i].keys() != {"name", "mesh"}:
            raise ValueError(f"{title}: expected untransformed roof panels")
        surfaces.extend(doc["meshes"][nodes[i]["mesh"]]["primitives"])
    panel = {"name": title, "primitives": surfaces}
    if title in named:
        index = named[title]
        mesh = nodes[index]["mesh"]
        if index not in roots or any(i in roots for i in parts) or doc["meshes"][mesh] != panel:
            raise ValueError(f"Unexpected joined roof {title}")
        return mesh
    mesh = len(doc["meshes"])
    doc["meshes"].append(panel)
    for i in parts:
        roots.remove(i)
    roots.append(len(nodes))
    nodes.append({"name": title, "mesh": mesh})
    return mesh


def wrap_eaves(doc, tail, grid):
    """Continue both open-front shelters' existing tiles around the corner."""
    nodes = doc["nodes"]
    named = {node["name"]: i for i, node in enumerate(nodes)}
    roots = doc["scenes"][doc.get("scene", 0)]["nodes"]
    roof_panel(doc, "Beacon", (7, 9, 8, 6))
    for house, x, z in (("Boathouse", 67.27, -15.38), ("Workshop", 117.27, -46.795)):
        # A quarter turn about Y, with the ridge cut to the shorter return.
        mesh = roof_panel(doc, house, (9, 8, 7))
        side = f"Roof_{house}_Side"
        offset = [x, -0.05, z]
        wing = {
            "name": side,
            "mesh": mesh,
            "rotation": [0, math.sqrt(0.5), 0, math.sqrt(0.5)],
            "scale": [0.555, 1, 1],
            "translation": offset,
        }
        for points, faces in vertices(doc, tail, mesh):
            placed = points[:, [2, 1, 0]] * [1, 1, -0.555] + offset
            check_lane(placed, faces, grid, side, mesh)
        if side in named:
            if nodes[named[side]] != wing or named[side] not in roots:
                raise ValueError(f"Unexpected side roof {side}")
        else:
            roots.append(len(nodes))
            nodes.append(wing)


def extend_outskirts(node, points, size):
    """Widen the original non-walkable slab about the centre of the
    lesson, leaving its height, walk faces and every playable tile alone.
    Store this on the node so Original and Painted see the same ground."""
    centre = size * 0.5
    xz = points[:, [0, 2]]
    if not np.allclose(xz.min(0) + xz.max(0), [size, -size]) or np.any(np.ptp(xz, axis=0) < size):
        raise ValueError("Unrecognised practice meadow")
    extension = {
        "scale": [1.75, 1, 1.75],
        "translation": [-0.75 * centre, 0, 0.75 * centre],
    }
    old = {k: node[k] for k in ("translation", "rotation", "scale", "matrix") if k in node}
    if old and old != extension:
        raise ValueError("Unexpected transform on practice meadow")
    node.update(extension)


def seat_prop(node, points):
    """Fit suspended stonework to its existing footprint. Keep the source
    buffers intact and write the same node transforms on every rebuild."""
    name = node["name"]
    fit = None
    if name.startswith("Scenery_Gate_") and name.endswith("_2"):
        # The cap stones finish at 1.63 or 1.8 m. The lintel and moving
        # grille have their own meshes, completely separate from these piers.
        fit = (2.1, 5.9, 1.46, 5.35)
    elif name == "Scenery_Fountain_2":
        fit = (0.65, 1.25, 0.38, 1.25)
    elif name == "Scenery_Fountain_14":
        # The disc was enclosed inside the plinth.
        fit = (1.0, 1.05, 1.24, 1.29)
    elif name == "Scenery_Prism_2":
        fit = (0.9, 1.9, 0.38, 2.01)
    elif name.endswith("_object_2"):
        fit = (0.9, 1.8, 0.38, 1.9)
    elif name in ("Scenery_ore_7", "Scenery_coal_8"):
        # Three peaks with roots at 0.85, 0.95 and 1.15 metres.
        fit = (0.85, 2.65, 0.09, 1.89)
    transform = {}
    if fit:
        base, cap, foot, top = fit
        if not np.allclose([points[:, 1].min(), points[:, 1].max()], (base, cap), atol=1e-5):
            raise ValueError(f"Unexpected bounds on {name}")
        scale = round((top - foot) / (cap - base), 8)
        transform["translation"] = [0, round(foot - scale * base, 8), 0]
        if scale != 1:
            transform["scale"] = [1, scale, 1]
    current = {k: node[k] for k in ("matrix", "scale", "rotation", "translation") if k in node}
    if current and current != transform:
        raise ValueError(f"Unexpected authored transform on {name}")
    if not transform:
        return points
    node.update(transform)
    return points * transform.get("scale", 1) + transform["translation"]


def build(folder, kits):
    manifest = json.loads((folder / "world.json").read_bytes())
    if manifest["asset"].get("glb") != "world.glb" or not manifest.get("tutorial"):
        raise ValueError(f"Not a practice map in {folder}")
    # These practice shells inherited draft filenames that were never
    # published. Lantern Reach still loads its live art and layout by name.
    if folder.name == "lantern-reach":
        if not (folder / "art.json").is_file():
            raise ValueError("Lantern Reach needs art.json for the rescue boat")
        draft = manifest.get("draft", {})
        if draft.get("quest") == "quest.json" and not (folder / "quest.json").exists():
            del draft["quest"]
    elif manifest["tutorial"].get("art") == "art.json" and not (folder / "art.json").exists():
        del manifest["tutorial"]["art"]
    layout = json.loads((folder / "layout.json").read_bytes())
    plan = json.loads((folder / "source/landscape.json").read_bytes())
    n = layout["size"]
    grid = np.asarray(layout["walkGrid"], np.uint8).reshape(n, n)
    lattice = (folder / "collision.bin").read_bytes()
    header = struct.pack("<4sIII", b"EWCG", 2, n * 2, n * 2)
    if (
        lattice != header + grid.repeat(2, 0).repeat(2, 1).tobytes()
        or layout["heightOrigin"] != -2.2
        or layout["heightStep"] != 0.2
    ):
        raise ValueError(f"Collision differs from {folder.name}'s walk grid")
    glb = (folder / "world.glb").read_bytes()
    doc, tail = read(glb)
    clear_scenery(doc)
    # The old stands are pairs of primitive trunks and crowns. Some of
    # Bellwatch's trunks started two metres above the meadow. Keep their
    # source meshes intact, but draw the rooted kit trees in their place.
    # On Lantern Reach the inverted shore shells are open from above.
    replaced = {
        "bellwatch": {"Scenery_Tree_5", "Scenery_Tree_12", "Scenery_Mill_2", "Scenery_Mill_8"},
        "reedway": {"Scenery_Woodland_5", "Scenery_Woodland_10", "Scenery_Woodland_12"},
        "lantern-reach": {"Scenery_WindPines_5", "Scenery_WindPines_12", "Scenery_ShoreRocks_2"},
    }.get(folder.name, set())
    roots = doc["scenes"][doc.get("scene", 0)]["nodes"]
    stamps = []
    for i, node in enumerate(doc["nodes"]):
        if node["name"] in ("Scenery_Foundation_0", "Scenery_Landscape_17", "Scenery_WoodlandGround_0"):
            points = np.concatenate([p for p, _ in vertices(doc, tail, node["mesh"])])
            extend_outskirts(node, points, n)
            continue
        if node["name"] in replaced:
            if i in roots:
                roots.remove(i)
            continue
        if "mesh" not in node or node["name"].startswith(
            (
                "Walk_",
                "Roof_",
                "Motion_",
                "Restore_",
                "Broken_",
                "Scenery_Foundation",
                "Scenery_Water",
                "Scenery_Shore",
                "Scenery_WoodlandGround",
                "Scenery_Landscape",
            )
        ):
            continue
        for p, _ in vertices(doc, tail, node["mesh"]):
            stamps.append(seat_prop(node, p))
    if folder.name == "lantern-reach":
        wrap_eaves(doc, tail, grid)
    named, points = place(doc, plan, kits, grid)
    if manifest.get("externalMeshes") and "practiceGround" not in manifest:
        raise ValueError("Expected the unpooled practice shell")
    manifest["externalMeshes"] = named
    samples = paint(plan, floor_tiles(doc, tail, grid), stamps + points)
    path = folder / "practice-ground.bin"
    data = path.read_bytes() if path.is_file() else b""
    try:
        same = bool(data) and zlib.decompress(data) == samples
    except zlib.error:
        same = False
    if not same:
        data = zlib.compress(samples, 9)
    # These outdoor packages came with a flat backdrop, hence an ambient
    # colour that can otherwise be fully lost to sky contribution. Leave
    # azimuth and the hour curve to the package and the day/night binder.
    lighting = manifest["environment"]
    lighting["sun"].update(energy=1.35, shadowOpacity=0.97)
    lighting["ambient"].update(color="#afc5ef", energy=0.37, skyContribution=0.12)
    manifest["practiceGround"] = dict(
        origin=[-0.5, -0.5],
        extent=[n, n],
        size=[n * DENSITY, n * DENSITY],
        channels=4,
        sha256=sha(data),
        palette=plan["palette"],
    )
    print(
        f"{folder.name}  {len(plan['placements'])} placements, {len(named)} shared meshes, {len(data):,} bytes",
        flush=True,
    )
    return {
        "world.glb": assemble(doc, tail),
        "practice-ground.bin": data,
        "world.json": (json.dumps(manifest, indent=2) + "\n").encode("utf-8"),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--apply", action="store_true")
    parser.add_argument("--map", choices=PACKAGES)
    args = parser.parse_args()
    kits = json.loads(KIT.read_bytes())
    retired = set(json.loads(ARCHIVE.read_bytes())["retiredMapPrototypes"])
    blocked = sorted(name for name, key in kits.items() if key in retired)
    if blocked:
        raise ValueError(f"Archived practice scenery: {blocked}")
    stale = []
    for name in (args.map,) if args.map else PACKAGES:
        folder = MAPS / name
        for part, data in build(folder, kits).items():
            p = folder / part
            if p.is_file() and p.read_bytes() == data:
                continue
            if args.check:
                stale.append(str(p))
            else:
                p.write_bytes(data)
    if stale:
        raise SystemExit("Stale practice scenery in " + ", ".join(stale))


if __name__ == "__main__":
    main()
