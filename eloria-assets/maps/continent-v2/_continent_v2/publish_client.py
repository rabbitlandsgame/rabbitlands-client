"""publish_client.py: publish a continent-v2 territory for the GAME CLIENT as a chunk-streamed package.

  python -B eloria-assets/maps/continent-v2/_continent_v2/publish_client.py --region <catalog-id> \
         --snapshot <bake>/continent-authoring.json --out eloria-assets/maps/continent-v2/<region>/client \
         --shared eloria-assets/maps/continent-v2/_continent_v2/shared-assets \
         [--collision <export work dir>/<region>.collision.json] \
         [--work <scratch dir>] [--chunks 05_11,06_11] [--budget-mib 256] [--master] [--checkout <worktree>]

  python -B eloria-assets/maps/continent-v2/_continent_v2/publish_client.py --environment [--check] \
         --region <catalog-id> --out eloria-assets/maps/continent-v2/<region>/client [--checkout <worktree>]

--environment publishes the stub's environment block (sky, sun, ambient, fog, saturation and their variants) alone:
the territory manifest and every chunk manifest take <region>/world.json's `environment`, and nothing else in the
package is read or written. The block is copied from the stub verbatim by a full publish too, and no digest covers
it (chunks_digest hashes the chunk GLBs, the server pins the walk grids), so a sky change needs no re-bake, no new
chunks and no new map picture. A package not written by this tool is refused. --check writes nothing and exits 1
when any manifest's block differs from the stub's (tests/test_publish_client_environment.py checks every territory).

--region names an active catalog territory. The bake comes from the region bake
(src/dev/map_authoring_region/region_bake_cli.gd, or the editor-pass check of that territory) of the committed scene;
re-bake after every scene commit. The bootstrap owns <region>/world.json (the editor stub) and
_continent_v2/README.md, so this package lives in <region>/client/ and its images in _continent_v2/shared-assets
(never nymara-regions/_continent/shared-assets: the twelve-territory export prunes that pool). A territory's sea is
cut to its ownership polygon: a rectangle's cell by cell as before, any other polygon by clipping each cell's square
to it and triangulating the piece (shapely's constrained Delaunay).

What it writes (the shape build_continent.export_geometry gives the twelve-territory regions, so the client's loader,
streamer and look pass treat each isle exactly as they treat Amberwood):
  <out>/world.json                      continent-chunks-v1 territory manifest, streamingChunks, coordinateTransform
  <out>/chunks/<cx>_<cz>/world.json     one manifest per 96 m cell (territory-local lattice through -1023 m)
  <out>/chunks/<cx>_<cz>/world.glb      self-contained chunk GLB; images go to <shared> by sha256 (externalResources)
  <out>/world.glb (+ world.part<n>.<sha>.bin)   only with --master (digest only for the client; split at 90 MiB)
  <out>/publication.json                inputs, digests, sizes, timings
The territory manifest's harvestables, harvestGroupings and harvestablesSchema are every harvest marker's presentation
(variant, yaw, footprint, grouping, promoted-scenery binding) and the groupings the maps mark: harvest_presentation.py
holds the marker and package schema and its checks; chunk manifests carry none of the three.
The package's map picture (<out>/minimap.webp and the territory manifest's minimap block) is render_minimap.py's,
drawn from the chunks this tool writes: a republish keeps the block only while the chunks are the ones it was drawn
from (chunks_digest), and otherwise drops it, so build_continent_map.py refuses the served territory until the
picture is drawn again.
The served walk grid is export_collision.py's: one run over the island group writes <out>/collision.bin and
<out>/served-grid.escg.gz and a sidecar, and --collision stamps that sidecar as the territory manifest's `collision`
block (the binaries, gridAlignment tile-centres-v1, the height encoding and `servedGrid`, which the server's sync
vendors). The sidecar is refused unless it was exported from this very snapshot, for this region, by a whole-group
run, and its two binaries are the ones in <out>. Chunk manifests keep only the block's frame, format and rule
(CHUNK_COLLISION_KEYS), never its binaries, statistics, seam collar or provenance: a chunk folder holds no
collision.bin, package_client.py refuses a world.json that names a file the commit lacks, and a neighbour-only
re-export rewrites the territory manifest alone. Without --collision the package stays a client preview (a placeholder block), and a package folder
that already holds exported binaries is refused, so a republish cannot silently drop its served grid.
Reused, unchanged, from eloria-assets/maps/nymara-regions/_continent (checked against f61b437be):
  authoring.load_snapshot (production=False, _validate_gameplay bypassed: v2 has no portals yet),
  authoring.build_retained_library (12,665 kit placements under their saved matrices),
  terrain_export.authored_overlays (AuthoredGround_<region>Base, AuthoredGround_<region>_<id>, Walk_<region>_<road>),
  terrain_export._mesh_faces, bridge_export._authored_bridge_geometry (Walk_AuthoredBridge_*), scene_io.Exporter.
New here: the one-territory facade, Terrain_<region>_<cx>_<cz> (walk collision for the client), Water_<region>_<cx>_<cz>
(sea quad, lake ellipses, river ribbons, material water_sea), the chunking and the manifests, the territory
manifest's lighting.markers: one point light per placement of a kit model that declares a light (the client binds them
as OmniLight3D, light_marker_binder.gd), and the flat kit inlays and kit decks (WALK_KIT_STEMS: the garden town's
paving, the plaza rosette, the pier trestles' and causeway arches' spans) published as Walk_<region>_<stem> surfaces, so the client stands actors on them, OccluderFade keeps
them solid under the player, the look leaves their colours alone (an opaque deck without vertex colour) and its grass
does not grow through them (game-look review D7: tufts on 19 % of the garden walks' pixels, and three paving pieces
able to fade to glass under the player).

Provenance: the manifests name this tool by its path in the repository, and publication.json records the bake by its
SHA-256 and the committed scene's, not by the scratch path it was read from: re-bake the committed scene with
region_bake_cli.gd and run this again to reproduce the package. --checkout defaults to the repository
that holds this script."""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import math
import os
import re
import shutil
import sys
import time
from pathlib import Path
from types import SimpleNamespace

import numpy as np

REGION = None
CHUNK = 96.0
# The 96 m territory-local grid keeps its historical anchor as the phase seed.
# Each publication selects a deterministic whole-metre phase that satisfies the
# instance/triangle limits, then extends that grid to cover the served frame.
# Saved geometry and server coordinates are unaffected.
CHUNK_LATTICE = -1023.0
CHUNK_ORIGIN = [CHUNK_LATTICE, CHUNK_LATTICE]
CELL = 2.0
DEFAULT_CHECKOUT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(DEFAULT_CHECKOUT / "eloria-assets" / "tools"))
import publish_finish as PF  # noqa: E402
TOOL = "eloria-assets/maps/continent-v2/_continent_v2/publish_client.py"
# Flat kit inlays and kit decks published as walk surfaces (see the module notes): their mesh nodes become
# Walk_<region>_<suffix>. The pier trestles' and causeway arches' decks are kit solids, which carry no client
# collision, so the look's grass rays went through them to the ground beneath and grew tufts through the planks (the
# B23 pier's far end, 16-22 % of its pixels, review D7).
WALK_KIT_STEMS = ("kit-sw-garden-paving-", "kit-sw-plaza-rosette", "kit-sw-trestle-pier-span",
                  "kit-sw-causeway-arch-span")
# The editor-pass check that bakes each territory's committed scene (publication.json's recipe).
SHIPPING_BUDGET = 268435456           # ContinentChunkStream.DEFAULT_RESIDENT_BYTES / every published region
# export_collision.py's outputs and sidecar schema (tests/test_publish_client.py keeps them equal).
COLLISION_BIN = "collision.bin"
SERVED_GRID = "served-grid.escg.gz"
SIDECAR_SCHEMA = "eloria-continent-v2-collision-v1"
PREVIEW_COLLISION = {"nodeNames": [], "cellMetres": 0.5, "authoredSurfaceExport": True,
                     "note": "client preview: no served EWCG grid yet (server stage); kit solids carry no client "
                             "collision, as the wrappers that name them are not meshes"}
SERVED_COLLISION_NOTE = ("kit solids carry no client collision (the wrappers that name them are not meshes); the "
                         "served grid blocks them")
# What a chunk manifest keeps of the territory's collision block: the frame, the format and the rule, never the
# files, their digests, the export's statistics, its seam collar or its provenance. Those live in the territory
# manifest only, so a re-export that changes only a neighbour (the collar, groupExport) rewrites one manifest, not
# every chunk's.
CHUNK_COLLISION_KEYS = ("nodeNames", "nodesAreProxies", "format", "formatVersion", "version", "width", "height",
                        "cellMetres", "serverCells", "serverStorageVersion", "serverTileMin", "originMetres",
                        "gridAlignment", "authoredSurfaceExport", "maxTerrainGrade", "maximumWadingDepth",
                        "actorVolume", "note")


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


# The package's map picture (render_minimap.py), and what it is drawn from.
MINIMAP = "minimap.webp"


def chunks_digest(out, chunks):
    """One SHA-256 over every chunk GLB a territory manifest lists, in its streamingChunks order (each chunk's id,
    then its GLB's own SHA-256): the geometry a map picture of the package was drawn from. render_minimap.py records
    it in the manifest's minimap block, and a republish keeps that block only while it still holds."""
    digest = hashlib.sha256()
    for chunk in chunks:
        manifest = Path(out) / chunk["manifest"]
        data = json.loads(manifest.read_text(encoding="utf-8"))
        glb = manifest.parent / data["asset"]["glb"]
        digest.update(f"{chunk['id']} {sha(glb)}\n".encode("utf-8"))
        if "roadGround" in data:
            # Metadata does not hash this world manifest, avoiding a digest
            # cycle. Packages without fields keep their exact legacy digest.
            asset_root = next((p for p in Path(out).resolve().parents if p.name == "eloria-assets"), None)
            if asset_root is None:
                raise ValueError("Road cartography source is outside eloria-assets")
            tools = str(asset_root.parent / "eloria-assets/tools")
            if tools not in sys.path:
                sys.path.insert(0, tools)
            from road_ground_cartography import dependencies
            for path, expected in sorted(dependencies(asset_root.parent, manifest, data["roadGround"]).items()):
                digest.update(f"roadGround {chunk['id']} {path.relative_to(asset_root).as_posix()} {expected}\n".encode("utf-8"))
    return digest.hexdigest()


def kept_minimap(out, chunks):
    """The map picture block of the package's current territory manifest, when a republish may keep it: the picture
    (render_minimap.py) stays only while it shows these very chunks and is the image it records. Otherwise None, and
    build_continent_map.py refuses the served territory until the picture is drawn again."""
    previous = Path(out) / "world.json"
    picture = (json.loads(previous.read_text(encoding="utf-8")).get("minimap") if previous.is_file() else None) or {}
    if not picture:
        return None
    image = Path(out) / MINIMAP
    if ((picture.get("cartographyRender") or {}).get("chunksSha256") == chunks_digest(out, chunks)
            and image.is_file() and sha(image) == picture.get("imageSha256")):
        return picture
    print(f"the map picture was drawn from other chunks: dropped; run render_minimap.py --region {REGION} --apply")
    return None


def json_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


def point_in_polygon(x, z, polygon):
    """The exact union of the territory's ordered ownership components."""
    import ownership
    return ownership.contains(x, z, polygon)


def trim_extensions(exporter):
    """scene_io.Exporter.add copies the whole source document's extensionsUsed/extensionsRequired into every package
    it adds roots from, so one kit model's extension (the landing beacon's KHR_materials_emissive_strength) would be
    declared by, and rewrite, every chunk that holds any kit placement. Each package declares only the extensions
    its own objects use."""
    used = set()

    def walk(item):
        if isinstance(item, dict):
            if isinstance(item.get("extensions"), dict):
                used.update(item["extensions"])
            for value in item.values():
                walk(value)
        elif isinstance(item, list):
            for value in item:
                walk(value)

    for key, value in exporter.doc.items():
        if key not in ("extensionsUsed", "extensionsRequired"):
            walk(value)
    for field in ("extensionsUsed", "extensionsRequired"):
        kept = sorted(set(exporter.doc.get(field, [])) & used)
        if kept:
            exporter.doc[field] = kept
        else:
            exporter.doc.pop(field, None)


def territory_resources(out, names):
    """The territory manifest's externalResources: every image the named cells' chunk manifests list, by URI relative
    to the territory's own GLB directory (<out>), as build_continent.py writes them for the twelve territories.
    ContinentChunkStream.configure reads the VRAM sidecar index of each directory these name before it corrects a
    single cell's image figures (vram_textures.gd read_indexes_for); an empty map left every v2 image at its RGBA8
    figure even where a sidecar uploads it at a quarter of that. The client never verifies these files for a
    streamed territory (world_loader.gd returns before verify_external_resources)."""
    resources = {}
    for name in names:
        chunk_dir = Path(out) / "chunks" / name
        chunk = json.loads((chunk_dir / "world.json").read_text(encoding="utf-8"))
        glb_dir = (chunk_dir / chunk.get("asset", {}).get("glb", "world.glb")).parent
        inputs = [(glb_dir, chunk.get("externalResources") or {})]
        # After blending, the retained ground draws the road styles.
        # Count their textures too, excluding coverage and coefficient fields.
        if "roadGround" in chunk:
            road = chunk["roadGround"]
            if not isinstance(road, dict) or road.get("metadata") != "roads.json":
                raise ValueError(f"{name}: invalid road metadata reference")
            metadata = (chunk_dir / "roads.json").read_bytes()
            if hashlib.sha256(metadata).hexdigest() != road.get("sha256"):
                raise ValueError(f"{name}: stale road metadata")
            plan = json.loads(metadata)
            if not isinstance(plan, dict) or not isinstance(plan.get("styles"), list):
                raise ValueError(f"{name}: invalid road styles")
            for style in plan["styles"]:
                if not isinstance(style, dict) or not isinstance(style.get("externalResources"), dict):
                    raise ValueError(f"{name}: invalid road material")
                inputs.append((chunk_dir, style["externalResources"]))
        for directory, images in inputs:
            for uri, digest in images.items():
                rebased = os.path.relpath(os.path.normpath(directory / uri), Path(out)).replace("\\", "/")
                if resources.setdefault(rebased, digest) != digest:
                    raise ValueError(f"{rebased}: chunk {name} names sha {digest}, another chunk {resources[rebased]}")
    return dict(sorted(resources.items()))


# What a v2 cell's geometry counts against the stream budget (geometryResidentBytes), as a multiple of its GLB's
# bytes. The village-mem captures measured the mesh memory a v2 cell really holds at 0.45-0.48 x its GLB, so 5 x
# (about ten times the truth) let 4-6 cells stay resident and left 46 framed holes in the wide and zoomed-out views.
# Owner call 2026-10-03: 1.0 x for continent-v2 (trials: 17 holes, 16-22 cells resident, 6-9 s to settle). The twelve
# legacy territories followed on 2026-10-16 (publish_finish.py LEGACY_RESIDENT_FACTOR, measured the same way).
# tests/test_publish_client_geometry.py.
GEOMETRY_RESIDENT_FACTOR = 1.0


def geometry_resident_bytes(glb_bytes):
    """A v2 cell's geometryResidentBytes: GEOMETRY_RESIDENT_FACTOR x its GLB's bytes, rounded up, at least 1."""
    return max(1, math.ceil(GEOMETRY_RESIDENT_FACTOR * int(glb_bytes)))


def continent_inherited_prototypes(checkout=DEFAULT_CHECKOUT):
    """Every pooled prototype a committed continent-v2 package places (git HEAD), for publish_finish's policy check.

    The check refuses to pool a fresh mesh onto a prototype whose texture policy directory differs, and a fresh
    continent export carries no policy extras, so its implied directory is its own pool: every prototype pooled from
    the Nymara territories differs. A package may reuse the prototypes it already ships (2026-11-09). A territory
    newly placing a kit another territory already ships (border flora carried across a seam, 2026-11-16) gets the
    same prototype with the same images and policy the continent delivers today, so the whole continent's committed
    set counts as inherited. A prototype no territory ships, or an explicit incoming policy, is still checked.
    """
    found = set()
    for package in sorted((Path(checkout) / "eloria-assets/maps/continent-v2").glob("*/client")):
        found |= PF.published_prototypes(package)
    return frozenset(found)


def chunk_key(local_x, local_z):
    cx = np.floor((np.asarray(local_x) - CHUNK_ORIGIN[0]) / CHUNK).astype(int)
    cz = np.floor((np.asarray(local_z) - CHUNK_ORIGIN[1]) / CHUNK).astype(int)
    return cx, cz


def chunk_name(cx, cz):
    return f"{int(cx):02d}_{int(cz):02d}"


# River ribbons (river_ribbon_faces): the longest mitre, in half-widths (a 120 degree turn).
RIVER_MITRE_LIMIT = 2.0


def _river_edge_unlooped(edge, along, reach):
    """One side of a ribbon with its swallowtails cut off. Where a bend is tighter than the ribbon's half-width, the
    inner edge's mitred points run past the bend's inner corner and back: the stations in that loop take the point
    where the edge crosses itself (the corner of the true offset), so their quads close into triangles round it.
    Only later segments within `reach` metres of path are searched, and the farthest crossing wins."""
    e = edge.copy()
    n = len(e)
    j = 0
    while j < n - 2:
        a, b = e[j], e[j + 1]
        stop = min(int(np.searchsorted(along, along[j + 1] + reach, side="right")), n - 1)
        ks = np.arange(j + 2, stop)
        if len(ks):
            c, d = e[ks], e[ks + 1]
            r, s, q = b - a, d - c, c - a
            denom = r[0] * s[:, 1] - r[1] * s[:, 0]
            safe = np.where(np.abs(denom) > 1e-12, denom, 1.0)
            t = (q[:, 0] * s[:, 1] - q[:, 1] * s[:, 0]) / safe
            u = (q[:, 0] * r[1] - q[:, 1] * r[0]) / safe
            # A crossing inside segment j; the later segment may only touch it (a corner's own mitre point is the
            # inner corner exactly, where the edges before and after it meet).
            hit = np.flatnonzero((np.abs(denom) > 1e-12) & (t > 1e-9) & (t < 1 - 1e-9)
                                 & (u > -1e-9) & (u < 1 + 1e-9))
            if len(hit):
                k = int(ks[hit[-1]])
                e[j + 1:k + 1] = a + r * t[hit[-1]]
                j = k
                continue
        j += 1
    return e


def _river_sections_uncrossed(centre, edge, along, reach):
    """One side's half-sections (centre -> edge) kept from crossing an earlier one within `reach` metres of path.
    Where a sharp bend also widens or narrows, the edge folds back without crossing itself (so _river_edge_unlooped
    finds no corner): a half-section that crosses an earlier one, and every half-section between them, then ends
    at that earlier one's edge point, so their quads close into a fan of triangles round it. Meeting at the edge
    points (a swallowtail's inner corner) is no crossing. The quads between consecutive sections then tile the
    ribbon without overlapping; what the fan leaves out is the fold's own sliver."""
    e = edge.copy()
    for j in range(1, len(e)):
        ms = np.arange(int(np.searchsorted(along, along[j] - reach, side="left")), j)
        if not len(ms):
            continue
        a, r = centre[j], e[j] - centre[j]
        c, s = centre[ms], e[ms] - centre[ms]
        q = c - a
        denom = r[0] * s[:, 1] - r[1] * s[:, 0]
        safe = np.where(np.abs(denom) > 1e-12, denom, 1.0)
        t = (q[:, 0] * s[:, 1] - q[:, 1] * s[:, 0]) / safe       # along this half-section
        u = (q[:, 0] * r[1] - q[:, 1] * r[0]) / safe             # along the earlier one
        hit = np.flatnonzero((np.abs(denom) > 1e-12) & (t > 1e-9) & (t < 1 - 1e-9) & (u > 1e-9) & (u < 1 - 1e-9))
        if len(hit):
            m = int(ms[hit[0]])
            e[m + 1:j + 1] = e[m]
    return e


def river_ribbon_faces(points, widths):
    """A river path's water ribbon: (m, 3, 3) triangles (the points' own frame), one shared section per saved point.

    The ribbon used to be one quad per segment, each squared to its own segment, so at every bend the quads
    overlapped on the inside and left a wedge open on the outside. Under the soft-edged water (look polish round 4,
    2026-11-16) the overlaps blended twice and drew stripes and pale chips across Twinbrook's brook, and the wedges
    showed the dry bed as spikes across the stream. Every point now carries ONE section, which both quads that meet
    there use: square to the bisector of its two segments (an end point's: its own segment's), each half
    1 / cos(half the turn) long (at most RIVER_MITRE_LIMIT half-widths), so both edges are the centreline's mitred
    offsets and a straight stretch keeps its old square sections. Where a bend is tighter than the half-width, the
    inner edge's loop is cut at the inner corner (_river_edge_unlooped), and where a sharp bend also changes width,
    the half-sections that would still cross an earlier one end at its edge point (_river_sections_uncrossed). So
    the faces neither overlap nor fold, and the only ribbon they leave out is such a fold's sliver.
    A point closer than 1 mm in plan to the one kept before it is dropped (a section needs a direction). The faces
    keep the old order and winding ([l0, r0, l1], [r0, r1, l1]); put_water turns each upward and files it by its
    centroid."""
    pts = np.asarray(points, float).reshape(-1, 3)
    half = np.asarray(widths, float).reshape(-1) / 2.0
    keep = [0] if len(pts) else []
    for i in range(1, len(pts)):
        if math.hypot(pts[i, 0] - pts[keep[-1], 0], pts[i, 2] - pts[keep[-1], 2]) > 1e-3:
            keep.append(i)
    pts, half = pts[keep], half[keep]
    count = len(pts)
    if count < 2:
        return np.zeros((0, 3, 3))
    xz = pts[:, [0, 2]]
    seg = np.diff(xz, axis=0)
    length = np.hypot(seg[:, 0], seg[:, 1])
    normal = np.c_[-seg[:, 1], seg[:, 0]] / length[:, None]      # left of the flow, as the old quads put it
    side = np.empty((count, 2))
    side[0], side[-1] = normal[0], normal[-1]
    middle = normal[:-1] + normal[1:]
    size = np.hypot(middle[:, 0], middle[:, 1])
    side[1:-1] = np.where(size[:, None] > 1e-9, middle / np.maximum(size, 1e-12)[:, None], normal[:-1])
    cos = np.ones(count)
    cos[1:-1] = np.einsum("ij,ij->i", side[1:-1], normal[:-1])
    reach = half / np.maximum(cos, 1.0 / RIVER_MITRE_LIMIT)
    along = np.r_[0.0, np.cumsum(length)]
    search = 4.0 * RIVER_MITRE_LIMIT * float(half.max()) + 1.0
    left = _river_sections_uncrossed(xz, _river_edge_unlooped(xz + side * reach[:, None], along, search),
                                     along, search)
    right = _river_sections_uncrossed(xz, _river_edge_unlooped(xz - side * reach[:, None], along, search),
                                      along, search)
    lift = pts[:, 1]
    left3 = np.c_[left[:, 0], lift, left[:, 1]]
    right3 = np.c_[right[:, 0], lift, right[:, 1]]
    faces = np.empty((2 * (count - 1), 3, 3))
    faces[0::2] = np.stack([left3[:-1], right3[:-1], left3[1:]], axis=1)
    faces[1::2] = np.stack([right3[:-1], right3[1:], left3[1:]], axis=1)
    return faces


def in_closed_window(inside_window, x, z):
    """A point inside the ownership polygon or on its edge (a kit placement's origin, continent metres): d1_check
    keeps origins ON the edge (kit-coastal-rock-3_168 stands at local x = 1019.0), so the test nudges 1 cm each way."""
    return any(bool(inside_window(x + ex, z + ez)) for ex, ez in ((0, 0), (-.01, 0), (.01, 0), (0, -.01), (0, .01)))


class CollisionRefused(ValueError):
    """A collision sidecar this publish will not stamp: stale, partial, for another map, or its binaries differ."""


def collision_block(sidecar_path, snapshot_sha, region, server, out):
    """The territory manifest's collision block and the publication record's collision entry.

    With a sidecar (export_collision.py's <region>.collision.json): its block, refused unless it is this region's,
    from a whole-group run, exported from the snapshot this publish reads (sourceSnapshotSha256), on the bake's
    server frame, tile-centres-v1, and its collision.bin and served-grid.escg.gz are in <out> with the digests it
    records. Without one: the client-preview placeholder, refused if <out> already holds exported binaries."""
    out = Path(out)
    if sidecar_path is None:
        held = [name for name in (COLLISION_BIN, SERVED_GRID) if (out / name).exists()]
        if held:
            raise CollisionRefused(f"{out} holds {', '.join(held)} from export_collision.py: publish with "
                                   "--collision <that run's sidecar>, or the manifest would drop the served grid")
        return copy.deepcopy(PREVIEW_COLLISION), None
    sidecar_path = Path(sidecar_path)
    sidecar = json.loads(sidecar_path.read_text(encoding="utf-8"))
    if sidecar.get("schema") != SIDECAR_SCHEMA:
        raise CollisionRefused(f"{sidecar_path}: schema {sidecar.get('schema')!r}, not {SIDECAR_SCHEMA}")
    if sidecar.get("region") != region:
        raise CollisionRefused(f"{sidecar_path} is {sidecar.get('region')!r}'s, not {region}'s")
    if sidecar.get("partial"):
        raise CollisionRefused(f"{sidecar_path} comes from a --partial export: its seam collars are not the group's")
    block = sidecar.get("collision") or {}
    exported_from = block.get("sourceSnapshotSha256")
    if exported_from != snapshot_sha:
        raise CollisionRefused(f"{sidecar_path} is stale: exported from snapshot {exported_from}, and this publish "
                               f"reads {snapshot_sha}; re-run export_collision.py on this bake")
    cells, origin = list(server["cells"]), [float(v) for v in server["collisionOriginMetres"]]
    if list(block.get("serverCells", [])) != cells or [float(v) for v in block.get("originMetres", [])] != origin:
        raise CollisionRefused(f"{sidecar_path}: frame {block.get('serverCells')} at {block.get('originMetres')}, "
                               f"the bake's {cells} at {origin}")
    if block.get("gridAlignment") != "tile-centres-v1" or block.get("format") != "EWCG-v2":
        raise CollisionRefused(f"{sidecar_path}: {block.get('format')} {block.get('gridAlignment')}, not EWCG-v2 "
                               "tile-centres-v1")
    served = block.get("servedGrid") or {}
    if served.get("format") != "ESCG-v2":
        raise CollisionRefused(f"{sidecar_path}: servedGrid format {served.get('format')!r}, not ESCG-v2")
    for name, expected in ((block.get("binary"), block.get("sha256")), (served.get("binary"), served.get("sha256"))):
        if name not in (COLLISION_BIN, SERVED_GRID):
            raise CollisionRefused(f"{sidecar_path}: unexpected binary {name!r}")
        path = out / name
        if not path.is_file():
            raise CollisionRefused(f"{path} is missing: export_collision.py writes it beside this package")
        found = sha(path)
        if found != expected:
            raise CollisionRefused(f"{path} has sha256 {found}, the sidecar records {expected}: another run's file")
    group = (block.get("groupExport") or {}).get("maps") or {}
    if group.get(region) != {"snapshotSha256": exported_from, "servedGridSha256": served.get("sha256")}:
        raise CollisionRefused(f"{sidecar_path}: its groupExport does not record this map's own snapshot and served "
                               "grid; re-run export_collision.py over the whole group")
    stamped = {"nodeNames": [], **copy.deepcopy(block), "note": SERVED_COLLISION_NOTE}
    record = {"sidecarSha256": sha(sidecar_path), "collisionSha256": block["sha256"],
              "servedGridSha256": served["sha256"], "walkableCells": block.get("walkableCells"),
              "openTiles": served.get("openTiles"), "sourceSnapshotSha256": exported_from}
    return stamped, record


def chunk_collision(block):
    """A chunk manifest's collision block: the territory's frame and format (CHUNK_COLLISION_KEYS, an allow-list)
    without its binaries (a chunk folder holds no collision.bin, and package_client.py refuses a world.json naming a
    file the commit lacks) and without what changes when only a neighbour is re-exported."""
    return {key: value for key, value in block.items() if key in CHUNK_COLLISION_KEYS}


def known_limitations(region, collision_record):
    window = "outside the ownership polygons nothing is exported (the neighbouring territory publishes it)"
    if collision_record is None:
        return ["no server map: collision.bin, served heights, contracts and the map digest wait for the server "
                "stage", window]
    return [SERVED_COLLISION_NOTE, "no map digest: the master world.glb is not committed, so the server's client "
            "content manifest names no packageSha256 for this map", window]


def harvest_package(doc, placements, top_of):
    """The territory manifest's harvestables and harvestGroupings (harvest_presentation.py, whose docstring is the
    marker and package schema) from the bake's harvest markers. `placements` are the territory's published kit
    placements ({"node", "authoringId", "position", "chunk", "groupedNodes"}); `top_of(groupedNodes)` measures the
    highest point of one, asked only for a placement a node binds. Raises ValueError for a marker it refuses."""
    import harvest_presentation as HP
    records = doc.get("gameplay", {}).get("harvestables", [])
    origin = doc["server"]["origin"]
    bound = set()
    for record in records:
        reference = HP.marker_hints(record).get("bindPlacement")
        if reference is not None:
            bound.add(HP.resolve_placement(reference, placements)["node"])
    measured = [dict(p, top=float(top_of(p["groupedNodes"]))) if p["node"] in bound else p for p in placements]
    return HP.package_entries(records, measured, origin)


HARVEST_SCHEMA = "eloria-harvest-presentation-v1"     # harvest_presentation.SCHEMA (the tests keep them equal)


def environment_restamp(out, region, checkout=DEFAULT_CHECKOUT, write=True):
    """The environment publish (--environment): the stub's `environment` into the territory manifest at <out> and
    into every chunk manifest it lists, exactly as a full publish copies it (manifest and chunk_manifest). Returns
    the manifests whose block differed (and, with `write`, now matches). A package this tool did not write, or a chunk
    manifest that is not this territory's, is refused before anything is written."""
    out = Path(out)
    stub = json.loads((Path(checkout) / "eloria-assets/maps/continent-v2" / region / "world.json")
                      .read_text(encoding="utf-8"))
    environment = stub["environment"]
    territory_path = out / "world.json"
    territory = json.loads(territory_path.read_text(encoding="utf-8"))
    if territory.get("asset", {}).get("id") != region or territory.get("provenance", {}).get("tool") != TOOL:
        raise SystemExit(f"refused: {territory_path} is not a {region} package written by {TOOL}")
    documents = [(territory_path, territory)]
    for chunk in territory["streamingChunks"]["chunks"]:
        path = out / chunk["manifest"]
        document = json.loads(path.read_text(encoding="utf-8"))
        if document.get("asset", {}).get("id") != f"{region}__chunk_{chunk['id']}":
            raise SystemExit(f"refused: {path} is not {region}'s cell {chunk['id']}")
        documents.append((path, document))
    changed = [path for path, document in documents if document.get("environment") != environment]
    if write:
        for path, document in documents:
            if path in changed:
                document["environment"] = copy.deepcopy(environment)
                json_write(path, document)
    return changed


def chunk_manifest(manifest, region, name, stats, bounds):
    """One 96 m cell's package manifest: the territory's, without what only the territory carries."""
    c = copy.deepcopy(manifest)
    for key in ("streamingChunks", "landmarks", "interactives", "portals", "spawnPoints", "harvestables",
                "harvestablesSchema", "harvestGroupings", "npcMarkers", "serviceMarkers", "spawns", "lighting"):
        c.pop(key, None)
    c["asset"].update(id=f"{region}__chunk_{name}", glb="world.glb", bounds=bounds)
    c["bounds"] = bounds
    c["performance"] = stats
    c["externalResources"] = stats["externalResources"]
    c["biomeBlend"] = None
    c["objectMaterialOverrides"] = {"schema": "eloria-object-material-overrides-v1", "entries": []}
    c["collision"] = chunk_collision(c.get("collision", {}))
    return c


def composer_modules(checkout):
    """The twelve-territory composer's modules, imported from this checkout and refused from any other."""
    checkout = Path(checkout).resolve()
    continent = str(checkout / "eloria-assets/maps/nymara-regions/_continent")
    if continent not in sys.path:
        sys.path.insert(0, continent)
    sys.dont_write_bytecode = True
    import authoring as A
    import authoring_catalog as C
    import terrain_export as T
    import terrain_triangulation as TT
    import bridge_export as BX
    import scene_io as S
    from world_layout import triangle_sample
    from amberwood import gltf as G, mesh as M
    if Path(A.CLIENT).resolve() != checkout:
        raise SystemExit(f"composer modules resolve to {A.CLIENT}, not {checkout}")
    return SimpleNamespace(A=A, C=C, T=T, TT=TT, BX=BX, S=S, G=G, M=M, triangle_sample=triangle_sample)


def cell_owner_at(owner, origin, px, pz):
    """The owner of the 2 m cell an overlay face lies in: the cell's, as the Terrain_ mesh is cut, not the
    ownership polygon's at the face's centre. Cut by the polygon, a border running at a slant through the
    lattice split every border cell in two: the half beyond the line went to the neighbour, who has no cell
    there and draws nothing, so the base ground had a row of triangular holes along the border, the bare
    terrain showed through them in its own paint, and a road crossing the border lost its bed in each hole
    (pinebrow R41 at landfall, 2026-12-09). `owner` is the (rows, columns) cell grid whose first cell starts at
    `origin` (x, z); points outside it get -1."""
    owner = np.asarray(owner)
    col = np.floor((np.asarray(px, float) - origin[0]) / CELL).astype(int)
    row = np.floor((np.asarray(pz, float) - origin[1]) / CELL).astype(int)
    ok = (col >= 0) & (row >= 0) & (col < owner.shape[1]) & (row < owner.shape[0])
    out = np.full(col.shape, -1, int)
    out[ok] = owner[row[ok], col[ok]]
    return out


class ground_cut_by_cells:
    """While open, the snapshot's ground regions carry no clip polygon, so terrain_export paints each on the
    territory's owned cells whole. A region's clip is its territory's ownership polygon, and the exporter cut the
    patch exactly on that line; the publisher then keeps whole cells (cell_owner_at). Along a border at a slant
    through the lattice that left the part of every owned border cell beyond the line without the patch, and the
    neighbour, who paints the same region up to the line, has no cell there: a row of 2 m teeth in the base
    ground's colour through any patch that crosses the border (the beach where warrenmead meets twinbrook,
    2026-12-10). The cells are the ownership; the polygon adds nothing they do not already decide."""

    def __init__(self, document):
        self.regions = document["groundRegions"]
        self.clips = []

    def __enter__(self):
        self.clips = [(region, region.pop("clipPolygon")) for region in self.regions if "clipPolygon" in region]
        return self

    def __exit__(self, *exc):
        for region, clip in self.clips:
            region["clipPolygon"] = clip
        return False


def overlay_cells(world, centres, road):
    """Match each overlay to the streaming chunk of the ground square below.

    A 96 m chunk boundary may run down the middle of a 2 m terrain square.
    Splitting the two triangles by their centroids then sends one half to
    a different chunk, sometimes one with no terrain or road mask at all.
    Group both halves with the centre used by Terrain_. Road samples in
    the extra border ring belong with an adjacent owned square. This only
    selects a bucket. No authored vertex, UV or centreline moves.
    """
    origin = np.array([world.x0, world.z0])
    owned = world.face_owner(centres[:, 0], centres[:, 2]) >= 0
    selected = world.road_owner(centres[:, 0], centres[:, 2]) >= 0 if road else owned
    indices = np.flatnonzero(selected)
    points = centres[indices][:, [0, 2]]
    cells = origin + (np.floor((points - origin) / CELL) + 0.5) * CELL
    if road:
        # Prefer a shared edge to a corner, with a stable tie break.
        pending = np.flatnonzero(~owned[indices])
        for x, z in ((0, -1), (0, 1), (-1, 0), (1, 0), (-1, -1), (1, -1), (-1, 1), (1, 1)):
            if not len(pending):
                break
            adjacent = cells[pending] + np.array([x, z]) * CELL
            found = world.face_owner(adjacent[:, 0], adjacent[:, 1]) >= 0
            cells[pending[found]] = adjacent[found]
            pending = pending[~found]
        if len(pending):
            raise ValueError("A road border sample has no adjacent terrain cell")
    return indices, cells


def cells_and_neighbours(cell_inside):
    """The territory's cells and the ring of cells around them (eight neighbours). A road's faces are kept that
    one cell past the territory's own: the road field baked from them (road_terrain_blend, which verifies such
    faces on the neighbour's terrain) then still covers the road at the last owned ground. Ending with the
    ground, the field fell to nothing along the border and the paint drew the road's damp rim across the road
    there, a dark line from verge to verge at every crossing (2026-12-09)."""
    cell_inside = np.asarray(cell_inside, bool)
    nz, nx = cell_inside.shape
    near = cell_inside.copy()
    for d_row, d_col in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
        near[max(d_row, 0):nz + min(d_row, 0), max(d_col, 0):nx + min(d_col, 0)] |= \
            cell_inside[max(-d_row, 0):nz + min(-d_row, 0), max(-d_col, 0):nx + min(-d_col, 0)]
    return near


def open_territory(snapshot_path, region, checkout):
    """Steps 1 and 2 of the publish: the snapshot, the stub's ownership polygon and the one-territory facade world
    the composer's exporters take. export_collision.py opens a bake the same way, so the walk surfaces it rasterises
    are the ones this publisher draws."""
    mods = composer_modules(checkout)
    A, C = mods.A, mods.C
    checkout = Path(checkout).resolve()
    timings = {}
    # 1. Snapshot. Registered v2 contracts validate their authored or hash-bound
    # generated arrival while retaining every ordinary gameplay/source check.
    catalog = checkout / "godot-client/world_authoring/continent-v2/territories.json"
    contract = next(c for c in C.authored_contracts(catalog) if c.id == region)
    t = time.time()
    snapshot = A.load_snapshot(snapshot_path, production=False, contract=contract)
    timings["snapshot_s"] = round(time.time() - t, 1)
    doc = snapshot.document
    translation = snapshot.translation
    stub_path = checkout / "eloria-assets/maps/continent-v2" / region / "world.json"
    stub = json.loads(stub_path.read_text(encoding="utf-8"))
    import ownership
    rings = ownership.rings(stub["continentGeography"])
    polygon = rings[0] if len(rings) == 1 else rings
    if list(stub["continentGeography"]["translation"]) != list(map(float, translation)):
        raise SystemExit("stub manifest translation differs from the snapshot")

    def inside_window(cx_, cz_):
        return point_in_polygon(cx_, cz_, polygon)

    # 2. The one-territory facade (the fields tests/test_authoring.py's facade gives authored_overlays).
    terrain = doc["terrain"]
    origin = np.asarray(terrain["origin"], float) + translation[[0, 2]]
    nx, nz = snapshot.terrain_width, snapshot.terrain_height
    gx1 = origin[0] + np.arange(nx) * CELL
    gz1 = origin[1] + np.arange(nz) * CELL
    gx, gz = np.meshgrid(gx1, gz1)
    height = snapshot.effective_heights()
    cell_inside = inside_window(gx + CELL / 2, gz + CELL / 2)
    world = SimpleNamespace(authoring_snapshots={region: snapshot}, ids=[region],
                            owner=np.where(cell_inside, 0, -1), gx=gx, gz=gz, height=height, x=gx1, z=gz1,
                            x0=float(origin[0]), z0=float(origin[1]), x1=float(gx1[-1]), z1=float(gz1[-1]),
                            plan={"seed": 0, "rivers": [], "lakes": [], "sea_level": 0.0})
    world.owner_at = lambda px, pz: np.where(inside_window(px, pz), 0, -1)

    # Overlay faces are cut by whole cells, as the Terrain_ mesh is (cell_owner_at); a road's one cell further
    # (cells_and_neighbours).
    world.face_owner = lambda px, pz: cell_owner_at(world.owner, origin, px, pz)
    near = np.where(cells_and_neighbours(cell_inside), 0, -1)
    near[-1, :] = near[:, -1] = -1
    world.road_owner = lambda px, pz: cell_owner_at(near, origin, px, pz)
    # The per-square diagonals (terrain_triangulation): None keeps the legacy u + v <= 1 split everywhere. The
    # Terrain_ mesh and the authored overlays and roads draped on it read this one mask. It is DRAWN ONLY: the rule
    # flips squares whose legacy ground is closed in every collision cell, and export_collision.py keeps the legacy
    # split, so the served walk grid does not depend on it.
    rule = mods.TT.rule_for(region)
    flip = mods.TT.choose(height, rule, cell=CELL)
    world.terrain_flip = flip
    if flip is None:
        world.height_at = lambda px, pz: mods.triangle_sample(height, px, pz, world.x0, world.z0)
    else:
        world.height_at = lambda px, pz: mods.TT.sample(height, flip, px, pz, world.x0, world.z0, CELL)[0]
    return SimpleNamespace(modules=mods, snapshot=snapshot, doc=doc, translation=translation, stub=stub,
                           polygon=polygon, inside_window=inside_window, world=world, height=height, gx=gx, gz=gz,
                           nx=nx, nz=nz, cell_inside=cell_inside, timings=timings, terrain_flip=flip,
                           triangulation=mods.TT.record(flip, rule))


def bind_certified_texture_aliases(snapshot, checkout, image_paths, addressed_images=None):
    """Bind omitted image paths only to cryptographically certified bytes.

    Godot's imported-resource cache can deduplicate identical kit models across
    sw_isle/gull_skerries/tollholms, recording only the first texture path in a
    bake. The source GLBs retain their own relative paths. Preserve the bake's
    exact image hash requirement when resolving those byte-identical aliases.
    Missing dependencies may also be certified transitively by a complete
    SHA-256 filename recorded inside a hash-pinned source model. Neither
    snapshot bytes nor collision provenance change.
    """
    checkout = Path(checkout).resolve()
    certified = dict(snapshot.source_sha256)
    addressed_images = addressed_images or {}
    images_by_hash = {}
    for path, digest in sorted(certified.items()):
        if Path(path).suffix.lower() in (".png", ".jpg", ".jpeg", ".webp"):
            images_by_hash.setdefault(digest, path)
    aliases = []
    for image_path in sorted(set(Path(p).resolve() for p in image_paths)):
        try:
            key = image_path.relative_to(checkout).as_posix()
        except ValueError as error:
            raise ValueError("external texture alias escapes the client checkout") from error
        if key in snapshot.source_sha256:
            continue
        digest = hashlib.sha256(image_path.read_bytes()).hexdigest()
        address = addressed_images.get(image_path)
        if address is not None:
            if digest != address["sha256"]:
                raise ValueError(f"texture bytes differ from their model's content address: {key}")
            snapshot.source_sha256[key] = digest
            aliases.append({"path": key, **address})
            continue
        canonical = images_by_hash.get(digest)
        if canonical is None:
            # Keep the ordinary strict embedding refusal for an unbound image.
            continue
        if hashlib.sha256((checkout / canonical).read_bytes()).hexdigest() != digest:
            raise ValueError(f"certified texture changed after the bake: {canonical}")
        snapshot.source_sha256[key] = digest
        aliases.append({"path": key, "certifiedPath": canonical, "sha256": digest})
    return aliases


def source_texture_paths(snapshot, authoring, reader):
    paths, addressed = set(), {}
    sources, verified = {}, set()
    for entry in snapshot.document.get("objects", []):
        binding = entry["bakedSource"]
        identity = (binding["path"], binding["sha256"])
        if identity in verified:
            continue
        verified.add(identity)
        source = authoring.baked_asset_path(entry, snapshot)
        sources[source] = binding
    for source, binding in sources.items():
        if hashlib.sha256(source.read_bytes()).hexdigest() != binding["sha256"]:
            raise ValueError(f"source model changed after the bake: {source}")
        document, _ = reader.load(source)
        for image in document.get("images", []):
            uri = image.get("uri")
            if uri is not None:
                if ":" in uri or uri.startswith(("/", "\\")):
                    raise ValueError(f"{source}: external image URI must be relative")
                path = (source.parent / uri).resolve()
                paths.add(path)
                # The complete SHA-256 image filename is itself inside the
                # hash-pinned model JSON. Verify it before accepting bytes that
                # Godot's imported dependency cache omitted.
                if re.fullmatch(r"[0-9a-f]{64}", path.stem):
                    addressed[path] = {"sha256": path.stem,
                                       "sourceModel": binding["path"],
                                       "sourceModelSha256": binding["sha256"]}
    return paths, addressed


def main():
    global REGION
    ap = argparse.ArgumentParser()
    ap.add_argument("--snapshot", type=Path, help="the bake (required unless --environment)")
    ap.add_argument("--out", required=True, type=Path)
    ap.add_argument("--shared", type=Path, help="the shared image pool (required unless --environment)")
    ap.add_argument("--defer-finish", action="store_true", help="build the raw stage of a paired bake")
    ap.add_argument("--environment", action="store_true",
                    help="publish only the stub's environment block into the package at --out")
    ap.add_argument("--check", action="store_true", help="with --environment: write nothing, exit 1 on a difference")
    ap.add_argument("--work", type=Path, default=None)
    ap.add_argument("--chunks", default="", help="comma list cx_cz: export only these cells (a test publish)")
    ap.add_argument("--budget-mib", type=float, default=None, help="streamingChunks.maximumResidentBytes (default 256)")
    ap.add_argument("--master", action="store_true", help="also write the region master (digest only for the client)")
    ap.add_argument("--checkout", type=Path, default=DEFAULT_CHECKOUT)
    ap.add_argument("--region", required=True, help="the active catalog territory to publish")
    ap.add_argument("--collision", type=Path, default=None,
                    help="export_collision.py's <region>.collision.json for this bake (stamps the served grid)")
    a = ap.parse_args()
    REGION = a.region
    if a.defer_finish:
        scratch = DEFAULT_CHECKOUT / ".local"
        if (a.environment or a.chunks or a.master or not a.work or not a.shared
                or any(not p.resolve().is_relative_to(scratch) for p in (a.work, a.out, a.shared))):
            ap.error("--defer-finish requires separate scratch folders for the whole territory")
    if a.environment:
        changed = environment_restamp(a.out, REGION, a.checkout.resolve(), write=not a.check)
        verb = "differ from" if a.check else "now carry"
        print(f"{REGION}: {len(changed)} manifest(s) {verb} the stub's environment")
        raise SystemExit(1 if a.check and changed else 0)
    if a.check:
        ap.error("--check needs --environment")
    if a.snapshot is None or a.shared is None:
        ap.error("--snapshot and --shared are required for a publish")
    t_start = time.time()
    timings = {}
    checkout = a.checkout.resolve()
    work = (a.work or (a.out.parent / (a.out.name + ".work"))).resolve()
    work.mkdir(parents=True, exist_ok=True)
    out = a.out.resolve(); shared = a.shared.resolve()

    # 0. The served walk grid's sidecar, checked before the slow part.
    snapshot_sha = sha(a.snapshot)
    server_block = json.loads(Path(a.snapshot).read_text(encoding="utf-8"))["server"]
    try:
        collision, collision_record = collision_block(a.collision, snapshot_sha, REGION, server_block, out)
    except CollisionRefused as error:
        raise SystemExit(f"refused: {error}") from None

    # 1-2. The snapshot and the one-territory facade (open_territory).
    territory = open_territory(a.snapshot, REGION, checkout)
    mods = territory.modules
    A, T, BX, S, G, M = mods.A, mods.T, mods.BX, mods.S, mods.G, mods.M
    timings.update(territory.timings)
    snapshot, doc, translation = territory.snapshot, territory.doc, territory.translation
    image_paths, addressed_images = source_texture_paths(snapshot, A, S.GR)
    texture_aliases = bind_certified_texture_aliases(snapshot, checkout, image_paths, addressed_images)
    stub, polygon, inside_window, world = territory.stub, territory.polygon, territory.inside_window, territory.world
    height, gx, gz, nx, nz = territory.height, territory.gx, territory.gz, territory.nx, territory.nz
    cell_inside = territory.cell_inside
    frame_origin, frame_cells = doc["server"]["collisionOriginMetres"], doc["server"]["cells"]
    CHUNK_ORIGIN[:] = [CHUNK_LATTICE - CHUNK * max(0, math.ceil((CHUNK_LATTICE - corner) / CHUNK))
                       for corner in (float(frame_origin[0]), float(frame_origin[1]) - float(frame_cells[1]))]

    wanted = {c for c in a.chunks.split(",") if c} or None

    def keep(name):
        return wanted is None or name in wanted

    builder = G.GltfBuilder("Eloria continent v2: " + REGION + " surface (" + TOOL + ")")
    # partition_surface's two shared materials (terrain_export.py partition_surface), by the same names: the loader
    # keys the sea shader on 'water_sea' and the look pass paints Terrain_* as terrain.
    rng = np.random.default_rng(19)
    grain = rng.uniform(.84, 1., (128, 128))
    builder.add_image("continental-ground", T.png(np.repeat((grain[..., None] * 255).astype(np.uint8), 3, axis=2)))
    builder.add_material(G.Material("continental_ground", base_color_texture="continental-ground", roughness=.95))
    xx, zz = np.meshgrid(np.arange(128), np.arange(128))
    ripple = .9 + .06 * np.sin(xx * .34 + np.sin(zz * .15)) + .025 * np.sin(zz * .7)
    builder.add_image("continental-water", T.png(np.clip(ripple[..., None] * np.array([104, 161, 166]), 0, 255)
                                                 .astype(np.uint8)))
    builder.add_material(G.Material("water_sea", base_color_texture="continental-water", roughness=.55,
                                    double_sided=True))
    # Budget the saved instances and actual overlay faces before choosing the
    # lattice phase. Four triangles per terrain cell reserve both land and sea.
    import chunk_budget as CB
    import ground_shade
    A.build_retained_library(snapshot, work / "library")
    ldoc, lbody = S.GR.load(work / "library" / "library.glb")
    library = json.loads((work / "library" / "library.json").read_text(encoding="utf-8"))
    by_name = {ldoc["nodes"][i].get("name"): i for i in ldoc["scenes"][0]["nodes"]}
    budget_points, budget_placements, budget_triangles = [], [], []
    for placement in library["placements"]:
        budget_points.append(np.asarray(placement["position"])[[0, 2]])
        budget_placements.append(1)
        budget_triangles.append(sum(CB.subtree_triangles(ldoc, by_name[n])
                                    for n in placement["groupedNodes"]))
    terrain_centres = np.stack([gx[:-1, :-1]+CELL/2-translation[0],
                               gz[:-1, :-1]+CELL/2-translation[2]], axis=-1)[cell_inside[:-1, :-1]]
    budget_points.extend(terrain_centres)
    budget_placements.extend(np.zeros(len(terrain_centres)))
    budget_triangles.extend(np.full(len(terrain_centres), 4))
    with ground_cut_by_cells(snapshot.document):
        overlays = T.authored_overlays(world, builder)
    for item in overlays:
        mesh = item["mesh"]
        centres = np.asarray(mesh.positions, float)[np.asarray(mesh.indices).reshape(-1, 3)].mean(axis=1)
        _, cells = overlay_cells(world, centres, item["name"].startswith("Walk_"))
        budget_points.extend(cells - translation[[0, 2]])
        budget_placements.extend(np.zeros(len(cells)))
        budget_triangles.extend(np.ones(len(cells)))
    parts, _walk, _records = BX._authored_bridge_geometry(world, builder)
    for _region, _node, mesh, _walks, _identity in parts:
        centre = np.asarray(mesh.positions, float).mean(axis=0)
        if inside_window(centre[0], centre[2]):
            budget_points.append(centre[[0, 2]]-translation[[0, 2]])
            budget_placements.append(0)
            budget_triangles.append(len(mesh.indices)//3)
    CHUNK_ORIGIN[:], chunk_budget_record = CB.choose_origin(
        budget_points, budget_placements, budget_triangles,
        [float(frame_origin[0]), float(frame_origin[1])-float(frame_cells[1])], lattice=CHUNK_LATTICE)
    roots = {}          # chunk -> surface root node indices
    bounds = {}         # chunk -> [lo, hi] territory-local

    def note_bounds(name, positions):
        local = np.asarray(positions, float) - translation
        lo, hi = local.min(axis=0), local.max(axis=0)
        if name in bounds:
            bounds[name] = [np.minimum(bounds[name][0], lo), np.maximum(bounds[name][1], hi)]
        else:
            bounds[name] = [lo, hi]

    def add_node(name, chunk, mesh, tangents):
        builder.add_mesh(name, mesh, with_tangents=tangents)
        roots.setdefault(chunk, []).append(builder.add_node(G.Node(name, mesh=name)))
        note_bounds(chunk, mesh.positions)

    # 3. Terrain_<region>_<cx>_<cz>: the walk surface (navigation.surfaceNodePrefixes) the client grounds actors on and
    # the grass beds ray against; drawn 0.006 m under the authored base, as partition_surface draws it.
    t = time.time()
    dz, dx = np.gradient(height, CELL, CELL)
    normals = np.stack([-dx, np.ones_like(dx), -dz], axis=-1)
    normals /= np.linalg.norm(normals, axis=-1, keepdims=True)
    colours = snapshot.base_colors()
    vertex_colours = (np.concatenate([colours[..., :3].astype(float) / 255.0, np.ones((nz, nx, 1))], axis=-1)
                      if colours is not None else None)
    local_cx = gx[:-1, :-1] + CELL / 2 - translation[0]
    local_cz = gz[:-1, :-1] + CELL / 2 - translation[2]
    ccx, ccz = chunk_key(local_cx, local_cz)
    owned = cell_inside[:-1, :-1]
    keys = np.where(owned, ccx * 1000 + ccz, -1)
    terrain_chunks = np.unique(keys[keys >= 0])
    for key in np.unique(keys[keys >= 0]):
        name = chunk_name(key // 1000, key % 1000)
        if not keep(name):
            continue
        row, col = np.nonzero(keys == key)
        tri = mods.TT.cell_triangles(row, col, nx, territory.terrain_flip).ravel()
        unique, inverse = np.unique(tri, return_inverse=True)
        positions = np.c_[gx.ravel()[unique], height.ravel()[unique], gz.ravel()[unique]]
        mesh = M.Mesh(positions=positions, normals=normals.reshape(-1, 3)[unique],
                      uvs=np.c_[gx.ravel()[unique], gz.ravel()[unique]] * .17,
                      colors=None if vertex_colours is None else vertex_colours.reshape(-1, 4)[unique],
                      indices=inverse.astype(np.int64), material="continental_ground")
        add_node(f"Terrain_{REGION}_{name}", name, mesh, False)
    timings["terrain_s"] = round(time.time() - t, 1)

    # 4. Water_<region>_<cx>_<cz>: one water_sea mesh per cell (the loader swaps in continent_water.gdshader by this
    # name and material: world_loader.gd _apply_continent_water). Sea: the cell's window rectangle at 0 m wherever the
    # cell has ground below +0.5 m (terrain hides it elsewhere, as the viewer's sea plane is hidden). Lakes: the
    # saved ellipses at their level. Rivers: the saved ribbons at their surface. Faces go to the cell of their centroid.
    t = time.time()
    water_faces = {}
    inland_faces = []

    def put_water(faces):
        faces = np.asarray(faces, float).reshape(-1, 3, 3)
        if not len(faces):
            return
        cent = faces.mean(axis=1)
        ok = inside_window(cent[:, 0], cent[:, 2])
        inland_faces.extend(faces[ok])
        cx_, cz_ = chunk_key(cent[:, 0] - translation[0], cent[:, 2] - translation[2])
        for i in np.flatnonzero(ok):
            water_faces.setdefault(chunk_name(cx_[i], cz_[i]), []).append(faces[i])

    low = np.where(owned, height[:-1, :-1] < .5, False)
    import ownership
    rings = ownership.rings(polygon)
    flat = ownership.points(polygon)
    poly_xs = sorted(set(flat[:, 0])); poly_zs = sorted(set(flat[:, 1]))
    rectangle = len(rings) == 1 and len(rings[0]) == 4 and len(poly_xs) == 2 and len(poly_zs) == 2
    if not rectangle:
        import shapely
        from shapely.geometry import box
        window_shape = ownership.geometry(polygon)
    for key in np.unique(keys[(keys >= 0) & low]):
        cx_, cz_ = key // 1000, key % 1000
        x0 = CHUNK_ORIGIN[0] + cx_ * CHUNK + translation[0]; z0 = CHUNK_ORIGIN[1] + cz_ * CHUNK + translation[2]
        if rectangle:
            px = np.clip([x0, x0 + CHUNK], min(poly_xs), max(poly_xs))
            pz = np.clip([z0, z0 + CHUNK], min(poly_zs), max(poly_zs))
            a0, b0, c0, d0 = (px[0], 0, pz[0]), (px[1], 0, pz[0]), (px[1], 0, pz[1]), (px[0], 0, pz[1])
            water_faces.setdefault(chunk_name(cx_, cz_), []).extend([np.array([a0, d0, b0]), np.array([b0, d0, c0])])
            continue
        piece = window_shape.intersection(box(x0, z0, x0 + CHUNK, z0 + CHUNK))
        for tri in shapely.constrained_delaunay_triangles(piece).geoms if not piece.is_empty else []:
            (ta, tb, tc) = list(tri.exterior.coords)[:3]
            water_faces.setdefault(chunk_name(cx_, cz_), []).append(
                np.array([(ta[0], 0, ta[1]), (tb[0], 0, tb[1]), (tc[0], 0, tc[1])]))
    for lake in doc.get("waterRegions", []):
        if lake.get("shape") != "ellipse":
            continue
        centre = np.asarray(lake["center"], float) + translation[[0, 2]]
        level = float(lake["level"]) + translation[1]
        rx, rz = map(float, lake["radii"])
        n = 96
        ang = np.linspace(0, 2 * math.pi, n + 1)[:-1]
        ring = np.c_[centre[0] + rx * np.cos(ang), np.full(n, level), centre[1] + rz * np.sin(ang)]
        middle = np.array([centre[0], level, centre[1]])
        put_water([np.array([middle, ring[(i + 1) % n], ring[i]]) for i in range(n)])
    for path in doc.get("paths", []):
        if path.get("kind") != "river":
            continue
        pts = np.asarray([p["position"] for p in path["points"]], float) + translation
        widths = np.asarray([float(p["width"]) for p in path["points"]])
        put_water(river_ribbon_faces(pts, widths))         # one mitred section per point: no wedge, no overlap
    for name, faces in water_faces.items():
        if not keep(name):
            continue
        faces = np.asarray(faces, float)
        up = np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0])[:, 1]
        faces[up < 0] = faces[up < 0][:, [0, 2, 1]]          # every water face upward (glTF CCW from above)
        vertices = faces.reshape(-1, 3)
        mesh = M.Mesh(positions=vertices, normals=np.tile([0., 1., 0.], (len(vertices), 1)),
                      uvs=vertices[:, [0, 2]] * .17, indices=np.arange(len(vertices), dtype=np.int64),
                      material="water_sea")
        add_node(f"Water_{REGION}_{name}", name, mesh, False)
    timings["water_s"] = round(time.time() - t, 1)

    # 5. The authored overlays, exactly as the twelve-territory exporter builds them, cut into the cells.
    t = time.time()
    # The castle plaza stone is 64.5 mm above the terrain proxy. Include
    # its actual faces in the client's floor rays so boots and equipment
    # meet the paving at the edge of the higher mosaic.
    floor_patches = {}
    for item in overlays:
        mesh = item["mesh"]
        faces = np.asarray(mesh.indices).reshape(-1, 3)
        cent = np.asarray(mesh.positions, float)[faces].mean(axis=1)
        road = item["name"].startswith("Walk_")
        indices, cells = overlay_cells(world, cent, road)
        cx_, cz_ = chunk_key(cells[:, 0] - translation[0], cells[:, 1] - translation[2])
        key = np.full(len(faces), -1, dtype=int)
        key[indices] = cx_ * 1000 + cz_
        if not np.isin(key[indices], terrain_chunks).all():
            raise ValueError(f"An overlay escaped the terrain chunks: {item['name']}")
        order = np.argsort(key, kind="stable")
        sorted_keys = key[order]
        starts = np.flatnonzero(np.r_[True, sorted_keys[1:] != sorted_keys[:-1]])
        ends = np.r_[starts[1:], len(order)]
        for s0, e0 in zip(starts, ends):
            k = int(sorted_keys[s0])
            if k < 0:
                continue                                    # outside the window: the second map's (D2), not ours
            name = chunk_name(k // 1000, k % 1000)
            if not keep(name):
                continue
            piece = T._mesh_faces(mesh, order[s0:e0])
            if not road:
                piece.normals[:] = ground_shade.surface_normals(
                    piece.positions, piece.normals, normals, (gx[0, 0], gz[0, 0]), CELL)
            node_name = f"{item['name']}_{REGION}_{name}"
            add_node(node_name, name, piece, True)
            if item["name"] == "AuthoredGround_landfall_castle-plaza":
                floor_patches.setdefault(name, []).append(node_name)
    del overlays
    timings["overlays_s"] = round(time.time() - t, 1)

    # 6. Saved bridges (deck strips are Walk_ surfaces; supports and edges are visual).
    t = time.time()
    for _region, node, mesh, _walks, _identity in parts:
        cent = np.asarray(mesh.positions, float).mean(axis=0)
        if not inside_window(cent[0], cent[2]):
            continue
        cx_, cz_ = chunk_key(cent[0] - translation[0], cent[2] - translation[2])
        name = chunk_name(cx_, cz_)
        if keep(name):
            add_node(node, name, mesh, True)
    timings["bridges_s"] = round(time.time() - t, 1)
    surface_path = work / "surface.glb"
    builder.write_glb(str(surface_path))
    del builder
    sdoc, sbody = S.GR.load(surface_path)
    # image_policy.json, applied to both source documents before the exporter hashes, counts and writes any image:
    # the 1254 px ground albedos become their recorded 1256 px copies, which a BC7 sidecar can hold.
    import image_policy as IP
    v2_dir = checkout / "eloria-assets/maps/continent-v2/_continent_v2"
    policy = IP.load_policy(v2_dir / "image_policy.json")
    sdoc, sbody, surface_policy = IP.apply(sdoc, sbody, v2_dir / "shared-assets", policy)
    timings["surface_glb_bytes"] = surface_path.stat().st_size

    # 7. Kit placements: the retained library (wrappers at the saved local matrices), by the cell of their origin
    # (as g1_budget counts them).
    t = time.time()
    ldoc, lbody, library_policy = IP.apply(ldoc, lbody, v2_dir / "shared-assets", policy)
    walk_kit = 0
    for node in ldoc["nodes"]:
        name_ = node.get("name", "")
        if "mesh" in node and name_.startswith(WALK_KIT_STEMS):
            node["name"] = f"Walk_{REGION}_" + name_[len("kit-sw-"):].replace("-", "_")
            walk_kit += 1
    timings["walk_kit_nodes"] = walk_kit
    matrices = S.GR.hierarchy(ldoc)[0]
    lib_roots = {}
    outside = 0
    markers = []
    # Every placement this territory publishes, for promoted-scenery harvest nodes (harvest_presentation.py): the
    # node it is, the cell that holds it and its highest point, whichever cells this run writes.
    published_placements = []
    for placement in library["placements"]:
        x, _y, z = placement["position"]
        # Closed window (in_closed_window): origins ON the edge are kept.
        if not in_closed_window(inside_window, x + translation[0], z + translation[2]):
            outside += 1
            continue
        name = chunk_name(*chunk_key(x, z))
        published_placements.append({"node": placement["node"], "authoringId": placement.get("authoringId", ""),
                                     "position": [float(v) for v in placement["position"]], "chunk": name,
                                     "groupedNodes": list(placement["groupedNodes"])})
        if not keep(name):
            continue
        for node_name in placement["groupedNodes"]:
            index = by_name[node_name]
            lib_roots.setdefault(name, []).append(index)
            # A prototype root may declare a point light (extras.eloria.light: kind, anchor in kit metres, color,
            # energyHint, rangeHint; the N20 landing beacon's crystal). Each placement of it becomes one of the
            # territory manifest's lighting.markers, which the client binds as an OmniLight3D under the map's root
            # (src/world/light_marker_binder.gd, main.gd _bind_light_markers).
            for child in ldoc["nodes"][index].get("children", []):
                light = ldoc["nodes"][child].get("extras", {}).get("eloria", {}).get("light")
                if not light:
                    continue
                at = matrices[child] @ np.array([*map(float, light["anchor"]), 1.0])
                markers.append({"id": f"Light_{str(light.get('kind', 'lamp')).title()}_{node_name}",
                                "kind": str(light.get("kind", "lamp")), "node": node_name,
                                "position": [round(float(v), 3) for v in at[:3]],
                                "color": [float(v) for v in light["color"]],
                                "energyHint": float(light["energyHint"]), "rangeHint": float(light["rangeHint"])})
            lo, hi = S.subtree_bounds(ldoc, lbody, index, matrices)
            if name in bounds:
                bounds[name] = [np.minimum(bounds[name][0], lo), np.maximum(bounds[name][1], hi)]
            else:
                bounds[name] = [lo, hi]
    timings["library_s"] = round(time.time() - t, 1)

    # 7b. Harvest presentation (harvest_presentation.py): every harvest marker's variant, yaw, footprint, grouping
    # and promoted-scenery binding, and the groupings the maps mark. Only a bound placement's height is measured.
    try:
        harvestables, harvest_groupings = harvest_package(
            doc, published_placements,
            lambda nodes: max(S.subtree_bounds(ldoc, lbody, by_name[n], matrices)[1][1] for n in nodes))
    except ValueError as error:
        raise SystemExit(f"refused: {error}") from None
    timings["harvest_nodes"] = len(harvestables)

    # 8. The territory manifest and one package per cell (build_continent.export_geometry's shape).
    import arrivals
    import frames
    spawn = arrivals.resolve(doc, frames.load_source(REGION, checkout), checkout)
    server = doc["server"]
    win = ownership.points(polygon) - translation[[0, 2]]
    inside_heights = height[cell_inside]
    tops = [b[1][1] for b in bounds.values()] or [float(inside_heights.max())]
    asset_bounds = {"min": [float(win[:, 0].min()), float(inside_heights.min()), float(win[:, 1].min())],
                    "max": [float(win[:, 0].max()), float(max(inside_heights.max(), max(tops))),
                            float(win[:, 1].max())]}
    half = [int(server["cells"][0]) // 2, int(server["cells"][1]) // 2]
    coordinate = {"metresPerTile": 1.0, "serverOrigin": list(server["origin"]), "serverCells": list(server["cells"]),
                  "origin": [0, 0, 0], "walkingHeight": float(spawn["position"][1]), "invertServerY": True,
                  "serverStorageVersion": 1, "serverTileMin": [0, 0],
                  "addressableWorldBounds": {"min": [-int(server["origin"][0]), -(int(server["cells"][1])
                                                                                  - int(server["origin"][1]))],
                                             "max": [int(server["cells"][0]) - int(server["origin"][0]),
                                                     int(server["origin"][1])]}}
    spawn_record = {"default": True, "id": spawn["id"], "position": spawn["position"],
                    "facing": spawn.get("facing", [0.0, 0.0, -1.0]), "serverTile": spawn.get("serverTile")}
    if spawn.get("generated"):
        spawn_record["generated"] = True
    landmarks = []
    for mark in doc["gameplay"].get("landmarks", []):
        p = mark["position"]
        if inside_window(p[0] + translation[0], p[2] + translation[2]):
            landmarks.append({"id": mark["id"], "name": mark.get("name", mark["id"]),
                              "label": mark.get("label", mark.get("name", mark["id"])),
                              "type": "landmark", "position": p, "serverTile": mark.get("serverTile")})
    # Every NPC marker with a map category keeps its shop dot (map_categories.py); an unknown category is refused,
    # never dropped.
    import map_categories as MC
    try:
        service_markers = MC.service_markers(doc["gameplay"].get("npcMarkers", []))
    except MC.CategoryError as error:
        raise SystemExit(f"refused: {error}") from None
    # Derive one contact field from exactly the retained library instances.
    # Every chunk carries the sampling frame and shares the territory's file.
    shade = ground_shade.write(out, territory, ldoc, lbody, matrices,
                               (by_name[n] for p in published_placements for n in p["groupedNodes"]))
    manifest = {
        "schemaVersion": "1.0.0", "assetVersion": "1.0.0",
        "groundShade": shade,
        **({"seaBed": ground_shade.sea_bed(out, territory, inland_faces)} if water_faces else {}),
        "asset": {"id": REGION, "name": stub["asset"]["name"], "glb": "world.glb", "units": "meters",
                  "coordinateSystem": {"handedness": "right", "upAxis": "Y", "northAxis": "-Z"}, "origin": [0, 0, 0],
                  "bounds": asset_bounds, "playableBounds": asset_bounds, "mapBounds": asset_bounds,
                  "seaLevel": 0.0, "serverCells": int(server["cells"][0])},
        "coordinateTransform": coordinate,
        "spawnPoints": [spawn_record], "spawns": [spawn_record],
        "collision": collision,
        "navigation": {"surfaceNodePrefixes": ["Terrain_", "Walk_"], "terrainConforming": True,
                       "authority": "server", "defaultSpawn": spawn["id"],
                       **({} if territory.terrain_flip is None else {"terrainTriangulation": territory.triangulation})},
        "landmarks": landmarks,
        "interactives": [{key: mark[key] for key in
                          ("id", "name", "label", "type", "objectId", "position", "serverTile") if key in mark}
                         for mark in doc["gameplay"].get("interactives", []) if mark.get("type") == "storage"],
        "npcMarkers": [], "harvestablesSchema": HARVEST_SCHEMA, "harvestables": harvestables,
        "harvestGroupings": harvest_groupings, "portals": [],
        "serviceMarkers": service_markers,
        "environment": stub["environment"],
        "lighting": {"markers": sorted(markers, key=lambda m: m["id"])},
        "continentGeography": {"revision": stub["continentGeography"]["revision"],
                               "translation": list(map(float, translation)), "ownershipPolygon": rings[0],
                               "ownershipPolygons": rings,
                               "geometryMode": "continent-chunks-v1"},
        "productionStatus": ("chunk-streamed for the game client, with the served walk grid export_collision.py "
                             "wrote (collision.bin, served-grid.escg.gz); the server rows are publish_server.py's"
                             if collision_record else
                             "client preview: chunk-streamed for the game client; no server map, no contracts"),
        "knownLimitations": known_limitations(REGION, collision_record),
        "provenance": {"tool": TOOL, "snapshotSha256": snapshot_sha,
                       "sceneSha256": doc["sources"]["scene"]["sha256"]},
        "externalResources": {},
        "streamingChunks": {"schemaVersion": "1.0", "coordinateSpace": "territory-local", "preloadDistance": 240,
                            "retainDistance": 320, "maximumLoadedChunks": 64,
                            "maximumResidentBytes": int(a.budget_mib * 1048576) if a.budget_mib else SHIPPING_BUDGET,
                            "chunks": []},
    }
    t = time.time()
    names = sorted(set(roots) | set(lib_roots))
    for name in names:
        chunk_root = out / "chunks" / name
        exporter = S.Exporter(chunk_root / "world.glb", shared)
        surface_roots = roots.get(name, [])
        if surface_roots:
            exporter.add(sdoc, sbody, surface_roots,
                         transforms={r: [-float(translation[0]), 0.0, -float(translation[2])] for r in surface_roots})
        if lib_roots.get(name):
            exporter.add(ldoc, lbody, lib_roots[name])
        trim_extensions(exporter)
        placements_count = sum(1 for p in library["placements"]
                               if chunk_name(*chunk_key(p["position"][0], p["position"][2])) == name)
        triangle_count = sum(CB.subtree_triangles(exporter.doc, r)
                             for r in exporter.doc["scenes"][0]["nodes"])
        if placements_count > CB.PLACEMENTS or triangle_count > CB.TRIANGLES:
            raise ValueError(f"{REGION}/{name}: chunk budget exceeded: {placements_count} placements, "
                             f"{triangle_count} triangles (limits {CB.PLACEMENTS}/{CB.TRIANGLES})")
        stats = exporter.write()
        lo, hi = bounds[name]
        cb = {"min": [float(v) for v in lo], "max": [float(v) for v in hi]}
        package = chunk_manifest(manifest, REGION, name, stats, cb)
        package["navigation"]["surfaceNodePrefixes"].extend(floor_patches.get(name, ()))
        json_write(chunk_root / "world.json", package)
        geometry = geometry_resident_bytes(stats["glbBytes"])
        manifest["streamingChunks"]["chunks"].append({
            "id": name, "manifest": f"chunks/{name}/world.json", "bounds": cb,
            "estimatedResidentBytes": geometry + sum(stats["sharedResourceResidentBytes"].values()),
            "glbBytes": stats["glbBytes"], "geometryResidentBytes": geometry,
            "placements": placements_count, "triangles": triangle_count,
            "sharedResourceResidentBytes": stats["sharedResourceResidentBytes"]})
    timings["chunks_s"] = round(time.time() - t, 1)
    picture = kept_minimap(out, manifest["streamingChunks"]["chunks"])
    if picture:
        manifest["minimap"] = picture
    # Every image the cells name, listed on the territory too, so the client's chunk budget reads the sidecar indexes
    # before the first cell import (territory_resources).
    manifest["externalResources"] = territory_resources(out, names)
    json_write(out / "world.json", manifest)
    if wanted is None:
        for directory in (out / "chunks").iterdir():
            if directory.is_dir() and re.fullmatch(r"\d+_\d+", directory.name) and directory.name not in names:
                old = directory / "world.json"
                if old.is_file() and json.loads(old.read_text(encoding="utf-8")).get("asset", {}).get("id", "") \
                        == f"{REGION}__chunk_{directory.name}":
                    shutil.rmtree(directory)
    if a.master:
        t = time.time()
        master = S.Exporter(out / "world.glb", shared, part_bytes=S.PACKAGE_PART_BYTES)
        every_surface = [r for n in names for r in roots.get(n, [])]
        master.add(sdoc, sbody, every_surface,
                   transforms={r: [-float(translation[0]), 0.0, -float(translation[2])] for r in every_surface})
        master.add(ldoc, lbody, [r for n in names for r in lib_roots.get(n, [])])
        trim_extensions(master)
        master.write()
        timings["master_s"] = round(time.time() - t, 1)
    record = {"region": REGION, "tool": TOOL,
              "snapshot": {"sha256": snapshot_sha, "sceneSha256": doc["sources"]["scene"]["sha256"],
                           "recipe": "region_bake_cli.gd --scene %s --output <bake>/continent-authoring.json"
                                     % doc["sources"]["scene"]["path"]},
              "collision": collision_record,
              "chunks": len(names), "kitPlacementsOutsideWindow": outside}
    record["imagePolicy"] = {"surface": surface_policy, "library": library_policy}
    if doc.get("sources", {}).get("generatedArrival"):
        record["generatedArrival"] = doc["sources"]["generatedArrival"]
    record["geometryResidentFactor"] = GEOMETRY_RESIDENT_FACTOR
    record["chunkBudget"] = chunk_budget_record
    if texture_aliases:
        record["certifiedTextureAliases"] = texture_aliases
    if a.defer_finish:
        # Only this ignored scratch package may contain unpooled, full precision
        # geometry. Finish all raw regions together so border terrain is current.
        json_write(out / "pending.json", record)
    else:
        t = time.time()
        finish_package(out, record, PF.published_prototypes(out) | continent_inherited_prototypes())
        timings["space_passes_s"] = round(time.time() - t, 1)
    # Timing belongs in the build log. Identical inputs should publish identical records.
    print(json.dumps({**{k: v for k, v in record.items() if k != "estimatedResidentMiB"},
                      "timings": timings, "seconds": round(time.time() - t_start, 1)}, indent=1))


def finish_package(out, record, inherited, *, road_root=None):
    """Finish the shared meshes, image policy, precision and road surfaces before accounting."""
    PF.finish([out], factor=GEOMETRY_RESIDENT_FACTOR, inherited_prototypes=inherited, road_root=road_root)
    manifest = json.loads((out / "world.json").read_text(encoding="utf-8"))
    glbs = sorted((out / "chunks").glob("*/world.glb"))
    sizes = [p.stat().st_size for p in glbs]
    record.update({
        "lightingMarkers": len(manifest["lighting"]["markers"]),
        "chunkGlbBytes": {"total": sum(sizes), "max": max(sizes) if sizes else 0,
                          "over100MiB": [str(p) for p, s in zip(glbs, sizes) if s > 100 * 2 ** 20]},
        "estimatedResidentMiB": {c["id"]: round(c["estimatedResidentBytes"] / 1048576, 1)
                                 for c in manifest["streamingChunks"]["chunks"]}})
    json_write(out / "publication.json", record)


if __name__ == "__main__":
    main()
