extends SceneTree
## Verify the immutable high-head lighting correction and the saved controls
## on the native, classic High and browser portrait materials.
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Bases := preload("res://src/ui/creation_base_library.gd")
var checks := 0
var failures := 0

func _init() -> void:
	call_deferred("run")

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _check_skin(sex: String) -> void:
	var definition := RLHeadLibrary.head(sex)
	var surfaces := 0
	var corrected := Vector2i.ZERO
	for lod: Array in definition.lods:
		for part: Dictionary in lod:
			var mesh := part.mesh as ArrayMesh
			for surface: int in mesh.get_surface_count():
				if mesh.surface_get_material(surface).resource_name != "rl_skin":
					continue
				surfaces += 1
				var arrays := mesh.surface_get_arrays(surface)
				var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var rest: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
				expect(points.to_byte_array() == rest.to_byte_array(), sex + " keeps bind space at every LOD")
				var data: Variant = arrays[Mesh.ARRAY_CUSTOM1]
				if sex == "female":
					expect(data == null, "No unused second stream on the female head")
					continue
				var format := mesh.surface_get_format(surface)
				expect(((format >> Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) & 7) == Mesh.ARRAY_CUSTOM_RG_FLOAT,
					"Both socket adjustments reach the compatibility renderer")
				expect(data is PackedFloat32Array and data.size() == points.size() * 2, "Two floats per skin vertex")
				for i: int in points.size():
					var v := Vector2(data[i * 2], data[i * 2 + 1])
					if v == Vector2.ZERO:
						continue
					expect(v.is_finite() and v.length_squared() <= 1.002, "Finite tangent projection")
					var p := points[i]
					expect(absf(p.x) >= .042 and absf(p.x) <= .056 and p.y >= 1.629 and p.y <= 1.658
						and p.z >= .049 and p.z <= .067, "Lighting adjustment stays on the socket")
					corrected[int(p.x > 0)] += 1
	expect(surfaces > 0, sex + " has a skinned face")
	if sex == "male":
		expect(corrected.x > 0 and corrected.y > 0, "Both sockets have lighting corrections")
	print("PORTRAIT_BIND ", sex, " surfaces=", surfaces, " corrected=", corrected)

func _check_controls(rows: Array[Dictionary], sex: String) -> void:
	var row := Bases.find(rows, "study_rowan" if sex == "male" else "study_mira")
	var look: Dictionary = row.look.appearance.duplicate()
	look.merge({"face_scar": 2, "face_paint": 1, "skin_age": 37}, true)
	var features := RLHeadPortraitMap.details(look, sex)
	var expected := Vector4(features.freckles, features.liner, features.liner_wing, .37)
	var actor := Stage.spawn(root, sex, look, {}, ActorRenderQuality.Quality.MEDIUM)
	for tier: int in [1, 2, 0, 2]:
		actor.apply_render_quality(tier, true)
		var body := actor.get_node("NativeModel").find_child("body", true, false) as MeshInstance3D
		var mat := body.get_active_material(0) as ShaderMaterial
		expect(mat != null and bool(mat.get_shader_parameter("portrait_body")), sex + " receives face controls")
		if mat == null:
			continue
		var details: Vector4 = mat.get_shader_parameter("portrait_detail")
		expect(details.is_equal_approx(expected), sex + " preserves freckles, liner and age")
		expect(mat.get_shader_parameter("portrait_marks") == Vector2(2, 1), "Scar and paint are independent")
		expect(mat.get_shader_parameter("portrait_brows") is Texture2D, "Shared brow masks")
		expect(mat.get_shader_parameter("portrait_relief") is Texture2D, "Shared face relief")
		if tier == 2:
			var landmarks: Vector2 = mat.get_shader_parameter("portrait_landmarks")
			expect(landmarks.is_finite() and landmarks.y > 0.0, "Classic High has a valid eye-to-mouth projection")
		if sex == "male":
			expect(bool(mat.get_shader_parameter("stubble_enabled")), "Rowan retains his beard shadow")
			expect(is_equal_approx(float(mat.get_shader_parameter("stubble_density")), .60), "Saved stubble density")
		print("PORTRAIT_TIER ", sex, " ", tier, " details=", details, " stubble=", mat.get_shader_parameter("stubble_density"))
	actor.free()

func run() -> void:
	root.get_node("Network").block_for_hud_preview()
	var previous := OS.get_environment("RL_HEADS")
	OS.set_environment("RL_HEADS", "classic")
	ReplicatedActor3D.reload_rl_heads_switch()
	var rows := Bases.rows(Stage.data("models"))
	for sex: String in ["male", "female"]:
		_check_skin(sex)
		_check_controls(rows, sex)
	OS.set_environment("RL_HEADS", previous)
	ReplicatedActor3D.reload_rl_heads_switch()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	await process_frame
	print("Portrait finish: ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
