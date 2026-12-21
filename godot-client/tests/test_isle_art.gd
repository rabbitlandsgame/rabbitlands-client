extends SceneTree
## In-engine checks of the public placements, pickups and layout choices.
const Art := preload("res://src/world/isle_art.gd")
const Builder := preload("res://src/world/descent_floor_builder.gd")
const Road := preload("res://src/world/road_scene.gd")
const Bell := preload("res://src/world/bell_scene.gd")
const Interiors := preload("res://src/world/underground_scenery.gd")
var adapter := CoordinateAdapter.new({"metresPerTile": 1.0, "serverOrigin": [0, 512],
	"invertServerY": true, "walkingHeight": 0.0})
var catalog: Dictionary
var checks := 0
var failures := 0
var covered := {}

func _init() -> void:
	run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/world/objects.json"))
	harvest()
	rewards()
	props()
	floors()
	interiors()
	for group: String in ["H", "D", "T", "E"]:
		var missing := []
		for id: String in Art._paths:
			if not id.begins_with(group) or id in covered:
				continue
			if group == "T" and id not in ["T19","T20","T21","T24"] and int(id.substr(1)) > 8:
				continue # streamed by the exterior pass
			if group == "E" and id not in ["E03", "E07"]:
				continue # worn on an animated character
			missing.append(id)
		expect(missing.is_empty(), "no unused %s assets: %s" % [group, missing])
	print("ISLE ART ", covered.size(), " models, ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)

func object(label: String, harvestable: bool, presentation: Dictionary, region := "") -> MapObject3D:
	var node := MapObject3D.new()
	var kind := EloriaProtocol.MAP_OBJECT_HARVEST if harvestable else EloriaProtocol.MAP_OBJECT_INTERACTIVE
	node.configure({"object_id": 45731, "label": label, "kind": kind, "x": 12, "y": 5},
		adapter, catalog, false, presentation, region)
	return node

func harvest() -> void:
	var book: Dictionary = catalog.harvestables
	for key: String in book.models:
		var row: Dictionary = book.models[key]
		if not key.begins_with("isle_h") or not row.get("imported", false):
			continue
		var id := str(row.scene).get_file().left(3).to_upper()
		var choices: Array = book.variants.get(row.label, [])
		var index := choices.find(key)
		var plant := object(row.label, true, {"variant": index} if index >= 0 else {})
		expect(plant.model_id == key and plant.has_node("Model"), "harvest " + key)
		expect(plant.get_node("PickShape").shape is CylinderShape3D, "pick " + key)
		expect(not plant.get_node("Ring").visible, "idle ring " + key)
		expect(plant.get_node_or_null("MapMarker") == null, "map clutter " + key)
		expect(row.scene == Art._paths[id], "catalog path " + key)
		if row.get("mineralSample", false):
			expect(plant.has_node("ResourceLabel") and plant.get_node("ResourceLabel").text == row.label,
				"ore's own name " + key)
		covered[id] = true
		plant.free()

func rewards() -> void:
	var table: Dictionary = catalog.interactives
	for pair: Array in [
		["Descent Chest", "", "D01"], ["Descent Fine Chest", "", "D02"],
		["Descent Ornate Chest", "", "D03"], ["Cache", "ssarathi_gauntlet_3", "D04"],
		["Cache", "whitehorn_gauntlet_2", "D05"], ["Cache", "amberwood_gauntlet", "D06"],
	]:
		var node := object(pair[0], false, {}, pair[1])
		expect(node.has_node("Model") and table.models.get(node.model_id, {}).get("scene") == Art._paths[pair[2]],
			"reward %s in %s" % [pair[0],pair[1]])
		covered[pair[2]] = true
		node.free()

func props() -> void:
	var bag := GroundBag3D.new()
	bag.configure({"bag_id": 700, "x": 15, "y": 10}, adapter)
	root.add_child(bag)
	bag.set_surface_height(3.25)
	var sack := bag.get_node("LootSack") as MeshInstance3D
	expect(sack.mesh == Art.mesh("T01") and is_equal_approx(sack.global_position.y, 3.25), "bag grounded")
	expect(bag.collision_layer == GroundBag3D.PICK_LAYER and sack.layers == GroundBag3D.WORLD_VISUAL_LAYER,
		"loot pick and camera layers")
	covered["T01"] = true
	bag.free()
	for pair: Array in [["ctf_red_flag","T02"], ["ctf_blue_flag","T03"],
		["3dobjects/events/ward_pylon.e3d","T04"], ["3dobjects/events/relic_plinth.e3d","T05"],
		["3dobjects/events/caravan_wagon.e3d","T06"], ["3dobjects/events/fair_stall.e3d","T18"],
		["3dobjects/events/control_standard.e3d","T02"]]:
		var event := PlacedObject3D.new()
		event.configure({"model": pair[0], "object_id": 280}, Vector3(2, 3, 4))
		var mesh := event.get_node("Shape") as MeshInstance3D
		expect(mesh.mesh == Art.mesh(pair[1]) and is_zero_approx(mesh.position.y + mesh.mesh.get_aabb().position.y),
			"placed " + str(pair[0]))
		covered[pair[1]] = true
		event.free()
	# A missing objective must still mark its tile. An unrecognized packet
	# cannot name an arbitrary GLB or select an unrelated catalog item.
	var path: String = Art._paths["T02"]
	Art._paths.erase("T02")
	var fallback := PlacedObject3D.new()
	fallback.configure({"model": "ctf_red_flag", "object_id": 281}, Vector3(2, 3, 4))
	Art._paths["T02"] = path
	var shape := fallback.get_node("Shape") as MeshInstance3D
	expect(shape.mesh != null and is_zero_approx(shape.position.y + shape.mesh.get_aabb().position.y)
		and fallback.find_children("*", "Label3D", false, false).size() == 1, "grounded flag fallback")
	fallback.free()
	var unknown := PlacedObject3D.new()
	unknown.configure({"model": Art._paths["H23"], "object_id": 282}, Vector3(2, 3, 4))
	expect(unknown.get_node("Shape").mesh is CylinderMesh, "untrusted file path stays a marker")
	unknown.free()
	for pair: Array in [["bellwatch", "T06"], ["cinderbank", "T07"], ["reedway", "T08"]]:
		var map := WorldManifest.load_file("res://../eloria-assets/maps/%s/world.json" % pair[0])
		var shell := Node3D.new()
		var scene: Node3D = Bell.new() if pair[0] == "bellwatch" else Road.new()
		shell.add_child(scene)
		scene.call("configure", shell, map)
		var prop := scene.find_child("Isle_" + pair[1], true, false) as MeshInstance3D
		expect(prop != null and prop.mesh == Art.mesh(pair[1]), "map prop " + str(pair[0]))
		if pair[1] != "T06":
			var flags := {}
			for key: String in scene.get("gates"):
				flags[key] = true
			scene.call("apply_state", {"flags":flags})
			for gate: Node3D in scene.get("gates").values():
				expect(not gate.visible, "server opens " + str(pair[0]))
		covered[pair[1]] = true
		shell.free()

func floors() -> void:
	var fixtures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/descent_layouts.json"))
	var themes := Builder.load_themes()
	# The server fixtures cover catacomb and sunken. Exercise the remaining
	# theme on the same walkable grid, using the undercity's server prop keys.
	var undercity: Dictionary = fixtures.layouts[0].duplicate(true)
	undercity.theme = "undercity"
	var swaps := {"grave_markers": "sun_stela", "candle_stake": "incense_brazier", "clay_jars": "crate_stack"}
	for prop: Dictionary in undercity.props:
		prop.asset = swaps.get(prop.asset, prop.asset)
	fixtures.layouts.append(undercity)
	for layout: Dictionary in fixtures.layouts:
		var event := EloriaProtocol.decode_server(EloriaProtocol.ServerMessage.ELORIA_DESCENT_STATE,
			JSON.stringify(layout).to_utf8_buffer())
		var result := Builder.build(event.data, themes, adapter, true)
		var section: Node3D = result.root
		for prop: Node3D in section.find_children("D??_*", "Node3D", true, false):
			var id := str(prop.name).left(3)
			if themes.assets.has(id) and themes.assets[id] == Art._paths[id]:
				expect(not prop.find_children("*", "MeshInstance3D", true, false).is_empty(),
					"floor dressing " + id)
				if id in ["D09", "D12", "D16"]:
					var bounds := MapObject3D.model_space_bounds(prop)
					var front := prop.basis.z.normalized()
					var into: Vector3 = prop.get_meta("cutaway_outward")
					expect(front.dot(into) < -0.99, "carving faces the room " + id)
					var depth := bounds.size.z * prop.scale.z
					expect(is_equal_approx(depth, 0.56) and prop.position.y > -0.05,
						"carving fits wall margin " + id)
				covered[id] = true
		section.free()
	for index in range(7, 21):
		var id := "D%02d" % index
		expect(covered.has(id), "descent floor uses " + id)

func interiors() -> void:
	for map: String in ["landfall_town","landfall_insides"]:
		var config := Interiors.config_for(map)
		for placement: Dictionary in config.placements:
			var id := str(placement.asset)
			if not Art._paths.has(id):
				continue
			expect(config.assets[id] == Art._paths[id], "interior catalog " + id)
			if covered.has(id):
				continue
			var model := GlbSceneCache.instantiate(config.assets[id])
			expect(model != null, map + " loads " + id)
			if model != null:
				Interiors.dress(model, placement, 1)
				expect(model.transform.is_finite() and not model.find_children("*", "MeshInstance3D", true, false).is_empty(),
					"placed " + id)
				model.free()
			covered[id] = true
