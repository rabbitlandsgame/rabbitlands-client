# Encyclopedia ledger

The Encyclopedia tab uses a dense reference table above a resizable article preview. The topic rail remains visible. Select a row to inspect it; double-click or choose **Open full article** to read the complete page. Full articles retain breadcrumbs, section links and related pages. Back restores the previous filters, page and selected entry.

Reopen the encyclopedia with the HUD button or **Ctrl+E** to return to the last preview or full article. The client saves the topic, search, filters, sort order, page and selection locally. After restarting the client, **Back** from a restored article returns to its list.

Choose **Bestiary** to compare creatures from weakest to strongest. Click **Strength** to reverse the order, **HP** to sort by health or **All strengths** to choose a tier. Search for a species, family, island, cave or a phrase such as **Winter only**. Select a row for a portrait and baseline stats. Open its article for damage, armor and nearby allies. **Level** is the creature’s native level.

Follow a habitat link to read about a Landfall region or cave. In **Maps**, sort by **Typical strength** to compare the median ratings of local wildlife, or **Peak** for the strongest resident. A range covers day and night through all four seasons. The sort and tier filter use the lower end of that range. A dash means the area has no rating. Follow a creature link to compare its stats or choose **Back** to return to your list.

Wild creatures have yellow names. Invasion and Gauntlet enemies have red names. With **Insight** active, a shield beside an encounter enemy’s name shows its strength tier in Roman numerals.

Choose **Settings → Banners → Creature health colors** to change how health bars and HP numbers appear in normal play and instance mode. **Strength** is the default. It keeps the same tier colour as the bar gets shorter, including during Invasions and Gauntlets. **Damage taken** changes the colour from green to red as health falls. Summons and creatures without a rating always use remaining health.

Hover over a creature for a short description of its tier. The five tiers are I Minor (mint green), II Moderate (cyan), III Formidable (yellow), IV Elite (orange) and V Legendary (red). Compare the numbers within a tier. Ratings combine Attack, Defense, peak damage, armor and maximum health, so a wound does not lower the rating. Rare or scaled encounters can differ from the Bestiary. Select the **Look** eye on the HUD and click a creature to open its Bestiary article. Look also reports the creature’s current rating in chat. Choose **Walk** or press **Escape** to leave Look mode.

Hold **Ctrl** and click to inspect without changing tools. Hold **Alt** and click to attack. Change either shortcut under **Settings → Controls → Actions**. Press and release a modifier to bind it on its own, or hold it while pressing another key to bind a combination.

Rebuild the in-game entries, portraits, offline guide and Landfall review together with `python tools/build_creature_bestiary.py --server <server-checkout> --sync-frontier --sync-encyclopedia`.

Creature bookmarks use a stable species ID. A search for **Veinseam Diviner** or **Kobold Seer** opens the same entry. Summoning portraits follow the species order in `godot-client/data/actors/companion_portraits.json` so a change to the name or sort order keeps the original picture.

Summoning lists each creature and its stone together. Search for either name and select the row to compare the **Summon** and **Bind** recipes. Each section lists its own materials, level and costs. Existing bookmarks for either name open the shared article.

Search covers titles, summaries, article text, structured sections, ingredients, tools, required books and facts. Words match without regard to case or order. Topic and entry-type filters combine with search. Sorting and filtering cover the complete installed catalogue before pagination, including entries on other pages.

The level column means a recipe's or harvesting resource's **recommended** level or a spell's **unlock** level. Maximum-level and book-requirement filters apply only where that information exists. A missing level is placed after numbered levels when sorting. Bookmark controls keep article keys in the existing player settings; earlier article, category and search bookmarks still work. Saved filtered views also restore their filters. The other Reference tabs keep their compact size.

The Harvesting topic includes one **Resource** entry per installed resource, alongside the existing guides. Resource previews show recommended Harvesting level, knowledge and tools; full articles include base experience and links to recipes that use the resource. Recipe ingredient links lead back to the resource page. Harvesting currently requires no research books, so the book column and knowledge facts explicitly say **None**. Manufacturing knowledge is kept on the recipe pages. Recommended harvesting levels affect gathering speed; they do not prevent an attempt below that level.

Rebuild the harvesting catalogue from current server sources (including the continent overlay):

```
python tools/generate_harvesting_catalog.py --server-root <server-checkout> --output godot-client/data/harvesting/catalog.json
```

Add `--check` to compare without writing. The encyclopedia source audit includes this check. The catalogue omits the legacy configured interval, since the server uses its level-based `harvest_interval` calculation instead.

## Content review: 8 November 2026

Reviewed the written reference pages against current client behavior and server development sources, including server `7e59dec`. Rebuilt comparison catalogues independently and verified all 472 recipes, 66 knowledge entries, 89 spells (including aliases and families), and 34 generated perk pages. Recipe and knowledge content matched; their item-source hashes needed refreshing. The matching server manifest's item-source hash and item count were also corrected.

Corrections include:

- Night affects creature visibility; weather has an authoritative per-map scheduler.
- Ranged weapons can fire in melee with penalties; maximum range increases with Ranging.
- Harvesting definitions contain recommended levels, experience, intervals and tool requirements. The client does not include a complete resource-location directory.
- Recipe levels are recommendations. Attempts can fail and critical failures can consume materials; rare results stop a running batch. Tools, knowledge, food and applicable nexus requirements still matter.
- Spell references distinguish base Power 1 costs, unlock and recommended levels, and Magic nexus requirements. Spell-family tomes appear in the book pages with links back to the spells they unlock.
- Storage preview, nearby-storage mixing, NPC prices and priced gauntlet allocations now have current descriptions.
- Former development placeholders are player-facing guides. Their existing page IDs remain valid for bookmarks.
- Structured authored sections and related links are retained and searchable; the previous entry loader dropped them.

The review describes the installed catalogues and current source behavior. Live eligibility, offers, prices, events and destinations are still decided by the connected server. Authored guides require editorial review when those rules change; the automated audit checks the reproducible catalogue content and leftover placeholders.

## Validation

Run the focused rendered ledger checks and the existing encyclopedia checks with Godot:

```
Godot --path godot-client --script res://tests/test_encyclopedia_ledger.gd
Godot --path godot-client --script res://tests/test_encyclopedia.gd
```

The ledger checks save screenshots under the ignored `godot-client/test-artifacts/encyclopedia-ledger/` directory and use an isolated player profile when invoked by the local check runner.

Re-run the source audit with a current server checkout:

```
python tools/audit_encyclopedia.py --server-root <server-checkout>
```

Comparison catalogues and the audit report stay in the ignored `.local/encyclopedia-audit/` directory. The audit never modifies the supplied server checkout. Client catalogue-source checks and the server's catalogue-content checks cover the companion metadata changes.
