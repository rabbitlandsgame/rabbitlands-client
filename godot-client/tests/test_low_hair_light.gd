extends SceneTree
## Same actor, hair and saved colour across shadow quality changes.
const LIGHT := preload("res://src/actors/low_hair_light.gd")
const STAGE := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const QUALITY := ActorRenderQuality.Quality

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1


func _check_tables() -> void:
	for sex: String in ["female", "male"]:
		for style in range(1, 9):
			for finish in [0, 12, 31, 49, 50, 51, 64, 75, 100]:
				for length in [0, 16, 50, 75, 86, 100]:
					var pair := LIGHT.response(sex, style, finish, length)
					_check(pair.is_finite() and pair.x > 0 and pair.x < 1 and pair.y > 0 and pair.y < 1,
						"bad visibility for %s/%d at %d/%d" % [sex, style, finish, length])
		for style in [0, 9, 10]:
			_check(LIGHT.response(sex, style, 50, 50) == Vector2.ONE, "only classic cuts need correction")
	_check(LIGHT.material(ShaderMaterial.new(), Vector2.ONE) == null, "unrelated shader left alone")


func _check_swap(actor: ReplicatedActor3D, sex: String, style: int, finish: int) -> void:
	var model := actor.get_node("NativeModel") as Node3D
	var look := {"hair": AppearanceVariants.pack_hair(style, 6), "hair_length": 75, "hair_volume": 20}
	look.merge(HairFinish.canonical(finish), true)
	actor.apply_appearance_variants(look)
	actor.apply_render_quality(QUALITY.LOW)
	var label := "%s/%d/%d" % [sex, style, finish]
	_check(actor._legacy_hair_style_drawn() == style, label + " visible cut")
	if style == 9:
		_check(not model.has_meta(LIGHT.META), label + " unmodified crest")
		return
	var entries: Array = model.get_meta(LIGHT.META, [])
	_check(not entries.is_empty(), label + " adjusted surfaces")
	if entries.is_empty():
		return
	var pair := LIGHT.response(sex, style, finish, 75)
	for entry: Array in entries:
		var mesh := (entry[0] as WeakRef).get_ref() as MeshInstance3D
		var original := entry[2] as Material
		var active := mesh.get_active_material(entry[1]) as ShaderMaterial
		_check(active == entry[3] and active.shader == LIGHT.SHADER, label + " Low material")
		_check(active.get_shader_parameter("visibility").is_equal_approx(pair), label + " length and finish")
		if original is StandardMaterial3D:
			_check(active.get_shader_parameter("hair_color") == original.albedo_color, label + " Classic dye")
			_check(active.get_shader_parameter("base_texture") == original.albedo_texture, label + " paint")
			_check(active.get_shader_parameter("normal_texture") == original.normal_texture, label + " normal map")
			_check(active.get_shader_parameter("finish_specular") <= 0.35, label + " painted highlight cap")
		else:
			_check(original is ShaderMaterial and original.shader == LIGHT.GROOM, label + " original slider")
			for key: StringName in [&"hair_color", &"base_texture", &"normal_texture"]:
				_check(active.get_shader_parameter(key) == original.get_shader_parameter(key), label + " " + key)
	# Restore must return the exact references. Then exercise a complete
	# remote quality change, which regrooms Classic with fresh tinted copies.
	HighHairAppearance.restore(model)
	for entry: Array in entries:
		var mesh := (entry[0] as WeakRef).get_ref() as MeshInstance3D
		_check(mesh.get_surface_override_material(entry[1]) == entry[2], label + " original material restored")
	actor.apply_render_quality(QUALITY.LOW)
	_check(model.has_meta(LIGHT.META), label + " restored cut can return to Low")
	actor.apply_render_quality(QUALITY.MEDIUM)
	_check(not model.has_meta(LIGHT.META), label + " no shadow metadata after restore")
	for entry: Array in entries:
		var mesh := (entry[0] as WeakRef).get_ref() as MeshInstance3D
		var active := mesh.get_surface_override_material(entry[1])
		if entry[2] is StandardMaterial3D:
			_check(active is StandardMaterial3D and active.albedo_color == entry[2].albedo_color
				and active.albedo_texture == entry[2].albedo_texture, label + " regroomed paint and dye")
		else:
			_check(active == entry[2], label + " original slider finish")


func _run() -> void:
	_check_tables()
	OS.set_environment("RL_HEADS", "classic")
	ReplicatedActor3D.reload_rl_heads_switch()
	var stage := Node3D.new()
	root.add_child(stage)
	STAGE.build(stage, "neutral")
	for sex: String in ["female", "male"]:
		var actor := STAGE.spawn(stage, sex, {}, {}, QUALITY.MEDIUM)
		await process_frame
		for style in [1, 6, 8, 9]:
			for finish in [50, 31, 75]:
				_check_swap(actor, sex, style, finish)
				await process_frame
		actor.queue_free()
		await process_frame
	stage.queue_free()
	await process_frame
	ReplicatedActor3D.clear_static_caches()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Low hair light: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
