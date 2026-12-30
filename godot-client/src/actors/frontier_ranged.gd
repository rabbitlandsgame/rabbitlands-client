extends RefCounted
## The Frontier rigs already carry the bowstring, stock, staff or casting
## hand in their own attack tracks. Preserve all their planted poses. Give
## draw, aim, release and recovery separate timings on the actor's own copy.
## Frame 6 is the last loaded pose. Frame 7 is the snap / recoil / thrust.
const KEYS := [0, 3, 5, 6, 7, 9, 12, 15]
const BOW := [0.0, .15, .31, .405, .44, .535, .66, .79]
const CROSSBOW := [0.0, .12, .22, .30, .34, .425, .56, .69]
const SPELL := [0.0, .165, .355, .43, .49, .59, .745, .89]

var kind: StringName
var action: StringName
var release: float
var sequence := 0
var opponent: Node3D
var _skeleton: Skeleton3D
var _joint: int
var _offset: Vector3

func _init(config: Dictionary, skeleton: Skeleton3D, player: AnimationPlayer,
		resolver: AnimationResolver) -> void:
	kind = StringName(config.kind)
	_skeleton = skeleton
	_joint = skeleton.find_bone(config.bone)
	var point: Array = config.offset
	_offset = Vector3(point[0], point[1], point[2])
	action = &"ranged_attack"
	var pose := "BowDraw"
	var timing := BOW
	if kind == &"bolt":
		pose = "CrossbowShot"
		timing = CROSSBOW
	elif kind != &"arrow":
		action = &"cast"
		pose = "Spellcast"
		timing = SPELL
	release = timing[4]
	var original := player.get_animation(resolver.clip_for_action(action))
	var clip := original.duplicate() as Animation
	clip.length = timing[-1]
	for track in clip.get_track_count():
		# Only stretching time, so retime back-to-front to keep keys sorted.
		for index in range(clip.track_get_key_count(track) - 1, -1, -1):
			var frame := original.track_get_key_time(track, index) * 15.0 / original.length
			var end := 1
			while end < KEYS.size() - 1 and frame > KEYS[end]:
				end += 1
			var fraction := inverse_lerp(KEYS[end - 1], KEYS[end], frame)
			clip.track_set_key_time(track, index, lerpf(timing[end - 1], timing[end], fraction))
	var library := AnimationLibrary.new()
	library.add_animation(pose, clip)
	player.add_animation_library(&"frontier", library)
	resolver.action_to_clip[String(action)] = "frontier/" + pose
	resolver.action_to_clip["attack_primary"] = "frontier/" + pose

func origin() -> Vector3:
	if _joint < 0 or not is_instance_valid(_skeleton):
		return Vector3.INF
	return _skeleton.global_transform * (_skeleton.get_bone_global_pose(_joint) * _offset)
