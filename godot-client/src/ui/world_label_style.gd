extends RefCounted
## Rasterize world text at higher resolution, then draw it at its intended size.
## Small Label3D glyphs otherwise get enlarged by the viewport stretch and look
## heavier than the player's canvas labels, despite using the same typeface.
const RASTER_SCALE := 4
## Layer 20 is drawn only by WorldTextOverlay, after the world effects.
const RENDER_LAYER := 1 << 19
const ITEM_TIERS := preload("res://src/state/item_instance_tiers.gd")
const TextColors := preload("res://src/ui/text_colors.gd")
const Strength := preload("res://src/ui/creature_strength.gd")

## These bodies have their own scale and ranged animation data.
static func is_landfall_creature(dto: Dictionary) -> bool:
	var type_id := int(dto.get("actor_type", -1))
	return type_id >= 800 and type_id < 1000

## All creature families share the rank-one packet. A reserved name prefix
## identifies rares, including the named scout in a field hunt.
static func is_ranked_creature(dto: Dictionary) -> bool:
	return int(dto.get("boss_rank", 0)) == 1 and int(dto.get("kind", 0)) == 5

static func is_rare_spawn(dto: Dictionary) -> bool:
	return is_ranked_creature(dto) and str(dto.get("name", "")).begins_with("Rare ")

## Keep rank prefixes off the nameplate and preserve the complete server
## name for the combat log and targeting.
static func nameplate_text(dto: Dictionary) -> String:
	var title := str(dto.get("name", "Unknown actor"))
	if is_ranked_creature(dto):
		for prefix: String in ["Rare ", "Miniboss ", "Elite "]:
			if title.begins_with(prefix):
				title = title.trim_prefix(prefix)
				break
	return title

static func name_info(dto: Dictionary) -> Dictionary:
	var result := {}
	for field: String in ["name", "kind", "name_colour", "guild_tag", "guild_colour", "enhanced", "map_type", "combat_rating"]:
		if dto.has(field): result[field] = dto[field]
	if dto.has("name") and is_ranked_creature(dto):
		result["name"] = nameplate_text(dto)
	return result

static func name_colour(info: Dictionary, role: String) -> Color:
	if not TextColors.is_overridden(role):
		var rating := int(info.get("combat_rating", 0))
		if rating > 0 and int(info.get("kind", 0)) in [3, 5]:
			return Strength.COLOURS[Strength.tier(rating)]
		var index := int(info.get("name_colour", 0))
		if index > 0:
			return EloriaProtocol.el_text_colour(index)
	return TextColors.color(role)

static func rank_colour(rank: int, rare: bool) -> Color:
	if rank == 1:
		return ITEM_TIERS.color("rare" if rare else "magic")
	return Color("ffd166") if rank == 2 else Color.WHITE

static func apply(label: Label3D, font_size: int, pixel_size: float,
		outline_size: int) -> void:
	label.font = ThemeDB.fallback_font
	label.font_size = font_size * RASTER_SCALE
	label.pixel_size = pixel_size / RASTER_SCALE
	label.outline_size = outline_size * RASTER_SCALE
	label.offset *= RASTER_SCALE
	label.width *= RASTER_SCALE
	label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	label.shaded = false
	label.layers = RENDER_LAYER
	# The default outline priority (-1) puts it behind alpha-blended scenery,
	# even with depth testing disabled. Draw both passes after world effects,
	# keeping the outline behind the letters.
	label.outline_render_priority = 10
	label.render_priority = 11
