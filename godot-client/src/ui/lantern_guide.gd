extends Control
const TextColors := preload("res://src/ui/text_colors.gd")
const FieldReadout := preload("res://src/ui/campaign_field_readout.gd")
const CompactTracker := preload("res://src/ui/compact_quest_tracker.gd")
const TrackerSummary := preload("res://src/ui/quest_tracker_summary.gd")
const ItemNames := preload("res://src/state/item_names.gd")
const QuestWalk := preload("res://src/world/quest_conversation.gd")
## This overlay teaches the existing UI. It cannot perform gameplay actions
## or locally advance a quest. Tracking changes only its presentation; skipping
## or leaving still requires the server's existing prompt.

signal tracking_changed()
signal shortcut_requested()
signal map_requested()
signal journal_requested(title: String, campaign_id: String)
signal window_visibility_changed()

var main: Control
var card: PanelContainer
var heading: Label
var instruction: Label
var chapter: Label
var collapse: Button
var skip: Button
var help: Button
var untrack: Button
var hide_button: Button
var state: Dictionary = {}
var _untracked_quests: Dictionary = {}
var _hidden_windows: Dictionary = {}
var highlighted: Control
var compact := false
var docked := false
var manufacturing_rect := Rect2()
var campaign_content: Control
var _campaign: Dictionary = {}
var _campaign_choices: Dictionary = {}
var _prefer_campaign := false
var _campaign_signature := ""
var _contract_skills := {}
var _body: VBoxContainer
var _buttons: HFlowContainer
var _pending_campaign_kind := ""
var _pending_campaign_msec := 0
var _rescue_return_tracking: Dictionary = {}
var _tracker
var field_action: Dictionary = {}
var harvest_action: Callable
var recipe_action: Callable
var inspect_action: Callable
var trip_status: Callable
var _trip_caption := ""
var _next_contact_check := 0
var _pressed_action: Dictionary = {}
var quest_door_at: Callable
var _details_open := false
var _standard_scroll: ScrollContainer
var _standard_body: VBoxContainer

func attach_campaign(content: Control) -> void:
	campaign_content = content
	content.completion_dismissed.connect(_refresh)
	content.reparent(_body)
	_body.move_child(content,0)
	content.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	content.call("embed")
	content.call("host_tracker_recovery",_tracker.recovery_slot)
	_refresh()

func apply_campaign(snapshot: Dictionary) -> void:
	var previous_identity := campaign_identity()
	var previous_kind := str(_campaign.get("kind", "opening"))
	var incoming_kind := str(snapshot.get("kind", "opening"))
	if incoming_kind == "rescue" and previous_kind != "rescue" and has_campaign():
		_rescue_return_tracking = {"identity":previous_identity, "prefer":_prefer_campaign}
	if not _pending_campaign_kind.is_empty() and not str(snapshot.get("run_id", "")).is_empty() \
			and str(snapshot.get("kind", "opening")) == _pending_campaign_kind \
			and Time.get_ticks_msec() - _pending_campaign_msec <= 30000:
		_campaign_choices[str(snapshot.get("kind", "opening")) + ":" + str(snapshot.run_id)] = true
		_prefer_campaign = true
		_pending_campaign_kind = ""
	_campaign = snapshot
	if incoming_kind == "contracts":
		_contract_skills[campaign_identity()] = str(EloriaProtocol.ContractsProtocol.current(snapshot).get("skill",snapshot.get("key","")))
	if bool(snapshot.get("active", false)) and not _campaign_choices.has(campaign_identity()):
		_campaign_choices[campaign_identity()] = true
		_prefer_campaign = true
	if incoming_kind != "rescue" and campaign_identity() == str(_rescue_return_tracking.get("identity", "")):
		_prefer_campaign = bool(_rescue_return_tracking.get("prefer", false))
		_rescue_return_tracking.clear()
	var entry := campaign_entry()
	var signature := JSON.stringify([entry, landing_offer()])
	_refresh()
	if signature != _campaign_signature:
		_campaign_signature = signature
		tracking_changed.emit()

func campaign_identity() -> String:
	return str(_campaign.get("kind", "opening")) + ":" + str(_campaign.get("run_id", "lead"))

func reset_contracts(skills: Array) -> void:
	for identity: String in _contract_skills.keys():
		if str(_contract_skills[identity]) not in skills: continue
		_campaign_choices.erase(identity)
		_hidden_windows.erase("campaign:"+identity)
		_contract_skills.erase(identity)
	var current_skill := str(EloriaProtocol.ContractsProtocol.current(_campaign).get("skill",_campaign.get("key","")))
	if str(_campaign.get("kind","")) == "contracts" and current_skill in skills:
		_campaign = {}; _prefer_campaign = false; _details_open = false; _campaign_signature = ""
	_refresh(); tracking_changed.emit()

## The server sends availability near the landing contacts before the
## player accepts. This has no expedition, stage or objective to track.
func landing_offer() -> bool:
	if not _campaign.get("available", false) or _campaign.get("kind", "opening") != "opening":
		return false
	var party: Dictionary = _campaign.get("party", {})
	return not (_campaign.get("active", false) or _campaign.get("started", false)
		or party.get("can_join", false) or party.get("can_start_own", false)) \
		and str(_campaign.get("run_id", "")).is_empty() and str(_campaign.get("title", "")).is_empty() \
		and str(_campaign.get("hint", "")).is_empty() and _campaign.get("travel", {}).is_empty() \
		and _campaign.get("scene", {}).is_empty()

func has_campaign() -> bool:
	if landing_offer():
		return false
	if str(_campaign.get("kind","")) == "contracts" \
			and str((_campaign.get("contracts",{}) as Dictionary).get("tracked_id","")) != str(_campaign.get("run_id","")) \
			and ((_campaign.get("contracts",{}) as Dictionary).get("encounter",{}) as Dictionary).is_empty() \
			and (_campaign.get("scene",{}) as Dictionary).is_empty(): return false
	if str(_campaign.get("kind", "")) == "shelves" and bool(_campaign.get("completed", false)) and not bool(_campaign.get("active", false)): return false
	# Map membership keeps the ending and Return action alive. It must not
	# fabricate an active journal quest after the server archives this account.
	if rescue_completed():
		return false
	var party: Dictionary = _campaign.get("party", {})
	return not _campaign.is_empty() and (bool(_campaign.get("active", false)) \
		or bool(_campaign.get("available", false)) \
		or not (_campaign.get("travel", {}) as Dictionary).is_empty() \
		or bool(party.get("can_join", false)) or bool(party.get("can_start_own", false)))

func rescue_completed() -> bool:
	return str(_campaign.get("kind", "")) == "rescue" and str(_campaign.get("key", "")) != "rescue_checkin" \
		and bool(_campaign.get("completed", false))

func campaign_entry() -> Dictionary:
	if not has_campaign():
		return {}
	var travel: Dictionary = _campaign.get("travel", {})
	var adoption: Dictionary = _campaign.get("adoption", {})
	var objective := FieldReadout.instructions(_campaign)
	if str(adoption.get("state", "")) == "pending":
		objective += "\n\nYour account: " + str(adoption.get("summary", "Choose whether to record this shared outcome."))
		if not bool(adoption.get("can_adopt", false)):
			objective += "\n" + str(adoption.get("reason", "Complete your own field practice first."))
	var map := EloriaProtocol.map_id_from_reference(str(travel.get("map", _campaign.get("map", ""))))
	var location := map.replace("_", " ").capitalize() if not map.is_empty() else "Field expedition"
	if str(_campaign.get("kind", "")) == "rescue" and map == "landfall_insides":
		location = "Lantern Mine"
	return {"title":str(_campaign.get("title", "The Missing Measure")), "objective":objective,
		"location":location,
		"_campaign":true, "_campaign_identity":campaign_identity(),
		"_exact_title":str(_campaign.get("kind", "opening")) in ["opening", "rescue", "shelves","contracts"]}

func is_campaign_tracked() -> bool:
	return has_campaign() and bool(_campaign_choices.get(campaign_identity(), false))

func using_campaign() -> bool:
	return _prefer_campaign and is_campaign_tracked()

func set_campaign_tracked(tracked: bool) -> void:
	if not has_campaign():
		return
	if str(_campaign.get("kind","")) == "contracts":
		var accepted: Array = (_campaign.get("contracts",{}) as Dictionary).get("accepted",[])
		if accepted.any(func(entry: Dictionary) -> bool: return str(entry.id) == str(_campaign.get("run_id",""))):
			Network.contract_request("track" if tracked else "untrack",str(_campaign.get("run_id","")) if tracked else "")
			return
		# A temporary helping view is not a fourth personal assignment. Closing
		# its guidance must not untrack the helper's own saved contract.
	_campaign_choices[campaign_identity()] = tracked
	_prefer_campaign = tracked
	if tracked:
		_hidden_windows.erase("campaign:" + campaign_identity())
	_refresh()
	tracking_changed.emit()

func _window_identity() -> String:
	if using_campaign() or rescue_completed() and bool(_campaign.get("active", false)):
		return "campaign:" + campaign_identity()
	var title := quest_title()
	return "quest:" + title if not title.is_empty() else ""

func is_window_hidden(identity := "") -> bool:
	return _hidden_windows.has(_window_identity() if identity.is_empty() else identity)

func hide_window() -> void:
	var identity := _window_identity()
	if identity.is_empty():
		return
	_hidden_windows[identity] = true
	_refresh()
	window_visibility_changed.emit()

func show_window() -> void:
	_hidden_windows.erase(_window_identity())
	_refresh()
	window_visibility_changed.emit()

## A job picked explicitly in Training can have been hidden on an earlier
## visit. The server still chooses and sends the actual guide and marker.
func follow_dispatch(title: String) -> void:
	_hidden_windows.erase("quest:" + title)
	prefer_standard_quest()
	window_visibility_changed.emit()

func prefer_standard_quest() -> void:
	_prefer_campaign = false
	if str(_campaign.get("kind", "")) == "rescue" and not _rescue_return_tracking.is_empty():
		_rescue_return_tracking.prefer = false
	_refresh()

func follow_campaign_request(action: String) -> void:
	# Explicitly beginning/joining from a pinned contact card follows that new
	# run; mere availability at a contact never pins a card by itself.
	if using_campaign() and str(_campaign.get("run_id", "")).is_empty() \
			and action in ["start", "resume", "join", "bank", "road", "lamps", "rescue", "shelves"]:
		_pending_campaign_kind = str(_campaign.get("kind", "opening"))
		_pending_campaign_msec = Time.get_ticks_msec()

func request_campaign_replay() -> void:
	if is_instance_valid(campaign_content):
		campaign_content.call("request_replay")

func configure(owner_ui: Control) -> void:
	main = owner_ui
	# The highlight is decorative; only the card participates in hit testing.
	z_index = 240
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tracker = CompactTracker.new()
	_tracker.configure()
	# Campaign and tutorial bodies already provide their one bounded scroll.
	_tracker.use_details_scroll(false)
	card = _tracker
	card.name = "TutorialInstruction"
	card.z_as_relative = false
	card.z_index = 8
	card.position = Vector2(maxf(16, get_viewport_rect().size.x-310-96), 62)
	card.custom_minimum_size.x = 300
	add_child(card)
	_body = _tracker.details
	heading = _tracker.heading
	collapse = _tracker.collapse
	untrack = _tracker.untrack_button
	hide_button = _tracker.hide_button
	_tracker.compact_toggled.connect(func(value: bool) -> void:
		compact = value
		if compact: _details_open = false
		_refresh())
	_tracker.instructions_toggled.connect(func(value: bool) -> void:
		_details_open = value
		if value: compact = false
		_refresh())
	_tracker.replay_requested.connect(request_campaign_replay)
	_tracker.encounter_leave_requested.connect(func() -> void:
		if is_instance_valid(campaign_content): campaign_content.call("request_contract_leave"))
	_tracker.hide_requested.connect(hide_window)
	_tracker.map_requested.connect(func() -> void: map_requested.emit())
	_tracker.journal_requested.connect(func() -> void:
		journal_requested.emit(quest_title(), campaign_identity() if using_campaign() else ""))
	_tracker.shortcut.button_down.connect(func() -> void: _pressed_action = _shortcut_identity())
	_tracker.shortcut.pressed.connect(func() -> void:
		var pressed := _pressed_action
		_pressed_action = {}
		if (pressed == _shortcut_identity() or (pressed.is_empty() and field_action.is_empty())) \
				and _tracker.shortcut.is_visible_in_tree():
			shortcut_requested.emit()
	)
	_tracker.untrack_requested.connect(func() -> void:
		set_campaign_tracked(false) if using_campaign() else set_quest_tracked(false))
	_standard_scroll = ScrollContainer.new()
	_standard_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_standard_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_standard_scroll.custom_minimum_size.y = 120
	_body.add_child(_standard_scroll)
	_standard_body = VBoxContainer.new()
	_standard_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_standard_body.add_theme_constant_override("separation",7)
	_standard_scroll.add_child(_standard_body)
	chapter = Label.new()
	TextColors.bind(chapter, "guide_heading")
	chapter.add_theme_font_size_override("font_size", 12)
	_standard_body.add_child(chapter)
	instruction = Label.new()
	instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instruction.add_theme_font_size_override("font_size", 14)
	_standard_body.add_child(instruction)
	var buttons := HFlowContainer.new()
	_buttons = buttons
	_standard_body.add_child(buttons)
	skip = Button.new()
	skip.name = "SkipTutorial"
	skip.text = "Skip tutorial…"
	skip.pressed.connect(func(): Network.tutorial_ui(2))
	buttons.add_child(skip)
	help = Button.new()
	help.text = "Ask Nash"
	help.pressed.connect(func(): Network.tutorial_ui(6))
	buttons.add_child(help)
	hide()

func apply_state(value: Dictionary) -> void:
	state = value.duplicate(true)
	_refresh()
	tracking_changed.emit()

## Guide payload titles describe the current step; the journal uses the quest's
## stable title. Keep the player's choice across objective and chapter updates.
func quest_title() -> String:
	if using_campaign():
		return str(campaign_entry().get("title", "The Missing Measure"))
	if not bool(state.get("active", false)):
		return ""
	match str(state.get("tutorial", "")):
		"signed_ashore": return "Signed Ashore"
		"watchpost": return "Help for the Watchpost"
		"borrowed_sky": return "The Borrowed Sky"
		"second_bell": return "The Second Bell"
		"followup", "field_dispatch": return str(state.get("adventure", state.get("title", "")))
	return "The Last Lantern"

func is_quest_tracked() -> bool:
	if using_campaign():
		return true
	var title := quest_title()
	if str(state.get("tutorial", "")) == "field_dispatch":
		return not title.is_empty()
	return not title.is_empty() and not _untracked_quests.has(title)

func set_quest_tracked(tracked: bool) -> void:
	# The ordinary journal selects its own guide without changing the saved
	# local choice for an expedition or a server-owned field dispatch.
	_prefer_campaign = false
	var title := quest_title()
	if title.is_empty():
		return
	if str(state.get("tutorial", "")) == "field_dispatch":
		# Dispatch tracking is saved by the server and also controls its marker.
		var error := Network.send_chat("#quests track " + title if tracked else "#quests untrack")
		if error != OK:
			AppState.append_local_message("Could not update quest tracking. Reconnect and try again.")
		return
	if tracked:
		_untracked_quests.erase(title)
		_hidden_windows.erase("quest:" + title)
	else:
		_untracked_quests[title] = true
	_refresh()
	tracking_changed.emit()

func _shortcut_identity() -> Dictionary:
	if not field_action.is_empty():
		return field_action
	return {"key":state.get("key"), "control":state.get("control"), "item":state.get("item"),
		"skill":state.get("recipe_skill"), "count":state.get("count"), "required":state.get("required"),
		"draft":state.get("draft")}


func current_action(guide: Dictionary) -> Dictionary:
	var action := _field_target(guide)
	if action.get("kind") == "travel" and trip_status.is_valid():
		var status: Dictionary = trip_status.call(action)
		if status.get("unavailable", false):
			return {}
		if not status.is_empty():
			action.run = not status.running
			action.label = "" if status.running else "Run there"
			action.tip = "" if status.running else "Run the rest of the way to the same marker."
	return action


## The open recipe or item is the current instruction. Leave the destination
## glow, trail and map pins in place, but avoid a second title behind the card.
func window_pin() -> int:
	if field_action.get("kind") not in ["inspect", "recipe"] or not card.is_visible_in_tree():
		return -1
	return QuestWalk.GUIDE_PINS.get(state.get("tutorial"), -1)


func _trip_progress(action: Dictionary) -> String:
	if action.has("run") and trip_status.is_valid():
		var status: Dictionary = trip_status.call(action)
		if status.has("tiles"):
			return "%s · %d %s" % ["Running" if status.running else "Walking", status.tiles,
				"tile" if status.tiles == 1 else "tiles"]
	return ""


func _field_target(guide: Dictionary) -> Dictionary:
	if using_campaign():
		return QuestWalk.campaign_action(_campaign, quest_door_at)
	if guide.get("control") == "manufacture" and recipe_action.is_valid():
		var recipe: Dictionary = recipe_action.call(guide)
		if not recipe.is_empty(): return recipe
	if guide.get("control") == "inventory" and inspect_action.is_valid():
		var pack: Dictionary = inspect_action.call(guide)
		if not pack.is_empty(): return pack
	if guide.get("active", false) and not guide.get("paused", false) and harvest_action.is_valid():
		var gather: Dictionary = harvest_action.call(guide)
		if not gather.is_empty():
			return gather
	return QuestWalk.guide_action(guide)


func _apply_action(summary: Dictionary, action: Dictionary) -> void:
	field_action = action
	_trip_caption = _trip_progress(action)
	if not _trip_caption.is_empty():
		summary.counter = _trip_caption
	if not action.is_empty():
		summary.shortcut = action.label
		summary.shortcut_tip = action.tip
		summary.show_map = action.kind not in ["map", "recipe", "inspect"]
		if action.has("objective"): summary.objective = action.objective


func _refresh_action() -> void:
	if _tracker.shortcut.button_pressed or Time.get_ticks_msec() < _next_contact_check:
		return
	_next_contact_check = Time.get_ticks_msec() + 150
	if field_action != current_action(state) or _trip_caption != _trip_progress(field_action):
		_refresh()


func _refresh() -> void:
	if card == null:
		return
	var complete := rescue_completed() and bool(_campaign.get("active", false))
	var campaign := using_campaign() or complete
	if is_instance_valid(campaign_content):
		campaign_content.visible = campaign and (complete or _details_open) and bool(campaign_content.call("presentation_available"))
		campaign_content.call("set_tracker_details_open",_details_open or complete)
	_tracker.recovery_slot.visible = campaign and not complete
	if campaign:
		visible = AppState.authenticated and is_instance_valid(campaign_content) \
			and bool(campaign_content.call("presentation_available")) and (complete or not is_window_hidden())
		card.visible = visible
		chapter.hide()
		_standard_scroll.hide()
		campaign_content.call("embed_instruction", instruction)
		instruction.text = "But maybe you should check in on Liora later to see how she is feeling." if complete else str(campaign_entry().get("objective", ""))
		instruction.show()
		skip.hide()
		help.hide()
		var summary := TrackerSummary.campaign(_campaign,AppState.current_map)
		_apply_action(summary, {} if complete else current_action(state))
		_tracker.recovery_slot.visible = not complete and not _details_open and not (summary.get("recovery",{}) as Dictionary).is_empty()
		_tracker.apply_presentation("Quest complete!" if complete else str(_campaign.get("title","The Missing Measure")),
			summary,compact,_details_open,bool(campaign_content.get("_replay_available")),bool(campaign_content.get("_replay_retry")),complete)
		_tracker.set_encounter_exit(campaign_content.call("contract_exit_action"))
		return
	_tracker.set_encounter_exit()
	if instruction.get_parent() != _standard_body:
		instruction.reparent(_standard_body)
		_standard_body.move_child(instruction,1)
		instruction.custom_minimum_size.x = 0
	chapter.show()
	_standard_scroll.show()
	visible = AppState.authenticated and is_quest_tracked() and not is_window_hidden()
	card.visible = visible
	if not visible: return
	var road := str(state.get("tutorial", "")) == "followup"
	var field := str(state.get("tutorial", "")) == "field_dispatch"
	skip.visible = not field
	var sky := str(state.get("tutorial", "")) == "borrowed_sky"
	var second_bell := str(state.get("tutorial", "")) == "second_bell"
	# Signed Ashore is guided by Nash, so the card offers "Ask Nash";
	# it runs on the live isle rather than a practice copy, so leaving is a skip.
	var signed_ashore := str(state.get("tutorial", "")) == "signed_ashore"
	var watchpost := str(state.get("tutorial", "")) == "watchpost"
	help.visible = second_bell or sky or road or signed_ashore or watchpost or field
	help.text = "Quest help" if watchpost else "Ask " + str(state.get("guide", "Guide")) if road else "Ask Sera" if sky else "Ask Nash"
	skip.text = "Leave tutorial…" if second_bell or sky or road else "Skip tutorial…"
	if field:
		help.text = "Quest help"
	chapter.text = ("HELP FOR THE WATCHPOST" if watchpost else str(state.get("adventure", "PRACTICE")).to_upper() if road else "THE BORROWED SKY" if sky else "THE SECOND BELL" if second_bell else str(state.get("chapter", "SIGNED ASHORE")) if signed_ashore else "THE LAST LANTERN") + "  ·  %d / %d" % [int(state.get("stage", 1)), int(state.get("total", 28))]
	if field:
		chapter.text = "MAIN WORLD DISPATCH  ·  %d / %d" % [int(state.get("stage",1)),int(state.get("total",1))]
	instruction.text = str(state.get("hint", ""))
	if field and state.get("control") == "inventory":
		instruction.text = ItemNames.in_text(instruction.text)
	if field and state.has("challenge") and compact:
		instruction.text += "\n" + str(state.challenge)
	if road:
		instruction.text += "\nSeparate practice character · checkpoint saved"
	if sky:
		instruction.text += "\nBorrowed attunement · practice only"
	if second_bell:
		instruction.text += "\nBellwatch: %d invaders%s" % [int(state.get("remaining", 0)), " · another wave pending" if bool(state.get("pending", false)) else ""]
	var needed := int(state.get("required", 1))
	# Signed Ashore counts every fact that needs more than one (5 Olives,
	# 3 Lemons sold, 2 points spent); the Lantern keeps its four counted steps.
	if needed > 1 and (road or field or watchpost or signed_ashore or str(state.get("key", "")) in ["reed", "quartz", "take_reed", "attribute", "sage"]):
		instruction.text += "\nProgress: %d / %d" % [int(state.get("count", 0)), needed]
	instruction.show()
	var standard := TrackerSummary.guide(state)
	if (field or watchpost or signed_ashore) and not bool(state.get("paused", false)):
		match "world" if state.has("waypoint") else str(state.get("control", "")):
			"world":
				if watchpost and state.get("key") == "sage" and needed > int(state.get("count", 0)):
					var left := needed - int(state.get("count", 0))
					standard.objective = "Gather %d%s Sage in the marked meadow." % [
						left, " more" if left < needed else ""]
					standard.shortcut = "View map"
					standard.shortcut_tip = "Find the Sage meadow by Ilyon's post."
			"manufacture":
				if state.has("recipe_skill") and not str(state.get("item", "")).is_empty():
					standard.shortcut = "Open recipe"
					if watchpost:
						standard.objective = "Mix 2 Sage and 1 Cloth Roll into a Bandage using Potion."
					standard.shortcut_tip = "Fill in the remaining quantity in Mixing. You choose when to mix."
			"inventory": standard.shortcut = "Open pack"
			"stats": standard.shortcut = "Statistics"
			"knowledge": standard.shortcut = "Knowledge"
			"map":
				standard.shortcut = "View map"
				standard.shortcut_tip = "Find the gate on the map." if signed_ashore else "Choose a crossing and check where it leads."
			"chat":
				standard.shortcut = "Open chat"
				match state.get("draft", ""):
					"mail_send":
						standard.shortcut = "Write letter"
						standard.shortcut_tip = "Start a letter to Hemmen in an empty chat box. You write the report and send it."
					"beam":
						standard.shortcut = "Prepare beam"
						standard.shortcut_tip = "Put #beam me in an empty chat box for review. Press Enter when ready."
			"spells": standard.shortcut = "Spellbook"
			"summoning": standard.shortcut = "Summoning"
		# A short second instruction can tell hunters what to keep before
		# they leave a bag behind. The tooltip retains the full directions.
		var hunt: bool = state.get("control") == "world" and int(state.get("target_actor", 0)) > 0
		if field and (hunt or state.get("control") in ["spells", "summoning"] or (
				state.has("recipe_skill") and str(state.get("target_id", "")).is_empty())):
			var hint := str(state.get("hint", ""))
			var end := hint.find(". ")
			if end > 0:
				if hunt:
					var second := hint.find(". ", end + 2)
					if second == -1: second = hint.length() - 1
					if second < 64: end = second
				standard.objective = hint.left(end + 1)
		if (field or signed_ashore) and not str(state.get("next_step", "")).is_empty():
			standard.objective = state.next_step
		if field and state.get("control") == "inventory":
			standard.objective = ItemNames.in_text(standard.objective)
			standard.full_objective = ItemNames.in_text(standard.full_objective)
	_apply_action(standard, current_action(state))
	_tracker.apply_presentation(quest_title(),standard,compact,_details_open)

func _node(name: String) -> Control:
	# The native manufacturing builder moves these nodes into its side pane,
	# so their scene-unique owner lookup is no longer available afterwards.
	if name == "ManufacturingMixOne": return main.get("manufacturing_mix_one") as Control
	if name == "ManufacturingDetail":
		var workspace: Control = main.get("mixing_workspace")
		if workspace != null and workspace.ready_to_layout: return workspace.groups.details
		return main.get("manufacturing_detail") as Control
	return main.get_node_or_null("%"+name) as Control

func _visible(node: Control) -> bool:
	return is_instance_valid(node) and node.is_visible_in_tree()

func _item_button() -> Control:
	# Equipped positions are allocated by the server and depend on what
	# was worn first. Backpack names don't include equipped items.
	if state.has("equipment_slot"):
		var equipment: Array = main.get("equipment_slot_buttons")
		var index := int(state.equipment_slot) - 36
		if index >= 0 and index < equipment.size():
			return equipment[index] as Control
	var wanted := str(state.get("item", ""))
	var buttons: Array = main.get("inventory_slot_buttons")
	for raw: Variant in AppState.inventory_names:
		var slot := int(raw)
		if str(AppState.inventory_names[raw]) == wanted and slot >= 0 and slot < buttons.size():
			return buttons[slot] as Control
	return _node("InventoryGrid")

func _selected_item(list: ItemList) -> String:
	var selected := list.get_selected_items()
	return list.get_item_text(selected[0]) if not selected.is_empty() else ""

func control_for_step() -> Control:
	if state.has("waypoint"):
		return null
	match str(state.get("control", "world")):
		"summoning":
			var summons: Control = main.get("summoning_window")
			if state.get("tutorial") == "field_dispatch" and summons != null and summons.is_open():
				return summons.training_target(str(state.get("item", "")))
			return _node("SummoningButton")
		"perks":
			if not _visible(_node("StatsPanel")): return _node("StatsButton")
			var rows: Control = main.get("perk_rows")
			return rows if _visible(rows) else _node("StatsTabs")
		"spells": return _node("SpellsButton")
		"quickbar":
			var bar: Control = main.get("casting_bar")
			if not is_instance_valid(bar): return null
			return bar.get("panel") as Control if _visible(bar.get("panel")) else bar.get("launcher") as Control
		"spell_ring", "ring_power", "ring_target":
			var ring: Control = main.get("spell_wheel")
			if _visible(ring):
				if state.control == "ring_power": return ring.get("_power_label") as Control
				if state.control == "ring_target": return ring.get("_scope_bar") as Control
				return ring.get("_heading") as Control
			var bar: Control = main.get("casting_bar")
			if not is_instance_valid(bar): return _node("SpellsButton")
			return bar.get("wheel_button") as Control if _visible(bar.get("panel")) else bar.get("launcher") as Control
		"map": return _node("MapButton")
		"chat": return _node("ChatInput")
		"ranging": return _node("RangingButton")
		"counters": return _node("StatsTabs") if _visible(_node("StatsPanel")) else _node("StatsButton")
		"inventory": return _item_button() if _visible(_node("InventoryPanel")) else _node("InventoryButton")
		"stats":
			if not _visible(_node("StatsPanel")): return _node("StatsButton")
			var body := main.get("stats_character") as Control
			if _visible(body) and str(state.get("key", "")) == "cancel":
				for candidate: Node in body.get_children():
					var minus := candidate.get_node_or_null("Remove") as Button
					if _visible(minus) and not minus.disabled: return minus
			var confirm := main.get("stats_pickpoint_confirm") as Button
			if _visible(confirm) and not confirm.disabled: return confirm
			var row := main.find_child("Row" + (str(state.get("item", "matter")) if str(state.get("tutorial", "")) == "followup" else "matter"), true, false)
			var plus := row.get_node_or_null("Spend") as Control if row else null
			if _visible(plus) and _highlight_rect(plus).encloses(plus.get_global_rect()): return plus
			# Highlight another visible attribute when the first has scrolled away.
			if _visible(body):
				for candidate: Node in body.get_children():
					if not str(candidate.get_meta("allocation", "")).begins_with("attribute:"): continue
					var button := candidate.get_node_or_null("Spend") as Control
					if _visible(button) and _highlight_rect(button).encloses(button.get_global_rect()): return button
			return _node("StatsTabs")
		"manufacture":
			if not _visible(_node("ManufacturingPanel")): return _node("ManufacturingButton")
			if field_action.get("kind") == "recipe":
				return _node("ManufacturingMixOne") if field_action.command == "mix" else null
			var list := _node("ManufacturingList") as ItemList
			# The Lantern only ever makes a Torch; the others name the recipe
			# (Signed Ashore mixes a Wood Plank before its Torch).
			var wanted := str(state.get("item", "Torch")) if str(state.get("tutorial", "")) in ["followup", "signed_ashore", "watchpost", "field_dispatch"] else "Torch"
			return _node("ManufacturingMixOne") if not wanted.is_empty() and _selected_item(list).contains(wanted) else list
		"deposit", "withdraw":
			if not _visible(_node("StoragePanel")): return null
			var deposit := str(state.control) == "deposit"
			var list := _node("StorageInventory" if deposit else "StorageItems") as ItemList
			if not _selected_item(list).contains(str(state.get("item", ""))): return list
			var quantity := _node("StorageQuantity") as SpinBox
			if int(quantity.value) != int(state.get("required", 1)): return quantity
			return _node("StorageDeposit" if deposit else "StorageWithdraw")
		"loot": return _node("InventoryGetAll") if _visible(_node("InventoryGetAll")) else null
		"dialogue": return _node("DialogueOptions")
		"merchant":
			var ext: Control = main.get("extension_windows")
			var panel := ext.get("merchant_panel") as Control
			if not _visible(panel): return null
			var desired := "sell" if str(state.get("key", "")) == "sell" else "buy"
			if str(ext.get("_merchant_mode")) != desired:
				return panel.find_child("MerchantSellMode" if desired=="sell" else "MerchantBuyMode",true,false) as Control
			var list := panel.find_child("MerchantBackpack" if desired == "sell" else "MerchantList",true,false) as ItemList
			return panel.find_child("MerchantTrade",true,false) as Control if _selected_item(list).contains(str(state.get("item",""))) else list
	return null

func _process(_delta: float) -> void:
	if not docked: _restore_card_layer()
	if using_campaign():
		if docked:
			card.reparent(self)
			_restore_card_layer()
			docked = false
		highlighted = null
		if not AppState.authenticated:
			card.hide()
			hide()
			return
		if visible:
			_refresh_action()
			var area := get_viewport_rect().size
			var width := minf(340 if compact else 300,maxf(190,area.x - 24))
			_set_tracker_width(width)
			card.position = Vector2(maxf(12, area.x-width-96), clampf(62, 8, maxf(8, area.y-card.size.y-12)))
			_fit_floating_card()
		queue_redraw()
		return
	var manufacturing := _node("ManufacturingPanel")
	var workspace: Control = main.get("mixing_workspace")
	var custom_mixing: bool = workspace != null and workspace.ready_to_layout
	var should_dock := visible and _visible(manufacturing) and not custom_mixing
	if should_dock != docked:
		docked = should_dock
		var detail: Control = main.get("manufacturing_detail")
		if docked:
			var side: VBoxContainer = main.get("manufacturing_side")
			manufacturing_rect = manufacturing.get_rect()
			card.reparent(side)
			card.z_as_relative = true
			card.z_index = 0
			side.move_child(card, 0)
			detail.custom_minimum_size.y = 120
		else:
			card.reparent(self)
			_restore_card_layer()
			detail.custom_minimum_size.y = 120
			manufacturing.position = manufacturing_rect.position
			manufacturing.size = manufacturing_rect.size
	if not AppState.authenticated:
		card.hide()
		hide()
		return
	if not visible: return
	# A map walk can bring the giver into reach without a new guide packet.
	# Keep the original action under a held pointer until it is released.
	if state.has("waypoint") or state.get("control") in ["world", "dialogue", "manufacture", "inventory"] or state.get("tutorial") == "signed_ashore":
		_refresh_action()
	highlighted = control_for_step()
	if docked:
		_set_tracker_width(340 if compact else 300)
		manufacturing.size.y = get_viewport_rect().size.y - WindowDrag.RESERVED_BOTTOM_BAR - 16
		manufacturing.position.y = 8
		queue_redraw()
		return
	# Start at the upper right, clear of chat and the resource rail, and move
	# beside an open gameplay panel if it covers the controls being taught.
	var area := get_viewport_rect().size
	var width := 340.0 if compact else 300.0
	card.position = Vector2(maxf(16, area.x-width-96),
		clampf(62, 8, maxf(8, area.y-card.size.y-110)))
	var panels: Array[Control] = []
	for key in ["InventoryPanel", "StoragePanel", "ManufacturingPanel", "StatsPanel", "DialoguePanel"]:
		panels.append(_node(key))
	var ranging: Control = main.get("ranging_window")
	if is_instance_valid(ranging): panels.append(ranging.panel)
	var book: Control = main.get("spells_window")
	if is_instance_valid(book): panels.append(book.panel)
	var spell_bar: Control = main.get("casting_bar")
	if is_instance_valid(spell_bar):
		panels.append(spell_bar.panel if _visible(spell_bar.panel) else spell_bar.launcher)
	var ext: Control = main.get("extension_windows")
	var summons: Control = main.get("summoning_window")
	panels.append_array([summons.panel, ext.get("detail_panel"), ext.get("party_panel"),
		ext.get("market_panel"), ext.get("merchant_panel")])
	for panel: Control in panels:
		if not _visible(panel): continue
		var bounds := panel.get_global_rect()
		if not Rect2(card.position, Vector2(width, card.size.y)).intersects(bounds): continue
		var left := bounds.position.x-28
		var right := area.x-96-bounds.end.x-12
		if right >= 190:
			width = minf(width,right)
			card.position.x = area.x-96-width
		elif left >= 190:
			width = minf(width,left)
			card.position.x = bounds.position.x-12-width
	# The ring's Control fills the screen; reserve its actual circle instead.
	var ring: Control = main.get("spell_wheel")
	if _visible(ring):
		var ring_bounds: Rect2 = ring.get_ring_bounds().grow(12)
		if Rect2(card.position, Vector2(width,card.size.y)).intersects(ring_bounds):
			var left_space := ring_bounds.position.x-24
			var right_space := area.x-96-ring_bounds.end.x-12
			if left_space >= right_space:
				width = clampf(left_space,190,340 if compact else 300)
				card.position.x = 12
			else:
				width = clampf(right_space,190,340 if compact else 300)
				card.position.x = area.x-96-width
	_set_tracker_width(minf(width,maxf(190,area.x-24)))
	card.position.y = clampf(62, 8, maxf(8, area.y-card.size.y-110))
	_fit_floating_card()
	queue_redraw()

func _restore_card_layer() -> void:
	var grouped := has_meta(WindowStack.STACK_META)
	card.z_as_relative = grouped
	card.z_index = 0 if grouped else 8

func _fit_floating_card() -> void:
	var budget: float = _tracker.details_height_budget(get_viewport_rect().size.y-56)
	if using_campaign() and is_instance_valid(campaign_content):
		campaign_content.call("set_instruction_height_limit",budget)
	else:
		_standard_scroll.custom_minimum_size.y = minf(220,minf(budget,maxf(32,_standard_body.get_combined_minimum_size().y)))
	card.reset_size()
	# Training and dialogue can shift the reward into the same narrow
	# column as the next step. Keep the shortcut beneath it until it fades.
	var feedback: Control = main.get("quest_notices")
	if _visible(feedback):
		for strip: Control in [feedback.notices, feedback.banner]:
			if _visible(strip) and card.get_global_rect().intersects(strip.get_global_rect()):
				var below := strip.get_global_rect().end.y + 8.0
				if below + card.size.y <= get_viewport_rect().size.y - WindowDrag.RESERVED_BOTTOM_BAR:
					card.global_position.y = below
	_tracker.avoid_minimap_overlap()

func _set_tracker_width(width: float) -> void:
	if card.custom_minimum_size.x != width:
		card.custom_minimum_size.x = width
		card.size.x = width
		card.reset_size()
	var available := maxf(56,get_viewport_rect().size.y-190)
	_standard_scroll.custom_minimum_size.y = minf(220,minf(available,maxf(36,_standard_body.get_combined_minimum_size().y)))

func _highlight_rect(control: Control) -> Rect2:
	if not _visible(control): return Rect2()
	var rect := control.get_global_rect().grow(4)
	var parent := control.get_parent()
	while parent != null:
		if parent is Control and (parent as Control).clip_contents:
			# A freshly opened dialogue may not have sized its scroll area yet.
			var clip := (parent as Control).get_global_rect().grow(-1.5)
			if not clip.has_area():
				return Rect2()
			rect = rect.intersection(clip)
		parent = parent.get_parent()
	return rect.intersection(get_viewport_rect())

func _draw() -> void:
	var rect := _highlight_rect(highlighted)
	if not rect.has_area(): return
	rect.position -= global_position
	var alpha := .72 + .22*sin(Time.get_ticks_msec()*.005)
	draw_rect(rect, Color(1,.79,.35,alpha), false, 3)
