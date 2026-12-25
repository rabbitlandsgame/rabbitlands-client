extends RefCounted
## Some native bounds include the *unposed* wing, skirt or bind mesh well
## below the actual soles. Use one fixed plane and one steady banner height
## per model, in its native (unscaled) coordinates. Measured from skinned
## stance, guard and travel poses. Preserve authored clearance, e.g. moth
## flight, all airborne phases, and the tip of a trailing root or hem.
const SUPPORT := {
	"amber_lantern_moth": Vector2(0, 1.005),
	"arachne": Vector2(-0.0119, 0.749),
	"arcane_core_colossus": Vector2(0, 1.827),
	"autumn_bark_treant": Vector2(-0.0465, 1.715),
	"azure_axolotl": Vector2(0, 1.832),
	"coal_kobold": Vector2(0, 1.765),
	"crag_ogre": Vector2(0, 1.736),
	"crystalback_tortoise": Vector2(0, 1.646),
	"drowned_pirate": Vector2(0, 1.668),
	"dusk_camel": Vector2(0, 1.604),
	"emerald_canopy_dragon": Vector2(0, 1.552),
	"gargoyle": Vector2(0, 0.815),
	"giant_wasp": Vector2(0, 0.586),
	"glacier_titan": Vector2(0, 1.701),
	"glowhorn_sheep": Vector2(0, 1.746),
	"goose": Vector2(0, 0.919),
	"heartwood_treant": Vector2(-0.0470, 1.718),
	"ice_wolverine": Vector2(0, 1.779),
	"ironhorn_minotaur": Vector2(0, 1.754),
	"jadefeather_raptor": Vector2(0, 1.651),
	"macaw": Vector2(0, 0.548),
	"magpie": Vector2(0, 0.490),
	"mallard_duck": Vector2(0, 0.827),
	"mire_goblin": Vector2(0, 1.792),
	"moonlit_unicorn": Vector2(0, 1.857),
	"moss_bugbear": Vector2(0, 1.737),
	"moss_stone_troll": Vector2(0, 1.735),
	"mossback_badger": Vector2(0, 0.614),
	"mossbound_stone_golem": Vector2(0, 1.082),
	"owlbear": Vector2(0, 1.782),
	"pelican": Vector2(0, 0.772),
	"penguin": Vector2(0, 1.002),
	"pheasant": Vector2(0, 0.536),
	"raven": Vector2(0, 0.712),
	"river_capybara": Vector2(0, 1.693),
	"river_lizardfolk": Vector2(0, 1.782),
	"russet_faun": Vector2(0, 1.986),
	"sapling_sprite": Vector2(0, 0.994),
	"shadow_warg": Vector2(0, 1.695),
	"skeleton": Vector2(0, 1.002),
	"snapping_turtle": Vector2(0, 0.325),
	"snow_yeti": Vector2(0, 1.816),
	"sporefolk": Vector2(0, 1.727),
	"sunmane_foal_dun": Vector2(0, 1.738),
	"swan": Vector2(0, 0.925),
	"thornwood_dryad_queen": Vector2(-0.0034, 1.058),
	"turkey": Vector2(0, 0.830),
	"verdant_cyclops": Vector2(0, 1.752),
	"verdant_treant": Vector2(-0.0147, 1.701),
	"viridian_basilisk": Vector2(0, 1.666),
	"winged_serpent": Vector2(0, 0.397),
}

static func wild_id(config: Dictionary, dto: Dictionary) -> String:
	if dto.get("mount_body", false) or config.get("staticModel", false):
		return ""
	var path := str(config.get("scene", ""))
	if not path.begins_with("res://assets/actors/native/creatures/"):
		return ""
	return path.get_file().get_basename()

static func prepare(id: String, settings: Dictionary) -> void:
	if SUPPORT.has(id) and not settings.has("animatedGroundY"):
		var pose: Vector2 = SUPPORT[id]
		settings.animatedGroundY = pose.x
		settings.animatedTopY = pose.y
