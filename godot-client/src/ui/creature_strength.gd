extends RefCounted
## Same thresholds as the server's Look command. Always pair colour with text.
const TIERS := ["Minor", "Moderate", "Formidable", "Elite", "Legendary"]
const MARKS := ["I", "II", "III", "IV", "V"]
const COLOURS := [Color("30ff91"), Color("1eefff"), Color("fffc12"), Color("ff921a"), Color("ff4d59")]
const EVENT_COLOUR := Color("e088ff")

## The local actor's server-reported effects are the only source of Insight.
## A future spell or item can grant it without changing creature packets.
static func has_insight(viewer: Dictionary) -> bool:
	return int(viewer.get("health", 0)) > 0 and "insight" in viewer.get("status_effects", [])

## Tiny shield glyphs in the same order as MARKS. Paths keep the numerals
## legible at small sizes and independent of system font and SVG text support.
const BADGE_SIZE := 16.0
const BADGE_ADVANCE := 18.0
const NUMERALS := [
	"M16 8v15",
	"M12 8v15 M20 8v15",
	"M9 8v15 M16 8v15 M23 8v15",
	"M7 8v15 M12 8l6 15 6-15",
	"M9 8l7 15 7-15",
]
static var _badges: Dictionary = {}

static func badge(index: int) -> Texture2D:
	if not _badges.has(index):
		var svg := ('<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32">'
			+ '<g stroke="#%s" stroke-linejoin="round">' % COLOURS[index].to_html(false)
			+ '<path d="M2 5L16 2L30 5L29 18Q28 24 16 30Q4 24 3 18Z" fill="#22172d" stroke-width="2"/>'
			+ '<path d="%s" stroke-width="2.6" fill="none"/></g></svg>' % NUMERALS[index])
		var image := Image.new()
		if image.load_svg_from_string(svg, 2.0) != OK:
			return null
		image.generate_mipmaps()
		_badges[index] = ImageTexture.create_from_image(image)
	return _badges[index]

const APPRAISALS := ["A minor threat.", "A moderate threat.", "A formidable foe.", "An elite foe.", "A legendary foe."]

static func tier(rating: int) -> int:
	if rating < 45: return 0
	if rating < 90: return 1
	if rating < 150: return 2
	if rating < 240: return 3
	return 4

static func label(rating: int) -> String:
	var index := tier(rating)
	return "%s  %s  ·  %d" % [MARKS[index], TIERS[index], rating]
