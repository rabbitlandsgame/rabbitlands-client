# Human equipment fit

The two playable Human bodies share a 77-joint rest pose. Keep the joint order,
inverse bind matrices, item IDs and socket conventions intact when fitting a
piece. The client reads native GLBs directly. Follow the
[asset authoring guide](asset-authoring.md) for local sources, staging and
import guards.

## Rebuilding a piece

Use the original GLBs from client commit `25fc16ae` as inputs. Paths below are
relative to `godot-client/assets/actors/native` in that revision. Stage the
inputs in an ignored working directory. The scripts in `eloria-assets/tools`
check their sources and write to fresh destinations. Run them with Python,
NumPy, SciPy, OpenCV and Pillow. Keep receipts beside the staged outputs.

| Tool and positional arguments | Source and output |
| --- | --- |
| `fit_human_wardrobe.py source stage` | Put `races/luminous_male.glb`, `races/luminous_female.glb` and the [fitted collar](animated-neckline.md) in `source` under their original filenames. The collar input is `luminous_female_shirt.glb`. The two output shirt files contain the base clothing cuts and the fitted hands. |
| `fit_human_helms.py source stage` | Supply the `equipment/variants` directory. Both Human variants of ten helms retain their texture paths and head sockets. The Leather Helm's tapered nose guard rests over the bridge and leaves the tip clear. |
| `fit_acolyte_pendant.py source output` | Run once per body with the corresponding `equipment/variants/human_*/arcane_ethereal_circlet_07.glb`. Only the jewel changes. |
| `fit_human_legguards.py source donor stage` | Use `equipment/variants` and the earlier local `human2` fit's `out` directory with `luminous_male` and `luminous_female` subdirectories. The donor supplies missing face connections between existing UV corners. The runtime GLBs are self-contained with their existing material references. |
| `fit_human_lower_gear.py source donor stage` | Supply `equipment/variants` with its adjacent texture directory. The donor is the original `Sunmane_Steppe_Legwear_Concept_Sheet__r01_c03.glb`. The tool checks the geometry and atlas digests before staging 24 boot and legwear variants and a receipt. |
| `fit_human_torsos.py source donor stage` | Use `equipment/variants` with the two Laced Field Tunic atlases at their relative texture paths. The donor is the local `meshy-armor-individual-glb` folder containing the original Riveted Jerkin, Laced Field Tunic and Tattered Blue Shirt. The tool checks all input digests and writes 128 GLBs and a receipt to a new directory. |
| `fit_weapon_grips.py source stage` | Use the original `equipment` folder. The tool fits 75 weapons, including the five stocks. It also fits the five trigger levers and builds two release shapes on each of the three crossbows. The offhand sockets use 32 of the 75 models. Rebuild the spear before fitting the quiver arrow. |
| `fit_ranger_bows.py source output` | Run on each original bow in `equipment` (visuals 164, 165, 170, 183 and 188). Check the printed notch coordinates against `RangerBow3D` when changing limb geometry. |
| `fit_quiver_arrow.py output` | Reads the Basic Quiver and Militia Short Spear from this checkout. The fitted shaft, feathers and point share one surface in `equipment/quiver_arrow.glb`. |

## How pieces meet

The shirt and pants share their waist edges with the belt. The fabric
and leather charts use the first UV set and keep the original coordinates
in the second. Leather alpha marks the brass for the detail layer. The
material remains opaque. The independent belt takes the boot dye.

`FittedHumanWardrobe` supplies meshes on the existing skin. A boot swap can
expose the full calf, narrow a cuff or tuck the cloth behind a shin plate.
The two fit shapes belong to the equipment state. Keep them out of the
animation reset tracks. Knee-length legguards use a longer shirt hem and
keep the leather belt above the hip plates.

The eight plate boots have rolled openings. The rim rides with the shin,
the heel follows the foot and the forefoot bends with the toe. The two
linings keep their floating-point weights. Check ground contact on the
first step as well as at full speed. For the Cavalry Leggings, only restore
missing connections between matching texture corners on the same leg.
The front folds of the Herald Leggings overlap. Each follows its own
thigh and shares the buckle's movement at the top. A third, recessed
pleat hides the back seam when the stride opens the skirt.

`human_boot_fit.gd` gathers full-length pants into the opening after the
waist fit. Measure each opening across the shaft, below any shield or
raised trim. The heights are in centimeters in the shared rest pose. A
zero height leaves the ankle cut alone. The outer mesh keeps its UVs,
weights and levels of detail. Adjust the lining through its calf, foot
and toe binds. On a swap, start with the original mesh and skin, then
let the cape measure the finished pair. Repeat with only one slot filled,
both slots empty and the character preview paused.

The wardrobe fitter uses `fit_human_hands.py` to cut the wrist and
fit the palm, thumb web, four fingers and nails. The `fitted_skin` surface
carries a matching ring at the forearm. The shader reads its original
position and UVs so nail beds, creases and knuckles follow each digit.
`fit_human_forearms.py` uses the same ring on short sleeves. Longer sleeves
narrow toward the wrist and end above the bend. The cuff and lining use
the same falloff into the elbow. The woven edge on the starting shirt
wraps the wrist through the bend. The edge shares the wrist's turn so
the shirt covers the skin underneath as the hand turns out.

The armor fitter uses `human_torso_idle.json` to preserve the silhouettes
of the original pieces as the arms lower. The table stores the 3 × 4
skinning transforms of the upper body in the frame of the upper spine,
averaged over four evenly spaced samples of `Idle_Subtle`. It includes
the inverse bind transforms. The fitter redistributes the shoulder and
elbow weights, then solves for each vertex in bind space. Matching corners
of a UV seam still meet when the body moves.

On the six short-sleeved tops, the lining and exposed forearm use the same
elbow weights. The two surfaces keep only their own triangles. Identical
corners share one vertex, including all normal, UV and weight data, while
the triangle order stays fixed for the lining masks. The skin surface
inherits the character's hand material. An open collar continues the neck
rim under the garment, excluding two loose patches on the shared male body.

The rig uses the wrist frame for each hand. The index, middle, ring and
little fingers each close to the width of their section of the handle.
The thumb closes around the index finger on the shield loop and weapon
grips. The quarterstaff, bow and trigger grips have their own thumb poses.
`human_grip.gd` also rolls wide guards, chains and rings away from the sleeve.
A single pivot through the palm keeps the weapon seated when the elbow
opens for a long haft. The 20 shield meshes have different rim depths and
attachment points. `human_shield_grip.gd` shares one leather loop between
them. Its center stays round as the leather bends from the ferrules to the
boss. Check the top edge of the shield against the cuff on a backswing.

`human_two_hand_pose.gd` places each palm at a fixed distance along the
same shaft. The sword, heavy hammer, spear and short haft paths drive the
right grip and both elbow angles. The arms reach those points with the
original upper arm and forearm lengths. A grip moves with the breathing
and stride cycles and follows both contact times of a flurry. The rear
blade of a double-ended weapon needs extra room on the return stroke.
When checking a new grip, interrupt both cuts halfway through, swap the
torso, and watch the left hand as the character starts running.

The on-foot bow pose follows the animated shoulders and aims through the
hands. The prop uses the same draw distance to bend the limbs, place the
string and seat the arrow. After a retarget or a skipped draw, the hands
move into position before the arrow appears. The index and middle fingers
straddle the shaft. The wrist follows the draw, and the forearm turns the
handle clear of the cuff on release. Combat presentation still supplies
release and contact events. The expression layer follows the action clock
and respects speech and portrait holds.

`human_bolt_pose.gd` defines the rail and barrel frames for three crossbows
and two hand cannons. The first two angles describe the top of each stock
and the angle between the rail and the longest axis of the grip. The next
point is the bolt tip or muzzle. Each hand has its own position, rotation,
and finger closure. Check the index finger on the trigger, the support
palm under the fore-end, and both cuffs on thick sleeves. The release
point comes from the hand after posing, before the skeleton restores its
animation tracks.

The stock has its own trigger clearance and reach on each body. The three
crossbows (139, 166, 167) also have two mesh targets. `Empty` hides the
bolt inside the stock. `Fired` keeps it hidden and rotates the spring arms and
hardware about the two roots. On release the bolt leaves the rail, the arms
snap forward, then the stock returns to empty before a fresh bolt appears.
The weights always sum to at most one. Interrupting a shot returns both to
zero. The two cannons (168 and 185) have no exposed projectile or bow arms.
Keep the five stock frames, trigger lever positions and launch points
together when refitting a model.

## First steps and landings

`HumanFootContact` runs on the two Human skeletons after animation mixing
and before the cape. It uses the actor's local floor, which moves with
terrain tilt and body proportions. The imported root, hips, toe tracks,
stride timing and footfall events stay in the animation. A bent knee can
lift the ankle by up to 35 mm while keeping both bone lengths. The ankle
then rolls around the heel, ball and toe. Keep the support distances in
meters relative to the shared rest pose when changing the boot shapes.

When a step interrupts a strike or hit that is still blending in, the
player saves its current joint transforms in one actor-local pose. The
next stride blends from there. A settled strike keeps playing through
its blend. The foot modifier supports the last landing, releases the leg
during the following 60 ms and stays off at rest and in the saddle.

## Fitting the cape

The native cape and motion clips provide the reference cut, material, attachment
and joint order. The game loads the fitted mesh for the current body and chest
item from `godot-client/data/actors/cape_motion/human-fit.bin`. Both Human
bodies have one shirt cut and 64 armor fits, with a separate set for riding.
Packs bypass the cape. Other bodies and missing outfits retain their native fit.

Each fitting keeps the outside, braid, and lining on the same grid. The
lining sits 3.4 mm inside the outer panel. The two tabs turn over the
shoulders separately. On a shirt they are short. Over armor they reach
farther around the collar and spread toward the outside of the chest. The
fitter samples the fabric under three rings of each clasp, including the
rolled braid. It checks both fasteners together for matching height and
support on the wearer. The clasps keep the same anchors and diameter
throughout each motion. A plane below the jaw excludes the chin when
sampling the shoulder. The neck opening clears the turning head even
when the shoulders rise under a tall collar.

The fitter first follows the outline of the shoulders and then checks
the outer fabric and lining against individual triangles of the posed
shirt or armor. The shoulders carry the weight of the cape. A moving
sleeve can pass over a tab, so its contribution to the lift is limited.
At rest the fitter also compares a smoother fold spanning the gap
between raised armor plates. It checks the orientation of both layers
in each fitted pose. The fitter chooses the two clasp positions together
using the fabric surface in all nine on-foot poses. It narrows the sides
below the waist and flares the hem before adding the braid and lining.

Raising a bow can bring a plate under the folded edge at the back of the
neck. The fitter checks the interpolated cloth against each moving arm
and the torso, including the frames between the main fitting samples.
It spreads any remaining lift over neighboring points and checks both
layers for turned edges before placing the clasps.

After the first fitting, the game replays the result on each wearer. The
thickness of a back plate changes how far the cloth can swing as a bow
comes down or the actor bends to pick something up. A second pass measures
the lining in that moving frame. Adjustments along the back carry through
all nine poses. Near the neck the fitter moves nearby folds together and
preserves the arm-specific corrections. Each metal pin follows its own
anchor as a rigid piece. The seated garment keeps its original fitting.

The `RLCAPE08` archive stores a travel shape with eight corrections.
The rig blends the corrections in response to the current pose.

| Movement | Shape changes |
| --- | --- |
| Idle | Settle the shoulder tabs after the arms lower. |
| Swing or deep reach | Lift the shoulder fabric as the arm comes up. |
| Bow | Follow the low and raised positions of the drawing elbow. |
| Crossbow or cannon | Fit the stock, trigger arm, support arm and the crossing movement as both elbows come forward. |

The sum of the eight weights stays at or below one. When a character
changes armor mid-shot, the new cape follows the weapon pose immediately.
A separate seated cut has a correction for holding the reins. The standing
cape returns on dismount.

For a new outfit, the game builds the pose arrays in parallel when a
worker pool is available. Each job owns its output. The calling thread
assembles the mesh and caches it for that outfit. Plain and embroidered
capes use the same mesh, including the second set of texture coordinates
for the emblem.

The game applies the motion to three strips of cloth. It measures the
belt and both legs in the wearer's frame, including the starting pants
and boots when their equipment slots are empty. As the character leans
or turns, the waist stays behind the belt. The knee and hem share the
pull of a sprint so the panel can trail without folding in half. These
adjustments affect the rendered pose. The cloth simulation keeps its
positions and velocities for the next step.

The outfit preview uses the same cape clips as gameplay, even when the
character runs in place. Armed runs share the same stride. Hand and arm
corrections let the blades pass either side of the waist. While paused,
changing a chest piece reuses the held cloth positions over the new fit.
A change of boots or leg armor reapplies the clearance from the held pose
so the cape can move back in when you take the item off.
Advancing a frame updates both the cloth and the body. Playback blends
out of the held pose.

On horseback, the yoke stays attached to the shoulders. Below it, the
center of the cape follows the saddle and the outside folds hang lower.
The shirt and armor cuts have different spacing between their control
points. At each step the rig divides the available length between drape,
sideways motion and the length trailing behind the rider. The mount's
gait, back shape and individual settings affect the result. Contact with
the rider, gear and mount is resolved before the hem follows its last
weighted row.

`test_mounted_cape.gd` holds a pony and rider still and changes the
simulated gait. It checks that all three sections of the visible hem
lift at a gallop, return to their trot height and settle at rest.
`test_mounted_approved_cape.gd` also checks animated riders against
the actual surfaces of the mount, body and gear.

### Rebuild from game poses

1. Use a prepared task worktree with the native actor import guards and mounted
   math extension in place. Set `RL_CAPE_STAGE` to a new absolute path under
   the ignored `.local` directory and create the directory.
2. In that directory build `eloria-assets/tools/human_cape/cape_depth.cpp`
   as a 64-bit C++17 shared library. Use the absolute path to the source in
   one of the following commands. All build products stay in the stage.

   ```text
   cl /nologo /LD /O2 /EHsc /std:c++17 <source> /link /OUT:cape_depth.dll
   c++ -O3 -std=c++17 -fPIC -shared <source> -o cape_depth.so
   ```

3. From the client root run the following command once for each value of
   `RL_CAPE_PASS` in `base`, `melee`, `bow`, `draw`, `activity`, `playback`,
   `armed`, `flurry`, `paired`, `heavy`, `pole`, `stock`, `transfer`, and `rider`.
   Replace `godot` with the supported executable. Each pass writes a separate
   directory. Check for errors and a final count of zero failures.
   The `activity` pass samples poses throughout 31 actions. The `playback`
   pass includes transitions from idle at 60 Hz, recording 16 samples from
   each of 37 clips to account for momentum during motion. The `armed` pass
   repeats the transitions with sword and shield and includes entry into
   bow draw, hold, and release while the shoulder is still turning.
   The `flurry` pass records both shielded combinations at fixed phases
   and during playback. The `paired`, `heavy` and `pole` passes repeat
   locomotion, guard, cuts and both combinations with two weapons, a
   greatsword, and a spear. The `stock` pass includes all five crossbows and
   hand cannons in idle, two gaits, guard, aim, hold, and release.
   The `transfer` pass records the transition
   into and out of a shot at 30, 60 and 120 Hz. Each frame includes the
   current draw weight, so the fitter can distribute any extra clearance
   between the travel and draw shapes.

   ```text
   godot --headless --path godot-client --script res://tools/cape_fit/capture.gd -- --no-map-cache
   ```

4. Run the fitter on little-endian Python 3.11 or newer with NumPy and SciPy.
   Use the same absolute staging path in place of `<stage>`. Set the worker
   count according to available memory. With `RL_CAPE_STAGE` still set,
   pack the resulting four layouts and 260 outfit records.

   ```text
   python eloria-assets/tools/human_cape/bake.py <stage> --jobs 2
   godot --headless --path godot-client --script res://tools/cape_fit/pack.gd -- --no-map-cache
   ```

5. Keep the first archive in the staging directory. Repeat the capture
   command from step 3 for `worn`, `guard`, `raise`, `lower`, `aim`, and
   `ready`. Each run reads the staged archive and records the live
   blend weights together with the skeleton. The six runs cover 1,072
   frames per outfit across movement, activities, shield work, archery
   and a two-handed stock. The following command reads the original
   capture directory, then the staged archive directory. Both arguments
   refer to the same directory when following these steps. Use a fresh
   output path in ignored storage for `<final>`.

   ```text
   python eloria-assets/tools/human_cape/drape.py <stage> <stage> <final> --jobs 2
   ```

6. Set `RL_CAPE_STAGE` to `<final>` and run the pack command from step 4.
   Check the archive size and 264-record count. Copy only the resulting
   `human-fit.bin` into the task worktree's cape motion directory. Exercise
   `test_human_cape_fit.gd`, `test_cape_approved_motion.gd` and
   `test_mounted_approved_cape.gd` before accepting a rebuilt archive.
   Inspect the sides of the neck, underside of each clasp, shoulder blades,
   embroidered edge and hem in motion. Include the shirt, a high collar, a
   breastplate, a drawn bow, a raised crossbow, and a rider changing armor.

## Checks

Run `python -m pytest godot-client/tests/test_human_equipment_fit.py` from the
client root. This checks both binds, waist seams, calf continuity, rolled boot openings, heel and toe weights, hood and
visor clearance, legguard connections, all 128 fitted tops, the wrists,
weapon handles, all five bows and three crossbow release shapes. Run
`test_human_wardrobe.gd`, `test_human_boot_fit.gd`, `test_human_face_cues.gd`,
`test_human_foot_contact.gd`, `test_human_equipment_motion.gd` and
`integration/creation_class_equipment_fit.gd`
with Godot using the client project and the scripts in `res://tests/`.

`test_human_animation_integration.gd` checks clip choices and replays with
controlled decisions. To require the installed native runtime too, add
`-- --expect-native` after the script path. The test sends eight fresh
strikes and eight repeated packets through the remote service on each
Human rig and the Orun comparison rig. A repeated packet must preserve
the clip, playback time and strike count.

Check torso coverage changes with `integration/armour_body_cover.gd`,
`integration/torso_body_cover.gd`, `integration/neckline_skin.gd` and
`test_torso_body_cover_lods.gd`. The first script cycles 528 outfits on the
16 supported rigs, including two removal orders and the uncovered body.

Reopen staged files in Blender and inspect the live game on both bodies.
Check the back of the calves during a run, the belt after exchanging boots,
the inside of the hood with facial hair and the release frame of each bow.
Compare the raised shield through both sword cuts and the transition back
to travel. Refresh affected [starting-look portraits](creation-base-portraits.md)
after changes to the visible character.
