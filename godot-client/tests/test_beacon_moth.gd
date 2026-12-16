extends SceneTree
## The light is scenery for one player and must never duplicate the map pin.
const Protocol := preload("res://src/network/protocol.gd")
const Moth := preload("res://src/world/beacon_moth_3d.gd")
const MAP := "./maps/landfall.elm"
var checks := 0
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)


func _marker(label: String, tile := Vector2i(134, 217), id := 562) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(6)
	data.encode_u16(0, id)
	data.encode_u16(2, tile.x)
	data.encode_u16(4, tile.y)
	data.append_array(MAP.to_utf8_buffer() + PackedByteArray([0]))
	data.append_array(label.to_utf8_buffer() + PackedByteArray([0]))
	return data


func _surface(_p: Vector3) -> float:
	return 8.0


func _run() -> void:
	var app := root.get_node("AppState")
	var wing := Moth.new()
	root.add_child(wing)
	var adapter := CoordinateAdapter.new({"metresPerTile":0.5, "serverOrigin":[100,200]})
	var here := adapter.tile_center(134,217)
	here.y = 8.0
	var send := Protocol.ServerMessage.SEND_MAP_MARKER
	app.call("_on_packet", send, _marker("The Smallest Signature", Vector2i(134,217), 560))
	app.call("_on_packet", send, _marker("Glimmer"))
	_check(app.beacon_moth.get("label") == "Glimmer" and app.map_markers.has(560)
		and not app.map_markers.has(562), "No extra map pin, no change to the actual objective.")
	wing.apply(app.beacon_moth, adapter, MAP, _surface)
	wing.follow(0.01, here, false)
	_check(wing.visible and wing._anchor.is_equal_approx(here) and not wing._wings[0].visible,
		"The first clue is just a glint, above the real ground.")
	# A running character can render several tiles behind the server.
	var runner := here + Vector3.BACK * 10.0 * adapter.metres_per_tile
	wing.follow(0.1, runner + Vector3.BACK * 4.0, false)
	wing.follow(0.1, runner, false)
	_check(not wing._nearby, "This client is still outside the greeting radius.")
	app.call("_on_packet", send, _marker("Moth", Vector2i(122,225)))
	wing.apply(app.beacon_moth, adapter, MAP, _surface)
	var start := wing.position
	wing.follow(1.0, runner, false)
	_check(wing._answering and wing._greeting == Moth.REPLY_TIME and wing.position.is_equal_approx(start),
		"The visit can arrive before the runner without skipping the reveal.")
	wing.follow(0.05, here, false)
	_check(wing._wings[0].visible and start.distance_to(wing.position) < 2.0 and wing._travel > 0.5,
		"The wings unfold at the first find.")
	wing.follow(1.30, here, false)
	_check(wing._answering and wing.position.distance_to(here) < 3.5 and wing._halo.scale.x > 0.63,
		"The glint opens beside the reader before she flies to the register.")
	for i in 245:
		wing.follow(1.0/60, here, false)
	_check(wing._anchor.distance_to(wing.position) < 2.5 and wing._dots.size() <= Moth.SPARKS,
		"She hovers over the new anchor, with a bounded trail.")
	var t := wing._lifetime
	wing.apply(app.beacon_moth, adapter, MAP, _surface)
	_check(wing._lifetime == t, "Reapplying a map does not restart the flight.")
	var desk := wing._anchor
	wing.follow(0.1, desk, false)
	app.call("_on_packet", send, _marker("Moth", Vector2i(136,195)))
	wing.apply(app.beacon_moth, adapter, MAP, _surface)
	wing.follow(1.4, desk, false)
	_check(wing._answering and not wing._unfolding and wing.position.distance_to(desk) < 3.5
		and wing.position.y < desk.y + 0.6, "She signs in at the desk while we read the note.")
	for i in 370:
		wing.follow(1.0/60, desk, false)
	_check(not wing._answering and wing._anchor.distance_to(wing.position) < 2.5,
		"Once the page is signed she returns to the giver.")
	for who: String in ["Pip", "Dot", "Wick", "Pollen"]:
		app.call("_on_packet", send, _marker(who))
		wing.apply(app.beacon_moth, adapter, MAP, _surface)
		for i in 180:
			wing.follow(1.0 / 60, here, false)
		app.call("_on_packet", send, _marker(who, Vector2i(136,195)))
		wing.apply(app.beacon_moth, adapter, MAP, _surface)
		wing.follow(1.4, here, false)
		_check(wing._answering and wing.position.distance_to(here) < 3.5, "A local answer before takeoff for " + who)
		match who:
			"Pip": _check(wing._wings[0].rotation.z > 0.6 and absf(wing._wings[1].rotation.z) < 0.1, "One wing waves.")
			"Dot": _check(wing.position.x > here.x + 2.0, "A circle beside the dancer.")
			"Wick": _check(wing._halo.scale.x > 0.8, "The new light grows.")
			"Pollen": _check(wing.position.y < here.y + 0.6, "She dips down.")
		for i in 300:
			wing.follow(1.0 / 60, here, false)
		_check(not wing._answering and wing._anchor.distance_to(wing.position) < 2.5, "Flight resumes for " + who)
	var colours := {}
	for who: String in ["Pip", "Dot", "Wick", "Pollen"]:
		app.call("_on_packet", send, _marker(who + " at home"))
		wing.apply(app.beacon_moth, adapter, MAP, _surface)
		wing.follow(0.1, here, false)
		_check(wing.visible and wing._home and wing._greeting > 0 and wing._name == who,
			"Personal welcome for " + who)
		colours[wing._halo.material_override.albedo_color] = true
		for i in 210:
			wing.follow(1.0 / 60, here, false)
		_check(wing._greeting == 0.0 and wing.position.is_finite(), "One welcome per visit.")
	_check(colours.size() == 4, "Each name has a different colour.")
	wing.follow(0.05, here + Vector3.RIGHT * 33, false)
	_check(not wing.visible and wing._dots.is_empty(), "No flight or trail across the rest of the island.")
	wing.follow(0.1, here, true)
	var still := wing.transform
	var pose := wing._wings[0].transform
	wing.follow(0.55, here, true)
	_check(wing.visible and wing.transform.is_equal_approx(still)
		and pose.is_equal_approx(wing._wings[0].transform) and not wing._dust.visible,
		"Reduced motion keeps a still, recognisable moth.")
	wing.apply(app.beacon_moth, adapter, "four_gates", _surface)
	_check(not wing.visible, "The moth stays on Landfall.")
	app.call("_on_packet", send, _marker("Unknown"))
	wing.apply(app.beacon_moth, adapter, MAP, _surface)
	wing.follow(0.05, here, false)
	_check(not wing.visible, "Unrecognised labels cannot become scenery.")
	var remove := PackedByteArray([0, 0])
	remove.encode_u16(0, app.BEACON_MOTH_MARKER)
	app.call("_on_packet", Protocol.ServerMessage.REMOVE_MAP_MARKER, remove)
	_check(app.beacon_moth.is_empty() and app.map_markers.has(560), "Clear only the moth on a reset.")
	app.call("_on_packet", send, _marker("Dot at home"))
	app.call("_on_connection_state_changed", "disconnected")
	_check(app.beacon_moth.is_empty(), "A new character starts without the previous one's choice.")
	wing.free()
	print("Beacon moth: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
