extends Node
## Reversible, per-view story staging. Only server snapshots authorize a scene;
## the camera, gestures, skip and transcript never complete a gameplay objective.
const DATA_PATH := "res://data/campaign/scenes.json"
const CART_DATA_PATH := "res://data/campaign/last_cart_scenes.json"
const RESCUE_DATA_PATH := "res://data/campaign/rescue_scenes.json"
const SHELVES_DATA_PATH := "res://data/campaign/shelves_scenes.json"
const CONTRACTS_DATA_PATH := "res://data/campaign/contracts_scenes.json"
const Dialogue := preload("res://src/ui/campaign_dialogue.gd")
const Choice := preload("res://src/ui/campaign_choice.gd")
const WAIT_LIMIT := 45.0
const MAX_DURATION := 120.0

signal presentation_finished(token: String, reason: String)
signal replay_finished(token: String, reason: String)
signal choice_requested(option_id: String)
signal inspection_requested(action: String)
signal transcript_changed(text: String)
signal event_requested(event_id: String)

var reduced_motion := false
var auto_dialogue := false
var playing := false
var pending := false
var elapsed := 0.0
var _wait_elapsed := 0.0
var _actor_wait_elapsed := 0.0
var _token := ""
var _map := ""
var _run := ""
var _scene_id := ""
var _event_emitted: Dictionary = {}
var _variant := ""
var _definition: Dictionary = {}
var _handled: Dictionary = {}
var _failed: Dictionary = {}
var _interactive_requested_identity := ""
var _actors: Dictionary = {}
var _posts: Dictionary = {}
var _visibility_posts: Dictionary = {}
# Only exact departed cast nodes are hidden through an acknowledged handoff.
# Their next native movement/identity or lifecycle change releases the lease.
var _handoff_hidden: Dictionary = {}
var _entry_hidden: Dictionary = {}
var _portrait_only_roles: Dictionary = {}
var _staged_actor_roles: Dictionary = {}
var _rig: Node3D
var _camera: Camera3D
var _saved: Dictionary = {}
# A held conversation may adopt another film's shot. Keep the original player
# orbit separately until the whole connected sequence gives back control.
var _player_camera: Dictionary = {}
var _player_actor: WeakRef
var _origin := Vector3.ZERO
var _saved_focus: WeakRef
var _layer: CanvasLayer
var _screen: Control
var _feed: TextureRect
var _title: Label
var _caption: Label
var _dialogue: PanelContainer
var _bottom: PanelContainer
var _choice_dialog: PanelContainer
var _choice_scroll: ScrollContainer
var _choice_state: Dictionary = {}
var _choice_revealed := false
var _choice_waiting := false
var _choice_completed := false
var _choice_review := false
var _choice_pending_at := -1
var _choice_error := ""
var _choice_wait_reason := ""
var _seeking_decision := false
var _inspection_state: Dictionary = {}
var _inspection_sent := false
var _inspection_active := false
var _inspection_pending_at := -1
var _inspection_error := ""
var _protagonist_name := "You"
var _cart_state: Dictionary = {}
var _inspection_retry: Button
var _margin: MarginContainer
var _actions: HFlowContainer
var _account: Button
var _line_continue: Button
var _auto: CheckButton
var _line_holding := false
var _line_gate := -1.0
var _line_released: Dictionary = {}
var _line_binding: Callable
var _playback_generation := 0
var _line_offer_to := -1.0
var _line_advance_pending := false
var _camera_entry_elapsed := 0.0
var _skip: Button
var _reduced: CheckButton
var _transcript: AcceptDialog
var _transcript_text: RichTextLabel
var _last_transcript := ""
var _definitions: Dictionary = {}
var _anchors: Dictionary = {}
var _adapter: CoordinateAdapter
var _surface_sample: Callable
var _ambient_actor: Node3D
var _ambient_post := Transform3D.IDENTITY
var _ambient_elapsed := 0.0
var _cart_ambient: Dictionary = {}
var _ack_identity := ""
var _ack_requested := false
var _view_focus: Node3D
var _replay_requested_identity := ""
var _replaying := false
var _replay_bindings: Dictionary = {}
var _replay_nodes: Dictionary = {}
var _replay_actor_factory: Callable
var _cast_cache_identity := ""
var _cast_templates: Dictionary = {}
var _replay_visuals: Dictionary = {}
var _replay_stage: Node3D
var _live_corpse_id := -1
var _local_actor: WeakRef
var _local_start := Vector3.ZERO
var _returning := false
var _return_elapsed := 0.0
var _return_duration := 0.0
var _return_reason := ""
var _last_return_reason := ""
var _last_playback_replay := false
var _return_start: Dictionary = {}
var _exit_fade: Dictionary = {}
var _exit_fade_layer: CanvasLayer
var _exit_black: ColorRect
var _exit_fade_committing := false
var _reduced_view: Dictionary = {}
var _reduced_origin := Vector3.ZERO
var _resume_view: Dictionary = {}
var _resume_at := 0.0
var _resume_seconds := 0.0
var _scene_handoff: Dictionary = {}

func _ready() -> void:
	var config := ConfigFile.new()
	if config.load("user://campaign_presentation.cfg") == OK:
		reduced_motion = bool(config.get_value("presentation", "reduced_motion", false))
		auto_dialogue = bool(config.get_value("presentation", "auto_dialogue", false))

static func scene_definitions() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	var definitions: Dictionary = data.get("scenes", {}) if data is Dictionary else {}
	if FileAccess.file_exists(CART_DATA_PATH):
		var cart: Variant = JSON.parse_string(FileAccess.get_file_as_string(CART_DATA_PATH))
		if cart is Dictionary: definitions.merge(cart.get("scenes", {}), false)
	if FileAccess.file_exists(RESCUE_DATA_PATH):
		var rescue: Variant = JSON.parse_string(FileAccess.get_file_as_string(RESCUE_DATA_PATH))
		if rescue is Dictionary: definitions.merge(rescue.get("scenes", {}), false)
	if FileAccess.file_exists(SHELVES_DATA_PATH):
		var shelves: Variant = JSON.parse_string(FileAccess.get_file_as_string(SHELVES_DATA_PATH))
		if shelves is Dictionary: definitions.merge(shelves.get("scenes", {}), false)
	if FileAccess.file_exists(CONTRACTS_DATA_PATH):
		var contracts: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONTRACTS_DATA_PATH))
		if contracts is Dictionary: definitions.merge(contracts.get("scenes",{}),false)
	return definitions

func event_context() -> Dictionary:
	return {"run_id":_run, "token":_token, "id":_scene_id}

func configure_replay_actor_factory(factory: Callable) -> void:
	_replay_actor_factory = factory

func _cast_identity(snapshot: Dictionary) -> String:
	if not bool(snapshot.get("active", false)) or str(snapshot.get("kind", "")) != "rescue": return ""
	return str(snapshot.get("run_id", "")) + ":" + str(snapshot.get("map", ""))

func remember_replay_cast(snapshot: Dictionary, authoritative_actors: Dictionary) -> void:
	var identity := _cast_identity(snapshot)
	if identity != _cast_cache_identity:
		_clear_replay_cast()
		_cast_cache_identity = identity
	if identity.is_empty(): return
	_live_corpse_id = -1
	var scene: Dictionary = snapshot.get("scene", {})
	var raw: Dictionary = scene.get("actors", snapshot.get("actors", {}))
	for role: String in raw:
		var id := int(raw[role])
		var dto: Variant = authoritative_actors.get(id)
		if dto is Dictionary:
			_cast_templates[role] = {"actor_id":id,"dto":dto.duplicate(true)}
			if role == "goblin_boss" and int(dto.get("health", 1)) == 0 \
					and bool((dto.get("death_presentation", {}) as Dictionary).get("hold_for_scene", false)):
				_live_corpse_id = id
	var corpse: Variant = scene.get("corpse_template")
	if corpse is Dictionary and raw.has("goblin_boss") \
			and int(corpse.get("actor_id", -1)) == int(raw.goblin_boss) \
			and int(corpse.get("health", 1)) == 0:
		_cast_templates.goblin_boss = {"actor_id":int(corpse.actor_id),"dto":corpse.duplicate(true)}
		_live_corpse_id = -1
		var present: Variant = authoritative_actors.get(int(corpse.actor_id))
		if present is Dictionary and int(present.get("health", 1)) == 0 \
				and int(present.get("actor_type", -1)) == int(corpse.get("actor_type", -2)) \
				and int(present.get("kind", -1)) == int(corpse.get("kind", -2)) \
				and bool((present.get("death_presentation", {}) as Dictionary).get("hold_for_scene", false)):
			_live_corpse_id = int(corpse.actor_id)

func _clear_replay_cast() -> void:
	_cast_templates.clear()
	_replay_visuals.clear()
	if is_instance_valid(_replay_stage): _replay_stage.queue_free()
	_replay_stage = null
	_cast_cache_identity = ""
	_live_corpse_id = -1

func _replay_view_nodes(snapshot: Dictionary, live_nodes: Dictionary) -> Dictionary:
	if _cast_cache_identity.is_empty() or _cast_cache_identity != _cast_identity(snapshot): return live_nodes
	var view := live_nodes.duplicate()
	var raw: Dictionary = (snapshot.get("scene", {}) as Dictionary).get("actors", snapshot.get("actors", {}))
	for role: String in _definition.get("cast_roles", []):
		if not _cast_templates.has(role): continue
		var row: Dictionary = _cast_templates[role]
		var id := int(row.actor_id)
		if raw.has(role) and is_instance_valid(live_nodes.get(int(raw[role]))):
			if role != "goblin_boss" or int(row.dto.get("health", 1)) > 0 or _live_corpse_id == id: continue
		if not _replaying:
			# The camera can return to a defeated boss outside creature interest.
			# Only that explicitly authorized, already-dead role is reconstructed.
			if role != "goblin_boss" or not raw.has(role) or int(raw[role]) != id \
					or int(row.dto.get("health", 1)) > 0 \
					or _scene_id not in ["measure.rescue.captive", "measure.rescue.shadow"]: continue
		var visual: Variant = _replay_visuals.get(id)
		if not is_instance_valid(visual) and _replay_actor_factory.is_valid():
			if not is_instance_valid(_replay_stage):
				_replay_stage = Node3D.new()
				_replay_stage.name = "CampaignReplayCast"
				add_child(_replay_stage)
				_replay_stage.top_level = true
			visual = _replay_actor_factory.call(row.dto.duplicate(true), _replay_stage, _adapter, _surface_sample)
			if visual is Node3D and is_instance_valid(visual): _replay_visuals[id] = visual
		if visual is Node3D and is_instance_valid(visual):
			visual.process_mode = Node.PROCESS_MODE_INHERIT
			visual.show()
			view[id] = visual
	return view

func _beat_matches(beat: Dictionary) -> bool:
	if bool(beat.get("replay_only", false)) and not _replaying: return false
	var excluded: Variant = beat.get("unless_variant", "")
	if (excluded is String and not excluded.is_empty() and excluded == _variant) \
			or (excluded is Array and _variant in excluded): return false
	var condition: Variant = beat.get("when", "")
	var branch := str(_choice_state.get("selected", ""))
	if branch.is_empty(): branch = _variant
	if condition is Array: return branch in condition
	return condition == "" or condition == branch

func presentation_state() -> Dictionary:
	var events: Array = []
	if playing and not _returning:
		for event: Dictionary in _definition.get("events", []):
			if _beat_matches(event) and elapsed >= float(event.get("at", 0.0)) \
					and elapsed <= float(event.get("until", _duration())): events.append(event.duplicate(true))
	var handoff_fade := false
	if not _replaying and not _last_playback_replay \
			and (playing or _returning or _last_return_reason in ["finished", "skipped"]):
		for event: Dictionary in _definition.get("events", []):
			if str(event.get("type", "")) == "fade" and bool(event.get("handoff", false)) \
					and _beat_matches(event) and (elapsed >= float(event.get("at", 0.0)) \
					or _returning or (not playing and _last_return_reason in ["finished", "skipped"])):
				handoff_fade = true
	return {"id":_scene_id,"run_id":_run,"token":_token,"elapsed":elapsed,"playing":playing,
		"returning":_returning,"replaying":_replaying,"events":events,"variant":_variant,
		"choice":_choice_state.duplicate(true),"actors":_actors.duplicate(),"pending":pending,
		"handoff_fade":handoff_fade,"return_reason":_return_reason if _returning else _last_return_reason}

func _request_scene_events() -> void:
	if not playing or _returning or _replaying: return
	for event: Dictionary in presentation_state().events:
		var id := str(event.get("id", ""))
		if bool(event.get("request", false)) and not id.is_empty() and not _event_emitted.has(id):
			_event_emitted[id] = true
			event_requested.emit(id)

static func map_key(value: String) -> String:
	return EloriaProtocol.map_id_from_reference(value)

func configure(view: SubViewport = null) -> void:
	if _layer != null:
		if view != null:
			_feed.texture = view.get_texture()
		return
	_layer = CanvasLayer.new()
	_layer.name = "CampaignPresentation"
	_layer.layer = 119
	add_child(_layer)
	_screen = Control.new()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(_screen)
	_feed = TextureRect.new()
	_feed.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_feed.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_feed.stretch_mode = TextureRect.STRETCH_SCALE
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if view != null:
		_feed.texture = view.get_texture()
	_screen.add_child(_feed)
	var top := PanelContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 66
	_screen.add_child(top)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 23)
	top.add_child(_title)
	var bottom := PanelContainer.new()
	_bottom = bottom
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -182
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_screen.add_child(bottom)
	var margin := MarginContainer.new()
	_margin = margin
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	bottom.add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	_dialogue = Dialogue.new()
	_dialogue.reduced_motion = reduced_motion
	column.add_child(_dialogue)
	_caption = _dialogue.body_label
	var actions := HFlowContainer.new()
	_actions = actions
	actions.add_theme_constant_override("h_separation", 14)
	actions.add_theme_constant_override("v_separation", 6)
	column.add_child(actions)
	actions.minimum_size_changed.connect(_layout_presentation)
	_skip = Button.new()
	_skip.text = "Return to play · Esc"
	_skip.pressed.connect(skip)
	actions.add_child(_skip)
	_account = Button.new()
	_account.text = "Read scene account"
	_account.pressed.connect(show_transcript)
	actions.add_child(_account)
	_reduced = CheckButton.new()
	_reduced.text = "Reduced camera motion"
	_reduced.button_pressed = reduced_motion
	_reduced.toggled.connect(set_reduced_motion)
	actions.add_child(_reduced)
	_inspection_retry = Button.new()
	_inspection_retry.text = "Retry inspection"
	_inspection_retry.pressed.connect(_request_inspection)
	actions.add_child(_inspection_retry)
	_inspection_retry.hide()
	_line_continue = Button.new()
	_line_continue.name = "ContinueDialogue"
	_line_continue.text = "Continue"
	actions.add_child(_line_continue)
	_line_continue.hide()
	_auto = CheckButton.new()
	_auto.text = "Auto dialogue"
	_auto.tooltip_text = "Advance dialogue automatically. Turn this off to pause at each line and use Continue."
	_auto.button_pressed = auto_dialogue
	_auto.toggled.connect(set_auto_dialogue)
	actions.add_child(_auto)
	_auto.hide()
	_transcript = AcceptDialog.new()
	_transcript.title = "Scene account"
	_transcript.dialog_text = ""
	_transcript.min_size = Vector2i(360, 220)
	_transcript.size = Vector2i(680, 400)
	add_child(_transcript)
	_transcript_text = RichTextLabel.new()
	_transcript_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_transcript_text.offset_left = 16
	_transcript_text.offset_right = -16
	_transcript_text.offset_top = 12
	_transcript_text.offset_bottom = -52
	_transcript_text.selection_enabled = true
	_transcript_text.bbcode_enabled = false
	_transcript.add_child(_transcript_text)
	_choice_dialog = Choice.new()
	_choice_dialog.set_embedded(true)
	_choice_scroll = _dialogue.content_slot
	_choice_dialog.option_selected.connect(_on_choice_option)
	_choice_dialog.continue_requested.connect(_on_choice_continue)
	_choice_dialog.minimum_size_changed.connect(_layout_presentation)
	# Keep ownership even for old snapshots without a choice. The dialogue
	# retains the embedded control while switching back to ordinary speech.
	_dialogue.set_content("You", _choice_dialog)
	_dialogue.set_line("", "")
	get_viewport().size_changed.connect(_layout_presentation)
	_layout_presentation()
	_layer.hide()

func _layout_presentation() -> void:
	if not is_instance_valid(_bottom):
		return
	var area := get_viewport().get_visible_rect().size
	var compact := area.x < 900.0 or area.y < 550.0
	var padding := 8 if compact else 16
	for side: String in ["left", "right", "top", "bottom"]:
		_margin.add_theme_constant_override("margin_" + side, padding)
	var height := clampf(area.y * 0.30, 176.0, 242.0)
	_bottom.offset_top = -height
	_dialogue.fit_width(maxf(160.0, area.x - padding * 2.0))
	_skip.text = ("Return now · Esc" if _returning else "Return · Esc") if compact \
		else ("Return now · Esc" if _returning else "Return to play · Esc")
	_account.text = "Scene account" if compact else "Read scene account"
	_reduced.text = "Reduced motion" if compact else "Reduced camera motion"
	_auto.text = "Auto" if compact else "Auto dialogue"
	_actions.add_theme_constant_override("h_separation", 8 if compact else 14)
	for control: Control in [_skip, _account, _reduced, _inspection_retry, _line_continue, _auto]:
		control.add_theme_font_size_override("font_size", 14 if compact else 16)
	var column := _actions.get_parent() as VBoxContainer
	var overhead := padding * 2.0 + _bottom.get_theme_stylebox("panel").get_minimum_size().y \
		+ column.get_theme_constant("separation") + _actions.get_combined_minimum_size().y
	_dialogue.fit_height(height - overhead)

func blocks_input() -> bool:
	return playing or not _scene_handoff.is_empty()

func is_active() -> bool:
	return pending or playing or not _scene_handoff.is_empty()

func is_replaying() -> bool:
	return _replaying

func uses_replay_cast() -> bool:
	return _replaying or not _replay_requested_identity.is_empty()

func is_dialogue_waiting() -> bool:
	return playing and not _returning and _line_holding

func cart_accident_progress() -> float:
	var interval: Array = _definition.get("cart_accident", [])
	if not playing or _returning or interval.size() != 2: return -1.0
	return clampf((elapsed - float(interval[0])) / maxf(0.001, float(interval[1]) - float(interval[0])), 0.0, 1.0)

func _scene_bindings(scene: Dictionary, snapshot: Dictionary) -> Dictionary:
	var raw: Dictionary = (scene.get("actors", snapshot.get("actors", {})) as Dictionary).duplicate()
	if _replaying and _cast_cache_identity == _cast_identity(snapshot):
		for role: String in _cast_templates:
			if not raw.has(role): raw[role] = _cast_templates[role].actor_id
	if not _definition.has("cast_roles"): return raw
	var chosen: Dictionary = {}
	for role: String in _definition.cast_roles:
		if raw.has(role): chosen[role] = raw[role]
	return chosen

func _line_identity(at: float) -> String:
	return _run + "|" + _token + "|" + str(_playback_generation) + "|" + str(at)

func _on_line_continue(identity: String) -> void:
	if not playing or _returning or _choice_waiting or _line_advance_pending \
			or _line_offer_to < 0.0 or identity != _line_identity(_line_offer_to): return
	var target := _line_offer_to
	_line_released[str(target)] = true
	_line_holding = false
	_line_advance_pending = true
	_line_continue.hide()
	if target >= _duration():
		_return_to_play("finished")
		return
	# Skipping speech cannot supply the server's inspection proof or decision.
	if _has_inspection() and not _replaying and str(_inspection_state.get("status", "")) != "complete":
		target = minf(target, float(_definition.get("inspection_wait_at", 24.0)))
	if _has_choice() and not _choice_completed:
		target = minf(target, float(_definition.get("choice_at", _duration())))
	elapsed = target
	_skip.grab_focus()

func continue_dialogue() -> bool:
	if not playing or _returning or _choice_waiting or _line_advance_pending or _line_offer_to < 0.0: return false
	_on_line_continue(_line_identity(_line_offer_to))
	return true

func _offer_line_continue() -> void:
	if not playing or _returning or _choice_waiting or _caption.text.is_empty() \
			or (_definition.get("dialogue_holds", []) as Array).is_empty() \
			or (_has_inspection() and not _replaying \
				and elapsed >= float(_definition.get("inspection_wait_at", 24.0)) \
				and str(_inspection_state.get("status", "")) != "complete"):
		_line_offer_to = -1.0
		_line_continue.hide()
		return
	var target := _line_gate if _line_holding else _duration()
	if not _line_holding:
		for line: Dictionary in _definition.get("lines", []):
			if not _beat_matches(line): continue
			var at := float(line.get("at", 0.0))
			if at > elapsed + 0.0001: target = minf(target, at)
		if _has_choice() and not _choice_completed:
			target = minf(target, float(_definition.get("choice_at", _duration())))
		if _choice_completed and elapsed < float(_definition.get("choice_response_until", 0.0)):
			target = minf(target, float(_definition.get("choice_response_until", _duration())))
	if not is_equal_approx(target, _line_offer_to) or not _line_binding.is_valid():
		if _line_binding.is_valid() and _line_continue.pressed.is_connected(_line_binding):
			_line_continue.pressed.disconnect(_line_binding)
		_line_offer_to = target
		_line_binding = _on_line_continue.bind(_line_identity(target))
		_line_continue.pressed.connect(_line_binding)
	_line_continue.show()

func set_auto_dialogue(value: bool, persist := true) -> void:
	auto_dialogue = value
	if is_instance_valid(_auto): _auto.set_pressed_no_signal(value)
	if value and _line_holding: continue_dialogue()
	if persist:
		var config := ConfigFile.new()
		config.load("user://campaign_presentation.cfg")
		config.set_value("presentation", "auto_dialogue", value)
		config.save("user://campaign_presentation.cfg")

func _hold_dialogue(next_elapsed: float) -> bool:
	if auto_dialogue:
		for value: Variant in _definition.get("dialogue_holds", []):
			if float(value) <= next_elapsed: _line_released[str(float(value))] = true
		return false
	if _line_holding: return true
	for value: Variant in _definition.get("dialogue_holds", []):
		var at := float(value)
		if _line_released.has(str(at)) or at < 0.0 or at > _duration(): continue
		if next_elapsed < at: break
		_line_gate = at
		elapsed = maxf(0.0, at - 0.001)
		_line_holding = true
		_line_continue.grab_focus()
		return true
	return false

func choice_context() -> Dictionary:
	return {"run_id": _run, "token": _token, "id": str(_choice_state.get("id", "")), "waiting": _choice_waiting and playing and not _returning}

func inspection_context() -> Dictionary:
	return {"run_id": _run, "token": _token, "id": str(_inspection_state.get("id", "")),
		"waiting": playing and not _returning and _inspection_sent and str(_inspection_state.get("status", "")) != "complete"}

func inspection_send_failed() -> void:
	_inspection_pending_at = -1
	if is_instance_valid(_inspection_retry):
		_inspection_retry.text = "Retry family rescue" if str(_inspection_state.get("id", "")) == "rescue_family" else "Retry inspection"
		_inspection_retry.disabled = not bool(_inspection_state.get("can_start", false))
		_inspection_retry.show()
	if str(_inspection_state.get("id", "")) == "rescue_family":
		_inspection_error = "The family's path is blocked. Retry the rescue, or return to play to clear the way." \
			if bool(_inspection_state.get("can_start", false)) else \
			"The family cannot continue yet. Return to play to help clear the way; the story owner can retry when ready."
		return
	var subject := "cart" if str(_inspection_state.get("id", "")) == "cart_assessment" else "landing"
	_inspection_error = "The inspection has not been confirmed. Retry, or return to play and inspect the %s." % subject

func _has_inspection() -> bool:
	return not _inspection_state.is_empty() \
		and str(_definition.get("inspection_id", "")) == str(_inspection_state.get("id", "")) \
		and EloriaProtocol.campaign_scene_inspection_valid(_inspection_state)

func _request_inspection() -> void:
	if not playing or _returning or _replaying or not _has_inspection() \
			or not bool(_inspection_state.get("can_start", false)) \
			or str(_inspection_state.get("status", "")) == "complete": return
	_inspection_sent = true
	_inspection_active = true
	_inspection_pending_at = Time.get_ticks_msec()
	_inspection_error = ""
	_inspection_retry.hide()
	inspection_requested.emit("start")

func _stop_inspection() -> void:
	if _inspection_active and not _replaying and str(_inspection_state.get("status", "")) != "complete":
		inspection_requested.emit("cancel")
	_inspection_active = false
	_inspection_pending_at = -1

func choice_send_failed() -> void:
	_choice_pending_at = -1
	_choice_error = "Your choice has not been confirmed. Try again, or return to play."
	if is_instance_valid(_choice_dialog):
		_choice_dialog.release_pending(_choice_error)

func _choice_token() -> String:
	return _run + "|" + _token + "|" + str(_playback_generation) + "|" + str(_choice_state.get("id", ""))

func _has_choice() -> bool:
	return not _choice_state.is_empty() and str(_definition.get("choice_id", "")) == str(_choice_state.get("id", "")) \
		and EloriaProtocol.campaign_scene_choice_valid(_choice_state)

func _owner_wait_reason(snapshot: Dictionary) -> String:
	if _choice_state.is_empty() or bool(_choice_state.get("owner_is_you", false)): return ""
	var owner := str(_choice_state.get("owner", "the story owner"))
	var party: Dictionary = snapshot.get("party", {})
	if bool(party.get("waiting_for_owner", false)):
		return "Waiting for %s to return before choosing for the party." % owner
	for member: Dictionary in party.get("members", []):
		if str(member.get("role", "")) != "owner" and str(member.get("name", "")) != owner: continue
		if member.has("present") and not bool(member.present):
			return "Waiting for %s to rejoin the conversation before choosing for the party." % owner \
				if bool(member.get("online", false)) else "Waiting for %s to return before choosing for the party." % owner
	return ""

func _show_choice() -> void:
	var payload := _choice_state.duplicate(true)
	payload.token = _choice_token()
	payload.error = _choice_error
	payload.waiting_reason = _choice_wait_reason
	_choice_dialog.apply_choice(payload, _choice_review)
	_dialogue.set_content(_protagonist_name, _choice_dialog,
		_actors.get(str(_definition.get("choice_actor", "protagonist"))) as Node3D)
	_layout_presentation()

func _on_choice_option(option_id: String, token: String) -> void:
	if not playing or _returning or not _choice_waiting or _choice_review or _replaying \
			or token != _choice_token() or _choice_pending_at >= 0 or not _has_choice() \
			or not str(_choice_state.get("selected", "")).is_empty() \
			or not bool(_choice_state.get("can_choose", false)) or not bool(_choice_state.get("owner_is_you", false)):
		return
	var offered := false
	for option: Dictionary in _choice_state.options:
		if str(option.id) == option_id: offered = true
	if not offered: return
	_choice_error = ""
	_choice_pending_at = Time.get_ticks_msec()
	choice_requested.emit(option_id)

func _on_choice_continue(token: String) -> void:
	if not playing or not _choice_waiting or not _choice_review or token != _choice_token(): return
	_finish_choice()

func _finish_choice() -> void:
	_choice_waiting = false
	_choice_completed = true
	_choice_pending_at = -1
	_choice_dialog.reset()
	_layout_presentation()

func can_replay(snapshot: Dictionary, current_map: String) -> bool:
	return _replay_requested_identity.is_empty() and _interactive_requested_identity.is_empty() \
		and _replay_allowed(snapshot, current_map)

func needs_retry(snapshot: Dictionary) -> bool:
	return _failed.has(str(snapshot.get("run_id", "")) + ":" \
		+ str((snapshot.get("scene", {}) as Dictionary).get("token", "")))

## Crowd promotion must finish before the establishing shot. Keep the live
## cast's bodies through the conversation even when the camera leaves them.
func live_actor_ids(snapshot: Dictionary, current_map: String) -> Array[int]:
	var ids: Array[int] = []
	if _replaying or not bool(snapshot.get("active", false)) \
			or map_key(str(snapshot.get("map", ""))) != map_key(current_map): return ids
	var scene: Dictionary = snapshot.get("scene", {})
	var identity := str(snapshot.get("run_id", "")) + ":" + str(scene.get("token", ""))
	if str(scene.get("token", "")).is_empty() or \
			((_handled.has(identity) or _failed.has(identity)) and not is_active() \
			and _interactive_requested_identity != identity): return ids
	if _definitions.is_empty(): _definitions = scene_definitions()
	var definition: Dictionary = _definitions.get(str(scene.get("id", "")), {})
	if definition.is_empty(): return ids
	var bindings: Dictionary = scene.get("actors", snapshot.get("actors", {}))
	for role: String in bindings:
		if definition.has("cast_roles") and role not in definition.cast_roles: continue
		var id := int(bindings[role])
		if id >= 0 and id not in ids: ids.append(id)
	return ids

func _body_ready(value: Variant) -> bool:
	return is_instance_valid(value) and value is Node3D \
		and (not value.has_method("is_model_deferred") or not bool(value.call("is_model_deferred")))

func _entry_reveal_context(snapshot: Dictionary, current_map: String) -> Dictionary:
	if not bool(snapshot.get("active", false)) or map_key(str(snapshot.get("map", ""))) != map_key(current_map):
		return {}
	var scene: Dictionary = snapshot.get("scene", {})
	var token := str(scene.get("token", ""))
	var identity := str(snapshot.get("run_id", "")) + ":" + token
	if token.is_empty() or not bool(scene.get("requires_ack", false)) \
			or (_replaying and _run + ":" + _token == identity) \
			or _replay_requested_identity == identity:
		return {}
	if playing and _run + ":" + _token == identity:
		return {}
	if (_handled.has(identity) or _failed.has(identity)) and _interactive_requested_identity != identity:
		return {}
	if _definitions.is_empty(): _definitions = scene_definitions()
	var definition: Dictionary = _definitions.get(str(scene.get("id", "")), {})
	var roles: Array = definition.get("reveal_on_start", [])
	if roles.is_empty(): return {}
	return {"identity":identity,"roles":roles,"bindings":scene.get("actors",snapshot.get("actors",{}))}

## New staged NPCs can arrive before the required cast or terrain is ready.
## Keep their exact nodes out of gameplay rendering/picking until the film starts.
func prepare_actor_visibility(snapshot: Dictionary, actor: Node3D, actor_id: int, current_map: String) -> void:
	var context := _entry_reveal_context(snapshot, current_map)
	var wanted := false
	for role: String in context.get("roles", []):
		if int((context.bindings as Dictionary).get(role, -1)) == actor_id:
			wanted = true
			break
	var key := actor.get_instance_id()
	if _entry_hidden.has(key) and (not wanted or _entry_hidden[key].identity != context.identity):
		_release_entry_visibility(key)
	if not wanted: return
	if not _entry_hidden.has(key):
		var lease := {"actor":weakref(actor),"actor_id":actor_id,"identity":context.identity,"visible":actor.visible}
		if actor is CollisionObject3D: lease["collision_layer"] = actor.collision_layer
		_entry_hidden[key] = lease
	actor.hide()
	if actor is CollisionObject3D: actor.collision_layer = 0

func _release_entry_visibility(key := 0, identity := "") -> void:
	for held_key: int in _entry_hidden.keys():
		if key != 0 and held_key != key: continue
		var lease: Dictionary = _entry_hidden[held_key]
		if not identity.is_empty() and str(lease.identity) != identity: continue
		var actor := (lease.actor as WeakRef).get_ref() as Node3D
		if is_instance_valid(actor) and not actor.is_queued_for_deletion():
			actor.visible = bool(lease.visible)
			if actor is CollisionObject3D: actor.collision_layer = int(lease.collision_layer)
		_entry_hidden.erase(held_key)

func _update_entry_visibility(snapshot: Dictionary, nodes: Dictionary, current_map: String) -> void:
	var context := _entry_reveal_context(snapshot, current_map)
	for key: int in _entry_hidden.keys():
		var lease: Dictionary = _entry_hidden[key]
		if context.is_empty() or context.identity != lease.identity \
				or nodes.get(int(lease.actor_id)) != (lease.actor as WeakRef).get_ref():
			_release_entry_visibility(key)
	for role: String in context.get("roles", []):
		var id := int((context.bindings as Dictionary).get(role, -1))
		var actor := nodes.get(id) as Node3D
		if is_instance_valid(actor): prepare_actor_visibility(snapshot, actor, id, current_map)

## Retry an interrupted first viewing, or reopen an unanswered conversation.
## This remains native play: choices and completion still go to the server.
func request_interactive(snapshot: Dictionary, current_map: String) -> bool:
	if is_active() or not bool(snapshot.get("active", false)) \
			or map_key(current_map).is_empty() \
			or map_key(str(snapshot.get("map", ""))) != map_key(current_map): return false
	var scene: Dictionary = snapshot.get("scene", {})
	var identity := str(snapshot.get("run_id", "")) + ":" + str(scene.get("token", ""))
	if str(snapshot.get("run_id", "")).is_empty() or str(scene.get("token", "")).is_empty(): return false
	if _definitions.is_empty(): _definitions = scene_definitions()
	if not _definitions.has(str(scene.get("id", ""))): return false
	var choice: Dictionary = scene.get("choice", {})
	var unanswered := EloriaProtocol.campaign_scene_choice_valid(choice) and not choice.is_empty() \
		and bool(choice.get("can_choose", false)) and str(choice.get("selected", "")).is_empty()
	if not _failed.has(identity) and not unanswered: return false
	_interactive_requested_identity = identity
	_replay_requested_identity = ""
	return true

func _replay_allowed(snapshot: Dictionary, current_map: String) -> bool:
	if is_active() or not bool(snapshot.get("active", false)):
		return false
	var here := map_key(current_map)
	if here.is_empty() or map_key(str(snapshot.get("map", ""))) != here:
		return false
	var scene: Dictionary = snapshot.get("scene", {})
	var token := str(scene.get("token", ""))
	var run := str(snapshot.get("run_id", ""))
	var identity := run + ":" + token
	if run.is_empty() or token.is_empty() or not (_handled.has(identity) or _failed.has(identity)):
		return false
	if _definitions.is_empty():
		_definitions = scene_definitions()
	if not _definitions.has(str(scene.get("id", ""))):
		return false
	if str(snapshot.get("kind", "")) == "lamps" \
			and str(scene.get("id", "")) in ["measure.lamps.admission", "measure.lamps.resolved"] \
			and not bool((snapshot.get("lamps", {}) as Dictionary).get("evidence_secure", false)):
		return false
	# A replay cannot stand in for an outstanding first viewing or rejoin ack.
	return _failed.has(identity) or not bool(scene.get("requires_ack", false)) or \
		(_ack_identity == identity + ":" + str(scene.get("ack_revision", 0)) and _ack_requested)

func request_replay(snapshot: Dictionary, current_map: String) -> bool:
	if not can_replay(snapshot, current_map):
		return false
	var identity := str(snapshot.get("run_id", "")) + ":" + str(snapshot.scene.token)
	if _failed.has(identity): return request_interactive(snapshot, current_map)
	_replay_requested_identity = str(snapshot.get("run_id", "")) + ":" + str(snapshot.scene.token)
	return true

func work_readouts_visible() -> bool:
	if not playing:
		return true
	var shown := bool(_definition.get("show_readouts", false))
	for shot: Dictionary in _definition.get("shots", []):
		if float(shot.get("t", 0)) > (0.0 if reduced_motion else elapsed):
			break
		if shot.has("readouts"):
			shown = bool(shot.readouts)
	return shown

func occlusion_focus() -> Node3D:
	return _view_focus if playing else null

func transcript_text() -> String:
	return _last_transcript

func show_transcript() -> void:
	configure()
	_transcript_text.text = _last_transcript if not _last_transcript.is_empty() else "No scene has played yet."
	var viewport_size := get_viewport().get_visible_rect().size
	_transcript.popup_centered(Vector2i(mini(680, int(viewport_size.x * 0.9)),
		mini(400, int(viewport_size.y * 0.8))))

func set_reduced_motion(value: bool, persist := true) -> void:
	if playing and value != reduced_motion and _camera_handoff():
		if value:
			_reduced_view = _capture_camera()
			_reduced_origin = _local_position()
		else:
			_resume_view = _capture_camera()
			_resume_at = elapsed
			_resume_seconds = minf(1.0, maxf(0.05, _duration() - elapsed))
	reduced_motion = value
	if is_instance_valid(_dialogue):
		_dialogue.reduced_motion = value
	if _returning and value:
		cancel(_return_reason)
	if is_instance_valid(_reduced):
		_reduced.set_pressed_no_signal(value)
	if persist:
		var config := ConfigFile.new()
		config.load("user://campaign_presentation.cfg")
		config.set_value("presentation", "reduced_motion", value)
		config.save("user://campaign_presentation.cfg")

func update(delta: float, snapshot: Dictionary, rig: Node3D, actor_nodes: Dictionary,
		local_actor_id: int, current_map: String, world_ready := true,
		coordinate_adapter: CoordinateAdapter = null, surface_sample := Callable()) -> void:
	# Native replacement can precede the interruption snapshot. The old body
	# may still be parked alive, but camera restoration must use the current one.
	if not _player_camera.is_empty() and _body_ready(actor_nodes.get(local_actor_id)):
		var previous: Variant = _player_actor.get_ref() if _player_actor != null else null
		if is_instance_valid(previous) and previous != actor_nodes[local_actor_id]:
			for role: String in _actors:
				if _actors[role] == previous: _visibility_posts[role] = previous.visible
		_player_actor = weakref(actor_nodes[local_actor_id])
	_update_entry_visibility(snapshot, actor_nodes, current_map)
	_update_handoff_visibility(snapshot, actor_nodes, current_map)
	if not _scene_handoff.is_empty() and _advance_scene_handoff(delta, snapshot, rig, actor_nodes, local_actor_id, current_map, world_ready):
		return
	if not _exit_fade.is_empty():
		var leaving := str(_exit_fade.phase) == "out"
		var changed := map_key(current_map) != str(_exit_fade.map) \
			or (not str(snapshot.get("run_id", "")).is_empty() and str(snapshot.run_id) != str(_exit_fade.run))
		if changed or (leaving and not bool(snapshot.get("active", false))):
			cancel("map_changed" if changed else "inactive")
		elif _advance_exit_fade(delta):
			return
	if not bool(snapshot.get("active", false)):
		cancel("inactive")
		return
	var incoming_map := map_key(str(snapshot.get("map", "")))
	var here := map_key(current_map)
	if incoming_map.is_empty() or incoming_map != here:
		cancel("map_changed")
		return
	var scene: Dictionary = snapshot.get("scene", {})
	if str(snapshot.get("kind", "")) == "lamps" \
			and str(scene.get("id", "")) in ["measure.lamps.admission", "measure.lamps.resolved"] \
			and not bool((snapshot.get("lamps", {}) as Dictionary).get("evidence_secure", false)):
		cancel("evidence_not_secure")
		return
	var next_token := str(scene.get("token", ""))
	var next_run := str(snapshot.get("run_id", ""))
	if (playing or pending) and (_token != next_token or _run != next_run or _map != here):
		cancel("replaced")
		# The old film restores its cast's visibility while relinquishing poses.
		# Reapply the incoming lease before rendering any replacement frame.
		_update_entry_visibility(snapshot, actor_nodes, current_map)
	if next_token.is_empty() or scene.is_empty():
		_replay_requested_identity = ""
		_interactive_requested_identity = ""
		return
	var identity := next_run + ":" + next_token
	var previous_selection := str(_choice_state.get("selected", ""))
	_choice_state = (scene.get("choice", {}) as Dictionary).duplicate(true)
	_choice_wait_reason = _owner_wait_reason(snapshot)
	var previous_inspection_status := str(_inspection_state.get("status", ""))
	_inspection_state = (scene.get("inspection", {}) as Dictionary).duplicate(true)
	_cart_state = (snapshot.get("cart", {}) as Dictionary).duplicate(true)
	_protagonist_name = str(_choice_state.get("owner", "You")).strip_edges()
	if _protagonist_name.is_empty(): _protagonist_name = "You"
	if is_active() and previous_selection != str(_choice_state.get("selected", "")):
		_build_transcript()
	var ack_identity := identity + ":" + str(scene.get("ack_revision", 0))
	if _ack_identity != ack_identity or not bool(scene.get("requires_ack", false)):
		_ack_identity = ack_identity
		_ack_requested = false
	if not pending and not playing:
		var interactive := _interactive_requested_identity == identity
		_interactive_requested_identity = ""
		var replay := _replay_requested_identity == identity and _replay_allowed(snapshot, current_map)
		_replay_requested_identity = ""
		# An explicit receipt means this recipient already finished the film,
		# even on a fresh client with no local playback history. Retain it for
		# requested replay; legacy informational scenes can omit the flag.
		if scene.has("requires_ack") and not bool(scene.requires_ack) and not replay and not interactive:
			_handled[identity] = true
			return
		if _failed.has(identity) and not interactive: return
		if _handled.has(identity) and not replay and not interactive:
			if bool(scene.get("requires_ack", false)) and not _ack_requested:
				_ack_requested = true
				presentation_finished.emit(next_token, "already_seen")
			return
		if _definitions.is_empty():
			_definitions = scene_definitions()
		var id := str(scene.get("id", ""))
		if not _definitions.has(id):
			_handled[identity] = true
			return # An unknown presentation must never lock a working quest.
		_token = next_token
		_scene_id = id
		_replaying = replay
		_run = next_run
		_map = here
		_variant = str(scene.get("variant", snapshot.get("cargo_priority", "")))
		_definition = (_definitions[id] as Dictionary).duplicate(true)
		_apply_contract_briefing(snapshot, id)
		if not replay: _handled.erase(identity)
		# The same conversation has a different physical worksite at Twinbrook.
		# Select its authored establishing frame once, then hold that view.
		_apply_scene_variant()
		_adapter = coordinate_adapter
		_surface_sample = surface_sample
		_anchors.clear()
		var raw_anchors: Dictionary = (snapshot.get("anchors", {}) as Dictionary).duplicate(true)
		raw_anchors.merge(scene.get("anchors", {}), true)
		# A road scene establishes the accepted cart pose at the scene barrier,
		# never a future waypoint along the route.
		if str(snapshot.get("kind", "")) == "road":
			for cart: Dictionary in (snapshot.get("road", {}) as Dictionary).get("carts", []):
				raw_anchors["cart_" + str(cart.id)] = cart.tile
		if str(snapshot.get("kind", "")) == "lamps":
			var equipment_tile: Array = (snapshot.get("lamps", {}) as Dictionary).get("equipment_tile", raw_anchors.get("equipment", []))
			if equipment_tile.size() == 2:
				raw_anchors.equipment_current = equipment_tile
		if _adapter != null:
			for key: String in raw_anchors:
				var tile: Array = raw_anchors[key]
				_anchors[key] = _ground(_adapter.tile_center(int(tile[0]), int(tile[1])))
		pending = true
		_wait_elapsed = 0.0
		_actor_wait_elapsed = 0.0
		elapsed = 0.0
		_rig = rig
		_build_transcript()
	actor_nodes = _replay_view_nodes(snapshot, actor_nodes)
	if pending:
		_wait_elapsed += maxf(0.0, delta)
		if _wait_elapsed >= WAIT_LIMIT:
			cancel("loading_timeout")
			return
		var local_value: Variant = actor_nodes.get(local_actor_id)
		if not world_ready or not _body_ready(local_value) or not is_instance_valid(rig):
			return
		var local: Node3D = local_value
		var bindings: Dictionary = _scene_bindings(scene, snapshot)
		# A named speaker may be known to the server before its native model has
		# finished construction. Keep the camera with the player until it exists.
		if not _replaying:
			for role: String in _definition.get("required_actors", []):
				if not bindings.has(role): return
				var speaker: Variant = actor_nodes.get(int(bindings[role]))
				if not _body_ready(speaker): return
			for role: String in bindings:
				var participant: Variant = actor_nodes.get(int(bindings[role]))
				if is_instance_valid(participant) and not _body_ready(participant): return
		if _replaying:
			for role: String in bindings:
				var bound: Variant = actor_nodes.get(int(bindings[role]))
				if not is_instance_valid(bound) or not bound is Node3D:
					_actor_wait_elapsed += maxf(0.0, delta)
					if _actor_wait_elapsed >= 2.0:
						cancel("actor_lost")
					return
		if _actor_wait_elapsed < 2.0:
			for role: String in bindings:
				if not is_instance_valid(actor_nodes.get(int(bindings[role]))):
					_actor_wait_elapsed += maxf(0.0, delta)
					return # Give budgeted NPC construction a brief opportunity to finish.
		var camera_value: Variant = rig.get("camera")
		if not camera_value is Camera3D or not is_instance_valid(camera_value):
			return
		if not _anchors_ready():
			return # Keep gameplay available while neighboring terrain finishes loading.
		_start(rig, camera_value as Camera3D, local, actor_nodes, bindings)
		if _replaying:
			_replay_bindings = bindings.duplicate(true)
			_replay_nodes = {local_actor_id: local}
			for role: String in bindings:
				var actor_id := int(bindings[role])
				_replay_nodes[actor_id] = actor_nodes.get(actor_id)
	if playing:
		if _replaying:
			if _scene_bindings(scene, snapshot) != _replay_bindings:
				cancel("actor_lost")
				return
			for actor_id: int in _replay_nodes:
				if not is_instance_valid(_replay_nodes[actor_id]) or actor_nodes.get(actor_id) != _replay_nodes[actor_id]:
					cancel("actor_lost")
					return
		if not is_instance_valid(_rig) or not is_instance_valid(_camera):
			cancel("camera_lost")
			return
		# Parking retains a valid old node. It must not retain the scene's pose
		# lease after native interest removes or replaces its role binding.
		var current_bindings := _scene_bindings(scene, snapshot)
		for role: String in _actors.keys():
			var bound: Variant = _actors[role]
			var current: Variant = actor_nodes.get(int(current_bindings.get(role, -1)))
			if not is_instance_valid(bound) or bound.is_queued_for_deletion() or current != bound:
				# A cached, authorized dead boss can acquire its local presentation
				# body after leaving native interest. Living roles never do this.
				if role == "goblin_boss" and is_instance_valid(current) \
						and current == _replay_visuals.get(int(current_bindings.get(role, -1))):
					_release_cast_role(role)
					_actors[role] = current
					_posts[role] = current.global_transform
					_visibility_posts[role] = current.visible
					continue
				# Native interest can retire the corpse after the film has left
				# its cave. Only an explicit completed role may leave the cast;
				# a missing current speaker still releases the player safely.
				if elapsed >= float((_definition.get("release_actors_after", {}) as Dictionary).get(role, INF)):
					_release_cast_role(role)
					continue
				_release_cast_role(role)
				cancel("actor_lost")
				return
		if _returning:
			_return_elapsed = minf(_return_elapsed + maxf(0.0, delta), _return_duration)
			var weight := smoothstep(0.0, _return_duration, _return_elapsed)
			_apply_camera_pose(_mix_camera(_return_start, _gameplay_camera(true), weight))
			_screen.modulate.a = 1.0 - weight
			if _return_elapsed >= _return_duration:
				cancel(_return_reason)
			return
		if is_instance_valid(_transcript) and _transcript.visible:
			return
		_line_advance_pending = false
		_camera_entry_elapsed += maxf(0.0, delta)
		var next_elapsed := minf(elapsed + maxf(0.0, delta), _duration())
		if _seeking_decision:
			next_elapsed = _duration()
		# A local reading pause cannot advance beyond an unresolved native
		# inspection or decision, even after a long frame or an Auto toggle.
		if _has_inspection() and not _replaying and str(_inspection_state.get("status", "")) != "complete":
			next_elapsed = minf(next_elapsed, float(_definition.get("inspection_wait_at", 24.0)))
		if _has_choice() and not _choice_completed:
			var decision_at := float(_definition.get("choice_at", -1.0))
			if decision_at >= 0.0: next_elapsed = minf(next_elapsed, decision_at)
		if _seeking_decision:
			_line_holding = false
			for hold: Variant in _definition.get("dialogue_holds", []):
				if float(hold) <= next_elapsed: _line_released[str(float(hold))] = true
			_camera_entry_elapsed = maxf(_camera_entry_elapsed, next_elapsed)
		if _hold_dialogue(next_elapsed):
			_apply_actors()
			_apply_camera()
			_update_caption()
			return
		if _has_inspection():
			var family_inspection := str(_inspection_state.get("id", "")) == "rescue_family"
			var inspection_status := str(_inspection_state.get("status", ""))
			if is_instance_valid(_inspection_retry):
				_inspection_retry.disabled = not bool(_inspection_state.get("can_start", false))
			if not _replaying and family_inspection:
				if inspection_status == "blocked":
					# This native attempt already stopped. Do not automatically
					# restart it merely because permission becomes available.
					_inspection_sent = true
				elif previous_inspection_status == "blocked":
					_inspection_error = ""
					_inspection_retry.hide()
					if inspection_status == "walking":
						_inspection_pending_at = Time.get_ticks_msec()
			# A saved escort can already be walking when this client rejoins.
			# Observe its normal recovery deadline without restarting the native
			# action or taking ownership of another party member's movement.
			if not _replaying and not _inspection_sent \
					and str(_inspection_state.get("id", "")) == "rescue_family" \
					and str(_inspection_state.get("status", "")) == "walking":
				_inspection_sent = true
				_inspection_pending_at = Time.get_ticks_msec()
			if not _replaying and not _inspection_sent and next_elapsed >= float(_definition.get("inspection_at", 19.0)):
				_request_inspection()
			if not _replaying and str(_inspection_state.get("status", "")) != "complete" \
					and next_elapsed >= float(_definition.get("inspection_wait_at", 24.0)):
				elapsed = float(_definition.get("inspection_wait_at", 24.0))
				if str(_inspection_state.get("status", "")) == "blocked" and _inspection_error.is_empty() \
						and (family_inspection or bool(_choice_state.get("owner_is_you", false))):
					inspection_send_failed()
					if not family_inspection:
						_inspection_error = "The path is blocked. Retry the walk, or return to play to reach the inspection point."
				if _inspection_pending_at >= 0 and Time.get_ticks_msec() - _inspection_pending_at >= \
						int(float(_definition.get("inspection_timeout", 8.0)) * 1000.0):
					inspection_send_failed()
				_apply_actors()
				_apply_camera()
				_update_caption()
				return
			if str(_inspection_state.get("status", "")) == "complete":
				_inspection_active = false
				_inspection_retry.hide()
		var choice_at := float(_definition.get("choice_at", -1.0))
		if _has_choice() and not _choice_completed and choice_at >= 0.0 and next_elapsed >= choice_at:
			elapsed = choice_at
			if not _choice_revealed:
				_choice_revealed = true
				_choice_waiting = true
				# A confirmed live choice resumes its response, including after
				# reconnect. Only an explicit replay opens a read-only review.
				_choice_review = _replaying
			if not _choice_review and not str(_choice_state.get("selected", "")).is_empty():
				_finish_choice()
			else:
				_seeking_decision = false
				if _choice_pending_at >= 0 and Time.get_ticks_msec() - _choice_pending_at >= 8000:
					choice_send_failed()
				_show_choice()
			_apply_actors()
			_apply_camera()
			_update_caption()
			return
		elapsed = next_elapsed
		_apply_actors()
		_apply_camera()
		_update_caption()
		if elapsed >= _duration():
			cancel("skipped" if _seeking_decision else "finished")

func _start(rig: Node3D, camera: Camera3D, local: Node3D, nodes: Dictionary,
		bindings: Dictionary) -> void:
	configure()
	var chained_fade := str(_scene_handoff.get("mode", "")) == "fade"
	var seek_next := bool(_scene_handoff.get("seek_decision", false))
	var player_camera: Dictionary = (_scene_handoff.get("player_camera", {}) as Dictionary).duplicate(true)
	if chained_fade and not player_camera.is_empty():
		_player_camera = player_camera
		_player_actor = weakref(local)
		_rig = rig
		_camera = camera
		_restore_player_camera()
	elif chained_fade and rig.has_method("set_focus"):
		rig.call("set_focus", local.global_position)
	_playback_generation += 1
	if not is_instance_valid(_view_focus):
		_view_focus = Node3D.new()
		_view_focus.name = "CampaignViewFocus"
		add_child(_view_focus)
	_release_ambient()
	_release_entry_visibility()
	_release_handoff_visibility()
	_clear_exit_fade()
	_rig = rig
	_camera = camera
	_saved = {"rig": rig.global_transform, "camera": camera.global_transform,
		"fov": camera.fov, "near": camera.near, "far": camera.far,
		"focus": rig.get("focus"), "distance": rig.get("distance"),
		"pitch_degrees": rig.get("pitch_degrees"), "yaw_degrees": rig.get("yaw_degrees")}
	if rig.has_method("capture_follow_state"):
		_saved["follow_state"] = rig.call("capture_follow_state")
	if _returns_to_player():
		_player_camera = player_camera if not player_camera.is_empty() else _saved.duplicate(true)
		_player_actor = weakref(local)
	_local_actor = weakref(local)
	_local_start = local.global_position
	_returning = false
	_return_start.clear()
	_choice_revealed = false
	_seeking_decision = seek_next
	_choice_waiting = false
	_choice_completed = false
	_choice_review = false
	_choice_pending_at = -1
	_choice_error = ""
	_inspection_sent = false
	_inspection_active = false
	_inspection_pending_at = -1
	_inspection_error = ""
	_inspection_retry.hide()
	_line_holding = false
	_line_gate = -1.0
	_line_released.clear()
	_line_offer_to = -1.0
	_line_advance_pending = false
	if _line_binding.is_valid() and _line_continue.pressed.is_connected(_line_binding):
		_line_continue.pressed.disconnect(_line_binding)
	_line_binding = Callable()
	_camera_entry_elapsed = 0.0
	_event_emitted.clear()
	_line_continue.hide()
	_auto.visible = not (_definition.get("dialogue_holds", []) as Array).is_empty()
	_auto.set_pressed_no_signal(auto_dialogue)
	_choice_dialog.reset()
	_choice_scroll.hide()
	_resume_view.clear()
	_reduced_origin = _local_start
	_reduced_view = _gameplay_camera()
	var focus := get_viewport().gui_get_focus_owner()
	_saved_focus = weakref(focus) if focus != null else null
	_actors.clear()
	_posts.clear()
	_visibility_posts.clear()
	_portrait_only_roles.clear()
	_staged_actor_roles.clear()
	for role: String in bindings:
		var actor_value: Variant = nodes.get(int(bindings[role]))
		if not is_instance_valid(actor_value) or not actor_value is Node3D:
			continue
		if actor_value == local and role != "recipient" \
				and (role != "protagonist" or not bool(_definition.get("stage_protagonist", false))):
			continue
		var actor: Node3D = actor_value
		_actors[role] = actor
		_posts[role] = actor.global_transform
		_visibility_posts[role] = actor.visible
		if actor == local and role == "recipient": _portrait_only_roles[role] = true
	if _actors.has("protagonist"):
		_anchors["protagonist_post"] = (_actors.protagonist as Node3D).global_position
		_anchors["protagonist_return"] = _authoritative_position(_actors.protagonist)
	for key: String in _anchors:
		_anchors[key] = _ground(_anchors[key])
	var anchor := str(_definition.get("anchor", ""))
	_origin = _anchors.get(anchor,
		(_actors[anchor] as Node3D).global_position if _actors.has(anchor) else local.global_position)
	if rig.has_method("cancel_rotation"):
		rig.call("cancel_rotation")
	_title.text = str(_definition.get("title", ""))
	_skip.text = "Return to play · Esc"
	_screen.modulate.a = 1.0
	_reduced.set_pressed_no_signal(reduced_motion)
	_layer.show()
	_skip.grab_focus()
	pending = false
	playing = true
	_scene_handoff.clear()
	_last_return_reason = ""
	_last_playback_replay = _replaying
	_apply_actors()
	_apply_camera()
	_update_caption()
	if chained_fade:
		_exit_fade = {"phase":"in", "elapsed":0.0, "out":0.5, "in":0.5, "run":_run, "map":_map}
		_set_exit_black(1.0)

func _apply_camera(exit_view := false) -> void:
	if _uses_gameplay_camera():
		var pose := _gameplay_camera()
		var exit := _handoff_seconds("exit_seconds")
		if exit > 0.0 and elapsed > _duration() - exit and not _has_scene_handoff():
			pose = _mix_camera(pose, _gameplay_camera(true), smoothstep(_duration() - exit, _duration(), elapsed))
		_apply_camera_pose(pose)
		_screen.modulate.a = 1.0
		return
	var shots: Array = []
	for shot: Dictionary in _definition.get("shots", []):
		if _beat_matches(shot): shots.append(shot)
	if shots.is_empty():
		return
	var first: Dictionary = shots[0]
	var last: Dictionary = first
	var weight := 0.0
	if not reduced_motion or exit_view:
		for i in range(1, shots.size()):
			last = shots[i]
			if elapsed <= float(last.t):
				if bool(last.get("cut", false)):
					if elapsed < float(last.t):
						last = first
					else:
						first = last
				else:
					weight = smoothstep(float(first.t), float(last.t), elapsed)
				break
			first = last
	var first_anchor := _shot_anchor(first)
	var last_anchor := _shot_anchor(last)
	var follower := _actors.get(str(first.get("follow_actor", ""))) as Node3D
	if is_instance_valid(follower):
		# The outgoing transition keeps both authored offsets in one moving
		# actor frame, rather than blending toward a future static post early.
		first_anchor = follower.global_position
		last_anchor = first_anchor
	var position := (first_anchor + _vector(first.position)).lerp(last_anchor + _vector(last.position), weight)
	var target := (first_anchor + _vector(first.target)).lerp(last_anchor + _vector(last.target), weight)
	if bool(first.get("orbit", false)):
		# Orbit around the interpolated look-at target. Offsets retain their
		# authored radius/pitch; yaw takes the short arc across +/-180 degrees.
		position = target + _orbit_offset(_vector(first.position) - _vector(first.target),
			_vector(last.position) - _vector(last.target), weight)
	var transform := Transform3D(Basis.IDENTITY, position).looking_at(target, Vector3.UP)
	var pose := {"transform": transform, "target": target, "near": 0.5,
		"far": float(_saved.get("far", _camera.far)), "fov": float(_definition.get("fov", 50.0))}
	if _camera_handoff():
		if reduced_motion and not exit_view:
			# Reduced motion keeps the player's own framing, rather than cutting
			# to the first authored shot or flying across the scene.
			pose = _reduced_view.duplicate()
			var movement := _local_position() - _reduced_origin
			var held: Transform3D = pose.transform
			held.origin += movement
			pose.transform = held
			pose.target += movement
		else:
			var entry := _handoff_seconds("entry_seconds")
			if entry > 0.0 and _camera_entry_elapsed < entry and not exit_view:
				pose = _mix_camera(_gameplay_camera(), pose, smoothstep(0.0, entry, _camera_entry_elapsed))
			var exit := _handoff_seconds("exit_seconds")
			if exit > 0.0 and elapsed > _duration() - exit and not _keeps_exit_camera() and not _uses_exit_fade() and not _has_scene_handoff():
				pose = _mix_camera(pose, _gameplay_camera(true), smoothstep(_duration() - exit, _duration(), elapsed))
			if not _resume_view.is_empty() and not exit_view:
				pose = _mix_camera(_resume_view, pose, smoothstep(_resume_at, _resume_at + _resume_seconds, elapsed))
		var opacity := 1.0
		var entry_fade := minf(0.6, _handoff_seconds("entry_seconds"))
		if entry_fade > 0.0:
			opacity = smoothstep(0.0, entry_fade, elapsed)
		var exit_fade := minf(0.6, _handoff_seconds("exit_seconds"))
		if exit_fade > 0.0 and not _has_scene_handoff():
			opacity = minf(opacity, 1.0 - smoothstep(_duration() - exit_fade, _duration(), elapsed))
		_screen.modulate.a = opacity
	_apply_camera_pose(pose)

static func _orbit_offset(from: Vector3, to: Vector3, weight: float) -> Vector3:
	var from_radius := from.length()
	var to_radius := to.length()
	if from_radius < 0.001 or to_radius < 0.001: return from.lerp(to, weight)
	var yaw := lerp_angle(atan2(from.x, from.z), atan2(to.x, to.z), weight)
	var pitch := lerpf(asin(clampf(from.y / from_radius, -1.0, 1.0)),
		asin(clampf(to.y / to_radius, -1.0, 1.0)), weight)
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) \
		* lerpf(from_radius, to_radius, weight)

func _shot_anchor(shot: Dictionary) -> Vector3:
	var center := Vector3.ZERO
	var count := 0
	for role: String in shot.get("anchor_actors", []):
		var actor := _actors.get(role) as Node3D
		if is_instance_valid(actor):
			center += actor.global_position
			count += 1
	if count > 0: return center / float(count)
	var actor := _actors.get(str(shot.get("anchor_actor", ""))) as Node3D
	if is_instance_valid(actor): return actor.global_position
	return _anchors.get(str(shot.get("anchor", "")), _origin)

func _duration() -> float:
	return minf(MAX_DURATION, maxf(0.0, float(_definition.get("duration", 0.0))))

func _handoff_seconds(key: String) -> float:
	return clampf(float(_definition.get(key, 0.0)), 0.0, minf(5.0, _duration() * 0.5))

func _camera_handoff() -> bool:
	return _uses_gameplay_camera() or _handoff_seconds("entry_seconds") > 0.0 or _handoff_seconds("exit_seconds") > 0.0

func _uses_gameplay_camera() -> bool:
	return not _replaying and str(_definition.get("live_camera", "")) == "gameplay"

func _returns_to_player() -> bool:
	return not _replaying and (_scene_id.begins_with("measure.rescue.") or _scene_id.begins_with("measure.shelves."))

func _has_scene_handoff() -> bool:
	if _replaying: return false
	var policy: Dictionary = (_definition.get("handoff", {}) as Dictionary).duplicate(true)
	policy.merge((policy.get("variants", {}) as Dictionary).get(_variant, {}), true)
	return not policy.is_empty() and _beat_matches(policy)

func _player_camera_pose() -> Dictionary:
	var point := _local_position()
	if _player_actor != null and is_instance_valid(_player_actor.get_ref()):
		point = _authoritative_position(_player_actor.get_ref())
	var yaw := deg_to_rad(float(_player_camera.get("yaw_degrees", 0.0)))
	var pitch := deg_to_rad(float(_player_camera.get("pitch_degrees", -60.0)))
	var distance := float(_player_camera.get("distance", 26.0))
	var frame: Transform3D = _player_camera.get("rig", Transform3D.IDENTITY)
	var offset := frame.basis * Vector3(sin(yaw)*cos(pitch), -sin(pitch), cos(yaw)*cos(pitch)) * distance
	var target := point + Vector3.UP*1.2
	return {"transform":Transform3D(Basis.IDENTITY, point+offset).looking_at(target, Vector3.UP),
		"target":target,"fov":float(_player_camera.get("fov", 50.0)),
		"near":float(_player_camera.get("near", 1.0)),"far":float(_player_camera.get("far", 4000.0))}

func _restore_player_camera() -> void:
	if _player_camera.is_empty() or not is_instance_valid(_rig) or not is_instance_valid(_camera) \
			or not _rig.has_method("reset_follow_offset") or not _rig.has_method("set_focus"): return
	var pose := _player_camera_pose()
	for key: String in ["distance", "pitch_degrees", "yaw_degrees"]:
		if _player_camera.get(key) != null: _rig.set(key, _player_camera[key])
	_rig.global_basis = (_player_camera.rig as Transform3D).basis
	_rig.call("reset_follow_offset")
	_rig.call("set_focus", (pose.target as Vector3) - Vector3.UP*1.2)
	_camera.global_transform = pose.transform
	_camera.fov = pose.fov
	_camera.near = pose.near
	_camera.far = pose.far

func _begin_scene_handoff(reason: String) -> bool:
	if _replaying or not playing or reason not in ["finished", "skipped"] or not _scene_handoff.is_empty():
		return false
	if _has_inspection() and str(_inspection_state.get("status", "")) != "complete":
		return false # A blocked native action must still allow manual recovery.
	var policy: Dictionary = (_definition.get("handoff", {}) as Dictionary).duplicate(true)
	policy.merge((policy.get("variants", {}) as Dictionary).get(_variant, {}), true)
	if policy.is_empty() or not _beat_matches(policy): return false
	_scene_handoff = {"mode":str(policy.get("mode", "hold")), "to":policy.get("to", []),
		"keep_dialogue":bool(policy.get("keep_dialogue",false)),
		"gameplay_map":str(policy.get("gameplay_map", "")), "run":_run, "map":_map,
		"token":_token, "elapsed":0.0, "started":Time.get_ticks_msec(), "phase":"out", "reason":reason,
		"seek_decision":_seeking_decision,"player_camera":_player_camera.duplicate(true)}
	_line_holding = false
	_line_continue.hide()
	if str(_scene_handoff.mode) == "hold": _commit_scene_handoff()
	return true

func _commit_scene_handoff() -> void:
	_scene_handoff.phase = "waiting"
	_scene_handoff.committing = true
	if str(_scene_handoff.mode) == "hold":
		# The last shot becomes an ordinary orbit view before the next dialogue.
		# This preserves framing without borrowing the previous film's restore state.
		_definition.exit_camera = {"mode":"keep_scene"}
	cancel(str(_scene_handoff.reason))
	if _scene_handoff.is_empty(): return # A completion listener may disconnect.
	_scene_handoff.erase("committing")
	if str(_scene_handoff.mode) == "hold":
		_screen.modulate.a = 1.0
		_layer.show()
	else: _set_exit_black(1.0)

func _advance_scene_handoff(delta: float, snapshot: Dictionary, rig: Node3D, nodes: Dictionary,
		local_id: int, current_map: String, world_ready: bool) -> bool:
	_scene_handoff.elapsed = float(_scene_handoff.elapsed) + maxf(delta, 0.0)
	if str(_scene_handoff.mode) == "hold" and map_key(current_map) != str(_scene_handoff.map):
		cancel("map_changed")
		return false
	var scene: Dictionary = snapshot.get("scene", {})
	var changed_run := str(snapshot.get("run_id", "")) != str(_scene_handoff.run)
	var successor: bool = (changed_run or str(scene.get("token", "")) != str(_scene_handoff.token)) \
		and str(scene.get("id", "")) in _scene_handoff.to
	var between_chapters: bool = not bool(snapshot.get("active", false)) \
		and (not changed_run or str(snapshot.get("run_id", "")).is_empty()) \
		and _scene_id.begins_with("measure.shelves.") and str(snapshot.get("kind", "")) == "shelves" \
		and map_key(current_map) == str(_scene_handoff.map) \
		and map_key(str(snapshot.get("map", ""))) == str(_scene_handoff.map) \
		and not (_scene_handoff.to as Array).is_empty() and scene.is_empty()
	var supply_return := str(snapshot.get("kind", "")) == "shelves" \
		and str(_scene_handoff.gameplay_map) == "landfall_town"
	# A completed chapter can hand directly to a new run's briefing. Only an
	# explicitly authored successor may inherit the held view and input lease;
	# an unrelated quest still releases the old presentation immediately.
	if (not bool(snapshot.get("active", false)) and not supply_return and not between_chapters) \
			or (changed_run and not successor and not between_chapters):
		cancel("inactive")
		return false
	if maxf(float(_scene_handoff.elapsed), (Time.get_ticks_msec() - int(_scene_handoff.started)) / 1000.0) >= WAIT_LIMIT:
		cancel("handoff_timeout")
		return true
	if str(_scene_handoff.phase) == "out":
		_set_exit_black(smoothstep(0.0, 0.5, float(_scene_handoff.elapsed)))
		if float(_scene_handoff.elapsed) >= 0.5: _commit_scene_handoff()
		return true
	var here := map_key(current_map)
	var matches_map := here == map_key(str(snapshot.get("map", "")))
	var gameplay := str(_scene_handoff.gameplay_map)
	if not gameplay.is_empty() and here == gameplay and matches_map and world_ready \
			and not bool(scene.get("requires_ack", false)) and _body_ready(nodes.get(local_id)):
		if rig.has_method("set_focus"): rig.call("set_focus", (nodes[local_id] as Node3D).global_position)
		_player_actor = weakref(nodes[local_id])
		_restore_player_camera()
		_player_camera.clear()
		_player_actor = null
		_scene_handoff.clear()
		_exit_fade = {"phase":"in", "elapsed":0.0, "out":0.5, "in":0.5,
			"run":str(snapshot.get("run_id", "")), "map":here}
		_layer.hide()
		return false
	if successor:
		# The state packet may precede CHANGE_MAP. Keep black until both agree,
		# then let the ordinary readiness barrier wait for the new native cast.
		return not matches_map
	if str(scene.get("token", "")) != str(_scene_handoff.token) and not scene.is_empty():
		cancel("replaced")
		return false
	return true

func _keeps_exit_camera() -> bool:
	var policy: Variant = _definition.get("exit_camera", {})
	return not _replaying and policy is Dictionary and str(policy.get("mode", "")) == "keep_scene" \
		and _beat_matches(policy) and is_instance_valid(_rig) and _rig.has_method("adopt_world_view")

func _uses_exit_fade() -> bool:
	var policy: Variant = _definition.get("exit_transition", {})
	return policy is Dictionary and str(policy.get("mode", "")) == "fade" and _beat_matches(policy)

func _set_exit_black(alpha: float) -> void:
	if not is_instance_valid(_exit_black):
		_exit_fade_layer = CanvasLayer.new()
		_exit_fade_layer.name = "CampaignExitFade"
		_exit_fade_layer.layer = 120
		add_child(_exit_fade_layer)
		_exit_black = ColorRect.new()
		_exit_black.name = "ExitBlackout"
		_exit_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_exit_fade_layer.add_child(_exit_black)
		_exit_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_exit_black.color = Color(0, 0, 0, clampf(alpha, 0.0, 1.0))
	_exit_black.visible = alpha > 0.0

func _clear_exit_fade() -> void:
	_exit_fade.clear()
	if is_instance_valid(_exit_black):
		_exit_black.color.a = 0.0
		_exit_black.hide()

func _begin_exit_fade(reason: String) -> void:
	var policy: Dictionary = _definition.get("exit_transition", {})
	_exit_fade = {"phase":"out", "elapsed":0.0, "reason":reason, "run":_run, "map":_map,
		"out":clampf(float(policy.get("out_seconds", 0.6)), 0.05, 2.0),
		"in":clampf(float(policy.get("in_seconds", 0.6)), 0.05, 2.0)}
	_line_holding = false
	if is_instance_valid(_line_continue): _line_continue.hide()
	if is_instance_valid(_transcript): _transcript.hide()
	_set_exit_black(0.0)

## Returns true for the fade-out, which keeps the camera and controls leased.
## At full black the ordinary cancellation restores gameplay and emits its one
## completion. Fade-in is independent of the now-inactive film and never owns input.
func _advance_exit_fade(delta: float) -> bool:
	if _exit_fade.is_empty(): return false
	var leaving := str(_exit_fade.phase) == "out"
	var seconds := float(_exit_fade["out" if leaving else "in"])
	_exit_fade.elapsed = minf(seconds, float(_exit_fade.elapsed) + maxf(0.0, delta))
	var weight := smoothstep(0.0, seconds, float(_exit_fade.elapsed))
	_set_exit_black(weight if leaving else 1.0 - weight)
	if float(_exit_fade.elapsed) >= seconds:
		if leaving:
			_exit_fade.phase = "in"
			_exit_fade.elapsed = 0.0
			_exit_fade_committing = true
			cancel(str(_exit_fade.reason))
			_exit_fade_committing = false
		else:
			_clear_exit_fade()
	return leaving

func _local_position() -> Vector3:
	if _local_actor != null:
		var local := _local_actor.get_ref() as Node3D
		if is_instance_valid(local):
			if _uses_gameplay_camera() and "protagonist" in _definition.get("native_roles", []): return local.global_position
			return _authoritative_position(local) if _actors.get("protagonist") == local else local.global_position
	return _local_start

func _authoritative_position(actor: Node3D) -> Vector3:
	# A staged body may be between authored poses while ordinary native walk
	# packets update its real destination. Restore the viewport to that real pose.
	if actor is ReplicatedActor3D: return (actor as ReplicatedActor3D).server_target
	for property: Dictionary in actor.get_property_list():
		if str(property.name) == "server_target":
			var value: Variant = actor.get("server_target")
			if value is Vector3: return value
			if value is Transform3D: return value.origin
	return actor.global_position

func _authoritative_yaw(actor: Node3D, fallback: float) -> float:
	if actor is ReplicatedActor3D: return (actor as ReplicatedActor3D)._target_yaw
	for property: Dictionary in actor.get_property_list():
		if str(property.name) == "server_target":
			var value: Variant = actor.get("server_target")
			if value is Transform3D: return value.basis.get_euler().y
	return fallback

func _gameplay_camera(for_return := false) -> Dictionary:
	if for_return and _returns_to_player() and not _player_camera.is_empty(): return _player_camera_pose()
	var movement := _local_position() - _local_start if _camera_handoff() else Vector3.ZERO
	var transform: Transform3D = _saved.get("camera", Transform3D.IDENTITY)
	transform.origin += movement
	var focus: Variant = _saved.get("focus")
	var target: Vector3 = focus + Vector3.UP * 1.2 + movement if focus is Vector3 \
		else transform.origin - transform.basis.z * 10.0
	return {"transform": transform, "target": target, "near": float(_saved.get("near", 0.5)),
		"far": float(_saved.get("far", 4000.0)), "fov": float(_saved.get("fov", 50.0))}

func _capture_camera() -> Dictionary:
	return {"transform": _camera.global_transform,
		"target": _view_focus.global_position + Vector3.UP if is_instance_valid(_view_focus) \
			else _camera.global_position - _camera.global_basis.z * 10.0,
		"near": _camera.near, "far": _camera.far, "fov": _camera.fov}

func _mix_camera(from: Dictionary, to: Dictionary, weight: float) -> Dictionary:
	return {"transform": (from.transform as Transform3D).interpolate_with(to.transform, weight),
		"target": (from.target as Vector3).lerp(to.target, weight),
		"near": lerpf(float(from.near), float(to.near), weight),
		"far": lerpf(float(from.far), float(to.far), weight),
		"fov": lerpf(float(from.fov), float(to.fov), weight)}

func _apply_camera_pose(pose: Dictionary) -> void:
	_camera.global_transform = pose.transform
	_camera.near = float(pose.near)
	_camera.far = float(pose.far)
	_camera.fov = float(pose.fov)
	_view_focus.global_position = (pose.target as Vector3) - Vector3.UP

func _apply_actors() -> void:
	var cues: Array = _definition.get("cues", [])
	if _actors.has("protagonist"):
		_anchors["protagonist_return"] = _ground(_authoritative_position(_actors.protagonist))
	for role: String in _actors:
		var actor: Node3D = _actors[role]
		if _portrait_only_roles.has(role): continue
		var native_from := float((_definition.get("native_roles_from", {}) as Dictionary).get(role, INF))
		if not _replaying and (role in _definition.get("native_roles", []) or elapsed >= native_from):
			if _staged_actor_roles.erase(role):
				if actor.has_method("end_cinematic_presentation"): actor.call("end_cinematic_presentation")
				else: actor.global_transform = _posts[role]
			continue # Release the local pose once before the authoritative route begins.
		var post: Transform3D = _posts[role]
		var chosen: Dictionary = {}
		var previous_offset := Vector3.ZERO
		for cue: Dictionary in cues:
			if str(cue.get("actor", "")) != role or float(cue.get("at", 0.0)) > elapsed or not _beat_matches(cue):
				continue
			if not chosen.is_empty():
				previous_offset = _vector(chosen.get("offset", [0, 0, 0]))
			chosen = cue
		if chosen.is_empty():
			continue
		var destination := _vector(chosen.get("offset", [0, 0, 0]))
		var move_seconds := float(chosen.get("move_seconds", 0.0))
		var progress := clampf((elapsed - float(chosen.get("at", 0.0))) / move_seconds, 0.0, 1.0) \
			if move_seconds > 0.0 else 1.0
		var from: Vector3 = _anchors.get(str(chosen.get("from", "")), post.origin + previous_offset)
		from += _vector(chosen.get("from_offset", [0, 0, 0]))
		var to: Vector3 = _anchors.get(str(chosen.get("destination", "")), post.origin + destination)
		to += _vector(chosen.get("destination_offset", [0, 0, 0]))
		var at := _ground(from.lerp(to, progress))
		var attached := str(chosen.get("attach_to", ""))
		if not attached.is_empty() and _actors.has(attached):
			var carrier := _actors[attached] as Node3D
			at = _carry_attachment_frame(carrier, str(chosen.get("attach_bone", ""))) * _vector(chosen.get("offset", [0, 0, 0]))
			if bool(chosen.get("ground_attachment", false)): at = _ground(at)
		if chosen.has("visible"): actor.visible = bool(chosen.visible)
		if role == "worker" and _definition.has("cart_accident"):
			var offset: Array = _cart_state.get("worker_presentation_offset", [0, 0, 0])
			if _replaying: offset = [-0.48, 0, 0.32]
			if offset.size() == 3: at = _ground(at + _vector(offset))
		var action := StringName(str(chosen.get("action", "idle")))
		if action == &"walk" and (progress >= 1.0 or from.distance_to(to) < 0.05):
			action = &"idle"
		var facing := str(chosen.get("face", ""))
		var face_point: Vector3 = _anchors.get(facing,
			(_actors[facing] as Node3D).global_position if _actors.has(facing) else _origin)
		face_point += _vector(chosen.get("face_offset", [0, 0, 0]))
		var direction: Vector3 = face_point - at
		var resting_yaw := _authoritative_yaw(actor, post.basis.get_euler().y) if role == "protagonist" \
			else post.basis.get_euler().y
		var yaw := atan2(-direction.x, -direction.z) if facing != "post" \
			and Vector2(direction.x, direction.z).length() > 0.05 else resting_yaw
		if not attached.is_empty() and _actors.has(attached) and chosen.has("attach_yaw_degrees"):
			yaw = (_actors[attached] as Node3D).global_rotation.y + deg_to_rad(float(chosen.attach_yaw_degrees))
		if actor.has_method("set_cinematic_presentation"):
			actor.call("set_cinematic_presentation", at, yaw, action,
				to.distance_to(from) / move_seconds if move_seconds > 0.0 and progress < 1.0 else 0.0)
			if actor.has_method("set_cinematic_action_elapsed"):
				actor.call("set_cinematic_action_elapsed", maxf(0.0, elapsed - float(chosen.get("at", 0.0))))
		else:
			actor.global_position = at
			actor.rotation.y = yaw
		_staged_actor_roles[role] = true

func _carry_attachment_frame(carrier: Node3D, bone_name: String) -> Transform3D:
	if not bone_name.is_empty():
		for node: Node in carrier.find_children("*", "Skeleton3D", true, false):
			var skeleton := node as Skeleton3D
			var bone := skeleton.find_bone(bone_name)
			if bone >= 0:
				var bone_world := skeleton.global_transform * skeleton.get_bone_global_pose(bone)
				# Follow the shoulder's bob without inheriting its arm swing/roll or
				# the imported mesh scale; carry offsets are authored in metres.
				return Transform3D(carrier.global_basis.orthonormalized(), bone_world.origin)
	return carrier.global_transform

func _apply_contract_briefing(snapshot: Dictionary, scene_id: String) -> void:
	if str(snapshot.get("kind", "")) != "contracts" or scene_id not in ["contracts.brief", "contracts.entry"]:
		return
	var row: Dictionary = (snapshot.get("contracts", {}) as Dictionary).get("current", {})
	var journey: Variant = row.get("journey")
	if not EloriaProtocol.ContractsProtocol.journey(journey):
		return
	var lines: Array = _definition.get("lines", [])
	if lines.size() == 1 and lines[0] is Dictionary:
		lines[0].erase("variants")
		lines[0].text = journey.description if scene_id == "contracts.brief" else journey.objective

func _line_text(line: Dictionary) -> String:
	var branch := str(_choice_state.get("selected", ""))
	var variants: Dictionary=line.get("variants",{})
	return str(variants.get(branch, variants.get(_variant,line.get("text",""))))

func _response_speaker() -> String:
	var speakers: Dictionary = _definition.get("response_speakers", {})
	return str(speakers.get(str(_choice_state.get("selected", "")), speakers.get(_variant,_definition.get("response_speaker", "Odo Fenn"))))

func _update_caption() -> void:
	_skip.text = "Skip to decision · Esc" if _inspection_error.is_empty() and _has_choice() and not _choice_completed else "Return to play · Esc"
	if _choice_waiting:
		_dialogue.set_content(_protagonist_name, _choice_dialog,
			_actors.get(str(_definition.get("choice_actor", "protagonist"))) as Node3D)
		_line_continue.hide()
		return
	var chosen: Dictionary = {}
	for line: Dictionary in _definition.get("lines", []):
		if float(line.get("at", 0.0)) > elapsed:
			break
		if not _beat_matches(line): continue
		chosen = line
	var speaker := str(chosen.get("speaker", ""))
	speaker=str((chosen.get("speaker_variants",{}) as Dictionary).get(_variant,speaker))
	var role := str(chosen.get("speaker_actor", ""))
	if role == "protagonist": speaker = _protagonist_name
	var text := _line_text(chosen)
	if _has_inspection() and not _replaying and elapsed >= float(_definition.get("inspection_wait_at", 24.0)) \
			and str(_inspection_state.get("status", "")) != "complete":
		speaker = _protagonist_name
		role = "protagonist"
		var subject := "cart" if str(_inspection_state.get("id", "")) == "cart_assessment" else "damaged landing"
		text = _inspection_error if not _inspection_error.is_empty() else \
			("Waiting for the story owner to inspect the %s…" % subject) if not bool(_choice_state.get("owner_is_you", false)) else \
			("Taking a closer look at the %s…" % subject)
		if str(_inspection_state.get("id", "")) == "rescue_family":
			speaker = "Elen Reed"
			role = "mother"
			text = _inspection_error if not _inspection_error.is_empty() else "Stay close, Liora. We’re getting you out of here."
	if _choice_completed and _has_choice() and elapsed < float(_definition.get("choice_response_until", _duration())):
		speaker = _response_speaker()
		role = str(_definition.get("response_actor", "odo"))
		text = str(_choice_state.get("response", ""))
		if text.is_empty():
			# Older recordings can lack a reply. Show their actual record in the
			# player's frame instead of inventing an NPC line or an obsolete task.
			speaker = _protagonist_name
			role = str(_definition.get("choice_actor", "protagonist"))
			text = "No answer was recorded for this scene."
			for option: Dictionary in _choice_state.get("options", []):
				if str(option.id) == str(_choice_state.get("selected", "")):
					text = "Recorded answer: " + str(option.label)
	if role.is_empty() and not speaker.is_empty():
		role = {"Odo Fenn": "odo", "Landing clerk": "clerk", "Dock foreman": "foreman",
			"Worker": "worker", "Works Hand": "worker", "Serit Voss": "voss"}.get(speaker, "")
		if role.is_empty():
			for candidate: String in _actors:
				if candidate.length() > 2 and speaker.to_lower().contains(candidate.to_lower()):
					role = candidate
					break
	var actor: Node3D = _actors.get(role) as Node3D
	_dialogue.set_line(speaker, text, actor if is_instance_valid(actor) else null)
	_offer_line_continue()
	_request_scene_events()

func _build_transcript() -> void:
	var lines: PackedStringArray = [str(_definition.get("title", "")), ""]
	for line: Dictionary in _definition.get("lines", []):
		if not _beat_matches(line): continue
		var speaker := str(line.get("speaker", ""))
		lines.append((speaker + ": " if not speaker.is_empty() else "") + _line_text(line))
	if _has_choice():
		lines.append(str(_choice_state.get("title", "Choose a rescue plan")))
		for option: Dictionary in _choice_state.options:
			lines.append(("[Recorded choice] " if str(option.id) == str(_choice_state.get("selected", "")) else "") \
				+ str(option.label) + ": " + str(option.detail))
		if not str(_choice_state.get("response", "")).is_empty():
			lines.append(_response_speaker() + ": " + str(_choice_state.response))
	_last_transcript = "\n\n".join(lines)
	transcript_changed.emit(_last_transcript)

func handle_input(event: InputEvent) -> bool:
	if not playing and _scene_handoff.is_empty():
		return false
	if event is InputEventKey and event.is_pressed() and not (event as InputEventKey).echo:
		if (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			if is_instance_valid(_transcript) and _transcript.visible:
				_transcript.hide()
			else:
				skip()
			return true
	# Let GUI navigation and buttons receive input; the host suppresses world hotkeys.
	return false

func skip() -> void:
	if not _scene_handoff.is_empty():
		_scene_handoff.seek_decision = true
		return
	# Keep native decisions in their cinematic dialogue. A seek only advances
	# presentation time; the normal inspection/choice barriers still authorize it.
	if playing and not _returning and _inspection_error.is_empty() and (
			(_has_choice() and not _choice_completed) \
			or (_has_inspection() and not _replaying and str(_inspection_state.get("status", "")) != "complete") \
			or (not _replaying and not (_definition.get("handoff", {}) as Dictionary).is_empty())):
		_seeking_decision = true
		_line_holding = false
		_line_advance_pending = false
		if is_instance_valid(_transcript): _transcript.hide()
		return
	_return_to_play("skipped")

func _return_to_play(reason: String) -> void:
	if _begin_scene_handoff(reason): return
	if playing and _uses_exit_fade():
		cancel(reason)
		return
	_stop_inspection()
	_line_holding = false
	if is_instance_valid(_line_continue): _line_continue.hide()
	if playing and reason in ["finished", "skipped"] and _keeps_exit_camera():
		cancel(reason)
	elif _returning:
		cancel(_return_reason)
	elif playing and _handoff_seconds("exit_seconds") > 0.0 and not reduced_motion:
		_returning = true
		_return_elapsed = 0.0
		_return_duration = minf(0.7, _handoff_seconds("exit_seconds"))
		_return_reason = reason
		_return_start = _capture_camera()
		_choice_dialog.hide()
		if is_instance_valid(_transcript):
			_transcript.hide()
		_skip.text = "Return now · Esc"
	else:
		cancel(reason)

func cancel(reason := "cancelled") -> void:
	if _begin_scene_handoff(reason): return
	var retaining_handoff := not _scene_handoff.is_empty() and ((bool(_scene_handoff.get("committing", false)) and reason == str(_scene_handoff.reason)) \
		or str(_scene_handoff.mode) == "fade" and reason == "map_changed")
	if not retaining_handoff: _scene_handoff.clear()
	if (pending or playing) and reason in ["finished", "skipped"] and _uses_exit_fade() and not _exit_fade_committing and not retaining_handoff:
		if _exit_fade.is_empty(): _begin_exit_fade(reason)
		return
	# Completed native state may arrive during the cosmetic fade-in. It must
	# finish revealing gameplay; explicit interruptions still clear immediately.
	if not _exit_fade_committing and not (reason == "inactive" and str(_exit_fade.get("phase", "")) == "in"):
		_clear_exit_fade()
	_stop_inspection()
	# A replacement may already have concealed its new cast in Main's spawn
	# path. Finishing the old presentation must not release the new one's lease.
	_release_entry_visibility(0, _run + ":" + _token if reason in ["replaced", "finished", "skipped"] else "")
	var owned := pending or playing
	var was_replay := _replaying
	if owned and not was_replay:
		var identity := _run + ":" + _token
		if reason in ["finished", "skipped"]:
			_handled[identity] = true
			_failed.erase(identity)
		elif reason in ["loading_timeout", "actor_lost", "camera_lost"]:
			_failed[identity] = reason
	var hide_departed := owned and not was_replay and reason in ["finished", "skipped"]
	if reason not in ["finished", "skipped"]: _release_handoff_visibility()
	var adopt := owned and reason in ["finished", "skipped"] and _keeps_exit_camera() \
		and is_instance_valid(_camera)
	if adopt and (reason == "skipped" or reduced_motion):
		# Even an early Skip or reduced-motion film starts combat from the final
		# static confrontation view. This samples visual cues, never events.
		elapsed = _duration()
		_camera_entry_elapsed = _duration()
		_resume_view.clear()
		_apply_actors()
		_apply_camera(true)
	var adopted_view := _capture_camera() if adopt else {}
	var followed_position := _local_position()
	var arrival := Vector3.INF
	if adopt and _local_actor != null:
		var local := _local_actor.get_ref() as Node3D
		if is_instance_valid(local) and _actors.get("protagonist") == local:
			arrival = local.global_position
	if owned:
		_last_return_reason = reason
		_last_playback_replay = was_replay
	var movement := _local_position() - _local_start if _camera_handoff() else Vector3.ZERO
	_returning = false
	_return_elapsed = 0.0
	_return_start.clear()
	_choice_waiting = false
	_seeking_decision = false
	_choice_pending_at = -1
	_line_holding = false
	_line_gate = -1.0
	_line_released.clear()
	_line_offer_to = -1.0
	_line_advance_pending = false
	if is_instance_valid(_line_continue): _line_continue.hide()
	if is_instance_valid(_inspection_retry): _inspection_retry.hide()
	if is_instance_valid(_choice_dialog): _choice_dialog.reset()
	if is_instance_valid(_choice_scroll): _choice_scroll.hide()
	_replay_requested_identity = ""
	_interactive_requested_identity = ""
	_replaying = false
	_replay_bindings.clear()
	_replay_nodes.clear()
	for role: String in _actors:
		var actor_value: Variant = _actors[role]
		if not is_instance_valid(actor_value):
			continue
		if _portrait_only_roles.has(role): continue
		var actor: Node3D = actor_value
		var departed: bool = hide_departed and role in _definition.get("hide_on_handoff", [])
		var original_visibility := bool(_visibility_posts.get(role, true))
		# Do not restore visible=true for even one frame before releasing poses.
		actor.visible = false if departed else original_visibility
		if actor.has_method("end_cinematic_presentation"):
			actor.call("end_cinematic_presentation")
		else:
			actor.global_transform = _posts[role]
		if departed:
			actor.hide()
			_handoff_hidden[actor.get_instance_id()] = {"node":weakref(actor),
				"visible":original_visibility,"native":_handoff_native_stamp(actor),
				"run":_run,"map":_map}
	_actors.clear()
	_posts.clear()
	_staged_actor_roles.clear()
	for visual: Variant in _replay_visuals.values():
		if is_instance_valid(visual):
			visual.hide()
			visual.process_mode = Node.PROCESS_MODE_DISABLED
	if adopt:
		adopt = bool(_rig.call("adopt_world_view", adopted_view, followed_position, arrival))
	if not _saved.is_empty() and not adopt:
		if is_instance_valid(_rig):
			var rig_pose: Transform3D = _saved.rig
			rig_pose.origin += movement
			_rig.global_transform = rig_pose
			for key: String in ["focus", "distance", "pitch_degrees", "yaw_degrees"]:
				if _saved[key] != null:
					_rig.set(key, _saved[key] + movement if key == "focus" and _saved[key] is Vector3 else _saved[key])
			if _rig.has_method("restore_follow_state"):
				_rig.call("restore_follow_state", _saved.get("follow_state", {}))
		if is_instance_valid(_camera):
			var camera_pose: Transform3D = _saved.camera
			camera_pose.origin += movement
			_camera.global_transform = camera_pose
			_camera.fov = float(_saved.fov)
			_camera.near = float(_saved.near)
			_camera.far = float(_saved.far)
	if not retaining_handoff:
		if not was_replay and not adopt and _returns_to_player(): _restore_player_camera()
		_player_camera.clear()
		_player_actor = null
	_saved.clear()
	_local_actor = null
	_reduced_view.clear()
	_resume_view.clear()
	pending = false
	playing = false
	if _layer != null:
		_layer.hide()
	if is_instance_valid(_dialogue) and not (retaining_handoff and bool(_scene_handoff.get("keep_dialogue",false))):
		_dialogue.reset()
	if is_instance_valid(_transcript):
		_transcript.hide()
	if _saved_focus != null:
		var control := _saved_focus.get_ref() as Control
		if is_instance_valid(control) and control.is_inside_tree() and control.is_visible_in_tree():
			control.grab_focus()
		_saved_focus = null
	if owned:
		if was_replay:
			replay_finished.emit(_token, reason)
		else:
			if reason in ["finished", "skipped"]:
				_ack_requested = true
			presentation_finished.emit(_token, reason)
	if reason in ["disconnected", "map_changed", "session_ended", "unavailable", "client_closed"]:
		_ack_identity = ""
		_ack_requested = false
		_clear_replay_cast()
	if reason not in ["finished", "skipped"]:
		_release_ambient()
	if retaining_handoff and str(_scene_handoff.get("mode", "")) == "fade": _set_exit_black(1.0)

func _handoff_native_stamp(actor: Node3D) -> Dictionary:
	var stamp := {"position":_authoritative_position(actor),
		"identity":actor.get_meta(&"identity_key", "")}
	for property: Dictionary in actor.get_property_list():
		var key := str(property.name)
		if key in ["actor_id", "_last_command_sequence"]: stamp[key] = actor.get(key)
	return stamp

func _release_cast_role(role: String) -> void:
	var value: Variant = _actors.get(role)
	if is_instance_valid(value) and not value.is_queued_for_deletion() and not _portrait_only_roles.has(role):
		var actor := value as Node3D
		var native_visibility := actor.visible
		if actor.has_method("end_cinematic_presentation"):
			actor.call("end_cinematic_presentation")
		elif _posts.has(role):
			actor.global_transform = _posts[role]
		# Parking and replacement own visibility now; do not resurrect the body.
		actor.visible = native_visibility
	_actors.erase(role)
	_posts.erase(role)
	_visibility_posts.erase(role)
	_portrait_only_roles.erase(role)
	_staged_actor_roles.erase(role)

func _release_handoff_visibility(key := 0) -> void:
	var keys: Array = [key] if key != 0 else _handoff_hidden.keys()
	for id: int in keys:
		if not _handoff_hidden.has(id): continue
		var lease: Dictionary = _handoff_hidden[id]
		var actor := (lease.node as WeakRef).get_ref() as Node3D
		if is_instance_valid(actor) and not actor.is_queued_for_deletion():
			actor.visible = bool(lease.visible)
		_handoff_hidden.erase(id)

func _update_handoff_visibility(snapshot: Dictionary, actor_nodes: Dictionary, current_map: String) -> void:
	for id: int in _handoff_hidden.keys():
		var lease: Dictionary = _handoff_hidden[id]
		var actor := (lease.node as WeakRef).get_ref() as Node3D
		if not is_instance_valid(actor) or actor.is_queued_for_deletion():
			_handoff_hidden.erase(id)
			continue
		if actor.visible:
			# A native owner explicitly showing this node supersedes our lease.
			_handoff_hidden.erase(id)
			continue
		var present := false
		for node: Variant in actor_nodes.values():
			if is_instance_valid(node) and node == actor:
				present = true
				break
		if not present:
			# Native removal may park this body hidden in the world. Relinquish
			# it without showing it; take_parked owns any later reappearance.
			_handoff_hidden.erase(id)
			continue
		if not bool(snapshot.get("active", false)) \
				or str(snapshot.get("run_id", "")) != str(lease.run) \
				or map_key(current_map) != str(lease.map) \
				or _handoff_native_stamp(actor) != lease.native:
			# A still-present native actor or a presentation boundary supersedes
			# our exact-node visibility override.
			_release_handoff_visibility(id)

func update_ambient(snapshot: Dictionary, actor_nodes: Dictionary, adapter: CoordinateAdapter,
		surface_sample: Callable, delta := 1.0 / 60.0) -> void:
	if is_active():
		return
	var cart: Dictionary = snapshot.get("cart", {})
	if bool(snapshot.get("active", false)) and int(snapshot.get("content_revision", 1)) == 2 \
			and map_key(str(snapshot.get("map", ""))) == "greenlight" and not cart.is_empty():
		_update_cart_ambient(snapshot, actor_nodes, adapter, surface_sample)
		return
	_release_cart_ambient()
	var mechanism: Dictionary = snapshot.get("mechanism", {})
	var lamps: Dictionary = snapshot.get("lamps", {})
	var lamps_hold := str(snapshot.get("kind", "")) == "lamps" \
		and map_key(str(snapshot.get("map", ""))) == "greenlight" \
		and "edda" in str(lamps.get("holder", "")).to_lower() and bool(lamps.get("holder_active", false))
	var wanted := bool(snapshot.get("active", false)) and map_key(str(snapshot.get("map", ""))) == "twinbrook" \
		and bool(mechanism.get("bypass_open", false)) and not bool(mechanism.get("crew_safe", false))
	wanted = wanted or bool(snapshot.get("active", false)) and lamps_hold
	var bindings: Dictionary = snapshot.get("actors", {})
	var actor_value: Variant = actor_nodes.get(int(bindings.get("edda" if lamps_hold else "voss", -1)))
	if not wanted or not is_instance_valid(actor_value) or not actor_value is Node3D:
		_release_ambient()
		return
	var actor: Node3D = actor_value
	if is_instance_valid(_ambient_actor) and _ambient_actor != actor:
		_release_ambient()
	if _ambient_actor != actor:
		_ambient_post = actor.global_transform
		_ambient_elapsed = 0.0
	_ambient_actor = actor
	_ambient_elapsed += maxf(0, delta)
	var post := _ambient_post.origin
	var face := post + Vector3.FORWARD
	var anchors: Dictionary = snapshot.get("anchors", {})
	var anchor: Array = anchors.get("gate", []) if lamps_hold else anchors.get("sluice_prop", anchors.get("bypass", []))
	var work: Array = anchors.get("edda_work", []) if lamps_hold else anchors.get("voss_work", [])
	if adapter != null:
		if work.size() == 2:
			post = adapter.tile_center(int(work[0]), int(work[1]))
		if anchor.size() == 2:
			face = adapter.tile_center(int(anchor[0]), int(anchor[1]))
	# The real companion must reach the held post first. The one-metre
	# reversible step only brings her hands to the already held gate surface.
	if lamps_hold and _ambient_elapsed <= maxf(0, delta) \
			and Vector2(actor.global_position.x - post.x, actor.global_position.z - post.z).length() > 0.8:
		_release_ambient()
		return
	var at := post + Vector3.BACK * minf(1.0, _ambient_elapsed / 0.8)
	if surface_sample.is_valid():
		var height: Variant = surface_sample.call(at)
		if typeof(height) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(height)):
			at.y = float(height)
		else:
			return
	var direction := face - at
	var yaw := atan2(-direction.x, -direction.z) if Vector2(direction.x, direction.z).length() > 0.05 else actor.rotation.y
	if actor.has_method("set_cinematic_presentation"):
		actor.call("set_cinematic_presentation", at, yaw, &"defend", 0.0)

func _update_cart_ambient(snapshot: Dictionary, actor_nodes: Dictionary, adapter: CoordinateAdapter,
		surface_sample: Callable) -> void:
	var cart: Dictionary = snapshot.cart
	var desired: Dictionary = {}
	if bool(cart.get("holder_active", false)) and str(cart.get("holder", "foreman")) == "foreman" \
			and not bool(cart.get("released", false)):
		desired.foreman = &"defend"
	if not bool(cart.get("treated", false)):
		desired.worker = &"injury_pinned"
	var bindings: Dictionary = snapshot.get("actors", {})
	for role: String in _cart_ambient.keys():
		var previous: Node3D = _cart_ambient[role]
		if not desired.has(role) or actor_nodes.get(int(bindings.get(role, -1))) != previous:
			if is_instance_valid(previous) and previous.has_method("end_cinematic_presentation"):
				previous.call("end_cinematic_presentation")
			_cart_ambient.erase(role)
	if adapter == null: return
	var tile: Array = cart.get("tile", [])
	if tile.size() != 2: return
	var face := adapter.tile_center(int(tile[0]), int(tile[1]))
	for role: String in desired:
		var value: Variant = actor_nodes.get(int(bindings.get(role, -1)))
		if not is_instance_valid(value) or not value is Node3D: continue
		var actor := value as Node3D
		if not actor.has_method("set_cinematic_presentation"): continue
		var at := _authoritative_position(actor)
		if role == "worker" and not bool(cart.get("released", false)):
			var offset: Array = cart.get("worker_presentation_offset", [0, 0, 0])
			if offset.size() == 3: at += _vector(offset)
		if surface_sample.is_valid():
			var height: Variant = surface_sample.call(at)
			if typeof(height) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(height)): continue
			at.y = float(height)
		var direction := face - at
		var yaw := atan2(-direction.x, -direction.z) if Vector2(direction.x, direction.z).length() > 0.05 else actor.rotation.y
		_cart_ambient[role] = actor
		actor.call("set_cinematic_presentation", at, yaw, desired[role], 0.0)

func _release_cart_ambient() -> void:
	for value: Variant in _cart_ambient.values():
		if is_instance_valid(value) and value.has_method("end_cinematic_presentation"):
			value.call("end_cinematic_presentation")
	_cart_ambient.clear()

func _release_ambient() -> void:
	_release_cart_ambient()
	if is_instance_valid(_ambient_actor) and _ambient_actor.has_method("end_cinematic_presentation"):
		_ambient_actor.call("end_cinematic_presentation")
	elif is_instance_valid(_ambient_actor):
		_ambient_actor.global_transform = _ambient_post
	_ambient_actor = null
	_ambient_elapsed = 0.0

func _apply_scene_variant() -> void:
	var first := true
	for shot: Dictionary in _definition.get("shots", []):
		var override: Dictionary = (shot.get("variants", {}) as Dictionary).get(_variant, {})
		shot.merge(override, true)
		# Returning to the rescue at the mine establishes its origin there too.
		# The original ramp origin is only a fallback for the original shots.
		if first and _scene_id.begins_with("measure.rescue.") and override.has("anchor"):
			_definition["anchor"] = shot["anchor"]
		first = false

func _required_anchor_keys() -> Array[String]:
	var keys: Array[String] = []
	if not _scene_id.begins_with("measure.rescue."):
		for key: String in _anchors: keys.append(key)
		return keys
	# A rescue snapshot includes the whole site's later quest destinations.
	# Only the current film's camera and staging need terrain before dialogue.
	var referenced := {str(_definition.get("anchor", "")): true}
	for shot: Dictionary in _definition.get("shots", []):
		referenced[str(shot.get("anchor", ""))] = true
	for cue: Dictionary in _definition.get("cues", []):
		for field: String in ["from", "destination", "face"]:
			referenced[str(cue.get(field, ""))] = true
	for key: String in referenced:
		if _anchors.has(key): keys.append(key)
	return keys

func _anchors_ready() -> bool:
	if not _surface_sample.is_valid():
		return true # Legacy scenes with no coordinate anchors use live actor posts.
	for key: String in _required_anchor_keys():
		var point: Vector3 = _anchors[key]
		var height: Variant = _surface_sample.call(point)
		if typeof(height) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(height)):
			return false
		point.y = float(height)
		_anchors[key] = point
	return true

func _ground(point: Vector3) -> Vector3:
	if _surface_sample.is_valid():
		var height: Variant = _surface_sample.call(point)
		if typeof(height) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(height)):
			point.y = float(height)
	return point

func reset_session() -> void:
	cancel("session_ended")
	if is_instance_valid(_rig) and _rig.has_method("reset_follow_offset"):
		_rig.call("reset_follow_offset")
	_handled.clear()
	_failed.clear()
	_token = ""
	_run = ""
	_map = ""

func _exit_tree() -> void:
	cancel("tree_exit")

static func _vector(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
