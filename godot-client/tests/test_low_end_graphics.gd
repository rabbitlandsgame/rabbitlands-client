extends SceneTree
## Production-path regression checks for device graphics preferences. Use an
## isolated user directory; renderer checks build arguments without restarting.

const Options := preload("res://src/world/graphics_options.gd")
const Vram := preload("res://src/world/vram_textures.gd")
const Launch := preload("res://src/updates/launch_options.gd")
const Budget := preload("res://src/world/live_effect_budget.gd")
const Settings := preload("res://src/ui/settings_window.gd")
const RendererPolicy := preload("res://src/runtime/renderer_policy.gd")
var failures := 0

## Counts presentation steps (Low actor tier, frame-driven remote motion).
class CountingActor extends ReplicatedActor3D:
	var steps := 0
	func advance_presentation(delta: float) -> void:
		steps += 1
		super.advance_presentation(delta)

func _init() -> void:
	_run.call_deferred()

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + label)
	else:
		print("PASS: " + label)

func _run() -> void:
	if "--texture-import-check" in OS.get_cmdline_user_args():
		_check_active_texture_import()
		print("texture tier import tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
		quit(0 if failures == 0 else 1)
		return
	var saved_config: Variant = FileAccess.get_file_as_bytes(Options.SETTINGS_PATH) \
		if FileAccess.file_exists(Options.SETTINGS_PATH) else null
	var saved_quality := OS.get_environment(LookProfile.QUALITY_VARIABLE)
	var saved_look := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	OS.unset_environment(LookProfile.QUALITY_VARIABLE)
	OS.unset_environment(LookProfile.ENABLE_VARIABLE)
	_check_images()
	_check_renderer()
	_check_budget()
	root.size = Vector2i(1280, 720)
	var main := load("res://src/app/main.tscn").instantiate() as Control
	root.add_child(main)
	await process_frame
	main.set_process(false)
	var layer: Weather3D = main.get("weather_layer")
	var window: Control = main.get("settings_window")
	_check_frame_clock(main)
	_check_renderer_settings(main, window)
	main.call("_on_client_setting_changed", "Graphics", "quality", LookProfile.Quality.HIGH)
	var rain: Array = [1, 100, 70, 20, 20, 10, 0]
	layer.set_state(rain, rain, 0.0, true, true)
	expect(layer.falling("rain") == 2200, "high quality starts full settled rain")
	main.call("_on_client_setting_changed", "Graphics", "quality", LookProfile.Quality.LOW)
	expect(layer.falling("rain") == 1100 and not layer.settling(),
		"quality change immediately halves settled rain without starting a transition")
	layer.set_state(rain, [2, 100, 80, 30, 20, 10, 0], 8.0)
	var from: PackedFloat32Array = layer.get("_from")
	main.call("_on_client_setting_changed", "Graphics", "particles", false)
	expect(layer.settling() and layer.get("_ease_seconds") == 8.0 and layer.get("_from") == from,
		"effects toggle preserves the existing weather transition")
	layer.place_fire(Vector3.ZERO, 0, Vector2i.ZERO)
	var fires: Dictionary = layer.get("_fires")
	var fire: GPUParticles3D = fires[Vector2i.ZERO]
	var fire_at := fire.global_position
	layer.follow(Vector3(12, 0, 0))
	expect(fire.global_position == fire_at, "camera-following weather does not move a tile's fire")
	layer.follow(Vector3.ZERO)
	expect(not fire.emitting and fire.layers == 0 and not fire.get_node("Glow").visible
		and fire.get_node("StillFlame").visible, "new fire with effects off has a still cue and no particles or light")
	main.call("_on_client_setting_changed", "Graphics", "particles", true)
	expect(fire.emitting and fire.layers == 1 and not fire.get_node("StillFlame").visible,
		"effects on restores the existing fire")
	for index: int in range(1, 8):
		layer.place_fire(Vector3(index, 0, 0), 0, Vector2i(index, 0))
	var lights := 0
	for value: GPUParticles3D in fires.values():
		if value.get_node("Glow").visible:
			lights += 1
	expect(lights == Weather3D.FIRE_LIGHTS_BY_QUALITY[0], "low quality limits real fire lights")
	main.call("_on_client_setting_changed", "Graphics", "renderer", "auto")
	main.call("_apply_performance_preset")
	var viewport: SubViewport = main.get("main_viewport")
	var method := RenderingServer.get_current_rendering_method()
	var compatibility := method == "gl_compatibility"
	expect(viewport.scaling_3d_scale == (1.0 if compatibility else 0.75)
		and viewport.size == (Vector2i(960, 540) if compatibility else root.size),
		"performance applies resolution scaling exactly once")
	expect(Options.world_view_size(Vector2i(1552, 1431), 0.75, "gl_compatibility") == Vector2i(1164, 1073)
		and Options.world_view_size(root.size, 0.5, "forward_plus") == root.size
		and Options.world_view_size(root.size, 0.5, "mobile") == root.size,
		"only Compatibility reduces the world target")
	var container: TextureRect = main.get("viewport_container")
	var probe := Vector2(0.2, 0.7)
	var hit: Vector2 = main.call("_local_viewport_position", container.size * probe)
	expect(hit.is_equal_approx(Vector2(viewport.size) * probe), "clicks track the scaled camera")
	var text_overlay: TextureRect = main.get("_world_text_overlay")
	text_overlay.show()
	text_overlay.call("_sync_camera")
	expect(text_overlay.get("text_viewport").size == root.size
		and text_overlay.get("text_viewport").scaling_3d_scale == 1.0, "text pass stays at native resolution")
	var label: Rect2 = main.call("_world_overhead_rect", hit, "Ressa", "Storage Keeper", 0)
	var native_label: Rect2 = main.call("overhead_block_rect", Vector2(root.size) * probe, "Ressa", "Storage Keeper", 0)
	var display_scale := Vector2(root.size) / Vector2(viewport.size)
	expect((label.position * display_scale).is_equal_approx(native_label.position)
		and (label.size * display_scale).is_equal_approx(native_label.size),
		"projected label bounds match the native text pass")
	var crowd: RefCounted = main.get("crowd")
	expect(crowd.get("body_cap") == 60 and crowd.get("full_rate_bodies") == 8
		and crowd.get("half_rate_bodies") == 8 and crowd.get("cloth_bodies") == 0,
		"performance lowers crowd, animation and cloth work")
	expect(Engine.max_fps == (60 if compatibility else 30) and main.get("_effects_enabled")
		and not main.get("_shadows_enabled") and not Options.decorative_grass,
		"performance caps frames and decoration while keeping combat cues")
	var stored := ConfigFile.new()
	stored.load(Options.SETTINGS_PATH)
	expect(main.get("_vsync_preference") == "off"
		and stored.get_value("graphics", "vsync_mode", "") == "off",
		"performance preset applies and saves vertical sync Off")
	# The preset's crowd setting follows the quality (Low actor tier): it saves
	# the switch, and the count Low gives, rather than a fixed 60.
	expect(stored.get_value("graphics", "map_texture_quality") == "half"
		and stored.get_value("graphics", "render_scale") == 0.75
		and stored.get_value("graphics", "crowd_bodies_auto") == true
		and stored.get_value("graphics", "crowd_bodies") == 60, "preset persists device preferences")
	var performance_renderer := Launch.performance_renderer("auto")
	expect(main.get("_renderer_preference") == performance_renderer
		and stored.get_value("graphics", "renderer") == performance_renderer,
		"preset applies and saves the platform's performance renderer")
	var launched := Launch.game_arguments([], [], "/Game Folder", false)
	expect(OS.get_name() != "Linux" or ("gl_compatibility" in launched and "opengl3" in launched
		and launched.find("--rendering-method") < launched.find("--")),
		"reopening after Linux Performance actually launches OpenGL")
	main.call("_on_client_setting_changed", "Graphics", "renderer", "forward_plus")
	main.call("_apply_performance_preset")
	expect(main.get("_renderer_preference") == "forward_plus", "preset retains explicit Forward+ in the UI")
	expect(Options.active_texture_skip() == 0, "texture preference waits for a restart")
	main.call("_on_client_setting_changed", "Graphics", "render_scale", 1.0)
	expect(viewport.size == root.size and viewport.scaling_3d_scale == 1.0,
		"full resolution restores the complete world target")
	main.call("_on_client_setting_changed", "Graphics", "render_scale", 0.5)
	main.call("_on_window_size_changed")
	expect(viewport.scaling_3d_scale == (1.0 if compatibility else 0.5)
		and viewport.size == (Vector2i(640, 360) if compatibility else root.size),
		"resizing preserves a custom render scale")
	main.call("_load_hud_settings")
	expect(viewport.size == Options.world_view_size(root.size, 0.5, method) and crowd.get("body_cap") == 60,
		"reload restores render scale and crowd limits")
	window.call("open_tab", "Graphics")
	main.get_node("GameView").show()
	main.get_node("LoginPanel").hide()
	for _frame: int in 8:
		await process_frame
	expect(window.get("panel").size.y <= 720, "graphics controls fit a 720p screen")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var capture := OS.get_environment("RABBITLANDS_GRAPHICS_CAPTURE")
		if not capture.is_empty():
			expect(root.get_texture().get_image().save_png(capture) == OK, "graphics UI capture saved")
	expect(ReplicatedActor3D.frame_driven(), "the Performance preset (Low) steps remote motion per frame")
	main.queue_free()
	await process_frame
	expect(not ReplicatedActor3D.frame_driven(),
		"Main leaving the tree turns the frame clock off (nothing else steps it)")
	Engine.max_fps = 0
	if saved_config != null:
		var file := FileAccess.open(Options.SETTINGS_PATH, FileAccess.WRITE)
		file.store_buffer(saved_config)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Options.SETTINGS_PATH))
	OS.set_environment(LookProfile.QUALITY_VARIABLE, saved_quality)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, saved_look)
	print("low end graphics tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(0 if failures == 0 else 1)

## Low actor tier (LAT-L7): Low moves awake remote actors to the frame clock,
## Main's _process steps each once per frame, and High puts them back on
## physics. The login view is up here, so _process does what it did on the
## first frame.
func _check_frame_clock(main: Control) -> void:
	main.call("_on_client_setting_changed", "Graphics", "quality", LookProfile.Quality.LOW)
	expect(ReplicatedActor3D.frame_driven(), "Low steps remote motion once per drawn frame")
	var actor := CountingActor.new()
	root.add_child(actor)
	actor.apply_render_quality(LookProfile.Quality.LOW, false)
	actor.apply_server_state({"x": 0, "y": 0, "rotation": 0, "command": 7},
		CoordinateAdapter.new({"metresPerTile": 1.0}), true)
	expect(actor.presents_on_frame_clock() and not actor.is_physics_processing(),
		"a woken remote actor presents on the frame clock at Low")
	main.call("_process", 1.0 / 30.0)
	expect(actor.steps == 1, "Main's _process steps a frame-clock actor once per frame")
	actor.apply_server_state({"x": 1, "y": 0, "rotation": 0, "command": 22},
		CoordinateAdapter.new({"metresPerTile": 1.0}))
	main.call("_on_client_setting_changed", "Graphics", "quality", LookProfile.Quality.HIGH)
	expect(not ReplicatedActor3D.frame_driven() and actor.is_physics_processing()
		and not actor.presents_on_frame_clock() and ReplicatedActor3D.frame_driven_count() == 0,
		"High puts awake remote actors back on physics")
	actor.free()

## The renderer choice in the running game (MOB-C5): the menu offers what the
## launch code can start and names the running renderer; the restart notice
## follows the renderer a change starts (once main.gd's
## _refresh_graphics_restart_notice asks the settings window, the B5 hook) and
## the preference before that; a Mobile choice is saved and launched once
## LaunchOptions can start Mobile (MOB-C3u).
func _check_renderer_settings(main: Control, window: Control) -> void:
	var option := (window.get("panel") as Control).find_child("renderer", true, false) as OptionButton
	expect(option != null, "Graphics offers the renderer choice")
	if option == null:
		return
	var offered := []
	for index: int in option.item_count:
		offered.append(option.get_item_metadata(index))
	expect(offered == Array(Settings.renderer_choices(RendererPolicy.supported_renderers())),
		"the renderer menu offers Automatic and what the launch code can start: " + str(offered))
	expect(option.get_item_text(0) == "Automatic (%s)" % Settings.renderer_name(
			RendererPolicy.automatic_renderer(RendererPolicy.launch_values())),
		"the Automatic item names what Automatic starts: " + option.get_item_text(0))
	expect(option.tooltip_text.begins_with(Settings.running_renderer_text(
			RenderingServer.get_current_rendering_method(), RenderingServer.get_current_rendering_driver_name(),
			RenderingServer.get_video_adapter_name())), "the renderer tooltip names the running renderer")
	var notice: Label = window.get("graphics_restart_notice")
	var texture: Variant = main.get("_map_texture_quality")
	main.call("_on_client_setting_changed", "Graphics", "map_texture_quality",
		Options.TEXTURE_QUALITIES[Options.active_texture_skip()])
	var startup := str(main.get("_startup_renderer_preference"))
	var hooked := FileAccess.get_file_as_string("res://src/app/main.gd").contains("renderer_restart_needed")
	for choice: String in ["auto", "forward_plus", "gl_compatibility", "auto"]:
		main.call("_on_client_setting_changed", "Graphics", "renderer", choice)
		var wanted := Settings.renderer_restart_needed(choice, startup) if hooked else choice != startup
		expect(notice.visible == wanted, "restart notice for %s (launched with %s): %s" % [choice, startup, wanted])
	if hooked:
		main.call("_on_client_setting_changed", "Graphics", "renderer", "forward_plus")
		expect(startup != "auto" or RenderingServer.get_current_rendering_method() != "forward_plus"
			or not notice.visible, "Automatic to Forward+ while Forward+ runs needs no restart")
	else:
		print("SKIP: the restart notice compares renderers once the B5 hook calls Settings.renderer_restart_needed")
	if "mobile" in Launch.RENDERERS:
		main.call("_on_client_setting_changed", "Graphics", "renderer", "mobile")
		main.call("_save_hud_settings")
		var stored := ConfigFile.new()
		stored.load(Options.SETTINGS_PATH)
		expect(main.get("_renderer_preference") == "mobile" and stored.get_value("graphics", "renderer") == "mobile",
			"choosing Mobile saves renderer=mobile")
		var launched := Launch.game_arguments([], [], "/Game Folder", false)
		var method := launched.find("--rendering-method")
		expect(method >= 0 and launched[method + 1] == "mobile" and method < launched.find("--"),
			"the updater starts a saved Mobile choice with --rendering-method mobile")
		expect(not hooked or notice.visible == (RenderingServer.get_current_rendering_method() != "mobile"),
			"choosing Mobile asks for a restart unless Mobile runs")
		main.call("_on_client_setting_changed", "Graphics", "renderer", "auto")
		main.call("_save_hud_settings")
	else:
		print("SKIP: choosing Mobile, once LaunchOptions can start it (MOB-C3u)")
	main.call("_on_client_setting_changed", "Graphics", "renderer", "auto")
	main.call("_on_client_setting_changed", "Graphics", "map_texture_quality", texture)

func _check_images() -> void:
	var source := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	source.fill(Color(0.2, 0.4, 0.6, 1.0))
	source.generate_mipmaps()
	for skip: int in [1, 2]:
		var reduced := Options.reduced_image(source, skip)
		expect(reduced.get_width() == 64 >> skip and reduced.get_height() == 64 >> skip
			and reduced.get_data().size() < source.get_data().size() / 3,
			"decoded texture tier %d reduces resident bytes" % skip)
	expect(source.get_width() == 64, "reducing an image leaves the shared source intact")
	expect(Options.mip_skip(60, 64, 6, 2, true) == 0,
		"reduced compressed bases always retain valid block alignment")
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://tests/fixtures/vram/shared-assets/vram/index.json"))
	for entry: Dictionary in (index.get("images", {}) as Dictionary).values():
		var descriptor := entry.duplicate()
		descriptor["path"] = "res://tests/fixtures/vram/shared-assets/vram/" + str(entry.file)
		var decoded := Vram.decode_sidecar(descriptor)
		var image: Image = decoded.image
		if image == null:
			expect(false, "compressed fixture decodes: " + str(decoded.reason))
			continue
		var reduced := Options.reduced_image(image, 1)
		expect(reduced.is_compressed() and reduced.get_format() == image.get_format()
			and reduced.get_width() == image.get_width() / 2
			and reduced.get_data().size() == image.get_data().size() - image.get_mipmap_offset(1),
			"reduced sidecar keeps its GPU compression and remaining mip chain")
	var manifest := {"externalResources": {"a.png": "x"}}
	var original_skip := Options.active_texture_skip()
	var token := Vram.cache_token(manifest, "res://tests/fixtures/vram")
	Options._texture_skip = 1
	expect(token != Vram.cache_token(manifest, "res://tests/fixtures/vram"),
		"scene cache separates full and reduced textures")
	Options._texture_skip = original_skip

func _check_renderer() -> void:
	expect(Launch.performance_renderer("auto", "Linux") == "gl_compatibility",
		"Linux Performance selects OpenGL instead of Automatic Forward+")
	for platform: String in ["Linux", "Windows", "macOS"]:
		for renderer: String in ["forward_plus", "gl_compatibility"]:
			expect(Launch.performance_renderer(renderer, platform) == renderer,
				"Performance preserves the player's explicit renderer on " + platform)
	for platform: String in ["Windows", "macOS"]:
		expect(Launch.performance_renderer("auto", platform) == "auto",
			"Performance preserves Automatic on " + platform)
	if "mobile" in Launch.RENDERERS:
		for platform: String in ["Linux", "Windows", "macOS"]:
			expect(Launch.performance_renderer("mobile", platform) == "mobile",
				"Performance preserves an explicit Mobile on " + platform)
	else:
		print("SKIP: Performance and an explicit Mobile, once LaunchOptions can start Mobile (MOB-C3u)")
	var config := ConfigFile.new()
	config.load(Options.SETTINGS_PATH)
	var had_renderer := config.has_section_key("graphics", "renderer")
	var previous: Variant = config.get_value("graphics", "renderer", "auto")
	config.set_value("graphics", "renderer", "gl_compatibility")
	config.save(Options.SETTINGS_PATH)
	var launched := Launch.game_arguments([], ["--port=2001"], "C:/Game Folder", false)
	expect(launched.find("--rendering-method") < launched.find("--") and "opengl3" in launched,
		"updater selects the saved renderer before starting the child game")
	config.set_value("graphics", "renderer", "forward_plus")
	config.save(Options.SETTINGS_PATH)
	var compatibility := Launch.game_arguments(["--client-compatibility"], [], "C:/Game Folder", false)
	expect("gl_compatibility" in compatibility and not "forward_plus" in compatibility,
		"compatibility launcher overrides a saved Forward+ preference")
	if had_renderer:
		config.set_value("graphics", "renderer", previous)
	else:
		config.erase_section_key("graphics", "renderer")
	config.save(Options.SETTINGS_PATH)
	var args := Launch.restart_arguments("gl_compatibility", ["--path", "C:/Game Folder"],
		["--server=localhost"])
	expect(args.find("--rendering-method") < args.find("--") and "opengl3" in args
		and "--server=localhost" in args, "renderer restart preserves engine/game argument separation")
	expect(not Launch.needs_renderer_restart("forward_plus", "gl_compatibility",
		["--rendering-method", "gl_compatibility"], [], false), "explicit compatibility launch wins over saved renderer")
	expect(not Launch.needs_renderer_restart("forward_plus", "gl_compatibility", [],
		[Launch.RENDERER_RESTART], false), "engine fallback cannot cause a restart loop")
	expect(Launch.needs_renderer_restart("gl_compatibility", "forward_plus", [], [], false),
		"direct launches honor a saved renderer")

func _check_budget() -> void:
	var budget := Budget.new()
	budget.quality = 0
	expect(budget.limit(&"spell") == 12 and budget.limit(&"number") == 6,
		"low quality draws a quarter of other fights' visual limits")
	for index: int in 24:
		budget._live[&"spell"] = index + 1
	expect(not budget.admit(&"spell", false) and budget.admit(&"spell", true),
		"player and target effects remain admitted over the low quality limit")

func _check_active_texture_import() -> void:
	OS.set_environment(Vram.ENVIRONMENT, "force")
	Vram.reconfigure()
	Vram.ensure_registered()
	var directory := "res://tests/fixtures/vram"
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(directory + "/world.json"))
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.set_additional_data(Vram.PLAN_KEY, Vram.plan_for(manifest))
	expect(document.append_from_file(directory + "/world.glb", state) == OK,
		"production image extension imports the map fixture")
	var skip := Options.active_texture_skip()
	expect(skip > 0, "a reduced texture tier was loaded at startup")
	var images := state.get_images()
	for index: int in 4:
		expect(images[index].get_width() == (64 >> skip)
			and images[index] is ImageTexture
			and Vram.IMAGE_FORMATS.values().has((images[index] as ImageTexture).get_format()),
			"map sidecar %d uploads at the chosen tier and stays compressed" % index)
	var extension := preload("res://src/world/external_texture_pool.gd")
	extension.share(state, manifest.externalResources)
	var second := GLTFState.new()
	second.set_additional_data(Vram.PLAN_KEY, Vram.plan_for(manifest))
	expect(document.append_from_file(directory + "/world.glb", second) == OK,
		"a neighboring map imports with reduced textures already pooled")
	extension.share(second, manifest.externalResources)
	expect(is_same(state.get_images()[0], second.get_images()[0]),
		"neighboring maps share one reduced GPU allocation")
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(directory + "/shared-assets/vram/index.json"))
	for sha: String in (index.images as Dictionary):
		var entry: Dictionary = Vram.sidecar_entry(sha, directory + "/shared-assets")
		var decoded := Vram.decode_sidecar(entry)
		var reduced := Options.reduced_image(decoded.image)
		var bytes := Vram.resident_bytes(sha, 999999, PackedStringArray([directory + "/shared-assets"]))
		expect(bytes == reduced.get_data().size(), "streaming budget matches the reduced compressed allocation")
		print("texture tier ", skip, " ", entry.format, " bytes ", entry.gpuBytes, " -> ", bytes)
