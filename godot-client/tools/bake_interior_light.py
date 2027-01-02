"""Derive the walkable floors' soft light from the published interiors.
Rebuild after changes to the placed kits, floor plans or their materials. No
model is created, edited or exported here. The runtime uses the original floor
materials with the light on their unused secondary coordinates. The underground
pools read shore distance from alpha and the bed from RGB. Only the regional
packed textures and their table are outputs. Requires numpy, scipy and Pillow.
"""

import argparse
import hashlib
import json
import math
import struct
from pathlib import Path
import zlib

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter, maximum_filter

PROJECT = Path(__file__).resolve().parents[1]
MAPS = PROJECT.parent / "eloria-assets/maps/continent-v2"
DATA = PROJECT / "data/world"


def geometry(file):
    """Read positions in the local space of these two static kits."""
    data = file.read_bytes()
    if data[:4] != b"glTF" or data[16:20] != b"JSON":
        raise ValueError(f"Expected a static GLB in {file}")
    length = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20 : 20 + length])

    def array(index):
        accessor = doc["accessors"][index]
        view = doc["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        kind = {5126: "<f4", 5123: "<u2", 5125: "<u4"}[accessor["componentType"]]
        size = {"VEC3": 3, "SCALAR": 1}[accessor["type"]]
        if view.get("byteStride") not in (None, np.dtype(kind).itemsize * size) or "sparse" in accessor:
            raise ValueError(file)
        return np.frombuffer(data, kind, count=accessor["count"] * size, offset=28 + length + offset).reshape(
            -1, 3
        )

    def walk(index, scale, translation):
        n = doc["nodes"][index]
        if "matrix" in n or "rotation" in n:
            raise ValueError(file)
        offset = translation + scale * n.get("translation", [0.0, 0.0, 0.0])
        size = scale * n.get("scale", [1.0, 1.0, 1.0])
        if "mesh" in n:
            for part in doc["meshes"][n["mesh"]]["primitives"]:
                points = array(part["attributes"]["POSITION"])
                yield n["name"], points * size + offset, array(part["indices"])
        for child in n.get("children", []):
            yield from walk(child, size, offset)

    for root in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        yield from walk(root, np.ones(3), np.zeros(3))


def stamps(assets, placements):
    """Match UndergroundScenery.dress, including the flattened mine rails."""
    cache = {}
    for row in placements:
        name = row["asset"]
        if name not in cache:
            path = PROJECT / assets[name].removeprefix("res://")
            cache[name] = np.concatenate([p for _, p, _ in geometry(path)])
        points = cache[name] * row.get("scale", 1)
        if name == "mine_rail":
            points[:, 1] = cache[name][:, 1] * 0.1
        a = math.radians(row.get("yaw", 0))
        c, s = math.cos(a), math.sin(a)
        points[:, [0, 2]] = points[:, [0, 2]] @ [[c, -s], [s, c]]
        points += row["position"]
        yield points[(points[:, 1] < 3.8) & (points[:, 1] > -0.25)]


def walkable(parts, origin, density, width, height):
    # Work from the drawn triangles. Leave a gap where the foot of a
    # partition ends at a door, even when its lintel spans the opening.
    grid = Image.new("L", (width, height))
    draw = ImageDraw.Draw(grid)
    for name, points, triangles in sorted(parts, key=lambda p: not p[0].startswith("Walk_")):
        walk = name.startswith("Walk_")
        if not walk and not name.startswith("Part_"):
            continue
        if not walk and points[:, 1].min() > 0.05:
            continue
        xy = ((points[:, [0, 2]] - origin) * density).round().astype(int)
        for indices in triangles:
            if walk:
                draw.polygon(xy[indices].reshape(-1).tolist(), 1)
            else:
                feet = indices[points[indices, 1] <= 0.05]
                if len(feet) >= 2:
                    draw.line(xy[feet].reshape(-1).tolist(), fill=0, width=max(1, round(0.15 * density)))
    return distance_transform_edt(np.asarray(grid)).astype(np.float32) / density


def windows(parts, x, z):
    """Soft projection of a leaded pane with a warm centre and a cool rim."""
    light = np.zeros((z.shape[0], x.shape[1]), np.float32)
    for name, points, _ in parts:
        if "_window_leaded" not in name:
            continue
        # Each leaded window in Landfall Town is a separate quad.
        for pane in points.reshape(-1, 4, 3):
            px, py, pz = pane.mean(0)
            if "_east_" in name or "_west_" in name:
                along, across = (px - x if "_east_" in name else x - px), z - pz
            else:
                along, across = (pz - z if "_south_" in name else z - pz), x - px
            along = (along - 1.4 * py) / (np.ptp(pane[:, 1]) * 0.91)
            across = (across - 0.44 * along) / (np.ptp(pane[:, [0, 2]], axis=0).max() * 0.68)
            a, b = np.abs(along), np.abs(across)
            glare = np.clip((1 - a) * 5, 0, 1) * np.clip((1 - b) * 5, 0, 1)
            lead = 0.62 + 0.38 * np.clip(np.minimum(a, b) * 10, 0, 1)
            np.maximum(light, (0.78 * glare * lead + 0.22 * np.exp(-0.56 * (a * a + b * b))), out=light)
    return light


def worn_path(plan, origin, density, x, z, north):
    """Diffuse wear between the planned rooms. Use each original bend."""
    rooms = plan["rooms"]
    image = Image.new("L", (x.size, z.size))
    draw = ImageDraw.Draw(image)
    for a, b, width, *bends in plan["links"]:
        line = [rooms[a][:2]] + (bends[0] if bends else []) + [rooms[b][:2]]
        pixels = [((u - origin[0]) * density, (north - v - origin[1]) * density) for u, v in line]
        draw.line(pixels, fill=1, width=round(min(2.5, width * 0.4) * density), joint="curve")
    wear = gaussian_filter(np.asarray(image, np.float32), 0.65 * density)
    return wear * (0.82 + 0.15 * np.sin(0.84 * x + np.sin(z * 0.61)) + 0.09 * np.cos(1.32 * z - x * 0.32))


def threshold(plan, x, z, north):
    """Worn stonework in the thresholds of built chambers. No glowing markers."""
    style = plan["style"]
    if style not in ("barrow", "vault", "catacomb", "undercity", "sunken"):
        return 0.0
    a, b, rx, rz = plan["rooms"][0]
    radius = min(rx, rz, 8.0) * 0.69
    dx, dz = (x - a) / radius, (z - north + b) / radius
    r, theta = np.hypot(dx, dz), np.arctan2(dz, dx)

    def line(d):
        return np.clip(1.36 - np.abs(d) * radius * 3.6, 0.0, 1.0)

    if style == "barrow":
        # Staggered square slabs around the entrance.
        band = np.maximum(np.maximum(np.abs(dx), np.abs(dz)), (np.abs(dx) + np.abs(dz)) * 0.71)
        shape = np.maximum(np.maximum(line(band - 1), line(band - 0.78)), line(band - 0.39))
        joints = np.abs(np.sin(8 * theta))
        shape = np.maximum(shape, (joints < 0.28) * (0.78 < band) * (band < 1))
    elif style == "vault":
        # The reflected points of a compass rose.
        shape = np.maximum(line(r - 1), line(r - 0.82))
        shape = np.maximum(shape, line(r - 0.49 - 0.24 * np.cos(8 * theta)))
    else:
        # Braided stone in the Serpent halls.
        shape = np.maximum(line(r - 1.04), line(r - 0.61))
        braid = 0.14 * np.sin(5 * theta)
        shape = np.maximum(shape, np.maximum(line(r - 0.826 - braid), line(r - 0.826 + braid)))
    return shape * (0.91 + 0.09 * np.sin(3.7 * x - 2 * z))


def vestibule(rgb, x, z, room, density):
    """Inlay echoes the snow peaks and plumb line of the Votary banner."""
    cx, cz = (room["x0"] + room["x1"]) / 2, (room["z0"] + room["z1"]) / 2
    # Resolve the narrow brass insets at sixteen samples per texel.
    columns = np.flatnonzero(np.abs(x.ravel() - cx) <= 3)
    rows = np.flatnonzero(np.abs(z.ravel() - cz) <= 3)
    sub = (np.arange(4) / 4 - 0.375) / density
    dx = (x[:, columns].T - cx + sub).reshape(1, -1)
    dz = (z[rows, :] - cz + sub).reshape(-1, 1)
    dist = np.hypot(dx, dz)
    theta = np.arctan2(dz, dx)
    a = np.abs(dx)
    # Veined limestone, with a paired brass fillet and small slate keys.
    colour = np.ones((*dist.shape, 3), dtype=np.float32)

    def fill(mask, ink):
        colour[np.broadcast_to(mask, dist.shape)] = ink

    slate = [0.45, 0.51, 0.62]
    gold = [0.98, 0.78, 0.43]
    fill(np.abs(dist - 2.68) < 0.19, slate)
    fill(np.abs(dist - 2.68) < 0.099, gold)
    fill(np.abs(dist - 2.30) < 0.060, slate)
    fill((np.abs(dist - 2.31) + np.abs(np.sin(theta * 4)) * 0.86) < 0.34, slate)
    fill((np.abs(dist - 2.31) + np.abs(np.sin(theta * 4)) * 0.86) < 0.165, gold)
    peaks = np.minimum(-1.30 + a * 1.43, -0.57 + np.abs(a - 1.03) * 1.72)
    fill((a < 1.74) & (dz > peaks) & (dz < 0.60), [0.52, 0.74, 0.98])
    fill((a < 1.75) & (np.abs(dz - peaks) < 0.059) & (dz < 0.60), slate)
    fill((a < 1.77) & (np.abs(dz - 0.60) < 0.055), slate)
    fill((a < 0.62) & (np.abs(dz + 1.66) < 0.08), slate)
    fill((a < 0.055) & (dz > -1.66) & (dz < 0.52), slate)
    pendant = np.minimum((dz - 0.27) * 0.87, (1.8 - dz) * 0.42)
    fill(a < pendant, slate)
    fill(a < pendant - 0.13, gold)
    rgb[np.ix_(rows, columns)] *= colour.reshape(len(rows), 4, len(columns), 4, 3).mean(axis=(1, 3))


def basin(tile, parts, origin, density, cover):
    """Use alpha for the shore distance. Only deep inside the unfloored
    basins can we also paint a bed, broken caustics and submerged shade in
    RGB, without spilling onto a walkable bank or a lower mip of its light.
    """
    h, w = tile.shape[:2]
    pools = [part for part in parts if part[0].startswith("Water_")]
    if not pools:
        return
    mask = Image.new("L", (w, h))
    draw = ImageDraw.Draw(mask)
    for _, points, triangles in pools:
        xy = ((points[:, [0, 2]] - origin) * density - 0.5).round().astype(int)
        for triangle in xy[triangles]:
            draw.polygon(triangle.reshape(-1).tolist(), 1)
    if not mask.getbbox():
        raise ValueError(f"Pool outside floor bounds in {pools[0][0]}")
    dist = distance_transform_edt(np.asarray(mask)) / density
    tile[:, :, 3] = (255 * (1 - np.clip((dist - 0.195) / 2.375, 0, 1))).round().astype("u1")
    j, i = np.where(dist > 0.54)
    x = (i + 0.5) / density + origin[0]
    z = (j + 0.5) / density + origin[1]
    a = np.sin(1.16 * x + 0.73 * z) + 0.57 * np.cos(1.67 * z - 0.35 * x)
    b = np.cos(0.87 * x - 1.26 * z) + 0.45 * np.sin(1.77 * x - 0.64 * z)
    shoal = 0.47 + 0.18 * a + 0.16 * b
    # Three families of wavering light crossing on the pool bed.
    caustic = np.abs(np.sin(2.2 * x + b) + np.cos(2.56 * z + a) + 0.84 * np.cos(1.61 * x + 1.95 * z - a))
    bed = np.stack([shoal, np.exp(-6.5 * caustic**2), 1 - cover[j, i]], axis=1)
    weight = np.minimum(1, (dist[j, i] - 0.54) / 0.32)[:, None]
    tile[j, i, :3] = (tile[j, i, :3] * (1 - weight) + weight * 255 * bed.clip(0, 1)).round().astype("u1")


def paint(section, parts, kit, lamps, density, plan, north, spaces):
    inside = plan is None
    lower = np.array(section["bounds"]["min"])
    upper = np.array(section["bounds"]["max"])
    origin = np.floor(lower) - 1
    width, height = (np.ceil(upper) + 1 - origin).astype(int) * density
    dist = walkable(parts, origin, density, width, height)
    x = (np.arange(width, dtype=np.float32)[None, :] + 0.5) / density + float(origin[0])
    z = (np.arange(height, dtype=np.float32)[:, None] + 0.5) / density + float(origin[1])
    ground = np.zeros_like(dist)
    canopy = np.zeros_like(dist)
    for p, attached in kit:
        # These pieces vanish with a cutaway wall. Let the wall's own
        # ambient edge carry most of their shade in either camera direction.
        weight = 0.4 if attached else 1.0
        px, y, pz = p.T
        i = np.floor((px - origin[0]) * density).astype(int)
        j = np.floor((pz - origin[1]) * density).astype(int)
        ok = (i >= 0) & (j >= 0) & (i < width) & (j < height)
        at = (j[ok], i[ok])
        np.maximum.at(ground, at, weight * np.clip(1.2 - 2.3 * y[ok], 0, 1))
        np.maximum.at(canopy, at, weight * np.clip(1.15 - 0.36 * y[ok], 0, 1))

    # Tight feet, a softer weight underneath the volume of a table or
    # rock, then broad bounced light. The town has four times the linear
    # resolution of a cave, where a leg-sized hard spot reads as a pit.
    def blur(f, r):
        return gaussian_filter(f, r * density, mode="constant")

    tight = blur(maximum_filter(ground, 3), 0.10)
    shelter = maximum_filter(canopy, max(3, 1 + 2 * round(0.13 * density)))
    volume = blur(shelter, 0.31)
    pool = blur(shelter, 0.8)
    edge = 0.24 * np.exp(-dist / 0.30) + 0.20 * np.exp(-dist / 1.55)
    contact = np.minimum(0.66, 0.30 * tight + 0.24 * volume + 0.26 * pool)
    lit = np.zeros_like(dist)
    for row in lamps:
        px, _, pz = row["position"]
        if lower[0] < px < upper[0] and lower[1] < pz < upper[1]:
            np.maximum(lit, np.exp(-0.21 * ((x - px) ** 2 + (z - pz) ** 2)), out=lit)
    shafts = windows(parts, x, z) if inside else np.zeros_like(dist)
    if inside:
        room = 0.845 + 0.20 * lit + 0.34 * shafts
        factor = (1 - edge) * (1 - contact) * room
        shade = np.clip(1.1 - factor, 0, 1)
        rgb = np.stack(
            [
                factor * (1 - shade * 0.11),
                factor * (1 - shafts * 0.085),
                factor * (1.045 + 0.16 * shade - 0.26 * shafts - 0.105 * lit),
            ],
            axis=2,
        )
        if section["id"] == "temple_practice":
            entry = next(r for r in spaces.values() if r["section"] == section["id"] and r["room"] == 0)
            vestibule(rgb, x, z, entry, density)
    else:
        edge *= 0.76
        contact *= 0.54
        wear = worn_path(plan, origin, density, x, z, north)
        inset = threshold(plan, x, z, north)
        room = 0.924 + 0.097 * wear + 0.12 * lit
        if plan["style"] in ("mine", "deep_mine", "basalt"):
            room += 0.04
        factor = room * (1 - edge) * (1 - contact)
        factor *= 1 - 0.27 * inset
        cool = 1 - np.minimum(1, factor)
        rgb = np.stack(
            [
                factor * (1 - cool * 0.18),
                factor * (1 - inset * 0.08),
                factor * (1.027 + cool * 0.32 - 0.102 * wear - 0.16 * inset),
            ],
            axis=2,
        )
    tile = np.full((height, width, 4), 255, np.uint8)
    tile[:, :, :3] = (255 * rgb.clip(0, 1)).round().astype("u1")
    if not inside:
        basin(tile, parts, origin, density, np.minimum(1.0, volume * 0.74 + pool * 0.65))
    return origin, tile


def bake(name):
    inside = name == "town"
    config = json.loads((DATA / f"{name}-scenery.json").read_text(encoding="utf8"))
    map_id = config["map"]
    directory = MAPS / map_id / "client"
    world = json.loads((directory / "world.json").read_text(encoding="utf8"))
    if world["asset"]["id"] != map_id:
        raise ValueError(f"Scenery map differs from {map_id}")
    north = world["coordinateTransform"]["serverOrigin"][1]
    density = 16 if inside else 4
    width = 1536 if inside else 2304
    rows = world["sections"]
    plans = {}
    if not inside:
        import sys
        source = MAPS / "_continent_v2"
        sys.path.insert(0, str(source))
        try:
            from regional_underground import local_plan
        finally:
            sys.path.pop(0)
        plan = local_plan(json.loads((source / "content/underground.json").read_bytes()),
                          json.loads((source / "content/underground-frames.json").read_bytes()))
        plans = {s["id"]: s for s in plan["sections"]}
    by_id = {s["id"]: [] for s in rows}
    sections = sorted(rows, key=lambda s: s["bounds"]["max"][1] - s["bounds"]["min"][1], reverse=True)
    for part in geometry(directory / "world.glb"):
        for key in by_id:
            if part[0].split("_", 1)[-1].startswith(key + "_"):
                by_id[key].append(part)
                break
    cast = {key: [] for key in by_id}
    for row, points in zip(config["placements"], stamps(config["assets"], config["placements"])):
        x, _, z = row["position"]
        for s in rows:
            xl, zl = s["bounds"]["min"]
            xh, zh = s["bounds"]["max"]
            if xl - 1 <= x <= xh + 1 and zl - 1 <= z <= zh + 1:
                cast[s["id"]].append((points, bool(row.get("cutawayWall"))))
                break
        else:
            raise ValueError(f"Unplaced {row['asset']} at {x}, {z} in {map_id}")
    # Pack in decreasing height order, keeping at least one metre of
    # padding around every section. Offsets are in texels relative to
    # the GLB's local XZ frame, independent of the camera or tile origin.
    left = top = bottom = 0
    offsets = {}
    tiles = []
    for s in sections:
        key = s["id"]
        if not any(part[0].startswith("Walk_") for part in by_id[key]):
            raise ValueError(f"No walkable mesh in {key}")
        plan = None if inside else plans[key]
        origin, tile = paint(
            s,
            by_id[key],
            cast[key],
            world["lighting"]["markers"],
            density,
            plan,
            north,
            world.get("spaces", {}),
        )
        h, w, _ = tile.shape
        if left + w > width:
            top, left = bottom, 0
        if w > width:
            raise ValueError(key)
        bottom = max(bottom, top + h)
        tiles.append((left, top, tile))
        offsets[key] = [left - int(origin[0]) * density, top - int(origin[1]) * density]
        left += w
    if bottom > 4096:
        raise ValueError(f"{map_id} light texture exceeds 4096px")
    if not inside:
        width = max(x + tile.shape[1] for x, _, tile in tiles)
    atlas = np.full((bottom, width, 4), 255, np.uint8)
    for x, z, tile in tiles:
        h, w, _ = tile.shape
        atlas[z : z + h, x : x + w] = tile
    record = dict(
        size=[width, bottom],
        channels=4,
        origin=[0, 0],
        extent=[width / density, bottom / density],
        offsets=offsets,
    )
    return map_id, record, atlas.tobytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--apply", action="store_true", help="write the interior textures and their metadata")
    mode.add_argument("--check", action="store_true", help="check the committed samples and hashes")
    args = parser.parse_args()
    metadata = DATA / "interior-light.json"
    result = {}
    scope = json.loads((DATA.parent / "maps/geometry-cache-scope.json").read_bytes())
    for key in ["town", *(Path(row["config"]).name.removesuffix("-scenery.json")
                          for row in scope["asset_overlays"])]:
        map_id, record, samples = bake(key)
        path = DATA / f"{map_id}-light.bin"
        data = path.read_bytes() if path.is_file() else b""
        try:
            matches = bool(data) and zlib.decompress(data) == samples
        except zlib.error:
            matches = False
        if not matches:
            if args.check:
                raise SystemExit(f"Rebuild stale interior lighting in {path.name}")
            data = zlib.compress(samples, 9)
            path.write_bytes(data)
        record["sha256"] = hashlib.sha256(data).hexdigest()
        result[map_id] = record
        print(f"{map_id}  {len(record['offsets'])} sections  {len(data):,} bytes")
    if args.check:
        if json.loads(metadata.read_text(encoding="utf8")) != result:
            raise SystemExit(f"Stale {metadata.name}")
    else:
        metadata.write_text(json.dumps(result, indent=2) + "\n", encoding="utf8", newline="\n")


if __name__ == "__main__":
    main()
