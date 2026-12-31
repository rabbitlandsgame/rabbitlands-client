extends SceneTree
const Presets := preload("res://src/ui/hud_presets.gd")
var failures := 0
var checks := 0
func _init() -> void: call_deferred("run")
func run() -> void:
	create_timer(120).timeout.connect(func() -> void: quit(99))
	root.get_node("Network").block_for_hud_preview()
	root.size = Vector2i(1440, 900)
	var main: Control = load("res://src/app/main.tscn").instantiate()
	main.get_node("GameView/ChatWindow").preferences_path = "res://test-artifacts/hud-launch/alignment.cfg"
	root.add_child(main)
	for index: int in 8: await process_frame
	main.get_node("LoginPanel").hide()
	main.get_node("LoginBackground").hide()
	main.game_view.show()
	var w: Control = main.hud_workspace
	for viewport: Vector2i in [Vector2i(1440,900), Vector2i(1920,1080), Vector2i(1275,1426), Vector2i(2560,1080), Vector2i(800,600), Vector2i(1440,900)]:
		root.size = viewport
		for id: String in Presets.BUILT_INS:
			w.choose_preset(id,true)
			for index: int in 8: await process_frame
			if id == "heritage":
				var stats: Control = w._root("skills")
				var skills: Rect2 = w._visual_rect("skills")
				var research: Rect2 = w._visual_rect("research")
				var slots_bottom: float = maxf(w._visual_rect("items").end.y, w._visual_rect("spells").end.y)
				check(absf(stats.scale.x - stats.scale.y) < 0.001,
					"Classic skill text keeps equal axis scales at %s" % viewport)
				check(absf(skills.position.y - slots_bottom) < 1.1 and skills.end.y <= research.position.y + 1.1,
					"Classic skills fit between quick slots and research at %s" % viewport)
				check(absf(skills.size.x - research.size.x) < 1.1,
					"Classic skills retain the full rail width at %s" % viewport)
				print("Classic rail at %s: skills=%s scale=%s research=%s rail=%s" % [viewport, skills, stats.scale, research, w._visual_rect("rail_panel")])
				if main.game_view.size.y > 1000:
					# The panel fills the gap. Its rows must stay at a readable size.
					var last_row := skills.position.y
					for row: Control in main.skill_rows.get_children():
						if row.is_visible_in_tree():
							last_row = maxf(last_row, row.get_global_rect().end.y)
					check(last_row > skills.position.y and research.position.y - last_row > 20 and w._visual_rect("rail_panel").encloses(Rect2(skills.position, Vector2(skills.size.x, research.position.y - skills.position.y))),
						"Classic empty HUD rail absorbs extra height at %s" % viewport)
			for key: String in Presets.PARTS:
				var config: Dictionary = w.model.working.parts[key]
				if config.enabled and config.dock_target!="none" and w._root(key).is_visible_in_tree():
					if config.dock_side in ["top","bottom"] and config.dock_align in ["center","stretch"] and absf(config.dock_offset.x)<0.01:
						var actual: float = w._visual_rect(key).get_center().x
						if key=="medallion": actual=w.parts.medallion.position.x+w.parts.medallion.center_point().x*w.parts.medallion.scale.x
						check(absf(actual-w._visual_rect(config.dock_target).get_center().x)<1.1,
							"%s %s centered on dock target at %s"%[id,key,viewport])
				if not config.enabled or key == "nameplate" or config.dock_target != "none": continue
				if config.anchor not in ["top_center","bottom_center"] or absf(config.offset.x) > 0.01: continue
				check(absf(w._visual_rect(key).get_center().x-main.game_view.size.x/2)<1.1,
					"%s %s center at %s" % [id,key,viewport])
			if id == "adventure":
				var center: Vector2 = w.parts.medallion.position+w.parts.medallion.center_point()*w.parts.medallion.scale
				check(absf(center.x-main.game_view.size.x/2)<1.1,"Adventure circle center at %s"%viewport)
				check(w.model.working.parts.spells.dock_target=="medallion" and w.model.working.parts.items.dock_target=="medallion",
					"Adventure quick bars remain attached at %s"%viewport)
	await _busy_presets(main)
	main.queue_free()
	for index: int in 3: await process_frame
	print("HUD ALIGNMENT: %d checks, %d failures"%[checks,failures])
	quit(0 if failures==0 else 1)

func _busy_presets(main: Control) -> void:
	var app := root.get_node("AppState")
	var workspace: Control = main.hud_workspace
	preload("res://prototypes/hud_preview_state.gd").populate(main, app)
	app.selected_actor_id = app.local_actor_id
	var pet := {"id":92, "species":"river_otter", "name":"Otter", "nickname":"Pip",
		"ability":"Splash", "order":"assist", "guard":"you", "here":true, "rank":0,
		"hp":10, "maximum":22, "life":200, "ready":0, "decay":1.47}
	app.companions = {"active":[pet, pet.merged({"id":93, "nickname":"Dot"}, true)], "received_msec":Time.get_ticks_msec()}
	main.companion_bar._refresh()
	root.size = Vector2i(1280, 720)
	for factor: float in [1.0, 1.25, 1.5]:
		root.content_scale_factor = factor
		for id: String in Presets.BUILT_INS:
			workspace.choose_preset(id, true)
			for frame in 8: await process_frame
			var label := "%s at %s" % [id, factor]
			check(main.companion_bar.is_visible_in_tree() and workspace._root("objectives").is_visible_in_tree(),
				label + " shows companion orders and the tracked quest")
			var rects := {"orders": main.companion_bar.get_rect()}
			var collisions: Array[String] = []
			for key: String in Presets.PARTS:
				if key in ["rail_panel", "nameplate"] or not workspace._root(key).is_visible_in_tree(): continue
				var rect: Rect2 = workspace._visual_rect(key)
				for other: String in rects:
					# The orb intentionally overlaps the bars connected to its sockets.
					if key == "medallion" and other in ["resources", "items", "spells"]: continue
					if rect.grow(-1).intersects(rects[other]): collisions.append(other + "/" + key)
				rects[key] = rect
			check(collisions.is_empty(), label + " clear of overlaps " + str(collisions))

func check(value: bool,label: String) -> void:
	checks+=1
	if value: print("PASS: ",label)
	else:
		failures+=1
		push_error(label)
