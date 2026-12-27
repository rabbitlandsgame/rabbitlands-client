extends RefCounted
## Small local gestures on visible actors. No new actors, paths, server
## commands, pose changes on portraits, or timers attached to distant NPCs.
const STEP := 0.32
const PER_STEP := 96
var _scan: Array = []
var _index := 0
var _remaining := 0.0
var _quiet_until := 0
var _gesture := {}

func reset() -> void:
	_scan = []
	_index = 0
	_quiet_until = 0
	_gesture = {}

static func activity(job: String, arrived: bool, turn: int) -> StringName:
	var title := job.to_lower()
	if "warden" in title or "guard" in title or "watch" in title:
		return &"emote_nod" if arrived else &"emote_agree"
	if "healer" in title or "priest" in title or "monk" in title:
		return &"emote_bow" if arrived else &"emote_meditate"
	if "clerk" in title or "storage" in title or "merchant" in title or "smith" in title \
			or "trader" in title or "keeper" in title or "supplier" in title:
		return &"emote_nod" if arrived else &"pickup"
	if "wayfinder" in title or "ferryman" in title or "guide" in title:
		return &"emote_greet" if arrived else &"emote_nod"
	return &"emote_greet" if arrived and turn % 3 == 0 else &"emote_agree" if turn % 2 else &"emote_nod"

func _finish(ui: Control, now: int, interrupt: bool) -> void:
	if _gesture.is_empty(): return
	var node: ReplicatedActor3D = ui.actor_nodes.get(_gesture.id)
	if not is_instance_valid(node) or node.is_queued_for_deletion() or not is_instance_valid(node.animation_player) \
			or node.get_instance_id() != _gesture.instance \
			or node.current_action != _gesture.action or node._cinematic_active:
		_gesture = {}
	elif interrupt or now >= _gesture.until or not node.animation_player.is_playing():
		_gesture = {}
		node.play_action(&"idle")

func update(ui: Control, delta: float) -> void:
	var now := Time.get_ticks_msec()
	var busy: bool = ui.character_intro.is_active() or ui.character_intro.pending \
		or ui.campaign_scene.is_active() or ui.campaign_scene.reduced_motion or ui.full_map.visible \
		or AppState.npc_dialogue.get("open", false) or AppState.combat_state.get("active", false) \
		or AppState.death.get("dead", false) or not AppState.authenticated
	_finish(ui, now, busy)
	_remaining -= delta
	if busy or _remaining > 0: return
	_remaining = STEP
	var me: ReplicatedActor3D = ui.actor_nodes.get(AppState.local_actor_id)
	if not is_instance_valid(me): return
	if _index >= _scan.size():
		_scan = ui.actor_nodes.keys()
		_index = 0
	var closest := INF
	var selected: ReplicatedActor3D
	var approaching := false
	for i in mini(PER_STEP, _scan.size() - _index):
		var id: int = _scan[_index]
		_index += 1
		var dto: Dictionary = AppState.actors.get(id, {})
		var kind := int(dto.get("kind", -1))
		if kind != 2 and kind != ReplicatedActor3D.CREATURE_ACTOR_KIND: continue
		if not AppState.actor_on_current_map(dto) or dto.get("in_combat", false) or not dto.get("alive", true): continue
		var node: ReplicatedActor3D = ui.actor_nodes.get(id)
		if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_drawn() \
				or not node.is_visible_in_tree() or node._cinematic_active or node._in_combat: continue
		var offset := me.global_position - node.global_position
		var d := offset.length_squared()
		if d > 121.0 or absf(offset.y) > 2.3: continue
		if kind == ReplicatedActor3D.CREATURE_ACTOR_KIND:
			if d < 49.0 and node._wild_motion != null and int(dto.get("name_colour", 0)) == 0:
				node._wild_motion.call("notice", node.to_local(me.global_position))
			continue
		if node._segment_duration > 0 or node.current_action != &"idle": continue
		if not _gesture.is_empty() or now < _quiet_until or d >= closest or node.resolver == null \
				or node.animation_player == null or node._occupation.is_empty() \
				or not ui.gameplay_camera.is_position_in_frustum(node.global_position + Vector3.UP): continue
		var near := d <= 18.0
		var last := int(node.get_meta(&"last_hello", -60000))
		var arrival := near and now - last >= 55000
		if now < int(node.get_meta(&"next_activity", 0)) and not arrival: continue
		closest = d
		selected = node
		approaching = arrival
	if selected == null: return
	var turn := int(selected.get_meta(&"activity_turn", selected.actor_id))
	selected.set_meta(&"activity_turn", turn + 1)
	selected.set_meta(&"next_activity", now + 18000 + (turn * 997) % 11000)
	if approaching: selected.set_meta(&"last_hello", now)
	var action := activity(selected._occupation, approaching, turn)
	if not selected.resolver.action_to_clip.has(String(action)): return
	var clip := selected.resolver.clip_for_action(action)
	if not selected.animation_player.has_animation(clip): return
	var length := selected.cinematic_action_duration(action)
	selected.play_action(action)
	if selected.current_action != action: return
	_gesture = {"id":selected.actor_id, "instance":selected.get_instance_id(), "action":action,
		"until":now + int(1000 * clampf(length, .4, 4.0))}
	_quiet_until = _gesture.until + 2600
