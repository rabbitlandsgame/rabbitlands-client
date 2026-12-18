# Combat, spellcasting and archery presentation

Run `godot --path godot-client res://src/dev/combat_showcase.tscn` for an offline,
looping review on production player rigs. Space pauses and R restarts. The
showcase includes channeling, aggressive casting, a defensive ward, healing,
bow draw/hold/release, and alternating sword cuts.

For spell impacts, technique trails, weather and fire, see the
[motion and effects guide](effect-motion.md).

## Animation and event integration

`data/animations/luminous.json` exposes `cast_channel_enter`, `cast_channel`,
`cast_aggressive`, `cast_defensive`, `heal`, `cast_exit`, `ranged_draw`,
`ranged_hold`, `ranged_attack`, `attack_primary`, `attack_secondary`, and `defend`.
The existing `cast` action remains an alias for aggressive casting.

`CombatAnimationLibrary` composes and retimes the existing native skeletal
poses into the player actions. A hit bends the upper body away from contact
while both feet stay in the player's relaxed or fighting stance. A new
hit can restart the reaction before it finishes. Casts and strikes recover
to idle or combat idle. Channeling and bow hold loop. Draw enters hold
automatically. Movement and death can interrupt. A location prompt
starts channeling. An actor prompt waits for the recipient to be chosen.
Remote casters use the existing special-effect IDs. Harvest effects skip
the casting action. Damage, hit/miss decisions and cast timing remain server-owned.

The importer supplies a bone-rest RESET animation and deterministic blending.
This removes inherited root rotation during crossfades. Cache signatures include
bone rests so differently proportioned rigs do not share an incorrect reset.
Actor command sequences distinguish a new strike from a health/equipment update
that merely restates the previous command.

New melee strikes and hit reactions preserve their transition blends. Repeating
the same clip starts a new clock through a per-actor animation alias, so a fresh
event neither resumes an old swing nor snaps to its first pose. The shared
animation resources remain immutable. Unarmed players use left and right jabs.
Equipping a main-hand weapon restores the sword cuts. Equipment changes are
applied before choosing the strike from the same actor packet.

On a Human rig, the jab follows the original footwork and elbow bend. The
lower back, chest, and neck share the turn so the eyes stay on the opponent.
The knuckles line up with the forearm at contact. The fingers curl into
the palm and the thumb folds over them. Weapon clips draw from the original
guard so a closed fist never overrides the grip on a handle.

The standard sword clips use one interval of each native combination. Each
crosses the target at 0.35 seconds and returns to guard in 0.82 or 0.86 seconds.
The Human library keeps these clips separate. A Human cut takes 1.06
seconds and reaches contact at 0.35 seconds. A lone left-hand weapon uses
left-hand cuts. With two weapons the right forehand alternates with a left
backhand. The trail follows the striking hand even on a repeated attack.
Replacing its blade stops the trail until the next stroke. A weapon swap
on the other side of a paired attack leaves the active trail alone.

An armed Human's Flurry joins two opposing cuts over a planted guard,
using the original combination duration. The left weapon leads the
first combination when both hands carry a blade. Unarmed Flurry keeps
the original spinning clips. The shield follows the left forearm and
gives at the elbow as the weapon rises. Quick changes of pace blend out
of the swing at its previous rate while the legs match the new travel
speed. The contact markers control presentation. The server decides hits.

The confirmed melee opponent or ranged aim target wears a coral ground ring and
an overhead pointer, independently of clicked selection and banner visibility.
Clicked tentative targets wear a yellow circle with black inner and outer
borders. It uses the same footprint, size and thickness rules as the active
target's red circle. Both rings follow the
terrain and update with footprint changes; map cameras exclude both cues.
Combat end, target changes and death clear the combat cue.

The yellow circle hides while the same actor is the confirmed combat or aiming
target. The selection remains recorded, so its yellow circle returns when the
active cue clears. Selecting another actor during combat shows its tentative
circle separately.
The overhead triangle is 50% larger by default. Settings → Banners → Target
markers offers independent size, thickness and color controls for all three
shapes (triangle thickness adjusts its outline), plus a reset button. Changes
apply immediately to existing and future actors and persist locally under
`[target_markers]`. Size and thickness use percentages of the default appearance;
only the drawing changes, while footprint, picking and gameplay stay stable.
The tentative circle retains the former `square_*` preference keys so existing
player size, thickness and color choices continue to load.

Settings → Banners → Creature banners has separate **Normal play** and
**Instance mode** choices. Each has a visibility switch and independent
switches for names, health bars, health values, status effect icons and the
banner background. These apply to ordinary creatures, summons and invasion
creatures. Normal play starts with all parts enabled; instance mode starts
with creature banners hidden. The character banner's Instance Mode switch
selects which set applies, and leaving it restores the normal choices.
Preferences apply immediately, survive actor updates and save locally under
`[creature_banners]`. The Graphics name-distance setting still controls range.
During combat the active opponent's banner takes priority over overlapping
secondary enemy banners. Other enemies regain their names and health when
there is room. Outside combat creature banners retain their ordinary overlap
behavior. Visible player banners retain their space, and your own resource
panel moves clear of the opponent's banner when needed. Explicit visibility
and content choices still apply to the opponent. Hidden NPC/player banners
do not reserve invisible screen space.
At the edge of another banner, a visible block hides on actual overlap and an
overlap-hidden block returns once six render pixels clear. This small gap keeps
names and health bars steady during slight camera movement; range, wall and
visibility rules still apply immediately.

Creature imports specify `visualBacksetMetres` in gameplay meters after import
scaling, before runtime small-creature enlargement and server actor scale.
The 2026-10-19 expansion applies measured setbacks to 76 pronounced projections
and 28 smaller projections, alongside the three existing wolf adjustments.
Their leading resting surfaces sit near the front footprint edge at the current
species scale. For example, Red Fox uses 0.132 m: its 2× small-creature boost
and 2× species scale produce a 0.528 m visible setback. Values must account for
both multipliers. The offset follows facing and applies only to the visual
root: server positions, footprint centres and picking remain stable. Native
meshes, skin, bone animation, stride settings and hit timing are preserved.

Saddle bones on Moor Pony, Golden Plains Horse and Crystalback Tortoise carry
the rider and reins with the offset; dismount restores the original player
visual transform. Placement does not extend an
attack's authored reach. The short attack reach on Crystal Wing Griffin and
Jadefeather Raptor is recorded separately for animation review.

## Assets and visual effects

The Amberwood longbow, Sunmane recurve, Amberwood branch bowblade, folding
crescent bow and living vine bow (visuals 164, 165, 170, 183 and 188) use
the same two-handed draw. Each bends along its own limbs. The handle stays
in the left hand, and the drawing fingers supply the release position.
The nocked arrow rides the shelf until release. A character entering view
mid-shot can raise the bow or follow through without replaying the draw.
The [model archive](procedural-model-archive.md) records the retired props.

Humans raise crossbows (139, 166, 167) and hand cannons (168, 185)
in both hands. The support hand follows the fore-end through the lift and
recoil. The trigger finger pulls through at release. The crossbow limbs
unload, cock again and accept a fresh bolt as the weapon comes down. An
interruption resets the trigger and the loaded state.

The projectile's bright tip and tapered trail follow a shallow arc. A bow
shot starts at the posed nock. A bolt starts at the end of its own rail or
barrel, with the projectile length scaled to the shooter. Flight duration
varies with distance. Ground shots end near the surface and aimed shots end
at chest height.

Hand cues follow animation time. Equipped blades leave a short, curved
trail. A landed strike adds a flash at the contact marker. Casting gathers
light around the hands, then releases it into the flight or local effect.
See [Motion and effects](effect-motion.md) for the in-book controls, quality
settings and how to check these cues against the clips.

### Caster-to-target spell exchanges

Targeted magic uses a moving luminous core and short, tapered trails. A soft procedural shader
provides radial cores and feathered ribbon edges in the Compatibility renderer.
Flights gather at the posed hands, release with the casting gesture, follow the
target's chest, then trigger the contact flash, particles and ground runes on
arrival. Flight lasts 0.22–0.62 seconds by distance; the trail dissolves over
0.24 seconds and the impact fades over 1.1 seconds. This is presentation timing;
server damage and spell outcomes are unchanged.

Effect 2 uses an ember core and a focused wake, effect 0 uses winding venom,
effect 1 uses arcing healing wisps, and effect 10 returns braided mana energy
from the target to the caster. The new spellbook gives Magic Bolt (83), Frost Bolt (84), Radiation Bolt (85)
and Life Drain (86) distinct trails; life drain returns from target to caster. Self
casts and events without a second actor keep their local effects.

Endpoints use weak actor references and retain their last valid positions if an
actor disappears. Once released, a trail does not drag behind a moving caster.
Flight geometry is analytic and bounded (28 segments per strand), so its shape
does not depend on frame rate or accumulate an unbounded particle history.

Run `godot --path godot-client res://src/dev/spell_exchange_showcase.tscn` to
review all four exchanges on player rigs. Space pauses and R restarts.
`tests/integration/rendered_spell_exchanges.gd` captures gathering, flight,
contact and dissolution. Set `ELORIA_RECORD_SPELLS=1` to also capture 30 fps
frames for a movie; `ELORIA_ARTIFACT_DIR` chooses the output directory.

### Power tiers

Visual intensity follows the **invested spell power (P1–P10)** from the magic
system, including its existing Magic skill and nexus gates. It does not infer a
remote caster's investment from the local power selector or damage numbers.
P1 retains the base appearance. P1–P5 rise to the former maximum: 1.9× core
size, 1.63× rune radius, 2.08× particles and 1.27× color intensity. P6–P10
follow a steeper curve, reaching 4.2× core/trail/hand-spark size, 2.2× rune
radius, 4.5× particles (144 impact particles maximum) and 2.7× color intensity.
P10 more than doubles the former maximum's core size, brightness and particle
count. Spatial spread grows more slowly to keep the effect concentrated.
Actor size, skeletal animation speed, flight trajectory and arrival timing stay
constant. Power is retained when channel entry becomes its sustained loop and
reset for a different action.

The `spell_visuals_v1` capability adds the actual cast power to spell results and
world effects. The server sends each observer one version of the event; older
clients receive the original packet. Legacy events received by the new client
use P1. Both client and server changes must be installed for live power-aware
effects. The client preserves the selected power while targeting; the server validates
and spends it only after resolving the target,
even if preferences change before target selection. Command/hotkey casts use
the same presentation path, including self, target and ally delivery.

Run `res://src/dev/spell_power_showcase.tscn` for a P1/P5/P8/P10 comparison.
Set `ELORIA_COMPARE_SPELL_POWER=1` when running the rendered spell exchange test
to capture that comparison instead of the four spell families.

## Spell families and utility casting

`SpellAnimationLibrary` builds 22 gestures for 33 spell visuals from the
rig's aggressive, defensive and healing clips. Fire uses a two-handed push.
Magic Bolt and Frost Bolt leave the left palm. Poison sweeps low and
Disrupt thrusts forward with the right hand. Drains pull toward the chest.
Healing lifts both hands. Conceal draws a veil down while Reveal lifts it.
Accuracy narrows a sight over one hand and Imbue winds light between both.

Targeting uses the spell book's visual ID or the one sent with the
location prompt. The channel keeps that color through the hold and
cancellation. An unknown spell uses the default blue light.

The client prepares a gesture when an actor first needs it. Actors with
the same source clips and stance can share the pose. Each one starts a
targeted release or cancellation from its own current hand positions.
The feet stay planted even if combat starts or ends during a cast. Once
the cast finishes, a standing player takes two steps into the new stance.
Movement can interrupt either step. Seated and mounted casts keep their
own support poses. See [Motion and effects](effect-motion.md) for timing
and checks.

Individual wards use distinct magic shells, heat wisps, frost rays and radiation
orbits. Elemental Ward combines three colored arcs. Dispel sends cleansing
sparks outward; Transmute raises golden coin rings; Recall forms a layered
portal. Area spells add expanding waves at the selected ground location.
Power increases detail and intensity without changing the selected area.

The spell variants use one shared catalogue. The spellbook filters by name,
effect, damage type and scope. `magic_selection.gd` captures the chosen power
and routes actor, area, inventory and portal selections through request 202.
Server state 212 supplies inventory conversion quotes, portal choices and area
pulses. Inventory casts include durable instance identity where applicable.
The encyclopedia generates its spell entries from this same catalogue.

Set `ELORIA_SPELL_FAMILY_PAGE=1` when rendering spell exchanges for the four new
combat trails, or `2` for Elemental Ward, Dispel, Transmute and Recall. The UI
integration test `tests/test_magic_book_ui.gd` exercises production packet
handling, power capture, utility choices, search filters and area effects.

## Verification

```sh
godot --headless --path godot-client --script res://tests/test_combat_presentation.gd
godot --headless --path godot-client --script res://tests/test_combat_readability.gd
godot --headless --path godot-client --script res://tests/test_target_marker_settings.gd
godot --headless --path godot-client --script res://tests/test_mount_visual_backset.gd
godot --headless --path godot-client --script res://tests/test_mount_visual_backset.gd -- --horse
godot --headless --path godot-client --script res://tests/test_mount_visual_backset.gd -- --tortoise
godot --headless --path godot-client --script res://tests/test_spell_flights.gd
godot --headless --path godot-client --script res://tests/test_animation_looping.gd
godot --headless --path godot-client --script res://tests/test_animation_gate.gd
python godot-client/tests/test_held_props.py -v
godot --path godot-client --rendering-method gl_compatibility --script res://tests/integration/rendered_combat_showcase.gd
godot --path godot-client --rendering-method gl_compatibility --script res://tests/integration/rendered_combat_readability.gd
godot --path godot-client --rendering-method gl_compatibility --script res://tests/integration/rendered_target_markers.gd
godot --path godot-client --rendering-method gl_compatibility --script res://tests/integration/rendered_world_effects.gd
godot --path godot-client --rendering-method gl_compatibility --script res://tests/integration/rendered_spell_exchanges.gd
```

The combat test exercises all 16 creation rigs, transition recovery, interruption,
full-draw arrow clearance, bow alignment after crossfades, nock attachment,
bolt release positions and lengths, command replay, spell-result and aim packets, and grounded projectile endpoints.
The showcase capture writes `godot-client/test-artifacts/combat/combat-showcase.png`
by default. Set `ELORIA_ARTIFACT_DIR` to select a different output directory.
The existing world-effects integration exercises the production main scene and
real reduced packet fixtures. CI runs the new headless combat test.

Local validation also found an existing failure in `test_protocol.gd`: its
locomotion assertion requires walk/run facing offsets above 15 degrees while
the existing checked-in map sets both to zero. This change preserves those
locomotion settings.

Power verification covers tier growth, bounded particle counts, unchanged
trajectories/timing, channel transitions, actual power in the production packet
path, and legacy decoding. Server checks in `tests/test_spell_visuals.py` cover
mixed-capability observers, self/ally casts, rejected casts and a preference
change during target selection. The focused server power/visual tests pass;
the broader existing protocol suite has unrelated equipment-catalog and
incomplete inventory/trade/food fixtures.
