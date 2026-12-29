extends SceneTree
## Portrait sheet from the shipped creature scenes. Run with a rendering
## device and --path godot-client --script res://tools/companion_portraits.gd.
## No editor imports of the loose native models.
const SPECIES := {
	"Amethyst Scorpion": "amethyst_scorpion",
	"Animated Sword": "animated_sword",
	"Arcane Crystal Automaton": "arcane_crystal_automaton",
	"Badger": "mossback_badger",
	"Cave Spider": "crystal_cave_spider",
	"Cerberus": "cerberus",
	"Crag Ogre": "crag_ogre",
	"Crown Stag": "crown_antler_stag",
	"Crystal Wolf": "crystal_dire_wolf",
	"Crystalback Tortoise": "crystalback_tortoise",
	"Death Knight": "black_iron_death_knight",
	"Drowned Pirate": "drowned_pirate",
	"Ember Leaf Spirit": "ember_leaf_spirit",
	"Emerald Dragon": "emerald_canopy_dragon",
	"Forest Knight": "spectral_forest_knight",
	"Geode Golem": "amethyst_stone_golem",
	"Glacier Crab": "glacier_crab",
	"Glacier Harpy": "glacier_harpy",
	"Gloom Wyvern": "gloom_wyvern",
	"Imp": "imp",
	"Ironhorn Minotaur": "ironhorn_minotaur",
	"Jackalope": "jackalope",
	"Lantern Goblin": "lantern_goblin",
	"Living Spellbook": "living_spellbook",
	"Manticore": "manticore",
	"Mimic": "mimic",
	"Moonlit Unicorn": "moonlit_unicorn",
	"Moor Revenant": "spectral_moors_knight",
	"Moorland Wolf": "moorland_dire_wolf",
	"Moss Badger": "moss_badger",
	"Moss Bear": "moss_bear",
	"Moss Boar": "mossback_boar",
	"Otter": "river_otter",
	"Plains Griffin": "plains_griffin",
	"Praying Mantis": "giant_praying_mantis",
	"Puma": "puma",
	"Red Fox": "red_fox",
	"Rune Golem": "rune_stone_golem",
	"Sapling Sprite": "sapling_sprite",
	"Sapphire Peafowl": "sapphire_peafowl",
	"Shadow Warg": "shadow_warg",
	"Skeleton": "skeleton",
	"Snapping Turtle": "snapping_turtle",
	"Sporefolk": "sporefolk",
	"Storm Chimera": "storm_chimera",
	"Stormmane Lion": "stormmane_lion",
	"Tidal Construct": "tidal_claw_construct",
	"Vampire": "vampire",
	"Viridian Basilisk": "viridian_basilisk",
	"Zombie": "zombie",
}
const SIDE := 192
var stage := SubViewport.new()
var camera := Camera3D.new()

func _initialize() -> void:
	start.call_deferred()

func start() -> void:
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	stage.size = Vector2i(1024, 1024)
	stage.transparent_bg = true
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	stage.own_world_3d = true
	stage.msaa_3d = Viewport.MSAA_4X
	root.add_child(stage)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.environment = Environment.new()
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("f3edff")
	camera.environment.ambient_light_energy = 0.64
	stage.add_child(camera)
	_light(Vector3(-41, 32, 0), Color("ffe2b6"), 1.95)
	_light(Vector3(-20, -72, 0), Color("c0e1ff"), 0.95)
	_light(Vector3(-36, 152, 0), Color("ffdda5"), 2.35)
	var packed := Image.create_empty(SIDE * 5, ceili(SPECIES.size() / 5.0) * SIDE, false, Image.FORMAT_RGBA8)
	var i := 0
	var names: Array = SPECIES.keys()
	names.sort()
	for label: String in names:
		var key: String = SPECIES[label]
		# Lantern Goblin uses actor type 624, which shares its model with Mire Goblin.
		var model: Dictionary = registry.models[registry.actorTypes["624"] if key == "lantern_goblin" else key]
		var doc := GLTFDocument.new()
		var data := GLTFState.new()
		if doc.append_from_file(model.scene, data) != OK:
			printerr("Cannot read ", key)
			quit(1)
			return
		var actor := doc.generate_scene(data) as Node3D
		stage.add_child(actor)
		var rot: float = model.import.get("forwardAxisCorrectionDegreesY", 0)
		actor.rotation_degrees.y = rot + (136.0 if key == "sapphire_peafowl" else 216.0)
		var box := AABB()
		for node: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
			var part := node.global_transform * node.get_aabb()
			box = part if box.size.is_zero_approx() else box.merge(part)
		var span := maxf(box.size.length(), 0.03)
		var center := box.get_center()
		camera.position = center + Vector3(0, 0.45, 1.8) * span
		camera.look_at(center)
		camera.near = span * 0.05
		camera.far = span * 5.0
		camera.size = span * 1.24
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var raw := stage.get_texture().get_image()
		var rect := raw.get_used_rect()
		if rect.size.x < 5:
			printerr("Empty view ", key)
			quit(1)
			return
		var cell := Image.create_empty(maxi(rect.size.x, rect.size.y) + 12, maxi(rect.size.x, rect.size.y) + 12, false, Image.FORMAT_RGBA8)
		raw.convert(Image.FORMAT_RGBA8)
		cell.blit_rect(raw, rect, (cell.get_size() - rect.size) / 2)
		cell.fix_alpha_edges()
		cell.resize(SIDE, SIDE, Image.INTERPOLATE_LANCZOS)
		packed.blit_rect(cell, Rect2i(0, 0, SIDE, SIDE), Vector2i((i % 5) * SIDE, floori(i / 5.0) * SIDE))
		actor.free()
		i += 1
	var dest := "res://assets/ui/companion_portraits.png"
	if not OS.get_cmdline_user_args().is_empty(): dest = OS.get_cmdline_user_args()[0]
	var error := packed.save_png(dest)
	print("Companion portraits ", names.size(), " · ", error_string(error))
	quit(0 if error == OK else 1)

func _light(orientation: Vector3, tint: Color, strength: float) -> void:
	var source := DirectionalLight3D.new()
	source.rotation_degrees = orientation
	source.light_color = tint
	source.light_energy = strength
	stage.add_child(source)
