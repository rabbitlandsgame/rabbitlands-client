extends SceneTree
## Measure normal slopes and stitch coverage in the two fitted atlases.
## This keeps thread, piping, clasps and buckles on their authored UVs.
## Godot --headless --path godot-client --script res://tools/bake_wardrobe_finish.gd
const FITTED := preload("res://src/actors/fitted_human_wardrobe.gd")
const OUTPUT := "res://assets/actors/wardrobe_finish/"
const SIZE := 1024
var failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for scene: String in FITTED.FITTED:
		var model := GlbSceneCache.instantiate(FITTED.FITTED[scene])
		var sex := "female" if scene == FITTED.FEMALE else "male"
		for name: String in ["shirt", "pants"]:
			var part := model.find_child("wardrobe_" + name, true, false) as MeshInstance3D
			var material := part.mesh.surface_get_material(0) as StandardMaterial3D
			var atlas := material.albedo_texture.get_image()
			if atlas == null or atlas.get_size() != Vector2i(SIZE, SIZE):
				push_error("Unexpected wardrobe atlas " + scene)
				failed = true
				continue
			_measure(atlas, sex, name == "shirt")
		model.free()
	GlbSceneCache.clear()
	print("Wardrobe lighting bake ", "failed" if failed else "complete")
	quit(1 if failed else 0)


func _measure(atlas: Image, sex: String, shirt: bool) -> void:
	if atlas.is_compressed():
		atlas.decompress()
	atlas.convert(Image.FORMAT_L8)
	var h := atlas.get_data()
	var normal := PackedByteArray()
	normal.resize(SIZE * SIZE * 3)
	var stitch := PackedByteArray()
	if shirt:
		stitch.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var i := x + y * SIZE
			var l := h[maxi(0, x - 1) + y * SIZE]
			var r := h[mini(SIZE - 1, x + 1) + y * SIZE]
			var t := h[x + maxi(0, y - 1) * SIZE]
			var b := h[x + mini(SIZE - 1, y + 1) * SIZE]
			# Short gradients catch the raised edging. Take a wider sample
			# for the softer folds on the bias, staying inside a UV island.
			var wide := Vector2.ZERO
			if x > 4 and x < SIZE - 5 and y > 4 and y < SIZE - 5:
				wide = Vector2(h[i - 4] - h[i + 4], h[i + 4 * SIZE] - h[i - 4 * SIZE])
			var slope := Vector2(l - r, b - t) * .0071 + wide.limit_length(64) * .0052
			# Faint alternating flax ridges, narrower and irregular on hide.
			var hide := not shirt and (x > 511 or y > 880)
			var phase := float(x * 2 + y) + .51 * sin(y * .31)
			slope.x += .059 * cos(phase * 1.02) if hide else .090 * sin((x - y * .12) * 1.17)
			slope.y += .042 * sin(phase) if hide else .082 * cos((y + x * .23) * 1.74)
			var n := Vector3(slope.x, slope.y, 1.0).normalized()
			normal[i * 3] = roundi((n.x + 1.0) * 127.5)
			normal[i * 3 + 1] = roundi((n.y + 1.0) * 127.5)
			normal[i * 3 + 2] = roundi((n.z + 1.0) * 127.5)
			if not shirt:
				continue
			# Accent only the bright thread crossing the dark braid and the
			# metal lacing eyes. Leave the player's dyed panels untouched.
			var y_end := 231 if sex == "female" else 256
			if (y < y_end and (abs(x - 256) < 99 or abs(x - 768) < 102)) or (y > 511 and x > 820):
				var ridge := float(h[i]) - (l + r + t + b) * .25
				var weight := smoothstep(4., 38., ridge) * smoothstep(137., 222., h[i])
				if weight > .001:
					stitch[4 * i] = 237
					stitch[4 * i + 1] = 198
					stitch[4 * i + 2] = 131
					stitch[4 * i + 3] = roundi(202 * weight)
	_write(OUTPUT + sex + ("_shirt_n.png" if shirt else "_leather_n.png"), normal, Image.FORMAT_RGB8)
	if shirt:
		_write(OUTPUT + sex + "_thread.png", stitch, Image.FORMAT_RGBA8)


func _write(path: String, data: PackedByteArray, fmt: Image.Format) -> void:
	var field := Image.create_from_data(SIZE, SIZE, false, fmt, data)
	if fmt == Image.FORMAT_RGBA8:
		field.fix_alpha_edges()
	if field.save_png(path) != OK:
		failed = true
	print("Measured ", path)
