extends RefCounted
## Fit the skin at the shoulders, flanks and neck to the mounted range
## of motion. The samples come from actual strides and braced attacks.
## Only the packed skin stream changes. UV seams share the same weights.
## The native model remains available for wild actors and cinematics.
const Fit := preload("res://src/actors/creature_skin_fit.gd")
const DATA := "res://data/mounts/mounted_skin.json"
const FITTED := &"mounted_skin_fit"

static var _loaded := false
static var _profiles := {}
static var _cache := {}

static func apply(id: String, source: Mesh, node: MeshInstance3D, rig: Skeleton3D) -> void:
	if not _loaded:
		_loaded = true
		if FileAccess.file_exists(DATA):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
			if data is Dictionary:
				_profiles = data
	var mesh := node.mesh as ArrayMesh
	if not _profiles.has(id) or mesh == null or node.skin == null or mesh.get_surface_count() != 1:
		return
	var profile: Dictionary = _profiles[id]
	var count := mesh.surface_get_array_len(0)
	if count != int(profile.vertices) or mesh.get_blend_shape_count() != 0:
		return
	# A reference to the original scene must not pin a fitted mesh after
	# its last rider leaves. Keep one weak cache entry per mount type.
	var old: Dictionary = _cache.get(id, {})
	if old.get("source", 0) == source.get_instance_id():
		var fitted: ArrayMesh = old.mesh.get_ref()
		if fitted != null:
			node.mesh = fitted
			return
	var copy := _fit(mesh, profile, node.skin, rig)
	if copy != mesh:
		_cache[id] = {"source": source.get_instance_id(), "mesh": weakref(copy)}
		node.mesh = copy

static func _fit(mesh: ArrayMesh, profile: Dictionary, skin: Skin, rig: Skeleton3D) -> ArrayMesh:
	var names := PackedStringArray()
	for i in skin.get_bind_count():
		var joint := rig.find_bone(skin.get_bind_name(i))
		if joint < 0:
			joint = skin.get_bind_bone(i)
		if joint < 0 or joint >= rig.get_bone_count():
			return mesh
		names.append(rig.get_bone_name(joint))
	var copy := Fit.paint(mesh, profile, names)
	if copy != mesh:
		copy.set_meta(FITTED, int(profile.changed))
	return copy
