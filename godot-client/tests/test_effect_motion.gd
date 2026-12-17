extends SceneTree
## Live animation contracts shared by gameplay and the two book previews.
const Technique = preload("res://src/world/technique_effect_3d.gd")
const Profiles = preload("res://src/world/technique_presentation.gd")
const Accent = preload("res://src/world/spell_accent.gd")
var failures := 0

func _init() -> void:
	_run.call_deferred()

func expect(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)

func _run() -> void:
	var original := OS.get_environment(LookProfile.QUALITY_VARIABLE)
	OS.set_environment(LookProfile.QUALITY_VARIABLE, "high")
	_check_flight_shapes()
	_check_spells()
	_check_techniques()
	_check_motion()
	_check_ambient()
	if original.is_empty():
		OS.unset_environment(LookProfile.QUALITY_VARIABLE)
	else:
		OS.set_environment(LookProfile.QUALITY_VARIABLE, original)
	await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("effect motion: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

func _spell(id: int, power: int, target: Variant = null) -> WorldEffect3D:
	var effect := WorldEffect3D.new()
	root.add_child(effect)
	effect.configure(id, Vector3.ZERO, target, power)
	effect.set_process(false)
	return effect

func _check_flight_shapes() -> void:
	const Materials = preload("res://src/world/spell_visual_material.gd")
	var fire := Materials.energy(Color.WHITE, 5, true, 2)
	var frost := Materials.energy(Color.WHITE, 5, true, 84)
	expect(fire != frost and fire == Materials.energy(Color.WHITE, 5, true, 2),
		"concurrent casts with one palette share only the matching core")
	expect(fire.next_pass.get_shader_parameter("shape") == 2 and frost.next_pass.get_shader_parameter("shape") == 84,
		"the correct silhouettes reach the glow pass")
	expect(Materials.energy(Color.WHITE, 5, true, 254) == Materials.energy(Color.WHITE, 5, true, 255),
		"unknown effects share the default glint")

func _check_spells() -> void:
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/spells/catalog.json"))
	var ids := {14: true, 17: true}
	for row: Dictionary in catalog.spells:
		ids[int(row.visual)] = true
	for id: int in ids:
		var grid := Accent.layout(id)
		expect(grid.x > 0 and grid.y > 0 and grid.x * grid.y <= 256, "valid mesh budget for %d" % id)
		var spell := _spell(id, 1)
		spell.configure_timing(0.45, 0.0)
		spell._process(0.44)
		var accent := spell.get_node_or_null("SpellAccent") as MeshInstance3D
		expect(accent != null and not accent.visible, "no early accent for %d" % id)
		spell._process(0.23)
		if accent != null:
			expect(accent.visible and accent.layers == 1, "accent appears at impact")
			expect(accent.mesh.get_surface_count() == 1 and accent.mesh.get_faces().size() == 6 * grid.x * grid.y,
				"one indexed strip surface for %d" % id)
		spell.free()
	var a := _spell(84, 1, Vector3.RIGHT * 4)
	var b := _spell(84, 10, Vector3.RIGHT * 7)
	for spell in [a, b]:
		spell.configure_timing(0.45, 0.33)
		spell._process(0.77)
		expect(not spell._accent.visible, "flight does not publish an early impact")
		spell._process(0.12)
	a._process(0.11)
	expect(a._accent.mesh == b._accent.mesh and a._accent.material_override != b._accent.material_override,
		"concurrent frost casts share the strip mesh and keep separate clocks")
	expect(is_equal_approx(a._accent._ink.get_shader_parameter("phase"), 0.2)
		and is_equal_approx(b._accent._ink.get_shader_parameter("phase"), 0.1), "independent normalized times")
	expect(a._accent.position.is_equal_approx(Vector3.RIGHT * 4), "ribbons land at the impact point")
	a.free()
	b.free()
	for power in [1, 5, 10]:
		var area := _spell(86, power, Vector3.RIGHT * 4)
		area.configure_area(2.5, "burst")
		area.configure_timing(0.45, 0.3)
		area._process(1.4)
		expect(area._accent.position.is_equal_approx(Vector3.RIGHT * 4), "reverse burst stays on its tile")
		expect(is_equal_approx((area._ring.mesh as TorusMesh).outer_radius * area._ring.scale.x, 2.5)
			and is_equal_approx(area._accent._ink.get_shader_parameter("area"), 2.5),
			"power does not inflate the burst footprint")
		area.free()
	var unknown := _spell(999, 1)
	expect(unknown._accent == null, "unknown effects get no guessed motif")
	unknown.free()
	OS.set_environment(LookProfile.QUALITY_VARIABLE, "low")
	var low := _spell(1, 1)
	expect(low._accent == null and low._ring.visible, "low retains the basic cues without extra draws")
	low.free()
	OS.set_environment(LookProfile.QUALITY_VARIABLE, "high")

func _check_techniques() -> void:
	var source := Node3D.new()
	var target := Node3D.new()
	root.add_child(source)
	root.add_child(target)
	target.position = Vector3(0.8, 0, -1.2)
	for key: String in Profiles.PROFILES:
		var phase := "shot" if key in Profiles.RANGED else "activate" if key in Profiles.SUPPORT else "strike"
		var hit := Technique.new()
		var miss := Technique.new()
		root.add_child(hit)
		root.add_child(miss)
		hit.configure(key, phase, source, target, true)
		miss.configure(key, phase, source, target, false)
		expect(hit.is_in_group("technique_visual_effects") and miss.is_in_group("technique_visual_effects"),
			key + " counts both combat outcomes toward the live limit")
		if hit.contact > 0.0:
			hit.sample(hit.contact - 0.025)
			miss.sample(miss.contact - 0.025)
			expect(_vertices(hit) == _vertices(miss), key + " hides the outcome before contact")
			if key in ["heavy_blow", "cleave", "flurry", "lunge", "sunder"]:
				var swept := _vertices(hit)
				hit.sample(hit.contact - 0.075)
				expect(_vertices(hit) != swept, key + " moves during the swing")
				hit.sample(hit.contact - 0.025)
				expect(_vertices(hit) == swept, key + " is stable when sampling out of order")
		hit.sample(hit.contact + 0.065)
		miss.sample(miss.contact + 0.065)
		expect(_vertices(hit).size() > _vertices(miss).size(), key + " limits target cues to hits")
		for v: Vector3 in _vertices(hit):
			expect(v.is_finite(), key + " has finite geometry")
		hit.sample(hit.lifetime)
		expect(hit._mesh.get_surface_count() == 0, "no residual geometry at expiry")
		hit.free()
		miss.free()
	source.free()
	target.free()

func _vertices(effect: Node3D) -> PackedVector3Array:
	return effect._mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]

func _check_motion() -> void:
	# Use the same equipment, imported rig and playback path as the book.
	var preview := preload("res://src/ui/technique_effect_preview.gd").new()
	root.add_child(preview)
	for key: String in ["heavy_blow", "cleave", "flurry", "executioners_stroke", "lunge",
			"hamstring", "measured_strike", "sunder", "riposte"]:
		preview.set_technique({"key": key})
		preview.set_process(false)
		preview.stage.process_mode = Node.PROCESS_MODE_DISABLED
		var actor := preview.source
		var cue := actor.combat_presentation
		var phase := "counter" if key == "riposte" else "strike"
		actor.animation_player.advance(0.2)
		preview._emit_cue(key, phase, true)
		actor._advance_facing_offset(1.0)
		var effect := preview.effects.get_child(0)
		expect(not effect.is_in_group("technique_visual_effects"), key + " keeps previews out of the live limit")
		expect(effect._attached_trail, key + " uses one posed trail instead of a second sweep")
		var contact := Profiles.contact_delay(key, phase, 1.5)
		for i in 20:
			actor.animation_player.advance(contact / 20.0)
			actor.get_skeleton().force_update_all_bone_transforms()
			cue.update_pose()
		var tip: Vector3 = actor.weapon_trail_tip()
		var local := tip - actor.global_position
		expect(local.x > 1.0 and absf(local.z) < 0.65, key + " crosses the target direction at contact")
		expect(cue._trail.size() >= 2 and cue._trail.size() <= 12, key + " records a bounded history")
		if not cue._trail.is_empty():
			expect(cue.to_global(cue._trail.back().tip).is_equal_approx(tip), key + " tracks the current pose")
		actor.set_combat_cues_allowed(false)
		expect(cue._trail.is_empty() and cue._mesh.get_surface_count() == 0, "LOD clears the paused trail")
		actor.set_combat_cues_allowed(true)
		cue._trace(Vector3.ZERO, Vector3.LEFT, 0.22)
		cue._trace(Vector3.RIGHT * 4, Vector3.RIGHT * 3, 0.24)
		expect(cue._trail.size() == 1, "a discontinuous pose starts a new trail")
		cue._trace(Vector3.RIGHT * 4, Vector3.RIGHT * 3, 0.45)
		expect(cue._trail.size() == 1, "a slow frame cannot smear an old pose")
		actor.set_combat_effects_enabled(false)
		expect(cue._trail.is_empty() and cue._trail_contact == 0.0, "effects off clears the strike")
		actor.set_combat_effects_enabled(true)
	# Landing wakes the actor controller after the preview's manual leap.
	# A stale facing here turns the strike through 90 degrees.
	preview.set_technique({"key": "charge"})
	preview.set_process(false)
	var charger := preview.source
	for i in 27:
		preview._process(1.0 / 30.0)
		if charger.is_physics_processing():
			charger._physics_process(1.0 / 30.0)
		charger.animation_player.advance(1.0 / 30.0)
	charger.get_skeleton().force_update_all_bone_transforms()
	var towards := (preview.target.global_position - charger.global_position).normalized()
	var point: Vector3 = charger.weapon_trail_tip()
	expect((-charger.global_basis.z).dot(towards) > 0.99 and (point - charger.global_position).dot(towards) > 1.0,
		"the charge finishes facing the target and strikes in the leap direction")
	preview.set_technique({"key": "aimed_shot"})
	preview.source.animation_player.advance(0.4)
	preview.source.combat_presentation.update_pose()
	preview._emit_cue("aimed_shot", "shot", true)
	var shot := preview.effects.get_child(0)
	expect(shot.to_global(shot._release_point).is_equal_approx(preview.source.ranged_release_origin()),
		"the release cue uses the projectile launch position")
	preview.free()

func _check_ambient() -> void:
	var fx := PresentationEffects.new()
	root.add_child(fx)
	var map := WorldManifest.new()
	map.data = {"environment": {"presentation": {"mist": {"enabled": true, "density": 0.5}}}}
	fx.bind(map)
	var focus := Vector3(123, 30, -72)
	fx.update(focus, 0, 0, 0, Color.WHITE, 0.1, false)
	expect(fx._motes == null, "no batch allocated with particles off")
	fx.update(focus, 0, 0, 0, Color.WHITE, 0.1)
	var batch := fx._motes.multimesh
	var count := batch.visible_instance_count
	expect(fx._motes.visible and count == PresentationEffects.MOTE_COUNT / 2, "mist density sets the count")
	OS.set_environment(LookProfile.QUALITY_VARIABLE, "medium")
	fx.update(-focus, 180, 0, 0, Color.WHITE, 0.1)
	expect(fx._motes.global_position == -focus and batch.visible_instance_count < count,
		"medium reduces the field after a focus change")
	fx.update(focus, 0, 1.0, 0, Color.WHITE, 0.1)
	expect(not fx._motes.visible, "rough weather suppresses the motes")
	OS.set_environment(LookProfile.QUALITY_VARIABLE, "low")
	fx.update(focus, 0, 0, 0, Color.WHITE, 0.1)
	expect(not fx._motes.visible, "low quality hides the field")
	OS.set_environment(LookProfile.QUALITY_VARIABLE, "high")
	fx.update(focus, 0, 0, 0, Color.WHITE, 0.1)
	expect(fx._motes.visible and fx._motes.multimesh == batch, "a restored field reuses its mesh")
	fx.bind(null)
	expect(not fx._motes.visible, "map teardown clears the motes")
	fx.free()
	var weather := Weather3D.new()
	root.add_child(weather)
	weather.place_fire(focus, 2, Vector2i.ZERO)
	var fire := weather._fires[Vector2i.ZERO] as GPUParticles3D
	var shell := (fire.get_node("Flame") as MeshInstance3D).mesh as BoxMesh
	var material := shell.material as ShaderMaterial
	expect(material.get_shader_parameter("flame_color") == Weather3D.FIRE_COLOURS[2], "pyre uses its own palette")
	for quality: String in ["low", "medium", "high"]:
		OS.set_environment(LookProfile.QUALITY_VARIABLE, quality)
		weather.refresh_graphics()
		expect(material.get_shader_parameter("steps") == Weather3D.PLUME_SAMPLES[LookProfile.quality()],
			quality + " uses the correct fire budget")
	for kind in range(1, Weather3D.FALLS.size()):
		var sky := [kind, 80, 10, 0, 0, 75, 0]
		weather.set_state(sky, sky, 0.0, true, true)
		var emitter := weather._falls[Weather3D.FALLS[kind]] as GPUParticles3D
		var ink := (emitter.draw_pass_1 as QuadMesh).material as ShaderMaterial
		expect(ink.get_shader_parameter("kind") == kind, "correct precipitation shape")
		expect(ink.get_shader_parameter("direction") == (emitter.process_material as ParticleProcessMaterial).direction,
			"precipitation matches the current wind")
	weather.set_effects_enabled(false)
	expect(not fire.get_node("Flame").visible and fire.get_node("StillFlame").visible, "static fallback")
	weather.set_effects_enabled(true)
	expect(fire.emitting and fire.get_node("Flame").visible and not fire.get_node("StillFlame").visible,
		"the plume and cinders return together")
	weather.free()
