extends SceneTree
## Rendered evidence for the weather and the fires the server places.
##
## Before and after, as the brief requires for particles and weather: the same
## map with a clear sky and nothing burning, then rain, then a storm with its
## lightning flash, then the fires the server placed on it.
##
## Run under a real display:
##   godot --rendering-method gl_compatibility --path . \
##     --script tests/integration/rendered_weather.gd

const SCREEN_SIZE := Vector2i(1280, 720)

var _artifact_directory := ""
var _failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	# This fixture enters a single map. Skip the asynchronous first-run
	# cache preparation before driving Main with the simulated packets.
	OS.set_environment("ELORIA_NO_MAP_CACHE", "1")
	_artifact_directory = OS.get_environment("ELORIA_ARTIFACT_DIR")
	if _artifact_directory.is_empty():
		_artifact_directory = ProjectSettings.globalize_path(
			"res://test-artifacts/weather")
	_expect(DirAccess.make_dir_recursive_absolute(_artifact_directory) == OK,
		"artifact directory is writable")
	root.size = SCREEN_SIZE
	var main: Control = (load("res://src/app/main.tscn") as PackedScene
		).instantiate() as Control
	root.add_child(main)
	await process_frame
	(main.get_node("LoginBackground") as TextureRect).hide()
	(main.get_node("LoginPanel") as Control).hide()
	(main.get_node("GameView") as Control).show()

	var app_state: Node = root.get_node("AppState")
	app_state.set("authenticated", true)
	app_state.set("local_actor_id", 99)
	app_state.set("current_map", "four_gates")
	app_state.set("actors", {99: {
		"actor_id": 99, "x": 309, "y": 162, "rotation": 0, "actor_type": 1,
		"kind": 1, "name": "Ari", "health": 72, "max_health": 100,
		"alive": true, "sitting": false}})
	main.call("_load_server_map")
	app_state.call("mark_all_actors_changed")
	main.call("_sync_world")
	# A fixed number of frames can capture only the arrival curtain on a
	# cold load. Wait for the actual player and map to be on screen.
	var curtain: Object = main.get("arrival_curtain")
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline and (not (main.get("actor_nodes") as Dictionary).has(99)
			or curtain.call("is_showing")):
		main.call("_sync_world", app_state.call("take_changed_actors"))
		await process_frame
	if not _expect((main.get("actor_nodes") as Dictionary).has(99) and not curtain.call("is_showing"),
			"Four Gates and the player are visible"):
		await _finish(main)
		return

	var layer: Weather3D = main.get("weather_layer") as Weather3D
	_expect(layer != null, "the world carries a weather layer")
	if layer == null:
		await _finish(main)
		return

	var rig := main.get("camera_rig") as IsometricCameraController
	rig.pitch_degrees = -37.0
	rig.distance = 11.5
	rig.follow_offset = Vector3(0, -0.35, 2.2)
	await _capture("weather-before.png")
	_expect(not layer.is_raining(),
		"nothing falls before the server says anything")

	app_state.call("_on_packet", 100, PackedByteArray([1, 35]))
	layer._process(Weather3D.LEGACY_EASE_SECONDS)
	for _settle: int in range(16):
		await process_frame
	await _capture("weather-rain.png")
	var shower: int = layer.rain_particles()

	app_state.call("_on_packet", 100, PackedByteArray([2, 95]))
	layer._process(Weather3D.LEGACY_EASE_SECONDS)
	for _settle: int in range(16):
		await process_frame
	await _capture("weather-storm.png")
	# The flash is captured separately, because it lights the whole scene and
	# would otherwise be the only thing the storm frame showed.
	app_state.call("_on_packet", 17, PackedByteArray([5]))
	await process_frame
	await _capture("weather-thunder.png")
	_expect(layer.rain_particles() > shower,
		"the storm draws more rain than the shower: %d then %d"
			% [shower, layer.rain_particles()])

	app_state.call("_on_packet", 100, PackedByteArray([0, 0]))
	layer._process(Weather3D.LEGACY_EASE_SECONDS)
	for _settle: int in range(10):
		await process_frame
	# The three fire kinds the server can place, side by side.
	# Stage the fires on the open road in front of the arrival platform.
	var middle := PackedByteArray()
	for kind in 3:
		var payload := PackedByteArray([0, 0, 0, 0, kind])
		payload.encode_u16(0, 307 + kind * 2)
		payload.encode_u16(2, 158)
		if kind == 1:
			middle = payload.slice(0, 4)
		app_state.call("_on_packet", 61, payload)
	for _settle: int in range(20):
		await process_frame
	var camera := (main.get("main_viewport") as SubViewport).get_camera_3d()
	for tile in layer.fire_tiles():
		var fire := layer._fires[tile] as GPUParticles3D
		_expect(camera.is_position_in_frustum(fire.global_position + Vector3.UP * 0.5),
			"the fire at %s is framed" % tile)
	await _capture("weather-fires.png")
	_expect(layer.fire_count() == 3, "all three fires are burning: %d"
		% layer.fire_count())

	app_state.call("_on_packet", 62, middle)
	for _settle: int in range(8):
		await process_frame
	_expect(layer.fire_count() == 2,
		"and one the server puts out goes out: %d" % layer.fire_count())

	await _finish(main)

func _finish(main: Node) -> void:
	# Main would otherwise schedule another neighbouring region while the
	# in-map chunk streams are draining.
	main.set_process(false)
	main.get("arrival_curtain").cancel()
	var exterior := main.get("exterior_stream") as ExteriorRegionStream
	exterior.clear()
	var deadline := Time.get_ticks_msec() + 30000
	while not exterior.is_idle() and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(exterior.is_idle(), "the neighbouring region imports finish")
	_expect(await ContinentChunkStream.drain_workers(self), "the map import workers finish")
	print("rendered weather: ",
		"PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	main.queue_free()
	await process_frame
	quit(_failures)

func _capture(file_name: String) -> void:
	for _settle: int in range(4):
		await process_frame
	RenderingServer.force_draw(false)
	var image_value: Variant = root.get_texture().get_image()
	if not image_value is Image:
		_expect(false, "%s: a rendered frame is available" % file_name)
		return
	var image: Image = image_value as Image
	_expect(not image.is_empty() and image.get_size() == SCREEN_SIZE,
		"%s: the frame has reference dimensions" % file_name)
	var sampled: Dictionary = {}
	for y: int in range(0, image.get_height(), 16):
		for x: int in range(0, image.get_width(), 16):
			sampled[image.get_pixel(x, y).to_html()] = true
	_expect(sampled.size() >= 24,
		"%s: the frame carries visual detail (%d colours)"
			% [file_name, sampled.size()])
	_expect(image.save_png(_artifact_directory.path_join(file_name)) == OK,
		"%s: written" % file_name)

func _expect(value: bool, label: String) -> bool:
	if not value:
		_failures += 1
		push_error("FAIL: " + label)
	return value
