class_name NpcCharacterLooks
extends RefCounted
## Story-led NPC presentation. Names are also indexed by the server's 29-byte
## display spelling, but the NPC kind and authored actor type must still match.

const FACE_FIELDS := ["facial_hair", "jaw", "cheekbones", "nose", "face_length",
	"eye_size", "eye_tilt", "eye_spacing", "nose_width", "lip_fullness", "brow_depth",
	"eyelid", "eye_style", "eye_depth", "brow_height", "nose_length", "nose_bridge",
	"nose_tip", "mouth_width", "cupid_bow", "cheek_fullness", "chin_projection",
	"chin_width", "ear_size", "brow_style", "brow_thickness", "freckles", "liner",
	"liner_wing", "stubble", "lip_tint"]
static var _archetypes: Dictionary = {}
const ANCESTRIES := ["luminous", "votary", "glasswarden", "orun", "greyhaven", "ssarathi",
	"stoneborn", "mycelari"]
## Eight shapes about each imported head. Scale the travel of the jaw,
## cheek, bridge, chin, lids, tilt, eye spacing, nose width, lips and brow
## to the actual space on the model. The horned and crested heads keep a
## tighter range near the brow. The Ssarathi have a separate muzzle field.
const TRAVEL := {
	"glasswarden": [1.70, 1.32, 1.65, 1.60, 1.86, 1.63, 1.58, 1.52, 1.93, 1.40],
	"greyhaven": [1.53, 1.48, 1.53, 1.44, 1.81, 1.68, 1.54, 1.43, 1.66, 1.86],
	"mycelari": [1.56, 1.40, 1.47, 1.54, 1.45, 1.28, 1.38, 1.27, 1.74, 1.33],
	"orun": [1.65, 1.48, 1.46, 1.57, 1.77, 1.72, 1.57, 1.46, 1.81, 1.67],
	"ssarathi": [1.46, 1.22, 1.66, 1.36, 1.33, 1.20, 1.39, 1.30, 1.26, 1.24],
	"stoneborn": [1.75, 1.16, 1.52, 1.64, 1.48, 1.37, 1.51, 1.55, 1.43, 1.28],
	"votary": [1.64, 1.50, 1.62, 1.43, 1.65, 1.55, 1.41, 1.63, 1.79, 1.36],
}
const RELATIVES := [
	[73, 54, 39, 38, 54, 46, 56, 70, 61, 54],
	[37, 67, 68, 66, 43, 60, 42, 39, 41, 68],
	[53, 35, 54, 54, 57, 36, 48, 63, 54, 45],
	[30, 72, 34, 46, 63, 63, 58, 37, 57, 40],
	[67, 65, 72, 62, 49, 45, 41, 52, 47, 61],
	[47, 43, 28, 31, 55, 58, 61, 55, 68, 34],
	[63, 38, 58, 45, 39, 42, 54, 42, 35, 71],
	[43, 62, 44, 70, 51, 53, 51, 66, 62, 46],
]

static func face(dto: Dictionary, catalogue: Dictionary) -> Dictionary:
	if int(dto.get("kind", -1)) != 2:
		return {}
	var key := str(dto.get("name", "")).strip_edges().to_lower()
	var people: Dictionary = catalogue.get("npcs", {})
	if not people.has(key):
		key = str((catalogue.get("wireNames", {}) as Dictionary).get(key, ""))
	for row: Dictionary in people.get(key, []):
		if int(row.get("actorType", -1)) == int(dto.get("actor_type", -2)) \
				and str(row.get("model", "")) in ["luminous_female", "luminous_male"]:
			return row
	return {}

## Head identity only. Keep garment dyes, body proportions, skin/eye colours
## and existing grooming; an explicitly authored hairstyle keeps its hair dye.
static func face_appearance(profile: Dictionary, appearance: Dictionary) -> Dictionary:
	if profile.is_empty():
		return {}
	if _archetypes.is_empty():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
			"res://data/actors/rl_head_archetypes.json"))
		for row: Dictionary in data.get("archetypes", []):
			_archetypes[str(row.id)] = row
	var id := str(profile.get("archetype", ""))
	var source: Dictionary = _archetypes.get(id, {})
	if str(source.get("body_template", "")) != str(profile.get("model", "")):
		return {}
	var values: Dictionary = source.get("appearance_pc3", {})
	var result := {"npc_face": id}
	for field: String in FACE_FIELDS:
		result[field] = int(values.get(field, PortraitCustomization.DEFAULTS[field]))
	for field: String in ["skin_age", "hair_grey"]:
		result[field] = clampi(int(profile.get(field, 0)), 0, 100)
	if profile.has("hairStyle"):
		result["hair"] = AppearanceVariants.pack_hair(int(profile.hairStyle),
			AppearanceVariants.hair_color_index(int(appearance.get("hair", 0))))
	for field: String in ["hair_module", "liner", "liner_wing", "freckles", "face_scar", "face_paint", "earrings"]:
		if profile.has(field):
			result[field] = clampi(int(profile[field]), 0, PortraitCustomization.maximum(field))
	return result

static func find(dto: Dictionary, catalogue: Dictionary) -> Dictionary:
	if int(dto.get("kind", -1)) != 2:
		return {}
	var key := str(dto.get("name", "")).strip_edges().to_lower()
	var people: Dictionary = catalogue.get("npcs", {}) as Dictionary
	if not people.has(key):
		key = str((catalogue.get("wireNames", {}) as Dictionary).get(key, ""))
	var person: Dictionary = people.get(key, {}) as Dictionary
	if int(person.get("actorType", -1)) != int(dto.get("actor_type", -2)):
		return {}
	return person

## Campaign copies and reordered rosters can allocate different actor IDs.
## A resolved alias, an explicit NPC key or the server's unique roster name
## survives those changes. Only nameless spawns need the actor handle.
static func _identity(dto: Dictionary, person: Dictionary) -> String:
	var canonical := str(person.get("name", "")).strip_edges().to_lower()
	if not canonical.is_empty():
		return canonical
	var id: Variant = dto.get("npc_id")
	if (id is int and id >= 0) or (id is String and not id.strip_edges().is_empty()):
		return "id/" + str(id)
	var name := str(dto.get("name", "")).strip_edges().to_lower()
	if not name.is_empty():
		return name
	var actor_id := int(dto.get("actor_id", -1))
	return "actor/" + str(actor_id) if actor_id >= 0 else ""

static func _seed(dto: Dictionary, identity: String, model: String) -> int:
	var key := "%s/%s/%s" % [model, int(dto.get("actor_type", -1)), identity]
	var value := 2166136261
	for byte: int in key.to_utf8_buffer():
		value = ((value ^ byte) * 16777619) & 0xffffffff
	return value

static func ambient(dto: Dictionary, model: String, person: Dictionary = {}) -> Dictionary:
	if int(dto.get("kind", -1)) != 2:
		return {}
	var parts := model.split("_")
	if parts.size() != 2 or parts[0] not in ANCESTRIES or parts[1] not in ["female", "male"]:
		return {}
	var identity := _identity(dto, person)
	if identity.is_empty():
		return {}
	var seed := _seed(dto, identity, model)
	var result := {}
	var offsets: Array = RELATIVES[seed % RELATIVES.size()]
	var travel: Array = TRAVEL.get(parts[0], [])
	for i in CharacterProportions.FACE_FIELDS.size():
		var amplitude := float(travel[i]) if not travel.is_empty() else 1.0
		# The low three bits select a family. Vary each feature within
		# its fitted range so two relatives need not share a whole head.
		var strength := 1.0 - .09 * ((seed >> (3 + 2 * i)) & 3)
		result[CharacterProportions.FACE_FIELDS[i]] = 50 + roundi((int(offsets[i]) - 50) * amplitude * strength)
	if parts[0] != "luminous":
		return result
	var female := parts[1] == "female"
	# Only use modules that have a fit on this body and a Native fallback.
	# Retain any supplied wardrobe, skin, hair or eye choices on the packet.
	var styles := [11, 15, 16, 19, 22, 24, 26] if female else [11, 15, 16, 18, 22, 27, 30]
	var module: int = styles[(seed >> 4) % styles.size()]
	var cut := RLHeadHairModules.resolve(module, parts[1])
	var authored := (dto.get("appearance", {}) as Dictionary).merged(person.get("appearance", {}))
	if not cut.is_empty() and not authored.has("hair") and not authored.has("hair_module"):
		result.hair_module = module
		result.hair = AppearanceVariants.pack_hair(cut.fallback_style, (seed >> 9) % 20)
	result.skin = 1 + (seed >> 15) % 5
	result.eyes = (seed >> 19) % 12
	result.skin_age = (seed >> 13) % 85
	result.hair_grey = clampi((result.skin_age - 48) * 2, 0, 83)
	result.brow_style = 1 + (seed >> 22) % 13
	result.freckles = 1 + (seed >> 11) % 80
	result.chin_width = 30 + (seed >> 8) % 43
	result.cheek_fullness = 32 + (seed >> 18) % 41
	result.earrings = (seed >> 26) % 5 if seed % 3 == 0 else 0
	result.face_scar = 1 + (seed >> 9) % 3 if seed % 7 == 0 else 0
	result.face_paint = 1 + (seed >> 12) % 5 if seed % 11 == 0 else 0
	if not female:
		result.facial_hair = (seed >> 23) % 6
	return result

## Give a newly encountered townsperson a stable set of cloth dyes. Leave
## any supplied palette index (including zero) or custom dye in charge.
static func _ambient_dyes(dto: Dictionary, model: String) -> Dictionary:
	var seed := _seed(dto, _identity(dto, {}), model)
	var culture := model.get_slice("_", 0)
	var supplied: Dictionary = dto.get("appearance", {})
	var dyes := {}
	for i in 3:
		var field: String = ["shirt", "pants", "boots"][i]
		if supplied.has(field) or supplied.has(field + "_hue"):
			continue
		var pick := seed >> (i * 8)
		var variant := pick % 12
		if i > 0:
			var neutrals := [0, 1, 2, 5, 6, 9, 11] if i == 1 else [0, 1, 2, 9, 11]
			variant = neutrals[pick % neutrals.size()]
		var part: int = [AppearanceVariants.PART_SHIRT, AppearanceVariants.PART_PANTS,
			AppearanceVariants.PART_BOOTS][i]
		var colour := AppearanceVariants.wardrobe_color(culture, part, variant)
		dyes[field] = colour.darkened(float((pick >> 4) & 7) * .025)
	return dyes


static func present(dto: Dictionary, person: Dictionary, profile: Dictionary = {}, model := "") -> Dictionary:
	var result := dto.duplicate(false)
	if int(dto.get("kind", -1)) != 2:
		return result
	if profile.is_empty() and not model.is_empty():
		var family := ambient(dto, model, person)
		if not family.is_empty():
			if person.is_empty():
				var dyes := _ambient_dyes(dto, model)
				if not dyes.is_empty():
					result.npc_dyes = dyes
			if model.begins_with("luminous_"):
				result.appearance = family.merged(dto.get("appearance", {}), true)
			else:
				# Presentation only. Other races have no Human wire fields.
				result.npc_shape = family
	if person.is_empty() and profile.is_empty():
		return result
	# Extended native NPC spawns contain a name and type but no wardrobe bytes.
	# Supply the authored dyes here while leaving the replicated state intact.
	var appearance: Dictionary = (result.get("appearance", {}) as Dictionary).duplicate()
	appearance.merge(person.get("appearance", {}) as Dictionary, true)
	appearance.merge(face_appearance(profile, appearance), true)
	result["appearance"] = appearance
	return result
