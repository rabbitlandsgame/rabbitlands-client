# Character presets and fitting

Start in **Create character → Saved → Complete looks** or open the dressing
room from **Statistics → Appearance**. Choose a Human body and use a peer
that supports PC/3 or later. Select a card, rotate the face, then turn on
**Gear**. Changing the hairstyle or one feature leaves the rest editable.
**Undo** reverses the whole selection. No starting class or equipment slot
belongs to a preset.

| Character | Starting features | Useful inspection |
| --- | --- | --- |
| Sorrel, courier | Copper ponytail, freckles, full cheeks, narrow chin | Compare the cheek line in profile and the tail above the cape |
| Linn, tracker | Dark brows, wide mouth, long braid | Watch the tied section in a run |
| Osa, forester | High cheekbones, deep-set eyes, silver hair | Check the lid shadow in daylight and shade |
| Taran, guard | Broad jaw, high fade, close stubble | Choose **Wry smile** in the close-up menu |
| Silas, pennant maker | Long face, narrow chin, braid | Compare the nose bridge and cheek contour with Taran |
| Halden, harbor pilot | Heavy lids, strong nose, full beard | Check the beard during speech and under a helmet |

## Try the looks offline

The fitting room opens the game's **Appearance** editor directly. It uses
an isolated set of local slots. It has no sign-in or account actions. From
the root of an imported client worktree, set `$godot` to the supported
Godot 4.7.2 executable, then run the following command.

```powershell
& $godot --path godot-client --windowed --resolution 1184x854 --script res://tests/integration/portrait_fitting_room.gd
```

The room starts on Sorrel at High detail using PC/3. The controls along
the bottom right choose the starting look, class outfit, cape or pack and
detail level. Pick a cape or pack to turn to the back. Try **Run** with
**No cape**, **Large pack** and **Standard** for the Standard Bearer's Cape.
**Kit cape** restores the class outfit's own cape. These choices affect
only the local preview. They grant no items and stay out of saved looks.
Select **Gear** to show or hide the outfit. The layers menu beside it can hide
just the helmet. Select **View** for the profile or back and use **Motion**
to run or attack. You can change quality while keeping your edits.

Choosing another base starts a fresh editing session. Use **Saved → Save
current** first to keep a local copy. It stays in the fitting room. To
inspect the age, graying and tie controls with separate slots, append
`-- --pc4`. Append `-- --check-room` for a short startup and shutdown test.

## Add a preset

1. Work in a client task worktree. Start at
   [AppearanceDesigns](../godot-client/src/ui/appearance_designs.gd) and add
   a recipe to `PORTRAITS`. Its display name also supplies the lowercase
   thumbnail stem. Use a unique short name with letters, digits or underscores,
   starting with a letter. Reserve the suffix `_pc3` for the baker.
2. Choose `body` 0 or 1. The three numbers in `cut` are fallback hairstyle,
   palette color and fitted module ID. Check the body's variant and
   `fallback_style` in [RLHeadHairModules](../godot-client/src/actors/rl_head/rl_head_hair_modules.gd).
   Reuse an existing `DYES` and `FINISHES` entry for `outfit` and `finish`.
   Set the starting skin and iris palette IDs. Keep identifying choices in
   ordinary appearance fields. The story is a tooltip.
3. Put overrides in `shape`. `portrait()` starts from the protocol defaults,
   applies the palette, finish and clothing dyes, then these overrides. A
   score of 50 centers the proportion sliders. Zero selects Auto for most
   detail fields. A custom OKHSL triplet needs **all three** nonzero bytes.
   The helper matches custom hair and skin to the legacy palette. Use a
   `silver` hair dye for PC/3 if the PC/4 recipe depends on graying.
4. Rebuild and import the cards. In the worktree root set `$godot` to
   the supported Godot 4.7.2 executable. Use the normal guarded project
   import and isolated authoring profile described in
   [asset authoring](asset-authoring.md). The card baker takes the shared
   GPU lock. Other rendered checks below need the same lock.

```gdscript
# Example entry inside PORTRAITS
"Reed": {"body": 0, "cut": [7, 0, 16], "outfit": "Pine", "skin": 2, "eyes": 3,
    "story": "A reed cutter with a narrow chin and a neat braid.",
    "finish": "Sunlit", "shape": {"chin_width": 34, "cheekbones": 71,
    "nose_bridge": 60, "brow_style": 6, "freckles": 66}},
```

```powershell
python -B godot-client/tools/bake_portrait_styles.py --godot $godot
& $godot --headless --editor --path godot-client --import
& $godot --headless --path godot-client --script res://tests/test_portrait_designs.gd
& $godot --headless --path godot-client --script res://tests/test_native_face_limits.gd -- --mixed
& $godot --headless --path godot-client --script res://tests/test_ancestry_faces.gd
& $godot --headless --path godot-client --script res://tests/test_native_headwear_capability.gd
```

The baker loads the real actor twice, once per supported preset version. It
writes 320px PNGs to `godot-client/assets/ui/portrait_styles`, including a
separate PC/3 card if its rendering differs. Use `--check` to compare bytes
on the same renderer. Inspect the two body tabs at 800×600 and 1280×800.
The native face check includes each new recipe automatically. Its `--mixed`
option also checks 1,024 simultaneous slider edits. This catches folds
that only appear when lid, eye and brow changes act together. Inspect the
profile and eye openings on both the native and High heads. Try one edit,
compare, undo, save in a test slot and reload. Keep the card
and recipe together. A new preset needs no actor type, item, saved ID,
network field or additional live viewport.

## What survives save and reload

| Peer | Ordered fields | Trailer bytes including the tag | Additional choices |
| --- | ---: | ---: | --- |
| PC/1 | 7 | 10 | Initial grooming, face and proportions |
| PC/2 | 16 | 19 | Additional face and hair controls |
| PC/3 | 55 | 58 | Fine face offsets, detail, fitted hair and custom colors |
| PC/4 | 58 | 61 | Skin age, hair graying and tied-hair height |

The current server advertises PC/3. PC/4 is covered by client fixtures.
Its three extra defaults are 0, 0 and 50. On PC/3 the pilot and forester
use a silver palette color. The independent age, gray amount and tie
height require a capable peer. PC/1 and PC/2 keep their existing controls.
The three-byte tag and every earlier prefix, palette ID and neutral value
stay as defined by [PortraitCustomization](../godot-client/src/actors/portrait_customization.gd).
Local history accepts a complete supported prefix, fills its missing suffix
in memory and leaves the old file untouched. The game transmits the chosen
appearance. The preset label can safely change without relabeling saved
characters.

**Face → Details → Try on** previews three scars, five face paints and four
earring designs. Samples clear on leaving the page. They are absent from
undo history, disk slots, account data and other players' packets. A named
NPC can wear them from the local art catalog. Those constants are separate
from the player's options.

Persisting these choices would require a separately approved, negotiated
extension. Append fields after PC/4 with zero meaning absent. Specify each
valid range, version gate and treatment by older peers before implementation.
Update client and server codecs, capability negotiation, create and appearance
update validation, database load/save and migration, login, remote spawn and
refresh, local history and the static card fingerprint together. Test mixed
versions in both directions, omitted defaults, malformed bytes, reconnects,
unsupported edits and full round trips. Preserve older values when projecting
a look for a less capable viewer. No such extension is enabled here.

## Where the likeness lives

* The [starting family fits](../godot-client/src/ui/portrait_family_fits.gd)
  set initial editable values for the 36 Human portrait families. They apply
  when selecting a starting look. Loading an existing character follows its
  own settings. Mira and Rowan retain their original reference controls.
* `RLHeadPortraitMap` resolves the chosen fields. `RLHeadIdentityBake` keeps
  identity and hair shapes in the fitted mesh. `RLFaceExpression` drives
  the facial poses. A one-sided expression comes from the imported smile
  on the head and the matching beard. Dialogue uses punctuation and text
  timing, with a still pose for reduced motion. The portrait owner releases
  the face when the line ends.
* The skin retains its UV paint. An extra rest coordinate anchors a soft
  response map at the eyes, mouth and chin. The coefficients control warmth,
  local contrast, gloss and relief and fade toward the perimeter. Native
  heads use their own measured pupil and lip positions. Low and Medium use
  the lighter geometry. At Low remote players keep the shared base sculpt.
  Human NPCs keep their own native faces for dialogue on the same Low body.
  High uses the RL head on Forward+ and Mobile. Compatibility keeps classic
  High by default. These paths have different polygon and strand budgets.
* Hair uses the approved fitted modules, their authored movement and a
  secondary bend for supported one-root ties. Headwear chooses compatible
  sections. Closed helmets suppress the relevant pieces. Earrings follow
  the head bone. [Named and ambient NPCs](npc-human-appearances.md) use
  their own presentation records. Other ancestries retain their own head
  meshes, ears, horns, crests or muzzle.
* `AncestryFinish` places the iris, lids and mouth on each of the 14
  non-Human faces using that head's own proportions. The masks follow the
  original surface through expression changes. The Ssarathi keep their
  painted muzzle. [Hairline fits](../eloria-assets/tools/bake_ancestry_hairlines.py)
  bring the roots to the scalp where supported. Recheck the hairline in
  profile and in front of the ears when replacing a head or hairstyle.
* Clothing and painted hand props use the original maps for surface
  detail. Turn a blade, a wooden bow and a leather vest under the same
  light to check how the highlights move. `EquipmentFinish` skips
  transparent parts and props with authored material maps.
* The original Human hair meshes lose self-shadow at Low. Their
  [lighting table](../godot-client/docs/colour-calibration.md#low-hair-lighting)
  follows the cut, length and finish. It leaves dyed textures, palette IDs,
  the two crests and the fitted hair modules alone. Compare at the same
  angle in sunlight and in shade before changing a dye to fix a mismatch.
* The fitted wardrobe derives a shared copy in memory. It preserves the
  original skin, UVs, materials where specialized, animation clips, equipment
  IDs and gameplay statistics. Torso corrections come from animated shell
  and lining samples. Open panel edges turn inward. Trouser and boot shifts
  are horizontal curves in the calf frame. A tucked hem follows the actual
  opening while the sole and knee stay fixed. Garments with unsuitable
  sections or no consistent improvement keep their original fit. Layered
  pieces can still intersect, especially inside covered panels.
* Try the Amberglass Cuirass (190) and Splinted Vest (210) with
  armored trousers. Turn the wearer to check the clasps and the sides
  of the hem. The trousers tuck under a jacket or a longer coat according
  to hem height. Switching boots or removing the coat starts from the
  original trousers. The Tattered Blue Shirt (238) ends above the waist.
  Named outfits keep their individual cuts and dyes.
* On five tops the material borrows color from a neighboring patch of the
  same fabric where the paint runs into an empty part of the atlas. The
  green vertex channel marks the affected areas. Check the buckles,
  piping and cuffs on both bodies at near and distant camera settings.
* `HumanCapeFit` leaves room over an armored Human's upper back before
  it builds the lining. Both standing and seated fits follow the same
  points across trim seams and keep their original motion weights. The
  starter shirt has a separate pattern. Check the pale Cape of Renewal
  (142) over a Studded Jack (209) during a sword-and-shield run. Mount
  with the Bloodbound Cape (147) and look for exposed studs above the
  drop emblem. Check again when the rider lets go of the reins.
* A mounted cape follows the saddle and hindquarters. The drape solver
  redistributes excess length along the cloth strips as gaits blend.
  Check the shoulder fastenings, hem and lining from the side through a
  stop, a turn into guard and a gallop. The
  [mount viewer](mount-appearances.md#giant-rat) includes a rear view.
* `QuiverStrapFit` samples that fitted cloth. `QuiverYoke` identifies the
  flexible band from the upward component of `Armor_Clearance`. It predicts
  the body adjustment, fits the band to the worn cape, then transfers the
  bend back to `Cape_Clearance` before the shared body pass. It limits the
  bend across thin triangles and caches each fit. Use the right
  shoulder view during a bow draw to inspect all eight quivers. The case,
  arrows and rivets stay fixed. Cloth can still cover the band near the
  attachment, particularly on the Arcane Quiver.
* On foot, the fitted quiver also has a `Resting_Strap` bend. Its weight
  follows the cape's `Resting_Yoke` through idle, draw and release. The
  jacket and quiver determine the maximum bend. Shirts, packs and
  unmeasured combinations keep the normal standing fit.
* With a supported cape on horseback, `Riding_Sling` brings the case and
  arrows over the upper fold together. The strap bends toward the case
  from either end, leaving the band across the chest in place. Check
  the transition back to the standing fit after a draw and dismount.
  Neither fit adds an animation clip or player field.

## Reproduce the review

Keep exports under an ignored folder. Use the same renderer, resolution,
appearance, equipment and pose on both builds. Capture a new directory for
each command. Example PowerShell from the client root follows.

```powershell
$out = Join-Path $PWD '.local/character-review'
$review = 'res://tests/integration/character_fidelity.gd'
$gpu = @('--path','godot-client','--windowed','--rendering-method','forward_plus','--disable-vsync')
& $godot @gpu --fixed-fps 30 --script $review -- --mode portraits --ids designs --protocol 3 --light soft --tiers low,medium,high --views front,three_quarter,profile,rear --out "$out/tiers"
& $godot @gpu --fixed-fps 30 --script $review -- --mode identity --ids all --protocol 3 --light soft --out "$out/families"
& $godot @gpu --fixed-fps 30 --script $review -- --mode uniform --ids Sorrel,Linn,Taran,Silas --views front,three_quarter,profile,bust --out "$out/matched"
& $godot @gpu --fixed-fps 30 --script $review -- --mode expressions --ids Sorrel,Taran,Halden --protocol 3 --out "$out/faces"
& $godot @gpu --fixed-fps 30 --script $review -- --mode npc --out "$out/cast"
& $godot @gpu --fixed-fps 30 --script $review -- --mode npc --ids "dock worker,consignment carrier" --role world --tiers low,medium,high --views front,three_quarter,profile,bust,rear --out "$out/quay"
& $godot @gpu --fixed-fps 30 --script $review -- --mode kin --views front,three_quarter --out "$out/ancestries"
& $godot @gpu --fixed-fps 30 --script res://tests/integration/portrait_motion.gd -- "$out/motion"
& $godot @gpu --script res://tests/integration/portrait_creator.gd -- --no-map-cache --version=3 --body=0 "--capture-dir=$out/creator"
& $godot @gpu --script res://tests/integration/portrait_timing.gd -- "$out/timing"
& $godot @gpu --script $review -- --mode crowd --size 960 --tiers high --count 15 --frames 740 --out "$out/crowd"
& $godot --headless --path godot-client --script res://tests/test_portrait_smile.gd
& $godot --headless --path godot-client --script res://tests/test_worn_garment.gd -- --all
& $godot --headless --path godot-client --script res://tests/test_worn_shafts.gd -- --all
& $godot --headless --path godot-client --script res://tests/test_human_cape_fit.gd
& $godot --headless --path godot-client --script res://tests/integration/quiver_equipment_fit.gd
& $godot --headless --path godot-client --script res://tests/test_quiver_rest.gd
```

Repeat the creator check for both body values, 0 and 1, at versions 3 and 4.
The creator harness uses a local connection-state fixture. It never signs in.
For a cross-build crowd comparison replay the **same** appearance records.
The built-in crowd mode is a quick sample from the current starting gallery,
which can change between builds. Measure uncapped wall-clock frame intervals.
Keep fixed FPS, screenshots, scene imports and competing benchmarks out of
timed samples. The dialogue harness separates the synchronous first equipped
frame, first opening, 20 repeats and a warm 360-frame interval. It bypasses
normal background prewarming so cold load cost remains visible.

## Refresh fitted data

Open bands use the existing skinned trail and hair fitting system. For
closed Human headwear, `RLHeadwearFit.CROWN_FITS` corrects individual socket
placements on the attached visual. The first vector is a translation in
millimeters. The second is a percentage of expansion about the skull pivot in
the local frame of the Head bone. Both native and High heads use the same
placement. Confirm the body folder, item ID and file before adding a row.
Check the back of the skull and both temples, then compare the chin strap from
both sides with the jaw relaxed and during speech. The developer switch
`RL_HEADWEAR_FIT=off` restores the original placements for comparison.

Only rebake these when changing the corresponding art or fit. Review the
generated offsets before replacing the runtime tables. Sampled ray crossings
are a diagnostic for shell contact, including hidden surfaces. Check the
rendered limbs, grips, shoulders and cape at speed as well.

For eleven tops, `panel_fit()` in the wardrobe baker seats fabric beneath
the ornaments and overlapping plates. Each entry in `PANEL_GEOMETRY`
identifies the exact rest positions and triangle indices for both bodies.
If a model changes, locate the marked panels on the new mesh and review
the offsets before updating its fingerprint. Preserve the matching 0.85
trunk lining scale for Riveted Lamellar (212) in the baker and
`WornGarment.fit_lining()`. When changing an atlas, inspect `PATCHES` and
`MARGINS` against the new UV layout. After installing reviewed offsets,
run the full `test_worn_garment.gd -- --all` check above and refresh the
quiver fit against those surfaces.

```powershell
New-Item -ItemType Directory -Path $out -Force
& $godot --headless --path godot-client --script res://tools/sample_equipment_poses.gd -- "$out/poses.json"
python -B eloria-assets/tools/fit_worn_wardrobe.py "$out/poses.json" --output "$out/worn_wardrobe.json" --report "$out/torso-report.json" --review
python -B eloria-assets/tools/fit_worn_shafts.py "$out/poses.json" --output "$out/worn_shafts.json" --report "$out/shaft-report.json"
& $godot --headless --path godot-client --script res://tools/bake_quiver_rest.gd -- "$out/quiver_rest.json"
```

The quiver table groups the two Human bodies by torso visual ID. Each row
holds maximum weights in percent for quiver visuals 1 through 8 in order.
The tool tests the edges and facing of the combined bends and measures
clearance against the worn armor and cape in the idle clip. Compare the
result at other idle times and in a full draw. Use `--sample` after the
output path for a quick check of the Glacier Cuirass and Studded Jack.
That partial file is for inspection only.

The approved inputs stay in place. Selected offset tables belong in
`godot-client/data/actors`. `bake_portrait_relief.py` writes the two numerical
head responses and `fit_portrait_jewelry.py` extracts existing ring and stud
inlays. `res://tools/bake_wardrobe_finish.gd` reads the fitted shirt atlases
for trim and normal detail. Keep the import settings beside the six fabric
maps. They enable mipmaps and mark only the four `_n` maps as normals.
Changes to shader sources require the corresponding
[color calibration](../godot-client/docs/colour-calibration.md) and
[gallery rebake](creation-base-portraits.md). Keep the
source studies, intermediate measurements, logs and screenshots local.
