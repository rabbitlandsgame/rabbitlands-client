extends SceneTree
## A half-smile adds one target to each shared head and beard. Inspect the
## packed surfaces directly, without tolerance on any original shape or bind.
var checks := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for sex: String in ["male", "female"]:
		_inspect(RLHeadLibrary.head_path(sex))
	for style: String in ["moustache", "goatee", "short_beard", "full_beard"]:
		_inspect(RLHeadLibrary.beard_path(style))
	GlbSceneCache.clear()
	print("Portrait smile ", checks, " checks, ", failures, " failures")
	quit(0 if failures == 0 else 1)


func _inspect(path: String) -> void:
	var asset := GlbSceneCache.instantiate(path)
	_check(asset != null, path)
	if asset == null:
		return
	var levels := 0
	for node: Node in asset.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh as ArrayMesh
		var label := path.get_file() + " " + str(node.name)
		var saved := var_to_bytes(mesh.get("_surfaces"))
		var result := RLHeadLibrary._with_wry_smile(mesh)
		_check(saved == var_to_bytes(mesh.get("_surfaces")), label + " immutable source")
		_check(result != mesh and result.get_blend_shape_count() == 76
			and result.get_blend_shape_name(75) == &"ex_wry", label + " one new target")
		_check(RLHeadLibrary._with_wry_smile(result) == result, label + " idempotence")
		var smile := -1
		for target in mesh.get_blend_shape_count():
			var key := mesh.get_blend_shape_name(target)
			_check(result.get_blend_shape_name(target) == key, label + " " + key)
			if key == &"ex_smile":
				smile = target
		_check(smile >= 0, label + " original smile")
		if smile < 0 or result == mesh:
			continue
		levels += 1
		var absolute := [0.0, 0.0]
		var half := [0.0, 0.0]
		for i in mesh.get_surface_count():
			var original: Dictionary = mesh.get("_surfaces")[i]
			var extended: Dictionary = result.get("_surfaces")[i]
			var shapes: PackedByteArray = original.blend_shapes
			var changed: PackedByteArray = extended.blend_shapes
			extended.blend_shapes = changed.slice(0, shapes.size())
			_check(var_to_bytes(extended) == var_to_bytes(original), label + " same 75 packed targets, weights and LODs")
			var stride := shapes.size() / 75
			var before := shapes.slice(stride * smile, stride * (smile + 1))
			var after := changed.slice(shapes.size())
			_check(after.size() == stride, label + " target extent")
			var base: PackedByteArray = original.vertex_data
			if base == before:
				_check(base == after, label + " stationary surface unchanged")
				continue
			# Uncompressed float3 positions lead both source and target.
			for vertex in int(original.vertex_count):
				var offset := vertex * 12
				var x := base.decode_float(offset)
				if absf(x) < 0.023:
					continue
				var side := 0 if x < 0.0 else 1
				for axis in 3:
					var coord := offset + axis * 4
					var value := base.decode_float(coord)
					absolute[side] += absf(value - before.decode_float(coord))
					half[side] += absf(value - after.decode_float(coord))
		_check(absolute[0] > .0001 and absolute[1] > .0001
			and absf(half[0] / absolute[0] - .045) < .002
			and absf(half[1] / absolute[1] - 1.0) < .002, label + " asymmetric motion on the same side")
	_check(levels == 3, path + " all three levels")
	asset.free()
