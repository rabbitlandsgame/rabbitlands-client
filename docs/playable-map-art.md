# Finding your way around Landfall

Follow the taller standards for the nearest settlement. The colour and large embroidered emblem
identify the island you are standing on. A smaller forked flag flies aboard each passenger boat.
**The boat flies the emblem of its destination.** At Lakehead Landing, for example, the reed
standards belong to Reedfall. Choose the raven to sail to Ravenhead or the antlers to reach Stagheath.

Move the pointer over the flag to see the destination. Click the cloth or use the boarding point
on the pier. Both send the same boarding request. There is one passenger boat per destination and
the 12 routes run in both directions. The rabbit on the rescue boat at Lantern Reach belongs to
the tutorial.

| Island | Emblem | Island | Emblem |
| --- | --- | --- | --- |
| Landfall | Crown | Warrenmead | Hare’s foot |
| Brambleshaw | Vine | Pinebrow | Fir |
| Twinbrook | Forked stream | Boarsend | Tusks |
| Hearthcroft | Sheaf | Ravenhead | Raven |
| Reedfall | Reeds | Stagheath | Antlers |
| Greenlight | Beacon | Saltsound | Salt crystal |
| Coilmere | Coil | Suncoil | Sun |
| Hornmere | Crescent | Ringholm | Linked rings |
| Whitepeak | Glacier | | |

## Shops and entrances

Look above the door jambs in Landfall. The projecting signs identify the inn, provisions,
florist, magic shop, forge, cape shop, bookshop and apothecary from either end of the street.
Clicking the hanging sign uses its door. Rowan and Bettany have markers at their outdoor stalls.
Talk to the merchant there. Shop, storage, doorway and travel titles appear while the pointer
is over their target. Opening a panel over the target clears the title. The Tab map and minimap
keep their own service markers.

## Editing the world

* Start with the scene under `godot-client/world_authoring/regions/<region>/`. The visible road,
  its ground paint and the server’s walking surface must line up at both sides of a border.
  Keep clear space at the entrance, return, storage approach, pier and landing. Check from
  the normal playing camera with a character standing there.
* Keep the regional art in `godot-client/assets/world/heraldry/emblems.svg`. The atlas cell,
  main dye and edge dye live in `CLOTH` in `src/world/look/island_waymarks.gd` under the
  Godot project. The large central patch is shared by every crest. `TRADES` selects the
  shop symbols. The shader pins the cloth to the spar and lets the free edge move.
* `godot-client/tools/bake_heraldry.py` keeps the harbour fittings, places the street standards
  in their owning cells and binds each destination to a boat in the chart. A berth needs a real
  link, boat mesh, departure tile and object ID. Check the far end too. Boat IDs repeat across
  islands. A mismatch must fail the bake. Use `--check` for a read-only comparison.
* For a shopfront, adjust the door ID, facing and bracket side in `LANDFALL_SHOPS` in
  `src/world/look/region_heraldry.gd`. The door and the flag share one interaction.
  For a stall, adjust `MARKET_SIGNS` against the merchant’s service marker.
* The practice maps use `source/landscape.json` and `eloria-assets/tools/finish_practice_maps.py --apply`.
  The outdoor expedition routes have their own [landscape pass](../eloria-assets/maps/gauntlets/TRAIL_FORMAT.md#landscape-finish).
  Keep these separate from the served island collision bake.
* Check the normal view and the full painted view in daylight and at night. Track the camera
  through the canopy, cross a cell boundary, enter a building and sail back. Check the same
  sight lines after turning the camera around. A flag or a tree seen in the distance has no
  authority to move the character.

See [baking the paired maps](../eloria-assets/maps/continent-v2/_continent_v2/README.md#republishing-every-territory)
and the [geometry cache](client-map-geometry-cache.md#island-ground-and-coastal-water) for publication
and packaging.
