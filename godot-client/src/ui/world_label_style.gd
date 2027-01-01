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
const INVASION_NAME_COLOUR := 14
const CREATURE_OUTLINE := 1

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

## Gauntlet waves use the invasion marker too. Preserve the wire colour for
## targeting and the minimap. Only the overhead presentation changes.
static func is_event_creature(info: Dictionary) -> bool:
	return int(info.get("name_colour", 0)) == INVASION_NAME_COLOUR \
		and int(info.get("kind", 0)) in [3, 5] and not info.get("enhanced", false)

static func strength_tier(info: Dictionary) -> int:
	var rating := int(info.get("combat_rating", 0))
	if rating <= 0 or int(info.get("kind", 0)) not in [3, 5] or info.get("enhanced", false):
		return -1
	return Strength.tier(rating)

static func name_outline(info: Dictionary) -> int:
	return CREATURE_OUTLINE if is_event_creature(info) or strength_tier(info) >= 0 else 0

## Unmarked wildlife always shows its strength. Only Insight reveals event
## tiers. Other marked actors (including summons) keep their normal HP ramp.
static func health_tier(info: Dictionary, insight: bool) -> int:
	if int(info.get("name_colour", 0)) != 0 and not (insight and is_event_creature(info)):
		return -1
	return strength_tier(info)

static func health_colour(ratio: float, tier: int) -> Color:
	if tier >= 0:
		return Strength.COLOURS[tier]
	var fraction := clampf(ratio, 0.0, 1.0)
	return Color(clampf((1.0 - fraction) * 2.0, 0.0, 1.0),
		clampf(fraction / 1.25 * 2.0, 0.0, 1.0), 0.0)

static func strength_badge(info: Dictionary, insight: bool) -> Texture2D:
	if not insight or not is_event_creature(info):
		return null
	var tier := strength_tier(info)
	return Strength.badge(tier) if tier >= 0 else null

static func name_colour(info: Dictionary, role: String) -> Color:
	if int(info.get("kind", 0)) == 3 and strength_tier(info) >= 0:
		role = "world_creature"
	if not TextColors.is_overridden(role):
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
