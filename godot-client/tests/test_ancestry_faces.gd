extends "res://tests/integration/character_fidelity.gd"
## Exercise all eight deterministic poses of each native ancestry face.
## Compare the final surfaces with the same compaction as the shipping path.
const Fit := preload("res://src/actors/character_proportions.gd")
var check_count := 0
var report := {}
var flips := []
var named := {}


func _verify(ok: bool, message: String) -> void:
	check_count += 1
	if not ok:
		errors += 1
		if errors <= 10:
			push_error(message)


func _inspect(mesh: MeshInstance3D, row: Dictionary, tag: String, seen: Dictionary) -> void:
	var source := mesh.get_meta(Fit.SOURCE_META) as Mesh
	var actual := mesh.mesh
	var part := str(mesh.name)
	row.parts.append(part)
	var count_ok := actual != null and actual.get_surface_count() == source.get_surface_count()
	_verify(count_ok, tag + " surface count")
	if not count_ok:
		return
	for s in actual.get_surface_count():
		var before := source.surface_get_arrays(s)
		var blends := source.surface_get_blend_shape_arrays(s)
		var lods := Fit.LODS._surface_lods(source, s)
		Fit.compact(before, blends, lods)
		var after := actual.surface_get_arrays(s)
		var rest: PackedVector3Array = before[Mesh.ARRAY_VERTEX]
		var points: PackedVector3Array = after[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = after[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = after[Mesh.ARRAY_INDEX]
		_verify(rest.size() == points.size(), tag + " vertex count")
		if rest.size() != points.size():
			continue
		for channel in [Mesh.ARRAY_INDEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_TEX_UV]:
			_verify(before[channel] == after[channel], "%s preserved %s channel %d" % [tag, part, channel])
		var moved := PackedByteArray()
		moved.resize(points.size())
		for k in points.size():
			var d := points[k].distance_to(rest[k]) * 1000.0
			_verify(points[k].is_finite() and (normals.is_empty() or normals[k].is_finite()), tag + " finite")
			# Include stationary copies of moving points at mesh boundaries.
			if seen.has(rest[k]):
				row.shared += 1
				_verify(points[k].distance_to(seen[rest[k]]) < .000002, tag + " shared position")
			seen[rest[k]] = points[k]
			if d < .001:
				continue
			moved[k] = 1
			row.moved += 1
			row.peak_mm = maxf(row.peak_mm, d)
		for j in range(0, indices.size() - 2, 3):
			var a := indices[j]
			var b := indices[j + 1]
			var c := indices[j + 2]
			if moved[a] + moved[b] + moved[c] == 0:
				continue
			var n := (rest[b] - rest[a]).cross(rest[c] - rest[a])
			if n.length() < 1e-9:
				continue
			row.triangles += 1
			var m := (points[b] - points[a]).cross(points[c] - points[a])
			if n.dot(m) <= 0:
				row.flips += 1
				flips.append([tag, part, j / 3, n.length() * 5e5, str(rest[a]), str(rest[b]), str(rest[c])])
				_verify(false, "%s reversed %s triangle %d" % [tag, part, j / 3])


func _assess(model: String, kind: int) -> void:
	var variants := {}
	var count := Looks.RELATIVES.size()
	for key in 80:
		var source := {"kind": 2, "actor_id": 642, "actor_type": kind, "npc_id": 1810 + key,
			"x": 0, "y": 0, "rotation": 0, "name": ""}
		var dto := Looks.present(source, {}, {}, model)
		var code := Looks._seed(source, Looks._identity(source, {}), model) % count
		variants[code] = dto
		if variants.size() == count:
			break
	_verify(variants.size() == count, model + " complete shape coverage")
	if variants.size() != count:
		return
	for key: String in named:
		if named[key].model == model:
			variants[key] = {"npc_shape": named[key].shape}
	var actor := _spawn_npc(variants[0], model, 2)
	var native_model := actor.get_node("NativeModel") as Node3D
	var rig := actor.get_skeleton()
	var frame := Fit.face_frame(native_model, rig, model)
	_verify(frame.eye_left.is_finite() and frame.eye_right.is_finite(), model + " finite eye pivots")
	_verify(absf(frame.eye_left.z - frame.eye_right.z) < .012, model + " eye depths")
	var rows := []
	for k: Variant in variants:
		var shape: Dictionary = variants[k].npc_shape
		if k is String or int(k) > 0:
			Fit.apply(native_model, rig, shape, model)
		var row := {"id": k, "triangles": 0, "shared": 0, "peak_mm": 0.0,
			"moved": 0, "flips": 0, "parts": []}
		var seen := {}
		for node in native_model.find_children("*", "MeshInstance3D", true, false):
			if node.has_meta(Fit.SOURCE_META):
				_inspect(node, row, model + "/" + str(k), seen)
		_verify(row.moved > 20 and row.triangles > 20, model + " active shape " + str(k))
		rows.append(row)
	report[model] = rows
	print("ANCESTRY ", model, " ", rows.size(), " shapes, ", rows[0].parts, ", errors ", errors)
	actor.free()


func _run() -> void:
	stage = Node3D.new()
	root.add_child(stage)
	var data := _registry()
	var people: Dictionary = data.npc_characters.npcs
	var args := OS.get_cmdline_user_args()
	if "--named" in args:
		args.remove_at(args.find("--named"))
		named = data.portraits
	for person: Dictionary in people.values():
		var model: String = person.model
		if report.has(model) or model.begins_with("luminous_"):
			continue
		_assess(model, int(person.actorType))
		await process_frame
	_verify(report.size() == 2 * (Looks.ANCESTRIES.size() - 1), "All native ancestry models exercised")
	for key: String in named:
		var body := str(named[key].model)
		_verify(body.begins_with("luminous_") or report.has(body), key + " tested ancestry")
	if not args.is_empty():
		var fp := FileAccess.open(args[0], FileAccess.WRITE)
		_verify(fp != null, "Writable results file")
		if fp != null:
			fp.store_string(JSON.stringify({"models": report, "flips": flips,
				"checks": check_count, "failures": errors}, "\t"))
			fp.close()
	stage.free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("ANCESTRY DONE ", report.size(), " models ", check_count, " checks ", errors, " failures, ", flips.size(), " flips")
	quit(1 if errors else 0)
