# Motion and effects in Rabbit Lands

The [combat presentation guide](combat-presentation.md) covers the event and
animation pipeline. This page describes how to review and extend its effects.

## In the game

Open **Spells & Techniques**, select an entry on the **Magic** or
**Techniques** tab and press **Preview**. The character animation replaces
the list while costs and requirements stay visible. Use **Pause** to examine
a pose, **Replay** to start again and **Back to list** to choose another
action. On the Magic tab, changing power starts a fresh cast. The preview
does not spend resources or activate an ability.

The two tabs share a pair of local actors in isolated viewports. A hidden
preview stops updating. The opponent reacts when a damaging spell or
strike arrives. For drains, the reaction starts when the energy leaves the
opponent. Healing does not trigger a flinch. Replay and tab changes clear
the queued reaction and reset the opponent's equipment.

When aiming at a target or location, watch the spell color gather around
the raised hands. Select a location early or wait through a few loops.
Both releases should start from the pose on screen. Cancelling lowers
the hands and fades the light. If combat starts or ends while aiming, the
player changes stance after the spell. A new action can interrupt the
half-second step.

Step Back shows an incoming cut and a dodge. Fighting Retreat holds a
defensive stance. Riposte answers an incoming attack, and the two-weapon
Flurry demonstration shows three successive strikes. The preview alone
reconstructs travel for the dodge. Live movement follows the server.

Lunge and Keep at Bay draw the spear back past the hip, then drive the
point forward as the leading foot lands. The preview places the opponent
at spear range. Charge leaves guard, tucks a leg in flight and returns to
the same stance on landing. The landing and strike are separate events.

With a sword equipped, watch the forehand rise across the body and the
backhand return from the opposite side. Try a round shield to check the
space between the rim and blade. Each ordinary attack has one contact.
On a Human, try an off-hand sword by itself, then equip a primary weapon
during the swing. The trail should follow the left blade first, clear on
the switch and follow the primary blade on the next cut.

On short screens the same controls are available without the thumbnail.

## Offline review

Run from the repository root after the Godot import. The showcases use the
same rigs, materials and presentation code as the client.

```sh
godot --path godot-client res://src/dev/spell_exchange_showcase.tscn
godot --path godot-client res://src/dev/spell_power_showcase.tscn
godot --path godot-client res://src/dev/technique_showcase.tscn
```

Pause the exchange with Space, then restart with R. Look for a clean gap
between gathering and impact. Ether and life drain return to the caster.
On the technique stage, replay a single cut, a flurry and a counter. Check
that the trail follows the held item and a flash coincides with contact.

## Authoring an action

- Add a visual ID to the appropriate list in `SpellAnimationLibrary.PROFILES`.
  A new gesture needs three poses in `spell_gesture.gd` for preparation,
  release and follow-through. Wrist targets are fractions of reach from
  the shoulder. The keys also set chest angles and palm bend. Single-hand
  launches use `LEAD_HAND`. The release marker is 0.45 s for offensive
  and defensive casts and 0.48 s for healing actions.
- `action_stance.gd` bakes weight transfer and knee motion into the clips.
  The Universal importer restores constant channels after creating technique
  clips. If the shared rig changes, compare its leg offsets and root rotation
  with the guard defaults before checking foot placement. To check a change
  of stance, play a targeting loop, change combat state and cancel. Look
  for one boot planted while the other lifts, then a clean return to idle.
- For a stepping strike, add the lead foot and hip displacement at contact
  to `STRIDES`. Start the recipe on `Fighting_Idle`. The last two segments
  carry the weapon past contact and back to guard. The supporting boot
  should stay put and both toes should clear the ground on the return.
- Lunge and Keep at Bay use the arm solver in `action_arm.gd`. Check the
  spear at 0.25 s, then scrub back to make sure the shaft clears the knee.
- Check Shield Bash at 0.30 s. The grip, leading edge and lit rim should
  move together. The shield center and normal are defined in left-hand
  space in `technique_animation_library.gd`. Unarmed parries have a
  separate guard effect.

## Timing and geometry

- The server owns spell release, flight, hits and area radii. The hand
  animation and untimed fallback use the same clip marker in
  `SpellPresentation`. Harvest events skip the cast.
- The hand trails follow animation time through channel entry, loops,
  release and cancellation. `CombatEffectMesh.orbit` tapers each trail
  behind the moving tip. Higher power lengthens the sparks faster than
  it widens them. When a layer fades, skip its geometry for the rest of
  the recovery. Shield builds a hexagon on the forward hand. A ward
  opens six arcs between the palms. Both pulse on the release marker.
- Both native and scripted impact geometry use `WorldEffect3D`'s clock.
  The extra strokes in `spell_accent.gdshader` take their phase from that
  clock, so pausing the showcase also freezes the pattern. Each impact has
  its own material. The indexed strip meshes are shared.
- To add a shape, assign the visual ID a lane count and subdivision count
  in `spell_accent.gd`, then define the path and half width in `stroke`.
  Keep each mesh at or below 256 segments and check it from above. Unknown
  IDs retain the generic cue. Low quality skips this extra surface.
- Technique clips sample the shipped rig. The optional fifth field of a
  recipe segment sets the incoming blend in seconds. Use zero when two
  segments share the same boundary pose. Check the posed contact frame
  against `TechniquePresentation.contact_delay` after a timing change.
- A live trail retains up to 12 recent samples, dropping old samples after
  115 ms. Detached previews can use the analytic swing. A miss can show
  the swing but never the hit flash.

## Weather and light

Rain and sand follow projected wind. Snow and ash tumble as they fall. The
particle setting leaves a still fire at each server tile when motion is off.
With particles on, each plume samples a local volume 5, 8 or 12 times at
Low, Medium or High. The existing nearest-fire light limits still apply.

Maps with a map-wide `environment.presentation.mist` entry gain one batch
of drifting motes. Density, daylight and weather control their visibility.
Heavy weather, Low quality and the particle switch suppress the field.
A declaration with zones needs its own placement data and stays untouched.

## Checks

```sh
godot --headless --path godot-client --script res://tests/test_action_motion.gd
godot --headless --path godot-client --script res://tests/test_magic_casting_prototype.gd
godot --headless --path godot-client --script res://tests/test_effect_motion.gd
godot --headless --path godot-client --script res://tests/test_spell_visual_material.gd
godot --headless --path godot-client --script res://tests/test_technique_presentation.gd
godot --path godot-client --script res://tests/integration/rendered_spell_previews.gd
godot --path godot-client --script res://tests/integration/rendered_world_effects.gd
godot --path godot-client --rendering-method gl_compatibility --script res://tests/integration/rendered_weather.gd
```

Set `ELORIA_ARTIFACT_DIR` to a private output directory for each rendered
run. Repeat weather with `--rendering-method forward_plus` to compare the
fire volume, cinders and precipitation on the other renderer.

## Visual references

The Godot shaders use original geometry and materials. These studies in
[octopus7's Rustlab](https://github.com/octopus7/rustlab) informed the
motion and silhouettes. No Rustlab runtime or external textures are required.

| Reference | Detail to look for |
| --- | --- |
| [Fireball](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/fireball/effect.wgsl) and [Campfire](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/campfire/effect.wgsl) | A compact bright core, a trailing wake and cooler flame edges |
| [Frost Nova](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/frost-nova/effect.wgsl) and [Diamond Dust](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/diamond-dust/effect.wgsl) | Branches spreading from six rays and rotating flakes |
| [Vital Helix](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/vital-helix/effect.wgsl) and [Clover Cure](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/clover-cure/effect.wgsl) | Paired rising strands and opening leaves |
| [Poison Nova](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/poison-nova/effect.wgsl) and [Counterspell](https://github.com/octopus7/rustlab/blob/main/sfxlab/effects/counterspell/effect.wgsl) | An outward pulse and contrasting inward spirals |

<details>
<summary>Rustlab license and credit</summary>

```text
MIT License

Copyright (c) 2026 octopus7

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

</details>
