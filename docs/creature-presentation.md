# Creature movement and combat

A rabbit folds before it bounds. A giant wasp tips its shell and brings the
sting under its body. The crystal automaton keeps its feet on the ground
while the rings turn over the front legs. Watch the approach and the return
to guard as well as the moment of contact. A hit or miss still comes from
the server. A lunge does not move a creature to another tile.

## What to look for

| Encounter | Watch at full speed | Pause near contact |
| --- | --- | --- |
| River otter, red fox or rabbit | The forequarters lift before the hind feet come through | The body reaches out over the front paws |
| Cobra or walrus | The neck follows the head through a strike, or the flippers pull the body forward | The cobra's neck curves behind the head and the walrus's tusks clear the ground |
| Giant centipede | The wave of steps travels down both sides | Several pairs of feet still carry the body |
| Sapling sprite | The body winds up before the arms sweep | Elbows and leaves keep their shape through the turn |
| Arcane crystal automaton | The leg joints carry the rotating mechanism | Each crystal plate moves as a rigid piece |
| Skeleton, gnoll or ogre | The hand or weapon leads the swing | The front foot takes the weight and the other side balances the body |
| Rider and low creature | The mount can stamp, rake or bite while the rider braces | The two actors use the same space without leaving their own tiles |

Try a second swing before the first one settles. Then approach from a
corner, take a hit partway through an attack and move away. With several
animals together, their heads, ears and tails should move at different
times. Compare the same animal up close and at a distance. A distant
actor may use fewer frames. It should still finish the strike and recover.

For a local opponent, use the [Landfall melee check](moor-pony-testing.md#fight-from-the-saddle).
The [mount guide](mount-appearances.md#fighting-from-the-saddle) covers
the rider's controls and when the animal can deliver the attack.

## How the poses are built

* [Creature placement](../godot-client/src/actors/creature_placement.gd)
  identifies the wild model. Riding models use a separate path. A wild rat
  and the Giant Rat mount can appear together. The mount has its own model,
  seat and movement clips.
* [Gesture profiles](../godot-client/src/actors/creature_gestures.gd)
  select the habit and the actual head, balance and paired joints for
  each rig. [Creature motion](../godot-client/src/actors/creature_motion.gd)
  advances on the actor's animation clock. A parked actor holds its pose.
  Cinematics keep control of their own clips.
* [Creature stance](../godot-client/src/actors/creature_stance.gd) builds
  local actions in the `stance` library. The original imported animation
  library stays available. A guard can start from a grounded frame in the
  creature's attack. Short bounds, claw strikes, rolls, wing beats and
  flipper strokes use different joints and timing. A fitted mesh keeps
  its material, skinning and corrective shapes. Where the original rig
  cannot move the visible pieces independently, the fitted version adds
  joints to the actor.
* [The transition](../godot-client/src/actors/creature_transition.gd)
  begins at the visible pose, including a previous blend interrupted by a
  new action. It interpolates rotations in model space and translations
  along the local chain. Supported limbs follow the pose through the
  change. Check knees, nearby skin, weapon grips and ground contact
  together.
* [The approach](../godot-client/src/actors/creature_approach.gd) measures
  the room between the creature and the visible mount. A creature can
  shorten its forward movement or bend a reaching arm when the rider
  presents a flank. A contact cue applies to a single action. Creature
  size and occupied tiles also matter. Position, attack range and damage
  remain under game control.

## Check a change

Run these from the root of an imported client worktree with `$godot` set
to the supported Godot 4.7.2 executable. Omit `-- --all` to start with
the smaller selection in either of the first two checks.

```powershell
& $godot --headless --fixed-fps 60 --path godot-client --script res://tests/test_creature_motion.gd -- --all
& $godot --headless --fixed-fps 60 --path godot-client --script res://tests/test_creature_approach.gd -- --all
& $godot --headless --path godot-client --script res://tests/test_streamed_creature_contact.gd
```

When adding a rig, inspect which vertices move with each proposed joint.
Verify the original guard, attack and pain clips before choosing a support
chain. Keep the contact point and the costume or ornament that hangs from
it distinct. A long plume can be farther forward than a claw. Measure the
posed surface at full speed and through an interruption, from both sides
of the mount. Check that a second copy of the same animal retains its own
timing and that disabling the motion releases its pose.
