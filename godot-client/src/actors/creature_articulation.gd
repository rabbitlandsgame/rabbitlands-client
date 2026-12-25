extends RefCounted
## Give one creature model an additional set of joints and a private
## skin, without editing the imported scene, skeleton resource or clips.
## Every clip uses the same hierarchy. Fitted meshes are weakly shared.
const Fit := preload("res://src/actors/creature_skin_fit.gd")
const ACTIONS := [&"idle", &"combat_idle", &"walk", &"run", &"attack_primary", &"pain", &"death"]
static var _cache := {}

static func prepare(model: Node3D, rig: Skeleton3D, tag: String, joints: Array, parent: Array,
		pivots: Array, height: float, data: String, vertex_count: int) -> bool:
	if rig == null:
		return false
	if rig.find_bone(tag + joints[0]) >= 0:
		return true
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if not mesh or not part.skin or mesh.get_surface_count() != 1 or mesh.surface_get_array_len(0) != vertex_count \
				or mesh.get_blend_shape_count() != 0:
			continue
		var copy: ArrayMesh
		var old: Dictionary = _cache.get(tag, {})
		if old.get("source", 0) == mesh.get_instance_id():
			copy = old.mesh.get_ref()
		if copy == null:
			if not FileAccess.file_exists(data):
				return false
			var profile: Variant = JSON.parse_string(FileAccess.get_file_as_string(data))
			if not profile is Dictionary:
				return false
			copy = Fit.paint(mesh, profile, PackedStringArray(joints), true)
			if copy == mesh:
				return false
			_cache[tag] = {"source": mesh.get_instance_id(), "mesh": weakref(copy)}
		var base := rig.get_bone_count()
		var skin := Skin.new()
		for i in joints.size():
			var name: String = tag + joints[i]
			var index := rig.add_bone(name)
			var relative: Vector3 = pivots[i] + Vector3.UP * height
			if parent[i] >= 0:
				rig.set_bone_parent(index, base + parent[i])
				relative = pivots[i] - pivots[parent[i]]
			rig.set_bone_rest(index, Transform3D(Basis.IDENTITY, relative))
			rig.reset_bone_pose(index)
			skin.add_named_bind(name, Transform3D(Basis.IDENTITY, -pivots[i]))
		part.skin = skin
		part.mesh = copy
		return true
	return false

static func build(player: AnimationPlayer, resolver: AnimationResolver, library: AnimationLibrary,
		tag: String, motion: Callable) -> void:
	if not player.has_animation(&"RESET"):
		return
	var reset := player.get_animation(&"RESET")
	var prefix := ""
	for i in reset.get_track_count():
		var path := reset.track_get_path(i)
		if path.get_subname_count() and path.get_subname(0) == &"root":
			prefix = path.get_concatenated_names() + ":" + tag
			break
	if prefix.is_empty():
		return
	for action: StringName in ACTIONS:
		var source := player.get_animation(resolver.clip_for_action(action))
		library.add_animation(action, motion.call(action, prefix, source.length, source.loop_mode))
