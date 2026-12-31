extends Control
## Local feedback for a requested target, a creature's intent and the
## confirmed outcome. No prediction of damage, movement or hit timing.
const AMBER := Color("ffdc8e")
const DANGER := Color("ff7045")
const EDGE := Color("291411")
const ATTACKER := Color("ffb633")
const RankStyle := preload("res://src/ui/world_label_style.gd")
var _diamond := PackedVector2Array([Vector2(0, -5), Vector2(5, 0), Vector2(0, 5), Vector2(-5, 0)])
var _sparkle := _star(4, 0.36)
var _rare_star := _star(5, 0.48)
var _main: Control
var _request := {}
var _results := {}

static func _star(tips: int, inner: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 2 * tips:
		var direction := Vector2.UP.rotated(i * PI / tips)
		points.append(direction * 7.5 * (1.0 if i % 2 == 0 else inner))
	return points

func _has_markers() -> bool:
	return not AppState.creature_attackers.is_empty() or not AppState.ranked_creatures.is_empty()

func setup(ui: Control) -> void:
	_main = ui
	name = "CombatFeedback"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	reset()

func reset() -> void:
	_request = {}
	_results.clear()
	set_process(_has_markers())
	hide()

func _actor(id: int) -> ReplicatedActor3D:
	var node: Variant = _main.actor_nodes.get(id)
	return node if is_instance_valid(node) and node is ReplicatedActor3D else null

func _cue(id: int, kind: String, duration: int) -> Dictionary:
	var actor := _actor(id)
	if not is_instance_valid(actor) or not actor.is_drawn() or actor.is_queued_for_deletion():
		return {}
	show()
	set_process(true)
	queue_redraw()
	return {"id":id, "node":actor.get_instance_id(), "kind":kind, "duration":duration,
		"end":Time.get_ticks_msec() + duration}

func targeting(id: int) -> void:
	_request = _cue(id, "aim", 750)

func ranging(id: int) -> void:
	if id > 0 and _request.get("id") == id:
		_request = _cue(id, "lock", 240)

func windup(effect: Dictionary) -> void:
	var id := int(effect.get("actor_id", -1))
	if id == AppState.local_actor_id or effect.get("target_id") != AppState.local_actor_id:
		return
	# Keep the creature's brace animation separate from the persistent marker.
	var node := _actor(id)
	if node != null and node.is_drawn() and node._wild_motion != null and not _main.campaign_scene.reduced_motion:
		node._wild_motion.call("brace", clampi(int(effect.get("power", 1)), 1, 10) * .1)

func outcome(state: Dictionary) -> void:
	var target := int(state.get("target_id", -1))
	var event := int(state.get("event", -1))
	if not state.get("active", false):
		# A last reply from the previous opponent must not cancel the
		# player's new request.
		if _request.get("id") == target: _request = {}
		if event == EloriaProtocol.COMBAT_EVENT_DEFEAT and state.get("target_health", 1) == 0:
			var last := _cue(target, "hit", 290)
			if not last.is_empty(): _results[false] = last
		return
	if _request.get("id") == target and _request.get("kind") == "aim":
		_request = _cue(target, "lock", 240)
	var incoming := event in [EloriaProtocol.COMBAT_EVENT_INCOMING, EloriaProtocol.COMBAT_EVENT_DODGE]
	if event not in [EloriaProtocol.COMBAT_EVENT_HIT, EloriaProtocol.COMBAT_EVENT_MISS] and not incoming:
		return
	var actor := AppState.local_actor_id if incoming else target
	var landed := event in [EloriaProtocol.COMBAT_EVENT_HIT, EloriaProtocol.COMBAT_EVENT_INCOMING] \
		and int(state.get("recent_damage", 0)) > 0
	var cue := _cue(actor, ("hurt" if incoming else "hit") if landed else "evade", 290)
	if not cue.is_empty(): _results[incoming] = cue

func _live(cue: Dictionary, now: int) -> bool:
	if cue.is_empty() or now >= cue.end: return false
	var actor := _actor(cue.id)
	if not is_instance_valid(actor) or actor.get_instance_id() != cue.node \
			or actor.is_queued_for_deletion() or not actor.is_drawn() or not actor.is_visible_in_tree():
		return false
	if cue.kind == "hit": return true # A finishing blow may outlive its health bar.
	var dto: Dictionary = AppState.actors.get(cue.id, {})
	return not dto.is_empty() and dto.get("alive", true) and int(dto.get("health", 1)) > 0

## The system log polls this at its usual idle-fade interval. Project into
## the actual HUD rectangle even when the 3D view uses a lower resolution.
func overlaps_target(area: Rect2) -> bool:
	if not AppState.authenticated or _main.full_map.visible or AppState.death.get("dead", false):
		return false
	var id: int = _request.id if _live(_request, Time.get_ticks_msec()) else _main._combat_target_actor_id()
	if id < 0: return false
	var actor := _actor(id)
	if actor == null or not actor.is_drawn() or not actor.is_visible_in_tree() or actor.is_queued_for_deletion():
		return false
	var camera: Camera3D = _main.gameplay_camera
	var size_px := Vector2(_main.main_viewport.size)
	var foot := actor.global_position
	if size_px.x <= 0 or size_px.y <= 0 or camera.is_position_behind(foot):
		return false
	var view: Rect2 = _main.viewport_container.get_global_rect()
	var head := foot + Vector3.UP * maxf(0.15, actor.head_height())
	var start := view.position + camera.unproject_position(foot) * view.size / size_px
	var end := view.position + camera.unproject_position(head) * view.size / size_px
	return Rect2(start, end - start).abs().grow(24).intersection(view).intersects(area)

func _process(_delta: float) -> void:
	if not AppState.authenticated or _main.full_map.visible or not _main.game_view.is_visible_in_tree() \
			or AppState.death.get("dead", false):
		reset()
		return
	var now := Time.get_ticks_msec()
	if not _live(_request, now): _request = {}
	for key: Variant in _results.keys():
		if not _live(_results[key], now): _results.erase(key)
	if _request.is_empty() and not _has_markers() and _results.is_empty():
		reset()
	else:
		show()
		queue_redraw()

func _draw() -> void:
	if not is_instance_valid(_main): return
	var camera: Camera3D = _main.gameplay_camera
	var view: Control = _main.viewport_container
	var extent := Vector2(_main.main_viewport.size)
	if not is_instance_valid(camera) or not camera.is_current() or extent.x <= 0 or extent.y <= 0: return
	var now := Time.get_ticks_msec()
	var still: bool = _main.campaign_scene.reduced_motion or not _main._effects_enabled
	if _has_markers():
		_draw_markers(camera, view, extent)
	var cues: Array = _results.values()
	if not _request.is_empty(): cues.push_back(_request)
	for cue: Dictionary in cues:
		if not _live(cue, now): continue
		var actor: ReplicatedActor3D = _main.actor_nodes[cue.id]
		var origin := actor.global_position
		if camera.is_position_behind(origin): continue
		var at := origin + Vector3.UP * maxf(0.15, actor.head_height() * 0.49)
		var center := view.position + camera.unproject_position(at) * view.size / extent
		if not view.get_rect().grow(-25.0).has_point(center): continue
		var foot := view.position + camera.unproject_position(origin) * view.size / extent
		var span := clampf(foot.distance_to(center) * 0.72 + 11, 16, 50)
		var t: float = 1.0 - float(cue.end - now) / float(cue.duration)
		match cue.kind:
			"aim", "lock":
				_brackets(center, span, 1.0 if still else t, cue.kind == "lock")
			_:
				if not still: _impact(center, t, cue.kind)

func _brackets(at: Vector2, radius: float, t: float, locked: bool) -> void:
	var ink := Color("bff4de") if locked else AMBER
	var offset := radius + (0.0 if locked else 12.0 * pow(maxf(0, 1 - t * 4), 2))
	for side in [-1, 1]:
		var tip := at + Vector2(side * offset, 0)
		var lines := PackedVector2Array([tip + Vector2(side * 7, -8), tip, tip + Vector2(side * 7, 8)])
		draw_polyline(lines, EDGE, 5, true)
		draw_polyline(lines, ink, 2.5, true)

func _draw_markers(camera: Camera3D, view: Control, extent: Vector2) -> void:
	var pixels := MapObject3D.screen_pixels_per_unit(camera)
	for id: int in AppState.creature_attackers:
		_draw_actor_markers(id, camera, pixels, view, extent)
	for id: int in AppState.ranked_creatures:
		if not AppState.creature_attackers.has(id):
			_draw_actor_markers(id, camera, pixels, view, extent)
	draw_set_transform(Vector2.ZERO)

func _draw_actor_markers(id: int, camera: Camera3D, pixels: float, view: Control, extent: Vector2) -> void:
	var actor := _actor(id)
	if actor == null or not actor.is_drawn() or not actor.is_visible_in_tree() or actor.is_queued_for_deletion():
		return
	var dto: Dictionary = AppState.actors.get(id, {})
	if dto.is_empty() or not dto.get("alive", true) or int(dto.get("health", 1)) <= 0:
		return
	var anchor := actor.overhead_focus_point()
	if camera.is_position_behind(anchor): return
	# Clear the outer edges, including any sideways mounted-target arrow.
	var panel := actor.overhead_target_rect(camera, pixels)
	var bounds := actor.combat_label_rect(camera, pixels)
	if AppState.creature_attackers.has(id):
		var point := camera.unproject_position(anchor)
		if panel.has_area():
			point.y = panel.end.y - 8.0 * actor.OVERHEAD_PIXEL * pixels
		if bounds.has_area():
			point.x = bounds.position.x
		point = view.position + point * view.size / extent
		if bounds.has_area(): point.x -= 8.0
		if view.get_rect().grow(-6).has_point(point):
			_marker(point, _diamond, ATTACKER)
	if panel.has_area() and AppState.ranked_creatures.has(id):
		var point := Vector2(bounds.end.x, panel.position.y + 10.0 * actor.OVERHEAD_PIXEL * pixels)
		point = view.position + point * view.size / extent + Vector2(10, 0)
		if view.get_rect().grow(-8).has_point(point):
			var rare: bool = AppState.ranked_creatures[id]
			_marker(point, _rare_star if rare else _sparkle, RankStyle.rank_colour(1, rare))

func _marker(point: Vector2, shape: PackedVector2Array, color: Color) -> void:
	draw_set_transform(point.round())
	draw_colored_polygon(shape, EDGE)
	draw_set_transform(point.round(), 0, Vector2(.75, .75))
	draw_colored_polygon(shape, color)

func _impact(at: Vector2, t: float, kind: String) -> void:
	var shade := DANGER if kind == "hurt" else AMBER
	if kind == "evade":
		for i in 2:
			var from := at + Vector2(-19 + 26 * t, i * 7 - 3)
			draw_line(from, from + Vector2(18, -6), Color("afdff8", 1 - t), 2.5, true)
		return
	for i in 7:
		var axis := Vector2.from_angle(0.6 + TAU * i / 7.0)
		var ray := 30.0 if i % 2 else 21.0
		var tip := at + axis * ray * (0.45 + 0.75 * t)
		var tail := at + axis * ray * (0.05 + 1.15 * t)
		draw_line(tail, tip, Color(shade, 1 - t), 3, true)
		draw_line(tail, tip.lerp(tail, .45), Color(Color.WHITE, 1 - t), 1.2, true)
