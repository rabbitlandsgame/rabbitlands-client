extends "res://tests/test_map_object_regrounding.gd"
## Exercise the client snapshot, placement and click path together on known
## terrain. Screen coordinates come from the drawn models, never the colliders.

func run() -> void:
	# This fixture supplies its own navigation floor. A fresh graphics profile
	# can otherwise start an asynchronous continent bake before the UI loads.
	OS.set_environment("ELORIA_NO_MAP_CACHE", "1")
	root.size = Vector2i(1280, 720)
	main = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	main.set_physics_process(false)
	root.get_node("Network").set_process(false)
	var state: Node = root.get_node("AppState")
	state.current_map = "ssarathi_gauntlet_3"
	var floor := navigation_floor(3.0)
	main.world_root.add_child(floor)
	var center: Vector3 = main.adapter.tile_center(100, 100)
	floor.global_position = Vector3(center.x, 2.5, center.z)
	var camera: Camera3D = main.gameplay_camera
	main.camera_rig.set_process(false)
	main.camera_rig.set_physics_process(false)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 38
	var at := Vector3(center.x, 3.4, center.z)
	camera.look_at_from_position(at + Vector3(1, 31, 19), at, Vector3.UP)
	await settle()
	var book: Dictionary = main.world_object_models.harvestables
	var pickups := []
	var walls := []
	for key: String in book.models:
		if not key.begins_with("isle_h"):
			continue
		var label: String = book.models[key].label
		var variant := (book.variants.get(label, []) as Array).find(key)
		pickups.append([label, key, {"variant": variant} if variant >= 0 else {}])
		if key in book.wallVariants.get(label, []):
			walls.append([label, key, {"placement": "wall", "variant": 2,
				"yaw": 90.0 * (walls.size() % 4), "inset": 0.75}])
	expect(pickups.size() == 40 and walls.size() == 17, "all field and wall choices")
	for reward: String in ["Descent Chest", "Descent Fine Chest", "Descent Ornate Chest"]:
		pickups.append([reward, main.world_object_models.interactives.roles[reward], {}])
	pickups.append(["Cache", "serpent_reliquary", {}])
	walls.append(["Cache", "frozen_coffer", {}])
	state.ground_bags = {7: {"bag_id": 7, "x": 109, "y": 109}}
	main._sync_ground_bags()
	state.world_objects = {6010: {"object_id": 6010, "x": 106, "y": 109, "model": "ctf_blue_flag"}}
	main._sync_placed_objects()
	await settle()
	var bag: GroundBag3D = main.ground_bag_nodes[7]
	var sack: MeshInstance3D = bag.get_node("LootSack")
	var point := sack.to_global(sack.mesh.get_aabb().get_center())
	expect(bag.grounded and is_equal_approx(sack.global_position.y, 3.0), "loot sack rests on terrain")
	var pixel := camera.unproject_position(point)
	expect(main._pick_ground_bag(pixel) == 7, "clicking the sack selects bag 7")
	expect(main._pick_map_object(pixel) == null, "bag has its own pick layer")
	var placed: PlacedObject3D = main.placed_object_nodes[6010]
	expect(placed.get_node("Shape").mesh.get_meta("rl_isle_visual", "") == "T03", "flag snapshot")
	await check_picks(state, camera, "ssarathi_gauntlet_3", pickups)
	await check_picks(state, camera, "whitehorn_gauntlet_2", walls)
	await check_picks(state, camera, "amberwood_gauntlet", [["Cache", "gauntlet_strongbox", {}]])
	state.ground_bags = {}
	state.world_objects = {}
	main._sync_ground_bags()
	main._sync_placed_objects()
	await settle()
	expect(main._pick_ground_bag(pixel) == -1 and not is_instance_valid(placed), "withdrawn props leave the scene")
	floor.queue_free()
	if not await cleanup_owned_main(state):
		return
	print("ISLE PICKS ", pickups.size() + walls.size() + 1, " placements, ", failures, " failures")
	quit(1 if failures else 0)

func check_picks(state: Node, camera: Camera3D, map: String, items: Array) -> void:
	var objects := {}
	var hints := {}
	for i: int in items.size():
		var id := 3000 + i
		var kind := EloriaProtocol.MAP_OBJECT_HARVEST if str(items[i][1]).begins_with("isle_h") \
			else EloriaProtocol.MAP_OBJECT_INTERACTIVE
		objects[id] = {"object_id": id, "kind": kind, "label": items[i][0],
			"x": 91 + 3 * (i % 7), "y": 91 + 3 * int(i / 7.0), "detail": ""}
		hints[id] = items[i][2]
	state.current_map = map
	main._map_presentation = {"map": map, "nodes": hints}
	state.map_objects = objects
	main._sync_map_objects()
	await settle()
	for id: int in objects:
		var node: MapObject3D = main.map_object_nodes[id]
		var model := node.get_node_or_null("Model") as Node3D
		if model == null:
			expect(false, "model missing " + node.label)
			continue
		var center := model.to_global(MapObject3D.model_space_bounds(model).get_center())
		var screen := camera.unproject_position(center)
		var picked: MapObject3D = main._pick_map_object(screen)
		expect(camera.get_viewport().get_visible_rect().has_point(screen) and node.model_id == items[id - 3000][1]
			and picked == node and main._pick_ground_bag(screen) == -1,
			"click " + node.label + " " + node.model_id)
	state.map_objects = {}
	main._sync_map_objects()
	await settle()
	expect(main.map_object_nodes.is_empty(), "withdrawn objects leave the scene")
