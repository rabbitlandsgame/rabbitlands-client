extends SceneTree
## Offline only. Use the same Godot executable and GPU lock as the starting
## looks. One neutral, identically lit model per body makes cuts comparable.
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const RENDERER := preload("res://src/ui/leaderboard_portraits.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The hairstyle atlas needs the real renderer.")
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
	renderer._viewport.size = Vector2i.ONE * HAIR.CELL * 2
	var limit := HAIR.COLUMNS * HAIR.CELL
	var atlas := Image.create(limit, limit, false, Image.FORMAT_RGBA8)
	var count := 0
	for actor_type: int in [0, 1]:
		for card: Dictionary in HAIR.choices(actor_type, PortraitCustomization.LATEST):
			var appearance := {"skin": 2, "eyes": 2, "hair": AppearanceVariants.pack_hair(0, 2),
				"shirt": 6, "pants": 2, "boots": 0}
			var look := {"actor_type": actor_type, "appearance": HAIR.apply(appearance, card)}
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
			var texture := await renderer._render_ready(look, 1, turn, framing)
			if texture == null:
				push_error("No portrait for %s on body %d" % [card.name, actor_type])
				quit(1)
				return
			var image := texture.get_image()
			image.convert(Image.FORMAT_RGBA8)
			image.resize(HAIR.CELL, HAIR.CELL, Image.INTERPOLATE_LANCZOS)
			atlas.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), HAIR.rect(actor_type, card.id).position)
			count += 1
	renderer.clear()
	renderer.queue_free()
	for frame: int in 6:
		await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	RLHeadLibrary.clear()
	GlbSceneCache.clear()
	NativeAnimationImporter.clear()
	RLHeadRig.clear_caches()
	if count == 0 or atlas.save_png(ProjectSettings.globalize_path(HAIR.ATLAS)) != OK:
		push_error("Could not save hairstyle atlas")
		quit(1)
		return
	print("Baked %d hairstyle portraits" % count)
	quit()
