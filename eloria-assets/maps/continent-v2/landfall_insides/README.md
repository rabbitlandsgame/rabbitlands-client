# Landfall Underground

The 17 exterior territories each have a separate `<territory>_insides` map.
The 23 sections share a map only with other sections of the same region.
Each map counts tiles from (0, 0) in its southwest corner. In the client,
north is negative Z, so the server origin in metres is [0, map height].
The Tab map starts on the active section. Scroll out or click the regional
overview in the sidebar to see every section. Click again to return.
The minimap and the 3D world stay on the active section.

The first exterior entrance determines which region owns a through-cave.
All other doors still lead there. The deeper floors without exterior doors
have explicit parents in `_continent_v2/regional_underground.py`.
The authoring plan retains its original coordinates. Each entry in
`_continent_v2/content/underground-frames.json` gives the original west
and south offsets and the local grid size in tiles. Subtract the offsets
from the original tile coordinates. Passage destinations use the target
region's offsets. Landfall keeps its original origin for the Lantern Mine.

Clients declare `regional_underground_v1` for the newly separated regions.
The original Landfall map still accepts `landfall_underground_v1`.

Exterior entrances are marked by tan dots and permanent names on the Tab map,
region previews, Landfall overview, and minimap. Their locations are published
from the authored underground plan into `cartography-continent-v2.json`.

| Area | Exterior entrance | Resources | Encounters |
|---|---|---|---|
| Lantern Mine, Upper Galleries to Old Seam | Landfall `(332, 86)` | Coal at the entrance, Coal, Iron Ore and Quartz in the workings, Copper and Silver Ore in the Old Seam | Four native groups of three Lantern Goblins in the Upper Galleries |
| Pinebrow Deep Workings | Pinebrow `(537, 490)` | Coal, Iron Ore, Copper, Sulfur, Slate | 2 Coal Kobolds, a Pit Kobold, a Veinseam Diviner, a Nightweave Spider and a Webwood Spider |
| Cenote Deeps | Coilmere `(230, 754)` | Quartz, Crystal, Geode, Amber, Emerald | An Otter, a Moss Golem and a Saltmarsh Crocodile |
| Boarsend Old Barrow | Boarsend `(825, 489)` | Quartz, Flint | 2 Skeletons, a Moss Golem, a Barrow Bowwatch and a Hollow Trickster |

## Cave wildlife

Search for a section by name in the [bestiary](../../../../docs/bestiary/README.md)
to find its residents. The Old Warren still has rabbits and both marked quarries.
A Bramblepaw Forager lives in the fern den and a Quillhide Scout in the roots.
A Pit Kobold and a Shaleburrow Digger work the southern runs.

Look for a Rockpool Prawn and a Shorefin Hunter in Smugglers' Grotto, a
Mosswing Whelp and a Bramblepaw Forager in the Resin Hollow, and a
Sunbronze Whelp, Dust Gnoll and Azure Scale Initiate in Saltwind Caves.
A second Shaleburrow Digger and a Shale Golem occupy the Deep Workings.
The Mill Race has a Silt Golem by the wheel.

These residents let travellers walk past. Creatures marked **Defends kin**
can join a fight when they see a player fighting a member of their family.
For instance, a nearby Azure Scale Magus can defend the Initiate. A solid
column between the Magus and the player blocks that line of sight.

## The Cenote Deeps

The owner asked on 2026-10-20 for Coilmere's cave to become a jungle cenote, laid
out like the reference undergrounds (a narrow winding tunnel opening into a great
cavern, side caves, lamps and glowing stone in the dark) and drawn in Rabbit
Lands' own art. Style `cenote` in the plan builds an entry grotto with a serpent
arch over the way out, a winding root tunnel, the sinkhole itself (a jade pool
against its back wall under a waterfall, a rock island with a jade cairn, a shaft
of daylight, a limestone outcrop) and three side caves. Look for quartz near
the entrance, emerald by the sinkhole, crystals in the Drowned Gallery, and
amber and a geode in the Glowmoss Grotto. The Root Crawl leads on to the
Undercity. The builder draws the shell, including the floor, a low rock face,
the pools' water, banks and beds, and the daylight. Everything else is reviewed
Meshy kit art from Landfall A3's `lf-biomes` kit, placed by
`tools/prepare_underground_scenery.py` from the builder's `dressing()`: the plan's
props, and limestone crags and boulders set into every wall. A wall's crags stand
in a `Rocks_<section>_<facing>` group that the cutaway hides with that wall, as
the video's near walls drop out of view. The props that stand on the floor block
their footprint in the walk grid; flora is walk-through.

Lantern Mine's Upper Galleries is a larger first level with fifteen chambers,
looping haulage tunnels and side cuts. The outside door now arrives at
`(520, 548)`; stairs `(530, 685)` lead to the original workings at `(55, 32)`.
The return stair in the workings is `(55, 27)`. The existing Old Seam passage
remains in place. Public Lantern Goblins use the existing goblin model, level 5
stats, short leashes and ordinary respawns; entry and stair landings stay clear.

Three Coal seams stand along the western wall of the Upper Galleries entry
chamber, at `(510, 550)`, `(511, 551)` and `(512, 552)`. Their object IDs are
19901–19903. A newcomer with a Pickaxe can gather here before descending.
The approaches stay clear of rescue party and escort landings.

All three mine levels use a warm lantern atmosphere, with 57 lights in the
Upper Galleries, 18 in the workings and 6 in Old Seam. The compatibility renderer
prioritizes the eight lanterns nearest the camera so distant lights cannot
exhaust its per-mesh light limit. Other underground sections retain their own
lighting. Map backgrounds and portal labels follow the new route.

New rescue quests enter the Upper Galleries in a party-private copy and fight
four additional groups of four goblins before descending together. Stair travel
requires the nearby party and Elen, and preserves her finite health and mana.
Existing saved rescues retain their original route and defeated enemies. Quest
enemy names and map dots use invasion red, without invasion scaling or loot.

Creatures in the other areas remain deep beyond the safe entry chambers, with
short leashes. They use the existing reviewed models and combat balance: kobolds
and spiders start around attack 17–25, moss golems use 28 and skeletons 33.
Mining uses the existing Pickaxe and resource rules. Recommended harvesting
levels are Salt 4, Coal 8, Quartz 10, Sulfur 14, Copper 16, Iron Ore and Crystal
18, Slate 20, Silver Ore 24, Geode 26, Gold Ore 36 and Titanium Ore 42.
In the Old Seam, look west for copper and northeast for silver. The Deep
Workings below Boarsend have titanium in the west and gold in the east.
The Frozen Deep also has titanium. On Suncoil, silver is in the western
Catacombs and gold is deeper in the Sunken Sanctum. See the
[jewelry guide](../../../../docs/jewelry.md) for gemstone locations.
Recommended levels affect gathering speed. You can try a seam earlier.
The approved policy lives in the served server profile's `harvest_levels.json`;
the resource-only publisher applies it to the isle definitions without rebuilding
geometry or changing XP awards.

## Sources and rebuilding

`_continent_v2/content/underground.json` is the single authored room, resource,
spawn, and connection plan. The original procedural builder is retired.
Never run it directly over the served Landfall package. An approved rebuild
must first produce a separate full atlas with the existing resource amendments.
Use `regional_underground.py` on that atlas to stage the 17 client packages.
The partitioner preserves the finished geometry and crops the collision grids
and minimaps. It checks the total occupied cells before the staged packages
are used. Section background pictures stay with their owning package.

The doors' exterior art is reused Meshy scenery in `godot-client/data/world/objects.json`
(`retarget_underground.py` keeps its tiles and labels), not a builder output.

```powershell
python eloria-assets/maps/continent-v2/_continent_v2/regional_underground.py --server ../rabbitlands-server --source <atlas-client-folder> --out <new-staging-folder>
python tools/prepare_underground_scenery.py --check
python eloria-assets/maps/continent-v2/_continent_v2/retarget_underground.py --check
godot --headless --path godot-client --script res://tests/integration/landfall_underground.gd
```

A plan change that moves a room or prop is a rebuild: the scenery must follow the
same `dressing()` the walk grid was cut from. The builder refuses a cenote prop or
pool that cuts floor off from the arrival (it closes only scraps of 12 tiles or
fewer). The other sections' meshes and grids rebuild byte-identical.

Exterior entrance changes follow the normal saved-scene bake, collision export,
client-package and crossings workflow. `publish_server.py` then validates both
the exterior entrance markers and the interior package, and publishes their
portals, harvest nodes, encounters and collision in the continent overlay. Its
`--check` also compares the interior collision and source digests. Interiors have
their own frames and do not participate in the exterior polygon partition or
seamless borders. Server map generation reads their `interiorMaps` metadata.

Publication refuses disconnected room pockets, connections across blackspace,
unreachable exits or harvest approaches, blocked exterior landings, invalid
creature footprints, and encounters too close to entry. The runtime test covers
all entrance/exit round trips and gathering coal and iron with a fresh miner.

After rebuilding, preserve the existing canonical image URIs and compression
policy with `eloria-assets/tools/canonicalize_map_images.py`; do not leave raw
duplicates of already shared images. Regenerate section backgrounds with
`eloria-assets/tools/render_map_backgrounds.py --map landfall_insides --apply`
and run the server publication check against the same exterior package versions
already served. An interior change must not silently promote unrelated exterior
collision or crossing changes. The 2026-10-31 mine publication keeps the exterior
packages from client `2c04d2e8`; their exact hashes remain in the publication
record. The mine source, collision and manifest hashes identify the new interior.

The stream-review Coal addition uses the narrowly scoped
`_continent_v2/publish_interior_resources.py` amendment. It requires genuine
baseline/proposed builds and scenery configurations, and rejects changes beyond
the three nodes, their vein and four client half-cell closures. The served grid
stays identical. The certified shell, textures and unaffected scenery are retained;
fresh library-dependent pillar enumeration is not promoted into other sections.

When the current exterior packages are newer than the server's retained
publication, `--frozen-exteriors` must contain the exact historical
`REGION/client/{world.json,collision.bin,served-grid.escg.gz}` files and
`crossings.json`. Their hashes must match the sealed publication. The newer
client files are separately validated and watched for changes. This amendment
inherits unchanged door validation; it does not replace the full publisher's
exact-bake check.

Validation prepares a private `--bundle` containing old/new bytes and hashes
before any local writes. Review it, then use `--resume <bundle>` to apply or
resume it. Only old or already-applied target states are accepted; unrelated
edits stop the operation. Preserve that bundle until both repositories are
integrated. Rendered seam visibility, cutaway and picking remain acceptance work.
