# Local asset-authoring workspace

The [accepted Golem repair](qa/creature-storage/accepted-golem-repair.md) and its [delivery record](qa/creature-storage/accepted-golem-repair-delivery.json) now select the final reviewed Mossbound Stone Golem. They supersede its previous runtime selection; the earlier batch02 Golem exclusion and draft reports remain historical.

Published static world-object GLBs can reduce raw storage with
`eloria-assets/tools/optimize_static_glb_storage.py`. It changes only eligible
32-bit index storage to 16-bit, retaining every vertex record and numeric index
order. Image pruning is opt-in per file and checks every declared material,
material variant and alternate texture source. Unknown extension or image-index
contracts remain unchanged. No encoder, compression, precision reduction or
procedural builder runs. For example, after preparing imported object outputs
and before image externalization:

```powershell
python eloria-assets/tools/optimize_static_glb_storage.py godot-client/assets/world `
  --prune-images-for godot-client/assets/world/underground/cave_mouth.glb `
  --stage .local/static-world-storage-review
```

Without `--stage` the command reports candidates only. A stage must be fresh and
Git-ignored; it holds complete recovery originals, candidates and SHA/semantic
receipts. Promotion must compare the original hashes, refresh current source
records and invalidate/rebuild affected imported/prepared caches. Original
import receipts are historical: a repacked GLB no longer preserves a literal
source binary prefix, so current provenance should cite the new accessor/image
equivalence proof rather than restating that old storage claim. Keep a baseline
asset snapshot for matched appearance and collision qualification. This step
does not authorize rerunning any retired generator.

Creature runtime sampling, fixed mesh/skin fitting and approval follow the maintained [creature runtime optimization skill](../.agents/skills/rabbitlands-creature-runtime-optimization/SKILL.md). The [completed retrofit report](qa/creature-storage/completed-runtime-retrofit.md) explains the review browser and separate draft/delivery choices. For optimized installed assets, [runtime-delivery.json](qa/creature-storage/runtime-delivery.json) records current hashes and cadence; frozen authoring observations remain historical evidence.

The [visually accepted delivery registry](qa/creature-storage/visually-accepted-delivery.json) now supersedes overlapping conservative selections. See the [191-model installation report](qa/creature-storage/accepted-creature-delivery.md) for exact-version acceptance, qualified local-draft metadata and retained repair notes.

The later [accepted repair delivery registry](qa/creature-storage/accepted-repair-delivery.json) takes precedence for Skeleton, Tengu, Giant Wasp, Heartwood Treant and Nightweave Spider. Their new exact-version acceptance retains the earlier draft findings and known limits.

The separate [second-batch repair registry](qa/creature-storage/accepted-repair-delivery-batch02.json) records Autumn Bark Treant, Crystal Cave Spider, Storm Chimera and Ostrich. It supersedes their earlier overlapping delivery selections. The [installation report](qa/creature-storage/accepted-repair-batch-02.md) preserves the reviewed Storm playback policy and the Golem thumb-repair exclusion.

Regional map detail images are rendered from the current published chunk GLBs,
including shared mesh placements, with `eloria-assets/tools/render_region_map_details.py`.
The maintained chunk reader and native cartography rasterizer are reused; no map
geometry or retired procedural model is regenerated. The four-pixels-per-metre
`map-detail.webp` sidecars share the exact Tab-map extent. Their independent
`godot-client/data/maps/map-details.json` index leaves the certified continent
overview and its original renderer inputs unchanged. Run from the client root:

```powershell
python eloria-assets/tools/render_region_map_details.py --work .local/asset-authoring/working/map-detail-4ppm --apply
python eloria-assets/tools/render_region_map_details.py --check
```

The render command resumes by skipping detail images whose frame, pixels and
chunk inputs are current. `--region <id>` scopes a run. Intermediate reports and
native libraries remain ignored; only the detail images, minimap detail metadata
and generated index belong with the client. Re-run after publishing changed map
chunks. The renderer expands shared scenery and applies the same retired-model
index as the game; the reader version and policy hash invalidate old renders.
Runtime loads detailed images with mipmaps for the active region, nearby regions
visible while magnifying or panning, and the latest preview. At most five visible
regions and one preview are retained; the wider overview uses smaller images.

All registered maps also have mandatory 2D background coverage in the independent
`godot-client/data/maps/map-backgrounds.json` catalog. Refresh it after map
publication, using the maintained CPU cartography reader and rasterizer:

```powershell
python eloria-assets/tools/render_map_backgrounds.py --work .local/asset-authoring/working/map-backgrounds --apply
python eloria-assets/tools/render_map_backgrounds.py --check
```

The generator reuses current regional detail images and renders interiors,
gauntlets and tutorial maps from published GLBs, with their exact MapView X/Z
extent. It uses NumPy, Pillow and a C compiler; `--check` and release validation
use only the Python standard library. New renders remove declared cutaway lids
and older caves' explicitly named roof surfaces without changing source assets.
Images retain geometry-derived alpha and use lossless WebP. Ordinary map
geometry, collision, material preparation and cache policy stay unchanged.

Secret and sectioned maps publish one filtered image per declared section and
no aggregate image. Mesh ownership follows `SecretSections`: section-name
prefixes first, then the transformed mesh bounds' centre. This prevents another
room from appearing even where its geometry overlaps the selected frame;
cropping a whole-map image is insufficient. Aliases share canonical pictures.
The catalog records every source dependency, renderer input and image SHA-256;
missing, stale, incorrectly framed or incomplete coverage fails release
packaging. The runtime does not fall back to a live 3D map.

Use `--map <canonical-id>` for a scoped regeneration. Whole-map source changes
require a new picture; update stale regional detail images with their existing
tool before refreshing this catalog. Intermediates and native compiler outputs
remain in the ignored working directory; only images and the catalog are
published. No full-world editor import or retired procedural builder runs.

Procedural model outputs across all types were archived and removed from game
use on 2026-10-16. See [the retirement record](procedural-model-archive.md) before
running older builders or selecting animation targets. Their original sources
are recoverable in the ignored archive; current imported-model processing tools
and approved models remain active. Historical receipts below describe completed
verification and do not reactivate retired generators.

The complete concept-art, Meshy model-generation, rigging/animation and video-motion-fitting skills live under `.agents/skills/rabbitlands-*`. Their references and UI metadata are included. The existing video-generation and creature-integration skills remain available.

Completed creature deliveries also use the [creature runtime optimization skill](../.agents/skills/rabbitlands-creature-runtime-optimization/SKILL.md): 30-sample/second delivery candidates, offline mesh/skin corrective reduction, independent shading and blend checks, and ordinary uncompressed creature GLBs. Dense private authoring evidence remains preserved. Actor-specific visual acceptance controls approximate runtime replacement.

Original high-resolution models, full-resolution textures, concept inputs, animation libraries, generated source stages and processing scripts are consolidated under:

```text
.local/asset-authoring/
  workspace/          Preserved authoring folder layout and asset stages
  original-scripts/   Exact pre-relocation copies of changed scripts
  working/            Relocated profiles and future processing outputs
  production-snapshot/ Current game's asset-processing sources
  referenced-inputs/  Additional originals traced from production manifests
  location-map.json   Private old-to-new filesystem mapping
  copy-receipts.jsonl Per-file SHA-256 copy verification
  status.json         Resumable transfer status
```

This entire directory is ignored by Git. It contains local authoring data, not assets to package with the game. No credentials, old Git metadata or migration identity records belong here. Packaged game releases, engine caches and rebuildable map caches are outside the transfer scope. Original files remain intact at their source.

The transfer verified 348,626 files (239,423,641,584 bytes) and updated literal paths in 1,233 copied scripts with exact original backups. All four complete skills include their 18 supporting references and original UI metadata. `docs/qa/asset-authoring/transfer-summary.json` records the public summary; full per-file inventories remain local. The tracked ignore rule and repository-local exclusion protect the archive across branch changes.

The archive retains original folder names such as `generate_models`, `eloria-tools` and `eloria-client` so related inputs still line up. These are local authoring snapshots; current development and publication target the Rabbit Lands repositories. The historical client source snapshot is not a Git checkout. Tools that replay historical Git commits still require the separately retained original checkout; this migration does not manufacture the old history.

Useful locations from the client checkout:

- Raw/processed source models: `.local/asset-authoring/workspace/generate_models/`
- High-poly players: `.local/asset-authoring/workspace/highpoly_actors/`
- Full-resolution texture/pre-quantization sources: `.local/asset-authoring/workspace/archive/`
- Concept art: `.local/asset-authoring/workspace/concept_art/` and `oldcraft_style_concept_art/`
- Original rig/Meshy processing tools: `.local/asset-authoring/workspace/eloria-tools/`
- Original actor assets, registries and playback scripts: `.local/asset-authoring/workspace/eloria-client/godot-client/`
- Asset-specific processing stages: `.local/asset-authoring/workspace/work-output/`
- Original map generators/sources: `.local/asset-authoring/workspace/eloria-client/eloria-assets/maps/`
- Current reference-motion fitting tools: `eloria-assets/tools/video_motion/`
- Current portable canine replay package: `eloria-assets/source/animations/canine/`

Literal old workspace prefixes in executable processing scripts are relocated, with their exact originals and change receipts retained locally. Historical JSON reports, acceptance records, manifests and binary assets retain their original bytes and hashes. Before running an old profile, create a working copy with relocated paths:

```powershell
python tools/asset-authoring/localize_profile.py `
  --input .local/asset-authoring/workspace/generate_models/wolf_action_motion_pilot/source/dire_wolf.action-rig.json `
  --output .local/asset-authoring/working/dire-wolf/action-rig.json
```

This changes known filesystem prefixes and rebases a relative `source_glb`; native curves, event times, role names and source hashes are preserved. Read the working profile before executing a fit. A new execution records its own dependency hashes; historical receipts continue to describe the original authoring run.

Inspect tools without generating or spending credits:

```powershell
python .local/asset-authoring/workspace/eloria-tools/rig_glb.py --help
python .local/asset-authoring/workspace/eloria-tools/meshy_gen.py --help
python eloria-assets/tools/video_motion_cli.py --help
```

Use explicit input/output options for historical helpers and keep new intermediate work under `.local/asset-authoring/working/`. Runtime promotion remains a deliberate step with preservation, deformation, contact and engine checks. A paid Meshy job still needs scoped authorization; copying the existing ledger does not submit or authorize another job. The source `meshy.key` is not transferred; use the configured environment when a future authorized job needs credentials.

### Imported quivers (2026-10-20)

The eight selected Meshy quivers have current-body variants for all sixteen
player rigs. Their portable source meshes and measured fitting frames are in
`eloria-assets/source/quivers/`; rebuild instructions and the part-8 visual
contract are in that directory's README. `fit_quivers.py` reshapes only imported
geometry, preserving the current rig rest contract. Runtime textures are shared
across the body variants. The engine probe is
`tests/integration/quiver_equipment_fit.gd`.

Item icon IDs 599-606 extend the approved paintings through the public
`item-icons/quivers-2026-10-20` supplement. The atlas builder checks the original
painting hashes and preserves IDs 0-598. No retired model builder is involved.

### Harvesting equipment

The Pickaxe uses [Picke Dirty 01 by Dennis Halbeck, Poly Haven](https://polyhaven.com/a/picke_dirty_01)
([CC0](https://polyhaven.com/license)). The fitted GLB keeps the source mesh and
diffuse texture, with a Y-axis handle centred on the palm. Its asset metadata
records the original buffer and diffuse texture digests. Both hand entries
(`0:194` and `1:240`) share `godot-client/assets/actors/native/equipment/pickaxe.glb`.
The Hatchet uses the existing Woodsman's Hatchet mesh (`0:124` and `1:170`).

## Island models and placement

The [island art catalog](../eloria-assets/source/world_objects/isle-art.json) records the
original and fitted mesh hashes for 158 models. The game reads the fitted GLBs directly
from `godot-client/assets/world/isles/` through
[`isle-art.json`](../godot-client/data/world/isle-art.json). Keep the directory's
`.gdignore` and the embedded textures. Original inputs stay in the local authoring archive.

* **Harvest and rewards.** [register_isle_art.py](../tools/register_isle_art.py)
  binds H01–H40 and D01–D06 to existing labels. A mineral has one portable model for
  both ground and wall placements. The map supplies yaw and inset. Authored salt pans,
  clay banks and nodes bound to placed scenery retain their layout. Earlier registration
  passes keep the previous imports without changing the current choices.
* **Interiors.** [interior-art.json](../eloria-assets/source/world_objects/interior-art.json)
  names each occupied slot by section, previous piece and horizontal position. The
  placement builder checks for unmatched and duplicate slots. Update
  `descent-themes.json` separately for generated floors. Wall reliefs record their
  unscaled width and depth in metres. The builder fits their faces inside the rock margin.
* **Settlements and vegetation.** [isle-scenery.json](../godot-client/data/world/isle-scenery.json)
  maps prototype hashes to regional choices. An empty choice retains the kit mesh.
  Landfall facades use building names so the entrance, sign, batch and distant view agree.
  See [the map cache guide](client-map-geometry-cache.md) before changing the shared scenery bake.
* **Trade props.** `npc_trade_props.gd` selects accessories by NPC name and actor type.
  Rigid props use bone attachments. Hild's apron uses the Stoneborn female skin.
  The client gives equipped gear priority. E03 and E07 furnish shop interiors.
  Loot bags, flags, events and road gates use the existing client event and map controllers.

Run the following from the client repository with Godot 4.7.2 available as `godot`.
Use `--apply` in place of `--check` for the object registry, interior lighting and distant
scenery when their inputs change. Regenerate the two interior configurations with
`--configs-only` before baking their lighting.

```powershell
python tools/register_isle_art.py --check
python tools/register_harvest_standalones.py --check
python tools/prepare_isle_harvestables.py --check
python tools/prepare_underground_scenery.py --configs-only --check
python godot-client/tools/bake_interior_light.py --check
python eloria-assets/maps/continent-v2/_continent_v2/bake_island_scenery.py --godot godot --check
python -m pytest godot-client/tests/test_isle_art.py
godot --headless --path godot-client --script res://tests/test_isle_art.gd
godot --headless --path godot-client --script res://tests/integration/isle_pickups.gd
godot --path godot-client --script res://tests/integration/isle_scenery.gd
godot --path godot-client --script res://tests/integration/npc_trade_props.gd
```

Use a rendering device for the last two checks to exercise live MultiMesh restores
and inspect the dressed characters. The headless path also checks placement and fit.

## Private gameplay audio

The normal desktop build uses only the public audio catalog. For approved local review, pass `--private-audio <absolute-manifest-path>` to `godot-client/tools/package_client.py` with `--distribution standalone`, a dedicated private `--out` outside Git and a `--ref` containing the gameplay audio loader. Keep the manifest and inputs in a different private folder outside Git. Do not use the public distribution folder for review outputs. The option applies to local Windows and Linux split builds. No credentials or ElevenLabs SDK are needed at packaging time.

Prepare a JSON object with `schema` set to `1`, `purpose` set to `review`, and a nonempty `cues` array. Each row selects one local file by its plain lowercase basename, with no directory or symlink. Include its full lowercase `sha256` and an optional display-only `title`. Keep prompts and licensing evidence private.

| kind | target | file |
| --- | --- | --- |
| `effect` | Catalog sound name, `harbor_bell`, or an event or ambience in `EXTRA_GROUPS` in `tools/private_audio.py` | 44.1 kHz mono 16-bit PCM WAV |
| `music` | Existing program in `assets/audio/music-program.json`, such as `woodland_day` | 44.1 kHz stereo Ogg Vorbis |

Each effect overrides its event in the staged game. A music cue becomes the first choice in its program, alongside the existing rotation. All maps sharing that program use the selection. A program with only one public track becomes a rotating pair. The private tracks are absent from the personal library, playlists and shuffle. The public tracks remain available. Match levels and check transitions before approving a cue.

The packager imports in a temporary Godot project, adds only the gameplay index, remaps and native products to the final export, and keeps them with game content in `app/RabbitLands.pck`. The split proof and engine load check still run. The packager checks for loose copies before creating archives. The existing public audio pack and attribution files retain their own licensing. Core contents are extractable. Packaging is not a grant of distribution rights.

Only review builds enable the audition panel and its keyboard shortcuts. The packager verifies the final core index against the selected cues and review mode. Review manifests are rejected for release, updater and store builds. A separately reviewed `distribution` manifest must include a nonempty `clearance` string referencing private written evidence covering the exact assets, delivery method and rights. The packager checks presence only. Verify that evidence independently, follow the [sound-generation skill](../.agents/skills/rabbitlands-sound-generation/SKILL.md) and obtain the required release and upload approvals. A private manifest is never auto-discovered. Any external content cache must distinguish approved inputs from a public build of the same revision.
