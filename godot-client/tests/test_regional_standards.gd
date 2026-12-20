extends SceneTree
## Exercise the same gameplay-camera rays and network commands for every
## island boat and shop. Use the shipped bindings, including reused object
## ids, with an offline frame recorder.

const Heraldry := preload("res://src/world/look/region_heraldry.gd")
const Art := preload("res://src/world/look/island_waymarks.gd")
const INTERACTIVE := EloriaProtocol.MAP_OBJECT_INTERACTIVE

var failures := 0
var main: Control
var state: Node
var camera: Camera3D
var catalog: Dictionary
var sent: Array
var click := InputEventMouseButton.new()


func _init() -> void:
	call_deferred("_run")


func expect(ok: bool, message: String) -> void:
	if ok:
		return
	failures += 1
	push_error(message)


func _run() -> void:
	create_timer(100).timeout.connect(func(): push_error("Heraldry test timed out"); quit(1))
	var network := root.get_node("Network")
	network.block_for_hud_preview()
	var recorder := GDScript.new()
	recorder.source_code = """
extends "res://src/network/network_client.gd"
var sent_frames: Array = []
func send_frame(frame: PackedByteArray, _sensitive := false) -> Error:
	sent_frames.append(frame)
	return OK
"""
	expect(recorder.reload() == OK, "the offline recorder compiles")
	network.set_script(recorder)
	network.block_for_hud_preview()
	sent = network.get("sent_frames")
	state = root.get_node("AppState")
	state.authenticated = false
	main = load("res://src/app/main.tscn").instantiate()
	main.set_script(load("res://tests/fixtures/offline_ui_main.gd"))
	root.add_child(main)
	for frame in 8:
		await process_frame
	main.set_process(false)
	main.set_physics_process(false)
	main.camera_rig.set_process(false)
	main.camera_rig.set_physics_process(false)
	main.main_viewport.size = Vector2i(1280, 720)
	camera = main.gameplay_camera
	catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/world/objects.json"))
	state.authenticated = true
	state.campaign = {}
	state.local_actor_id = 1
	state.actors = {1: {"x": 0, "y": 0, "health": 40, "sitting": false}}
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Heraldry.prepare()
	var prepared := Heraldry._silks.duplicate()
	for fabric: ShaderMaterial in prepared.values():
		expect(fabric.get_rid().is_valid(), "woven standard has a live material")
	_preloaded_cell()
	_towns()
	await _harbours()
	await _shops()
	_hover_only()
	await _close_at_landing()
	expect(not prepared.is_empty() and Heraldry._silks == prepared, "ships and shops reused the prepared fabrics")
	main.queue_free()
	await process_frame
	print("Regional standards: %d failures" % failures)
	quit(1 if failures else 0)


func _close_at_landing() -> void:
	var island := ContinentChunkStream.new()
	root.add_child(island)
	var previous: Node3D = main.world_loader.world_root
	main.world_loader.world_root = island
	island._pending = {"id": "landing", "estimatedResidentBytes": 1}
	island._thread = Thread.new()
	var started := island._thread.start(func() -> Variant:
		OS.delay_msec(200)
		return null)
	expect(started == OK, "arrival cell worker starts")
	main.exterior_stream.clear()
	expect(not main._exterior_close_idle() and island._paused, "close waits for the current island after clearing neighbours")
	var deadline := Time.get_ticks_msec() + 5000
	while not main._exterior_close_idle() and Time.get_ticks_msec() < deadline:
		await process_frame
	expect(island._thread == null and main._exterior_close_idle(), "the active cell finishes before the close receipt")
	main.world_loader.world_root = previous
	island.free()
	expect(ContinentChunkStream.orphans_pending() == 0, "closing at the landing leaves no orphan")

func _preloaded_cell() -> void:
	var ledger: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Heraldry.STANDARDS))
	var id: String = ledger.landfall.keys()[0]
	var stream := ContinentChunkStream.new()
	stream.territory = WorldManifest.new()
	stream.territory.data = {"asset": {"id": "landfall"}}
	var cell := Node3D.new()
	stream.add_child(cell)
	stream.cells[id] = {"root": cell, "pending_standards": true}
	stream.publish_prepared_roads()
	stream.publish_prepared_roads()
	expect(cell.get_child_count() == ledger.landfall[id].size(),
		"a worker-prepared street receives its standards exactly once on publication")
	stream.cells.clear()
	stream.free()


func _towns() -> void:
	var sample := Heraldry.standard("landfall", 1.)
	var panel := (sample.get_node("canvas_awning") as MeshInstance3D).mesh
	var other := Heraldry.standard("reedfall", 1.)
	expect(panel == (other.get_node("canvas_awning") as MeshInstance3D).mesh,
		"all waving banners share the same subdivision")
	var bounds := panel.get_aabb()
	expect(is_equal_approx(bounds.size.z, Heraldry.CLOTH_SIZE.x),
		"cloth width still spans the authored panel")
	expect(is_equal_approx(bounds.size.y, Heraldry.CLOTH_SIZE.y)
		and panel.surface_get_array_len(0) > 100,
		"the original cloth has enough vertices for travelling folds")
	other.free()
	sample.free()
	var ledger: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Heraldry.STANDARDS))
	var devices := {}
	var stalls := {}
	for region: String in ledger:
		var dye: Array = Art.CLOTH[region]
		expect(not devices.has(dye[0]), "unique arms for " + region)
		devices[dye[0]] = region
		var cells: Dictionary = ledger[region]
		expect(not cells.is_empty(), "no missing towns in " + region)
		for id: String in cells:
			var cell := Node3D.new()
			cell.position = Vector3(750., 0., 643.)
			Heraldry.dress_cell(cell, region, id)
			var records: Array = cells[id]
			expect(cell.get_child_count() == records.size(), region + " mounts all pairs including split cells")
			for i in records.size():
				var p: Array = records[i]
				var staff := cell.get_child(i) as Node3D
				var mark := (cell.transform * staff.transform).origin
				# Single-precision map translations round near zero. Require
				# absolute agreement within a tenth of a millimetre.
				var error := mark.distance_to(Vector3(p[0], p[1], p[2]))
				expect(error < .0001, "%s translated foot error %f m" % [region, error])
				var canvas := staff.find_child("canvas_awning", true, false) as MeshInstance3D
				_check_arms(canvas, region, false)
				var silk := canvas.material_override as ShaderMaterial
				var trade := int(silk.get_shader_parameter("trade"))
				if p.size() > 5:
					expect(region == "landfall" and not stalls.has(p[5])
						and trade == Art.TRADES[p[5]][0], "distinct trade sign on the market post")
					stalls[p[5]] = true
				else:
					expect(trade == -1, "central island crest at " + region)
			cell.free()
	expect(stalls == {"tools": true, "inn": true}, "toolkeeper and tavern by the market")
	expect(devices.size() == 17, "every active island has its own crest")


func _check_arms(canvas: MeshInstance3D, region: String, voyage: bool) -> void:
	var silk := canvas.material_override as ShaderMaterial
	expect(silk.shader == Art.BANNER, "uses the harbour cloth")
	expect(int(silk.get_shader_parameter("device")) == Art.CLOTH[region][0], "crest of " + region)
	expect(not silk.get_shader_parameter("common_colours"), "the regional device occupies the centre")
	expect(bool(silk.get_shader_parameter("pennant")) == voyage, "appropriate cut for " + region)


func _place(region: String, oid: int, tile: Vector2i, label := "Portal") -> MapObject3D:
	state.current_map = region
	state.actors[1].x = tile.x
	state.actors[1].y = tile.y
	var dto := {"object_id": oid, "x": tile.x, "y": tile.y,
		"kind": INTERACTIVE, "label": label, "detail": "test"}
	state.map_objects = {oid: dto}
	var obj := MapObject3D.new()
	obj.configure(dto, main.adapter, catalog, true, {}, region)
	main.world_root.add_child(obj)
	main.map_object_nodes[oid] = obj
	return obj


func _remove(obj: MapObject3D) -> void:
	main._focus_interactive(null)
	main.map_object_nodes.clear()
	state.map_objects.clear()
	obj.free()


func _centre(canvas: MeshInstance3D, reverse := false) -> Vector2:
	var p := canvas.to_global(canvas.get_aabb().get_center())
	camera.global_position = p + canvas.global_basis.x.normalized() * (-12. if reverse else 12.)
	camera.look_at(p)
	return camera.unproject_position(p)


func _use(obj: MapObject3D, canvas: MeshInstance3D, name: String) -> void:
	await physics_frame
	await process_frame
	var screen := _centre(canvas)
	expect(not obj._hover_title.visible, name + " silent when standing alongside")
	var context: Dictionary = main._cursor_context_at(screen)
	expect(context.get("interactive") == obj, name + " visible cloth has its own pick")
	expect(MouseCursors.choose(context) == MouseCursors.ENTER, name + " enter cursor")
	main._focus_interactive(context.get("interactive"))
	expect(obj._hover_title.visible, name + " title on hover")
	var title := obj._hover_title
	var pixels := MapObject3D.screen_pixels_per_unit(camera)
	var pos := camera.unproject_position(title.global_position) + Vector2(1., -1.) * title.offset * title.pixel_size * pixels
	var half := Vector2(MapObject3D.label_half_width(title), MapObject3D.label_half_height(title)) * pixels
	var bounds := Rect2(pos - half, half * 2.)
	expect(camera.get_viewport().get_visible_rect().encloses(bounds) and not bounds.has_point(screen),
		name + " keeps the title on screen and the emblem clear")
	if obj.building_door:
		expect(obj.door_label_rect(camera).is_equal_approx(bounds), name + " shifted label click area")
	# A player can drag the minimap over the default position of the
	# prompt. The cloth itself must remain visible from the new spot.
	obj.update_label_focus(true, camera, [bounds])
	var moved := camera.unproject_position(title.global_position) + Vector2(1., -1.) * title.offset * title.pixel_size * pixels
	var clear := Rect2(moved - half, half * 2.)
	expect(camera.get_viewport().get_visible_rect().encloses(clear) and not clear.has_point(screen) \
		and not clear.intersects(bounds), name + " clears a floating minimap")
	if obj.is_boarding_point():
		camera.rotate_object_local(Vector3.RIGHT, -deg_to_rad(camera.fov * .49))
		obj.update_label_focus(true, camera)
		expect(camera.is_position_in_frustum(title.global_position), name + " tall flag at the screen edge")
	main._focus_interactive(null)
	expect(not obj._hover_title.visible, name + " hidden on mouse-out")
	var expected := EloriaProtocol.use_map_object(obj.object_id)
	for reverse: bool in [false, true]:
		sent.clear()
		main._handle_world_click(click, _centre(canvas, reverse))
		expect(sent.size() == 1 and sent[0] == expected, name + " one request from either side")
	sent.clear()
	click.alt_pressed = true
	main._handle_world_click(click, _centre(canvas))
	click.alt_pressed = false
	expect(sent == [EloriaProtocol.look_at_map_object(obj.object_id)], name + " inspect without boarding")


func _approach(obj: MapObject3D, flag: MeshInstance3D) -> void:
	var tile := obj.server_tile
	state.actors[1].y = tile.y + 23
	sent.clear()
	main._handle_world_click(click, _centre(flag))
	expect(sent == [EloriaProtocol.move_to(tile.x, tile.y)], "walk to the boarding point")
	main._on_door_movement_requested(tile + Vector2i.RIGHT)
	state.actors[1].y = tile.y
	main._update_door_approach()
	expect(sent.size() == 1 and main._door_approach.is_empty(), "steering cancels boarding")
	state.actors[1].y = tile.y + 23
	sent.clear()
	main._handle_world_click(click, _centre(flag))
	state.map_objects[obj.object_id].x = tile.x + 10
	state.actors[1].y = tile.y
	main._update_door_approach()
	expect(sent.size() == 1 and main._door_approach.is_empty(), "a reused id cannot board a different ship")
	state.map_objects[obj.object_id].x = tile.x
	state.actors[1].y = tile.y + 23
	sent.clear()
	main._handle_world_click(click, _centre(flag))
	state.actors[1].y = tile.y + 11
	main._update_door_approach()
	expect(sent.size() == 1, "no early boarding")
	state.actors[1].y = tile.y + 3
	main._update_door_approach()
	main._update_door_approach()
	expect(sent == [EloriaProtocol.move_to(tile.x, tile.y), EloriaProtocol.use_map_object(obj.object_id)],
		"one server use when the traveller reaches the pier")


func _harbours() -> void:
	var routes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Heraldry.DEPARTURES))
	var uses := 0
	for region: String in routes:
		for key: String in routes[region]:
			var record: Dictionary = routes[region][key]
			var tile := Vector2i(record.tile[0], record.tile[1])
			var id := int(key)
			var obj := _place(region, id, tile)
			var tag := region + "/" + key
			expect(obj.sailing == record and obj.destination() == record.destination, tag + " binds its voyage")
			expect(obj.is_boarding_point() and obj.offers_map_change(), tag + " crossing type")
			expect(Heraldry.sailing(region, id, tile + Vector2i.RIGHT).is_empty(), tag + " scoped by tile")
			expect(Heraldry.sailing("landfall_town", id, tile).is_empty(), tag + " scoped by region")
			var ship := Node3D.new()
			ship.name = record.node
			main.world_root.add_child(ship)
			ship.position = obj.position + Vector3(10., 0., -12.)
			ship.rotation.y = .714
			expect(obj.bind_placement(ship), tag + " clickable rig")
			var flag := obj._boat_flag.get_node("canvas_awning") as MeshInstance3D
			_check_arms(flag, record.region, true)
			expect(obj._hover_title.text.contains(record.destination), tag + " names the far port")
			await _use(obj, flag, tag)
			if uses == 0:
				_approach(obj, flag)
			uses += 1
			obj.release_placement()
			expect(not obj.placement_bound(), tag + " unbound on retirement")
			await process_frame
			expect(not is_instance_valid(flag), tag + " cloth removed with the old pick")
			expect(obj.bind_placement(ship) and ship.get_child_count() == 2, tag + " one flag and pick on revisit")
			_remove(obj)
			ship.free()
	expect(uses == 24, "both departures of all twelve active island routes")


func _shops() -> void:
	var holes := LookProfile.hole_words("landfall")
	expect(holes.has("kit-sw-palace-keep") and not holes.has("kit-sw-townhouse-dome"),
		"street shops clear the camera while the keep remains visible")
	expect(Heraldry.LANDFALL_SHOPS.has(Heraldry.WATCH_HOUSE_DOOR),
		"daily contracts have a hanging sign in the west ward")
	var rear_doors := 0
	for id: int in Heraldry.LANDFALL_SHOPS:
		var record: Dictionary = catalog.authoredObjects[str(id)]
		var tile := Vector2i(record.exteriorTile[0], record.exteriorTile[1])
		var obj := _place("landfall", id, tile)
		var trade: String = Heraldry.LANDFALL_SHOPS[id][0]
		var canvas := obj.get_node("TradeSign/canvas_awning") as MeshInstance3D
		var silk := canvas.material_override as ShaderMaterial
		expect(obj.trade == trade and int(silk.get_shader_parameter("trade")) == Art.TRADES[trade][0],
			"correct " + trade + " device")
		if id == Heraldry.WATCH_HOUSE_DOOR:
			expect(trade == "contracts" and obj.shop_host == &"Authored_sw_isle_kit_sw_townhouse_blue_001",
				"the watch order hangs from the Watch House")
			expect(obj.has_node("ContractsSign") and obj._hover_title.text.contains("Batu Ensh"),
				"the flag keeps the daily quest and entrance hints")
		expect(obj.sailing.is_empty(), "a shop is never a ship")
		var arch := obj.get_node_or_null("DoorArch") as MeshInstance3D
		if arch != null:
			rear_doors += 1
			# Model-space origins relative to the two portal tiles in Landfall
			# chunk 08_10. Check the painted door, independently of the sign.
			var wall := Basis(Vector3.UP, deg_to_rad(-163.90))
			var origin := Vector3(.964, 0., 4.948) if id == 59207 else Vector3(1.526, 0., 4.671)
			var sill := Vector3(.014, .41, 2.879) if id == 59207 else Vector3(.014, .46, 3.01)
			var foot := arch.transform * (Vector3.DOWN * MapObject3D.DOOR_ARCH_SIZE.y * .5)
			var top := foot + arch.basis.y * 2.17
			expect(foot.distance_to(origin + wall * sill) < .015
				and absf(top.y - (2.66 if id == 59207 else 3.0)) < .015
				and arch.basis.z.dot(wall.z) > .9999, "outline hugs the " + trade + " door")
			var door_pick := obj.get_node("PickShape") as CollisionShape3D
			var radius := (door_pick.shape as CylinderShape3D).radius
			var centre := Vector2(door_pick.position.x, door_pick.position.z)
			expect(centre.length() < radius and centre.distance_to(Vector2(foot.x, foot.z)) < radius,
				"the step and the highlighted door both accept clicks")
			expect(not arch.visible, "no floating outline behind a signed shop")
			obj.update_label_focus(true)
			expect(arch.visible, "the outline points to the targeted rear entrance")
			obj.update_label_focus(false)
			expect(not arch.visible, "the outline clears with the title")
		var pick := obj.get_node("SignPick") as CollisionShape3D
		expect(not obj.shop_host.is_empty(), "every sign has a building")
		obj.set_sign_fade(.65)
		expect(canvas.material_override != silk and pick.disabled, "half-hidden shop keeps its private fade")
		obj.set_sign_fade(1.)
		expect(not canvas.is_visible_in_tree() and pick.disabled, "no floating sign or invisible target")
		obj.set_sign_fade(0.)
		expect(canvas.material_override == silk and canvas.is_visible_in_tree() and not pick.disabled,
			"the sign and its pick shape return with the building")
		await _use(obj, canvas, "landfall/" + trade)
		_remove(obj)
	expect(rear_doors == 2, "rear shops at Calloway's and Mara's")


func _hover_only() -> void:
	var vault := _place("landfall", 511, Vector2i(5, 3), "Storage")
	var chest := _place("stillglass", 512, Vector2i(3, 5), "Cache")
	expect(not vault._hover_title.visible and not chest._hover_title.visible, "no passive location names")
	main._focus_interactive(vault)
	expect(vault._hover_title.visible and not chest._hover_title.visible, "only the hovered vault has a title")
	main._focus_interactive(chest)
	expect(not vault._hover_title.visible and chest._hover_title.visible, "focus changes clear the old location")
	main.game_view.hide()
	main._cursor_refresh_msec = 0
	main._update_action_cursor()
	expect(not chest._hover_title.visible, "leaving the game view clears focus")
	_remove(vault)
	_remove(chest)
