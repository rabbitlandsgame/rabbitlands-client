extends RefCounted
## Rasterize world text at higher resolution, then draw it at its intended size.
## Small Label3D glyphs otherwise get enlarged by the viewport stretch and look
## heavier than the player's canvas labels, despite using the same typeface.
const RASTER_SCALE := 4
## Layer 20 is drawn only by WorldTextOverlay, after the world effects.
const RENDER_LAYER := 1 << 19
const ITEM_TIERS := preload("res://src/state/item_instance_tiers.gd")

## These bodies have their own scale and ranged animation data.
static func is_landfall_creature(dto: Dictionary) -> bool:
	var type_id := int(dto.get("actor_type", -1))
	return type_id >= 800 and type_id < 1000

## All creature families share the rank-one packet. A reserved name prefix
## identifies rares, including the named scout in a field hunt.
static func _ranked_creature(dto: Dictionary) -> bool:
	return int(dto.get("boss_rank", 0)) == 1 and int(dto.get("kind", 0)) == 5

static func is_rare_spawn(dto: Dictionary) -> bool:
	return _ranked_creature(dto) and str(dto.get("name", "")).begins_with("Rare ")

## The colored tag already identifies the rank. Keep the complete server
## name for the combat log, targeting and any displays without a badge.
static func nameplate_text(dto: Dictionary) -> String:
	var title := str(dto.get("name", "Unknown actor"))
	if _ranked_creature(dto):
		for prefix: String in ["Rare ", "Miniboss ", "Elite "]:
			if title.begins_with(prefix):
				return title.trim_prefix(prefix)
	return title

static func rank_text(rank: int, rare: bool) -> String:
	if rank == 1:
		return "RARE" if rare else "MINIBOSS"
	return "BOSS" if rank == 2 else ""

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
