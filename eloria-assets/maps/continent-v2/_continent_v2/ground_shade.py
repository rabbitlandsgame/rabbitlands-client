"""Bake soft contact shade under the scenery retained by publish_client.

Use the library's actual transformed vertices above the resolved terrain.
The result is one scalar field per island, shared by all of its chunks. It
carries no sun direction, hour, collision information or baked colours.
"""
import hashlib
import zlib

import numpy as np
from scipy.ndimage import gaussian_filter


# Half-metre texels resolve a lantern's foot even from the gameplay camera.
SAMPLES_PER_METRE = 2
FILENAME = "ground-shade.bin"


def surface_normals(points, facets, lattice, origin, cell):
    """Shade the visible terrain skins from the same field as the walk mesh.

    Read from the whole island at each corner. This works across chunk edges,
    even on a ground patch clipped between lattice vertices. Blend back to
    the facet at sharp creases so a level ledge keeps its edge above a drop.
    """
    x, z = ((points[:, [0, 2]] - origin) / cell).T
    i = np.clip(np.floor(x).astype(int), 0, lattice.shape[1] - 2)
    j = np.clip(np.floor(z).astype(int), 0, lattice.shape[0] - 2)
    u = np.clip(x - i, 0.0, 1.0)[:, None]
    v = np.clip(z - j, 0.0, 1.0)[:, None]
    ground = ((1 - v) * ((1 - u) * lattice[j, i] + u * lattice[j, i + 1])
              + v * ((1 - u) * lattice[j + 1, i] + u * lattice[j + 1, i + 1]))
    ground /= np.maximum(np.linalg.norm(ground, axis=1, keepdims=True), 1e-9)
    agreement = np.sum(ground * facets, axis=1, keepdims=True)
    t = np.clip((agreement - 0.30) / 0.42, 0.0, 1.0)
    mean = facets + t * t * (3 - 2 * t) * (ground - facets)
    return mean / np.maximum(np.linalg.norm(mean, axis=1, keepdims=True), 1e-9)


def _stamp(field, points, ground, origin, cell):
    """The highest occlusion near the ground at each point, independent of tessellation density."""
    u = (points[:, 0] - origin[0]) / cell
    v = (points[:, 2] - origin[1]) / cell
    inside = (u >= 0) & (v >= 0) & (u < ground.shape[1] - 1) & (v < ground.shape[0] - 1)
    u, v = u[inside], v[inside]
    i, j = u.astype(int), v.astype(int)
    a, b = u - i, v - j
    floor = ((ground[j, i] * (1 - a) + ground[j, i + 1] * a) * (1 - b)
             + (ground[j + 1, i] * (1 - a) + ground[j + 1, i + 1] * a) * b)
    # The foot, the low skirt of a shrub, then a broad canopy. Leave flush
    # inlays, the bed underneath a high bridge and buried geometry alone.
    height = points[inside, 1] - floor
    shade = np.interp(height, [-0.3, 0.04, 0.18, 0.75, 2.5, 6.0, 12.0],
                      [0, 0, 1, 1, 0.52, 0.22, 0])
    density = cell * SAMPLES_PER_METRE
    np.maximum.at(field, ((v * density).astype(int), (u * density).astype(int)), shade)


def _soften(field):
    """A close contact at the base with a weaker, wider falloff beyond it."""
    tight = gaussian_filter(field, sigma=0.34 * SAMPLES_PER_METRE, mode="constant")
    spread = gaussian_filter(field, sigma=1.25 * SAMPLES_PER_METRE, mode="constant")
    return np.rint(255 * (0.68 * tight + 0.32 * spread)).astype(np.uint8)


def write(out, territory, document, body, matrices, roots):
    """Write the zlib-compressed R8 field and return its sampling frame in continent metres."""
    reader = territory.modules.S.GR
    terrain = territory.doc["terrain"]
    origin = np.asarray(terrain["origin"], dtype=float)
    cell = float(terrain["cellMetres"])
    ground = territory.height
    extent = (np.asarray(ground.shape[::-1]) - 1) * cell
    field = np.zeros(tuple(np.rint(extent[::-1] * SAMPLES_PER_METRE).astype(int)), np.float32)
    vertices = {}

    def visit(index):
        node = document["nodes"][index]
        if node.get("name", "").startswith(("Walk_", "Terrain_")):
            return
        if "mesh" in node:
            transform = matrices[index]
            for primitive in document["meshes"][node["mesh"]]["primitives"]:
                attr = primitive["attributes"]["POSITION"]
                if attr not in vertices:
                    vertices[attr] = reader.accessor(document, body, attr).astype(float)
                points = vertices[attr] @ transform[:3, :3].T + transform[:3, 3]
                if len(points) and np.ptp(points[:, 1]) >= 0.14:
                    _stamp(field, points, ground, origin, cell)
        for child in node.get("children", []):
            visit(child)

    for root in roots:
        visit(root)
    return _save(out / FILENAME, _soften(field), origin + territory.translation[[0, 2]], extent)


def _inland_depth(depth, origin, cell, heights, faces):
    """Measure to the uppermost water face where a river meets a lake.

    The publisher already knows the exact ribbon mitres, levels, islands'
    clipping windows and ellipse edges. Sample those same triangles in the
    existing sea field so a sloping brook can change colour along its run.
    """
    for face in faces:
        if np.max(face[:, 1]) <= 0:
            continue
        points = (face[:, [0, 2]] - origin) / cell
        x0, z0 = np.maximum(np.floor(points.min(axis=0)).astype(int), 0)
        x1, z1 = np.minimum(np.ceil(points.max(axis=0)).astype(int) + 1, depth.shape[::-1])
        if x1 <= x0 or z1 <= z0:
            continue
        a, b, c = points
        bx, bz = b - a
        cx, cz = c - a
        area = bx * cz - bz * cx
        if abs(area) < 1e-9:
            continue
        z, x = np.ogrid[z0:z1, x0:x1]
        u = ((x - a[0]) * cz - (z - a[1]) * cx) / area
        v = ((z - a[1]) * bx - (x - a[0]) * bz) / area
        inside = (u >= -1e-8) & (v >= -1e-8) & (u + v <= 1.0 + 1e-8)
        level = face[0, 1] * (1 - u - v) + face[1, 1] * u + face[2, 1] * v
        view = depth[z0:z1, x0:x1]
        np.maximum(view, level - heights[z0:z1, x0:x1], out=view, where=inside)


def sea_bed(out, territory, inland_faces=()):
    """Land to deep water in 5 cm steps. The sampling frame runs to the *outside*
    of the vertex-centred texels, half a terrain cell beyond the terrain limits.
    """
    cell = float(territory.doc["terrain"]["cellMetres"])
    origin = np.asarray(territory.doc["terrain"]["origin"]) + territory.translation[[0, 2]]
    # The navigation channels and docks have square-cut floors. Keep the
    # shoreline accurate, but read the colour of deeper water over a swell.
    depth = np.clip(-territory.height, 0.0, 12.75)
    swell = gaussian_filter(depth, sigma=10.0 / cell, mode="nearest")
    t = np.clip((depth - 0.5) / 2.5, 0.0, 1.0)
    depth = depth + t * t * (3.0 - 2.0 * t) * (swell - depth)
    # Only the sea needs broad filtering. Preserve the narrow beds of rivers.
    _inland_depth(depth, origin, cell, territory.height + territory.translation[1], inland_faces)
    bed = np.rint(20.0 * np.minimum(depth, 12.75)).astype(np.uint8)
    # The two-metre sea cut stair-steps across a diagonal beach. A
    # continuous wet-sand band, independent of depth (and of the height
    # of a cliff behind it), lets the wash follow the broader shoreline.
    coast = gaussian_filter((territory.height < 0.0).astype(float), sigma=2.45 / cell, mode="nearest")
    pair = np.stack([bed, np.rint(255 * coast).astype(np.uint8)], axis=-1)
    return _save(out / "sea-bed.bin", pair, origin - cell * 0.5, np.asarray(bed.shape[::-1]) * cell)


def _save(path, samples, origin, extent):
    data = zlib.compress(samples.tobytes())
    path.write_bytes(data)
    return {"sha256": hashlib.sha256(data).hexdigest(), "size": list(samples.shape[:2][::-1]),
            **({"channels": samples.shape[2]} if samples.ndim == 3 else {}),
            "origin": origin.tolist(), "extent": extent.tolist()}
