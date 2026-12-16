"""Refresh the game's heraldry fittings and boat bindings from the playable map packages.

The fittings use the active harbour standard exactly as sculpted. Keep the
vertex and index buffer unchanged. Drop the editor's external texture links:
the game supplies the thread, lacquer and burnished brass materials.

A departure is a server object, not a proximity guess. Follow the chart's
departure id to its authored boat node, checking the server row and tile
frame. The original Ravenhead and Coilmere ships predate the network
naming convention. Only routes listed in the active island network sail.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import struct


CLIENT = Path(__file__).resolve().parents[1]
MAPS = CLIENT.parent / "eloria-assets/maps/continent-v2"
DATA = CLIENT / "data/world"
SOURCE = CLIENT / "world_authoring/regions/tollholms/assets/prototypes/kit-harbour-banner-1.glb"
FITTINGS = CLIENT / "assets/world/heraldry/harbour.glb"
DEPARTURES = DATA / "boat-pennants.json"
STANDARDS = DATA / "town-standards.json"
# Pairs frame a street, landing or forecourt. Local x/z midpoint, line
# between the two staves (+Z towards +X, degrees), span in metres, scale.
STREETS = {
    "landfall": [
        (-174.65, -77.97, -3, 5.9, 0.81),
        (-162, -0.7, 16, 8.4, 0.82),
        (-145, 49, 100, 11, 0.93),
        (-86.6, -20.72, 16.1, 9.5, 0.95),
    ],
    "warrenmead": [
        (-10, 49, 80, 5.6, 0.76),
        (-17.5, 63.5, 45, 6.4, 0.73),
    ],
    "brambleshaw": [
        (-51.9, 85.1, 60, 7.8, 0.86),
        (-58.5, 98, 54, 6.4, 0.76),
        (-39.3, 20, 92, 6.4, 0.77),
    ],
    "pinebrow": [
        (-11.12, 102.68, 71, 5, 0.78),
    ],
    "twinbrook": [
        (39, 67, 90, 9, 0.84),
        (-94, 126, 82, 7, 0.78),
    ],
    "boarsend": [
        (176.5, -124.5, 45, 7, 0.8),
        (305.7, 82.71, 103, 5.5, 0.76),
    ],
    "hearthcroft": [
        (-173.94, 171.26, 130, 5.4, 0.79),
        (-170.13, 189.17, 80, 5.8, 0.74),
    ],
    "ravenhead": [
        (8, 235.6, -35, 7.4, 0.82),
        (-18, 239, 36, 7.6, 0.84),
    ],
    "reedfall": [
        (-51.85, 48, 85, 7.35, 0.83),
        (106, -159, 85, 6, 0.77),
    ],
    "stagheath": [
        (203.14, 182.5, 16, 7, 0.83),
        (216.5, 166, 104, 6.8, 0.81),
    ],
    "greenlight": [
        (0.84, 112.69, 88, 6.7, 0.8),
        (25, 149, -2, 7.8, 0.84),
    ],
    "saltsound": [
        (-450.29, 109.96, 69, 6.5, 0.8),
        (-448.5, -2, 0, 5.8, 0.77),
    ],
    "coilmere": [
        (-122, 9, 14, 9.4, 0.86),
        (-111.61, 70.71, 38, 6.5, 0.79),
        (-168.01, -23.01, 117, 8.5, 0.82),
    ],
    "suncoil": [
        (-205.44, 67.44, 166, 7.4, 0.89),
        (-188, 62, 0, 10, 0.93),
    ],
    "hornmere": [
        (-312, -343.5, 0, 10.2, 0.96),
        (-333.06, -355.56, 146, 7.8, 0.85),
        (-373.15, -311.94, 2, 7.8, 0.85),
    ],
    "ringholm": [
        (280, -113, 90, 10, 1.02),
        (280, -163.65, 90, 8.5, .94),
        (-75.42, -9.34, 138, 5.7, 0.82),
    ],
    "whitepeak": [
        (146.68, 44, -6, 6, 0.85),
        (107, -80.48, 90, 6, 0.8),
    ],
}
# Standalone market signs. Keys are the same as the outdoor service dots
# on the chart. A merchant moving indoors must leave the market as well.
MARKET_SIGNS = {
    "Rowan Hale": (-166.867, 32.966, 189, .82, "tools"),
    "Bettany Orl": (-169.77, 42.72, 16.1, .82, "inn"),
}
HAND_PLACED = {
    ("ravenhead", 23): "tollholms_kit_sw_ferry_ship_001",
    ("coilmere", 23): "tollholms_kit_sw_ferry_ship_002",
}
VESSELS = {"kit-fishing-boat-1": "lake", "kit-fishing-boat-2": "packet", "kit-sw-ferry-ship": "ship"}


def read(path: Path) -> dict:
    return json.loads(path.read_bytes())


def document(path: Path) -> dict:
    with path.open("rb") as glb:
        magic, version, _, size, kind = struct.unpack("<4sIII4s", glb.read(20))
        if (magic, version, kind) != (b"glTF", 2, b"JSON"):
            raise ValueError(f"{path}: expected a GLB 2.0 package")
        return json.loads(glb.read(size))


def fittings() -> bytes:
    raw = SOURCE.read_bytes()
    doc = document(SOURCE)
    binary = raw[20 + struct.unpack_from("<I", raw, 12)[0]:]
    if not binary[4:8] == b"BIN\x00":
        raise ValueError("missing harbour standard mesh")
    for key in ("images", "textures", "samplers"):
        doc.pop(key, None)
    parts = {"dark_iron", "crownwater_gilt", "canvas_awning"}
    if {material["name"] for material in doc["materials"]} != parts:
        raise ValueError("unexpected harbour standard parts")
    doc["materials"] = [{"name": material["name"]} for material in doc["materials"]]
    body = json.dumps(doc, separators=(",", ":")).encode("utf-8")
    body += b" " * (-len(body) % 4)
    return struct.pack("<4sIII4s", b"glTF", 2, 20 + len(body) + len(binary), len(body), b"JSON") + body + binary


def street_posts(region, pairs, services):
    for x, z, angle, span, scale in pairs:
        rad = math.radians(angle)
        for side in (-1, 1):
            px = round(x + side * span * .5 * math.sin(rad), 3)
            pz = round(z + side * span * .5 * math.cos(rad), 3)
            yaw = (angle + (180 if side > 0 else 0)) % 360
            yield px, pz, yaw, scale, ""
    if region == "landfall":
        # Single civic post at the entrance to the canopied market.
        yield -167.993, 25.854, 9, .82, ""
    for seller in services:
        name = seller["name"]
        px, pz, yaw, scale, trade = MARKET_SIGNS[name]
        if not 1. < math.dist(seller["position"], (px, pz)) < 4.:
            raise ValueError(f"{region}: review the position of {name}'s sign")
        yield px, pz, yaw, scale, trade


def standards() -> dict:
    """Bind each standard to the cell that owns its foot, in map metres."""
    result = {}
    chart = read(CLIENT / "data/maps/cartography-continent-v2.json")
    services = {r["serverMap"]: r.get("serviceMarkers", []) for r in chart["regions"]}
    if {s["name"] for group in services.values() for s in group} != MARKET_SIGNS.keys():
        raise ValueError("review the market signs against the active outdoor merchants")
    for region, pairs in STREETS.items():
        folder = MAPS / region / "client"
        world = read(folder / "world.json")
        cells = {row["id"]: row["bounds"] for row in world["streamingChunks"]["chunks"]}
        grid = world["collision"]
        raw = (folder / grid["binary"]).read_bytes()
        magic, version, _, width, height = struct.unpack_from("<4sHHII", raw)
        if (magic, version, width, height) != (b"EWCG", 2, grid["width"], grid["height"]):
            raise ValueError(f"{region}: expected a half-cell walk grid")
        metres = grid["cellMetres"]
        ox, oz = grid["originMetres"]
        levels = grid["heightEncoding"]
        budget = read(folder / "publication.json")["chunkBudget"]
        left, top = budget["originMetres"]
        size = budget["cellMetres"]

        grouped = {}
        for px, pz, yaw, scale, trade in street_posts(region, pairs, services[region]):
            i, j = math.floor((oz - pz) / metres), math.floor((px - ox) / metres)
            cell = f"{math.floor((px - left) / size):02d}_{math.floor((pz - top) / size):02d}"
            if cell not in cells or not (0 <= i < height and 0 <= j < width):
                raise ValueError(f"{region}: outside cell {cell} at {px}, {pz}")
            bounds = cells[cell]
            if not (bounds["min"][0] <= px <= bounds["max"][0]
                    and bounds["min"][2] <= pz <= bounds["max"][2]):
                raise ValueError(f"{region}/{cell}: standard outside streamed bounds")
            level = raw[16 + i * width + j]
            if level == 0:
                raise ValueError(f"{region}: blocked ground at {px}, {pz}")
            # Sink the staff past the height quantization error. No new
            # obstruction or pick target is added to the walking surface.
            y = levels["origin"] + (level - .55) * levels["step"] - .25
            post = [px, round(y, 3), pz, yaw, scale]
            if trade:
                post.append(trade)
            grouped.setdefault(cell, []).append(post)
        result[region] = grouped
    return result


def street_data() -> bytes:
    # Compact the individual point records, keep the cells easy to diff.
    lines = []
    for region, cells in standards().items():
        body = ",\n".join(f'    "{cell}": {json.dumps(rows)}' for cell, rows in sorted(cells.items()))
        lines.append(f'  "{region}": {{\n{body}\n  }}')
    return ("{\n" + ",\n".join(lines) + "\n}\n").encode()


def fleet(region: str, world: dict) -> dict:
    ships = {}
    for cell in world["streamingChunks"]["chunks"]:
        path = (MAPS / region / "client" / cell["manifest"]).with_name("world.glb")
        nodes = document(path)["nodes"]
        for node in nodes:
            name = node.get("name", "")
            if not name.startswith("Authored_") or "matrix" not in node:
                continue
            pending = list(node.get("children", []))
            while pending:
                child = nodes[pending.pop()]
                if child.get("name") in VESSELS:
                    if name in ships:
                        raise ValueError(f"ambiguous boat {region}/{name}")
                    ships[name] = (cell["id"], VESSELS[child["name"]], node["matrix"])
                pending.extend(child.get("children", []))
    return ships


def departures() -> dict:
    network = read(CLIENT / "data/maps/cartography-continent-v2.json")["boatNetwork"]
    docks = {entry["id"]: entry for entry in network["docks"]}
    rows = read(MAPS / "_continent_v2/content/server-rows.json")["maps"]
    by_map = {}
    for dock_id, dock in docks.items():
        for boat in dock["boats"]:
            destination = docks[boat["to"]]["serverMap"]
            stem = f"boatnet_{dock_id}_boat_{boat['to']}".replace("-", "_")
            by_map.setdefault(dock["serverMap"], []).append(
                (boat["objectId"], boat["destination"], destination, stem, boat["position"]))
    result = {}
    for region, voyages in sorted(by_map.items()):
        world = read(MAPS / region / "client/world.json")
        dx, _, dz = world["continentGeography"]["translation"]
        transform = world["coordinateTransform"]
        if not transform["invertServerY"] or transform["metresPerTile"] != 1:
            raise ValueError(f"{region}: new coordinate frame")
        sx, sy = transform["serverOrigin"]
        ships = fleet(region, world)
        portals = {row["objectId"]: row["portal"] for row in rows[region]["interactives"].values()
                   if row.get("role") == "portal"}
        records = {}
        for oid, label, destination, stem, position in sorted(voyages):
            if portals[oid]["destinationMap"] != destination or str(oid) in records:
                raise ValueError(f"{region}: inconsistent crossing {oid}")
            x, z = position[0] - dx, position[1] - dz
            node = "Authored_" + HAND_PLACED.get((region, oid), stem)
            chunk, vessel, matrix = ships.pop(node)
            gap = math.hypot(matrix[12] - x, matrix[14] - z)
            if not 2 < gap < (24 if vessel == "ship" else 12):
                raise ValueError(f"{region}: {node} is {gap:g} m from its pier")
            side = 1 if (x - matrix[12]) * matrix[8] + (z - matrix[14]) * matrix[10] > 0 else -1
            records[str(oid)] = dict(tile=[math.floor(sx + x), math.floor(sy - z)], region=destination,
                                     destination=label, vessel=vessel, side=side, chunk=chunk, node=node)
        result[region] = records
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="report changes without writing")
    args = parser.parse_args()
    products = {FITTINGS: fittings(), STANDARDS: street_data(),
                DEPARTURES: (json.dumps(departures(), indent=2) + "\n").encode()}
    for path, data in products.items():
        if path.is_file() and path.read_bytes() == data:
            continue
        if args.check:
            raise SystemExit(f"Out of date: {path.name}")
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_bytes(data)
        print(path.name, len(data))


if __name__ == "__main__":
    main()
