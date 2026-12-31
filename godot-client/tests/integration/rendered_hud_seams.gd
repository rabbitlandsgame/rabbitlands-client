extends SceneTree
## Run with a real renderer. Logical panel rectangles can touch even when
## Control pixel snapping leaves a hole or a double-painted strip on screen.
const Chrome := preload("res://src/ui/hud_panel_chrome.gd")
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3440, 1440), Vector2i(3840, 2160), Vector2i(1417, 925)]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var cases := 0
	for resolution: Vector2i in RESOLUTIONS:
		# Exercise every 5% step on the in-game UI scale slider.
		for percent in range(50, 151, 5):
			var ui_scale := percent / 100.0
			var factor := minf(resolution.x / 1280.0, resolution.y / 720.0) * ui_scale
			var view := SubViewport.new()
			view.size = resolution
			view.transparent_bg = true
			view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(view)
			view.canvas_transform = Transform2D.IDENTITY.scaled(Vector2.ONE * factor)
			var corner := Vector2(resolution) / factor - Vector2(84, 84)
			_layout(view, corner)
			await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			var joint := Vector2i((corner * factor).round())
			var bad := _bad_pixels(image, Rect2i(joint.x, joint.y - 5, resolution.x - joint.x, 10))
			bad += _bad_pixels(image, Rect2i(joint.x - 5, joint.y, 10, resolution.y - joint.y))
			if bad:
				printerr("%s at %s UI scale: %d uncovered or doubled pixels" % [resolution, ui_scale, bad])
				failures += 1
			cases += 1
			view.free()
	print("HUD seam renders: %d cases, %d failures" % [cases, failures])
	quit(1 if failures else 0)

func _layout(view: SubViewport, corner: Vector2) -> void:
	# Classic right rail, with a resized digital clock and scaled status letters.
	var rail := _panel(view, Vector2(corner.x, 0), Vector2(84, corner.y + 84))
	var clock := _panel(view, corner - Vector2(0, 36.520508), Vector2(84, 36.520508))
	var compass := _panel(view, corner, Vector2(168, 168), Vector2(0.5, 0.5))
	rail.background_exclusions.append(clock.get_parent().get_global_rect())
	rail.background_exclusions.append(compass.get_parent().get_global_rect())
	_panel(view, Vector2(0, corner.y), Vector2(corner.x, 40))
	var status_scale := Vector2(1.90535, 1.833333) * 0.8
	var status_size := Vector2(108, 30)
	_panel(view, corner + Vector2(0, 84) - status_size * status_scale, status_size, status_scale)

func _panel(view: SubViewport, pos: Vector2, dimensions: Vector2, scale := Vector2.ONE) -> Chrome:
	var panel := Control.new()
	view.add_child(panel)
	panel.position = pos
	panel.size = dimensions
	panel.scale = scale
	var chrome := Chrome.new()
	chrome.config = {"show_background": true, "background_color": Color(1, 1, 1, 0.5), "show_border": false}
	panel.add_child(chrome)
	return chrome

func _bad_pixels(image: Image, strip: Rect2i) -> int:
	var count := 0
	for y in range(strip.position.y, strip.end.y):
		for x in range(strip.position.x, strip.end.x):
			if absf(image.get_pixel(x, y).a - 0.5) > 0.01:
				count += 1
	return count
