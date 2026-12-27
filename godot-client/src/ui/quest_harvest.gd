extends Button
## One clickable name on a real, nearby harvestable. A guide marker is
## often the walkable spot beside a patch, not the plant itself. The normal
## world action still owns approaching, gathering, interruption and XP.

const REACH := 7
const PATCH := 5
const RIM := Color("ffc46b")
const LEAF := Color("bfe191")
const SHADE := Color("11201f")
var _main: Control
var _plant: MapObject3D
var _anchor := Vector2.ZERO
var _behind_player := false
var _stopping := false
var _down: Array = []
var _next_click := 0
var _last_patch: Dictionary = {}
var _candidates: Array[int] = []
var _refresh_at := 0


func setup(main: Control) -> void:
	_main = main
	name = "QuestHarvest"
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	add_theme_font_size_override("font_size", 14)
	for key in ["normal", "hover", "pressed", "hover_pressed"]:
		var panel := StyleBoxFlat.new()
		panel.set_corner_radius_all(6)
		panel.set_border_width_all(1)
		panel.border_color = RIM if key == "normal" else LEAF
		panel.bg_color = SHADE if key == "normal" else Color("30534a")
		panel.content_margin_left = 29
		panel.content_margin_right = 10
		panel.content_margin_top = 6
		panel.content_margin_bottom = 6
		add_theme_stylebox_override(key, panel)
		add_theme_color_override("font_color" if key == "normal" else "font_" + key + "_color", Color("fff0c7"))
	button_down.connect(func() -> void: _down = [_plant, _stopping])
	pressed.connect(_activate)
	hide()


static func patch(state: Dictionary, here: String, player: Vector2i) -> Dictionary:
	if not state.get("active", false) or state.get("paused", false) or state.get("control") != "world" \
			or state.has("waypoint") \
			or state.get("tutorial") not in ["watchpost", "signed_ashore", "field_dispatch"] \
			or state.get("item", "").is_empty() or int(state.get("count", 0)) >= int(state.get("required", 0)) \
			or state.get("map") != here or state.get("target", []).size() != 2:
		return {}
	var goal := Vector2i(state.target[0], state.target[1])
	if _distance(player, goal) > REACH:
		return {}
	return {"item":state.item, "goal":goal, "map":here, "job":state.get("adventure", state.tutorial)}


static func _distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## Keep the stop action after the second Sage changes the guide to Mixing.
## An unrelated harvest, quest, map or character must never inherit it.
func _current(state: Dictionary, here: String, player: Vector2i, harvest: Dictionary) -> Dictionary:
	var wanted := patch(state, here, player)
	if not harvest.get("active", false):
		return wanted
	var old := _last_patch
	if not old.is_empty() and old.map == here and old.job == state.get("adventure", state.get("tutorial")) \
			and old.item == harvest.get("resource") and _distance(player, old.goal) <= REACH:
		return old
	return wanted if wanted.get("item", "") == harvest.get("resource") else {}


func reset() -> void:
	_last_patch = {}
	_candidates.clear()
	_down.clear()
	_plant = null
	hide()


func _can_use() -> bool:
	return AppState.authenticated and _main.lantern_guide.is_visible_in_tree() and not _main.lantern_guide.using_campaign() \
		and not _main.full_map.visible and not _main.console_panel.visible and not _main.manufacturing_panel.visible \
		and not _main._movement_locked(false) and _main._interaction_mode in ["walk", "harvest"] and _main._carried_slot < 0 \
		and AppState.pending_spell_target.is_empty() and Network.magic_pending.is_empty() \
		and not AppState.combat_state.get("active", false) and not AppState.trade.get("open", false) \
		and not AppState.storage.get("open", false) and not AppState.npc_dialogue.get("open", false)


func _nearby(obj: MapObject3D, player: Vector2i, wanted: Dictionary) -> bool:
	return is_instance_valid(obj) and obj.is_visible_in_tree() and obj.is_harvestable() and obj.label == wanted.item \
		and _distance(obj.server_tile, player) <= REACH and _distance(obj.server_tile, wanted.goal) <= PATCH \
		and not _main._descent_fog_hides(obj)


func sync() -> void:
	var state := AppState.lantern_tutorial
	if not state.get("active", false) or state.get("paused", false) or not _can_use():
		if not _last_patch.is_empty() or visible:
			reset()
		return
	var local: Variant = _main._local_actor_server_tile()
	if not local is Vector2i:
		reset()
		return
	var wanted := _current(state, AppState.current_map, local, AppState.harvest)
	if wanted.is_empty():
		reset()
		return
	var now := Time.get_ticks_msec()
	if _last_patch != wanted or now >= _refresh_at:
		_last_patch = wanted
		_refresh_at = now + 350
		_candidates.clear()
		for raw: Variant in _main.map_object_nodes.values():
			if is_instance_valid(raw) and _nearby(raw, local, wanted):
				_candidates.append(raw.object_id)
	var active := bool(AppState.harvest.get("active", false))
	var caption := "Stop gathering" if active else ("Pick Sage" if wanted.item == "Sage" else "Gather " + str(wanted.item))
	if text != caption:
		text = caption
		tooltip_text = "Stop gathering " + str(wanted.item) + "." if active else "Click here or the resource to gather. Click clear ground to stop."
		reset_size()
	var banner: Control = _main.actor_resource_overlay
	var hud := banner.get_rect() if banner.is_visible_in_tree() else Rect2()
	var view: Control = _main.viewport_container
	var view_size := Vector2(_main.main_viewport.size)
	var camera: Camera3D = _main.gameplay_camera
	var body := _player_bounds(camera, view, view_size)
	var best := INF
	var chosen: MapObject3D
	var spot := Rect2()
	var anchor := Vector2.ZERO
	for id: int in _candidates:
		if active and id != int(AppState.harvest.get("object_id", -1)):
			continue
		var node: MapObject3D = _main.map_object_nodes.get(id)
		if not _nearby(node, local, wanted):
			continue
		var world := node.global_position + Vector3.UP * 0.20
		if not camera.is_position_in_frustum(world):
			continue
		var at := view.position + camera.unproject_position(world) * view.size / view_size
		var area := placement(at, size, view.get_rect(), hud, active, body)
		if not area.has_area():
			continue
		var score := float(local.distance_squared_to(node.server_tile))
		if node == _plant:
			score -= 4.0
		if score < best:
			best = score
			chosen = node
			spot = area
			anchor = at
	_plant = chosen
	_stopping = active
	if not is_instance_valid(chosen):
		hide()
		return
	position = spot.position
	_behind_player = body.has_area() and body.grow(15).has_point(anchor)
	if _behind_player:
		# Point to the near edge of the silhouette. A circle over the
		# player's body would make it look like the thing to click.
		anchor.x = body.position.x if spot.end.x <= body.position.x else body.end.x
	_anchor = anchor - position
	show()
	queue_redraw()


func _player_bounds(camera: Camera3D, view: Control, view_size: Vector2) -> Rect2:
	var actor := _main.actor_nodes.get(AppState.local_actor_id) as Node3D
	if not is_instance_valid(actor) or camera.is_position_behind(actor.global_position):
		return Rect2()
	var height := (actor as ReplicatedActor3D).banner_head_height() if actor is ReplicatedActor3D else 1.8
	var feet := camera.unproject_position(actor.global_position)
	var head := camera.unproject_position(actor.global_position + Vector3.UP * height)
	var side := camera.unproject_position(actor.global_position + camera.global_basis.x * 0.58)
	var ratio := view.size / view_size
	var radius := maxf(18.0, absf((side.x - feet.x) * ratio.x))
	var body := Rect2(view.position + feet * ratio, Vector2.ZERO).expand(view.position + head * ratio)
	return body.grow_individual(radius, radius * 0.45, radius, 8.0)


static func placement(at: Vector2, extent: Vector2, world: Rect2, hud: Rect2, active: bool, body := Rect2()) -> Rect2:
	var bounds := world.grow_individual(-6, -34, -8, -86)
	if not bounds.has_point(at) or not active and hud.grow(14).has_point(at):
		return Rect2()
	# From the approach tile a plant often projects directly onto the
	# character. Put the control beside them without changing the target.
	if body.has_area() and body.grow(15).has_point(at):
		var left := body.position.x - extent.x - 22
		var right := body.end.x + 22
		var xs := [right, left] if at.x >= body.get_center().x else [left, right]
		for x: float in xs:
			var beside := Rect2(Vector2(x, at.y - extent.y * 0.5), extent)
			if bounds.encloses(beside) and not hud.grow(6).intersects(beside):
				return beside
		return Rect2()
	# Beside the plant, with a short stem ending at the point to click.
	for shift: Vector2 in [Vector2(-extent.x * 0.5, -extent.y - 30),
			Vector2(-extent.x - 31, -extent.y * 0.5), Vector2(31, -extent.y * 0.5),
			Vector2(-extent.x * 0.5, 28)]:
		var area := Rect2(at + shift, extent)
		if bounds.encloses(area) and not hud.grow(6).intersects(area) and not body.intersects(area):
			return area
	return Rect2()


## The card mirrors the world cue, down to the actual visible object.
## A new patch, another plant or a start/stop change invalidates the click.
func shortcut(state: Dictionary) -> Dictionary:
	if not is_visible_in_tree() or not is_instance_valid(_plant) or _last_patch.is_empty() \
			or state.get("control") != "world" or state.get("item") != _last_patch.item \
			or state.get("adventure", state.get("tutorial")) != _last_patch.job:
		return {}
	var limit := int(state.get("gather_limit", 0))
	var label := text
	var tip := tooltip_text
	if limit > 0 and not _stopping:
		var item := str(state.item)
		if limit != 1 and item in ["Lemon", "Olive"]:
			item += "s"
		label = ("Pick %d Sage" % limit) if item == "Sage" else "Gather %d %s" % [limit, item]
		tip = "Stop at your quest goal. Click the plant in the world to keep gathering."
	return {"kind":"gather", "label":label, "tip":tip, "guided":limit > 0, "node":_plant.get_instance_id(),
		"stopping":_stopping, "patch":_last_patch, "key":state.get("key", "")}


func use_shortcut(action: Dictionary) -> void:
	sync()
	if not action.is_empty() and action == shortcut(AppState.lantern_tutorial):
		_use_plant(false, action.guided)


func _activate() -> void:
	# Harvest is a toggle. A press and release must both refer to the same
	# object and action, even if a result arrived between the two.
	var stamp := _down
	_down = []
	sync()
	if visible and stamp == [_plant, _stopping]:
		_use_plant(Input.is_key_pressed(KEY_ALT))


func _use_plant(inspect: bool, guided := false) -> void:
	if Time.get_ticks_msec() < _next_click:
		return
	_next_click = Time.get_ticks_msec() + 450
	_main._activate_map_object(_plant, inspect, guided, _stopping)


func _draw() -> void:
	var edge := _anchor.clamp(Vector2.ZERO, size)
	var point := _anchor + _anchor.direction_to(edge) * (3 if _behind_player else 15)
	draw_line(edge, point, SHADE, 4, true)
	draw_line(edge, point, RIM, 1.8, true)
	if not _stopping and not _behind_player:
		draw_arc(_anchor, 15, 0, TAU, 32, SHADE, 3, true)
		draw_arc(_anchor, 15, 0, TAU, 32, RIM, 1.5, true)
	var p := Vector2(15, size.y * 0.5)
	if _stopping:
		draw_rect(Rect2(p - Vector2.ONE * 5, Vector2.ONE * 10), RIM)
		# A pair of rustling leaves identifies the actual plant being
		# gathered. Do not imply a countdown or cover the player.
		if _main._effects_enabled:
			var at := point if not _behind_player else edge.lerp(point, .5)
			var angle := 0.0 if _main.campaign_scene.reduced_motion else sin(Time.get_ticks_msec() * .006) * .17
			for side: float in [-1.0, 1.0]:
				var stem := Vector2(side * 8, -9).rotated(angle * side)
				var half := stem.orthogonal() * .31
				var mid := at + stem * .5
				var leaf := PackedVector2Array([at, mid + half, at + stem, mid - half, at])
				draw_polyline(leaf, SHADE, 3.0, true)
				draw_colored_polygon(leaf.slice(0, 4), LEAF)
				draw_line(at, mid, SHADE, 1.0, true)
	else:
		draw_colored_polygon(PackedVector2Array([p + Vector2(-7,5), p + Vector2(-5,-2),
			p + Vector2(-2,-5), p + Vector2(7,-8), p + Vector2(5,1), p + Vector2(2,4)]), LEAF)
		draw_line(p + Vector2(-6,5), p + Vector2(4,-4), SHADE, 1.5, true)
		draw_line(p + Vector2(-8,8), p + Vector2(-4,3), LEAF, 1.5, true)
