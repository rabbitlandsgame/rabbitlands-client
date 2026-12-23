extends RefCounted
## A session's edits and opt-in, device-local looks. The allowlist is
## intentional. Class, inventory, account details and player IDs never enter
## a history entry or reach the local file.
const PC := preload("res://src/actors/portrait_customization.gd")
const MODULES := preload("res://src/actors/rl_head/rl_head_hair_modules.gd")
const DESIGNS := preload("res://src/ui/appearance_designs.gd")
const PALETTE := {"hair": 299, "eyes": 11, "skin": 9, "shirt": 11, "pants": 11, "boots": 11}
const MAX_EDITS := 48
const SLOTS := 6
const TITLE_LIMIT := 24
const DIRECTORY := "user://character_looks"
var _folder: String
var _edits: Array[Dictionary] = []
var _index := -1
var original: Dictionary = {}


func _init(folder: String = DIRECTORY) -> void:
	_folder = folder


static func snapshot(actor_type: int, appearance: Dictionary) -> Dictionary:
	if actor_type not in [0, 1] or not PC.validate(appearance).ok:
		return {}
	var saved := PC.normalized(appearance)
	for key: String in PALETTE:
		var value: Variant = appearance.get(key)
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)) \
				or value < 0 or value > PALETTE[key] or int(value) != value:
			return {}
		saved[key] = int(value)
	return {"actor_type": actor_type, "appearance": saved}


func begin(look: Dictionary) -> void:
	_edits.clear()
	_index = -1
	original = look.duplicate(true)
	remember(look)


func remember(look: Dictionary) -> void:
	if look.is_empty() or (_index >= 0 and _edits[_index] == look):
		return
	_edits.resize(_index + 1)
	_edits.append(look.duplicate(true))
	if _edits.size() > MAX_EDITS:
		_edits.pop_front()
	_index = _edits.size() - 1


func can_step(direction: int) -> bool:
	return direction in [-1, 1] and _index + direction >= 0 and _index + direction < _edits.size()


func at_original() -> bool:
	return _index < 0 or original == _edits[_index]


## A legacy save may have the original Soft tan skin byte. New characters
## and other saves can reproduce that tone with the PC/3 slider. Keep the
## original byte when editing a character who already has it.
func transferable(look: Dictionary) -> Dictionary:
	if look.is_empty() or look.appearance.skin != AppearanceColours.SOFT_TAN \
			or (not original.is_empty() and original.appearance.skin == AppearanceColours.SOFT_TAN):
		return look
	var result := look.duplicate(true)
	result.appearance.skin_tone = AppearanceColours.SOFT_TAN_POSITION
	result.appearance.skin = AppearanceColours.nearest_skin_index(result.appearance.skin_tone)
	return result


func step(direction: int) -> Dictionary:
	if not can_step(direction):
		return {}
	_index += direction
	return _edits[_index].duplicate(true)


func _path(actor_type: int, slot: int) -> String:
	return _folder.path_join("body%d_%d.json" % [actor_type, slot])


func recall(actor_type: int, slot: int) -> Dictionary:
	return entry(actor_type, slot).get("look", {})


## Display names belong to the local slot. Never add one to a snapshot,
## use it as a filename, or send it with the character's appearance.
func entry(actor_type: int, slot: int) -> Dictionary:
	if slot < 0 or slot >= SLOTS or actor_type not in [0, 1]:
		return {}
	var path := _path(actor_type, slot)
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 8192:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if data is not Dictionary or data.get("schema") != 1 or data.get("actor_type") != actor_type \
			or data.get("appearance") is not Dictionary:
		return {}
	# A schema-1 file has no protocol number. Accept only a complete
	# historical prefix plus the six palette bytes. snapshot() supplies
	# the neutral suffix in memory without rewriting the player's slot.
	var keys: Array = []
	for version: int in range(1, PC.LATEST + 1):
		var fields := PC.fields_for(version)
		if data.appearance.size() == PALETTE.size() + fields.size():
			keys = PALETTE.keys() + fields
			break
	var look := snapshot(actor_type, data.appearance)
	if keys.is_empty() or look.is_empty():
		return {}
	for key: String in keys:
		if not data.appearance.has(key) or look.appearance[key] != data.appearance[key]:
			return {}
	var title := _title(data.title) if data.get("title") is String else ""
	return {"look": look, "title": title}


## Validate everything the player asked to copy before applying version
## limits. An older server may support the saved outfit but not the haircut.
static func available(look: Dictionary, version: int, section := "") -> bool:
	if look.is_empty() or (not section.is_empty() and section not in DESIGNS.SECTIONS):
		return false
	var values: Dictionary = look.appearance if section.is_empty() else \
		DESIGNS.from_section(section, look.appearance, PC.LATEST)
	if not PC.validate(values, version).ok:
		return false
	var module := int(values.get("hair_module", 0))
	return module <= 1 or not MODULES.resolve(module, "female" if look.actor_type == 0 else "male").is_empty()


## Read the current edits at the moment Try is pressed. This allows the
## player to combine several slots without undoing the last selection.
static func preview(current: Dictionary, saved: Dictionary, version: int, section := "") -> Dictionary:
	if current.is_empty() or not available(saved, version, section) or current.actor_type != saved.actor_type:
		return {}
	if section.is_empty():
		return saved.duplicate(true)
	var target := current.duplicate(true)
	target.appearance.merge(DESIGNS.from_section(section, saved.appearance, PC.LATEST), true)
	return target


func save(slot: int, look: Dictionary) -> Error:
	if slot < 0 or slot >= SLOTS or not look.has("actor_type") or not look.has("appearance"):
		return ERR_INVALID_PARAMETER
	var checked := snapshot(look.actor_type, look.appearance)
	if not available(checked, PC.LATEST):
		return ERR_INVALID_DATA
	return _write(slot, checked, entry(checked.actor_type, slot).get("title", ""))


static func _title(text: String) -> String:
	return text.strip_escapes().strip_edges().left(TITLE_LIMIT)


func rename_slot(actor_type: int, slot: int, title: String) -> Error:
	var look := recall(actor_type, slot)
	if look.is_empty():
		return ERR_DOES_NOT_EXIST
	return _write(slot, look, _title(title))


func _write(slot: int, checked: Dictionary, title: String) -> Error:
	var folder := ProjectSettings.globalize_path(_folder)
	var error := DirAccess.make_dir_recursive_absolute(folder)
	if error != OK:
		return error
	var path := _path(checked.actor_type, slot)
	var scratch := path + ".tmp"
	var file := FileAccess.open(scratch, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	checked.schema = 1
	if not title.is_empty():
		checked.title = title
	file.store_string(JSON.stringify(checked))
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(scratch), ProjectSettings.globalize_path(path))


func forget(actor_type: int, slot: int) -> Error:
	if slot < 0 or slot >= SLOTS or actor_type not in [0, 1]:
		return ERR_INVALID_PARAMETER
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(_path(actor_type, slot)))
