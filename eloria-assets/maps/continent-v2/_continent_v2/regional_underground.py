"""Partition the finished underground shell without re-tessellating any surfaces.

Author all sections together so their tiles remain stable. The first exterior
door owns a through-cave. Deeper floors without a door have explicit parents,
since a two-way passage can cross a regional boundary.
"""
import json
import struct
from copy import deepcopy

DEEP = {
    "lantern_mine": "landfall",
    "old_seam": "landfall",
    "sunken_sanctum": "suncoil",
    "frozen_deep": "whitepeak",
}


def owners(plan):
    result = {}
    for section in plan["sections"]:
        key = section["id"]
        doors = section.get("entrances") or [section.get("entrance")]
        parent = doors[0]["map"] if doors[0] else DEEP[key]
        result[key] = parent + "_insides"
    return result


def shell(source, sections, label, shift):
    """Copy only selected flat builder nodes and their complete glTF dependencies."""
    size = struct.unpack_from("<I", source, 12)[0]
    original = json.loads(source[20:20 + size])
    binary = memoryview(source)[28 + size:]
    output = {k: original[k] for k in ("asset", "scene", "scenes", "samplers")}
    output["nodes"] = [{"name": label.replace(" ", "_"), "children": []}]
    payload = bytearray()
    indices = {}
    positions = []

    def copy(kind, index):
        if (kind, index) in indices:
            return indices[kind, index]
        rows = output.setdefault(kind, [])
        item = deepcopy(original[kind][index])
        indices[kind, index] = len(rows)
        rows.append(item)
        if kind == "meshes":
            for part in item["primitives"]:
                positions.append(copy("accessors", part["attributes"]["POSITION"]))
                part["attributes"] = {k: copy("accessors", v) for k, v in part["attributes"].items()}
                part["indices"] = copy("accessors", part["indices"])
                part["material"] = copy("materials", part["material"])
        elif kind == "materials":
            for group in (item, item["pbrMetallicRoughness"]):
                for k, v in group.items():
                    if k.endswith("Texture"):
                        v["index"] = copy("textures", v["index"])
        elif kind == "textures":
            item["source"] = copy("images", item["source"])
        elif kind == "accessors":
            item["bufferView"] = copy("bufferViews", item["bufferView"])
        elif kind == "bufferViews":
            start = item.get("byteOffset", 0)
            item["byteOffset"] = len(payload)
            payload.extend(binary[start:start + item["byteLength"]])
            payload.extend(bytes(-len(payload) % 4))
        return indices[kind, index]

    for node in original["nodes"][1:]:
        if any("_" + key + "_" in node["name"] for key in sections):
            if set(node) != {"mesh", "name"}:
                raise ValueError("Unexpected transformed underground mesh")
            output["nodes"][0]["children"].append(len(output["nodes"]))
            output["nodes"].append(dict(node, mesh=copy("meshes", node["mesh"])))
    # Translate the baked vertices, leaving normals, UVs and mesh names intact.
    # Collision, floor painting and section culling all read these same vertices.
    import numpy as np
    positions = [output["accessors"][idx] for idx in set(positions)]
    for accessor in positions:
        view = output["bufferViews"][accessor["bufferView"]]
        if accessor["componentType"] != 5126 or view.get("byteStride", 12) != 12:
            raise ValueError("Expected packed float32 underground positions")
        start = view["byteOffset"] + accessor.get("byteOffset", 0)
        xyz = np.frombuffer(payload, "<f4", accessor["count"] * 3, start).reshape(-1, 3)
        xyz += shift
        accessor.update(min=xyz.min(axis=0).tolist(), max=xyz.max(axis=0).tolist())
    bounds = {k: [fn(p[k][axis] for p in positions) for axis in range(3)]
              for k, fn in (("min", min), ("max", max))}
    output["buffers"] = [{"byteLength": len(payload)}]
    data = json.dumps(output, separators=(",", ":")).encode()
    data += b" " * (-len(data) % 4)
    header = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(data) + len(payload), len(data), b"JSON")
    return header + data + struct.pack("<I4s", len(payload), b"BIN\0") + payload, bounds, {
        image["uri"] for image in output["images"]
    }


def local_plan(source, frames):
    """Project the continuous authoring plan into each region's own tile frame.

    Preserve the surface side of each door, facing vectors and passage order.
    Cross-region passage ends each belong to their own destination frame.
    """
    plan = deepcopy(source)
    owner = owners(plan)
    if set(owner.values()) != set(frames):
        raise ValueError("Regional frames and section owners disagree")

    def move(point, key, offset=0):
        x, y, _ = frames[owner[key]]
        point[offset] -= x
        point[offset + 1] -= y

    for section in plan["sections"]:
        key = section["id"]
        for record in [section, *section.get("entrances", [])]:
            for field in ("arrival", "exit"):
                if field in record:
                    move(record[field], key)
        for field in ("rooms", "pools", "shafts"):
            for point in section.get(field, []):
                move(point, key)
        for link in section["links"]:
            for bend in link[3] if len(link) > 3 else []:
                move(bend, key)
        for prop in section.get("props", []):
            move(prop["at"], key)
        for ledge in section.get("ledges", []):
            if "terrace" in ledge:
                move(ledge["terrace"], key)
            for point in ledge.get("polygon", []):
                move(point, key)
            for ramp in ledge["ramps"]:
                move(ramp, key)
                move(ramp, key, 2)
        for node in section["nodes"]:
            move(node, key, 2)
        for spawn in section["spawns"]:
            move(spawn, key, 1)
    for passage in plan["passages"]:
        for end in passage["ends"]:
            move(end["tile"], end["section"])
            move(end["arrival"], end["section"])
    return plan


def regional_plans(design, frames):
    """One local design per package with a shared passage destination lookup."""
    plan = local_plan(design, frames)
    parent = owners(plan)
    sections = {row["id"]: row for row in plan["sections"]}
    for mid, (left, bottom, cells) in frames.items():
        info = dict(id=mid, name=mid.removesuffix("_insides").title() + " Underground",
                    alias="LFI" if mid == "landfall_insides" else mid.upper(), cells=cells)
        package = dict(plan, map=info, sections=[row for key, row in sections.items() if parent[key] == mid],
                       _owners=parent, _sections=sections, _atlasOrigin=[left, bottom])
        yield package


def partition(source, output):
    """Split a finished atlas into staged packages. Reuse all authored meshes and grid codes.

    This step runs after resource amendments. It never writes into the source.
    The server checkout must be on the Python path for its served-grid codec.
    """
    from array import array
    from dataclasses import replace
    from hashlib import sha256
    from pathlib import Path
    import numpy as np
    from PIL import Image
    from eloria import served_grid

    content = Path(__file__).parent / "content"
    plan = json.loads((content / "underground.json").read_bytes())
    frame_bytes = (content / "underground-frames.json").read_bytes()
    frames = json.loads(frame_bytes)
    owner = owners(plan)
    atlas = json.loads((source / "world.json").read_bytes())
    cells = plan["map"]["cells"]
    if atlas["serverCells"] != [cells, cells] or "regionalSections" in atlas["provenance"]:
        raise ValueError("Expected an unpartitioned underground package")
    if {row["id"] for row in atlas["sections"]} != set(owner):
        raise ValueError("The atlas does not contain the planned sections")
    scene = (source / "world.glb").read_bytes()
    header = (source / "collision.bin").read_bytes()
    half = np.frombuffer(header[16:], np.uint8).reshape(cells * 2, cells * 2)
    grid = served_grid.decode_file((source / "served-grid.escg.gz").read_bytes())
    served = np.asarray(grid.codes).reshape(cells, cells)
    pixels = np.asarray(Image.open(source / "minimap.webp"))
    fields = ("spawnPoints", "chambers", "harvestables", "portals", "interactives")
    counts = [0, 0, 0]
    for package in regional_plans(plan, frames):
        mid = package["map"]["id"]
        name = package["map"]["name"]
        keys = [row["id"] for row in package["sections"]]
        left, bottom, size = frames[mid]
        shift = (-left, 0, size + bottom - cells)
        folder = output / mid / "client"
        folder.mkdir(parents=True, exist_ok=True)

        def position(point):
            return [round(float(v) + d, 8) for v, d in zip(point, shift if len(point) == 3 else shift[::2])]

        def tile(key, point):
            x, y, _ = frames[key]
            return [point[0] - x, point[1] - y]

        def selected(node):
            return any("_" + key + "_" in node for key in keys)

        def crop(data, scale):
            # Section bounds use north-up X/Z. Both grids and the raw mask
            # count rows from the south. Blank out every unrelated section.
            mask = np.zeros((cells * scale, cells * scale), bool)
            for section in sections:
                lo, hi = section["bounds"]["min"], section["bounds"]["max"]
                mask[int(lo[1]*scale):int(hi[1]*scale)+1, int(lo[0]*scale):int(hi[0]*scale)+1] = True
            masked = np.where(mask[::-1, :, None] if data.ndim == 3 else mask[::-1], data, 0)
            part = masked[bottom*scale:(bottom+size)*scale, left*scale:(left+size)*scale]
            result = np.zeros((size*scale, size*scale) + data.shape[2:], data.dtype)
            result[:part.shape[0], :part.shape[1]] = part
            counts[scale-1] += np.count_nonzero(result)
            return result

        doc = deepcopy(atlas)
        glb, bounds, images = shell(scene, keys, name, shift)
        (folder / "world.glb").write_bytes(glb)
        doc["asset"].update(id=mid, name=name, bounds=bounds, parentRegion=mid.removesuffix("_insides"),
                            serverCells=size)
        for field in ("externalResources", "externalImagePolicies"):
            doc[field] = {k: v for k, v in doc[field].items() if k in images}
        doc["sections"] = sections = [r for r in doc["sections"] if r["id"] in keys]
        doc["serverCells"] = [size, size]
        doc["coordinateTransform"].update(serverOrigin=[0, size], serverCells=[size, size])
        for field in fields:
            doc[field] = [r for r in doc[field] if r.get("section", r["id"].split("-")[0]) in keys]
            for row in doc[field]:
                row["position"] = position(row["position"])
                if "serverTile" in row:
                    row["serverTile"] = tile(mid, row["serverTile"])
                if "destinationSection" in row:
                    target = owner[row["destinationSection"]]
                    row["destinationMap"] = target
                    row["destinationTile"] = tile(target, row["destinationTile"])
        doc["spawnPoints"][0]["default"] = True
        doc["navigation"]["defaultSpawn"] = keys[0]
        lights = doc["lighting"]
        lights["markers"] = [r for r in lights["markers"] if r["id"].split("-")[0] in keys]
        for row in lights["markers"]:
            row["position"] = position(row["position"])
        cut = doc["cutaway"]
        cut["hideNodes"] = list(filter(selected, cut["hideNodes"]))
        cut["walls"] = [r for r in cut["walls"] if r["section"] in keys]
        for row in cut["walls"]:
            if "centre" in row:
                row["centre"] = position(row["centre"])

        collision = doc["collision"]
        collision["nodeNames"] = list(filter(selected, collision["nodeNames"]))
        binary = header[:8] + struct.pack("<II", 2*size, 2*size) + crop(half, 2).tobytes()
        (folder / "collision.bin").write_bytes(binary)
        collision.update(width=2*size, height=2*size, originMetres=[0, size], sha256=sha256(binary).hexdigest())
        packed = served_grid.encode_file(replace(grid, width=size, height=size,
                                                 codes=array("H", crop(served, 1).tobytes())))
        (folder / "served-grid.escg.gz").write_bytes(packed)
        collision["servedGrid"].update(width=size, height=size, sha256=sha256(packed).hexdigest())
        Image.fromarray(crop(pixels, 3)).save(folder / "minimap.webp", lossless=True)
        doc["minimap"].update(worldMax=[size, size], imageSize=[3*size, 3*size])
        for row in sections:
            row["bounds"] = {key: position(point) for key, point in row["bounds"].items()}
        doc["provenance"].update(regionalSections=keys, atlasOrigin=[left, bottom],
                                 regionalFramesSha256=sha256(frame_bytes).hexdigest())
        (folder / "world.json").write_bytes((json.dumps(doc, indent=2) + "\n").encode())
    if counts != [np.count_nonzero(data) for data in (served, half, pixels)]:
        raise ValueError("Regional frames lost or duplicated occupied cells")


if __name__ == "__main__":
    import argparse
    from pathlib import Path
    import sys

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--server", type=Path, required=True)
    parser.add_argument("--source", type=Path, required=True, help="Unpartitioned client package")
    parser.add_argument("--out", type=Path, required=True, help="New staging directory")
    args = parser.parse_args()
    if args.out.exists():
        parser.error("Use a new staging directory")
    sys.path.insert(0, str(args.server))
    partition(args.source, args.out)
