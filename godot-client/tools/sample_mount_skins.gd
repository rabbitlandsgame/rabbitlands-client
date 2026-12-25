extends SceneTree
## Capture the mounted poses used by fit_mount_skins.py. Run with
## --headless --script res://tools/sample_mount_skins.gd -- OUTPUT_DIR
## in a fresh process. All output is local authoring data.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Profiles := preload("res://src/mounts/mount_profiles.gd")
const Fit := preload("res://src/mounts/mount_skin_fit.gd")
const SAMPLES := 96
const CUTS := [
	"primary", "secondary", "diagonal", "dagger", "unarmed", "reverse",
	"spear", "blade", "twin", "diagonal_alt", "low",
]
const LOADOUTS := {
	"dagger": {0: 119}, "unarmed": {}, "reverse": {},
	"spear": {0: 134}, "blade": {0: 114}, "twin": {0: 179},
}
var _dir := ""
var _index := {}
var _matrices: FileAccess
var _skin: Skin
var _rig: Skeleton3D
var _bones := PackedInt32Array()

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or DirAccess.make_dir_recursive_absolute(args[0]) != OK:
		push_error("Pass one writable output directory")
		quit(1)
		return
	_dir = args[0]
	# Sample the incoming weights, including the adapter's sole fitting.
	Fit._loaded = true
	Fit._profiles.clear()
	var models: Dictionary = Stage.data("models").models
	for id: String in Profiles.PATHS:
		for combat in [false, true]:
			var actor := ReplicatedActor3D.new()
			root.add_child(actor)
			var adapter := CoordinateAdapter.new({"walkingHeight": 0.0})
			var issues := actor.configure({"actor_id": 42, "x": 0, "y": 0, "rotation": 0, "kind": 1,
				"name": "", "equipment_visuals": {}}, adapter, models.luminous_male,
				Stage.data("animation"), Stage.data("equipment"))
			actor.set_process(false)
			actor.set_physics_process(false)
			actor.set_mount_state({"mode": "mounted", "mount_id": id, "gait": "cruise"}, models)
			if not issues.is_empty() or not _bind(id, actor, combat):
				push_error("Missing mounted actor " + id + " " + str(issues))
				quit(1)
				return
			if combat:
				_combat(actor)
				_matrices.close()
			else:
				_strides(actor, id, models)
			actor.set_mount_state({}, models)
			actor.queue_free()
			await process_frame
		print("Sampled ", id)
	var file := FileAccess.open(_dir.path_join("mounts.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(_index, "\t"))
	file.close()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	quit()

func _bind(id: String, actor: ReplicatedActor3D, combat: bool) -> bool:
	var mount := actor._mount_visual
	if not is_instance_valid(mount):
		return false
	mount.set_process(false)
	_rig = mount.pony.get_skeleton()
	for item: MeshInstance3D in mount.pony.get_node("NativeModel").find_children("*", "MeshInstance3D", true, false):
		if item.skin == null or item.mesh == null or not item.visible or item.name == &"RL_RigidShell":
			continue
		_skin = item.skin
		_bones.clear()
		var names := PackedStringArray()
		for i in _skin.get_bind_count():
			var joint := _rig.find_bone(_skin.get_bind_name(i))
			if joint < 0:
				joint = _skin.get_bind_bone(i)
			if joint < 0:
				return false
			_bones.append(joint)
			names.append(_rig.get_bone_name(joint))
		if combat:
			return Array(names) == _index[id].names
		var arrays := item.mesh.surface_get_arrays(0)
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		var mesh := FileAccess.open(_dir.path_join(id + ".meshbin"), FileAccess.WRITE)
		_matrices = FileAccess.open(_dir.path_join(id + ".poses"), FileAccess.WRITE)
		if mesh == null or _matrices == null:
			return false
		for slot: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
			mesh.store_buffer(arrays[slot].to_byte_array())
		mesh.close()
		_index[id] = {"names": Array(names), "vertices": count, "width": arrays[Mesh.ARRAY_BONES].size() / count}
		return true
	return false

func _write_pose() -> void:
	var transforms := PackedVector3Array()
	for i in _bones.size():
		var xf := _rig.global_transform * _rig.get_bone_global_pose(_bones[i]) * _skin.get_bind_pose(i)
		transforms.append(xf.basis.x)
		transforms.append(xf.basis.y)
		transforms.append(xf.basis.z)
		transforms.append(xf.origin)
	_matrices.store_buffer(transforms.to_byte_array())

func _strides(actor: ReplicatedActor3D, id: String, models: Dictionary) -> void:
	var ride := actor._mount_visual
	for pace in 4:
		actor._presentation_speed = [0.0, 1.5, 7.5, 14.0][pace]
		actor.set_mount_state({"mode": "mounted", "mount_id": id,
			"gait": ["cruise", "walk", "cruise", "burst"][pace]}, models)
		actor.play_action([&"idle", &"walk", &"run", &"run"][pace], true)
		# A zero-time gait switch samples the authored pose without a transition.
		ride._process(0.0)
		assert(not ride.gait_transition.active())
		var clip: String = ride.profile.clips[ride.action]
		var duration: float = ride.profile.get("cycleLengths", {}).get(ride.action, ride.pony.animation_player.get_animation(clip).length)
		for i in SAMPLES:
			ride.elapsed = duration * i / float(SAMPLES)
			ride._process(0.0)
			_write_pose()

func _combat(actor: ReplicatedActor3D) -> void:
	var ride := actor._mount_visual
	for style: String in CUTS:
		ride.upper.opponent_height = {"unarmed": 1.8, "reverse": 1.8, "twin": 1.8,
			"blade": .75, "low": .34}.get(style, .5)
		ride.upper._diagonal = style.begins_with("diagonal")
		actor.apply_equipment_visuals(LOADOUTS.get(style, {0: 115, 1: 111}))
		actor._in_combat = true
		actor.play_action(&"combat_idle", true)
		for i in 124:
			if i == 29:
				var secondary := style in ["secondary", "diagonal_alt", "reverse"]
				actor.play_action(&"attack_secondary" if secondary else &"attack_primary", true)
			if i == 93:
				ride.upper.opponent_height = -1.0
				actor._in_combat = false
				actor.play_action(&"idle")
			ride._process(1.0 / 60.0)
			_write_pose()
