# Rabbit Lands bestiary

Open [the bestiary](creatures.html) directly in a browser. The creature data,
portrait atlas, styles and interactions work offline.

Each table opens with the weakest creatures first. Select **Str** to reverse
the order. Strength combines Attack, Defense, peak damage, armor and a point
for every ten maximum HP. In the game, a creature's name colour hints at its
strength tier. Hover over the creature for a short description. Select the
**Look** eye on the HUD and click a creature, or **Ctrl+click** it, to open
its Bestiary article and see its current rating in chat.

Search by a creature’s current name or an earlier one. For example, **Kobold Seer**
and **Veinseam Diviner** find the same creature. Older bookmarks still open its page.

Open a creature and expand a Landfall habitat under **Where to find it**.
Typical strength is the median rating of wild residents. A range shows how
the median varies across day, night and the four seasons. Check the strongest
resident too. The marked spider in Pinebrow Deep Workings is a late hunt
in an otherwise much easier mine.

## Defending kin

A **Defends kin** badge means a creature that sees you fighting a nearby
relative can join the fight. Normal creatures, blue minibosses and gold
rares help one another. Even a creature that lets you walk past can defend
its kin. Open its details to see which other creatures will help.

Search for **Kobold** to find the Pit Kobold, Kobold Digger and
Kobold Seer together. The CSV lists each group under **Defends kin**.
The family filter still groups creatures by their broader kind.

Search **The Old Warren** in the full guide to see every species with a
home in those burrows. Switch to the Landfall roster to see just the four
Frontier species there.

## Landfall

Open the [Landfall roster](creatures.html#landfall) for the 200 creatures at
levels 14–250. Select **Show** to narrow the list to wild creatures, named
bosses, the northern or southern island, underground habitats, hunts or invasions.
Search by cave or gauntlet name, then open a creature for its final court,
hunt command or invasion. The CSV export includes these routes and events.

The 182 wild species have permanent homes. The other 18 appear only as
named bosses. The guide lists base stats before gear or encounter bonuses.

Search **Winter only** for visiting herds or **More at night** for animals
that become more common after dusk. For example, Rimeback Mammoths live
in Whitepeak all year and visit Hornmere in winter. The game clock reaches
dawn at 1:30 and dusk at 4:30. Seasons normally change at the start of each
UTC month. Winter begins in January, May and September.

Those 182 species and 97 earlier species can return as stronger creatures
on the main island, the north island and underground. Look for the same
blue and gold used for magic and rare items.

* **Blue minibosses** can appear after four nearby kills. Kills of different
  species count together. The chance rises with each kill up to seven.
* **Gold rares** can appear without any kills. Each eligible spawn has a
  1 in 64 chance. A wild rare rolls its species' loot table twice.

Only one of these leaders can be active nearby. After it falls, the area
has a six-minute cooldown. Named quest targets keep their usual identities.

## Summoning

Select **Summonable** and enter your **Summoning** level and **Animal Nexus**
to see which companions meet both requirements. The badge shows the
listed level. Select a creature to see its ability, ether cost, recipe,
pact requirements and boss rewards. Of the 50 companions, 26 require
a field discovery and four have trials in the Summoning book.
These values also appear in the filtered CSV export, except for ingredients.
The [summoning guide](../summoning.md) covers early attempts, binding,
abilities, orders and mastery.

## Reading the tables

The three sortable tables follow the comparison-table format of
[EL-DB's creature page](https://el-db.com/Creatures.html). The visual design,
game data and rendered portraits are Rabbit Lands content.

The guide covers field and encounter species, with searchable names and
habitats, family and A/D filters, named bosses, endgame creatures, summoning,
field aggression checks, full combat attributes, drops and filtered CSV export.
The tables give wild stats, which equipment and encounter scaling can modify.
Select **Summonable**, set your Summoning level and Animal Nexus and open a
creature to preview its call before perks and path bonuses. Other filters
show the call at the species’ recommended level.
The special-encounter table includes creatures without ordinary field
placements, named bosses and tame livestock. Reusable training dummies are
excluded.

The October 21 wildlife revision ranks adult animals by size, defensive
anatomy, dangerous names and magical identity. Bison is passive. The A/D
average is an arithmetic mean of the authored stats, not a simulated measure
of player difficulty; the creature details show the supporting combat stats.
The owner's calibrated anchors are Crown Stag 30/30, Moss Boar 40/40 and
passive Golden Bison 80/80 A/D, with nearby family variants.

The October 22 revision makes Cave Spider and Nightweave Spider giant endgame
creatures at 205/200 and 220/210 A/D. Their detail entries include measured body
dimensions and server collision footprints. The engine-rendered size comparison
is `giant-spiders-20261022.png`; the player body provides the scale reference.

The further October 22 revision enlarges Giant Ant, Giant Wasp, Giant Leech,
Stag Beetle, Praying Mantis, Giant Centipede, Manymouth Crab and Giant Antlion.
Both Attack and Defense are between 125 and 175. Size comparisons beside a
player are `giant-creatures-20261022-1.png` and `giant-creatures-20261022-2.png`.

Amethyst Scorpion is enlarged to about 4.5 m long and 4.1 m tall with its
raised tail. It stays passive at 185/180 A/D and 1,200 health, between Giant
Centipede and Cave Spider. `giant-scorpion-20261022.png` compares all three
with a player at their transmitted in-game sizes.

## Rebuilding the guide

Run the builder from the client root with a matching sibling server checkout.

```powershell
python tools/build_creature_bestiary.py
```

Supply `--server PATH` to select a different checkout. Add `--sync-encyclopedia`
to refresh the in-game Bestiary, portraits and maps. Add `--sync-frontier`
when changing the Landfall roster to refresh the game review metadata in
`godot-client/data/actors/frontier.json`. This keeps the earlier display names
searchable in the review and updates levels, stats, habitats and encounters.
Launch `res://prototypes/frontier_review.gd` with `-- --landfall` for the
level order or `-- --bosses` for the final courts. Append `--actor=889`
to the level view to open the Briar Archer, for example.

The builder reads creature, recipe, drop, map, hunt, invasion and gauntlet
definitions under `config/eloria/`. It uses the underground collision grid
under `tools/collision/` to match each home to its cave. The guide includes
the public habitat names. It reads current models from the client actor
registry and refuses retired procedural paths. Portrait render caches
stay in the ignored `.local/asset-authoring/working/bestiary-20261021/`
directory. Edit `tools/bestiary/template.html` to change the page layout.
