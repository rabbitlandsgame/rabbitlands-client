extends SceneTree
## Map picking and world label clearance without touching real saved marks.

var failures := 0
var checks := 0

func _init() -> void:
	call_deferred("_run")

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	main.exterior_stream.set_process(false)
	root.get_node("Network").set_process(false)
	var state: Node = root.get_node("AppState")
	state.current_map = "landfall"
	main.game_view.show()
	main.full_map.show()
	main.map_image.show()
	await process_frame
	var entry := MapRegistry.resolve(main.map_registry, "landfall")
	var manifest := WorldManifest.load_file(ProjectSettings.globalize_path(entry.manifest))
	main.adapter = manifest.coordinate_adapter()
	main._configure_full_map(manifest)
	var console: ConsoleCommands = main.console_commands
	console.current_map = "landfall"
	console.marks.clear()
	var tile := Vector2i(147, 248)
	console.save_mark(tile, "Sunleaf")
	console.save_mark(Vector2i(148, 249), "Sunleaf")
	console.save_mark(Vector2i(172, 138), "Flint")
	main._sync_map_markers()
	var map: Control = main.map_image
	var overlay: Control = main.map_marker_overlay
	var camera: Camera3D = main.full_map_camera
	var point: Vector3 = main.adapter.tile_center(tile.x, tile.y)
	await process_frame
	await process_frame
	var items: Array = overlay._personal._targets
	_expect(items.size() == 3, "all crosses projected inside the map picture")
	var names: Array[Rect2] = []
	for item: Dictionary in items:
		var area: Rect2 = item.area
		_expect(area.has_area() and overlay._picture_rect().encloses(area), "name fits in the picture")
		for other: Rect2 in names:
			_expect(not area.intersects(other), "neighbouring names do not overlap")
		names.append(area)
		var goal: Dictionary = main._named_map_goal(map, area.get_center())
		_expect(goal.get("tile") == ConsoleCommands.mark_tile(item.mark), "walking by name uses the saved tile")
		_expect(overlay.label_at(area.get_center()) == item.mark.label, "hover matches the rendered name")
	var editor: Control = main._mark_editor
	if not items.is_empty():
		main._edit_map_mark(items.front().area.get_center())
		_expect(editor.visible and editor.field.text == "Sunleaf" and editor.tile == tile
			and editor._remove.visible, "right-click identifies one copy for editing")
		_expect(editor.field.has_focus(), "typing goes to the editor")
		var cancel := InputEventKey.new()
		cancel.keycode = KEY_ESCAPE
		cancel.physical_keycode = KEY_ESCAPE
		cancel.pressed = true
		root.push_input(cancel, true)
		await process_frame
		_expect(not editor.visible and console.marks.size() == 3, "cancel leaves the mark alone")
	var empty: Vector3 = main.adapter.tile_center(221, 264)
	var here: Vector2 = overlay._texture_position(camera.unproject_position(empty))
	main._edit_map_mark(here)
	_expect(editor.visible and editor.tile == Vector2i(221, 264) and editor.original.is_empty(),
		"an empty spot offers the tile under the pointer")
	_expect(not editor._remove.visible and editor._save.disabled, "empty names cannot be submitted")
	main.full_map.hide()
	_expect(not editor.visible, "leaving the map closes its editor")

	var marker: MapMarker3D = main.player_mark_nodes["Sunleaf"]
	var game: Camera3D = main.gameplay_camera
	game.global_position = marker.global_position + Vector3(0, 9, 10)
	game.look_at(marker.global_position)
	var label := marker.get_node("WorldLabel") as Label3D
	var anchor := label.global_position
	var banner := Rect2(game.unproject_position(anchor) - Vector2(60, 42), Vector2(120, 84))
	var occupied: Array[Rect2] = [banner]
	marker.place_personal_name(game, Vector2(76, 26), occupied, marker.global_position)
	_expect(occupied.size() == 2 and not occupied.back().intersects(banner)
		and not banner.has_point(game.unproject_position(label.global_position)),
		"the player banner does not hide a mark's name")
	_expect(marker.server_tile == tile and marker.global_position.is_equal_approx(point),
		"clearing the name leaves the beacon at the saved location")
	occupied.clear()
	marker.place_personal_name(game, Vector2(76, 26), occupied, marker.global_position + Vector3.RIGHT * 3.0)
	_expect(label.global_position.is_equal_approx(anchor), "the name returns to its anchor when clear")
	state.current_map = "four_gates"
	main._sync_map_markers()
	_expect(overlay._personal._targets.is_empty() and main.player_mark_nodes.is_empty(),
		"old hit boxes and effects cannot survive a map switch")
	main.queue_free()
	await process_frame
	print("Personal map marks: %d checks, %d failures" % [checks, failures])
	quit(failures)
