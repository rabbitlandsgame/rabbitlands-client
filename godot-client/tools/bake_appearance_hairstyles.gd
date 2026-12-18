extends SceneTree
## Offline only. Use the same Godot executable and GPU lock as the starting
## looks. Pass --faces to measure the face gallery instead of hairstyles.
const BASES := preload("res://src/ui/creation_base_library.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
const FACES := preload("res://src/ui/appearance_faces.gd")
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const RENDERER := preload("res://src/ui/leaderboard_portraits.gd")


func _initialize() -> void:
	run.call_deferred()


# Fit the response of each pixel to a change in each pigment. Measuring the
# actual lit model retains fine strands, shaded roots, and mixed edge pixels.
func response(images: Array[Image], base: Array[Color], probe: Array[Color]) -> Image:
	var slopes: Array[Vector3] = []
	for i: int in 3:
		var delta := HAIR.rgb(probe[i] - base[i])
		slopes.append(delta / delta.length_squared())
	var data := Image.create(HAIR.CELL, HAIR.CELL, false, Image.FORMAT_RGB8)
	for y: int in HAIR.CELL:
		for x: int in HAIR.CELL:
			var neutral := images[0].get_pixel(x, y)
			var weights := Color.BLACK
			for i: int in 3:
				var change := HAIR.rgb(images[i + 1].get_pixel(x, y) - neutral)
				var gain := slopes[i].dot(change)
				weights[i] = minf(gain / HAIR.GAIN, 1.0) if gain > 0.035 else 0.0
			data.set_pixel(x, y, weights)
	return data


func sample(renderer: RENDERER, actor_type: int, cut: Dictionary, turn: float,
		framing: float, fields := {}) -> Array[Image]:
	var samples: Array[Image] = []
	var face := not fields.is_empty()
	for i: int in range(-1, 3):
		var indices := FACES.NEUTRAL if face else HAIR.NEUTRAL
		if i >= 0:
			indices[i] = FACES.PROBES[i] if face else HAIR.PROBES[i]
		var appearance := {"skin": indices.y, "eyes": indices.z if face else 2,
			"hair": AppearanceVariants.pack_hair(0, indices.x), "shirt": 6 if face else indices.z,
			"pants": 2, "boots": 0}
		appearance.merge(fields)
		var look := {"actor_type": actor_type, "appearance": HAIR.apply(appearance, cut)}
		var texture := await renderer._render_ready(look, 1, turn, framing)
		if texture == null:
			push_error("No portrait for %s on body %d" % [cut.name, actor_type])
			return []
		var image := texture.get_image()
		image.convert(Image.FORMAT_RGBA8)
		if face:
			# Center on the features, leaving the outline of the jaw visible.
			image = image.get_region(Rect2i(130, 137, 290, 290))
		image.resize(HAIR.CELL, HAIR.CELL, Image.INTERPOLATE_LANCZOS)
		samples.append(image)
	return samples


func save(atlas: Image, dyes: Image, portraits_path: String, dyes_path: String, count: int) -> bool:
	if count == 0 or atlas.save_png(ProjectSettings.globalize_path(portraits_path)) != OK \
			or dyes.save_png(ProjectSettings.globalize_path(dyes_path)) != OK:
		push_error("Could not save portrait atlas at " + portraits_path)
		return false
	print("Baked %d portraits and dye maps at %s" % [count, portraits_path])
	return true


func faces(renderer: RENDERER, registry: Dictionary) -> bool:
	renderer._viewport.size = Vector2i.ONE * FACES.CELL * 3
	var w := FACES.COLUMNS * FACES.CELL
	var h := FACES.ROWS * FACES.CELL
	var atlas := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var dyes := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rendered := {}
	for row: Dictionary in BASES.rows(registry, PortraitCustomization.LATEST):
		var actor_type := int(row.look.actor_type)
		if actor_type not in [0, 1]:
			continue
		var cell := FACES.rect(row.id)
		var cut := FACES.cut(actor_type)
		if not cell.has_area() or rendered.has(cell) or cut.is_empty():
			push_error("Missing face atlas entry or reference hairstyle for " + str(row.id))
			return false
		var fields := DESIGNS.face(row.look.appearance, PortraitCustomization.LATEST)
		var samples := await sample(renderer, actor_type, cut, 0.18, 0.31, fields)
		if samples.is_empty():
			return false
		var rect := Rect2i(Vector2i.ZERO, samples[0].get_size())
		atlas.blit_rect(samples[0], rect, cell.position)
		var weights := response(samples, FACES.pigment(actor_type, FACES.NEUTRAL),
			FACES.pigment(actor_type, FACES.PROBES))
		dyes.blit_rect(weights, rect, cell.position)
		rendered[cell] = row.id
	return save(atlas, dyes, FACES.ATLAS, FACES.DYES, rendered.size())


func hairstyles(renderer: RENDERER) -> bool:
	renderer._viewport.size = Vector2i.ONE * HAIR.CELL * 2
	var limit := HAIR.COLUMNS * HAIR.CELL
	var atlas := Image.create(limit, limit, false, Image.FORMAT_RGBA8)
	var dyes := Image.create(limit, limit, false, Image.FORMAT_RGB8)
	var count := 0
	for actor_type: int in [0, 1]:
		for card: Dictionary in HAIR.choices(actor_type, PortraitCustomization.LATEST):
			# Twin buns and symmetric cuts read best from the front,
			# braids from behind. Keep the distinctive tie in the frame.
			var turn := 0.51
			if card.id in [7, 17, 24, 29, 30, 4]:
				turn = 0.13
			elif card.id in [3, 10, 15, 23, 25]:
				turn = 1.29
			elif card.id in [5, 16, 19]:
				turn = 2.24
			elif card.id == 18:
				turn = 2.8
			elif card.id in [26, 28]:
				turn = 0.92
			var framing := 0.37 if card.id in [15, 16, 17, 18] else 0.31
			var samples := await sample(renderer, actor_type, card, turn, framing)
			if samples.is_empty():
				return false
			var rect := Rect2i(Vector2i.ZERO, samples[0].get_size())
			var cell := HAIR.rect(actor_type, card.id)
			atlas.blit_rect(samples[0], rect, cell.position)
			var weights := response(samples, HAIR.pigment(actor_type, HAIR.NEUTRAL),
				HAIR.pigment(actor_type, HAIR.PROBES))
			dyes.blit_rect(weights, rect, cell.position)
			count += 1
	return save(atlas, dyes, HAIR.ATLAS, HAIR.DYES, count)


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The portrait atlas needs the real renderer.")
		quit(1)
		return
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var renderer := RENDERER.new()
	root.add_child(renderer)
	renderer.configure(registry, equipment)
	renderer._load_resources()
	renderer._active = true
	renderer._generation = 1
	renderer._create_stage()
	renderer._viewport.msaa_3d = Viewport.MSAA_8X
	var ok := false
	if "--faces" in OS.get_cmdline_user_args():
		ok = await faces(renderer, registry)
	else:
		ok = await hairstyles(renderer)
	renderer.clear()
	renderer.queue_free()
	for frame: int in 6:
		await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	GlbSceneCache.clear()
	NativeAnimationImporter.clear()
	RLHeadRig.clear_caches()
	quit(0 if ok else 1)
