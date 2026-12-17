extends SceneTree
## Check the two Human faces with actual actor actions, including neutral
## portraits and scripted expressions taking priority over automatic cues.

const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")

var _stage: Node3D
var _failures := 0
var _checks := 0

func _init() -> void:
	_run.call_deferred()

func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)

func _run() -> void:
	# Compatibility normally uses the classic head. Exercise the module's
	# per-material uniform path there too, in this test process only.
	OS.set_environment("RL_HEADS", "all")
	ReplicatedActor3D.reload_rl_heads_switch()
	_stage = Node3D.new()
	root.add_child(_stage)
	await _check_neck_dye()
	for preset: String in ["Rowan", "Mira", "Tavi"]:
		await _check_actions(preset)
	_stage.free()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	GlbSceneCache.clear()
	NativeAnimationImporter.clear()
	print("Human face cues: %d checks, %d failures" % [_checks, _failures])
	quit(int(_failures > 0))

func _check_actions(preset: String) -> void:
	var sex := "female" if preset == "Mira" else "male"
	var app := HumanPortraitPresets.appearance(preset)
	app.merge(HumanPortraitPresets.detail(preset), true)
	var actor := Stage.spawn(_stage, sex, app, {0: 114, 1: 106})
	await process_frame
	var rig := actor.rl_head()
	_expect(rig != null, preset + " has a live head")
	if rig == null:
		actor.free()
		return
	var face := rig.expression()
	var player := actor.animation_player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	face.set_process(false)
	face.set_auto_blink(false)
	var identity := rig.appearance.controls.duplicate(true)
	actor.play_action(&"emote_greet", true)
	face.advance(.08)
	var initial := float(face.weights().get("ex_smile", 0.0))
	face.advance(.12)
	var smile := float(face.weights().get("ex_smile", 0.0))
	_expect(initial > .05 and initial < smile and smile > .6, "greeting eases into a smile")
	var beards := 0
	for target: MeshInstance3D in rig.expression_targets():
		var id := RLHeadRig.shape_index(target, "ex_smile")
		if id < 0:
			continue
		_expect(is_equal_approx(target.get_blend_shape_value(id), smile), "head and facial hair follow the same smile")
		if "beard" in target.name.to_lower():
			beards += 1
	if preset == "Tavi":
		_expect(beards > 0, "checked Tavi's beard")
		_check_beard_cover(actor, rig)
	actor.play_action(&"emote_glare", true)
	face.advance(.05)
	_expect(float(face.weights().get("ex_smile", 0.0)) < smile and face.weights().has("ex_brow_down"),
		"an interrupted greeting fades into the glare")
	face.advance(.2)
	_expect(not face.weights().has("ex_smile") and float(face.weights().get("ex_brow_down", 0)) > .8, "glare settles")
	face.set_seed(17)
	face.blink()
	face.advance(RLFaceExpression.BLINK_CLOSE)
	_expect(not face.weights().has("ex_squint") and is_equal_approx(face.blink_amount(), 1.0),
		"a full blink does not double the lid deformation")
	face.advance(.5)
	face.set_talking(true)
	face.advance(.08)
	_expect(face.weights().has("ex_jaw_open") and not face.weights().has("ex_frown"), "speech takes priority")
	face.set_talking(false)
	face.set_expression("smile", 1.0, 0.0)
	face.advance(.2)
	_expect(is_equal_approx(float(face.weights().get("ex_smile", 0.0)), 1.0)
		and not face.weights().has("ex_frown"), "manual control takes priority")
	face.clear_expression(0.0)
	face.advance(.1)
	_expect(face.weights().has("ex_frown"), "action cues resume after manual control")
	face.set_drawn_still(true)
	_expect(face.weights().is_empty(), "distant still bake releases the action")
	actor.play_action(&"ranged_hold", true)
	face.set_drawn_still(false)
	face.advance(.25)
	_expect(face.weights().has("ex_squint") and not face.weights().has("ex_sneer"), "fresh action on return")
	actor.hold_portrait_pose(self)
	face.advance(.3)
	_expect(face.weights().is_empty() and face.is_held_neutral(), "neutral portrait overrides the current action")
	actor.release_portrait_pose(self)
	actor.play_action(&"attack_primary", true)
	player.advance(0.0)
	player.seek(HumanAttackLibrary.CONTACT, true)
	face.advance(.2)
	var effort := float(face.weights().get("ex_brow_down", 0))
	player.seek(.91, true)
	face.advance(.2)
	_expect(effort > .7 and float(face.weights().get("ex_brow_down", 1)) < effort * .5,
		"sword effort peaks at contact then eases")
	actor.play_action(&"pain", true)
	player.advance(.03)
	face.advance(.06)
	_expect(float(face.weights().get("ex_squint", 0.0)) > .7, "immediate hit reaction")
	actor.play_action(&"death", true)
	face.advance(.5)
	_expect(float(face.weights().get("ex_blink_l", 0)) == 1.0 and float(face.weights().get("ex_blink_r", 0)) == 1.0,
		"death closes both eyes")
	actor.play_action(&"idle", true)
	face.advance(.25)
	_expect(actor.current_action == &"death" and float(face.weights().get("ex_blink_l", 0)) == 1.0,
		"an idle request cannot override the death pose")
	actor._sync_death_presentation({"health": 100, "alive": true})
	face.advance(.25)
	_expect(face.weights().is_empty() and rig.appearance.controls == identity, "revival restores the same neutral identity")
	actor.free()
	await process_frame

func _check_beard_cover(actor: ReplicatedActor3D, rig: RLHeadRig) -> void:
	var pieces: Array = rig.mesh_nodes().beard
	var first: MeshInstance3D = pieces.front().front()
	var style := rig.appearance.beard
	_expect(first.visible and style == "full_beard", "the full beard starts uncovered")
	actor.apply_equipment_visuals({3: 115})
	for level: Array in pieces:
		for node: MeshInstance3D in level:
			var material := node.get_surface_override_material(0) as ShaderMaterial
			var detail: float = material.get_shader_parameter("hair_detail") if RLHeadLibrary.material_values() else node.get_instance_shader_parameter("hair_detail")
			var colours: PackedColorArray = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			var low := 1.0
			var high := 0.0
			for c: Color in colours:
				low = minf(low, c.a)
				high = maxf(high, c.a)
			_expect(low >= 0.5 and low < 1.0 - detail and high > 1.0 - detail,
				"the open hood covers the sides of each beard level")
	_expect(first.visible, "the open hood leaves the chin visible")
	actor.apply_equipment_visuals({3: 143})
	rig.update_lod(55.0)
	for level: Array in pieces:
		for node: MeshInstance3D in level:
			_expect(not node.visible, "a closed visor covers the beard across detail levels")
	rig.update_lod(0.0)
	actor.apply_equipment_visuals({0: 114, 1: 106})
	var after := first.get_surface_override_material(0) as ShaderMaterial
	var uncovered: float = after.get_shader_parameter("hair_detail") if RLHeadLibrary.material_values() else first.get_instance_shader_parameter("hair_detail")
	_expect(first.visible and is_equal_approx(uncovered, 0.5) and rig.appearance.beard == style,
		"taking the helm off restores the same full beard without a cut")

func _check_neck_dye() -> void:
	var actors: Array[ReplicatedActor3D] = []
	var expected: Array[Color] = []
	for sample: Array in [["female", 1], ["female", 8], ["male", 0], ["female", 0],
			["male", 2, 23], ["female", 2, 23]]:
		var sex: String = sample[0]
		var app := {"skin": sample[1], "hair": 0}
		if sample.size() > 2:
			app["skin_tone"] = sample[2]
		app["rl_head"] = RLHeadPortraitMap.face(app, sex).to_dict()
		var actor := Stage.spawn(_stage, sex, app, {}, ActorRenderQuality.Quality.HIGH)
		actors.append(actor)
		await process_frame
		var body := actor.get_node("NativeModel").find_child("body", true, false) as MeshInstance3D
		var material := body.get_active_material(0) as ShaderMaterial
		var authored := int(sample[1]) == 0 or sample.size() > 2
		_expect(bool(material.get_shader_parameter("recolor_skin")) != authored,
			"%s uses painted skin for both Soft tan encodings" % sex)
		var dye: Color = material.get_shader_parameter("skin_reference" if authored else "skin_color")
		expected.append(dye.srgb_to_linear())
	for i: int in actors.size():
		var rig := actors[i].rl_head()
		var node: MeshInstance3D = rig.mesh_nodes()["head"][0][0]
		var material := node.get_surface_override_material(0) as ShaderMaterial
		var skin: Color = material.get_shader_parameter("skin_color") if RLHeadLibrary.material_values() else node.get_instance_shader_parameter("skin_color")
		var brow: Color = material.get_shader_parameter("brow_color") if RLHeadLibrary.material_values() else node.get_instance_shader_parameter("brow_color")
		var hair: Color = material.get_shader_parameter("hair_color") if RLHeadLibrary.material_values() else node.get_instance_shader_parameter("hair_color")
		_expect(absf(skin.a-expected[i].r)<0.00001 and absf(brow.a-expected[i].g)<0.00001
			and absf(hair.a-expected[i].b)<0.00001, "neck keeps its actor's body dye across different skin colours")
		_expect(skin.r == rig.appearance.skin.r and skin.g == rig.appearance.skin.g
			and skin.b == rig.appearance.skin.b, "neck dye preserves calibrated face RGB")
	for actor: ReplicatedActor3D in actors:
		actor.queue_free()
	await process_frame
