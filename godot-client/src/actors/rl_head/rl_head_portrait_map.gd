class_name RLHeadPortraitMap
extends RefCounted
## The RL head a Human's saved appearance asks for: develop's PortraitCustomization
## fields (PC/1 and PC/2) and palette bytes in, an RLHeadAppearance out. Pure;
## nothing here touches a node. ReplicatedActor3D draws the head at High and
## its modern hairstyle at every graphics level.
##
## Face (owner decision D3, recentred offset-linear): each of the ten face
## fields drives its RL control by
##     x = clamp(g * (v - c) / 50, -1, 1)
## where c is the field's value in the body sex's own likeness preset
## (HumanPortraitPresets Rowan for male, Mira for female), so those presets
## reproduce the authored RL heads exactly, and g is the field's gain,
## calibrated near the centre against the Low/Medium face sculpt
## (data/actors/rl_head_wire_defaults.json, tests/rl_head_gain_probe.gd). A few
## fields also move a second control (`secondary`). The other RL controls have
## no field and stay at the authored head plus those couplings; a later PC/3
## field (`eyelid` .. `ear_size`, 50 neutral) adds g3 * (v - 50) / 50 on top.
## eye_style and eye_depth (the large stylised eye and the eye's position) have
## no PC/2 field and no coupling: 50 is the authored eye.
##
## Grooming: facial_hair 0..5 is none, stubble, moustache, goatee, short beard,
## full beard by name; women draw no beard and no stubble at High (the saved
## value is kept; owner decision). Hair style (D5): male Parted is the
## rowan_shag module, female Buns the mira_bun module. Other saved families
## resolve to their registered modern replacement, with `legacy:<style>`
## retained only until a matching fit is qualified. Bald is none.
## hair_length / hair_volume drive an RL
## module's hl_ shapes centred on its own preset's values; the hair finish
## (hair_detail 0 Classic, 1 Tousled, 2 Swept) becomes the module's fine-detail
## level through its slider position, the module's preset finish being the
## authored look (`detail_level`).
##
## Colours: skin, eye and hair palette indices through calibrated RL-side
## tables, so a lit RL head matches what Low/Medium show for the same index;
## freckles, liner, brows and lip tint from per-sex defaults keyed by skin
## index. A missing or invalid field counts as its neutral value (50 for the
## sliders, 0 for facial_hair and hair_detail), as PortraitCustomization does.
##
## PC/3 colour fields (colour model spec revision 3, 4.3-4.4), resolved by
## AppearanceColours, so the palette path - neutral, typed frozen or guarded -
## is the table path above, unchanged. Custom values use the calibrated data
## (tests/integration/rl_head_colour_calibration.gd --part=skin|eyes and
## tests/integration/hair_apparent_calibration.gd, fitted by
## tools/colour_calibration) in `colours`:
##   * skinTone - the RL / final-skin gain per channel at knots every 5 slider
##     positions (and the stops) x undertone -1, -0.5, 0, 0.5, 1, bilinear;
##     the t = 0 knots at the stops are the palette table's own gains;
##   * eyeLut - pigment (linear, 7 nodes per channel, linear spacing) to RL
##     eye colour (linear), trilinear, plus the inverse-distance-weighted
##     residual of the 12 palette entries, so it is exact at each of them;
##   * hairLut / beardLut - the RL module's (per fine-detail level) and each
##     RL beard's measured response (AppearanceColours.model_mu, "rl"): the RL
##     dye whose lit mean is the reference path's look for the apparent colour
##     (targetFloor + skin gain * A; Low/Medium's B1 beard for a beard).
## Without the data the interim models apply: the final skin times the stops'
## RL gain by position, and the IDW of the table entries' RL/palette ratios. A
## custom skin tone interpolates freckles, liner and the lip tint between the
## neighbouring slider stops. The hair finish slider (hair_finish) gives the
## module's detail level (detail_level).

const DATA_PATH := "res://data/actors/rl_head_wire_defaults.json"
const PRESETS := preload("res://src/actors/human_portrait_presets.gd")
const COLOURS := preload("res://src/actors/appearance_colours.gd")
const HAIR_FINISH := preload("res://src/actors/hair_finish.gd")
const HAIR_MODULE_LOOKUP := preload("res://src/actors/rl_head/rl_head_hair_modules.gd")
## Inverse distance weighting power for the interim custom-colour ratios.
const IDW_POWER := 2.0
const SEX_PRESETS := {"female": "Mira", "male": "Rowan"}
const FACE_FIELDS: Array[String] = ["jaw", "cheekbones", "nose", "face_length", "eye_size",
	"eye_tilt", "eye_spacing", "nose_width", "lip_fullness", "brow_depth"]
## The face field -> RL control map, used when the data does not say.
const PRIMARY := {"jaw": "jaw_width", "cheekbones": "cheekbones", "nose": "nose_depth",
	"face_length": "chin_length", "eye_size": "eye_size", "eye_tilt": "eye_tilt",
	"eye_spacing": "eye_spacing", "nose_width": "nose_width", "lip_fullness": "lip_fullness",
	"brow_depth": "brow_ridge"}
## PC/3 (planned): one offset per RL control without a field, 50 neutral, and
## the detail fields, 0 = Auto (the derived value below).
const V3_CONTROLS: Array[String] = ["eyelid", "eye_style", "eye_depth", "brow_height", "nose_length",
	"nose_bridge", "nose_tip", "mouth_width", "cupid_bow", "cheek_fullness", "chin_projection",
	"chin_width", "ear_size"]
const V3_DETAILS: Array[String] = ["brow_style", "brow_thickness", "freckles", "liner",
	"liner_wing", "stubble", "lip_tint", "hair_module"]
const V3_MAXIMA := {"brow_style": 13, "brow_thickness": 101, "freckles": 101, "liner": 101,
	"liner_wing": 101, "stubble": 101, "lip_tint": 12, "hair_module": 31}
## facial_hair -> RL beard, by name (the RL registry orders them differently).
const BEARDS: Array[String] = ["none", "stubble", "moustache", "goatee", "short_beard", "full_beard"]
## PC/3 hair_module ids: 0 the rule below, 1 the default family, 2 and up
## an RL module (append-only; an unknown id or one of the other sex is 0).
const HAIR_MODULES := HAIR_MODULE_LOOKUP.ENTRIES
## D5: the style slots an RL module draws, per body sex.
const HAIR_RULES := {"male": {1: "rowan_shag"}, "female": {3: "mira_bun"}}
## Preserve a named single-bun selection below High using a separately
## qualified fit. This never grants Native capability to the original asset.
const NATIVE_NAMED_FALLBACKS := {"mira_bun": {"sex": "female", "module": 25}}
## Each RL module's length and volume are centred on its own likeness preset.
const MODULE_PRESETS := {"rowan_shag": "Rowan", "mira_bun": "Mira",
	# New modules are authored at neutral grooming (50/50 and Classic).
	"rounded_afro": "", "cornrows_low_knot": "", "shoulder_waves": "",
	"curly_twin_buns": "", "receding_sweep": ""}
## The hair finish slider positions (0 sleekest .. 100 messiest) of the saved
## finishes, by hair_detail 0 Classic, 1 Tousled, 2 Swept: frozen (colour model
## spec revision 3, 2.9).
const FINISH_SLIDER: Array[int] = [50, 75, 25]
const BROW_FROM_HAIR := 0.65

static var _data: Dictionary = {}
static var _loaded := false


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH)) \
			if FileAccess.file_exists(DATA_PATH) else null
		_data = parsed if parsed is Dictionary else {}
	return _data


static func reload() -> void:
	_loaded = false
	_data = {}


## The RL head for `appearance` on a body of `sex` ("female" / "male").
static func face(appearance: Dictionary, sex: String, native_hair_only := false) -> RLHeadAppearance:
	sex = "male" if sex == "male" else "female"
	var result := RLHeadAppearance.new()
	result.sex = sex
	result.preset = ""
	result.label = ""
	# CharacterProportions.face_point preserves the native skull/cap perimeter.
	# High head identity targets would pull hair away from that fixed skull.
	var values: Dictionary = {} if native_hair_only else controls(appearance, sex)
	for control: String in values:
		result.set_control(control, float(values[control]))
	# Start at the exact library sculpt, including controls that the player
	# sliders cannot represent. Apply only the change in slider space to it.
	var npc_id := str(appearance.get("npc_face", ""))
	var npc: Dictionary = RLHeadAppearance.presets().get(npc_id, {}) if not npc_id.is_empty() else {}
	if not native_hair_only and str(npc.get("sex", "")) == sex:
		result.controls = (npc.get("controls", {}) as Dictionary).duplicate()
		if appearance.has("npc_face_origin"):
			var origin: Dictionary = appearance.npc_face_origin
			# Zero controls are sparse. A return to neutral counts as an
			# edit even if the key disappeared from the new mapping.
			for key: String in origin.merged(values):
				var offset := float(values.get(key, 0.0)) - float(origin.get(key, 0.0))
				result.set_control(key, result.control(key) + offset)
		result.preset = npc_id
		result.label = str(npc.get("label", ""))
	var skin_index := palette_index(appearance, "skin", 10)
	var config := human_config(sex)
	var custom_skin := COLOURS.skin(appearance, config)
	if bool(custom_skin.get("authored", false)):
		skin_index = COLOURS.SOFT_TAN
	result.skin = custom_skin_color(custom_skin, sex) if custom_skin.custom else skin_color(skin_index, sex)
	var custom_eyes := COLOURS.eyes(appearance, config)
	result.eyes = custom_eye_color(custom_eyes.pigment, sex) if custom_eyes.custom \
		else eye_color(palette_index(appearance, "eyes", 12), sex)
	var custom_hair := COLOURS.hair(appearance, config)
	var hair_name := native_hair(appearance, sex) if native_hair_only else hair(appearance, sex)
	var shapes := hair_shapes(appearance, hair_name)
	result.hair_color = custom_table_color("hair", custom_hair, sex, hair_name, int(shapes["detail"])) \
		if custom_hair.custom else hair_color(AppearanceVariants.hair_color_index(int(appearance.get("hair", 0))), sex)
	result.brow_color = result.hair_color * BROW_FROM_HAIR
	result.brow_color.a = 1.0
	var beard_table := _table("beard", sex)
	if not beard_table.is_empty():
		var hair_index := posmod(AppearanceVariants.hair_color_index(int(appearance.get("hair", 0))), 20)
		result.beard_color = custom_table_color("beard", custom_hair, sex, beard(appearance, sex)) if custom_hair.custom \
			else _colour(beard_table[mini(hair_index, beard_table.size() - 1)], result.hair_color)
		result.beard_color_set = true
	var detail := details(appearance, sex)
	result.brow_style = float(detail["brow_style"])
	result.brow_thickness = float(detail["brow_thickness"])
	result.freckles = float(detail["freckles"])
	result.liner = float(detail["liner"])
	result.liner_wing = float(detail["liner_wing"])
	result.lip_tint = detail["lip_tint"] as Color
	result.hair = hair_name
	result.beard = beard(appearance, sex)
	result.stubble = float(detail["stubble"])
	result.hair_length = float(shapes["length"])
	result.hair_volume = float(shapes["volume"])
	result.hair_detail = int(shapes["detail"])
	result.skin_age = float(field(appearance, "skin_age", 0)) / 100.0
	result.hair_grey = float(field(appearance, "hair_grey", 0)) / 100.0
	result.hair_tie_height = (float(field(appearance, "hair_tie_height", 50)) - 50.0) / 50.0
	result.face_scar = field(appearance, "face_scar", 0, 3)
	result.face_paint = field(appearance, "face_paint", 0, 5)
	result.earrings = field(appearance, "earrings", 0, 4)
	return result


# ---------------------------------------------------------------- fields

## A 0..100 slider (or another field up to `maximum`), PortraitCustomization's
## way: a missing or non-integer value is `fallback`, the rest clamped.
static func field(appearance: Dictionary, name: String, fallback: int = 50, maximum: int = 100) -> int:
	var value: Variant = appearance.get(name, fallback)
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)) \
			or floor(float(value)) != float(value):
		return fallback
	return clampi(int(value), 0, maximum)


static func palette_index(appearance: Dictionary, name: String, size: int) -> int:
	return posmod(field(appearance, name, 0, 1 << 30), size)


## The field's value in the body sex's likeness preset: the face as authored.
static func centre(field_name: String, sex: String) -> float:
	var shape := PRESETS.shape(str(SEX_PRESETS.get(sex, "Mira")))
	return clampf(float(shape.get(field_name, 50)), 0.0, 100.0)


## The field's gain for a body sex: a number, or one per sex.
static func gain(field_name: String, sex: String = "female") -> float:
	var primary: Dictionary = (data().get("controls", {}) as Dictionary).get("primary", {}) as Dictionary
	var value: Variant = (primary.get(field_name, {}) as Dictionary).get("gain", 1.0)
	if value is Dictionary:
		value = (value as Dictionary).get(sex, 1.0)
	return float(value)


static func primary_control(field_name: String) -> String:
	var primary: Dictionary = (data().get("controls", {}) as Dictionary).get("primary", {}) as Dictionary
	return str((primary.get(field_name, {}) as Dictionary).get("control", PRIMARY.get(field_name, "")))


## [{field, control, gain}] couplings of a field to a second control.
static func secondaries() -> Array:
	var listed: Variant = (data().get("controls", {}) as Dictionary).get("secondary")
	if listed is Array:
		return listed as Array
	return [{"field": "jaw", "control": "chin_width", "gain": 0.3},
		{"field": "nose", "control": "nose_bridge", "gain": 0.4},
		{"field": "face_length", "control": "nose_length", "gain": 0.5},
		{"field": "brow_depth", "control": "brow_height", "gain": -0.2}]


static func cap() -> float:
	return clampf(float((data().get("controls", {}) as Dictionary).get("cap", 1.0)), 0.0, 1.0)


## RL control -> value in [-1, 1], zeros left out.
static func controls(appearance: Dictionary, sex: String) -> Dictionary:
	var raw := {}
	var limit := cap()
	for field_name: String in FACE_FIELDS:
		var offset := (float(field(appearance, field_name)) - centre(field_name, sex)) / 50.0
		var control := primary_control(field_name)
		if not control.is_empty():
			raw[control] = float(raw.get(control, 0.0)) + clampf(gain(field_name, sex) * offset, -limit, limit)
	for coupling: Variant in secondaries():
		if coupling is not Dictionary:
			continue
		var entry := coupling as Dictionary
		var field_name := str(entry.get("field", ""))
		if not FACE_FIELDS.has(field_name):
			continue
		var control := str(entry.get("control", ""))
		var offset := (float(field(appearance, field_name)) - centre(field_name, sex)) / 50.0
		raw[control] = float(raw.get(control, 0.0)) + float(entry.get("gain", 0.0)) * offset
	# PC/3: an explicit offset on each control without a field (50 = none).
	var v3_gains: Dictionary = (data().get("controls", {}) as Dictionary).get("v3Gains", {}) as Dictionary
	for control: String in V3_CONTROLS:
		if appearance.has(control):
			var offset := (float(field(appearance, control)) - 50.0) / 50.0
			raw[control] = float(raw.get(control, 0.0)) + float(v3_gains.get(control, 1.0)) * offset
	var result := {}
	for control: Variant in raw:
		var value := clampf(float(raw[control]), -limit, limit)
		if not is_zero_approx(value):
			result[str(control)] = value
	return result


# ---------------------------------------------------------------- grooming

## The RL hairstyle: "none", an RL module name, or `legacy:<style>` for the
## game's own fitted hairstyle (drawn by the actor).
static func hair(appearance: Dictionary, sex: String, modules: Dictionary = HAIR_MODULES) -> String:
	var style := AppearanceVariants.hair_style(int(field(appearance, "hair", 0, 1 << 30)))
	if style <= 0:
		return RLHeadAppearance.NONE
	var module := field(appearance, "hair_module", 0, int(V3_MAXIMA["hair_module"])) \
		if appearance.has("hair_module") else 0
	if module == 1:
		return default_hair(style, sex, modules)
	var resolved := HAIR_MODULE_LOOKUP.resolve(module, sex, modules)
	if not resolved.is_empty():
		return str(resolved.name)
	var replacement := HAIR_MODULE_LOOKUP.replacement_id(style, sex, modules)
	if replacement > 0:
		return str(HAIR_MODULE_LOOKUP.resolve(replacement, sex, modules).name)
	var rules: Dictionary = HAIR_RULES.get(sex, {}) as Dictionary
	if rules.has(style):
		return str(rules[style])
	return default_hair(style, sex, modules)


## A selected variation may be qualified only for the High head. Below High
## use its saved family's qualified replacement, preserving the saved bytes.
static func native_hair(appearance: Dictionary, sex: String, modules: Dictionary = HAIR_MODULES) -> String:
	var selected := hair(appearance, sex, modules)
	if not is_module(selected):
		return selected
	var id := HAIR_MODULE_LOOKUP.find(selected, sex, modules)
	if HAIR_MODULE_LOOKUP.supports_native_head(id, sex, modules):
		return selected
	var named: Dictionary = NATIVE_NAMED_FALLBACKS.get(selected, {})
	var named_id := int(named.get("module", 0))
	if str(named.get("sex", "")) == sex \
			and HAIR_MODULE_LOOKUP.supports_native_head(named_id, sex, modules):
		return str(HAIR_MODULE_LOOKUP.resolve(named_id, sex, modules).name)
	var style := AppearanceVariants.hair_style(int(field(appearance, "hair", 0, 1 << 30)))
	var replacement := HAIR_MODULE_LOOKUP.replacement_id(style, sex, modules)
	if HAIR_MODULE_LOOKUP.supports_native_head(replacement, sex, modules):
		return str(HAIR_MODULE_LOOKUP.resolve(replacement, sex, modules).name)
	return legacy_name(style)


## Saved default/classic selections move to the qualified modern family.
## Authoring branches without a registered fit retain their existing fallback.
static func default_hair(style: int, sex: String, modules: Dictionary = HAIR_MODULES) -> String:
	var id := HAIR_MODULE_LOOKUP.replacement_id(style, sex, modules)
	return str(HAIR_MODULE_LOOKUP.resolve(id, sex, modules).name) if id > 0 else legacy_name(style)


static func upgrade_legacy(hair_name: String, sex: String, modules: Dictionary = HAIR_MODULES) -> String:
	var style := legacy_style(hair_name)
	return default_hair(style, sex, modules) if style > 0 else hair_name


## `legacy:<style>` for a hair style slot 1..9.
static func legacy_name(style: int) -> String:
	var names := RLHeadLibrary.LEGACY_HAIR_STYLES
	if style <= 0 or style > names.size():
		return RLHeadAppearance.NONE
	return RLHeadLibrary.LEGACY_PREFIX + names[style - 1]


## The hair style slot a `legacy:<style>` name stands for, 0 for none.
static func legacy_style(hair_name: String) -> int:
	if not hair_name.begins_with(RLHeadLibrary.LEGACY_PREFIX):
		return 0
	return RLHeadLibrary.LEGACY_HAIR_STYLES.find(hair_name.trim_prefix(RLHeadLibrary.LEGACY_PREFIX)) + 1


static func is_module(hair_name: String) -> bool:
	return hair_name != RLHeadAppearance.NONE and not hair_name.begins_with(RLHeadLibrary.LEGACY_PREFIX)


## Length, volume (-1..1, 0 at the module's preset) and the fine-detail level
## (0..100, RLHeadAppearance.DEFAULT_HAIR_DETAIL at the module's preset) for an
## RL module; the neutral values for the game's own hairstyles, which the
## actor grooms.
static func hair_shapes(appearance: Dictionary, hair_name: String) -> Dictionary:
	var result := {"length": 0.0, "volume": 0.0, "detail": RLHeadAppearance.DEFAULT_HAIR_DETAIL}
	if not is_module(hair_name):
		return result
	var preset := PRESETS.shape(str(MODULE_PRESETS.get(hair_name, "")))
	var hair_gain := float((data().get("hair", {}) as Dictionary).get("shapeGain", 1.0))
	for pair: Array in [["length", "hair_length"], ["volume", "hair_volume"]]:
		var offset := (float(field(appearance, pair[1])) - float(preset.get(pair[1], 50))) / 50.0
		result[pair[0]] = clampf(hair_gain * offset, -1.0, 1.0)
	result["detail"] = detail_level(float(HAIR_FINISH.resolve(appearance).s), hair_name)
	return result


## The hair finish slider position (0 sleekest .. 100 messiest) of a saved
## finish (hair_detail 0 Classic, 1 Tousled, 2 Swept): FINISH_SLIDER.
static func finish_slider(finish: int) -> int:
	return FINISH_SLIDER[clampi(finish, 0, 2)]


## The fine-detail level (0..100) of RL module `module` at hair finish slider
## position `s` (owner decision, colour model spec revision 3, 4.7): piecewise
## linear through (0, 0), (s_p, 50) and (100, 100),
##     level = 50 * s / s_p                         for s <= s_p
##     level = 50 + 50 * (s - s_p) / (100 - s_p)    above,
## rounded, where s_p is the slider position of the module's preset finish
## (data `hair.detail.sliderPresetFinish`, else its likeness preset's saved
## finish). So the preset finish is the module's authored look (50), and 0 and
## 100 are the sleekest and messiest. Develop's finishes give rowan_shag
## (Tousled, s_p 75) Swept 17, Classic 33, Tousled 50 and mira_bun (Swept,
## s_p 25) Swept 50, Classic 67, Tousled 83.
static func detail_level(s: float, module: String) -> int:
	var entry: Dictionary = (data().get("hair", {}) as Dictionary).get("detail", {}) as Dictionary
	var listed: Variant = entry.get("sliderPresetFinish")
	var preset_finish := finish_slider(int(PRESETS.shape(str(MODULE_PRESETS.get(module, ""))).get("hair_detail", 0)))
	var value: Variant = (listed as Dictionary).get(module, preset_finish) if listed is Dictionary else preset_finish
	var at_preset := clampf(float(value) if typeof(value) in [TYPE_INT, TYPE_FLOAT] else float(preset_finish), 1.0, 99.0)
	var position := clampf(s, 0.0, 100.0)
	var middle := float(RLHeadAppearance.DEFAULT_HAIR_DETAIL)
	var level := middle * position / at_preset if position <= at_preset \
		else middle + (100.0 - middle) * (position - at_preset) / (100.0 - at_preset)
	return clampi(roundi(level), 0, 100)


## The RL beard; none on a female head at High.
static func beard(appearance: Dictionary, sex: String) -> String:
	if sex != "male":
		return RLHeadAppearance.NONE
	return BEARDS[field(appearance, "facial_hair", 0, 5)]


# ---------------------------------------------------------------- colours

static func _colour(value: Variant, fallback: Color) -> Color:
	if value is Array and (value as Array).size() >= 3:
		var rgb: Array = value
		return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))
	return fallback


static func _table(category: String, sex: String) -> Array:
	var colours: Dictionary = data().get("colours", {}) as Dictionary
	var entry: Variant = colours.get(category)
	if entry is Dictionary:
		entry = (entry as Dictionary).get(sex, (entry as Dictionary).get("all"))
	return entry as Array if entry is Array else []


## The RL skin colour (sRGB) for skin index `index`: the calibrated table,
## else the body's own tone - the palette colour the body is recoloured to,
## or for index 0 (the authored tone, never recoloured) its calibrated
## reference.
static func skin_color(index: int, sex: String) -> Color:
	index = posmod(index, 10)
	var table := _table("skin", sex)
	if index < table.size():
		return _colour(table[index], Color.WHITE)
	if index == 0:
		var reference := RLHeadLibrary.body_skin_reference(sex)
		return _colour(reference, Color(0.814, 0.633, 0.532))
	return AppearanceVariants.skin_color(index)


## The RL hair colour (sRGB) for hair colour index 0..19.
static func hair_color(index: int, sex: String) -> Color:
	index = posmod(index, 20)
	var table := _table("hair", sex)
	if index < table.size():
		return _colour(table[index], Color.WHITE)
	return AppearanceVariants.hair_color(index)


## The RL eye colour (sRGB) for eye index 0..11: the calibrated table, else the
## palette through the Low/Medium Human iris treatment (face_appearance's
## natural_iris), which mutes the pigment a little towards its own grey.
static func eye_color(index: int, sex: String = "female") -> Color:
	index = posmod(index, 12)
	var table := _table("eyes", sex)
	if index < table.size():
		return _colour(table[index], Color.WHITE)
	return natural_iris(AppearanceVariants.eye_color(index))


## The model config AppearanceColours reads for a Human body of `sex`.
static func human_config(sex: String) -> Dictionary:
	sex = "male" if sex == "male" else "female"
	return {"culture": "luminous", "bodyTemplate": "luminous_" + sex, "gender": sex}


## The per-channel RL gain (linear RL table / linear palette colour) of a
## natural skin slider stop, from the calibrated table.
static func skin_stop_gain(index: int, sex: String) -> Vector3:
	var table := COLOURS.to_linear(skin_color(index, sex))
	var palette := COLOURS.to_linear(COLOURS.skin_stop_colour(index, sex))
	return Vector3(table.x / maxf(palette.x, 1e-6), table.y / maxf(palette.y, 1e-6), table.z / maxf(palette.z, 1e-6))


## colours.<name> (skinTone, eyeLut, hairLut, beardLut), or {}.
static func calibration(name: String) -> Dictionary:
	var entry: Variant = (data().get("colours", {}) as Dictionary).get(name)
	return entry as Dictionary if entry is Dictionary else {}


## The RL skin (sRGB) for a custom skin tone and undertone (AppearanceColours.
## skin): the final skin times the calibrated RL gain at its slider position
## and undertone (skinTone knots, bilinear); without knots the stops' gains
## interpolated by position.
static func custom_skin_color(resolved: Dictionary, sex: String) -> Color:
	var position := clampf(float(resolved.get("position", 1.0)), 1.0, 201.0)
	var gain := skin_tone_gain(position, float(resolved.get("undertone", 0.0)), sex)
	var shown := COLOURS.to_linear(resolved.get("colour", Color.WHITE) as Color) * gain
	return COLOURS.to_srgb(shown.clamp(Vector3.ZERO, Vector3.ONE))


## The RL / final-skin gain (linear, per channel) at slider position p and
## undertone t: the skinTone knots, else the interim stop gains by position.
static func skin_tone_gain(position: float, undertone: float, sex: String) -> Vector3:
	var knots := calibration("skinTone")
	var positions: Array = knots.get("positions", [])
	var undertones: Array = knots.get("undertones", [])
	var gains: Variant = knots.get(sex)
	if gains is Array and positions.size() >= 2 and undertones.size() >= 2 \
			and (gains as Array).size() == positions.size() * undertones.size():
		var u := COLOURS.grid_cell(positions, position)
		var v := COLOURS.grid_cell(undertones, undertone)
		var result := Vector3.ZERO
		for corner: int in 4:
			var i := int(u.x) + (corner >> 1)
			var j := int(v.x) + (corner & 1)
			var weight := (u.y if corner >> 1 else 1.0 - u.y) * (v.y if corner & 1 else 1.0 - v.y)
			result += COLOURS._vector((gains as Array)[i * undertones.size() + j], Vector3.ONE) * weight
		return result
	var stops := COLOURS.SKIN_STOP_POSITION
	for stop: int in range(stops.size() - 1):
		if position <= stops[stop + 1]:
			var u := (position - stops[stop]) / float(stops[stop + 1] - stops[stop])
			return skin_stop_gain(COLOURS.SKIN_STOP_INDEX[stop], sex).lerp(
				skin_stop_gain(COLOURS.SKIN_STOP_INDEX[stop + 1], sex), u)
	return skin_stop_gain(COLOURS.SKIN_STOP_INDEX[-1], sex)


## Inverse distance weights (OKLab) of `target` against `references`; an exact
## match takes all the weight.
static func _idw(target: Color, references: Array[Color]) -> PackedFloat64Array:
	var weights := PackedFloat64Array()
	weights.resize(references.size())
	var lab := COLOURS.oklab(target)
	var total := 0.0
	for index: int in references.size():
		var distance := lab.distance_to(COLOURS.oklab(references[index]))
		if distance < 1e-6:
			weights.fill(0.0)
			weights[index] = 1.0
			return weights
		weights[index] = 1.0 / pow(distance, IDW_POWER)
		total += weights[index]
	for index: int in references.size():
		weights[index] /= total
	return weights


## `base` (linear) times exp(sum w_i log(table_i / palette_i)), per channel.
static func _ratio_blend(base: Vector3, weights: PackedFloat64Array, table: Array[Color], palette: Array[Color]) -> Vector3:
	var log_ratio := Vector3.ZERO
	for index: int in weights.size():
		if weights[index] <= 0.0:
			continue
		var t := COLOURS.to_linear(table[index]).max(Vector3.ONE * 1e-6)
		var p := COLOURS.to_linear(palette[index]).max(Vector3.ONE * 1e-6)
		log_ratio += Vector3(log(t.x / p.x), log(t.y / p.y), log(t.z / p.z)) * float(weights[index])
	return base * Vector3(exp(log_ratio.x), exp(log_ratio.y), exp(log_ratio.z))


## The RL eye colour (sRGB) for a custom iris pigment: the eyeLut (trilinear
## over the linear pigment) plus the inverse-distance-weighted residual of the
## palette entries, exact at each; without it the pigment times the IDW of the
## table entries' RL/pigment ratios.
static func custom_eye_color(pigment: Color, sex: String) -> Color:
	var table: Array[Color] = []
	var palette: Array[Color] = []
	for index: int in 12:
		table.append(eye_color(index, sex))
		palette.append(AppearanceVariants.eye_color(index))
	var lut: Variant = calibration("eyeLut").get(sex)
	if lut is Dictionary and (lut as Dictionary).has("table"):
		var shown := eye_lut(lut as Dictionary, COLOURS.to_linear(pigment))
		var residuals: Array = (lut as Dictionary).get("residuals", [])
		if residuals.size() == 12:
			var weights := _idw(pigment, palette)
			for index: int in 12:
				shown += COLOURS._vector(residuals[index], Vector3.ZERO) * float(weights[index])
		return COLOURS.to_srgb(shown.clamp(Vector3.ZERO, Vector3.ONE))
	var shown := _ratio_blend(COLOURS.to_linear(pigment), _idw(pigment, palette), table, palette)
	return COLOURS.to_srgb(shown.clamp(Vector3.ZERO, Vector3.ONE))


## An eyeLut's RL eye colour (linear) for a pigment (linear), trilinear over
## its n^3 nodes spaced evenly over 0..1 per channel, index (r * n + g) * n + b.
static func eye_lut(lut: Dictionary, pigment: Vector3) -> Vector3:
	var n := int(lut.get("nodes", 7))
	var table: Array = lut.get("table", [])
	if n < 2 or table.size() != n * n * n:
		return pigment
	var at := pigment.clamp(Vector3.ZERO, Vector3.ONE) * float(n - 1)
	var base := Vector3i(mini(int(at.x), n - 2), mini(int(at.y), n - 2), mini(int(at.z), n - 2))
	var f := at - Vector3(base)
	var result := Vector3.ZERO
	for corner: int in 8:
		var offset := Vector3i(corner >> 2 & 1, corner >> 1 & 1, corner & 1)
		var node := base + offset
		var weight := (f.x if offset.x else 1.0 - f.x) * (f.y if offset.y else 1.0 - f.y) * (f.z if offset.z else 1.0 - f.z)
		result += COLOURS._vector(table[(node.x * n + node.y) * n + node.z], Vector3.ZERO) * weight
	return result


## The RL hair or beard colour (sRGB) for a custom apparent hair colour
## (AppearanceColours.hair): the RL dye (0..1) whose lit mean on the module at
## fine-detail level `level` (or on beard `name`) is the reference look for
## that apparent colour, hairLut / beardLut; out of reach scaled uniformly,
## below the RL floor 0. Without them the reference dye times the IDW, by
## apparent colour, of the table entries' RL/palette-dye ratios.
static func custom_table_color(category: String, resolved: Dictionary, sex: String, name: String = "",
		level: int = RLHeadAppearance.DEFAULT_HAIR_DETAIL) -> Color:
	var entry := hair_lut(category, sex, name, level)
	if not entry.is_empty():
		var apparent := COLOURS.to_linear(resolved.get("apparent", Color.BLACK) as Color)
		if category == "beard":
			# A beard shows the apparent colour the hair shows (AppearanceColours.hair_dye).
			apparent *= float(resolved.get("reach", 1.0))
		var skin_gain: Vector3 = COLOURS.SKIN_GAIN.get(sex, COLOURS.SKIN_GAIN["female"])
		var solved := COLOURS.model_dye(entry, skin_gain * apparent, entry.get("targetFloor", entry.floor) as Vector3, 1.0)
		return COLOURS.to_srgb(solved.dye)
	return _interim_table_color(category, resolved, sex)


## The calibrated RL response for `category` "hair" (the sex's module `name`,
## or the palette reference for legacy styles, at `level`, linear between the
## measured levels) or "beard" (`name`, else the full beard); {} if none.
static func hair_lut(category: String, sex: String, name: String, level: int) -> Dictionary:
	if category == "beard":
		var beards: Variant = calibration("beardLut").get(sex)
		if beards is not Dictionary or (beards as Dictionary).is_empty():
			return {}
		var raw: Variant = (beards as Dictionary).get(name, (beards as Dictionary).get("full_beard"))
		return COLOURS.table_entry(raw as Dictionary) if raw is Dictionary else {}
	var modules: Variant = calibration("hairLut").get(sex)
	if modules is not Dictionary or (modules as Dictionary).is_empty():
		return {}
	# Legacy brow colors use the same reference as the palette measurements,
	# regardless of how an export orders the keys in the hair table.
	var reference := "rowan_shag" if sex == "male" else "mira_bun"
	var module: Variant = (modules as Dictionary).get(name, (modules as Dictionary).get(reference))
	if module is not Dictionary:
		return {}
	var levels: Dictionary = (module as Dictionary).get("levels", {}) as Dictionary
	if levels.is_empty():
		return {}
	var low := -1
	var high := 101
	for key: Variant in levels:
		var value := int(key)
		if value <= level:
			low = maxi(low, value)
		if value >= level:
			high = mini(high, value)
	if low < 0:
		low = high
	if high > 100:
		high = low
	var first := COLOURS.table_entry(levels[str(low)] as Dictionary)
	var result := first if high == low else COLOURS.lerp_entries(first,
		COLOURS.table_entry(levels[str(high)] as Dictionary), float(level - low) / float(high - low))
	result["targetFloor"] = COLOURS._vector((module as Dictionary).get("targetFloor"), result.floor as Vector3)
	return result


static func _interim_table_color(category: String, resolved: Dictionary, sex: String) -> Color:
	var listed := _table(category, sex)
	var table: Array[Color] = []
	var palette: Array[Color] = []
	var apparent: Array[Color] = []
	for index: int in 20:
		var dye := AppearanceVariants.hair_color(index)
		table.append(_colour(listed[mini(index, listed.size() - 1)], dye) if not listed.is_empty() else dye)
		palette.append(dye)
		apparent.append(COLOURS.palette_apparent(index, sex))
	var weights := _idw(resolved.get("apparent", Color.BLACK) as Color, apparent)
	var shown := _ratio_blend(COLOURS.to_linear(resolved.get("dye", Color.BLACK) as Color), weights, table, palette)
	var peak := maxf(shown.x, maxf(shown.y, shown.z))
	if peak > 1.0:
		shown /= peak
	return COLOURS.to_srgb(shown.max(Vector3.ZERO))


static func natural_iris(tint: Color) -> Color:
	var value := tint.r * 0.2126 + tint.g * 0.7152 + tint.b * 0.0722
	return Color(lerpf(tint.r, value, 0.12), lerpf(tint.g, value, 0.12), lerpf(tint.b, value, 0.12))


## The lip palette entry for a lip tint wire value 1..12 (PC/3 spec 2.4).
static func lip_tint_color(wire: int) -> Color:
	var tints: Array = data().get("lipTints", []) as Array
	var fallback := [[0.76, 0.52, 0.52], [0.80, 0.44, 0.38], [0.70, 0.46, 0.42], [0.70, 0.44, 0.36],
		[0.62, 0.36, 0.33], [0.50, 0.31, 0.27], [0.41, 0.24, 0.22], [0.60, 0.40, 0.45],
		[0.56, 0.22, 0.30], [0.64, 0.28, 0.22], [0.40, 0.20, 0.28], [0.66, 0.58, 0.74]]
	if tints.size() < 12:
		tints = fallback
	return _colour(tints[clampi(wire, 1, 12) - 1], Color(0.75, 0.45, 0.42))


# ---------------------------------------------------------------- details

## Seed values (owner review) when the data file says nothing.
const FALLBACK_DEFAULTS := {
	"female": {"brow_style": 0.0, "brow_thickness": 0.2,
		"freckles": [0.30, 0.35, 0.25, 0.10, 0.0, 0.0, 0.10, 0.10, 0.10, 0.10],
		"liner": [0.30, 0.30, 0.30, 0.30, 0.40, 0.40, 0.30, 0.30, 0.30, 0.30],
		"liner_wing": 0.0, "stubble": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"lip_tint": [2, 1, 2, 5, 6, 7, 12, 8, 8, 8]},
	"male": {"brow_style": 1.0, "brow_thickness": 0.6,
		"freckles": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		"liner": [0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15],
		"liner_wing": 0.0, "stubble": [0.0, 0.6, 0.3, 0.3, 0.3, 0.3],
		"lip_tint": [4, 3, 4, 4, 6, 7, 8, 8, 8, 8]},
}


static func defaults(sex: String) -> Dictionary:
	var listed: Variant = (data().get("defaults", {}) as Dictionary).get(sex)
	return listed as Dictionary if listed is Dictionary else FALLBACK_DEFAULTS[sex] as Dictionary


static func _indexed(value: Variant, index: int, fallback: float) -> float:
	if value is Array:
		var list := value as Array
		return float(list[clampi(index, 0, list.size() - 1)]) if not list.is_empty() else fallback
	return float(value) if value != null else fallback


## The painted details: brow style 0..3 and thickness -1..1, freckles, liner,
## liner wing and stubble 0..1, and the lip tint (Color). Derived per sex and
## skin (and facial_hair for stubble); a PC/3 field other than 0 (Auto) wins.
static func details(appearance: Dictionary, sex: String) -> Dictionary:
	var seeds := defaults(sex)
	var skin := palette_index(appearance, "skin", 10)
	var custom_skin := COLOURS.skin(appearance, human_config(sex))
	if bool(custom_skin.get("authored", false)):
		skin = COLOURS.SOFT_TAN
	var facial := field(appearance, "facial_hair", 0, 5)
	var result := {
		"brow_style": _indexed(seeds.get("brow_style"), 0, 2.0),
		"brow_thickness": _indexed(seeds.get("brow_thickness"), 0, 0.0),
		"freckles": _indexed(seeds.get("freckles"), skin, 0.0),
		"liner": _indexed(seeds.get("liner"), skin, 0.0),
		"liner_wing": _indexed(seeds.get("liner_wing"), skin, 0.0),
		"stubble": _indexed(seeds.get("stubble"), facial, 0.0),
		"lip_tint": lip_tint_color(int(_indexed(seeds.get("lip_tint"), skin, 2.0))),
	}
	if custom_skin.custom:
		# A custom skin tone: freckles, liner and lip tint between the two
		# neighbouring slider stops by position; the undertone leaves them.
		var position := float(custom_skin.position)
		var stops := COLOURS.SKIN_STOP_POSITION
		for stop: int in range(stops.size() - 1):
			if position <= stops[stop + 1]:
				var u := (position - stops[stop]) / float(stops[stop + 1] - stops[stop])
				var low := COLOURS.SKIN_STOP_INDEX[stop]
				var high := COLOURS.SKIN_STOP_INDEX[stop + 1]
				for name: String in ["freckles", "liner"]:
					result[name] = lerpf(_indexed(seeds.get(name), low, 0.0), _indexed(seeds.get(name), high, 0.0), u)
				result["lip_tint"] = lip_tint_color(int(_indexed(seeds.get("lip_tint"), low, 2.0))).lerp(
					lip_tint_color(int(_indexed(seeds.get("lip_tint"), high, 2.0))), u)
				break
	if _explicit_detail(appearance, "brow_style") > 0:
		result["brow_style"] = float(_explicit_detail(appearance, "brow_style") - 1) / 4.0
	if _explicit_detail(appearance, "brow_thickness") > 0:
		result["brow_thickness"] = float(_explicit_detail(appearance, "brow_thickness") - 51) / 50.0
	for name: String in ["freckles", "liner", "liner_wing", "stubble"]:
		if _explicit_detail(appearance, name) > 0:
			result[name] = float(_explicit_detail(appearance, name) - 1) / 100.0
	if _explicit_detail(appearance, "lip_tint") > 0:
		result["lip_tint"] = lip_tint_color(_explicit_detail(appearance, "lip_tint"))
	if sex != "male":
		# No stubble on a female head at High; the saved value is kept.
		result["stubble"] = 0.0
	return result


## A PC/3 detail field as saved (0 = Auto, also when the field is absent).
static func _explicit_detail(appearance: Dictionary, name: String) -> int:
	return field(appearance, name, 0, int(V3_MAXIMA[name])) if appearance.has(name) else 0


# ---------------------------------------------------------------- inverse

## Develop fields for an RL face (the lab, preset freezing, tests): the ten
## face fields from the primary controls (secondary couplings are what they
## derive), facial_hair and the hair style from the beard and hairstyle.
## Colours are left out: palette indices are chosen, not derived.
static func to_portrait_fields(rl_face: RLHeadAppearance, sex: String,
		modules: Dictionary = HAIR_MODULES) -> Dictionary:
	var result := {}
	for field_name: String in FACE_FIELDS:
		var g := gain(field_name, sex)
		var x := rl_face.control(primary_control(field_name))
		var value := centre(field_name, sex) + 50.0 * x / (g if absf(g) > 1e-4 else 1.0)
		result[field_name] = clampi(roundi(value), 0, 100)
	result["facial_hair"] = maxi(0, BEARDS.find(rl_face.beard))
	result["skin_age"] = clampi(roundi(rl_face.skin_age * 100.0), 0, 100)
	result["hair_grey"] = clampi(roundi(rl_face.hair_grey * 100.0), 0, 100)
	result["hair_tie_height"] = clampi(50 + roundi(rl_face.hair_tie_height * 50.0), 0, 100)
	if rl_face.hair == RLHeadAppearance.NONE:
		result["hair_style"] = 0
	elif is_module(rl_face.hair):
		for style: Variant in (HAIR_RULES.get(sex, {}) as Dictionary):
			if str((HAIR_RULES[sex] as Dictionary)[style]) == rl_face.hair:
				result["hair_style"] = int(style)
		# Its saved family now defaults to twin buns. The inverse must retain
		# Mira's selected module rather than silently converting it to Auto.
		if sex == "female" and rl_face.hair == "mira_bun":
			var mira_id := HAIR_MODULE_LOOKUP.find(rl_face.hair, sex, modules)
			if mira_id > 0:
				result["hair_module"] = mira_id
		if not result.has("hair_style"):
			var module_id := HAIR_MODULE_LOOKUP.find(rl_face.hair, sex, modules)
			if module_id > 0:
				result["hair_style"] = int(HAIR_MODULE_LOOKUP.resolve(module_id, sex, modules).fallback_style)
				result["hair_module"] = module_id
	else:
		result["hair_style"] = legacy_style(rl_face.hair)
	return result
