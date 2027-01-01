extends SceneTree

## The three-way mountain near Warrenmead has legal lanes into tiny patches
## of Landfall and Twinbrook. Only some landings lead further into each map.
const START := Vector2i(539, 380)
const LEDGE := Vector2i(22, 420)
const LANDFALL := Vector2i(130, 214)
const TWINBROOK := Vector2i(446, 239)
var failures := 0
var stream := ExteriorRegionStream.new()
var state: Node

func _init() -> void:
	call_deferred("_run")

func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _place(region: String, tile: Vector2i) -> Dictionary:
	state.current_map = region
	state.actors[state.local_actor_id] = {"map": region, "x": tile.x, "y": tile.y, "alive": true}
	stream.active_map = region
	return state.actors[state.local_actor_id]

func _click(region: String, tile: Vector2i, run := true) -> Variant:
	var adapter := CoordinateAdapter.new(stream.region_coordinates(region))
	var point := adapter.tile_center(tile.x, tile.y)
	if region == stream.active_map:
		return stream.arm_local_walk(tile, run, point)
	var frame: Transform3D = stream.region_transform(region)
	return stream.arm_walk_to(region, tile, run, frame * point)

func _follow(run: bool) -> Array[String]:
	var maps: Array[String] = []
	for i in 40:
		var walk := stream.pending_walk
		if walk.is_empty():
			break
		var region: String = walk.issued_from
		var tile: Vector2i = walk.leg_tile
		if walk.has("next_map"):
			_expect(stream.take_continuation(region, _place(region, tile)).is_empty(),
				"Standing on the exit waits for the actual change of map")
			region = walk.next_map
			tile = walk.arrival
			maps.append(region)
		var actor := _place(region, tile)
		var next := stream.take_continuation(region, actor)
		if stream.pending_walk.is_empty():
			_expect(next.is_empty(), "Arrival emits no extra command")
			break
		_expect(next.get("run") == run and next.get("tile") == stream.pending_walk.leg_tile,
			"Each verified leg preserves movement mode and its local tile")
		_expect(stream.take_continuation(region, actor).is_empty(), "An actor refresh cannot repeat a leg")
	_expect(stream.pending_walk.is_empty(), "The route finishes in a bounded number of orders")
	return maps

func _check_local_detour(region: String, start: Vector2i, goal: Vector2i) -> void:
	_place(region, start)
	_click(region, goal)
	_expect(stream.pending_walk.has("via"), "A long local detour gets a reachable intermediate tile")
	_expect(_follow(true).is_empty(), "Connected local walks stay on their own map")
	_expect(Vector2i(state.actors[42].x, state.actors[42].y) == goal, "Local detour reaches the original click")

func _check_cold_handoff() -> void:
	var context := preload("res://src/network/coordinate_context.gd").new()
	context.selected = true
	context.profiles = {"warrenmead": {}, "landfall": {}, "twinbrook": {}}
	context.map_id = "warrenmead"
	context.epoch = 1
	stream.coordinate_context = context
	_place("warrenmead", START)
	_click("twinbrook", TWINBROOK)
	var landing: Vector2i = stream.pending_walk.arrival
	state.current_map = "landfall"
	stream.clear(true)
	context.map_id = state.current_map
	context.epoch += 1
	var leg := stream.take_continuation("landfall", _place("landfall", landing))
	_expect(not leg.is_empty() and stream.pending_walk.has("via"), "A cold load resumes in the new map frame")
	context.epoch += 1
	_expect(stream.take_continuation("landfall", _place("landfall", leg.tile)).is_empty()
		and stream.pending_walk.is_empty(), "A same-map teleport cannot revive the route")
	stream.coordinate_context = null

func _run() -> void:
	state = root.get_node("AppState")
	state.local_actor_id = 42
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/registry.json"))
	stream.configure(registry.maps)
	stream._last_position = Vector3(5000, 0, 5000) # camera focus is not the actor
	_place("warrenmead", START)
	_expect(_click("landfall", LEDGE, false) is Vector3
		and stream.pending_walk.get("leg_tile") == Vector2i(542, 380),
		"A deliberate click on the near ledge still takes the three-step crossing")
	_expect(_follow(false) == ["landfall"], "The landing itself can be the exact goal")

	_place("warrenmead", START)
	var rock := Vector2i(169, 6)
	_expect(_click("twinbrook", rock) is Vector3 and stream.pending_walk.get("arrival") == Vector2i(170, 5),
		"A blocked click skips the ledge at (168, 5) that has no way in")
	var last := stream.take_continuation("twinbrook", _place("twinbrook", Vector2i(170, 5)))
	_expect(last.get("tile") == rock, "The server still receives the original blocked click")

	_place("warrenmead", START)
	_expect(_click("twinbrook", TWINBROOK) is Vector3 and stream.pending_walk.get("next_map") == "landfall",
		"The near Twinbrook exits land in pockets. Use Landfall to get to town")
	_expect(stream.pending_walk.leg_tile.y <= 286, "Avoid Landfall's cut-off mountain ledges")
	_expect(_follow(true) == ["landfall", "twinbrook"], "One run order crosses both borders")
	_expect(state.actors[42].x == TWINBROOK.x and state.actors[42].y == TWINBROOK.y,
		"The final server position is the original Twinbrook tile")

	_place("landfall", LEDGE)
	_expect(_click("landfall", LANDFALL, false) != LANDFALL,
		"Two places on the same map may require a detour")
	_expect(_follow(false) == ["warrenmead", "landfall"], "Leave the ledge and re-enter on connected ground")
	_place("warrenmead", START)
	_click("landfall", LANDFALL)
	var retry := stream.take_continuation("landfall", _place("landfall", LEDGE))
	_expect(not retry.is_empty() and stream.pending_walk.get("next_map") == "warrenmead",
		"An alternate server landing replans from the new patch")
	_expect(_follow(true) == ["warrenmead", "landfall"], "A displaced arrival still reaches town")

	_place("warrenmead", START)
	_click("twinbrook", TWINBROOK)
	# The server takes this lane when another player occupies (526, 279).
	stream.take_continuation("landfall", _place("landfall", Vector2i(7, 326)))
	_expect(_follow(true) == ["twinbrook"], "A busy crossing can shift the landing and finish the same walk")

	_place("warrenmead", START)
	_click("ringholm", Vector2i(372, 403))
	var landing: Vector2i = stream.pending_walk.arrival
	stream.take_continuation("landfall", _place("landfall", landing))
	_expect(stream.pending_walk.has("via"), "A long detour has an intermediate walkable target")
	var via: Vector2i = stream.pending_walk.leg_tile
	var shifted := stream.take_continuation("landfall", _place("landfall", via + Vector2i.RIGHT))
	_expect(not shifted.is_empty() and shifted.tile != via, "A busy intermediate tile cannot stall the walk")
	var stops := _follow(true)
	_expect(not stops.is_empty() and stops.back() == "ringholm", "Several maps and long stretches keep the original click")
	_place("warrenmead", START)
	_expect(_click("suncoil", Vector2i(230, 711)) == null and stream.pending_walk.is_empty(),
		"No shortcut over a visual seam or a boat route")
	_click("twinbrook", TWINBROOK)
	_expect(_click("warrenmead", START + Vector2i.LEFT) == START + Vector2i.LEFT
		and stream.pending_walk.is_empty(), "A short local click replaces the trip")
	_click("twinbrook", TWINBROOK)
	_expect(stream.take_continuation("warrenmead", {"x":539,"y":380,"in_combat":true}).is_empty()
		and stream.pending_walk.is_empty(), "Combat cancels remaining terrain legs")
	_check_local_detour("twinbrook", Vector2i(784, 266), Vector2i(155, 405))
	_check_local_detour("hornmere", Vector2i(497, 616), Vector2i(445, 466))
	_check_cold_handoff()
	stream.free()
	print("exterior walk terrain: ", "PASS" if failures == 0 else "FAIL")
	quit(failures)
