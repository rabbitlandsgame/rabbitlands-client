extends "res://tests/integration/hair_apparent_calibration.gd"
## Measure the light lost to self-shadow on each classic Human cut. Use the
## same fitted hair, camera, masks and forced black/white dyes as the regular
## hair calibration. The probe always bypasses the installed Low correction.
## See docs/colour-calibration.md and tools/colour_calibration/fit_low_hair_light.py.
const LOW := preload("res://src/actors/low_hair_light.gd")


func _calibrate(sex: String) -> void:
	_set_rl_switch(true)
	var low := Stage.spawn(_stage, sex, {}, {}, ActorRenderQuality.Quality.LOW, 9911)
	var medium := Stage.spawn(_stage, sex, {}, {}, ActorRenderQuality.Quality.MEDIUM, 9912)
	for frame in 4:
		await process_frame
	var levels := HIGH_POSITIONS + BETWEEN_POSITIONS
	levels.sort()
	for style: int in STYLES:
		if style == 9: # The two crests already agree across tiers.
			continue
		for finish: int in levels:
			for length: int in SHAPE_GRID:
				if length != 50 and not HIGH_POSITIONS.has(finish):
					continue
				await _sample_pair(low, medium, sex, style, finish, length)
		print("LOW_HAIR_LIGHT ", sex, " ", style)
	low.queue_free()
	medium.queue_free()
	await process_frame
	_set_rl_switch(false)


func _sample_pair(low: ReplicatedActor3D, medium: ReplicatedActor3D,
		sex: String, style: int, finish: int, length: int) -> void:
	var look := {"facial_hair": 0, "hair_length": length, "hair_volume": 50}
	look.merge(_finish_look(finish), true)
	var show_low := func(mesh: MeshInstance3D) -> bool: return _is_legacy_hair(mesh, low)
	var show_mid := func(mesh: MeshInstance3D) -> bool: return _is_legacy_hair(mesh, medium)
	var mask := PackedInt32Array()
	var mid_mask := PackedInt32Array()
	var measured := []
	for dye: Vector3 in [Vector3.ZERO, Vector3.ONE]:
		await _apply_forced(low, sex, look, style, dye)
		LOW.restore(low.get_node("NativeModel") as Node3D)
		await _apply_forced(medium, sex, look, style, dye)
		if mask.is_empty():
			mask = await _mask(low, show_low)
			mid_mask = await _mask(medium, show_mid)
		if mask.is_empty() or mid_mask.is_empty():
			push_error("Missing hair pixels for %s %d" % [sex, style])
			return
		var mid := await _mean(medium, show_mid, mid_mask)
		var surfaces := []
		for mesh: MeshInstance3D in HighHairAppearance._hair_nodes(low.get_node("NativeModel") as Node3D):
			if not mesh.is_visible_in_tree() or mesh.mesh == null or not show_low.call(mesh):
				continue
			for index in mesh.mesh.get_surface_count():
				var base := mesh.get_surface_override_material(index)
				var probe := LOW.material(base, Vector2.ZERO)
				if probe != null:
					surfaces.append([mesh, index, base, probe])
					mesh.set_surface_override_material(index, probe)
		if surfaces.is_empty():
			push_error("Missing hair material for %s %d" % [sex, style])
			return
		var dark := await _mean(low, show_low, mask)
		for surface: Array in surfaces:
			surface[3].set_shader_parameter("visibility", Vector2.ONE)
		var lit := await _mean(low, show_low, mask)
		for surface: Array in surfaces:
			surface[0].set_surface_override_material(surface[1], surface[2])
		measured.append({"dye": _array(dye), "test": [_array(dark), _array(lit)], "mid": _array(mid)})
	_report.instances.append({"sex": sex, "style": style, "s": finish, "length": length, "measured": measured})
