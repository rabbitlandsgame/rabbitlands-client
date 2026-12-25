# Mounts and coat choices

Open **Mounts** from the bottom bar. Choose the Moor Pony, Golden Plains
Horse, Crystalback Tortoise, Giant Meadow Rabbit, Jadefeather Raptor, Giant
Rat, Cave Salamander, Lantern Stag or Cheetah from the mounts you own.

Choose **Inspect** and drag across the animal to turn it. The turn buttons
move the camera in 22.5° steps. Choose **Reset view** to return to the
starting angle. Try the swatches for Original, Ashen, Snow, Woodland Dapple
and Ember Stripes. **Apply coat** saves the choice for this animal and
shows it to other players. Browsing leaves the saved coat alone. Changing
your coat while riding preserves movement and endurance.

Choose **Ride** to call the selected animal. By default **R** mounts or
dismounts and **Space** toggles fast movement. Normal travel is 1.5 times
running speed and fast travel is twice running speed.

## Fighting from the saddle

Ride toward an opponent and use your usual attack or technique. Once in
range, the rider turns into guard, brings up the weapon and keeps the
mount through hits and misses. With empty hands the rider cues the mount
to strike. The same combat roll resolves the blow. Mounted attacks use
the usual range, damage and cooldowns.

Against a very low creature, watch the animal as well as the rider.
A pony can stamp, a rat can rake with a forepaw and the raptor can kick.
A long spear can reach some targets that a short blade cannot. The rider
can also strike on the move. A running mount keeps its feet for the stride.
The two animations represent one attack. Neither gives an extra hit.

For a closer look at the other side of the exchange, see
[creature movement and combat](creature-presentation.md).

A melee fight interrupts a call and pauses endurance recovery. If you get
off during a fight, wait for it to end before calling again. Death,
immobilization, a restricted area or an activity that requires standing
on the ground can still end the ride.

Mounted melee requires an updated client and server. The client advertises
`mounted_melee_v1`. Older combinations can still dismount at combat entry.
See the [offline combat viewer and local tests](moor-pony-testing.md#review-combat-offline).

## Giant Rat

The Giant Rat has its own riding model, a 2,048-pixel coat texture and a
34-joint skeleton. Look for independent ears, whiskered cheeks, incisors
and a tail that follows the hips through the stride. The small wild rat
keeps its own model. A rider who already owns the mount can use the same
selection and saved coat.

For an offline comparison of rest, walk, trot and gallop, open the
six views with the Godot 4.7.2 executable in `$godot`. Press **Space**
to pause and **R** to restart. The second command tests the equipped
model in the game runtime.

```powershell
& $godot --path godot-client --windowed --resolution 1500x1000 res://src/dev/giant_rat_mount_showcase.tscn
& $godot --headless --path godot-client --script res://tests/test_giant_rat_mount_draft.gd
```

The [model record](../eloria-assets/source/mounts/giant_rat/source.json)
lists the four clips, fit procedure and Blender import check. The elbow,
paw and neck actions are applied over the current pose at runtime. Recheck
them with the [combat viewer](moor-pony-testing.md#review-combat-offline)
after any change to the proportions or the saddle.

## Adding textures or palettes

`godot-client/data/mounts/coats.json` defines palette, pattern and optional
replacement albedo textures. `mountOverrides` can customize a preset for one
mount. An example override follows.

```json
{
  "snow": {
    "colour": "e4dfd1",
    "strength": 0.0,
    "pattern": 0,
    "textures": {
      "material": "res://assets/mount-coats/example-albedo.png"
    }
  }
}
```

This example path is illustrative. Add the actual texture to the repository
and use the imported material's resource name as the key. A strength of zero
shows the replacement's own colors. Keep existing UVs and normal/roughness/
metallic maps aligned. Unrelated source actors and their materials are shared
and must remain unchanged. New appearance IDs must be added to both client
`mount_coats.gd` and server `mounts.COATS` before players can save them.

Only stable IDs travel over the network. The server validates ownership and
appearance IDs and persists per-mount choices in `mount_profiles.coats`. The
store automatically upgrades existing tables without resetting selection or
endurance. Full and delta mount rows include `coat_id`. An owner's row also
includes `mount_coats`. Older clients ignore the extra coat field and receive
only mount species their capabilities support. An older server leaves Apply
coat disabled. The new client advertises `wild_mounts_v1` and `mount_coats_v1`
alongside the existing riding and selection capabilities.

`mount_coat_visual.gd` builds per-instance masked surfaces, retaining vertex
positions, UVs, skin, eight influences, morphs and LODs. It excludes borrowed
tack and protects head/saddle ownership where configured. Rest coordinates
in a custom vertex attribute keep patterns attached through animation. The
original texture's dark markings remain visible. The `regions` entries in
`coats.json` set the pattern scale and protected areas for each animal.
`originalSwatches` supplies the two colours shown in the picker. Switching
back to Original retains the fitted tack, eye detail and foot corrections.

Focused checks are `test_mount_coats.gd`, `test_mounts_window.gd` and
`test_mounted_actions.gd -- --mount=<id>`. Native rider and coat captures use
`tests/integration/rendered_wild_mounts.gd` with `--video` or `--coats`.
