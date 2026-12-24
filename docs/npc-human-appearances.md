# NPC faces and outfits

The [portrait catalogue](../godot-client/data/actors/npc_portraits.json)
covers 346 people across eight ancestries. The 352 ways they can appear
include repeat roles, alternate actor types and names used before a reveal.
The dock worker and consignment carrier share a body and a profession.
Look for differences in the brow, nose and jaw, the outline of the hair
and the pack across the carrier's shoulders. For the reverse check, put
Mara Vell in two different outfits and compare her profile and jade drops.

## How a person is chosen

`Main._presentation_dto` resolves kind 2 actors by case-insensitive name
**and** actor type. The lookup accepts the first 29 bytes of a Latin-1 name.
An alias looks up the same face, body and outfit. The name above the
character stays exactly as it came from the server. An unrevealed character
can change names without changing their face. A player's matching name
has no effect.

| File in `godot-client/data/actors` | What it supplies |
| --- | --- |
| `npc_characters.json` | Existing character descriptions, colours, signature equipment and body |
| `npc_human_faces.json` | The Human face family, age detail, greying, hair and ornaments |
| `npc_portraits.json` | Each person's facial proportions, fitted details, garment colours, outfit pieces and alternate roles |
| `equipment.json` | Shipped clothing, armour and attachment definitions |

The 118 Humans start from 36 face families. `NpcCharacterLooks` resolves
the family and its native slider values. Where the detailed head is drawn,
`RLHeadPortraitMap` starts with the exact library sculpt and adds the
difference between the edited and original slider mappings. This keeps
details outside the sliders' range and lets an edit return a control to zero.
Expression weights stay independent. Native heads use the same edited
values. At Low a Human NPC keeps the native face, beard fit and earring
placement on the cheaper, unrefined body. Remote players keep their existing
Low settings.

The other 228 people use their own models. Their ten controls move the
native face, including the muzzle on a Ssarathi. Hair and skin colours leave
horns, crests, stone, glass and growths in their original materials.

The three goblin story roles use separate changes at the cheeks, nose and
ears, with colours for the skin, belt and cloth. Button has a dark-tipped
coat and a patch around one eye. [Story costumes](../godot-client/src/actors/npc_story_costumes.gd)
checks the role, scene and imported surface before applying these changes.
Ordinary wildlife and enemies keep their original meshes.

## Add a person

1. Work in a client task worktree. Use the current name in lowercase as
   the key in `npc_portraits.json`. Set `actorType` and the approved
   `model`. Match the existing `npc_characters.json` entry if there is
   one. Otherwise add `homeRegion`. For a recurring role put each extra
   `actorType` in `aliases` with a lowercase `name` if it also changes.
   Check that the shortened spellings remain unambiguous.
2. For a Human, add a matching entry in `npc_human_faces.json`. Its
   `archetype` must match the body in `rl_head_archetypes.json` and
   `rl_head_presets.json`. Keep the family's original `wireNames`
   lookup current for long names. Use `hair_module` with the body's
   compatible `hairStyle`. Both `skin_age` and `hair_grey` are amounts
   from 0 to 100. The rescue daughter keeps zero for both and her original
   scale from the spawn.
3. Edit `shape` using a portrait on the same body as a starting point.
   Choose all ten common controls in `CharacterProportions.FACE_FIELDS`.
   A Human row also includes the finer eyelid, nose, lip, cheek and chin
   controls. The centre is 50. Check the brow and nose in profile, then
   the width of the jaw and eye spacing from the front. Examine a neutral
   face without relying on different hair or skin colours.
4. Use `defaults` for missing appearance bytes and `style` for deliberate
   overrides such as eyebrows, facial hair or freckles. Choose a shirt,
   trim, trousers and boots in `dyes` using six-digit sRGB hex colours.
   The optional non-Human `skin` tint applies only to the original skin
   palette entry.
5. In `equipmentVisuals` select existing compatible visual IDs. Slots
   2 through 6 are back, head, legs, torso and feet. Keep both hands free
   for the original tools and weapons. Leave a slot out to retain the
   existing selection. Check the neckline, shoulder seams, cuffs, waist
   and boots in motion, then look for a recognizable outline from behind.
   Review the coverage counts in the tests when expanding the cast.

A registered item on the spawn wins over a costume piece, including a
quest cap. Old enhanced spawns can copy palette bytes into slots 4 through
6. The client ignores those small unregistered values when dressing a
named NPC. Only the selected costume pieces get the person's fabric dyes.
Changing one actor's outfit cannot recolour a shared material worn by
another. These choices stay in the presentation copy. They grant no items,
change no stats and add no fields to PC/1 through PC/4.

An unlisted humanoid starts from a family fitted to that model. The stable
key uses a canonical character name, then `npc_id`, then the roster name.
Only a nameless spawn without a key falls back to the actor handle. Give
recurring figures a stable identifier. The fallback varies individual
features and supplies missing cloth colours from the ancestry's palette.
Explicit colours and equipment stay in place.

## Check the waist and cuffs

Keep the fitted shirt, belt and trousers together. A leg override hides
that belt. Check the front and back in idle, walk and run, including a
side view with one knee raised. Look for a break in the silhouette, a
second buckle or a strip of lining through the outer garment.

[Named wardrobe fitting](../godot-client/src/actors/npc_wardrobe_fit.gd)
matches the recorded torso and leg IDs after equipment selection. A
story override of either piece restores the regular fit. The trouser
panels use UV landmarks on both body cuts so the joins follow the original
skin weights. Recheck these landmarks when a trouser atlas changes.
On the Splinted Vest and Brassbuckle Coat, inspect the upper lining as
the wearer turns. On the native female Mycelari outfit the belt shares
the boot mesh. The lining sits inside the sewn edge, and the small
triangles between shirt and belt use the leather color. Check the rear
edge in a long stride. Changing the footwear should still leave the
waist covered.

The native trousers on the other ancestries end at the rim of their tall
boots. With a separate boot and no leg override, check that both trouser
hems extend inside the cuffs. Look from the front, the side and under a
raised foot to catch lining that protrudes through the sole.

On a rebased body the original hands start beyond most fitted sleeves.
The torso cut uses the hand material and the forearm skin swatch to
bridge the gap on both sides. The extra skin follows both joints and
shares the body's detail levels. Check the wrist from the side and
underneath during a run, including a pose with a weapon. Keep the native
outfit, the fitted Human hands and player equipment as controls.

## Verify a change

From the imported client worktree, set `$godot` to the supported Godot
4.7.2 executable. Keep captures and spawn records in ignored storage.
The [character review guide](character-fidelity.md#reproduce-the-review)
includes player comparisons and matching-light captures.

```powershell
python -m pytest -q godot-client/tests/test_npc_portraits.py godot-client/tests/test_npc_human_faces.py
& $godot --headless --path godot-client --script res://tests/test_npc_portraits.gd
& $godot --headless --path godot-client --script res://tests/test_npc_wardrobe_fit.gd
& $godot --headless --path godot-client --script res://tests/test_human_boot_fit.gd
& $godot --headless --path godot-client --script res://tests/test_npc_human_faces.gd
& $godot --headless --path godot-client --script res://tests/test_native_face_limits.gd -- --named
& $godot --headless --path godot-client --script res://tests/test_ancestry_faces.gd -- --named
& $godot --headless --path godot-client --script res://tests/test_low_remote_finish.gd
& $godot --headless --path godot-client --script res://tests/test_npc_story_costumes.gd
```

Use `--mode npc --ids "dock worker,consignment carrier"` in the review
harness to compare people or `--ids all` for the full humanoid catalogue.
Use `--role world` to take the remote actor path. That stage supplies a
basic spawn. To check the original equipment, size and dialogue state, also
review the actual role in game.

For a scripted Human spawn check, set `ELORIA_NPC_FACE_INPUTS` to an ignored
JSON file keyed by lowercase name plus `:<actor type>`. Each value is a
decoded actor dictionary or an `{opcode, payload}` record with hexadecimal
payload. `ELORIA_NPC_FACE_REVIEW` selects the capture directory and
`ELORIA_NPC_FACE_NAMES` optionally limits the cast. Run
`res://tests/integration/npc_human_face_review.gd` with those inputs to
check the detailed heads and transitions to both native tiers.
