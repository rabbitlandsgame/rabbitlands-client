extends RefCounted
## Same thresholds as the server's Look command. Always pair colour with text.
const TIERS := ["Minor", "Moderate", "Formidable", "Elite", "Legendary"]
const MARKS := ["I", "II", "III", "IV", "V"]
const COLOURS := [Color("a2d6ad"), Color("8dcff5"), Color("f4d586"), Color("ffa777"), Color("ff8792")]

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
