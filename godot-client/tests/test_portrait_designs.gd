extends SceneTree
## Exercise the same player data through editable fields, local slots, the
## creation suffix, enhanced actor spawn and the final High identity. No socket.
const Designs := preload("res://src/ui/appearance_designs.gd")
const Book := preload("res://src/ui/appearance_history.gd")
const PC := preload("res://src/actors/portrait_customization.gd")
const Wire := preload("res://src/network/protocol.gd")
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Fits := preload("res://src/ui/portrait_family_fits.gd")
const Kits := preload("res://src/ui/creation_archetypes.gd")
const LookMap := preload("res://src/actors/npc_character_looks.gd")
const TRIAL := {"face_scar": 2, "face_paint": 3, "earrings": 4}
var checks := 0
var problems := 0
var cases := {}
var responses := {}


func _check(valid: bool, description: String) -> void:
	checks += 1
	if not valid:
		problems += 1
		push_error(description)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--echo":
		responses = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
		_check(not responses.is_empty(), "Server echo fixtures")
	var client := root.get_node("Network")
	var previous: int = client.appearance_protocol_version()
	client.block_for_hud_preview()
	var book := Book.new("user://test_portraits_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var catalog := Stage.data("models")
	var chosen := {}
	for version: int in [1, 2, 3, 4]:
		_check(PC.encode({}, version).size() == [0, 10, 19, 58, 61][version], "wire size")
		client._set_appearance_protocol(version)
		_old_slot(book, version)
		var entries := CreationBaseLibrary.rows(catalog, version)
		for label: String in Designs.PORTRAITS:
			var recipe: Dictionary = Designs.PORTRAITS[label]
			var look := Designs.portrait(label, version)
			if version < 3:
				_check(look.is_empty(), label + " requires an eligible peer")
				continue
			var sex := "female" if recipe.body == 0 else "male"
			var fit := RLHeadHairModules.resolve(look.hair_module, sex)
			_check(not fit.is_empty() and fit.fallback_style == AppearanceVariants.hair_style(look.hair),
				label + " legal fallback style")
			var shot := Book.snapshot(recipe.body, look)
			_check(not shot.is_empty() and Book.available(shot, version), label + " local preview")
			_check(book.save(0, shot) == OK and book.recall(recipe.body, 0) == shot, label + " save/reload")
			_check(book.forget(recipe.body, 0) == OK, label + " remove private test slot")
			_check(Book.snapshot(recipe.body, look.merged(TRIAL)) == shot, label + " trial excluded from slot")
			_check(PC.encode(look.merged(TRIAL), version) == PC.encode(look, version),
				label + " trial excluded from network")
			_check(not PC.validate(look, 2).ok, label + " no silent downgrade")
			_check(look == Designs.portrait(label, version), label + " stable selection")
			_compare(client, label, shot, version)
			if version == 4:
				chosen[str(RLHeadPortraitMap.controls(look, sex))] = true
		if version < 3:
			continue
		for row: Dictionary in entries:
			if row.id in ["study_mira", "study_rowan"] or Fits.FITS.has(row.id):
				var look: Dictionary = row.look.appearance
				var shot := Book.snapshot(row.look.actor_type, look)
				_check(not shot.is_empty(), row.id + " valid editable fields")
				if shot.is_empty():
					continue
				_compare(client, row.id, shot, version)
				if Fits.FITS.has(row.id):
					for field: String in Fits.FITS[row.id]:
						var allowed := Designs.FACE_SHAPE + Designs.PAINT + ["skin_age", "hair_grey"]
						var expected := int(Fits.FITS[row.id][field]) if PC.field_version(field) <= version \
							else int(PC.DEFAULTS[field])
						_check(field in allowed and look[field] == expected,
							row.id + " applied supported portrait field " + field)
	_check(chosen.size() == Designs.PORTRAITS.size(), "distinct structures")
	_check(Fits.FITS.size() == 36, "whole Human family gallery")
	_ambient()
	if args.size() == 2 and args[0] == "--emit":
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		file.store_string(JSON.stringify(cases, "\t"))
		file.close()
	if not responses.is_empty():
		_check(responses.size() == cases.size(), "each negotiated PC/3 look echoed")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(book._folder))
	client._set_appearance_protocol(previous)
	print("PORTRAIT_DESIGNS ", checks, " checks, ", cases.size(), " PC/3 designs, ",
		responses.size(), " server echoes, ", problems, " failed")
	quit(1 if problems else 0)


func _old_slot(book: Book, version: int) -> void:
	var original := {"skin": 1, "hair": 117, "eyes": 4, "shirt": 2, "pants": 1, "boots": 0}
	for field: String in PC.fields_for(version):
		original[field] = PC.DEFAULTS[field]
	original.nose = 71
	var folder := ProjectSettings.globalize_path(book._folder)
	DirAccess.make_dir_recursive_absolute(folder)
	var path := book._path(1, 1)
	var file := FileAccess.open(path, FileAccess.WRITE)
	var data := {"schema": 1, "actor_type": 1, "appearance": original, "title": "Test"}
	file.store_string(JSON.stringify(data))
	file.close()
	var before := FileAccess.get_sha256(path)
	var result := book.entry(1, 1)
	_check(not result.is_empty() and result.look == Book.snapshot(1, original) and result.title == "Test",
		"PC/%d complete prefix and neutral suffix" % version)
	_check(FileAccess.get_sha256(path) == before, "reading a slot never upgrades the file")
	original.erase("jaw")
	original.face_paint = 2
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	_check(book.entry(1, 1).is_empty(), "reject partial prefix and unknown key")
	book.forget(1, 1)


func _compare(client: Node, label: String, shot: Dictionary, version: int) -> void:
	var look: Dictionary = shot.appearance
	var sex := "female" if shot.actor_type == 0 else "male"
	var values := look.merged({"actor_type": shot.actor_type})
	_check(client.validate_creation_appearance(values) == OK, label + " negotiated creation")
	var create := Wire.create_character("Test", "fixture", values, 0, version)
	var suffix := create.slice(create.find(0, 3) + 1)
	_check(PC.decode(suffix, 9) == PC.normalized(look), label + " exact suffix")
	var body := PackedByteArray()
	body.resize(28)
	body[10] = suffix[5]
	body[12] = suffix[0]
	body[13] = suffix[1]
	body[17] = suffix[6]
	body[27] = 1
	var outfit := Kits.loadout_at(0)
	for part: int in [0, 1, 2, 3, 4, 5, 6]:
		body[[19, 18, 20, 21, 15, 14, 16][part]] = outfit[part]
	body.append_array("Test".to_ascii_buffer())
	body.append_array(PackedByteArray([0, 0, 0, 255, suffix[7], 0, 87, 65, 1, suffix[2], suffix[3], suffix[4], 112]))
	body.append_array(suffix.slice(9))
	var remote := Wire.decode_actor(body, true)
	_check(remote.equipment_visuals == outfit, label + " gear survives independently")
	_check(Book.snapshot(remote.actor_type, remote.appearance) == shot, label + " remote and creator values")
	var expected := RLHeadPortraitMap.face(look, sex).to_dict()
	_check(RLHeadPortraitMap.face(remote.appearance, sex).to_dict() == expected,
		label + " remote and creator heads")
	if version == 3:
		cases[label] = {"suffix": suffix.hex_encode(), "appearance": look, "body": shot.actor_type}
		if not responses.is_empty():
			_check(responses.has(label), label + " server echoed")
			if responses.has(label):
				var packet := Wire.decode_actor(str(responses[label]).hex_decode(), true)
				_check(Book.snapshot(packet.actor_type, packet.appearance) == shot, label + " server reloaded values")
				_check(RLHeadPortraitMap.face(packet.appearance, sex).to_dict() == expected,
					label + " server echo likeness")


func _ambient() -> void:
	var packet := {"kind": 2, "name": "Market Porter", "actor_type": 1, "actor_id": 57,
		"x": 8, "y": 22, "appearance": {"shirt": 3}, "equipment_visuals": {5: 209}}
	var before := packet.duplicate(true)
	for race: String in LookMap.ANCESTRIES:
		for sex: String in ["female", "male"]:
			var model := race + "_" + sex
			var seen := {}
			var faces := {}
			var garments := {}
			for i in 64:
				var first := packet.merged({"npc_id": "port/" + str(i)})
				var next := first.merged({"actor_id": 395, "x": 0, "name": "Longshoreman"}, true)
				var look := LookMap.ambient(first, model)
				_check(not look.is_empty() and look == LookMap.ambient(next, model), model + " stable ID")
				var features := []
				for key: String in CharacterProportions.FACE_FIELDS:
					features.append(look[key])
				faces[features] = true
				var clothed := LookMap.present(first, {}, {}, model)
				_check(not clothed.npc_dyes.has("shirt") and clothed.npc_dyes == LookMap.present(next, {}, {}, model).npc_dyes,
					model + " stable dyes preserve the server shirt")
				var plain := first.duplicate()
				plain.erase("appearance")
				var dyes: Dictionary = LookMap.present(plain, {}, {}, model).npc_dyes
				garments[[dyes.shirt, dyes.pants, dyes.boots]] = true
				if race == "luminous":
					var cut := RLHeadHairModules.resolve(look.hair_module, sex)
					_check(not cut.is_empty() and cut.fallback_style == AppearanceVariants.hair_style(look.hair),
						model + " eligible hair")
				else:
					_check(look.size() == CharacterProportions.FACE_FIELDS.size() and not look.has("hair"),
						model + " keep ears and crests")
				seen[look.jaw] = true
			_check(seen.size() >= 6, model + " ambient variety")
			_check(faces.size() == 64 and garments.size() == 64, model + " individually fitted ambient sample")
			var reloaded := packet.merged({"actor_id": 91, "name": "market porter", "rotation": 90}, true)
			_check(LookMap.ambient(packet, model) == LookMap.ambient(reloaded, model),
				model + " same roster identity on later allocations")
			var displayed := LookMap.present(packet, {}, {}, model)
			_check(packet == before and displayed.appearance.shirt == 3 and displayed.equipment_visuals == {5: 209},
				model + " authoritative data preserved")
	_check(LookMap.ambient({"kind": 1, "name": "Market Porter"}, "luminous_male").is_empty(),
		"never assign player identities")
	_check(LookMap.ambient(packet, "rabbit").is_empty(), "ignore creatures")
	_check(LookMap.ambient({"kind": 2}, "luminous_female").is_empty(), "skip packets without identity")
