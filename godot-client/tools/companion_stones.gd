extends SceneTree
## Bind each of the portrait subjects in a faceted crystal for the
## inventory, hotbar and trading windows. Run after companion_portraits.gd.
const PORTRAITS = preload("res://tools/companion_portraits.gd")
const SIDE := 192
const EDGE := Color("24191f")
const FLARE := Color("fff5b3")
const GEM := {
	"river_otter": Color("53e8ec"),
	"red_fox": Color("ff884a"),
	"jackalope": Color("ddaeff"),
	"mossback_badger": Color("ffd582"),
	"sapphire_peafowl": Color("55e5f9"),
	"crystalback_tortoise": Color("60a9ff"),
	"crown_antler_stag": Color("ffe9aa"),
	"mossback_boar": Color("ec924a"),
	"puma": Color("ffc25c"),
	"ember_leaf_spirit": Color("d2ed68"),
	"moss_badger": Color("a3e89a"),
	"arcane_crystal_automaton": Color("b78cff"),
	"plains_griffin": Color("91eaff"),
	"moorland_dire_wolf": Color("dddaca"),
	"crystal_dire_wolf": Color("81bbff"),
	"moss_bear": Color("96ef77"),
	"gloom_wyvern": Color("d093fd"),
	"rune_stone_golem": Color("efb66c"),
	"crystal_cave_spider": Color("9376f1"),
	"emerald_canopy_dragon": Color("5bf6a4"),
	"lantern_goblin": Color("ffc659"),
	"sapling_sprite": Color("a8ed5b"),
	"sporefolk": Color("8dd29d"),
	"imp": Color("ff5544"),
	"snapping_turtle": Color("61df8d"),
	"skeleton": Color("dac7fc"),
	"zombie": Color("96a265"),
	"drowned_pirate": Color("4adebc"),
	"glacier_harpy": Color("8bccf7"),
	"tidal_claw_construct": Color("51dacd"),
	"glacier_crab": Color("7e9bdd"),
	"crag_ogre": Color("db853f"),
	"living_spellbook": Color("c2a4fd"),
	"viridian_basilisk": Color("71fc45"),
	"mimic": Color("e4b23b"),
	"ironhorn_minotaur": Color("ffa178"),
	"animated_sword": Color("82bad9"),
	"stormmane_lion": Color("f4c14b"),
	"spectral_forest_knight": Color("88f7a4"),
	"amethyst_stone_golem": Color("c182ef"),
	"giant_praying_mantis": Color("c5ed50"),
	"shadow_warg": Color("9f93e3"),
	"moonlit_unicorn": Color("efb9fb"),
	"manticore": Color("e06649"),
	"spectral_moors_knight": Color("74e6d8"),
	"amethyst_scorpion": Color("ba71fc"),
	"cerberus": Color("fe7542"),
	"vampire": Color("ed4475"),
	"storm_chimera": Color("78caff"),
	"black_iron_death_knight": Color("897afb"),
}

static func _cut(v: Vector2) -> float:
	return maxf(v.abs().x, maxf(v.abs().y, (absf(v.x) + absf(v.y)) * 0.707107))

static func _stone(tone: Color) -> Image:
	var result := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	# A chamfered gold rim around eight individually lit crystal facets.
	for y in SIDE:
		for x in SIDE:
			var v := (Vector2(x, y) + Vector2(0.5, 0.5)) / SIDE * 2.0 - Vector2.ONE
			var r := _cut(v)
			if r > 0.965: continue
			var side := roundf(v.angle() / (PI * 0.25)) * PI * 0.25
			var facing := Vector2.from_angle(side)
			var light := clampf(0.54 - facing.dot(Vector2(0.32, 0.45)), 0.0, 1.0)
			var seam := absf(v.dot(facing.orthogonal()))
			var metal := Color("82603c").lerp(FLARE, light)
			var tint := Color("101620").lerp(tone, 0.4 + light * 0.45)
			var color := EDGE
			if r < 0.93: color = metal
			if r < 0.895: color = Color("412e20")
			if r < 0.87: color = tint.lightened(0.12) if seam < 0.12 else tint
			if r < 0.725: color = Color("10141c").lerp(tone, 0.12 + 0.45 * r * r - 0.08 * v.y)
			if absf(r - 0.73) < 0.011: color = tone.lightened(0.42)
			result.set_pixel(x, y, color)
	return result

func _initialize() -> void:
	var dest := "res://assets/ui/items/summons"
	if not OS.get_cmdline_user_args().is_empty(): dest = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(dest)
	var atlas := Image.load_from_file("res://assets/ui/companion_portraits.png")
	var ordered: Array = PORTRAITS.SPECIES.keys()
	ordered.sort()
	var sheet := Image.create_empty(5 * 96, ceili(ordered.size() / 5.0) * 96, false, Image.FORMAT_RGBA8)
	for i in ordered.size():
		var species: String = PORTRAITS.SPECIES[ordered[i]]
		var cell := Vector2i(i % 5, floori(i / 5.0))
		var frame := _stone(GEM[species])
		var face := atlas.get_region(Rect2i(cell * SIDE, Vector2i.ONE * SIDE))
		face.resize(149, 149, Image.INTERPOLATE_LANCZOS)
		var shadow := face.duplicate() as Image
		shadow.convert(Image.FORMAT_RGBA8)
		for y in shadow.get_height():
			for x in shadow.get_width():
				shadow.set_pixel(x, y, Color(EDGE, shadow.get_pixel(x, y).a * 0.8))
		frame.blend_rect(shadow, Rect2i(Vector2i.ZERO, shadow.get_size()), Vector2i(23, 28))
		frame.blend_rect(face, Rect2i(Vector2i.ZERO, face.get_size()), Vector2i(21, 20))
		for y in range(-14, 15):
			for x in range(-12, 13):
				if sqrt(abs(x) / 12.0) + sqrt(abs(y) / 14.0) <= 1.0:
					frame.set_pixel(x + 39, y + 31, FLARE)
		frame.fix_alpha_edges()
		frame.resize(96, 96, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(frame, Rect2i(0, 0, 96, 96), cell * 96)
		if frame.save_png(dest.path_join(species + ".png")) != OK:
			quit(1)
			return
	if not OS.get_cmdline_user_args().is_empty():
		sheet.save_png(dest.path_join("preview.png"))
	print("Stone icons ", ordered.size())
	quit(0)
