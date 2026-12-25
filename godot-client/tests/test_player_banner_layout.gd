extends SceneTree
## Login lays out the banner while the game view is still hidden. Once its
## rich text has the real width, the background must fit the settled content.
var main: Control
var checks := 0
var failures := 0

func _init() -> void: call_deferred("run")

func frames(count := 8) -> void:
	for index: int in count: await process_frame

func expect(value: bool, label: String) -> void:
	checks += 1
	if value: print("PASS: ", label)
	else:
		failures += 1
		push_error(label)

func expect_fitted(label: String) -> void:
	var banner: Control = main.actor_resource_overlay
	expect(banner.size.is_equal_approx(banner.get_combined_minimum_size()),
		label + ": background fits content (%s / %s)" % [banner.size, banner.get_combined_minimum_size()])

func run() -> void:
	create_timer(70).timeout.connect(func() -> void: quit(99))
	root.get_node("Network").block_for_hud_preview()
	root.size = Vector2i(1280, 720)
	main = load("res://src/app/main.tscn").instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = "res://test-artifacts/banner-login-%d.cfg" % Time.get_ticks_usec()
	root.add_child(main)
	await frames()
	main.set_process(false)
	var app: Node = root.get_node("AppState")
	app.stats = {"health":40, "max_health":40, "ether":124, "max_ether":124,
		"food":-30, "action_points":80, "max_action_points":80}
	# Match first login: data arrives before the hidden game view is shown.
	main._sync_stats()
	main._sync_local_name_colors({"name":"Rabbitman", "name_colour":0})
	main.login_panel.hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	main.actor_resource_overlay.show()
	await frames(15)
	expect_fitted("first login without another stats packet")
	expect(main.overhead_player_name.size.y < 30, "the normal player name fits on one line")
	var compact_height: float = main.actor_resource_overlay.get_combined_minimum_size().y
	main._sync_local_name_colors({"name":"Silverbranch", "guild_tag":"KEEPERS", "name_colour":0})
	await frames()
	expect_fitted("longer player name and guild tag")
	main._sync_local_name_colors({"name":"Rabbitman", "name_colour":0})
	await frames()
	expect_fitted("shorter player name without a stats update")
	expect(is_equal_approx(main.actor_resource_overlay.size.y, compact_height),
		"removing wrapped name content restores the compact height")
	main.game_view.hide()
	main._sync_stats()
	main.game_view.show()
	await frames()
	expect_fitted("returning to the game view")
	combat_layout(app)
	main.queue_free()
	await frames(2)
	print("PLAYER_BANNER_LAYOUT: ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)

func combat_layout(app: Node) -> void:
	var banner: Control = main.actor_resource_overlay
	var camera: Camera3D = main.gameplay_camera
	var combat: Control = main.extension_windows.combat_panel
	app.local_actor_id = 42
	var rider := Node3D.new()
	main.world_root.add_child(rider)
	main.actor_nodes[42] = rider
	camera.global_position = Vector3(0, 3, 6)
	camera.look_at(Vector3(0, 2, 0))
	combat.hide()
	main._update_actor_resource_overlay()
	var normal := banner.get_global_rect()
	expect(banner.is_visible_in_tree(), "local banner visible")
	combat.global_position = normal.get_center() - combat.size * .5
	combat.show()
	var pinned := combat.get_global_rect()
	expect(normal.intersects(pinned), "the close-zoom layout needs separation")
	expect(not banner.get_global_rect().grow(7).intersects(pinned), "player clears combat panel on first show")
	expect(combat.get_global_rect() == pinned, "combat panel keeps the player's position")
	combat.global_position = banner.get_global_rect().position
	expect(not banner.get_global_rect().grow(7).intersects(combat.get_global_rect()), "banner follows a dragged panel immediately")
	combat.hide()
	expect(banner.get_global_rect() == normal, "player returns above head when the panel closes")
	main.actor_nodes.erase(42)
	rider.free()

	var anchor := Vector2(703, 46)
	var size := Vector2(130, 128)
	var target := Rect2(472, 108, 138, 70)
	var hud := Rect2(606, 77, 324, 90)
	var lower := Vector2(4, 34)
	var upper := Vector2(1316, 746)
	var placement := preload("res://src/ui/overhead/player_banner_placement.gd")
	var pos := placement.place(anchor, size, lower, upper, target, hud)
	var placed := Rect2(pos, size).grow(7)
	expect(not placed.intersects(hud) and not placed.intersects(target),
		"sidesteps a pinned panel and the adjacent enemy together")
	expect(pos.y <= anchor.y and pos.x > anchor.x, "does not cover the mounted rider's face")
	expect(placement.place(pos, size, lower, upper, target, hud) == pos, "resolved position is stable")
	var tight := Vector2(100, 208)
	var squeezed := placement.place(anchor, size, lower, tight, Rect2(120, 83, 90, 35), Rect2(0, 30, 275, 94))
	expect(squeezed == squeezed.clamp(lower, tight) and squeezed.y >= 124,
		"narrow windows can use the space below a full-width panel")
