# Map geometry cache

The geometry cache keeps prepared meshes, collision, scene structure and texture
references separate from texture pixels. Normal texture loading still selects
the current texture quality and uses existing VRAM sidecars where compatible.
Preparing geometry does not generate textures, actors or authored map assets.

Travelling between an interior and its declared parent also keeps the world
just left resident in memory. Its loaded chunks are detached and paused, then
the same nodes are reattached on return. Registry `parentRegion`, `interiorOf`
and `insidesOf` relationships apply regardless of publication status, including
regional rooms, caves, secret areas and Landfall Underground. This uses the
existing WorldPark byte budget and travel/expiry cleanup; it adds no disk cache
or geometry preparation. Actors and map objects still refresh from the server.

Scripted rescue travel also prepares the mine while its opening conversation is
playing. The outdoor cave-mouth cells are prefetched at the same time and kept
with the parked territory for the family's return. Cinematic camera focus keeps
visible terrain streaming while world input is blocked. The parked/preloaded
world budget is the machine's memory class's (`src/runtime/memory_budgets.gd`,
2026-11): 1,792 MiB on medium and large machines and 384 MiB on small ones
(an integrated, software or virtual GPU, or about 8 GB of memory); admission and
eviction still apply. A small machine prepares no interior ahead of the player,
neither at a door nor during the rescue conversation, and parks a world only
when its estimate fits what the other kept worlds leave of the budget, so the
underground (~1.58 GiB on source fallback) is loaded cold there each time. This
preparation uses existing source validation and caches without changing their
format.

An anticipated quest destination already parked in memory does not cancel a
different interior loading on approach. Canceled preload workers still occupy
the single background slot until their results are reaped on the main thread:
abandoning a result cannot interrupt its texture uploads. This bounds concurrent
preload work without changing texture quality or prepared cache formats.

Published static map GLBs also consolidate byte-identical complete vertex records
with `eloria-assets/tools/consolidate_map_vertices.py`, called by
`publish_finish.py` after normal/tangent quantization and before prototype hash
reconciliation, resident-size figures and cartography rendering. This preserves
triangle order, component precision, every expanded triangle attribute, mesh/node
identities, material bindings and position bounds. It does not join across UV,
normal, tangent or colour seams. Unsupported deformation/extension contracts and
import-generated shading attributes retain their original storage; files are
written only when the complete verified GLB is smaller.

Consolidation changes source hashes, so affected geometry, collision and paving
entries naturally rebuild through the existing source-closure validation. It
does not change the native cache format or preparation scope. Prototype names
remain stable; their index and every consuming manifest must record the new file
hash. Map-picture source digests must follow too: ordinary publication renders
after finishing geometry. Carrying an existing picture forward is justified only
by a complete geometry/material/placement equivalence check and unchanged image
bytes, not merely by a smaller file or a matching triangle count.

Prepared-native loading may create private texture Resources on its worker, as
the raw loader does. The main thread alone publishes them to the weak pool,
binds the native scene and creates its Nodes. Stale native completions retain no
Nodes and release their private candidates. The default detached raw loader can
still build its private Node tree on its worker before main-thread attachment.
World instances keep private materials and MultiMesh buffers;
static scenery retains the existing immutable-template sharing and its consumers
create overrides when styling or fading an instance.

A raw territory preloader can prime private child chunks on its worker too.
Their decoded road fields travel with the resident chunk record; the main thread
binds them when publishing the owning territory. This handoff retains the
worker-built geometry and rechecks road dependencies before binding. A rejected
child is released and follows the stream's normal retry policy. A discarded
territory releases its private candidates without publishing road Resources.

On a synchronous main-thread underground arrival, each scenery asset is prepared,
installed with full revalidation and texture-bound before preparing the next asset.
Binding creates no Nodes and drops that asset's decoded CPU image carriers;
the ordinary placement pass then creates the real instances. Worker preparation
keeps its private handoff and first-use validation. Embedded-image jobs can share
one verified source GLB of at most 8 MiB for that preparation call, while still
checking each extracted image's hash. Larger sources keep the original per-image
read path. The container is released before preparation returns and is never
retained globally. For controlled comparisons,
`ELORIA_UNDERGROUND_BOUND_PREPARE=0` restores bulk main-thread preparation and
`ELORIA_GEOMETRY_CONTAINER_REUSE=0` restores per-image container reads.

Scope is declared in `godot-client/data/maps/geometry-cache-scope.json`: all 17
Landfall continent territories, all 17 regional underground maps, and all 17 canonical gauntlet
maps. Tier aliases share their canonical scene. Landfall means the complete
`continent-v2` territory group; the region named `landfall` is only one member.
Streaming territories prepare their declared chunk leaves, excluding review
GLBs. Used underground scenery assets are separate preparation targets.
The 51 production roots resolve to 1,310 world targets and 182 used scenery
assets, or 1,492 targets in total. The 23 cave sections load with their own
regional package. Their 6,682 scenery placements reuse those 182 assets.
The separate collision-face and paving shortcuts below apply to streamed
continent chunks.

`godot-client/data/maps/geometry-cache-interior-candidates.json` is a separate,
self-contained experimental scope. It retains those production roots and adds
the other 35 registered interior packages, including regional underground
assemblies, individual rooms and 12 secret-area assemblies. Its 86 roots resolve
to 1,527 preparation targets. The `interiors` group contains all 52 canonical
interiors. Compatibility aliases share their canonical package. A coverage
contract checks registry entries marked `interiorOf` or `insidesOf` against that
inventory. These additional full-scene packages did not improve load/first-ready
times in the qualification cohort, so they are not read from this candidate file
by the game or automatic preparer. Reproducing the candidate requires explicitly
activating its scope in an owned task worktree; normal users incur no extra
preparation time or cache storage for the rejected expansion.
See [interior preparation and benchmarks](client-interior-preparation-performance.md)
for the expanded scope, measured storage, validation and controlled reproduction
workflow.

This path is independent of the six optional optimization-profile features.
Normal scoped loads can consume a valid geometry entry. Missing, stale or
incompatible entries retain the ordinary source-loading fallback. Cache keys
must match the current source closure and application cache format; the runtime
rechecks each entry when resuming preparation.

Continuous background continent streaming keeps the original detached raw loader:
rendered trials found the native path's publication checks increased frame stalls.
The preparer also saves exact collision faces and the existing kit-paving coverage
as small, separate caches. Background source loads can reuse these without reading
mesh data back from the renderer. Paving meshes receive the current load's private
materials, so texture quality and compatible VRAM sidecars still apply at runtime.
Missing or stale derived entries retain the original reconstruction path.
For diagnostics, `ELORIA_CACHED_COLLISION=0` and `ELORIA_CACHED_PAVING=0`
disable the corresponding shortcut without deleting its prepared files.
Raw map and prototype imports also set their final anisotropic filter before
first mesh materialization. `ELORIA_EARLY_MAP_FILTER=0` restores the previous
late-filter ordering for diagnostic comparisons. The final material properties
remain the same; this does not change the cache format.
Raw scenery imports under `assets/world/` use the same early final filter;
actors and other GLBs retain their existing material preparation. Setting
`ELORIA_EARLY_WORLD_OBJECT_FILTER=0` restores the old scenery-specific ordering
and unconditional late setter. The broader `ELORIA_EARLY_MAP_FILTER=0` control
also disables that early scenery pass. These switches affect preparation order,
not the final sampler, texture pixels, mip chains or stored geometry.
The shortcuts require scoped, non-capture loads. Those source fallbacks do not
write the legacy scene cache. Full painted mode with decorative grass retains
ordinary collision construction, because that path also supplies triangle data
used by the grass pass.

All continent chunks are still prepared for foreground loads. The diagnostic
`ELORIA_GEOMETRY_BACKGROUND_CHUNKS=1` switch enables native background consumption
for qualification and further performance work; it is not the default.

The commands require the matching runtime cache consumer and preparation script.
Use a client built with these changes; generating a plan alone does not update an
older installed client.

`MapGeometryPolicy.VERSION` in `src/world/map_geometry_policy.gd` is the central
format version. Bump it whenever a loader/producer change alters saved geometry,
collision, batching, scene structure or material interpretation, even when map
source bytes are unchanged. `MapGeometryCache.VERSION` aliases this shared version;
the collision and paving policies include it too. Update the writer, texture-source or binding policy
identifiers as well when their contracts change. The policy key also includes
the engine build, the renderer family (`RendererFamily.cache_renderer()`: Forward+
and Mobile both key as `forward_plus` because they share Godot's RenderingDevice
mesh, texture and material storage; the compatibility renderer keys
`gl_compatibility`), archived-model policy and older map-cache format.

Canonical map and scenery image sharing uses central geometry policy 4, map scene
format 11, and texture-source/binding policy v3. Existing prepared entries are
invalidated:
rebuild them with the matching runtime. Shared prototype and road material
loads retain each original image directory's texture policy even when the
physical pixel file is shared with another region.

Geometry policy 5 (wave 2 WD-C2) splits continent and gauntlet static batches
into size-class cells (S 32 / M 48 / L 64 / XL 96 m by the instance's mesh-box
radius times its scale, `src/world/world_distance_classes.gd`). Which instances
batch is still decided per 180 m cell (or the manifest's
`rendering.batchCellMetres`, which also caps every class cell). Each split batch
stands at its members' centre and carries `rl_distance_class`. Interiors and
other maps keep their batches unchanged. Policy 5 also covers WD-C5:
`ExternalMeshPool.acquire` gives every shared prototype with at least 600
triangles and a mesh-box half-diagonal of at least 1.5 m meshoptimizer LODs
(`ImporterMesh.generate_lods(25, 60)`) before it becomes an ArrayMesh. The
vertices and full index list are unchanged. The geometry cook parses prototypes
through the pool, so cooked prototype blobs carry the levels and their
index-byte figure (`rl_lod_index_bytes`). Re-cooking Landfall plus Harrowcrag
grew prototype blobs 12.8 % and the whole cook 3.2 %. The rule lives in
`world_distance_classes.gd`; changing it needs a policy bump. Map scene format 12
goes with policy 5. Existing prepared entries are invalidated: re-cook the shipped
`prepared-world` (one re-download for WD-C2, WD-C3 and WD-C5 together).

The distance pass (WD-C3) runs after every cache snapshot and restores its
shadows, ranges and LOD bias for a pack, so geometry, prepared and scene-cache
entries never carry them; it needs no policy bump.

Procedural descent floors are built from each run's server layout after the
static frame loads. Their floor nodes, including the rock faces and their top
caps, are outside the loader's cache snapshot and are never prepared on disk.
The top-cap presentation change therefore needs no geometry-policy bump or
preparation-scope change. It reuses the face's material and cutaway visibility;
the server walk grid and client walk collider are unchanged.

Development checkouts lack a release identity. Selected source-input metadata
provides a cheap hint that preparation should run again; it is not evidence that
a cache entry is valid. Runtime source and payload hashes remain authoritative,
including when bytes change without a corresponding metadata hint. An invalid
entry falls back to source loading; explicit preparation can rebuild it.

Inspect the exact source closure without starting Godot:

```powershell
python godot-client/tools/map_geometry_cache.py plan --project godot-client --out .local/map-geometry-plan.json
```

Run preparation with an existing Godot executable and previously imported
runtime dependencies:

```powershell
python godot-client/tools/map_geometry_cache.py build --project godot-client --godot C:/path/to/Godot.exe --resume
```

The tool uses Forward+ by default; `--rendering-method gl_compatibility` selects
OpenGL explicitly. A Mobile run would produce the same Forward+ keys; release
preparation still runs and requires Forward+. It renders in an offscreen window with dummy audio, and keeps
its profile, jobs, reports and logs under the ignored
`godot-client/test-artifacts/map-geometry-prepare/` directory. `--user-root`
selects another isolated output/profile directory; it does not copy player
settings. `--plan` accepts a saved plan and `--no-assets` excludes the separate
underground scenery targets. Resume validates source/cache identity rather than
skipping files merely because they exist.

The producer reads raw source content with the older map cache and VRAM sidecars
disabled for that child process. Logs are checked while it runs; engine errors
stop that process promptly. The default preparation timeout is two hours and can
be changed with `--timeout-seconds`. Logs and any partial report remain available
for diagnosis and resumption.

During a release cook, chunks can share one decoded prototype index. Each
chunk still hashes the current index and records that hash in its own inputs.
The producer verifies the bytes it decodes against that hash and checks every
referenced prototype against both the mesh pool and the map declaration.
The decoded index expires with the preparation job. At each geometry and
collision check, the release process can hash independent files together
through `ContentDigest`. Each check reads the current bytes. Scene creation
and serialization stay on the main thread.

A release job can retain up to 64 immutable shared models, with a 128 MiB
estimate covering the source meshes, textures, LODs and saved native meshes.
A chunk must declare the same source path and hash and use the same mesh
instance to reuse its saved resource. The writer rechecks source inputs and
hashes the native dependency files before accepting the scene. A fresh job
starts empty. Normal gameplay and local player preparation keep the existing
weak mesh pool.

Captured mesh collision bodies give their single generated child the local
name `Shape`. That keeps earlier maps and cache hits from renumbering the
children in later scenes and changing otherwise identical download hashes.
The body paths, triangle data and collision layers are unchanged.

On a cold local Windows build, the packager can seed a new cache with two
to four isolated Godot jobs. Each job gets a separate project and profile.
The packager distributes groups of 48 consecutive targets in turn. Only a
fresh explicit cache and a disposable worktree qualify. The worker count
depends on available CPU, memory and disk space, with at least 256 targets
per worker on average. The packager checks every partial report, compares
policies and hashes the shared blobs before merging the entries. A separate
full-scope engine pass must confirm every target without rebuilding any
geometry, collision or paving. Only the complete output can be installed.
The receipt records all jobs under `parallel_preparation`. Use
`--serial-preparation` to run one Godot process at a time.

Local builds with an explicit `--world-preparation-cache` keep a completion
record after a verified installation. The record contains the previous cook's
scope and a relative path inside its profile. A repeat build checks the exact
plan, engine, producer, project settings, registry and exported texture state.
The packager reads the sources and cached native files again, reconstructs
every catalog entry and checks the resulting catalog against the previous
SHA-256. Incomplete or changed caches resume the normal engine job. Both
paths check the full source closure against the actual export, check the
staged files and verify the descriptor in the final pack.

Release packages supply the complete scoped preparation as read-only loose
assets. A checksum-bound catalog provides geometry, collision and paving entries
for a compatible engine and renderer family (a Forward+ catalog also serves
Mobile). Ordinary launches consume these in place and
skip the whole-world preparation screen. When that catalog is bound to the
current scope, registry and policies, its own keys are the preparation targets,
so startup parses none of the scope's manifests; a locally changed manifest
then still fails its entry's source hashes and loads from source. Producers
(`--prepare-map-geometry`) scan the manifests as before. Missing or
incompatible packaged data retains source/local-cache fallback, rather than
rebuilding every map before
login. The updater owns these installed assets; clearing player caches does not
delete the shipped preparation.

Source/custom builds without a shipped catalog retain the scoped local
preparation path. Its completion marker includes the release identity and cache
format. Later launches reuse it. Headless launches and launches with map/geometry
caching disabled skip automatic preparation. The settings window includes the
player-owned scene, geometry, collision-face and paving caches in its displayed
disk usage and Clear action.
"Skip for now" retains completed entries and continues to login; a later launch
resumes preparation. Missing entries use source loading in the meantime.
Clear also removes older geometry-policy files and is disabled during cooking.
In release builds the cache janitor (`src/runtime/cache_janitor.gd`, UD-03)
removes older policy folders that their own entry header proves stale: an older
VERSION, or the same VERSION under another engine, format or Mobile's former own
key. It always keeps the newest policy of each renderer family (Forward+/Mobile
and Compatibility). A successful cook still prunes only unreferenced blobs in its
current policy. Clearing the completion marker means a
later normal launch with caching enabled prepares the scoped data again.

The explicit client entry point `--prepare-map-geometry` prepares even when the
completion marker already exists, then exits with a success/failure status. The
Python command is the isolated developer workflow and does not run an editor
import. Missing imported dependencies, preparation failures and their logs are
reported instead of silently qualifying a cache. Generated caches belong in local
or installed cache storage, outside tracked source files.

An update can derive the collision and paving entries from compatible existing
native geometry without recooking the GLBs. A successful complete pass records
the derived policy versions and regional paving profiles in its startup marker;
a later unchanged launch skips preparation. Source and payload hashes are still
checked when loading an entry. Clearing the caches removes these derived files
as well as the completion marker, and a later launch can rebuild them.

Continent road fields are verified source inputs to native geometry preparation,
but bind to retained ground after materialization rather than being serialized
into its snapshot. See [continent road surfaces](continent-road-terrain-blend.md)
for the publication, collision and streaming-memory contracts.

### Island ground and coastal water

The continent publisher writes the fields used by the painted landscape
alongside each territory's `client/world.json`. The territory and chunk
manifests carry the SHA-256 of each compressed file, its dimensions and
its sampling rectangle in continent metres. The preparation plan verifies
each file once per territory. Changing either file invalidates the source
closure without adding targets or embedding textures in native snapshots.

- `groundShade` (`ground-shade.bin`, R8) samples the retained scenery against
  the resolved terrain at half-metre intervals. It darkens contact points
  on the terrain and roads without baking the sun or time of day.
- `seaBed` (`sea-bed.bin`, RG8) is present only on islands with water.
  Red holds depth in five-centimetre steps at the terrain vertices, including
  the levels of sloping rivers and lakes. Green traces the low-pass coastline
  for wet sand. The depth colours still work when the renderer or quality
  setting skips scene depth.

The painted modes bind these zlib-compressed fields after geometry loading.
Chunks share textures by digest and the last reference releases them. Initial
loading and streaming reserve one byte per channel per texel once per unique
field, including for a possible live appearance change. A missing or corrupt
field fails preparation verification. Runtime materials can still draw
without it. Neither field changes collision or navigation.

#### Distant ground

A graphical desktop stream of a published island reserves up to 6 MiB for
the terrain and water beyond its fully loaded chunks. The nearest 28 eligible
cells within the lesser of 220 m and the configured preload distance compete
for the reserve. The worker reads only the packed `Terrain_*` and `Water_*`
surfaces from the same published GLB. It skips unsupported layouts. The main
thread binds the resident ground material without its local road overlay
and replaces the distant surface when the full cell arrives. These surfaces
have no collision, scenery or shadows and cannot satisfy an arrival or a
preload request. They do not add a preparation target or a disk cache.
Headless and web streams skip them.

The painted desktop views add two levels of detail outside the resident cells.

* On Medium and High, `island-relief.bin` supplies an extra 6 MiB reserve for the skyline.
  The active island samples a shared 448 Ã— 416 atlas at 10 m spacing. Hills and coast fade
  into the distance at 615 m on Medium and 915 m on High. A neighbour preview borrows the
  same horizon.
* On High, `island-scenery.bin` stores reduced meshes and transforms for distant trees and
  landmarks. The stream sets aside 19 MiB, with 13 MiB for visible models and instances,
  5 MiB for a worker handoff and 1 MiB for the directory. A cell can replace a more distant
  group when the player moves. The stream caps the whole view at 540,000 triangles and
  148 batches for this layer. It aims for 950 microseconds of uploads per frame.

The resident island art pass runs after the pristine snapshot and before the distance
and material passes. It preserves batch membership, collision, placement transforms
and source hashes. A restored fade or pick source uses its live batch mesh. On High,
`bake_island_scenery.py` reads the same prototype, region and building selections
from `isle-scenery.json`. The fitted trees and houses carry 128 px albedo mip chains
in the distant archive to stay within the cold worker limit. Rebuild the archive
after changing a fitted skyline mesh or its selection. These display choices do
not change the resident geometry cache key.

Both fields ship as shared data outside the resident geometry snapshots. The skyline,
distant trees and silhouettes provide no picking, ground height or route information.
The full chunk takes over when it becomes resident. Banner cloth, shop brackets and their
interaction areas attach on the main thread. See [the wayfinding guide](playable-map-art.md)
for the placement data and field checks.

### Outdoor trail gauntlets

Each trail manifest's `trailGround` records the digest and transform of
`trail-ground.bin`. The image is a verified input to the same scene target
as the trail's GLB. Its difficulty aliases reuse that target. A painted
bind uploads the two pages once and shares them across the ground, verge,
water and carved floors. Original releases the painted overrides and
restores the loader's path contrast. The existing collision files remain
server data. See the [trail layout format](../eloria-assets/maps/gauntlets/TRAIL_FORMAT.md#landscape-finish).

### Landfall interior floors

The town and underground each use one shared light map. Both painted modes
multiply it into the original floors after scenery has applied its tints.
The wall gradient in town leaves glazing, banners and signs alone. The
underground map carries a pool's shore distance in alpha. Inside a pool
there is no floor, so the water shader can read the bed colour variation,
caustics and shadows from RGB. The banks and shafts use the existing meshes.
Switching to Original restores the exact materials, including existing overrides.

The two fields in `godot-client/data/world/interior-light.json` and the
corresponding `*-light.bin` files ship with client data. The loader checks
the compressed bytes against the table after the native geometry snapshot.
A missing or invalid field leaves the original surfaces in place. The
parking estimate reserves the RGBA texture and mip chain once per map,
about 13 MiB for town and 31 MiB for underground.

After changing the interior shells, scenery placements, kit meshes or
underground passages, rebuild the fields from the client repository root
with `python godot-client/tools/bake_interior_light.py --apply`. Use
`--check` to compare the rendered samples and recorded hashes. The bake
reads placed vertices and floor plans. It leaves models, travel links,
collision, section visibility and light budgets unchanged.
