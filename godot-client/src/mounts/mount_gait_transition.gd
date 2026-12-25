extends "res://src/actors/limb_transition.gd"
## Fade the mount, the seat height and the rider's lean together.
## Each entry is the joint carrying the skinned sole on that rig.
const PAWS := ["leg_a_l_03", "leg_a_r_03", "leg_b_l_03", "leg_b_r_03"]
const SUPPORT := {
	"moor_pony": ["front_leg_ankle_l", "front_leg_ankle_r", "back_leg_ankle_l", "back_leg_ankle_r"],
	"golden_plains_horse": ["front_leg_lower_l", "front_leg_lower_r", "back_leg_ankle_l", "back_leg_ankle_r"],
	"giant_rat": ["front_l_paw", "front_r_paw", "hind_l_paw", "hind_r_paw"],
	"rabbit": PAWS,
	"cheetah": PAWS,
	"lantern_stag": ["front_leg_ankle_l", "front_leg_ankle_r", "back_leg_foot_l", "back_leg_foot_r"],
	"jadefeather_raptor": ["RL_Raptor_hind_4_L", "RL_Raptor_hind_4_R"],
	"crystalback_tortoise": ["Bone_007", "Bone_010", "Bone_014", "Bone_018"],
	"cave_salamander": ["Bone_002", "Bone_007", "Bone_037", "Bone_042"],
}

var _equine := 0.0
var _cheetah := false
var _difference := 0.0
var _previous_height := 0.0
var _height := 0.0
var _previous_lean := 0.0
var _lean := 0.0
var _duration := 0.0
var _elapsed := 0.0
var _weight := 0.0
var increment := 0.0

func setup(rig: Skeleton3D, id: String) -> void:
	_rig = rig
	_equine = {"golden_plains_horse": 1.0, "moor_pony": .69}.get(id, .0)
	_cheetah = id == "cheetah"
	for bone in rig.get_bone_count():
		_bones.append(bone)
		_parents.append(rig.get_bone_parent(bone))
	for name: String in SUPPORT.get(id, []):
		var joint := rig.find_bone(name)
		if joint >= 0 and _parents[joint] >= 0 and _parents[_parents[joint]] >= 0:
			_feet.append(joint)

func start(pony: Node3D, profile: Dictionary, next: String, snap: bool) -> void:
	_previous_height = pony.position.y
	_previous_lean = float(profile.get("pelvisLeanDegrees", 3.0))
	var lean_key := "gallopPelvisLeanDegrees" if next == "gallop" else "normalPelvisLeanDegrees"
	_lean = float(profile.get(lean_key, _previous_lean))
	var base: Array = profile.get("visualOffsetMetres", [0, 0, 0])
	var offsets: Dictionary = profile.get("clipGroundOffsetsMetres", {})
	_height = float(base[1]) + float(offsets.get(profile.clips[next], 0.0))
	_duration = 0.0 if snap else float(profile.get("gaitBlendSeconds", .15))
	_elapsed = 0.0
	_weight = 0.0
	if _duration > .0:
		_capture()
	else:
		pony.position.y = _height
		profile.pelvisLeanDegrees = _lean

func active() -> bool:
	return _elapsed < _duration

func incoming_height(joint: int, to_mount: Transform3D) -> float:
	return (to_mount * _incoming[joint].origin).y + _difference

## The two gallops share the same beat. Clear the trailing hoof, carry
## the weight over the second diagonal, then push off the leading toe.
## Ease out in flight so the next landing keeps the full suspension arc.
func _gallop_lift(t: float) -> float:
	if _cheetah:
		return .002 + .0014 * sin(TAU * t) * sin(TAU * t)
	if _equine == .0:
		return .0
	var rise := .0026 * smoothstep(.14, .26, t) + .005 * smoothstep(.34, .427, t)
	rise += .008 * smoothstep(.686, .741, t)
	return _equine * (.003 + rise * (1.0 - smoothstep(.776, .96, t)))

func apply(pony: Node3D, profile: Dictionary, delta: float, gallop: float) -> void:
	var height := _height + (_gallop_lift(gallop) if gallop >= .0 else .0)
	if _elapsed >= _duration:
		if pony.position.y != height:
			pony.position.y = height
		return
	_elapsed += maxf(delta, 0.0)
	var weight := smoothstep(0.0, _duration, _elapsed)
	# Fraction of the remaining change this sample should take. A second
	# change of pace can start while the last two poses are still mixed.
	increment = (weight - _weight) / maxf(.000001, 1.0 - _weight)
	_weight = weight
	pony.position.y = lerpf(_previous_height, height, weight)
	_difference = height - pony.position.y
	profile.pelvisLeanDegrees = lerpf(_previous_lean, _lean, weight)
	if weight >= 1.0:
		_elapsed = _duration
	else:
		_blend_rig(weight, 0.0)
		_rig.force_update_all_bone_transforms()
