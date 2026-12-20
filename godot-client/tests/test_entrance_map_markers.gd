extends SceneTree
## Entrances remain discoverable before server objects arrive, in every map view.
## A cave keeps its tan dot and permanent name; a building's door is a round dot
## in its shop's colour (tan without one), named on hover only, a size down on
## the minimap and left off the continent overview. Daily contracts adds
## a gold marker and a permanent service label at the watch house.

## Every door into an interior, from the interiors' sources (publish_cartography.py INTERIOR_SOURCES): the caves
## (a section has several doors, `entrances`, or the old single `entrance`: underground_source.py) and Landfall's
## building rooms (every door in `entrances`: town_source.py). A source not written yet has no doors.
const SOURCES := [
	["res://../eloria-assets/maps/continent-v2/_continent_v2/content/underground.json", "underground"],
	["res://../eloria-assets/maps/continent-v2/_continent_v2/content/landfall_town.json", "building"],
]
const ServiceOverlay := preload("res://src/ui/service_map_overlay.gd")
const EntranceOverlay := preload("res://src/ui/entrance_map_overlay.gd")
const MinimapOverlay := preload("res://src/ui/minimap_marker_overlay.gd")
## map -> [[label, x, y, object, kind, category], ...]
var EXPECTED := {}
var failures := 0
var captures := ""

func _init() -> void:
	call_deferred("run")

func expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func displayed_name(door: Array) -> String:
	return ("Daily contracts · " if int(door[3]) == 59208 else "") + str(door[0])

func run() -> void:
	root.size = Vector2i(1280, 800)
	var doors := 0
	var cave_doors := 0
	var cave_sections := 0
	for source: Array in SOURCES:
		if not FileAccess.file_exists(str(source[0])):
			continue
		var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(str(source[0])))
		for section: Dictionary in plan.sections:
			var listed: Array = section.get("entrances", [section.entrance] if section.has("entrance") else [])
			if source[1] == "underground":
				cave_sections += 1
			for door: Dictionary in listed:
				var kind := str(door.get("kind", source[1]))
				var label := str(door.get("label", "")) if not str(door.get("label", "")).is_empty() else str(section.name)
				if not EXPECTED.has(str(door.map)):
					EXPECTED[str(door.map)] = []
				(EXPECTED[str(door.map)] as Array).append([label, int(door.tile[0]), int(door.tile[1]),
					int(door.object), kind, str(door.get("category", ""))])
				doors += 1
				if kind != "building":
					cave_doors += 1
	expect(cave_doors >= cave_sections / 2 and EXPECTED.size() >= 4,
		"The caves' doors stand on the exterior maps: %d doors on %d maps" % [cave_doors, EXPECTED.size()])
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--captures":
		captures = args[1]
		DirAccess.make_dir_recursive_absolute(captures)
	var main: Control = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	root.get_node("Network").set_process(false)
	main.game_view.show()
	main.get_node("LoginPanel").hide()
	main.full_map.show()
	var state: Node = root.get_node("AppState")
	var legend: RichTextLabel = main.find_child("MapLegend", true, false)
	expect(legend.text.contains("[color=#e8d09b]•[/color] Insides entrance"), "Legend describes the tan entrance dot")
	for mid: String in EXPECTED:
		state.current_map = mid
		state.map_objects = {}
		main._sync_map_objects()
		var wanted_doors: Array = EXPECTED[mid]
		var count := wanted_doors.size()
		var records: Array = main._current_entrance_records()
		expect(records.size() == count, "%s has its %d entrances: %d" % [mid, count, records.size()])
		if records.size() != count:
			continue
		var by_object := {}
		for record: Dictionary in records:
			by_object[int(record.objectId)] = record
		var objects := {}
		for door: Array in wanted_doors:
			var record: Dictionary = by_object.get(int(door[3]), {})
			var wanted := Vector2i(int(door[1]), int(door[2]))
			expect(not record.is_empty() and record.label == door[0]
				and Vector2i(record.serverTile[0], record.serverTile[1]) == wanted,
				"%s entrance %d name and coordinates" % [mid, int(door[3])])
			expect(not record.is_empty() and EntranceOverlay.is_building(record) == (door[4] == "building")
				and str(record.get("category", "")) == door[5],
				"%s entrance %d kind and category" % [mid, int(door[3])])
			objects[int(door[3])] = {"object_id": door[3], "kind": EloriaProtocol.MAP_OBJECT_INTERACTIVE,
				"x": wanted.x, "y": wanted.y, "label": "Portal", "detail": "Beyond it lies " + str(door[0]) + "."}
		var marks: Array[Dictionary] = main._collect_minimap_marks()
		var entrances := marks.filter(func(mark: Dictionary) -> bool: return mark.get("type") == &"entrance")
		expect(entrances.size() == count, "Every entrance is on the minimap before server objects arrive")
		for mark: Dictionary in entrances:
			var door_index := wanted_doors.find_custom(func(door: Array) -> bool: return displayed_name(door) == str(mark.label))
			if door_index < 0:
				expect(false, "%s minimap entrance %s is a known door" % [mid, str(mark.label)])
				continue
			var found: Array = wanted_doors[door_index]
			if int(found[3]) == 59208:
				expect(EntranceOverlay.is_building(mark) and mark.get("contracts", false)
					and float(mark.get("radius", 0.0)) > MinimapOverlay.DOOR_RADIUS
					and mark.colour == Color("ffda76"), "the contract desk stands out on the minimap")
			elif found[4] == "building":
				expect(EntranceOverlay.is_building(mark) and float(mark.get("radius", 0.0)) == MinimapOverlay.DOOR_RADIUS
					and MinimapOverlay.DOOR_RADIUS < MinimapOverlay.BASE_RADIUS,
					"%s: the minimap draws the building door %s a size down, unlabelled" % [mid, str(found[0])])
				expect(mark.colour == ServiceOverlay.door_colour({"category": found[5]}),
					"%s: the building door %s is its shop's colour" % [mid, str(found[0])])
			else:
				expect(not EntranceOverlay.is_building(mark) and mark.colour == EntranceOverlay.DOT_COLOUR,
					"%s: the cave %s keeps the tan dot" % [mid, str(found[0])])
		state.map_objects = objects
		main._sync_map_objects()
		marks = main._collect_minimap_marks()
		entrances = marks.filter(func(mark: Dictionary) -> bool: return mark.get("type") == &"entrance")
		expect(entrances.size() == count, "Server doorways do not duplicate the permanent entrance dots")
		expect(marks.filter(func(mark: Dictionary) -> bool: return str(mark.get("glyph", "")) == "P").is_empty(), "Entrances use their dot instead of P")
		var waypoints: Array[Dictionary] = main._collect_map_waypoints()
		var entrance_waypoints := waypoints.filter(func(mark: Dictionary) -> bool: return mark.get("type") == &"entrance")
		var names := wanted_doors.map(displayed_name)
		expect(entrance_waypoints.size() == count and entrance_waypoints.all(
			func(mark: Dictionary) -> bool: return names.has(str(mark.label))),
			"Live Tab map names every entrance (a cave permanently, a building door on hover)")
		main.map_marker_overlay.set_live_marks(marks)
		expect(main.map_marker_overlay._live_overlay._marks.filter(func(mark: Dictionary) -> bool: return mark.get("type") == &"entrance").is_empty(), "Full map draws each entrance once")
		# Preview the door's region while standing on another map (Ringholm has a cave of its own).
		state.current_map = "ringholm" if mid != "ringholm" else "landfall"
		main._preview_region(main._region_index_for_map(mid))
		await process_frame
		var overlay: Control = main._entrance_preview_overlay
		expect(overlay.labels_visible, "Individual map previews retain entrance names")
		expect(overlay._marks.size() == count, "Region preview has every entrance of " + mid)
		for mark: Dictionary in overlay._marks:
			var door_index := wanted_doors.find_custom(func(door: Array) -> bool: return int(door[3]) == int(mark.objectId))
			expect(door_index >= 0 and mark.label == displayed_name(wanted_doors[door_index]), "Region preview has the entrance name")
			var point: Variant = overlay.mark_point(mark)
			expect(point is Vector2, "Preview entrance lies on the image")
			if not point is Vector2 or door_index < 0:
				continue
			var found: Array = wanted_doors[door_index]
			var tile: Variant = main._preview_tile_at(point)
			if found[4] == "building":
				# The dot is the painted door on the facade; the door tile is the step in front of it
				# (within underground.py DOOR_REACH, 6 tiles).
				var near: bool = tile is Vector2i and maxi(absi((tile as Vector2i).x - int(found[1])),
					absi((tile as Vector2i).y - int(found[2]))) <= 6
				expect(near, "Preview door dot of %s stands at its doorway" % str(found[0]))
				expect(mark.colour == ServiceOverlay.door_colour({"category": found[5]}),
					"Preview door dot of %s is its shop's colour" % str(found[0]))
				expect(overlay.label_at(point) == displayed_name(found), "Preview names the door %s on hover" % str(found[0]))
			else:
				expect(tile == Vector2i(int(found[1]), int(found[2])), "Preview dot projects to the real doorway tile")
		await capture(mid+"-entrance-map.png")
	state.current_map = "landfall"
	main._configure_continent_overlay(main._active_continent_data())
	var overview: Array = main._entrance_continent_overlay._marks
	expect(overview.size() == cave_doors and not overview.any(func(mark: Dictionary) -> bool: return EntranceOverlay.is_building(mark)),
		"Landfall overview retains cave dots and leaves building doors to the region maps: %d of %d" % [
			overview.size(), cave_doors])
	expect(not main._entrance_continent_overlay.labels_visible, "Continent leaves entrance names to individual maps")
	main._show_continent_view()
	await capture("landfall-entrances-overview.png")
	print("Entrance map markers: ", failures, " failures (", doors, " doors, ", doors - cave_doors, " building doors)")
	await ContinentChunkStream.drain_workers(self)
	main.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)

func capture(name: String) -> void:
	if captures.is_empty():
		return
	for unused in range(5):
		await process_frame
	await RenderingServer.frame_post_draw
	expect(root.get_texture().get_image().save_png(captures.path_join(name)) == OK, "Map preview capture saves")
