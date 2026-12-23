extends SceneTree
## Exercise live presentation without a login, world or rendering backend.
const Portraits := preload("res://src/actors/npc_portraits.gd")
const Props := preload("res://src/actors/npc_trade_props.gd")
const LOCAL_MAX := {"face_scar": 3, "face_paint": 5, "earrings": 4}
var checks := 0
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 16:
			push_error(message)


func _read(name: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/" + name + ".json"))


func _npc(key: String, type: int) -> Dictionary:
	return {"kind": 2, "name": key, "actor_type": type, "actor_id": 810, "scale": 1.0,
		"x": 20, "y": 40, "rotation": 0, "health": 21, "appearance": {}, "equipment_visuals": {}}


func _run() -> void:
	var registry := _read("models")
	var main = (load("res://src/app/main.gd") as Script).new()
	main.models = registry.models
	main.actor_type_models = registry.actorTypes
	main.npc_looks = registry.npcLooks
	main.npc_characters = _read("npc_characters")
	main.npc_human_faces = _read("npc_human_faces")
	main.equipment_config = _read("equipment")
	var book := _read("npc_portraits")
	var count := 0
	var faces := {}
	var suits := {}
	for key: String in book.npcs:
		var spec: Dictionary = book.npcs[key]
		var primary := _npc(key, int(spec.actorType))
		var reference: Dictionary = main._presentation_dto(primary)
		var human := str(spec.model).begins_with("luminous_")
		var shape: Dictionary = reference.appearance if human else reference.npc_shape
		var signature := []
		for field: String in CharacterProportions.FACE_FIELDS:
			signature.append(shape[field])
		_check(not faces.has(signature), key + " has an individual skull")
		faces[signature] = key
		var dyes := []
		for field: String in ["shirt", "trim", "pants", "boots"]:
			var colour: Color = reference.npc_dyes[field]
			_check(colour.to_html(false) == str(spec.dyes[field]).trim_prefix("#"), key + " " + field)
			dyes.append(colour)
		_check(not suits.has(dyes), key + " has individual cloth colours")
		suits[dyes] = key
		for field: String in spec.get("style", {}):
			var value := int(spec.style[field])
			_check(reference.appearance[field] == value, key + " style " + field)
			if LOCAL_MAX.has(field):
				_check(field not in PortraitCustomization.FIELDS and value >= 0 and value <= LOCAL_MAX[field],
					key + " local detail " + field)
			elif field not in ["skin", "hair", "eyes"]:
				_check(field in PortraitCustomization.FIELDS and value >= 0 and
					value <= PortraitCustomization.maximum(field), key + " supported " + field)
		if human:
			var look: Dictionary = reference.appearance
			_check(look.has("npc_face_origin") and not reference.has("npc_shape"), key + " Human")
			var face := RLHeadPortraitMap.face(look, str(spec.model).trim_prefix("luminous_"))
			for detail: String in LOCAL_MAX:
				_check(face.get(detail) == look.get(detail, 0), key + " rendered " + detail)
			if look.has("hair_module"):
				var cut := RLHeadHairModules.resolve(int(look.hair_module), str(spec.model).trim_prefix("luminous_"))
				_check(not cut.is_empty() and AppearanceVariants.hair_style(look.hair) == cut.fallback_style,
					key + " has fitted hair at every tier")
		else:
			_check(not reference.appearance.has("npc_face") and shape.size() == 10, key + " native")
		var expected: Dictionary = {}
		var person := NpcCharacterLooks.find(primary, main.npc_characters)
		for source: Dictionary in [person, spec]:
			for slot: String in source.get("equipmentVisuals", {}):
				expected[int(slot)] = int(source.equipmentVisuals[slot])
		_check(reference.equipment_visuals == expected, key + " equipment and hand props")
		_check(not expected.has(4) or expected.has(5), key + " keeps the belt with the fitted shirt")
		if key == "bilge diver sath-uma":
			_check(expected.get(5) == 234 and not expected.has(4), "the workshirt overlaps the native waistband")
		var roles: Array = [spec]
		roles.append_array(spec.get("aliases", []))
		for role: Dictionary in roles:
			count += 1
			var raw := _npc(str(role.get("name", key)).left(29).to_upper(), int(role.actorType))
			raw.actor_id += count
			var before := raw.duplicate(true)
			var shown: Dictionary = main._presentation_dto(raw)
			_check(before == raw and shown.name == raw.name and shown.actor_id == raw.actor_id
				and shown.actor_type == raw.actor_type and shown.health == raw.health, key + " state")
			_check(main._model_for_actor(raw) == spec.model, key + " named model")
			for field: String in ["appearance", "npc_shape", "npc_dyes", "equipment_visuals"]:
				_check(shown.get(field) == reference.get(field), key + " stable " + field)
			_check(Props.items(shown) == Props.items(reference), key + " stable profession")
			var wrong := raw.duplicate()
			wrong.actor_type = -1
			_check(Portraits.find(wrong).is_empty(), key + " actor type")
			for kind: int in [1, 3, 4, 5]:
				wrong = raw.duplicate()
				wrong.kind = kind
				var other: Dictionary = main._presentation_dto(wrong)
				_check(not other.has("npc_dyes") and not other.has("npc_shape")
					and other.appearance == raw.appearance, key + " no name collisions outside NPCs")
	_check(count == 352 and faces.size() == 346 and suits.size() == 346, "complete named roster")
	var town := _npc("Hanne Ashby", 349)
	_check(Props.items(town) == ["E01"], "Hanne carries her trade tools across maps")
	# Replacing only the lower half with Work Trousers hides the matching
	# belt and leaves an open rim around the storage keeper's shirt.
	var keeper: Dictionary = main._presentation_dto(_npc("Ressa", 301))
	_check(not keeper.equipment_visuals.has(4) and not keeper.equipment_visuals.has(5),
		"Ressa wears the fitted shirt, belt and trousers together")
	var changed := _npc("Nash", 304)
	changed.equipment_visuals = {3: 113, 5: 209, 6: 1}
	var battle: Dictionary = main._presentation_dto(changed)
	_check(battle.equipment_visuals == {0: 115, 1: 116, 3: 113, 4: 191, 5: 209, 6: 242},
		"real equipment takes precedence over a costume, palette bytes do not")
	var daughter := _npc("Liora Reed", 0)
	daughter.equipment_visuals = {4: 6, 5: 7, 6: 0}
	_check(main._presentation_dto(daughter).equipment_visuals.is_empty(),
		"legacy dye bytes cannot hide her ordinary clothes")
	var stranger := _npc("Passing boatman", 0)
	var first: Dictionary = main._presentation_dto(stranger)
	stranger.actor_id += 1000
	var again: Dictionary = main._presentation_dto(stranger)
	_check(first.npc_dyes.size() == 3 and first.npc_dyes == again.npc_dyes and first.appearance == again.appearance,
		"ambient names retain their deterministic face and clothes")
	for prop: Dictionary in main.get_property_list():
		if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var value: Variant = main.get(prop.name)
			if value is Node and is_instance_valid(value) and value != main and value.get_parent() == null:
				value.free()
	main.free()
	print("NPC portraits: %d roles, %d checks, %d failures" % [count, checks, failures])
	quit(1 if failures else 0)
