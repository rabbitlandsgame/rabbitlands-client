extends SceneTree
## campaign_pressure_v1: the optional `pressure` counter/countdown in the
## campaign snapshot (packet 191), its decoder and the HUD row.
const Hud := preload("res://src/ui/campaign_hud.gd")
const Road := preload("res://tests/test_campaign_road.gd")
var checks := 0
var failures := 0
var now_msec := [100000]

func _init() -> void:
	run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if ok: print("PASS: ", message)
	else:
		failures += 1
		push_error(message)

static func base() -> Dictionary:
	return {"version":1, "active":true, "started":true, "run_id":"pressure-run", "map":"maps/landfall.elm",
		"title":"The Missing Measure", "hint":"Hold the line at the carts.", "kind":"",
		"targets":[{"id":"carts", "object_id":0, "label":"Guard the carts", "tile":[10, 12], "enabled":true, "completed":false}]}

static func with_pressure(pressure: Variant) -> Dictionary:
	var value := base()
	value.pressure = pressure
	return value

static func decode(value: Dictionary) -> Dictionary:
	return EloriaProtocol.decode_campaign(JSON.stringify(value).to_utf8_buffer())

const RAIDERS := {"label":"Raiders at the carts", "current":3, "target":0, "seconds":0, "clock":""}
const BEAVERS := {"label":"Beavers through", "current":1, "target":3, "seconds":40, "clock":"Hold the reading"}
const CYCLE := {"label":"Cycle", "current":2, "target":4, "seconds":10, "clock":"Next phase"}

func run() -> void:
	_decoder()
	await _hud()
	print("Campaign pressure: %d checks; %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _decoder() -> void:
	expect("campaign_pressure_v1" in EloriaProtocol.CLIENT_CAPABILITIES, "the client declares campaign_pressure_v1")
	# An older-shaped snapshot decodes exactly as before: nothing added or changed.
	var old := base()
	var decoded := decode(old)
	expect(decoded.get("type") == "campaign" and not (decoded.state as Dictionary).has("pressure"), "a snapshot without pressure still decodes")
	expect(JSON.stringify(decoded.state, "", true) == JSON.stringify(JSON.parse_string(JSON.stringify(old)), "", true),
		"an older-shaped snapshot decodes to exactly its parsed JSON")
	var road := Road.state()
	expect(JSON.stringify(decode(road).state, "", true) == JSON.stringify(JSON.parse_string(JSON.stringify(road)), "", true),
		"an older road snapshot decodes unchanged")
	road.pressure = BEAVERS.duplicate()
	expect(decode(road).get("type") == "campaign" and decode(road).state.pressure.label == "Beavers through",
		"pressure is accepted in a snapshot of another campaign kind")
	for example: Dictionary in [RAIDERS, BEAVERS, CYCLE]:
		var result := decode(with_pressure(example.duplicate()))
		var pressure: Dictionary = result.get("state", {}).get("pressure", {})
		expect(result.get("type") == "campaign" and pressure == example, "example decodes: " + str(example.label))
		var typed := true
		for field: String in ["current", "target", "seconds"]:
			typed = typed and typeof(pressure.get(field)) == TYPE_INT
		expect(typed, "decoded pressure integers are ints, not JSON floats: " + str(example.label))
	var valid_bounds: Array = [
		{"label":"x"}, {"label":"L".repeat(48)}, {"current":0}, {"current":999}, {"target":0}, {"target":999},
		{"seconds":0, "clock":""}, {"seconds":3600}, {"seconds":5, "clock":"C".repeat(32)}, {"seconds":5, "clock":""},
		{"current":999, "target":1}, {"current":5.0}]
	for change: Dictionary in valid_bounds:
		var pressure := BEAVERS.duplicate()
		pressure.merge(change, true)
		expect(decode(with_pressure(pressure)).get("type") == "campaign", "in-range pressure decodes: " + JSON.stringify(change))
	var invalid_changes: Array = [
		{"label":""}, {"label":"L".repeat(49)}, {"label":7}, {"label":null},
		{"current":-1}, {"current":1000}, {"current":1.5}, {"current":"3"}, {"current":true},
		{"target":-1}, {"target":1000}, {"target":2.5}, {"target":"3"},
		{"seconds":-1}, {"seconds":3601}, {"seconds":2.5}, {"seconds":"40"},
		{"clock":"C".repeat(33)}, {"clock":4}, {"clock":null}, {"seconds":0, "clock":"Hold the reading"}]
	for change: Dictionary in invalid_changes:
		var pressure := BEAVERS.duplicate()
		pressure.merge(change, true)
		var result := decode(with_pressure(pressure))
		expect(result.get("type") == "invalid" and result.get("error") == "campaign_pressure", "malformed pressure invalidates the snapshot: " + JSON.stringify(change))
	for field: String in ["label", "current", "target", "seconds", "clock"]:
		var pressure := BEAVERS.duplicate()
		pressure.erase(field)
		expect(decode(with_pressure(pressure)).get("type") == "invalid", "pressure without " + field + " is rejected")
	for shape: Variant in [[], "Raiders", 3, null, {}]:
		expect(decode(with_pressure(shape)).get("type") == "invalid", "a non-row pressure value is rejected: " + JSON.stringify(shape))
	var extra := BEAVERS.duplicate()
	extra.colour = "red"
	expect(decode(with_pressure(extra)).get("type") == "campaign", "unknown keys inside pressure are ignored")
	var app_state := root.get_node("AppState")
	app_state.call("_on_packet", 191, JSON.stringify(with_pressure(BEAVERS.duplicate())).to_utf8_buffer())
	expect((app_state.get("campaign") as Dictionary).get("pressure", {}).get("clock") == "Hold the reading",
		"the real packet reducer passes pressure through to campaign state")

func _cells(hud: Node) -> Array:
	return [hud._pressure_label.text, hud._pressure_count.text,
		hud._pressure_clock.text if hud._pressure_clock.visible else "", hud._pressure_time.text if hud._pressure_time.visible else ""]

func _hud() -> void:
	root.size = Vector2i(1280, 720)
	var hud := Hud.new()
	root.add_child(hud)
	hud.pressure_clock = func() -> int: return now_msec[0]
	var map := "landfall"
	hud.apply_state(base(), Vector2i(10, 12), map)
	await process_frame
	expect(hud.visible and not hud._pressure.visible, "no pressure row without the key")
	# Example 1: counter only.
	hud.apply_state(with_pressure(RAIDERS.duplicate()), Vector2i(10, 12), map)
	expect(hud._pressure.visible and hud.pressure_text() == "Raiders at the carts · 3", "counter alone reads \"Raiders at the carts · 3\"")
	expect(_cells(hud) == ["Raiders at the carts", "3", "", ""], "a counter without a clock is one line")
	expect(hud._pressure.get_index() == hud._hint.get_index() + 1, "the row sits directly under the hint")
	# Example 2: counter and countdown.
	hud.apply_state(with_pressure(BEAVERS.duplicate()), Vector2i(10, 12), map)
	expect(hud.pressure_text() == "Beavers through · 1 / 3\nHold the reading · 0:40", "counter and clock read as specified")
	expect(_cells(hud) == ["Beavers through", "1 / 3", "Hold the reading", "0:40"], "two lines: caption left, value right")
	expect(not hud._pressure_time.has_theme_color_override("font_color"), "40 seconds is not yet a warning")
	await process_frame
	var row_size: Vector2 = hud._pressure.size
	var row_min: Vector2 = hud._pressure.get_combined_minimum_size()
	var panel_size: Vector2 = hud._panel.size
	var times: Array = []
	for step: int in [1000, 500, 500, 9000, 19000, 999]:
		now_msec[0] += step
		hud._process(0.016)
		await process_frame
		times.append(hud._pressure_time.text)
		expect(hud._pressure.get_combined_minimum_size() == row_min and hud._pressure.size == row_size and hud._panel.size == panel_size,
			"ticking to " + hud._pressure_time.text + " does not resize or reflow the HUD")
	expect(times == ["0:39", "0:39", "0:38", "0:29", "0:10", "0:10"], "the countdown follows real elapsed time: " + str(times))
	expect(hud._pressure_time.get_theme_color("font_color") == Hud.PRESSURE_WARNING_COLOR, "the last 10 seconds use the HUD's warning colour")
	now_msec[0] += 60000
	hud._process(0.016)
	expect(hud._pressure_time.text == "0:00" and hud.pressure_remaining() == 0, "the countdown holds at 0:00")
	now_msec[0] += 60000
	hud._process(0.016)
	expect(hud._pressure_time.text == "0:00", "and stays there")
	# Same clock resent with a new count: keep counting, update the counter.
	hud.apply_state(base(), Vector2i(10, 12), map)
	hud.apply_state(with_pressure(BEAVERS.duplicate()), Vector2i(10, 12), map)
	expect(hud._pressure_time.text == "0:40", "a clock that returns after the row went away starts afresh")
	var resend := BEAVERS.duplicate(); resend.current = 2
	now_msec[0] += 3000
	hud.apply_state(with_pressure(resend), Vector2i(10, 12), map)
	expect(_cells(hud) == ["Beavers through", "2 / 3", "Hold the reading", "0:37"], "a resend with the same clock keeps counting down")
	# New seconds re-base the clock.
	var rebased := resend.duplicate(); rebased.seconds = 35
	hud.apply_state(with_pressure(rebased), Vector2i(10, 12), map)
	expect(hud._pressure_time.text == "0:35", "a new seconds value re-bases the countdown")
	now_msec[0] += 5000
	hud._process(0.016)
	expect(hud._pressure_time.text == "0:30", "and counts on from there")
	# A different caption (or label) with the same seconds also re-bases.
	var recaptioned := rebased.duplicate(); recaptioned.clock = "Hold the gate"
	hud.apply_state(with_pressure(recaptioned), Vector2i(10, 12), map)
	expect(_cells(hud) == ["Beavers through", "2 / 3", "Hold the gate", "0:35"], "a new clock caption re-bases")
	now_msec[0] += 2000
	var relabelled := recaptioned.duplicate(); relabelled.label = "Beavers held"
	hud.apply_state(with_pressure(relabelled), Vector2i(10, 12), map)
	expect(hud._pressure_time.text == "0:35", "a new label re-bases")
	# Example 3 and the warning tint at the start of a short clock.
	hud.apply_state(with_pressure(CYCLE.duplicate()), Vector2i(10, 12), map)
	expect(hud.pressure_text() == "Cycle · 2 / 4\nNext phase · 0:10", "cycle example reads as specified")
	expect(hud._pressure_time.get_theme_color("font_color") == Hud.PRESSURE_WARNING_COLOR, "a clock starting at 0:10 is tinted")
	expect(Hud.pressure_time_text(3600) == "60:00" and Hud.pressure_time_text(65) == "1:05", "m:ss formatting")
	# A longer clock clears the tint.
	var long := CYCLE.duplicate(); long.seconds = 3600
	hud.apply_state(with_pressure(long), Vector2i(10, 12), map)
	expect(hud._pressure_time.text == "60:00" and not hud._pressure_time.has_theme_color_override("font_color"), "a new long clock is untinted")
	# The key going away removes the row.
	hud.apply_state(base(), Vector2i(10, 12), map)
	expect(not hud._pressure.visible and hud.pressure_text() == "", "the row disappears when the key goes away")
	# Small windows used by the other HUD tests.
	for dims: Vector2i in [Vector2i(720, 480), Vector2i(640, 360)]:
		root.size = dims
		var longest := {"label":"L".repeat(48), "current":999, "target":999, "seconds":3600, "clock":"C".repeat(32)}
		hud.apply_state(with_pressure(longest), Vector2i(10, 12), map)
		hud._layout()
		await process_frame
		await process_frame
		var panel_width: float = hud._panel.size.x
		var row: Control = hud._pressure
		expect(row.visible and row.get_combined_minimum_size().x <= panel_width and row.size.y <= 2.0 * 26.0,
			"%dx%d: the longest row fits the panel in at most two lines (min %.0f, panel %.0f, height %.0f)" % [dims.x, dims.y,
			row.get_combined_minimum_size().x, panel_width, row.size.y])
		expect(hud._pressure_count.text == "999 / 999" and hud._pressure_time.text == "60:00", "%dx%d: values are never trimmed" % [dims.x, dims.y])
	# A completed rescue notice hides the row.
	var done := with_pressure(BEAVERS.duplicate())
	done.kind = "rescue"; done.completed = true; done.map = "maps/landfall.elm"
	hud.apply_state(done, Vector2i(10, 12), map)
	expect(not hud._pressure.visible, "the completion notice hides the row")
	# An embedded tracker card keeps the row even though it hides the hint.
	var embedded := Hud.new()
	root.add_child(embedded)
	embedded.embed()
	embedded.pressure_clock = func() -> int: return now_msec[0]
	embedded.apply_state(with_pressure(CYCLE.duplicate()), Vector2i(10, 12), map)
	expect(embedded._pressure.visible and not embedded._hint.visible, "the embedded quest card still shows the row")
	root.size = Vector2i(1280, 720)
