"""Finish the packaged trail landscapes with their own scenery and ground plans.

    python eloria-assets/maps/gauntlets/_toolkit/finish_landscape.py --all --check

Read the current imported kits, layout and walk lattice. This pass places copies
of existing meshes by reference. It never rebuilds a model, terrain triangle,
texture, route marker or movement grid. All positions use plan metres, +Z south.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import sys
import zlib

import numpy as np
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parents[1] / "continent-v2/_continent_v2"))
from build_trail import Layout, chaikin, seg_dist  # noqa: E402
from kits import _accessor, _node_matrix  # noqa: E402
from ground_shade import _inland_depth, _soften, _stamp  # noqa: E402

DENSITY = 2
GROUP = "Dress_landscape"
FILE = "trail-ground.bin"
PROJECT = HERE.parents[3]
RETIREMENT = PROJECT / "godot-client/data/assets/retired_procedural_models.json"


def retirement(path, blob):
    """An embedded exclusion belongs to an exact GLB, never just its name."""
    raw = RETIREMENT.read_bytes()
    key = path.resolve().relative_to(PROJECT).as_posix()
    entry = json.loads(raw)["mapMeshCopies"].get(key)
    if entry is None:
        return set(), None
    digest = hashlib.sha256(blob).hexdigest()
    if entry["sha256"] != digest or raw.count(digest.encode()) != 1:
        raise ValueError(f"Verify the original retired mesh index before dressing {key}")
    return set(entry["meshes"]), raw


def refreshed_index(raw, before, after):
    """Only nodes have moved. The mesh table and binary must be identical
    before rebinding the existing exclusions to the new file hash."""
    if raw is None or before == after:
        return None
    old, old_payload = glb_parts(before)
    new, new_payload = glb_parts(after)
    old.pop("nodes")
    new.pop("nodes")
    if old_payload != new_payload or old != new:
        raise ValueError("Landscape pass changed the indexed geometry")
    src = hashlib.sha256(before).hexdigest().encode()
    dst = hashlib.sha256(after).hexdigest().encode()
    return raw.replace(src, dst, 1)


def glb_parts(blob):
    size = struct.unpack_from("<I", blob, 12)[0]
    return json.loads(blob[20:20 + size]), blob[20 + size:]


def pack_glb(document, tail):
    data = json.dumps(document, separators=(",", ":"), ensure_ascii=False).encode()
    data += b" " * (-len(data) % 4)
    return struct.pack("<4sIIII", b"glTF", 2, 20 + len(data) + len(tail), len(data), 0x4E4F534A) + data + tail


def lattice(doc, body, width, height):
    heights = np.full((height + 1, width + 1), np.nan)
    for node in doc["nodes"]:
        if not node["name"].startswith(("Terrain_", "Walk_Terrain", "Walk_ford", "Walk_deck")):
            continue
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            points = _accessor(doc, body, prim["attributes"]["POSITION"])
            heights[points[:, 2].astype(int), points[:, 0].astype(int)] = points[:, 1]
    if not np.all(np.isfinite(heights)):
        raise ValueError("Incomplete trail height lattice")
    return heights


def movement(raw, layout):
    header = struct.unpack_from("<4sHHII", raw)
    if header[:2] != (b"EWCG", 2) or header[3:] != (layout.W * 2, layout.H * 2):
        raise ValueError("Expected EWCG half-metre grid")
    return np.frombuffer(raw[16:], np.uint8).reshape(layout.H * 2, layout.W * 2)[::-1] != 0


def contact(doc, body, heights, retired):
    field = np.zeros(((len(heights) - 1) * 2, (heights.shape[1] - 1) * 2), np.float32)
    clouds = {}
    for node in doc["nodes"]:
        if "mesh" not in node or node["mesh"] in retired or not node["name"].startswith("Kit_"):
            continue
        matrix = _node_matrix(node)
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            attr = prim["attributes"]["POSITION"]
            if attr not in clouds:
                clouds[attr] = _accessor(doc, body, attr)
            points = clouds[attr] @ matrix[:3, :3].T + matrix[:3, 3]
            if np.ptp(points[:, 1]) >= .14:
                _stamp(field, points, heights, (0, 0), 1.0)
    return _soften(field)


def smooth(start, end, value):
    t = np.clip((value - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def window(field, lo, hi):
    u, v = np.maximum(0, np.floor(np.array(lo) * DENSITY).astype(int))
    w, h = np.minimum(field.shape[::-1], np.ceil(np.array(hi) * DENSITY).astype(int))
    x = (np.arange(u, w)[None, :] + .5) / DENSITY
    z = (np.arange(v, h)[:, None] + .5) / DENSITY
    return field[v:h, u:w], x, z


def track(field, points, width, weight):
    """Rounded treads and fan-outs. The wide fringe lets the ground break through."""
    for a, b in zip(points[:-1], points[1:]):
        dest, x, z = window(field, np.minimum(a, b) - width, np.maximum(a, b) + width)
        d, _ = seg_dist(x, z, a, b)
        shade = smooth(.84, .12, d / width)
        np.maximum(dest, weight * shade, out=dest)


def roads(layout, plan, shape):
    field = np.zeros(shape, np.float32)
    # Carry wheel wear across an arena between the two road fragments. Smooth
    # as one stroke so it doesn't kink or all converge on the exact centre.
    cursors = plan.get("turns", {})
    points = []
    for road in layout.paths:
        points.extend([cursors.get(road["from"], road["points"][0][:2])])
        points.extend(p[:2] for p in road["points"][1:-1])
    points.append(layout.paths[-1]["points"][-1][:2])
    track(field, chaikin(points), plan["width"], 1)
    for side in layout.data["sides"]:
        track(field, [side["from"][:2], side["at"]], 2.55, .85)
    for path in plan["spurs"]:
        track(field, chaikin(path["points"]), path["width"], .78)
    # Only a trace remains where marauders enter. These tracks stop short
    # of the broad centre so a runner can still pick out the exit.
    for mouth in layout.mouths:
        if mouth["kind"] == "floor":
            continue
        a = np.array(mouth["rimPoint"])
        b = np.array(layout.sections[mouth["section"]]["at"])
        track(field, [mouth["at"], a, a + (b - a) * .34], 2.7, .44)
    return field

def inlays(layout, plan, field, detail):
    """The lower page stores one shared carving at a constant resolution.
    Its cuts and raised faces should still read on a small doorstep.
    """
    indices = field[:, :, 2]
    indices[:] = 0
    stamps = []
    if len(plan["inlays"]) > 12:
        raise ValueError("Too many inlays")
    for i, stamp in enumerate(plan["inlays"]):
        sec = layout.sections[stamp["section"]]
        center = np.asarray(stamp.get("at", sec["at"]))
        radius = stamp["radius"]
        angle = math.radians(stamp.get("rotation", sec.get("rot", 0)))
        stamps.append([*center.tolist(), math.cos(angle) / (2.2 * radius), math.sin(angle) / (2.2 * radius)])
        dest, x, z = window(indices, center - radius - 1.2, center + radius + 1.2)
        dest[np.hypot(x - center[0], z - center[1]) < radius + 1.1] = i + 1
    motif = plan["motif"]
    half = math.pi / motif["repeat"]
    z, x = (np.indices(indices.shape, np.float32) + .5) * 44 / len(indices) - 22
    radius = np.hypot(x, z)
    theta = np.abs((np.arctan2(z, x) + half) % (2 * half) - half)
    across, along = radius * np.sin(theta), radius * np.cos(theta)
    cuts = np.zeros_like(x)
    face = np.zeros_like(x)
    for element in motif["lines"]:
        if "arc" in element:
            distance = np.abs(radius - element["arc"])
        else:
            distance = np.full_like(x, 100.)
            points = element["path"]
            if element.get("curve"):
                points = chaikin(points)
            for a, b in zip(points[:-1], points[1:]):
                distance = np.minimum(distance, seg_dist(across, along, a, b)[0])
        width = element["width"] * .5
        weight = element.get("value", .94)
        # A recessed rim and an independently shaded line of stone or metal.
        np.maximum(cuts, smooth(width + .21, width + .08, distance) * (.85 if weight > 0 else -weight),
                   out=cuts)
        if weight > 0:
            np.maximum(face, smooth(width + .055, width - .055, distance) * weight, out=face)
    detail[:, :, 0] = np.rint(cuts * 255)
    detail[:, :, 1] = np.rint(face * 255)
    return stamps


def water_depth(doc, body, heights, detail):
    """The river, lagoon and marsh run at different levels, also below zero."""
    faces = []
    for node in doc["nodes"]:
        if node["name"].startswith("Water_"):
            for prim in doc["meshes"][node["mesh"]]["primitives"]:
                points = _accessor(doc, body, prim["attributes"]["POSITION"])
                indices = _accessor(doc, body, prim["indices"]).astype(int).reshape(-1, 3)
                faces.extend(points[indices])
    if not faces:
        return
    y, x = (np.indices(detail.shape[:2], np.float64) + .5) / DENSITY
    bed = map_coordinates(heights, [y, x], order=1, mode="nearest")
    depth = np.full_like(bed, -2.)
    # The shared sea rasterizer ignores submerged faces. Set its datum a
    # metre below the lowest pool on this map, in the layout's local frame.
    offset = np.array([0., 1. - min(np.min(f[:, 1]) for f in faces), 0.])
    _inland_depth(depth, (.25, .25), .5, bed + offset[1], (f + offset for f in faces))
    detail[:, :, 2] = np.rint(np.clip((depth + 1.) * 48, 0, 255))
    detail[:, :, 3] = np.rint(gaussian_filter((depth > .05).astype(float), 2.65) * 255)


def paint(layout, plan, cells, shade, doc, body, heights):
    """Two pages of RGBA8 in one upload. Top is plan data, bottom is detail."""
    if layout.W != layout.H:
        raise ValueError("Expected a square trail")
    pages = np.zeros((2 * len(cells), cells.shape[1], 4), np.uint8)
    field, detail = np.split(pages, 2)
    distance = (distance_transform_edt(cells) - distance_transform_edt(~cells)) * .5
    margin = smooth(-2.8, 2.8, gaussian_filter(distance, .98))
    field[:, :, 0] = np.rint(margin * 255)
    field[:, :, 1] = np.rint(roads(layout, plan, cells.shape) * 255)
    field[:, :, 3] = shade
    stamps = inlays(layout, plan, field, detail)
    water_depth(doc, body, heights, detail)
    return zlib.compress(pages.tobytes(), level=7), stamps



def kit_index(doc):
    kits = {}
    for i, mesh in enumerate(doc["meshes"]):
        if mesh["name"].startswith("Kit_"):
            key, part = mesh["name"][4:].rsplit("_", 1)
            if part.isdecimal():
                kits.setdefault(key, []).append(i)
    return kits


def bounds(doc, meshes):
    attrs = [doc["accessors"][p["attributes"]["POSITION"]]
             for i in meshes for p in doc["meshes"][i]["primitives"]]
    return np.min([a["min"] for a in attrs], axis=0), np.max([a["max"] for a in attrs], axis=0)


def check_clear(cells, at, scale, limits, angle):
    """The oriented bounds of every part must clear all open half-metre tiles."""
    x, _, z = at
    radius = np.linalg.norm(np.maximum(np.abs(limits[0]), np.abs(limits[1]))[::2]) * scale
    radius += math.sqrt(.125)  # half the diagonal of an EWCG square
    u, v = np.maximum(0, np.floor((np.array([x, z]) - radius) * 2).astype(int))
    end_u, end_v = np.ceil((np.array([x, z]) + radius) * 2).astype(int)
    near = np.argwhere(cells[v:end_v, u:end_u])
    if len(near):
        points = (near[:, ::-1] + [u + .5, v + .5]) * .5 - [x, z]
        c, s = math.cos(angle), math.sin(angle)
        local = points @ np.array([[c, -s], [s, c]])
        low, high = (corner[::2] * scale for corner in limits)
        gaps = np.maximum(0., np.maximum(low - local, local - high))
        if np.min(np.linalg.norm(gaps, axis=1)) < math.sqrt(.125):
            raise ValueError(f"Scenery at {at} could overhang the walk lattice")


def dress(doc, plan, cells, retired):
    """Only the last, explicitly owned group can be updated on a repeat bake."""
    nodes = doc["nodes"]
    root = nodes[0]["children"]
    groups = [i for i, n in enumerate(nodes) if n["name"] == GROUP]
    if groups:
        i, = groups
        if root[-1] != i or nodes[i]["children"] != list(range(i + 1, len(nodes))):
            raise ValueError("An unrelated node follows the landscape")
        if any(not n["name"].startswith("Kit_") or "_landscape_" not in n["name"] for n in nodes[i + 1:]):
            raise ValueError("Unexpected landscape child")
        root.pop()
        del nodes[i:]
    kits = kit_index(doc)
    for move in plan.get("relocations", []):
        node, = [node for node in nodes if node["name"] == move["node"]]
        if node["mesh"] in retired:
            raise ValueError(f"Cannot move retired mesh {move['node']}")
        if node["translation"][::2] not in (move["from"], move["at"][::2]):
            raise ValueError(f"Scenery has moved: {node['name']}")
        frame = _node_matrix(node)
        angle = math.atan2(frame[2, 0], frame[0, 0])
        check_clear(cells, move["at"], max(node.get("scale", [1.])), bounds(doc, [node["mesh"]]), angle)
        node["translation"] = move["at"]
    if plan["placements"]:
        members = []
        root.append(len(nodes))
        nodes.append({"name": GROUP, "children": members})
        for i, place in enumerate(plan["placements"]):
            meshes = kits[place["kit"]]
            if retired.intersection(meshes):
                raise ValueError(f"Landscape kit {place['kit']} contains a retired mesh")
            scale = place["scale"]
            at = place["at"]
            check_clear(cells, at, scale, bounds(doc, meshes), math.radians(place['rot']))
            a = -.5 * math.radians(place["rot"])
            for mesh in meshes:
                members.append(len(nodes))
                nodes.append({
                    "name": f"{doc['meshes'][mesh]['name']}_landscape_{i}", "mesh": mesh,
                    "translation": at, "rotation": [0., math.sin(a), 0., math.cos(a)], "scale": [scale] * 3,
                })


def finish(route, check):
    client = route / "client"
    source = route / "source"
    design = (source / "landscape.json").read_bytes()
    plan = json.loads(design)
    layout = Layout(json.loads((source / "layout.json").read_bytes()))
    manifest = json.loads((client / "world.json").read_bytes())
    grid = (client / "collision.bin").read_bytes()
    if hashlib.sha256(grid).hexdigest() != manifest["collision"]["sha256"]:
        raise ValueError("Walk lattice hash differs")
    cells = movement(grid, layout)
    glb = (client / "world.glb").read_bytes()
    retired, index = retirement(client / "world.glb", glb)
    doc, tail = glb_parts(glb)
    body = memoryview(tail)[8:]
    heights = lattice(doc, body, layout.W, layout.H)
    dress(doc, plan, cells, retired)
    result = {'world.glb': pack_glb(doc, tail)}
    new_index = refreshed_index(index, glb, result["world.glb"])
    field, stamps = paint(layout, plan, cells, contact(doc, body, heights, retired), doc, body, heights)
    result[FILE] = field
    manifest["trailGround"] = {
        "origin": [0, 0], "extent": [layout.W, layout.H],
        "size": [layout.W * DENSITY, layout.H * DENSITY * 2], "channels": 4,
        "inlays": stamps, "strength": [s["weight"] for s in plan["inlays"]],
        "sha256": hashlib.sha256(field).hexdigest(), "palette": plan["palette"],
    }
    manifest["provenance"]["landscape"] = f"gauntlets/{route.name}/source/landscape.json"
    manifest["provenance"]["landscapeSha256"] = hashlib.sha256(design).hexdigest()
    result["world.json"] = (json.dumps(manifest, indent=2) + "\n").encode()
    if new_index is not None and RETIREMENT.read_bytes() != index:
        raise ValueError("Retirement index changed during bake")
    for name, data in result.items():
        path = client / name
        if path.exists() and data == path.read_bytes():
            continue
        if check:
            raise ValueError(f"Stale {path}")
        path.write_bytes(data)
    if new_index is not None:
        RETIREMENT.write_bytes(new_index)
    print(f"{route.name}: {len(plan['placements'])} placements, {len(field):,} ground bytes", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("names", nargs="*")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--all", action="store_true")
    args = parser.parse_args()
    routes = sorted(p.parents[1] for p in HERE.parent.glob("*/source/landscape.json")) if args.all else [
        HERE.parent / name for name in args.names]
    if not routes:
        parser.error("Specify a trail folder or --all")
    for directory in routes:
        finish(directory, args.check)
