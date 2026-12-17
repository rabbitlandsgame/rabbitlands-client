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
| `fit_human_wardrobe.py source stage` | Put `races/luminous_male.glb`, `races/luminous_female.glb` and the [fitted collar](animated-neckline.md) in `source` under their original filenames. The collar input is `luminous_female_shirt.glb`. The two output shirt files contain all the base clothing cuts. |
| `fit_human_helms.py source stage` | Supply the `equipment/variants` directory. Both Human variants of nine helms retain their texture paths and head sockets. |
| `fit_acolyte_pendant.py source output` | Run once per body with the corresponding `equipment/variants/human_*/arcane_ethereal_circlet_07.glb`. Only the jewel changes. |
| `fit_human_legguards.py source donor stage` | Use `equipment/variants` and the earlier local `human2` fit's `out` directory with `luminous_male` and `luminous_female` subdirectories. The donor supplies missing face connections between existing UV corners. The runtime GLBs are self-contained with their existing material references. |
| `fit_ranger_bows.py source output` | Run separately on `equipment/amberwood_longbow.glb` and `equipment/sunmane_recurve_bow.glb`. Check the printed notch coordinates against `RangerBow3D` when changing limb geometry. |
| `fit_quiver_arrow.py output` | Reads the Basic Quiver and Militia Short Spear from this checkout. The fitted shaft, feathers and point share one surface in `equipment/quiver_arrow.glb`. |

## How pieces meet

The shirt and trousers share their waist edges with the belt. The fabric
and leather charts use the first UV set and keep the original coordinates
in the second. Leather alpha marks the brass for the detail layer. The
material remains opaque. The independent belt takes the boot dye.

`FittedHumanWardrobe` supplies meshes on the existing skin. A boot swap can
expose the full calf, narrow a cuff or tuck the cloth behind a shin plate.
The two fit shapes belong to the equipment state. Keep them out of the
animation reset tracks. Knee-length legguards use a longer shirt hem and
keep the leather belt above the hip plates.

The on-foot bow pose follows the animated shoulders and aims through the
hands. The prop uses the same draw distance to bend the limbs, place the
string and seat the arrow. The release and contact events still come from
combat presentation. The expression layer follows the action clock and
respects speech and portrait holds.

## Checks

Run `python -m pytest godot-client/tests/test_human_equipment_fit.py` from the
client root. This checks both binds, waist seams, calf continuity, hood and
visor clearance, legguard connections and bow geometry. Run
`test_human_wardrobe.gd`, `test_human_face_cues.gd`,
`test_human_equipment_motion.gd` and `integration/creation_class_equipment_fit.gd`
with Godot using the client project and the scripts in `res://tests/`.

Reopen staged files in Blender and inspect the live game on both bodies.
Check the back of the calves during a run, the belt after exchanging boots,
the inside of the hood with facial hair and the release frame of each bow.
Compare the raised shield through both sword cuts and the transition back
to travel. Refresh affected [starting-look portraits](creation-base-portraits.md)
after changes to the visible character.
