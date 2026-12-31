extends SceneTree

const AssistantScript := preload("res://src/ui/invasion_assistant.gd")

var failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var assistant = AssistantScript.new()
	var monitor_preferences := "res://test-artifacts/invasion-monitor-%d.cfg" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://test-artifacts"))
	assistant.monitor_preferences_path = monitor_preferences
	root.add_child(assistant)
	assistant._preferred_scale = 1.0
	assistant._fit_to_viewport()
	_expect(assistant.size == Vector2i(1152, 648), "builder opens at a readable frame size")
	var commands: Array[String] = []
	assistant.command_requested.connect(func(command: String) -> void: commands.append(command))
	var registry_file := FileAccess.open("res://data/maps/registry.json", FileAccess.READ)
	if registry_file != null:
		var registry_json: Dictionary = JSON.parse_string(registry_file.get_as_text()) as Dictionary
		assistant.configure_registry(registry_json.get("maps", {}) as Dictionary)
	assistant.apply_update({
		"kind": "index", "selected_map": "ember",
		"totals": {"players": 1, "invasions": 2, "active_groups": 1},
		"maps": [{"id": "ember", "name": "Emberhaven",
			"file": "maps/ember.elm", "players": 1, "invasions": 2,
			"active_groups": 1}]})
	_expect(assistant.map_list.item_count == 1, "map index populates")
	assistant.apply_update({
		"kind": "map",
		"map": {"id": "ember", "name": "Emberhaven", "file": "maps/ember.elm",
			"width": 256, "height": 192},
		"locations": [{"name": "Ashfall Ridge", "kind": "invasion_spawn",
			"x": 80, "y": 90}],
		"players": [{"name": "Master", "x": 30, "y": 40, "combat_level": 45}],
		"creatures": [{"name": "Ash Wyrm", "x": 75, "y": 88,
			"health": 150, "max_health": 180, "tier": "Formidable", "boss": true}]})
	_expect(assistant.map_canvas.state.players.size() == 1, "player marker populates")
	_expect(assistant.map_canvas.state.creatures[0].boss, "boss marker populates")
	var live_threat := {"name": "Mighty Cinder Maw", "x": 75, "y": 88, "boss": true,
		"health": 300, "max_health": 360, "native_level": 10, "combat_level": 120,
		"attack": 80, "defense": 40, "damage_min": 12, "damage_max": 24,
		"strength_bonus": 100, "level_scale": 1.0, "tier": "Elite", "rating": 190}
	assistant.map_state["creatures"] = [live_threat]
	assistant._rebuild_roster()
	_expect(assistant.map_roster.text.contains("Mighty Cinder Maw")
		and assistant.map_roster.text.contains("Live Elite · rating 190 · combat level 120")
		and assistant.map_roster.text.contains("Native level 10 · Attack / Defense 80 / 40"),
		"live encounter inspection exposes the named boss and rolled strength separately from native level")
	_expect(assistant.map_roster.text.contains("not recommended player levels"),
		"the broad strength estimate is not presented as a recommended player level")
	_expect(not assistant.teleport_button.disabled, "teleport enables for a loaded map")
	var long_named: Dictionary = assistant.map_state.duplicate(true)
	long_named["locations"] = [{"name": ("The Drowned Arcades: The Campanile Stair "
		+ "(mid, 0: heavies of abyssal_armored_fish) #1"), "kind": "invasion_spawn",
		"x": 16, "y": 72}]
	assistant.apply_update(long_named)
	# The picker, both coordinates and Teleport share the row beside the
	# 190-pixel map list; a gauntlet's spawn names used to widen it until
	# Teleport sat off the window's right edge.
	var location_row: Control = assistant.teleport_button.get_parent()
	_expect(location_row.get_combined_minimum_size().x <= 784 - 190 - 16,
		"a long location name leaves Teleport inside the window")
	var busy_map: Dictionary = assistant.map_state.duplicate(true)
	var invaders: Array = []
	for i in range(921):
		invaders.append({"actor_id": i, "name": "Rabbit", "x": i % 32,
			"y": i / 32, "health": 10, "max_health": 10, "boss": i == 0})
	busy_map["page"] = 0
	busy_map["pages"] = 2
	busy_map["creatures"] = invaders.slice(0, 500)
	assistant.apply_update(busy_map)
	_expect(assistant.map_canvas.state.creatures.size() == 1,
		"a partial live map keeps the previous view until all actors arrive")
	busy_map["page"] = 1
	busy_map["creatures"] = invaders.slice(500)
	assistant.apply_update(busy_map)
	_expect(assistant.map_canvas.state.creatures.size() == 921,
		"the map shows every actor from all pages of a large wave")
	_expect(assistant.map_canvas.state.creatures[920].actor_id == 920,
		"the final reinforcement marker survives the paged update")
	busy_map.erase("page")
	busy_map.erase("pages")
	busy_map["creatures"] = []
	assistant.apply_update(busy_map)
	_expect(assistant.map_canvas.state.creatures.is_empty(),
		"an empty refresh clears the previous large wave")
	_expect(assistant._map_texture("four_gates") != null,
		"minimap loads directly from the external asset workspace")
	_check_map_coordinates_and_labels(assistant)
	root.size = Vector2i(960, 540)
	assistant._fit_to_viewport()
	_expect(assistant.size.x <= root.size.x and assistant.size.y <= root.size.y,
		"assistant stays within the viewport")

	# Frame resizing reflows panels while text remains at readable scale.
	root.size = Vector2i(1280,720)
	assistant.resize_to_scale(0.65)
	_expect(assistant.content_scale_factor == 1.0, "resizing never shrinks type")
	_expect(not assistant.maps_popup.visible, "compact builder keeps browsing outside the map workspace")
	assistant.resize_to_scale(1.0)
	_expect(not assistant.maps_popup.visible, "wide builder also keeps the map dominant")
	assistant.set_monitor_mode(true)
	_expect(assistant.size.x <= 390 and assistant.monitor_panel.visible,
		"monitor is a compact panel leaving the game visible")
	_expect(assistant.position.x + assistant.size.x <= root.size.x - int(WindowDrag.RESERVED_RIGHT_RAIL),
		"monitor leaves the resource rail visible")
	assistant.set_monitor_mode(false)
	_expect(assistant.workspace.visible and not assistant.monitor_panel.visible, "builder returns with shared state")
	assistant._size_save_countdown = 0.0
	_check_monitor_docking(assistant, monitor_preferences)
	assistant._size_save_countdown = 0.0

	assistant.apply_update({"kind": "groups", "groups": [{
		"name": "ashfall", "description": "Ashfall Ridge", "map_id": "ember",
		"map_name": "Emberhaven", "minimum": 4, "maximum": 8, "points": 1,
		"creatures": ["ash_wyrm"], "composition": [{"type": "ash_wyrm",
			"name": "Ash Wyrm", "quantity": 4}],
		"locations": [{"x": 80, "y": 90, "quantity": 4}],
		"strength": 120, "active": false, "alive": 0,
		"boss": "The Cinder Maw", "boss_type": "ash_wyrm",
		"boss_name": "The Cinder Maw", "health_multiplier": 1.0,
		"dynamic": true}]})
	_expect(assistant.group_list.item_count == 1, "spawn groups populate")

	# The served profile ships 600 invasion groups, which is eight times what
	# one packet holds, so the server sends them a page at a time. A page is a
	# whole message on its own; what the window must not do is show only the
	# last one.
	var _page := func(index: int, total: int, names: Array) -> Dictionary:
		var entries: Array = []
		for entry_name: String in names:
			entries.append({
				"name": entry_name, "description": "", "map_id": "ember",
				"map_name": "Emberhaven", "minimum": 1, "maximum": 1,
				"points": 1, "creatures": ["ash_wyrm"], "composition": [],
				"locations": [], "strength": 1, "active": false, "alive": 0,
				"boss": "", "boss_type": "", "boss_name": "",
				"health_multiplier": 1.0, "dynamic": false})
		return {"kind": "groups", "groups": entries,
			"page": index, "pages": total}

	assistant.apply_update(_page.call(0, 3, ["one", "two"]))
	_expect(assistant.group_list.item_count == 1,
		"a partial list does not replace the one on screen")
	assistant.apply_update(_page.call(1, 3, ["three"]))
	assistant.apply_update(_page.call(2, 3, ["four", "five"]))
	_expect(assistant.group_list.item_count == 5,
		"every page is kept, not just the last")
	_expect(str(assistant.groups_state.get("groups")[0].get("name")) == "one",
		"the first page survives to the end")

	# And a server that sends the state whole, with no page fields, still
	# replaces rather than appending forever.
	assistant.apply_update({"kind": "groups", "groups": [{
		"name": "ashfall", "description": "Ashfall Ridge", "map_id": "ember",
		"map_name": "Emberhaven", "minimum": 4, "maximum": 8, "points": 1,
		"creatures": ["ash_wyrm"], "composition": [{"type": "ash_wyrm",
			"former_name": "Cinder Wyrm", "command": "ashling",
			"name": "Ash Wyrm", "quantity": 4}],
		"locations": [{"x": 80, "y": 90, "quantity": 4}],
		"strength": 120, "active": false, "alive": 0,
		"boss": "The Cinder Maw", "boss_type": "ash_wyrm",
		"boss_name": "The Cinder Maw", "health_multiplier": 1.0,
		"dynamic": true}]})
	_expect(assistant.group_list.item_count == 1,
		"an unpaged state replaces the accumulated one")
	for alias in ["ashling", "Cinder Wyrm", "Ash Wyrm", "ash_wyrm"]:
		assistant.group_filter.text = alias
		assistant._rebuild_groups()
		_expect(assistant.group_list.item_count == 1, "finds the group by creature alias " + alias)
	assistant.group_filter.clear()
	assistant._rebuild_groups()
	assistant._on_group_selected(0)
	_expect(not assistant.group_spawn.disabled, "defined group can be spawned")
	_expect(not assistant.group_save.disabled, "dynamic group is editable")
	var large_group: Dictionary = assistant.selected_group.duplicate(true)
	large_group["minimum"] = 600
	large_group["maximum"] = 920
	large_group["active"] = true
	large_group["alive"] = 300
	large_group["queued"] = 620
	large_group["boss_details"] = {"name": "The Cinder Maw", "native_level": 10, "rating": 95}
	large_group["live_boss"] = live_threat
	assistant.apply_update({"kind": "groups", "groups": [large_group]})
	assistant._on_group_selected(0)
	_expect(assistant.group_minimum.value == 600 and assistant.group_maximum.value == 920,
		"large wave counts are not clamped to the old 500 limit")
	_expect(assistant.group_detail.text.contains("300 alive · 620 queued"),
		"the group distinguishes living creatures from queued reinforcements")
	_expect(assistant.group_detail.text.contains("Strongest base species rating")
		and assistant.group_detail.text.contains("Declared boss")
		and assistant.group_detail.text.contains("Base rating 95")
		and assistant.group_detail.text.contains("Live Elite · rating 190"),
		"selected group inspection distinguishes declared native strength from its live rolled boss")
	assistant._save_group()
	_expect(commands[-1].contains("|600|920|"),
		"saving a duplicated large wave preserves both population endpoints")
	large_group["queued"] = 0
	large_group["active"] = false
	assistant.apply_update({"kind": "groups", "groups": [large_group]})
	assistant._on_group_selected(0)

	# A group built in the assistant spawns once. The three respawn windows
	# the server can report have to read differently, because activating a
	# wave that comes back forever in front of players is not recoverable.
	_expect(assistant._respawn_summary({"auto_respawn_minutes": -1})
		== "none — spawns once",
		"a shut respawn window reads as spawning once")
	_expect(assistant._respawn_summary({"auto_respawn_minutes": 0})
		== "every wipe, while active",
		"an open respawn window reads as respawning for as long as it is active")
	_expect(assistant._respawn_summary({"auto_respawn_minutes": 30})
		== "every wipe for 30 min", "a timed respawn window reads as its length")
	_expect(assistant._respawn_summary({}) == "every wipe, while active",
		"a server that says nothing is read as the server default, not as none")
	_expect(assistant.group_detail.text.contains("Respawns"),
		"the selected group states its respawn window")
	assistant.apply_update({"kind": "monsters", "monsters": [{
		"type": "ash_wyrm", "name": "Ash Wyrm", "tier": "Formidable",
		"command": "ashling", "former_name": "Cinder Wyrm",
		"rating": 120, "combat_level": 60, "level": 10, "health": 180,
		"ether": 30, "attack": 40, "defense": 20, "damage_min": 6,
		"damage_max": 12, "armor_min": 2, "armor_max": 5,
		"configured": true, "placeholder_model": false},
		{"type": "slag_crawler", "name": "*Slag Crawler", "tier": "Average",
		"rating": 38, "combat_level": 19, "level": 3, "health": 45,
		"ether": 10, "attack": 12, "defense": 8, "damage_min": 1,
		"damage_max": 3, "armor_min": 0, "armor_max": 1,
		"configured": false, "placeholder_model": true},
		{"type": "moss_bear", "name": "*Moss Bear", "tier": "Dangerous",
		"rating": 66, "combat_level": 33, "level": 5, "health": 90,
		"ether": 20, "attack": 20, "defense": 14, "damage_min": 3,
		"damage_max": 6, "armor_min": 1, "armor_max": 2,
		"configured": false}]})
	_expect(assistant.monster_list.item_count == 3, "monster catalog populates")
	assistant.invade_here.pressed.emit()
	_expect(assistant.tabs.current_tab == 2 and not assistant.inspector.visible
		and not assistant.monster_group.visible, "Invade here skips all group selectors")
	for alias in ["Cinder Wyrm", "ashling", "ash_wyrm"]:
		assistant.monster_filter.text = alias
		assistant._rebuild_monsters()
		_expect(assistant.monster_list.item_count == 1, "finds the same creature by " + alias)
	assistant.monster_filter.text = "wyrm"
	assistant._rebuild_monsters()
	assistant._on_monster_selected(0)
	_expect(assistant.monster_detail.text.contains("ashling") and assistant.monster_detail.selection_enabled,
		"the short spawn name can be copied from monster details")
	assistant.monster_quantity.value = 12
	_expect(assistant.monster_spawn_here.text.contains("12 × Ash Wyrm") and not assistant.monster_spawn_here.disabled,
		"ad-hoc action names the selected creature and quantity")
	assistant.monster_filter.text = "crawler"
	assistant._rebuild_monsters()
	_expect(assistant.monster_spawn_here.disabled, "filter cannot leave an invisible species armed")
	assistant.monster_filter.clear()
	assistant._rebuild_monsters()
	assistant.tabs.current_tab = 0
	_expect(assistant.inspector.visible and assistant.monster_group.visible, "returning restores the group editor")

	# Only the creatures whose model has been through review - the ones the
	# server does not mark with a leading asterisk.
	assistant.monster_updated_only.button_pressed = true
	_expect(assistant.monster_list.item_count == 1,
		"the updated-models filter hides the creatures still on a stand-in model")
	_expect(str(assistant.monster_list.get_item_text(0)).contains("Ash Wyrm"),
		"the reviewed creature is the one left")
	_expect(not assistant.has_placeholder_model({"placeholder_model": false,
			"name": "*Mislabelled"}),
		"the server's own flag decides, not the decorated name")
	_expect(assistant.has_placeholder_model({"name": "*Moss Bear"}),
		"a server that sends only the mark is still filtered on")
	assistant.monster_updated_only.button_pressed = false
	_expect(assistant.monster_list.item_count == 3,
		"clearing the filter brings the whole catalog back")
	assistant._on_monster_selected(0)
	assistant.monster_quantity.value = 500
	assistant._add_monster_to_group()
	_expect(commands[-1] == "#invasion_assistant group add ashfall|ash_wyrm|500|80|90|normal",
		"selected monster can be added to a selected live group")
	assistant._spawn_monster_here()
	_expect(commands[-1] == "#invasion_assistant monster spawn ash_wyrm|500|normal",
		"selected monster can be quick-spawned at the invasion master's location")
	assistant.monster_quantity.value = 3
	assistant.monster_miniboss.button_pressed = true
	assistant._add_monster_to_group()
	_expect(commands[-1].ends_with("|miniboss"), "miniboss rank is preserved in group composition")
	assistant._spawn_monster_here()
	_expect(commands[-1] == "#invasion_assistant monster spawn ash_wyrm|3|miniboss",
		"quick spawn requests a rolled miniboss")
	assistant.selected_monster["can_be_miniboss"] = false
	assistant._update_monster_actions()
	_expect(assistant.monster_miniboss.disabled and not assistant.monster_miniboss.button_pressed,
		"boss species cannot be promoted to minibosses")
	commands.clear()
	assistant.tabs.current_tab = 0
	assistant.show()
	assistant._process(5.1)
	_expect(commands.has("#invasion_assistant map ember"),
		"visible map refreshes periodically")
	assistant._teleport()
	_expect(commands[-1].begins_with("#invasion_assistant teleport ember "),
		"teleport requests an immediate server-authoritative refresh response")
	assistant.god_storage_button.pressed.emit()
	_expect(commands[-1] == "#god_storage",
		"header button opens the invasion-master god storage")
	# New movement controls use logical coordinates and preserve draft edits
	# across server refreshes, including while the compact monitor is open.
	assistant.anchor_enabled.button_pressed = true
	assistant.anchor_x.value = 80
	assistant.anchor_y.value = 90
	assistant.anchor_radius.value = 8
	assistant._on_region_selected(Rect2i(70, 80, 21, 21))
	assistant._save_movement()
	_expect(commands[-1] == "#invasion_assistant group movement ashfall|80|90|8|70|80|90|100",
		"center, radius and inclusive region corners are sent together")
	assistant.apply_update({"kind": "groups", "groups": [large_group]})
	_expect(assistant.region_enabled.button_pressed and assistant.anchor_x.value == 80,
		"a live group refresh preserves unapplied movement edits")
	assistant.group_description.text = "Unfinished draft"
	assistant.group_description.text_changed.emit("Unfinished draft")
	assistant.group_description.caret_column = 5
	assistant.apply_update({"kind": "groups", "groups": [large_group]})
	_expect(assistant.group_description.text == "Unfinished draft", "refresh preserves unsaved group settings")
	_expect(assistant.group_description.caret_column == 5, "refresh does not move the draft's editing caret")
	assistant._discard_draft()
	_expect(not assistant._draft_dirty and not assistant._movement_dirty, "discard restores server values")
	assistant.set_monitor_mode(true)
	assistant._on_monitor_location(1)
	assistant._move_monitor_anchor()
	_expect(commands[-1] == "#invasion_assistant group anchor ashfall|16|72",
		"a named monitor location moves the group's anchor using its exact coordinates")
	assistant.set_monitor_mode(false)
	commands.clear()
	assistant._spawn_group()
	_expect(commands.is_empty() and assistant.action_dialog.visible, "spawn requires reviewing the selected group")
	assistant._confirm_action()
	_expect(commands[-1] == "#invasion_assistant group activate ashfall", "confirmed review activates its captured group")
	assistant.action_dialog.hide()
	var canvas = assistant.map_canvas
	canvas.zoom_by(1.25)
	_expect(canvas._tile(canvas._point(Vector2(80,90))) == Vector2i(80,90), "zoom preserves logical map coordinates")
	canvas.reset_view()
	var regions: Array[Rect2i] = []
	canvas.region_selected.connect(func(region: Rect2i) -> void: regions.append(region))
	canvas.selection_mode = 2
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = canvas._point(Vector2(90,100))
	canvas._gui_input(down)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = canvas._point(Vector2(70,80))
	canvas._gui_input(up)
	_expect(regions == [Rect2i(70,80,21,21)], "drawing in either direction normalizes inclusive logical region corners")
	_check_refresh_protocol(assistant, commands)
	_check_design_modes(assistant, commands)
	_check_map_and_copies(assistant, commands)
	_check_clear_with_copies(assistant, commands)
	assistant.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(monitor_preferences))
	if failures == 0:
		print("invasion assistant tests passed")
	quit(failures)


func _check_refresh_protocol(assistant, commands: Array[String]) -> void:
	assistant._discard_draft()
	var group: Dictionary = assistant.selected_group.duplicate(true)
	group["configured_movement"] = {"anchor": null, "region": null, "radius": 18}
	var full := {"kind": "groups", "revision": "r1", "status_supported": true, "groups": [group]}
	assistant.apply_update(full)
	commands.clear()
	assistant._refresh_groups()
	_expect(commands == ["#invasion_assistant status r1"], "new server uses a lightweight status request")
	assistant.group_description.text = "Keep this draft"
	assistant.group_description.text_changed.emit("Keep this draft")
	assistant.apply_update({"kind": "group_status", "revision": "r1", "groups": [{"name": group.name,
		"active": true, "alive": 7, "queued": 3,
		"live_boss": {"name": "Newly rolled boss", "native_level": 10, "rating": 190, "tier": "Elite"},
		"movement": {"anchor": {"x": 42, "y": 43}, "radius": 8, "region": null}}]})
	_expect(assistant.selected_group.alive == 7 and assistant.selected_group.queued == 3, "status updates living and queued counts")
	_expect(assistant.selected_group.movement.anchor.x == 42, "status updates active movement")
	_expect(assistant.group_description.text == "Keep this draft", "status retains unsaved settings")
	_expect(assistant.selected_group.live_boss.name == "Newly rolled boss"
		and assistant.group_detail.text.contains("Live boss"),
		"lightweight status refreshes the current rolled boss without discarding the edited group")
	assistant.group_filter.text = "no matching group"
	assistant._rebuild_groups()
	assistant.apply_update({"kind": "group_status", "revision": "r1", "groups": [{"name": group.name,
		"active": true, "alive": 6, "queued": 2, "movement": {"anchor": {"x": 42, "y": 43}, "radius": 8, "region": null}}]})
	_expect(assistant.selected_group.alive == 6, "selected details stay live while the group is filtered out")
	_expect(assistant.selected_group.live_boss.is_empty() and not assistant.group_detail.text.contains("Live boss"),
		"a missing live boss in the complete status set removes stale rolled strength")
	assistant.group_filter.text = ""
	assistant._rebuild_groups()
	assistant.apply_update({"kind": "group_status", "revision": "r1", "groups": []})
	_expect(not assistant.selected_group.active and assistant.selected_group.alive == 0, "absent status row clears a completed group")
	_expect(assistant.selected_group.movement.anchor == null, "a cleared group restores configured movement")
	commands.clear()
	assistant.apply_update({"kind": "group_status", "revision": "r2", "groups": []})
	_expect(commands == ["#invasion_assistant groups"], "unknown revision requests a fresh catalog")
	var first := {"kind": "groups", "revision": "r2", "status_supported": true, "snapshot": "new", "page": 0, "pages": 2, "groups": [group]}
	assistant.apply_update(first)
	_expect(assistant.groups_state.revision == "r1", "partial catalog is never published")
	var last := first.duplicate(true)
	last.page = 1
	last.groups = []
	last.snapshot = "old"
	assistant.apply_update(last)
	_expect(assistant.groups_state.revision == "r1", "interleaved snapshot pages cannot mix catalogs")
	assistant.apply_update(first)
	last.snapshot = "new"
	assistant.apply_update(last)
	_expect(assistant.groups_state.revision == "r2" and assistant.group_list.item_count == 1, "complete catalog publishes atomically")
	_expect(not full.groups[0].has("queued") or full.groups[0].queued != 3, "incoming catalog is not mutated by live updates")
	var revision := "abcde23456789abcde23456789abcde2"
	assistant.apply_update({"kind": "groups", "revision": revision, "status_supported": true,
		"quick_updates": true, "groups": [group]})
	assistant._open_quick_spawn()
	_expect(assistant._quick_spawn_command().ends_with("|" + revision),
		"quick confirmation includes the catalog revision only on compatible servers")
	var extra := group.duplicate(true)
	extra.name = "Quick test 1"
	extra.active = true
	var addition := {"kind": "groups", "revision": "new", "previous_revision": revision,
		"quick_updates": true, "status_supported": true, "groups": [extra]}
	assistant.apply_update(addition)
	_expect(assistant.groups_state.groups.size() == 2 and assistant.groups_state.revision == "new"
		and assistant._groups_by_name.has(extra.name), "a quick addition preserves all existing definitions")
	_expect(assistant.group_list.item_count == 1 and assistant._group_list_pending, "hidden catalog waits for the builder")
	assistant.tabs.current_tab = 0
	_expect(assistant.group_list.item_count == 2 and not assistant._group_list_pending, "builder sees the new group on return")
	commands.clear()
	assistant.apply_update(addition)
	_expect(commands == ["#invasion_assistant groups"] and assistant.groups_state.groups.size() == 2,
		"a mismatched base requests a new catalog without duplicating the wave")
	assistant.apply_update({"kind": "groups", "groups": [group]})
	commands.clear()
	assistant._refresh_groups()
	_expect(commands == ["#invasion_assistant groups"], "old server retains legacy refresh requests")


func _check_design_modes(assistant, commands: Array[String]) -> void:
	var groups: Array = []
	for entry: Array in [["North Gate Wave", 24, 12], ["Market Vanguard", 28, 0], ["South Gate Patrol", 9, 6]]:
		var group: Dictionary = assistant.selected_group.duplicate(true)
		group.name = entry[0]
		group.active = true
		group.alive = entry[1]
		group.queued = entry[2]
		group.map_id = assistant.selected_map_id
		group.auto_respawn_minutes = -1
		groups.append(group)
	assistant.selected_group = {}
	assistant.group_filter.text = ""
	assistant.apply_update({"kind": "groups", "groups": groups, "revision": "design-r1", "status_supported": true})
	_expect(not assistant.tabs.tabs_visible and not assistant.maps_popup.visible, "builder opens on the map with browsing tucked away")
	assistant._show_inspector_section(1)
	assistant.section_headers[0].pressed.emit()
	_expect(assistant.inspector_tabs.current_tab == 0 and assistant.inspector_tabs.visible, "composition expands in place")
	assistant.section_headers[0].pressed.emit()
	_expect(not assistant.inspector_tabs.visible, "the selected section can collapse without losing its controls")
	assistant.section_headers[2].pressed.emit()
	_expect(assistant.inspector_tabs.current_tab == 2 and assistant.inspector_tabs.visible, "settings remain accessible through their section header")
	assistant.group_description.text = "Preserve this edit"
	assistant.group_description.text_changed.emit("Preserve this edit")
	assistant.set_monitor_mode(true)
	_expect(assistant._monitor_rows.size() == 3 and assistant.monitor_selected_panel.visible, "monitor shows all three active groups and selected controls")
	var first_row: Button = assistant._monitor_rows["North Gate Wave"].button
	var row_id := first_row.get_instance_id()
	var status_rows: Array = []
	for group: Dictionary in groups:
		status_rows.append({"name": group.name, "active": true, "alive": int(group.alive) - 1, "queued": group.queued, "movement": group.get("movement", {})})
	assistant.apply_update({"kind": "group_status", "revision": "design-r1", "groups": status_rows})
	_expect(assistant._monitor_rows["North Gate Wave"].button.get_instance_id() == row_id, "live counts reuse monitor rows instead of rebuilding them")
	assistant.monitor_x.value = 30
	assistant.monitor_y.value = 40
	_expect(assistant.map_canvas.selected_tile == Vector2i(30, 40) and assistant.monitor_canvas.selected_tile == Vector2i(30, 40), "typed monitor destinations keep both map views aligned")
	commands.clear()
	assistant.monitor_clear.pressed.emit()
	_expect(commands.is_empty() and assistant.action_dialog.visible, "monitor clear still requires a scoped review")
	assistant.action_dialog.hide()
	assistant._monitor_rows["Market Vanguard"].button.pressed.emit()
	_expect(assistant.selected_group.name == "Market Vanguard" and assistant._monitor_rows.keys()[0] == "Market Vanguard", "selecting a monitor row expands it at the top")
	assistant._select_group_name("North Gate Wave")
	assistant.set_monitor_mode(false)
	_expect(assistant.group_description.text == "Preserve this edit", "switching views and groups retains the builder draft")
	assistant.map_canvas.reset_view()
	_expect(assistant.map_canvas._fitted_view and assistant.map_canvas.zoom == 1.0, "Fit reveals the full map from the filled map workspace")


func _check_monitor_docking(assistant: Window, preferences_path: String) -> void:
	var hud := {"area": Rect2(24, 18, 1100, 660)}
	assistant.configure_monitor_dock(func() -> Rect2: return hud.area)
	assistant.set_monitor_mode(true)
	_expect(assistant.monitor_docked and assistant.borderless,
		"monitor defaults to a seamless HUD dock")
	_expect(assistant.position == Vector2i(734, 18) and assistant.size == Vector2i(390, 660),
		"dock follows the exact 3D viewport edge and full available height")
	_expect(assistant.monitor_dock_button.tooltip_text.begins_with("Detach"), "docked monitor exposes a labeled detach control")
	hud.area = Rect2(12, 10, 1050, 650)
	assistant._process(0.0)
	_expect(assistant.position == Vector2i(672, 10) and assistant.size.y == 650,
		"visible dock follows HUD geometry changes without reopening")
	assistant.monitor_dock_button.pressed.emit()
	_expect(not assistant.monitor_docked and assistant.size == Vector2i(390, 620),
		"Undock restores a compact floating frame")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	assistant.monitor_header.gui_input.emit(down)
	_expect(assistant._monitor_dragging, "undocked header starts a drag")
	assistant._monitor_drag_offset = Vector2i(40, 12)
	assistant._drag_monitor_to(Vector2i(300, 35))
	var floating_position: Vector2i = assistant.position
	_expect(floating_position == Vector2i(260, 23), "header drag keeps the cursor's grab offset")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	assistant.monitor_header.gui_input.emit(up)
	_expect(not assistant._monitor_dragging, "releasing header finishes and saves the drag")
	assistant._fit_to_viewport()
	assistant.hide()
	assistant.show()
	assistant.set_monitor_mode(false)
	assistant.set_monitor_mode(true)
	_expect(assistant.position == floating_position, "floating position survives reopen and builder switches")
	assistant.apply_update(assistant.index_state.duplicate(true))
	_expect(assistant.position == floating_position, "live snapshots do not move the floating monitor")
	var restored = AssistantScript.new()
	restored.monitor_preferences_path = preferences_path
	root.add_child(restored)
	restored.configure_monitor_dock(func() -> Rect2: return hud.area)
	restored.set_monitor_mode(true)
	_expect(not restored.monitor_docked and restored.position == floating_position,
		"a new assistant restores the saved undocked position")
	restored.queue_free()
	assistant._drag_monitor_to(Vector2i(-1000, 9000))
	_expect(assistant.position == Vector2i(12, 40), "floating drag stays reachable inside the HUD boundary")
	assistant._drag_monitor_to(floating_position + assistant._monitor_drag_offset)
	assistant.monitor_dock_button.pressed.emit()
	_expect(assistant.monitor_docked and assistant.position == Vector2i(672, 10),
		"Dock right reattaches to the current HUD boundary")
	assistant.monitor_header.gui_input.emit(down)
	_expect(not assistant._monitor_dragging, "docked header cannot accidentally drag away")
	assistant.set_monitor_docked(false)
	_expect(assistant.position == floating_position, "undocking again restores the last floating position")
	root.size = Vector2i(960, 540)
	assistant._fit_to_viewport()
	_expect(root.get_visible_rect().encloses(Rect2(assistant.position, assistant.size)),
		"smaller viewport keeps the floating monitor and header on screen")
	root.size = Vector2i(1280, 720)
	assistant._fit_to_viewport()
	_expect(assistant.position == floating_position, "restoring viewport restores the preferred floating position")
	assistant.set_monitor_docked(true)
	assistant.set_monitor_mode(false)
	_expect(assistant.borderless and not assistant.monitor_dock_button.visible,
		"full builder keeps its normal frame and controls")


func _check_map_coordinates_and_labels(assistant: Window) -> void:
	var canvas := InvasionMapCanvas.new()
	root.add_child(canvas)
	canvas.size = Vector2(600, 400)
	var state := {"map": {"id": "test", "width": 256, "height": 192}}
	canvas.set_map_state(state)
	var north := canvas._point(Vector2(40, 170))
	var south := canvas._point(Vector2(40, 20))
	_expect(north.y < south.y and is_equal_approx(north.x, south.x),
		"north draws above south without reversing east and west")
	for tile: Vector2i in [Vector2i.ZERO, Vector2i(255, 191), Vector2i(40, 170)]:
		_expect(canvas._tile(canvas._point(Vector2(tile))) == tile,
			"clicking a marker selects its exact server tile, including edge tiles")
	var rect := canvas._map_rect()
	_expect(canvas._tile(rect.position) == Vector2i(0, 191)
		and canvas._tile(rect.end) == Vector2i(255, 0),
		"map corners clamp to the north-west and south-east server tiles")
	# The background contains more world than the server's addressable grid.
	# A flip alone would still put every off-centre marker in the wrong place.
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	var texture := ImageTexture.create_from_image(image)
	var projection := {"minimap": {"worldMin": [-100, -80], "worldMax": [300, 220]},
		"coordinateTransform": {"metresPerTile": 2.0, "serverOrigin": [100, 90],
			"origin": [10, 0, 20], "invertServerY": true}}
	canvas.set_map_state(state, texture, projection)
	rect = canvas._map_rect()
	var tile := Vector2i(120, 110)
	# Tile centre -> world (51, -21) -> image UV (151/400, 59/300).
	var expected := rect.position + Vector2(151.0 / 400.0, 59.0 / 300.0) * rect.size
	_expect(canvas._point(Vector2(tile)).is_equal_approx(expected),
		"markers use the background's world bounds and coordinate transform")
	var selected: Array[Vector2i] = []
	canvas.coordinate_selected.connect(func(value: Vector2i) -> void: selected.append(value))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = expected
	canvas._gui_input(click)
	_expect(selected == [tile] and canvas.selected_tile == tile,
		"clicking the terrain stages the server coordinate under the cursor")
	# Verify the real Four Gates package is wired into the same projection.
	var actual: Dictionary = assistant._map_projection("four_gates")
	canvas.set_map_state({"map": {"id": "four_gates", "width": 720, "height": 720}},
		assistant._map_texture("four_gates"), actual)
	_expect(canvas._adapter != null and canvas._tile(canvas._point(Vector2(360, 500)))
		== Vector2i(360, 500), "the shipped map uses its authored projection")
	var locations: Array[Dictionary] = []
	for index: int in range(24):
		locations.append({"name": "Spawn %d" % index, "kind": "invasion_spawn",
			"x": 20 + (index % 4) * 60, "y": 15 + (index / 4) * 28})
	locations.append({"name": "Waygate", "kind": "portal", "x": 100, "y": 100})
	state["locations"] = locations
	canvas.set_map_state(state)
	var labels := canvas._location_labels(ThemeDB.fallback_font)
	_expect(labels.size() > 0 and labels.size() <= 6 and labels[0].text == "Waygate",
		"busy maps show at most six names and prioritise portals")
	for a: int in range(labels.size()):
		for b: int in range(a + 1, labels.size()):
			_expect(not (labels[a].rect as Rect2).intersects(labels[b].rect),
				"location names do not overlap")
	canvas._update_hover(canvas._point(Vector2(20, 15)))
	_expect(canvas.tooltip_text.begins_with("Spawn 0") and canvas.state.locations.size() == 25,
		"locations without drawn names remain available on hover")
	canvas.queue_free()


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error("FAIL: " + message)


func _check_map_and_copies(assistant, commands: Array[String]) -> void:
	assistant.set_monitor_mode(false)
	assistant.group_filter.clear()
	var preset := {"map_id": "ember", "map_name": "Emberhaven", "name": "ember_patrol",
		"minimum": 200, "maximum": 500, "points": 4, "boss": "Cinder Maw", "active": false}
	var other := {"map_id": "wastes", "name": "other", "dynamic": true, "points": 1}
	assistant._select_map("ember")
	assistant.apply_update({"kind": "groups", "max_spawn_copies": 5, "groups": [other, preset]})
	_expect(assistant.group_picker.item_count == 1 and assistant.selected_group.name == "ember_patrol",
		"picker selects only the current map's preset even when it is not first")
	_expect(assistant.monster_group.item_count == 0, "other maps' editable groups stay hidden")
	assistant.group_copies.value = 2
	assistant._spawn_group()
	_expect(assistant.action_dialog.dialog_text.contains("600–1500 creatures + 1 boss")
		and assistant.action_dialog.dialog_text.contains("2 extra copies without bosses"),
		"review counts waves instead of anchors and keeps one leader")
	assistant._confirm_action()
	assistant.action_dialog.hide()
	_expect(commands[-1] == "#invasion_assistant group activate ember_patrol|2", "review adds two copies")
	assistant.apply_update({"kind": "group_status", "groups": [{"name": "ember_patrol", "active": true}]})
	_expect(assistant.group_copies.value == 1 and not assistant.group_spawn.disabled,
		"an active preset can send more copies")
	assistant._spawn_group()
	assistant._confirm_action()
	assistant.action_dialog.hide()
	_expect(commands[-1] == "#invasion_assistant group copies ember_patrol|1", "active original is not restarted")
	assistant._select_map("wastes")
	_expect(assistant.group_picker.item_count == 1 and assistant.selected_group.name == "other"
		and assistant.monster_group.item_count == 1 and not assistant.group_copies.visible,
		"switching maps immediately replaces the preset and editable group pickers")
	assistant._select_map("empty")
	_expect(assistant.group_picker.item_count == 0 and assistant.selected_group.is_empty()
		and assistant.group_spawn.disabled and assistant.group_duplicate.disabled,
		"empty map cannot spawn the previous map's group")


func _check_clear_with_copies(assistant, commands: Array[String]) -> void:
	assistant._select_map("ember")
	var group := {"name": "Cinders", "map_id": "ember", "map_name": "Emberhaven",
		"active": true, "alive": 10, "queued": 8, "points": 2}
	var first := group.duplicate()
	first.merge({"temporary_copy": true, "copy_source": "Cinders"})
	first.name = "Shortened Copy 1"
	var second := first.duplicate()
	second.name = "Cinders Copy 3"
	var other := group.duplicate()
	other.name = "Cinders Copy 2"
	other.dynamic = true
	var groups := [other, group, first, second]
	assistant.apply_update({"kind": "groups", "revision": "catalog", "groups": groups})
	_expect(not assistant.group_clear_with_copies.visible, "a lookalike group is independent")
	assistant._select_group_name("Cinders")
	_expect(assistant.group_clear_with_copies.visible, "the original offers a combined clear")
	commands.clear()
	assistant.group_clear_with_copies.pressed.emit()
	_expect(commands.is_empty() and assistant.action_dialog.visible
		and assistant.action_dialog.dialog_text.contains("the original and 2 copies")
		and assistant.action_dialog.dialog_text.contains("30 living creatures and cancel 24 queued"),
		"review totals include only this preset's waves")
	assistant._select_group_name("Cinders Copy 2")
	assistant._confirm_action()
	assistant.action_dialog.hide()
	_expect(commands[-1] == "#invasion_assistant group clear_with_copies Cinders|catalog|3",
		"confirmation captures the reviewed preset, revision and number of waves")
	assistant._select_group_name("Shortened Copy 1")
	assistant.set_monitor_mode(true)
	_expect(assistant.monitor_clear_with_copies.visible, "monitor also offers combined clear from a copy")
	assistant.monitor_clear.pressed.emit()
	assistant._confirm_action()
	assistant.action_dialog.hide()
	_expect(commands[-1] == "#invasion_assistant group clear Shortened Copy 1", "single clear stays scoped")
	assistant.apply_update({"kind": "group_status", "revision": "catalog", "groups": [
		{"name": first.name, "active": true, "alive": 4, "queued": 3},
		{"name": second.name, "active": true, "alive": 6, "queued": 2}]})
	assistant.monitor_clear_with_copies.pressed.emit()
	_expect(assistant.action_dialog.dialog_text.contains("Clear 2 copies?")
		and assistant.action_dialog.dialog_text.contains("10 living creatures and cancel 5 queued"),
		"review follows live counts after the original is cleared")
	assistant._confirm_action()
	assistant.action_dialog.hide()
	_expect(commands[-1] == "#invasion_assistant group clear_with_copies Shortened Copy 1|catalog|2",
		"review can start on a surviving copy")
	assistant.set_monitor_mode(false)
	assistant.apply_update({"kind": "groups", "revision": "done", "groups": [group, other]})
	_expect(not assistant.group_clear_with_copies.visible and not assistant.monitor_clear_with_copies.visible,
		"combined clear disappears after the last temporary copy is gone")
