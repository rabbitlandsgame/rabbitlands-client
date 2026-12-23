extends SceneTree
## The native skin, eyes and brows are separate draws. Verify the actually
## published mesh against the original unposed points in CUSTOM0.
## Pass -- --mixed to include simultaneous slider extremes and interior values.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Designs := preload("res://src/ui/appearance_designs.gd")
const Fits := preload("res://src/ui/portrait_family_fits.gd")
const Fit := preload("res://src/actors/character_proportions.gd")
const Limits := preload("res://src/actors/native_face_limits.gd")
const Portraits := preload("res://src/actors/npc_portraits.gd")
const REFERENCES := ["study_mira", "study_rowan"]
var tested := 0
var triangles := 0
var junctions := 0
var failures := 0

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			push_error(message)

func _mesh(mesh: Mesh, label: String, touched: Dictionary) -> void:
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var custom: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		_check(custom.size() == 3 * points.size(), label + " rest coordinates")
		if custom.size() != 3 * points.size():
			continue
		var rest := PackedVector3Array()
		rest.resize(points.size())
		for j in points.size():
			var p := Vector3(custom[3 * j], custom[3 * j + 1], custom[3 * j + 2])
			rest[j] = p
			if not Limits.REGION.has_point(p):
				continue
			if touched.has(p):
				junctions += 1
				_check(points[j].distance_to(touched[p]) < 1e-6, label + " split at " + str(p))
			touched[p] = points[j]
		for j in range(0, indices.size() - 2, 3):
			var a := indices[j]
			var b := indices[j + 1]
			var c := indices[j + 2]
			if not Limits.REGION.has_point((rest[a] + rest[b] + rest[c]) / 3.0):
				continue
			var normal := (rest[b] - rest[a]).cross(rest[c] - rest[a])
			if normal.length() < 1e-9:
				continue
			triangles += 1
			var drawn := (points[b] - points[a]).cross(points[c] - points[a])
			_check(normal.dot(drawn) > 0.0, label + " folded triangle " + str(j / 3))

func _face(model: Node3D, rig: Skeleton3D, name: String, values: Dictionary) -> void:
	Fit.apply(model, rig, values)
	var touched := {}
	for part: String in ["body", "eyes", "eyebrows", "scalp"]:
		var instance := model.find_child(part, true, false) as MeshInstance3D
		var prior := junctions
		_mesh(instance.mesh, name + "/" + part, touched)
		if part == "eyes":
			_check(junctions - prior >= 30, name + " joined eye patches")
	tested += 1

func _mixed(model: Node3D, rig: Skeleton3D, sex: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12232026
	var fields := Fit.FACE_FIELDS + PortraitCustomization.V3_CONTROLS
	for sample in 512:
		var shape := {}
		for field: String in fields:
			# All minima is a regression case for the left eyelid. Exercise
			# the opposite corner, then combinations and non-extreme values.
			if sample < 2:
				shape[field] = sample * 100
			elif sample < 256:
				shape[field] = rng.randi_range(0, 1) * 100
			else:
				shape[field] = rng.randi_range(0, 100)
		_face(model, rig, "%s mixed %d" % [sex, sample], shape)

func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	var mixed := "--mixed" in OS.get_cmdline_user_args()
	var named: Dictionary = {}
	var humans := 0
	if "--named" in OS.get_cmdline_user_args():
		named = JSON.parse_string(FileAccess.get_file_as_string(Portraits.PATH)).npcs
	var rows := CreationBaseLibrary.rows(Stage.data("models"), 3)
	for body in 2:
		var sex := "female" if body == 0 else "male"
		var actor := Stage.spawn(stage, sex, {}, {}, 1)
		actor.apply_render_quality(1, true)
		var model := actor.get_node("NativeModel") as Node3D
		var rig := actor.get_skeleton()
		_face(model, rig, sex + " neutral", {})
		for key: String in named:
			if named[key].model == "luminous_" + sex:
				_face(model, rig, key, named[key].shape)
				humans += 1
		for label: String in Designs.PORTRAITS:
			if Designs.PORTRAITS[label].body == body:
				_face(model, rig, label, Designs.portrait(label, 3))
		for row in rows:
			if row.look.actor_type == body and (row.id in REFERENCES or Fits.FITS.has(row.id)):
				_face(model, rig, row.id, row.look.appearance)
		for key in Fit.FACE_FIELDS + PortraitCustomization.V3_CONTROLS:
			for value in [0, 100]:
				_face(model, rig, "%s %s %d" % [sex, key, value], {key: value})
		if mixed:
			_mixed(model, rig, sex)
		actor.free()
	var saved := Designs.PORTRAITS.size() + Fits.FITS.size() + REFERENCES.size()
	var sliders := Fit.FACE_FIELDS.size() + PortraitCustomization.V3_CONTROLS.size()
	_check(tested == 2 + saved + humans + 4 * sliders + (1024 if mixed else 0),
		"both bodies, every starting face, and every slider endpoint")
	stage.free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("NATIVE FACE LIMITS ", tested, " faces, ", triangles, " triangles, ", junctions,
		" shared points, ", failures, " failures")
	quit(1 if failures else 0)
