extends Control
const MerchantQuantities := preload("res://src/ui/merchant_quantities.gd")
const MerchantCatalog := preload("res://src/ui/merchant_catalog.gd")
const MerchantNames := preload("res://src/state/item_names.gd")
const TextColors := preload("res://src/ui/text_colors.gd")
const InstanceTiers := preload("res://src/state/item_instance_tiers.gd")
const CompactQuestTracker := preload("res://src/ui/compact_quest_tracker.gd")
const ContractsBoard := preload("res://src/ui/contracts_board.gd")
const Rumours := preload("res://src/ui/isle_rumours.gd")
signal contract_map_requested(identity: String)
signal quest_emote_requested(gesture: String)
signal story_contact_requested(action: Dictionary)
signal journal_requested(title: String, campaign_id: String)
signal forge_requested(saved: Dictionary)
const QuestWalk := preload("res://src/world/quest_conversation.gd")
signal journal_training_requested(walk_to: int)
signal landing_requested(actor_id: int)
var contracts_board: Control
## The nine Eloria extension windows, built here rather than in main.gd.
##
## Each is driven by one server-push state packet and renders that snapshot and
## nothing else: the server states the whole window, the client draws it. None
## of these windows holds state of its own, so none of them can disagree with
## the server about what it is showing.
##
## The script deliberately declares no `class_name`: a global class is parsed
## before the autoload singletons are registered, and this window reads
## `AppState` directly, so naming it globally makes it fail to compile.
##
## They live in one script because they share one seam - the fork's extension
## protocol - and because main.gd is already long enough that nine more windows
## would make it unreadable. The quest surfaces use retained shared textures
## and style resources: their fantasy chrome is built once and has no
## actor-count cost.

const RESERVED_RIGHT_RAIL := 96.0
const PANEL_SIZE := Vector2(560.0, 380.0)
const PARTY_WIDTH := 244.0
const PARTY_MINIMUM := Vector2(144, 108)
const PARTY_NAMES_WIDTH := 216.0

signal party_layout_saved
signal party_spell_input(member: Dictionary, button: MouseButton)
const PARTY_HEALTH := Color("479947")
const PARTY_LOW_HEALTH := Color("b74935")
const PARTY_ETHER := Color("4287ac")
const HUD_STYLE = preload("res://src/ui/compact_hud_style.gd")
const PARTY_MEDALLION = preload("res://src/ui/party_medallion.gd")
const QUEST_JOURNAL_SIZE := Vector2(540.0, 650.0)
## How long a quest just accepted waits for the journal to list it.
const QUEST_PIN_WAIT_MSEC := 10000
const QUEST_TRACKER_SIZE := Vector2(292.0, 124.0)
const QUEST_TRACKER_MAX_HEIGHT := 320.0
const QUEST_STONE := Color(0.135, 0.125, 0.12, 0.98)
const QUEST_STONE_RAISED := Color(0.205, 0.18, 0.145, 1.0)
const QUEST_BRASS := Color(0.72, 0.54, 0.23, 1.0)
const QUEST_BRASS_BRIGHT := Color(0.96, 0.77, 0.26, 1.0)
const QUEST_PARCHMENT_DARK := Color(0.34, 0.20, 0.08, 1.0)
const QUEST_BURGUNDY := Color(0.45, 0.075, 0.045, 1.0)
const QUEST_BURGUNDY_HOVER := Color(0.62, 0.12, 0.065, 1.0)
const QUEST_PARCHMENT_TEXTURE: Texture2D = preload(
	"res://assets/ui/oldcraft_inspired/eloria_parchment.png")
const QUEST_CARVED_FRAME_TEXTURE: Texture2D = preload(
	"res://assets/ui/oldcraft_inspired/eloria_carved_frame.png")
## The combat box. It reports one fight and then has nothing to say, so it
## holds for this long after the last thing that happened and fades out - it
## used to sit there after the target was already dead.
const COMBAT_HOLD_MSEC := 5000
const COMBAT_FADE_MSEC := 700
const COMBAT_PANEL_SIZE := Vector2(240.0, 76.0)
const COMBAT_FONT_SIZE := 13
const MARKET_SIZE := Vector2(840.0, 600.0)
## The pack, not the worn slots the inventory packet also carries.
const MARKET_PACK_SLOTS := 24
## The server's own ceiling on a unit price.
const MARKET_PRICE_LIMIT := 2000000000
## A refused request is answered too; this only frees the buttons if neither
## answer ever arrives.
const MARKET_REQUEST_MSEC := 4000
## A week, out of the 365 days a listing runs.
const MARKET_EXPIRING_SECONDS := 7 * 86400

signal combat_hud_preference_changed()

var item_atlas: ItemAtlas

# Always-on HUD readouts.
var navigation_label: Label
var combat_panel: PanelContainer
var combat_target: Label
var combat_player_bar: ProgressBar
var combat_target_bar: ProgressBar
var combat_target_hp: Label
var combat_player_hp: Label
var combat_event: Label
var combat_menu: PopupMenu
## Off entirely: the player dismissed it from its own menu and gets it back
## from the settings panel.
var combat_hud_enabled := true
## Pinned boxes never fade; they stay put until combat says otherwise.
var combat_hud_pinned := false
var _combat_expiry_msec := 0
var _combat_dragging := false
var _combat_drag_offset := Vector2.ZERO
var events_panel: PanelContainer
var events_text: Label

# Toggled or server-opened windows, in cancel-cascade order.
var quest_panel: PanelContainer
var quest_list: ItemList
var quest_detail: RichTextLabel
var quest_track_button: Button
var quest_show_button: Button
var quest_replay_button: Button
var _quest_entries: Array[Dictionary] = []
var quest_guide: Control
var quest_active_button: Button
var button_run_link: Button
var quest_notes_button: Button
var quest_song_button: Button
var _quest_page_title := ""
var rumour_button: Button
var _isle_invitation: Rumours.Coast
var _invitation_title: Label
var _draw_rumour: Button
var _invitation_action: Button
var _offer_walk := -1
var _landing_contact := -1
var rumours: Rumours
var _reading_notes := ""
var quest_done_button: Button
var quest_count: Label
## One line under the journal's header: how far the isles' stories, the Long
## Hunt and the contracts have been carried, from the achievements catalogue.
var quest_record_strip: Label
var _quest_record_heading: Label
## A quest accepted a moment ago, to be pinned when the journal lists it and
## nothing else is pinned.
var _quest_pin_wanted := ""
## Ticks once a second while the pinned quest runs against a clock, and at
## no other time.
var _quest_clock_timer: Timer
var _tracked_quest_entry: Dictionary = {}
var _story_contact: Dictionary = {}
var quest_door_at: Callable
var _pressed_contact: Dictionary = {}
var _contact_check := 0
var _quest_pin_wanted_msec := 0
## Which half of the journal is showing. The player's choice about their own
## window, so it is kept here; both lists are the server's own state.
var _quest_showing_archive := false
var tracked_quest: PanelContainer
var tracked_quest_text: RichTextLabel
var quest_untrack_button: Button
var quest_hide_button: Button
var mail_panel: PanelContainer
var mail_list: ItemList
var mail_body: RichTextLabel
var detail_panel: PanelContainer
var detail_text: RichTextLabel
var merchant_panel: PanelContainer
var merchant_header: Label
var merchant_list: ItemList
## merchant_list remains the active list for tutorial and integration callers.
var merchant_buy_list: ItemList
var merchant_sell_list: ItemList
var merchant_buy_mode: Button
var merchant_sell_mode: Button
var merchant_selection: Label
var merchant_description: RichTextLabel
var merchant_totals: Label
var merchant_trade: Button
var merchant_selected_icon: TextureRect
var merchant_empty_pack: Label
var merchant_search: LineEdit
var merchant_sort: OptionButton
var merchant_filters: HBoxContainer
var _merchant_type := "All"
var _merchant_fit_pending := false
var _merchant_quantities := MerchantQuantities.new()
var _merchant_preset_buttons: Array[Button] = []
var _merchant_preset_input: LineEdit
var _merchant_preset_index := -1
var _merchant_actor := -1
var _merchant_request_pending := false
var merchant_quantity: LineEdit
var merchant_status: Label
var market_panel: PanelContainer
var market_header: Label
var market_list: ItemList
var market_history: Tree
var market_status: Label
var market_tabs: Dictionary = {}
var market_collect: Button
var market_search_row: HBoxContainer
var market_search: LineEdit
var market_filters_box: VBoxContainer
var market_category: OptionButton
var market_type: OptionButton
var market_sort: OptionButton
var market_seller: LineEdit
var market_min_price: LineEdit
var market_max_price: LineEdit
const MARKET_SORTS := ["name", "name_desc", "price", "price_desc", "total", "total_desc",
	"newest", "oldest", "quantity", "expiry"]
const MARKET_SORT_LABELS := ["Name: A–Z", "Name: Z–A", "Unit price: low to high",
	"Unit price: high to low", "Total price: low to high", "Total price: high to low",
	"Newest first", "Oldest first", "Largest stacks first", "Ending soon"]
var market_empty: Label
var market_page_row: HBoxContainer
var market_page_label: Label
var market_previous: Button
var market_next: Button
var market_returns_box: VBoxContainer
var market_returns: ItemList
var market_selected_icon: TextureRect
var market_selection: Label
## Which copies the selected equipment listing holds (market_instance_tiers_v1).
var market_copies: Label
var market_quantity_box: VBoxContainer
var market_quantity: LineEdit
var market_price_box: VBoxContainer
var market_price: LineEdit
var market_totals: Label
var market_buy: Button
var market_renew: Button
var market_cancel: Button
var market_sell: Button
var market_reprice: Button
var market_votes: Button
var market_price_dialog: ConfirmationDialog
var market_new_price: SpinBox
var _market_price_hint: Label
var _market_priced_listing: Dictionary = {}
var market_sender: Callable
## Browse, mine, and history are server pages; sell is the player's pack.
var _market_tab := "browse"
## When the last request went out, or -1 once the server has answered it.
var _market_request_msec := -1
var party_panel: PanelContainer
var gauntlet_ready_window: Control
var gauntlet_loot_window: Control
var gauntlet_progress_hud: Control
## A descent's floor and clock, and its boss reward's pick of three
## (descent_v1, server message 188).
var descent_status_hud: Control
var descent_reward_window: Control
var party_header: Label
var party_rows: VBoxContainer
var party_invite_row: HBoxContainer
var party_invite_label: Label
var party_status: Label
var party_leave_button: Button
var party_add_bot: MenuButton
var _party_was_joined := false
var _party_last_inviter := ""
var _party_rescue_present := false
var _party_rescue_signature := ""
var _party_spell_hover: Control
var _party_spell_tooltip := ""
var party_collapse: Button
var party_scroll: ScrollContainer
var _party_collapsed := false
var party_options: MenuButton
var party_resize_grip: Label
var _party_numbers := false
var _party_custom_size := false
var _party_expanded_size := Vector2(PARTY_WIDTH, 0)
var _party_resizing := false
var _party_resize_mouse := Vector2.ZERO
var _party_resize_size := Vector2.ZERO
var _party_layout_queued := false
var _party_controls_visible := true
var preferences_path := WindowPreferences.SETTINGS_PATH
const AchievementLedger := preload("res://src/ui/achievement_ledger.gd")
var achievements_panel: AchievementLedger

var _merchant_mode := "buy"
## The quest the player asked to keep on screen, by its title. Which quest to
## watch is the player's choice about their own screen, so it is kept here;
## everything shown about it is the server's own journal entry, restated on
## every 224, and a tracked quest the server stops sending simply stops being
## tracked.
var _tracked_quest_title := ""
var _hidden_tracked_quests: Dictionary = {}
var _field_tracking_title := ""
var _tracked_quest_layout_revision := 0
var _tracked_quest_compact := false
var _tracked_quest_details_open := false
var _tracked_quest_presented_title := ""

func _ready() -> void:
	name = "ExtensionWindows"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Anchors alone keep the current (zero) rect; the offsets have to be reset
	# too, or every centre-anchored readout lands 640 pixels off screen.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	contracts_board = ContractsBoard.new(); add_child(contracts_board)
	contracts_board.action_requested.connect(func(action: String, identity: String, revision: int) -> void:
		var error := Network.contract_request(action,identity,revision)
		if error != OK:
			AppState.append_local_message("Could not send the contract request. Reconnect and try again.")
			contracts_board.apply_state(AppState.contracts_board,false))
	contracts_board.navigation_requested.connect(func(entry: Dictionary) -> void:
		contracts_board.panel.hide(); contract_map_requested.emit(str(entry.id)))
	gauntlet_ready_window = preload("res://src/ui/gauntlet_ready_window.gd").new()
	add_child(gauntlet_ready_window)
	gauntlet_loot_window = preload("res://src/ui/gauntlet_loot_window.gd").new()
	add_child(gauntlet_loot_window)
	gauntlet_progress_hud = preload("res://src/ui/gauntlet_progress_hud.gd").new()
	gauntlet_progress_hud.configure(func() -> Rect2: return combat_panel.get_global_rect(),
		func() -> bool: return combat_hud_enabled)
	add_child(gauntlet_progress_hud)
	descent_status_hud = preload("res://src/ui/descent_status_hud.gd").new()
	descent_status_hud.configure(func() -> Rect2: return combat_panel.get_global_rect())
	add_child(descent_status_hud)
	descent_reward_window = preload("res://src/ui/descent_reward_window.gd").new()
	add_child(descent_reward_window)
	gauntlet_loot_window.item_inspection_requested.connect(func() -> void: detail_popup_allowed = true)
	if item_atlas != null: gauntlet_loot_window.configure(item_atlas)
	if item_atlas != null: descent_reward_window.configure_atlas(item_atlas)
	gauntlet_loot_window.call("_style_dialog", market_price_dialog)
	AppState.state_changed.connect(_on_state_changed)
	AppState.rumour_page.connect(rumours.receive)
	_sync_rumours()
	TextColors.events().changed.connect(_on_text_colors_changed)
	_bind_party_labels(party_panel)
	sync_all()

## Main's right rail: the readouts under the combat HUD keep left of it.
func set_dock_rail(rail: Control) -> void:
	gauntlet_progress_hud.dock_rail = rail
	descent_status_hud.dock_rail = rail

func configure(atlas: ItemAtlas, guide: Control = null) -> void:
	item_atlas = atlas
	if gauntlet_loot_window != null: gauntlet_loot_window.configure(atlas)
	if descent_reward_window != null: descent_reward_window.configure_atlas(atlas)
	quest_guide = guide
	if quest_guide != null:
		quest_guide.tracking_changed.connect(_on_quest_guide_tracking_changed)
		quest_guide.window_visibility_changed.connect(_sync_quests)
		if quest_guide.has_signal("journal_requested"):
			quest_guide.connect("journal_requested", journal_requested.emit)
	if is_node_ready(): _sync_quests()

func _on_quest_guide_tracking_changed() -> void:
	if not quest_guide.is_quest_tracked() and quest_guide.quest_title() == _tracked_quest_title:
		_tracked_quest_title = ""
	_sync_quests()

## True when a window that owns the pointer or the keyboard is open, so the
## rest of the HUD can treat the screen as busy.
func has_open_window() -> bool:
	for panel: PanelContainer in _cascade():
		if panel != party_panel and panel.visible:
			return true
	return false

## Closes the topmost open window. Returns true when something closed, so the
## cancel cascade in main.gd can stop there.
func close_top(include_party := false) -> bool:
	for panel: PanelContainer in _cascade():
		# The roster is persistent HUD; its close button and toggle still work.
		if panel == party_panel and not include_party or not panel.visible:
			continue
		if panel == gauntlet_loot_window.panel:
			gauntlet_loot_window.close()
		elif panel == descent_reward_window.panel:
			# The offer stays open on the server; the dais offers it again.
			descent_reward_window.close()
		elif panel == gauntlet_ready_window.panel:
			gauntlet_ready_window.cancel()
			panel.hide()
		elif panel == merchant_panel:
			AppState.close_merchant()
		elif panel == market_panel:
			_close_marketplace()
		elif panel == detail_panel:
			AppState.close_item_detail()
			# The inventory presenter defers layout. Close this card now so
			# close_all() can reach the journal in the same frame.
			panel.hide()
		else:
			panel.hide()
		return true
	return false

func close_all() -> void:
	while close_top(true):
		pass

func toggle_quest_journal() -> void:
	# Nearby jobs and training can change while the journal is packed away.
	var opening := not quest_panel.visible and not _quest_showing_archive
	if opening:
		_sync_quests()
	_toggle(quest_panel)
	if opening and _reading_notes.is_empty() and not rumours.visible:
		for index in _quest_entries.size():
			var entry: Dictionary = _quest_entries[index]
			if _entry_tracked(entry) and not _quest_window_hidden(entry) and (
					quest_guide == null or not quest_guide.using_campaign() or entry.get("_campaign", false)):
				_read_active_row(index)
				return

## A title on either card always opens its own page, even from the archive,
## field notes or the rumour board. Reading a page never changes tracking.
func read_quest(title: String, campaign_id := "") -> void:
	if title.is_empty():
		return
	_leave_rumours()
	_reading_notes = ""
	if _quest_showing_archive:
		_on_quest_view(false)
	else:
		_sync_quests()
	if not quest_panel.visible:
		_toggle(quest_panel)
	for index in _quest_entries.size():
		var entry: Dictionary = _quest_entries[index]
		if (entry.get("title") == title if campaign_id.is_empty() else entry.get("_campaign_identity") == campaign_id):
			_read_active_row(index)
			return

func _read_active_row(index: int) -> void:
	quest_list.select(index)
	quest_list.ensure_current_is_visible()
	_show_quest(index)
	quest_detail.scroll_to_line(0)

func toggle_mail() -> void:
	_toggle(mail_panel)

func toggle_achievements() -> void:
	_toggle(achievements_panel)
	_sync_achievements()

func open_achievements() -> void:
	if not achievements_panel.visible:
		toggle_achievements()

## Cancel order: the windows the server opened come first, because they are the
## ones the player did not choose to have on screen.
func _cascade() -> Array[PanelContainer]:
	# The tracked-quest readout is deliberately absent: it is a HUD element the
	# player pinned, not a window covering the screen, so cancel leaves it be.
	return [contracts_board.panel, gauntlet_loot_window.panel, descent_reward_window.panel, gauntlet_ready_window.panel, merchant_panel,
		market_panel, detail_panel, mail_panel, quest_panel, party_panel, achievements_panel]

func _toggle(panel: PanelContainer) -> void:
	if panel.visible:
		panel.hide()
		return
	for other: PanelContainer in _cascade():
		if other != panel and other != party_panel and other != gauntlet_ready_window.panel \
				and other != descent_reward_window.panel:
			other.hide()
	panel.show()
	panel.move_to_front()

func _on_state_changed(path: StringName) -> void:
	match path:
		&"pact_tracking":
			report_quest_tracking()
		&"contracts_reset":
			var skills: Array = AppState.contracts_board.get("reset_skills",[])
			contracts_board.reset_contracts(skills)
			if quest_guide != null: quest_guide.reset_contracts(skills)
		&"contracts":
			_sync_contracts(true); _sync_quests()
		&"navigation":
			_sync_navigation()
		&"combat_state":
			_sync_combat()
		&"special_events":
			_sync_events()
		&"rumour_link":
			_sync_rumours()
		&"quest_visits":
			if rumours.visiting:
				_leave_rumours()
			if _quest_showing_archive:
				_sync_quest_archive()
		&"button_run_link":
			_sync_button_run()
		&"quest_journal", &"quest_archive":
			_sync_quests()
		&"quest_notes":
			_on_quest_selected(_selected_index(quest_list))
			if tracked_quest.visible and _tracked_quest_details_open:
				_sync_tracked_quest()
		&"quest_clocks", &"quest_actions":
			if path == &"quest_actions":
				_sync_song_button(_quest_page_title)
			_sync_tracked_quest()
		&"lantern_tutorial":
			var guide: Dictionary = AppState.lantern_tutorial
			if str(guide.get("tutorial", "")) == "field_dispatch" or not _field_tracking_title.is_empty():
				if bool(guide.get("active", false)) and str(guide.get("tutorial", "")) == "field_dispatch":
					_field_tracking_title = str(guide.get("adventure", guide.get("title", "")))
					_tracked_quest_title = _field_tracking_title
				else:
					if _tracked_quest_title == _field_tracking_title:
						_tracked_quest_title = ""
					_field_tracking_title = ""
				_sync_quests()
		&"mail":
			_sync_mail()
		&"item_detail":
			_sync_detail()
		&"merchant":
			_sync_merchant()
		&"marketplace":
			_sync_marketplace()
		&"inventory":
			# The Sell tab lists the pack; it changes under the window.
			if market_panel.visible and _market_tab == "sell":
				_render_market()
		&"party":
			_sync_party()
		&"campaign":
			if str(AppState.campaign.get("kind","")) == "contracts" and not (AppState.campaign.get("scene",{}) as Dictionary).is_empty():
				contracts_board.panel.hide()
			var signature := JSON.stringify(_quest_party_members())
			if signature != _party_rescue_signature:
				_sync_party()
		&"map":
			_sync_party()
		&"achievements_catalog":
			_sync_achievements()
			_sync_quest_record()
		&"skill_training":
			if quest_panel.visible and not _quest_showing_archive:
				_sync_quests()
		&"quest_offers", &"quest_handins", &"map_markers":
			# Only the empty journal names who has work, and only while open.
			if quest_panel.visible and _quest_entries.is_empty() and not _quest_showing_archive:
				_sync_quests()
		&"connection":
			if AppState.connection_state == "disconnected":
				_sync_contracts()
				_sync_button_run()
				_sync_rumours()
				_field_tracking_title = ""
				_reading_notes = ""
				_tracked_quest_title = ""
				_quest_pin_wanted = ""
				# A dropped session is not a fight that just ended: nothing
				# from it should linger, pinned or not.
				combat_panel.hide()
				combat_panel.modulate.a = 1.0
				sync_all()

func sync_all() -> void:
	_sync_contracts()
	_sync_navigation()
	_sync_combat()
	_sync_events()
	_sync_quests()
	_sync_mail()
	_sync_detail()
	_sync_merchant()
	_sync_marketplace()
	_sync_party()
	_sync_achievements()

# --- navigation --------------------------------------------------------------

func _sync_navigation() -> void:
	if not bool(AppState.navigation.get("active", false)):
		navigation_label.hide()
		return
	navigation_label.text = "%s  %d, %d  (%d tiles)" % [
		str(AppState.navigation.get("label", "Waypoint")),
		int(AppState.navigation.get("x", 0)), int(AppState.navigation.get("y", 0)),
		int(AppState.navigation.get("distance", 0))]
	navigation_label.show()

# --- combat ------------------------------------------------------------------

func _sync_combat() -> void:
	if not combat_hud_enabled:
		combat_panel.hide()
		return
	if not bool(AppState.combat_state.get("active", false)):
		return
	var target_name: String = str(AppState.combat_state.get("target_name", ""))
	combat_target.text = target_name if not target_name.is_empty() else "Target"
	combat_player_bar.max_value = maxi(1, int(
		AppState.combat_state.get("player_max_health", 1)))
	combat_player_bar.value = int(AppState.combat_state.get("player_health", 0))
	combat_target_bar.max_value = maxi(1, int(
		AppState.combat_state.get("target_max_health", 1)))
	combat_target_bar.value = int(AppState.combat_state.get("target_health", 0))
	combat_target_hp.text = "%d / %d" % [combat_target_bar.value, combat_target_bar.max_value]
	combat_player_hp.text = "%d / %d" % [combat_player_bar.value, combat_player_bar.max_value]
	combat_event.text = _combat_event_text()
	var event := int(AppState.combat_state.get("event", 0))
	var landed := int(AppState.combat_state.get("recent_damage", 0)) > 0
	var ink := Color("ffe1a1")
	if landed and event == EloriaProtocol.COMBAT_EVENT_INCOMING: ink = Color("ffac92")
	if landed and event == EloriaProtocol.COMBAT_EVENT_HIT: ink = Color("a9edce")
	combat_event.add_theme_color_override("font_color", ink)
	combat_panel.modulate.a = 1.0
	combat_panel.show()
	_combat_expiry_msec = Time.get_ticks_msec() + COMBAT_HOLD_MSEC

func _story_destination() -> Dictionary:
	var title := _tracked_quest_title
	if _can_play_nails(title) or AppState.quest_gestures.has(title) or AppState.quest_watches.has(title):
		return {}
	return QuestWalk.story_action(title, quest_door_at)


func story_contact() -> Dictionary:
	return _story_destination() if tracked_quest.is_visible_in_tree() else {}


## The box holds for five seconds after the last thing combat said and then
## fades. A pinned one is left alone, and a dismissed one is already hidden.
func _process(_delta: float) -> void:
	if AppState.pending_spell_target == "actor" or is_instance_valid(_party_spell_hover):
		_sync_party_spell_hover()
	if tracked_quest.is_visible_in_tree() and Time.get_ticks_msec() >= _contact_check:
		_contact_check = Time.get_ticks_msec() + 150
		var button := tracked_quest.get("shortcut") as Button
		if not button.button_pressed and _story_contact != story_contact():
			_sync_tracked_quest()
	if not combat_panel.visible or combat_hud_pinned or _combat_dragging:
		return
	var past: int = Time.get_ticks_msec() - _combat_expiry_msec
	if past < 0:
		return
	if past >= COMBAT_FADE_MSEC:
		combat_panel.hide()
		combat_panel.modulate.a = 1.0
		return
	combat_panel.modulate.a = 1.0 - float(past) / float(COMBAT_FADE_MSEC)

## Left drag moves the box; right click offers to pin or dismiss it.
func _on_combat_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button: InputEventMouseButton = event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			combat_menu.set_item_checked(0, combat_hud_pinned)
			combat_menu.position = Vector2i(get_viewport().get_mouse_position())
			combat_menu.popup()
			combat_panel.accept_event()
			return
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		_combat_dragging = button.pressed
		if button.pressed:
			_combat_drag_offset = (get_viewport().get_mouse_position()
				- combat_panel.position)
			combat_panel.modulate.a = 1.0
		else:
			_combat_expiry_msec = Time.get_ticks_msec() + COMBAT_HOLD_MSEC
			combat_hud_preference_changed.emit()
		combat_panel.accept_event()
	elif event is InputEventMouseMotion and _combat_dragging:
		var wanted: Vector2 = get_viewport().get_mouse_position() - _combat_drag_offset
		# The panel is anchored to the top centre, so its position is an offset
		# from there rather than a screen coordinate; keeping it on screen is a
		# clamp against half the width either side.
		var half: float = size.x * 0.5
		combat_panel.position = Vector2(
			clampf(wanted.x, -half, maxf(-half, half - combat_panel.size.x)),
			clampf(wanted.y, 0.0, maxf(0.0, size.y - combat_panel.size.y)))
		combat_panel.accept_event()

func _on_combat_menu_pressed(id: int) -> void:
	if id == 0:
		set_combat_hud_pinned(not combat_hud_pinned)
	else:
		set_combat_hud_enabled(false)
	combat_hud_preference_changed.emit()

func set_combat_hud_enabled(enabled: bool) -> void:
	combat_hud_enabled = enabled
	if not enabled:
		combat_panel.hide()
		return
	combat_panel.modulate.a = 1.0
	_sync_combat()

func set_combat_hud_pinned(pinned: bool) -> void:
	combat_hud_pinned = pinned
	if pinned and combat_hud_enabled:
		combat_panel.modulate.a = 1.0
		combat_panel.show()

func combat_hud_position() -> Vector2:
	return combat_panel.position

func set_combat_hud_position(where: Vector2) -> void:
	combat_panel.position = where

func _combat_event_text() -> String:
	var damage: int = int(AppState.combat_state.get("recent_damage", 0))
	match int(AppState.combat_state.get("event", 0)):
		EloriaProtocol.COMBAT_EVENT_HIT:
			return "You dealt %d damage" % damage if damage > 0 else "Your hit was blocked"
		EloriaProtocol.COMBAT_EVENT_INCOMING:
			return "You took %d damage" % damage if damage > 0 else "No damage taken"
		EloriaProtocol.COMBAT_EVENT_MISS:
			return "You missed"
		EloriaProtocol.COMBAT_EVENT_DODGE:
			return "You dodged"
		EloriaProtocol.COMBAT_EVENT_DEFEAT:
			return "Fight ended"
		_:
			return "In combat"

# --- special events ----------------------------------------------------------

func _sync_events() -> void:
	if AppState.special_events.is_empty():
		events_text.text = ""
		events_panel.hide()
		return
	var message := "\n".join(AppState.special_events)
	# A routine resync should respect a dismissed sighting. Show the next phase.
	if message == events_text.text:
		return
	events_text.text = message
	events_panel.reset_size()
	events_panel.show()

# --- quest journal -----------------------------------------------------------

func _sync_contracts(allow_open := false) -> void:
	if contracts_board == null: return
	if AppState.contracts_board.is_empty(): contracts_board.panel.hide()
	else: contracts_board.apply_state(AppState.contracts_board,allow_open)

func _contract_journal(entry: Dictionary) -> Dictionary:
	var objectives: PackedStringArray = []
	for row: Dictionary in entry.get("objectives",[]): objectives.append("%s · %d / %d" % [str(row.label),int(row.current),int(row.target)])
	var step: Dictionary = entry.get("next_step",{})
	var detail := str(step.get("detail",""))
	if detail.is_empty(): detail = str(entry.description)
	var missing_handover := (entry.get("objectives",[]) as Array).any(func(row: Dictionary) -> bool:
		return str(row.get("id","")).begins_with("handover_") and int(row.current) < int(row.target))
	return {"title":str(entry.title),"objective":detail+"\n"+"\n".join(objectives),
		"location":str((step.get("location",entry.location) as Dictionary).label),"ready":str(entry.status)=="ready" and not missing_handover,"target":0,"current":0,
		"_contract_id":str(entry.id),"_contract_quest_id":int(entry.quest_id),"_campaign_identity":"contracts:"+str(entry.id)}

func _sync_quests() -> void:
	if not _field_tracking_title.is_empty():
		_tracked_quest_title = _field_tracking_title
	quest_active_button.button_pressed = not _quest_showing_archive
	quest_done_button.button_pressed = _quest_showing_archive
	quest_done_button.text = "Completed (%d)" % AppState.quest_archive.size()
	_quest_entries.clear()
	for entry: Dictionary in AppState.quest_journal:
		_quest_entries.append(entry.duplicate(true))
	for contract: Dictionary in AppState.contracts_board.get("accepted",[]):
		var row := _contract_journal(contract)
		var found := false
		for entry: Dictionary in _quest_entries:
			if str(entry.get("title","")) == str(row.title): entry.merge(row,true); found = true; break
		if not found: _quest_entries.append(row)
	_landing_contact = -1
	if quest_guide != null and quest_guide.has_method("campaign_entry"):
		if _quest_entries.is_empty() and quest_guide.has_method("landing_offer") and quest_guide.landing_offer():
			_landing_contact = QuestWalk.landing_contact()
		var campaign: Dictionary = quest_guide.campaign_entry()
		if not campaign.is_empty():
			var matched := false
			if bool(campaign.get("_exact_title", false)):
				for entry: Dictionary in _quest_entries:
					if str(entry.get("title", "")) == str(campaign.title):
						entry.merge(campaign, true)
						matched = true
						break
			if not matched:
				_quest_entries.append(campaign)
	_sync_quest_count()
	_sync_quest_record()
	_pin_accepted_quest()
	if _quest_showing_archive:
		_sync_quest_archive()
		_sync_tracked_quest()
		return
	var selected: int = _selected_index(quest_list)
	var selected_key := str(quest_list.get_item_metadata(selected)) if selected >= 0 and selected < quest_list.item_count else ""
	# Keep the same list, keyboard focus and scroll position through live
	# progress updates. Select by identity when a row moves or changes name.
	quest_list.item_count = _quest_entries.size()
	for row in _quest_entries.size():
		var entry: Dictionary = _quest_entries[row]
		var target: int = int(entry.get("target", 0))
		var current: int = int(entry.get("current", 0))
		var status: String = ("ready" if bool(entry.get("ready", false))
			else ("%d/%d" % [current, target] if target > 0 else "in progress"))
		var tracked := _entry_tracked(entry)
		var hidden := _quest_window_hidden(entry)
		var label := str(entry.get("title", ""))
		if entry.get("_campaign", false):
			status = "expedition"
		if tracked:
			status = ("hidden" if hidden else "tracked") + (" · " + status if status != "in progress" else "")
		var line := ("▶  " if tracked else "◆  ") + label + "  [" + status + "]"
		if quest_list.get_item_text(row) != line:
			quest_list.set_item_text(row, line)
		var tip := "Double-click or press Enter to track."
		if hidden:
			tip = "Double-click or press Enter to show this card."
		elif tracked:
			tip = "Tracked. Use Untrack to stop following this quest."
		quest_list.set_item_tooltip(row, label + " · " + status + "\n" + tip)
		var identity := str(entry.get("_campaign_identity", "quest:" + str(entry.get("title", ""))))
		quest_list.set_item_metadata(row, identity)
		if identity == selected_key:
			selected = row
		quest_list.set_item_custom_fg_color(row, TextColors.color("quest_active"))
	if _quest_entries.is_empty():
		_set_notes_page("")
		quest_detail.text = _quest_empty_text()
		quest_track_button.disabled = true
		quest_track_button.text = "Track"
		quest_show_button.hide()
		quest_replay_button.hide()
		_sync_tracked_quest()
		return
	quest_track_button.disabled = false
	var index: int = clampi(selected, 0, _quest_entries.size() - 1)
	if index != _selected_index(quest_list) or not quest_list.is_selected(index):
		quest_list.select(index)
		quest_list.ensure_current_is_visible()
	_sync_tracked_quest()
	_show_quest(index)

func _first_job_offered() -> bool:
	return AppState.skill_training.get("opening", {}).get("status") == "offered" \
		and not int(AppState.rumour_link.get("marked", 0)) and AppState.quest_handin_actors.is_empty() \
		and not MapMarker3D.training_marked(AppState)


## What the journal says with nothing in it: who in view has work, by name,
## or the plain "No active quests." when nobody does. The lists are the
## server's own (the "!" and "?" over people's heads).
func _quest_empty_text() -> String:
	var waiting := _quest_people(AppState.quest_handin_actors, {})
	var offering := _quest_people(AppState.quest_offer_actors, AppState.quest_handin_actors)
	if rumour_button.visible:
		var link: Dictionary = AppState.rumour_link
		if _first_job_offered():
			var pay := str(AppState.skill_training.opening.reward).replace("[", "[lb]")
			if get_viewport_rect().size.y < 590.0:
				return ("[center]Help [b]Nash[/b] make Ilyon a Bandage.\n"
					+ "[color=#bce5ad]%s[/color][/center]" % pay)
			return ("[center][b]Ilyon says he slipped.[/b]\nWhat left four long scratches on his case?\n\n"
				+ "Ask [b]Nash[/b] by the beacon for a kit. Gather Sage and make a Bandage for Ilyon.\n\n"
				+ "[color=#bce5ad]%s[/color][/center]" % pay)
		var hints: Array[String] = []
		var training := MapMarker3D.training_marked(AppState)
		if get_viewport_rect().size.y < 590.0 and not int(link.get("marked", 0)):
			if _landing_contact >= 0:
				var lead := ("Click [b]Nash - Training[/b] on the map to walk there." if training
					else "[b]A dockworker is trapped on the pier.[/b]")
				return "[center]%s\nAsk [b]%s[/b] about helping Odo at the landing.[/center]" % [lead, _landing_name()]
			if training:
				return "[center]Click [b]Nash - Training[/b] on your map.\nTalk to Nash when you reach the beacon.[/center]"
		if training:
			hints.append("[color=#ffda83][b]Nash is by the beacon[/b][/color]\nClick [b]Nash - Training[/b] on the map to walk there.")
		if int(link.get("marked", 0)) > 0:
			var where := "Talk to %s." % str(link.who) if link.via == link.who else str(link.via)
			hints.append("[color=#93ecdf][b]Follow the turquoise star[/b][/color]\n" + where.replace("[", "[lb]"))
			var visit := false
			for rows: Array in AppState.quest_visits.values():
				if not rows.is_empty() and int(rows[0].id) == int(link.marked):
					visit = true
					break
			hints.append("Open [b]Completed[/b] and choose [b]Revisit[/b] to see the question." if visit
				else "Open [b]Rumors[/b] to view or clear the route.")
		if _landing_contact >= 0:
			var ask := _landing_name()
			if hints.is_empty():
				hints.append("[b]A cart has tipped on the pier.[/b]\nA dockworker is trapped under the load.")
			hints.append("[color=#ffda83]Available nearby  ·  The Missing Measure[/color]\nAsk [b]%s[/b] about helping Odo at the landing." % ask)
			return "[center]" + "\n\n".join(hints) + "[/center]"
		if hints.is_empty():
			hints.append("Open [b]Rumors[/b] to find a story.\nFollow clues, learn a trade or join a hunt.")
		if not waiting.is_empty():
			hints.append("Waiting to hear from you nearby\n[b]%s[/b]" % _quest_people_line(waiting))
		if not offering.is_empty() and not int(link.get("marked", 0)):
			hints.append("Ask about work nearby\n[b]%s[/b]" % _quest_people_line(offering))
		return "[center]" + "\n\n".join(hints) + "[/center]"
	if waiting.is_empty() and offering.is_empty():
		return "[center][font_size=16]%s[/font_size][/center]" % tr("ELORIA_QUEST_NONE")
	var lines: Array[String] = ["[center][font_size=16]Nothing in hand.[/font_size]"]
	if not waiting.is_empty():
		lines.append("\nWaiting to hear from you nearby:\n[b]%s[/b]" % _quest_people_line(waiting))
	if not offering.is_empty():
		lines.append("\nNearby with work for you:\n[b]%s[/b]" % _quest_people_line(offering))
	return "\n".join(lines) + "[/center]"

func _landing_name() -> String:
	var contact := str(AppState.actors.get(_landing_contact, {}).get("name", "the crew"))
	return contact.split(" ")[-1]

func _quest_people(listed: Dictionary, without: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for id: Variant in listed:
		if without.has(id) or not AppState.actors.has(id):
			continue
		var person := str((AppState.actors[id] as Dictionary).get("name", "")).strip_edges()
		if not person.is_empty() and not names.has(person):
			names.append(person)
	names.sort()
	return names

static func _quest_people_line(names: Array[String]) -> String:
	var shown: Array[String] = []
	for person: String in names.slice(0, 6):
		shown.append(person.replace("[", "[lb]"))
	return ", ".join(shown) + (" and %d more" % (names.size() - 6) if names.size() > 6 else "")

## "Isle stories 12 / 20 · Long Hunt 9 / 75 · Contracts 31", from the
## achievements catalogue: each family's entry with the highest target holds
## the count and what it is out of, so nothing here is a number of ours.
## Hidden until a catalogue with those rows has arrived.
func _sync_quest_record() -> void:
	if quest_record_strip == null:
		return
	var parts: Array[String] = []
	var stories := _record_family("isle_stories_")
	if not stories.is_empty():
		parts.append("Isle stories %d / %d" % [stories.progress, stories.target])
	var hunt := _record_family("long_hunt_")
	if not hunt.is_empty():
		parts.append("Long Hunt %d / %d" % [hunt.progress, hunt.target])
	var contracts := _record_family("contracts_")
	if not contracts.is_empty():
		# The server stops counting at the last rung's target.
		parts.append("Contracts %d%s" % [contracts.progress, "+" if contracts.progress >= contracts.target else ""])
	var text := " · ".join(parts)
	quest_record_strip.text = text
	quest_record_strip.tooltip_text = text
	quest_record_strip.visible = not text.is_empty()
	quest_record_strip.get_parent().visible = quest_record_strip.visible or rumour_button.visible

func _record_family(prefix: String) -> Dictionary:
	var best: Dictionary = {}
	for raw: Variant in AppState.achievements_catalog.get("entries", []) as Array:
		var entry: Dictionary = raw as Dictionary
		if str(entry.get("key", "")).begins_with(prefix) \
				and int(entry.get("target", 0)) > int(best.get("target", 0)):
			best = entry
	if best.is_empty():
		return {}
	return {"progress": int(best.get("progress", 0)), "target": int(best.get("target", 1))}

## A quest accepted a moment ago is pinned by itself when nothing else is:
## the player asked for the work, so its count should be where they can see
## it without opening the journal. Anything already pinned stays pinned.
func _on_quest_started(title: String) -> void:
	_quest_pin_wanted = title
	_quest_pin_wanted_msec = Time.get_ticks_msec()
	if _pin_accepted_quest():
		_sync_quests()

func _pin_accepted_quest() -> bool:
	if _quest_pin_wanted.is_empty():
		return false
	if Time.get_ticks_msec() - _quest_pin_wanted_msec > QUEST_PIN_WAIT_MSEC or _quest_something_pinned():
		_quest_pin_wanted = ""
		return false
	for entry: Dictionary in AppState.quest_journal:
		if str(entry.get("title", "")) != _quest_pin_wanted:
			continue
		# The guide's own quests keep their own tracking.
		if str(entry.get("location", "")) == "Main world":
			break
		_tracked_quest_title = _quest_pin_wanted
		_hidden_tracked_quests.erase(_tracked_quest_title)
		_quest_pin_wanted = ""
		return true
	return false

func _quest_something_pinned() -> bool:
	if not _tracked_quest_title.is_empty() or not _field_tracking_title.is_empty():
		return true
	if not str(AppState.contracts_board.get("tracked_id", "")).is_empty():
		return true
	if quest_guide == null:
		return false
	if quest_guide.has_method("using_campaign") and quest_guide.using_campaign():
		return true
	return quest_guide.has_method("is_quest_tracked") and quest_guide.is_quest_tracked()

## Fit the journal to the canvas as the contracts board fits: at a 150%
## interface scale the canvas is 853 by 480, and a 650-high window put its
## Track button off the bottom.
func _fit_quest_journal() -> void:
	if quest_panel == null or not quest_panel.visible or not is_inside_tree():
		return
	var available := get_viewport_rect().size
	var wanted := Vector2(minf(QUEST_JOURNAL_SIZE.x, available.x - 24.0),
		minf(QUEST_JOURNAL_SIZE.y, available.y - 24.0))
	var short := wanted.y < QUEST_JOURNAL_SIZE.y
	_fit_quest_tabs(wanted.y < 560)
	# The list and the page share what height there is; both scroll.
	_fit_quest_list()
	_quest_record_heading.visible = not short and _reading_notes.is_empty() and not _isle_invitation.visible
	_isle_invitation.custom_minimum_size.y = 76 if short else 116
	if _isle_invitation.visible:
		var invitation := _quest_empty_text()
		if quest_detail.text != invitation:
			quest_detail.text = invitation
	rumours.fit(wanted.y < 565.0)
	_window_body(quest_panel).add_theme_constant_override("separation", 6 if short else 10)
	(quest_panel.get_node("Body/QuestColumns") as VBoxContainer).add_theme_constant_override("separation", 6 if short else 10)
	quest_panel.custom_minimum_size = wanted
	quest_panel.size = wanted
	var room := (available - quest_panel.size).max(Vector2.ZERO)
	var edge := Vector2(minf(12.0, room.x * 0.5), minf(12.0, room.y * 0.5))
	quest_panel.position = quest_panel.position.clamp(edge, (room - edge).max(edge))

func _sync_quest_count() -> void:
	quest_count.text = ("REVISIT" if rumours.visiting else "RUMORS" if rumours.visible else "%d COMPLETE" % AppState.quest_archive.size()
		if _quest_showing_archive else "%d ACTIVE" % _quest_entries.size())


func _fit_quest_list() -> void:
	# Leave room for the objective when there are only one or two stories.
	# A longer list keeps its own scroll, including in a short window.
	var height := get_viewport_rect().size.y - 24.0
	var cap := clampf(height * 0.16, 64.0, 170.0) if height < QUEST_JOURNAL_SIZE.y else 170.0
	var count := quest_list.item_count
	quest_list.custom_minimum_size.y = minf(cap, 20.0 + 26.0 * count) if count <= 2 else cap


func _quest_page_space() -> void:
	_fit_quest_list()
	var invite := rumour_button.visible and not _quest_showing_archive and _quest_entries.is_empty()
	var list_needed := not invite and _reading_notes.is_empty()
	# The offer, a route and an open Training page can change while the
	# journal is already empty. Update the invitation before skipping layout.
	var first := invite and _first_job_offered()
	var training := invite and MapMarker3D.training_marked(AppState)
	var marked := training or (invite and int(AppState.rumour_link.get("marked", 0)) > 0)
	_isle_invitation.show_case = first
	var landing := invite and _landing_contact >= 0 and not first
	_invitation_title.text = ("Help for the\nWatchpost" if first else "Return to\nthe beacon" if training
		else "The Missing\nMeasure" if landing and not marked else "Stories from\nthe isles")
	_draw_rumour.text = "Ask " + _landing_name() if landing else "Surprise me"
	_draw_rumour.tooltip_text = ("Talk about the landing before deciding." if landing
		else "Read a random rumor without taking a job.")
	_invitation_action.visible = invite and (first or marked or AppState.skill_training.get("mode") == "open")
	if _invitation_action.visible:
		_offer_walk = QuestWalk.nash_on_plaza() if first else -1
		_invitation_action.text = ("View map" if marked else "Walk to Nash" if _offer_walk >= 0
			else "Ask Nash" if first else "Train a skill")
		_invitation_action.tooltip_text = ("See Nash at the gold ! by the beacon." if training
			else "See the route marked by the star." if marked
			else "Walk to Nash and hear his offer." if _offer_walk >= 0
			else "Hear the offer nearby or mark Nash on your map." if first
			else "See the jobs and practice available for each skill.")
	# A completed page only needs this action if someone can be revisited.
	quest_track_button.visible = not invite and (not _quest_showing_archive or not quest_track_button.disabled)
	if _isle_invitation.visible == invite and quest_list.visible == list_needed:
		return
	_isle_invitation.visible = invite
	_draw_rumour.visible = invite
	quest_list.visible = list_needed
	_fit_quest_journal()


func _sync_rumours() -> void:
	var link: Dictionary = AppState.rumour_link
	var was_enabled := rumour_button.visible
	rumour_button.visible = bool(link.get("enabled", false))
	if not rumour_button.visible:
		_leave_rumours()
	rumours.update_link(link)
	if was_enabled != rumour_button.visible and _quest_showing_archive:
		_sync_quest_archive()
	if _quest_entries.is_empty() and not _quest_showing_archive:
		quest_detail.text = _quest_empty_text()
	_quest_page_space()
	rumour_button.tooltip_text = ("Following the star to %s. Open to change or clear the route." % link.who
		if int(link.get("marked", 0)) else "Find an island story by activity and mark a route to the giver.")
	_sync_quest_record()


func find_skill_story(skill: String) -> void:
	if not rumour_button.visible or not AppState.rumour_link.get("awards", false):
		return
	if not quest_panel.visible:
		toggle_quest_journal()
	_leave_rumours()
	_toggle_rumours(false, {}, skill)


func _toggle_rumours(random_first := false, finished: Dictionary = {}, skill := "") -> void:
	if rumours.visible:
		_leave_rumours()
		return
	if not rumour_button.visible:
		return
	quest_list.get_parent().hide()
	quest_active_button.get_parent().hide()
	rumour_button.text = "Back to quests"
	if finished.is_empty():
		rumours.browse(random_first, skill)
	else:
		rumours.browse_visits(AppState.quest_visits[finished.title], str(finished.get("detail", "")))
	_sync_quest_count()
	_fit_quest_journal()


func _leave_rumours() -> void:
	if not rumours.visible:
		return
	rumours.dismiss()
	quest_list.get_parent().show()
	quest_active_button.get_parent().show()
	rumour_button.text = "Rumors"
	_sync_quest_count()
	_fit_quest_journal()


func _sync_button_run() -> void:
	# A server unlock adds a journal destination. No automatic puzzle or
	# change to the tracked quest, even if the link arrives mid-story.
	var data: Dictionary = AppState.button_run_link
	button_run_link.visible = int(data.get("available", 0)) > 0
	_fit_quest_tabs(get_viewport_rect().size.y - 24.0 < 560)
	if button_run_link.visible:
		button_run_link.tooltip_text = ("Button's Run · Optional trail puzzle. %d of %d open trails finished."
			% [int(data.get("cleared", 0)), int(data.get("available", 0))])


func _fit_quest_tabs(compact: bool) -> void:
	if not is_instance_valid(button_run_link): return
	# Only wrap into two rows when the page has space for them. The page
	# and the list must both keep a readable scroll area at 150% UI scale.
	var tabs := button_run_link.get_parent()
	for button: Button in tabs.get_children():
		button.custom_minimum_size.x = 142.0 if button_run_link.visible and not compact else 0.0
		button.add_theme_font_size_override("font_size", 14 if compact else 16)
	quest_done_button.text = ("Done (%d)" if compact else "Completed (%d)") % AppState.quest_archive.size()
	var data: Dictionary = AppState.button_run_link
	if button_run_link.visible:
		button_run_link.text = ("Puzzle %d/%d" if compact else "Button's Run · puzzle %d/%d") \
			% [int(data.get("cleared", 0)), int(data.get("available", 0))]


func _quest_is_tracked(title: String) -> bool:
	if quest_guide != null and quest_guide.quest_title() == title:
		return quest_guide.is_quest_tracked()
	return not title.is_empty() and title == _tracked_quest_title

func _entry_tracked(entry: Dictionary) -> bool:
	if entry.has("_contract_id"):
		return str(AppState.contracts_board.get("tracked_id","")) == str(entry._contract_id)
	if entry.get("_campaign", false) and quest_guide != null:
		return quest_guide.using_campaign()
	# The saved pin still belongs in the server's tracking report, but the
	# expedition owns the card. Selecting that pin should bring it forward.
	if quest_guide != null and quest_guide.using_campaign():
		return false
	return _quest_is_tracked(str(entry.get("title", "")))

## Double-click and Enter only bring a quest forward. A second activation,
## or key repeat during a tracking update, must never reverse that choice.
func _on_quest_activated(index: int) -> void:
	if _quest_showing_archive or index < 0 or index >= _quest_entries.size() or not quest_list.is_selected(index):
		return
	var entry: Dictionary = _quest_entries[index]
	if _quest_window_hidden(entry):
		_on_quest_show_pressed()
	elif not _entry_tracked(entry):
		_on_quest_track_pressed()

## A finished story can name someone who remembers it. Reuse the Track
## button's space without changing active tracking or touching the payout.
func _sync_quest_archive() -> void:
	quest_replay_button.hide()
	quest_show_button.hide()
	var selected: int = _selected_index(quest_list)
	quest_list.clear()
	for entry: Dictionary in AppState.quest_archive:
		var title := str(entry.get("title", ""))
		var visits := rumour_button.visible and AppState.quest_visits.has(title)
		quest_list.add_item("✓  %s%s  [%s]" % [title, "  ·  Revisit" if visits else "",
			str(entry.get("location", ""))])
		quest_list.set_item_custom_fg_color(quest_list.item_count - 1,
			TextColors.color("quest_completed"))
	quest_track_button.disabled = true
	quest_track_button.text = "Track"
	if AppState.quest_archive.is_empty():
		_set_notes_page("")
		quest_detail.text = ("[center][font_size=16]"
			+ "You have not finished any quests yet.[/font_size][/center]")
		return
	var index: int = clampi(selected, 0, AppState.quest_archive.size() - 1)
	quest_list.select(index)
	_show_archived_quest(index)

func _on_quest_view(archive: bool) -> void:
	if not _reading_notes.is_empty():
		_toggle_notes()
	if _quest_showing_archive == archive:
		# Both are toggle buttons, so pressing the one already down would
		# otherwise un-press it and leave the window showing neither view.
		quest_active_button.button_pressed = not archive
		quest_done_button.button_pressed = archive
		return
	_quest_showing_archive = archive
	quest_list.deselect_all()
	_sync_quests()

## Pins the selected quest to the screen, or unpins it when it is already the
## tracked one.
func _on_quest_track_pressed() -> void:
	var index: int = _selected_index(quest_list)
	if _quest_showing_archive:
		if index >= 0 and index < AppState.quest_archive.size():
			var finished: Dictionary = AppState.quest_archive[index]
			if rumour_button.visible and AppState.quest_visits.has(finished.title):
				_toggle_rumours(false, finished)
		return
	if index < 0 or index >= _quest_entries.size():
		return
	var title: String = str(
		(_quest_entries[index] as Dictionary).get("title", ""))
	var entry: Dictionary = _quest_entries[index]
	if entry.has("_contract_id"):
		Network.contract_request("untrack" if str(AppState.contracts_board.get("tracked_id","")) == str(entry._contract_id) else "track",
			"" if str(AppState.contracts_board.get("tracked_id","")) == str(entry._contract_id) else str(entry._contract_id))
		return
	if bool(entry.get("_campaign", false)) and quest_guide != null:
		quest_guide.set_campaign_tracked(not quest_guide.using_campaign())
		return
	var was_tracked := _entry_tracked(entry)
	if quest_guide != null and quest_guide.has_method("prefer_standard_quest"):
		quest_guide.prefer_standard_quest()
	if quest_guide != null and quest_guide.quest_title() == title:
		if quest_guide.is_quest_tracked() != not was_tracked:
			quest_guide.set_quest_tracked(not was_tracked)
		elif not was_tracked and quest_guide.is_window_hidden():
			quest_guide.show_window()
		else:
			_sync_quests()
		return
	if not was_tracked and not title.is_empty() and title == _tracked_quest_title:
		_hidden_tracked_quests.erase(title)
		_sync_quests()
		return
	if str(entry.get("location", "")) == "Main world":
		var error := Network.send_chat("#quests untrack" if title == _tracked_quest_title else "#quests track " + title)
		if error != OK:
			AppState.append_local_message("Could not update quest tracking. Reconnect and try again.")
		return
	if not _field_tracking_title.is_empty():
		Network.send_chat("#quests untrack")
		_field_tracking_title = ""
	_tracked_quest_title = "" if title == _tracked_quest_title else title
	if not _tracked_quest_title.is_empty():
		_hidden_tracked_quests.erase(_tracked_quest_title)
	_sync_quests()

func _on_quest_hide_pressed() -> void:
	if not _tracked_quest_title.is_empty():
		_hidden_tracked_quests[_tracked_quest_title] = true
	_sync_quests()

func _quest_window_hidden(entry: Dictionary) -> bool:
	var title := str(entry.get("title", ""))
	if bool(entry.get("_campaign", false)) and quest_guide != null:
		return quest_guide.is_campaign_tracked() and quest_guide.is_window_hidden("campaign:" + quest_guide.campaign_identity())
	return _quest_is_tracked(title) and (_hidden_tracked_quests.has(title) \
		or quest_guide != null and quest_guide.is_window_hidden("quest:" + title))

func _on_quest_show_pressed() -> void:
	var index := _selected_index(quest_list)
	if _quest_showing_archive or index < 0 or index >= _quest_entries.size():
		return
	var entry: Dictionary = _quest_entries[index]
	if not _quest_window_hidden(entry):
		return
	if bool(entry.get("_campaign", false)) and quest_guide != null:
		quest_guide.set_campaign_tracked(true)
		return
	var title := str(entry.get("title", ""))
	_hidden_tracked_quests.erase(title)
	if quest_guide != null:
		quest_guide.prefer_standard_quest()
		if quest_guide.quest_title() == title:
			quest_guide.show_window()
	_sync_quests()

func _on_quest_untrack_pressed() -> void:
	_tracked_quest_title = ""
	_sync_quests()

## The tracked quest as the server last stated it. Nothing is remembered from
## an earlier journal: if the server stops listing the quest, the readout goes.
func tracked_quest_titles() -> Array[String]:
	var titles:Array[String]=[]
	if quest_guide!=null and quest_guide.is_quest_tracked():
		var title:String=quest_guide.quest_title()
		if not title.is_empty():titles.append(title)
	if not _tracked_quest_title.is_empty() and _quest_is_tracked(_tracked_quest_title):
		for entry:Dictionary in AppState.quest_journal:
			if str(entry.get("title",""))==_tracked_quest_title and _tracked_quest_title not in titles:
				titles.append(_tracked_quest_title)
	var pact := AppState.pact_target()
	if not pact.is_empty(): titles.append("%s pact" % pact.name)
	return titles

func report_quest_tracking() -> void:
	Network.report_quest_tracking(tracked_quest_titles())

func _sync_tracked_quest() -> void:
	_quest_clock_timer.stop()
	_tracked_quest_entry = {}
	_story_contact = {}
	report_quest_tracking()
	if quest_guide != null and quest_guide.has_method("using_campaign") and quest_guide.using_campaign():
		tracked_quest.hide()
		return
	var tracked: Dictionary = {}
	for entry: Dictionary in AppState.quest_journal:
		if str(entry.get("title", "")) == _tracked_quest_title:
			tracked = entry
			break
	if tracked.is_empty():
		_tracked_quest_title = ""
		_tracked_quest_layout_revision += 1
		tracked_quest.hide()
		return
	if str(tracked.get("location", "")) == "Main world" or (
			quest_guide != null and quest_guide.quest_title() == _tracked_quest_title):
		# The guide owns this quest's window, including its tracking choice.
		tracked_quest.hide()
		return
	if _hidden_tracked_quests.has(_tracked_quest_title):
		tracked_quest.hide()
		return
	var target: int = int(tracked.get("target", 0))
	var full_objective := _tracked_objective(tracked)
	var facts: PackedStringArray = []
	if target > 0:
		facts.append("Progress: %d / %d" % [int(tracked.get("current", 0)), target])
	var location := str(tracked.get("location", ""))
	if not location.is_empty(): facts.append("Location: " + location)
	if bool(tracked.get("ready", false)): facts.append("Ready to turn in.")
	var finds: Array = AppState.quest_notes.get(_tracked_quest_title, [])
	if not finds.is_empty():
		facts.append("\nLast find  ·  " + str(finds.back().text))
	if _tracked_quest_presented_title != _tracked_quest_title:
		_tracked_quest_presented_title = _tracked_quest_title
		_tracked_quest_details_open = false
	# The common foldout supplies its Instructions heading. Keep this body
	# faithful to the journal, including its paragraphs and literal brackets.
	tracked_quest_text.text = full_objective + ("\n\n" + "\n".join(facts) if not facts.is_empty() else "")
	var current := maxi(0, int(tracked.get("current", 0)))
	var summary := {"objective":full_objective.split("\n", false)[0] if not full_objective.strip_edges().is_empty() else "",
		"full_objective":full_objective,
		"counter":"%d / %d" % [current, target] if target > 0 else "",
		"progress":clampf(float(current) / float(target), 0.0, 1.0) if target > 0 else -1.0,
		"secondary":_tracked_quest_secondary(tracked), "alert":""}
	var gesture: String = AppState.quest_gestures.get(_tracked_quest_title, "")
	if _can_play_nails(_tracked_quest_title):
		summary.shortcut = "Play nails"
		summary.shortcut_tip = "Play Pim’s three nails here. Use numbers or sound."
		summary.ribbon_objective = "Play nails here · Expand to play"
	elif not gesture.is_empty():
		summary.shortcut = gesture.capitalize()
		summary.shortcut_tip = "Perform %s here. Nearby players can see you." % gesture.capitalize()
		summary.ribbon_objective = "%s here · Expand to perform" % gesture.capitalize()
	elif AppState.quest_watches.has(_tracked_quest_title):
		summary.ribbon_objective = _watch_text(_tracked_quest_title)
	else:
		_story_contact = _story_destination()
		if not _story_contact.is_empty():
			summary.shortcut = _story_contact.label
			summary.shortcut_tip = _story_contact.tip
			summary.show_map = _story_contact.kind != "map"
	tracked_quest.call("apply_presentation", _tracked_quest_title, summary,
		_tracked_quest_compact, _tracked_quest_details_open)
	tracked_quest.show()
	_tracked_quest_layout_revision += 1
	_fit_tracked_quest_to_content(_tracked_quest_layout_revision)
	if AppState.quest_seconds_left(_tracked_quest_title) > 0 or AppState.quest_watches.has(_tracked_quest_title):
		_tracked_quest_entry = tracked
		_quest_clock_timer.start()

func _on_quest_shortcut_pressed() -> void:
	var button := tracked_quest.get("shortcut") as Button
	var gesture: String = AppState.quest_gestures.get(_tracked_quest_title, "")
	var contact := _pressed_contact
	_pressed_contact = {}
	if not button.is_visible_in_tree() or contact != _story_contact:
		return
	if not contact.is_empty():
		if contact == story_contact() and button.text == contact.label:
			story_contact_requested.emit(contact)
		return
	if _can_play_nails(_tracked_quest_title) and button.text == "Play nails":
		forge_requested.emit({})
	elif not gesture.is_empty() and button.text == gesture.capitalize():
		quest_emote_requested.emit(gesture)


## Only the server can say the watch was kept. Do not count a slow reply
## or a late interruption as a discovery.
func _watch_text(title: String) -> String:
	var left := ceili((int(AppState.quest_watches[title]) - Time.get_ticks_msec()) / 1000.0)
	return "Keep watch · " + clock_text(left) if left > 0 else "Stay here…"


## The journal has an approximate clock on a separate line. Here the
## countdown already runs in the status bar, including with Instructions open.
func _tracked_objective(entry: Dictionary) -> String:
	var objective := str(entry.get("objective", ""))
	if AppState.quest_seconds_left(str(entry.title)) < 0:
		return objective
	var parts := objective.rsplit("\n", true, 1)
	if parts.size() == 2:
		var note := parts[1].strip_edges()
		if note in ["Under two minutes left.", "Under a minute left."] or (
				note.begins_with("About ") and note.ends_with(" minutes left.")):
			return parts[0]
		if note == "Out of time; finish it anyway.":
			return parts[0] + "\nYou can still finish."
	return objective


## The line under the pinned quest's objective: the time left when its stage
## runs against a clock, whether it can be handed in, and where it is.
func _tracked_quest_secondary(tracked: Dictionary) -> String:
	var parts: PackedStringArray = []
	var title := str(tracked.get("title", ""))
	if AppState.quest_watches.has(title):
		parts.append(_watch_text(title))
	var left: int = AppState.quest_seconds_left(title)
	if left > 0:
		parts.append(clock_text(left) + " left")
	elif left == 0:
		parts.append("Time is up · Keep going")
	if bool(tracked.get("ready", false)):
		parts.append("Ready to turn in")
	parts.append(str(tracked.get("location", "unknown")))
	return " · ".join(parts)

func _tick_quest_clock() -> void:
	if _tracked_quest_entry.is_empty() or not tracked_quest.visible:
		_quest_clock_timer.stop()
		return
	(tracked_quest.get("secondary") as Label).text = _tracked_quest_secondary(_tracked_quest_entry)
	var title := str(_tracked_quest_entry.get("title", ""))
	if _tracked_quest_compact and AppState.quest_watches.has(title):
		(tracked_quest.get("heading") as Label).text = _watch_text(title)
	if AppState.quest_seconds_left(title) <= 0 and int(AppState.quest_watches.get(title, 0)) <= Time.get_ticks_msec():
		_quest_clock_timer.stop()

## "1:35", or "1:02:03" above an hour.
static func clock_text(seconds: int) -> String:
	seconds = maxi(0, seconds)
	if seconds >= 3600:
		return "%d:%02d:%02d" % [seconds / 3600, seconds % 3600 / 60, seconds % 60]
	return "%d:%02d" % [seconds / 60, seconds % 60]

func _on_tracked_quest_compact(value: bool) -> void:
	_tracked_quest_compact = value
	if value: _tracked_quest_details_open = false
	_sync_tracked_quest()

func _on_tracked_quest_instructions(value: bool) -> void:
	_tracked_quest_details_open = value
	if value: _tracked_quest_compact = false
	_sync_tracked_quest()

func _fit_tracked_quest_to_content(revision: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if revision != _tracked_quest_layout_revision or not tracked_quest.visible:
		return
	# The shared inline foldout owns bounded scrolling for the full notes.
	tracked_quest.reset_size()

## One list serves both halves of the window, so a selection has to be read
## against whichever half is showing - against the other one it would either
## describe the wrong quest or silently describe nothing.
func _on_quest_selected(index: int) -> void:
	if _quest_showing_archive:
		_show_archived_quest(index)
	else:
		_show_quest(index)
	quest_detail.scroll_to_line(0)

## A notice can lead straight to the right page, even if this discovery
## just finished the story. Reading never changes what the player tracks.
func read_field_notes(title: String) -> void:
	if not AppState.quest_notes.has(title):
		return
	_leave_rumours()
	for archive: bool in [false, true]:
		var entries: Array = AppState.quest_archive if archive else _quest_entries
		for index in entries.size():
			if entries[index].get("title") != title:
				continue
			if _quest_showing_archive != archive:
				_on_quest_view(archive)
			if not quest_panel.visible:
				_toggle(quest_panel)
			quest_list.select(index)
			quest_list.ensure_current_is_visible()
			_reading_notes = title
			_on_quest_selected(index)
			quest_detail.scroll_to_line(0)
			return


func _toggle_notes() -> void:
	var index := _selected_index(quest_list)
	var entries: Array = AppState.quest_archive if _quest_showing_archive else _quest_entries
	if index < 0 or index >= entries.size():
		return
	_reading_notes = "" if _reading_notes else str(entries[index].title)
	_on_quest_selected(index)
	quest_detail.scroll_to_line(0)


func _can_play_nails(title: String) -> bool:
	return AppState.forge_score.get("title") == title and AppState.forge_score.get("part") in ["brass", "flock"]


func _recorded_song(title: String) -> Dictionary:
	var notes: Array = AppState.quest_notes.get(title, [])
	return notes.back().get("song", {}) if not notes.is_empty() else {}


func _sync_song_button(title: String) -> void:
	var play := _can_play_nails(title)
	quest_song_button.visible = play or not _recorded_song(title).is_empty()
	quest_song_button.text = "Play nails" if play else "Play tune"
	quest_song_button.tooltip_text = ("Answer Pim here, or let him play." if play else
		"Hear the tune you taught the birds. Play along without changing it.")


func _set_notes_page(title: String) -> bool:
	_quest_page_title = title
	_sync_song_button(title)
	_sync_button_run()
	var rows: Array = AppState.quest_notes.get(title, [])
	quest_notes_button.visible = not rows.is_empty()
	quest_track_button.custom_minimum_size.x = 154.0 if rows.is_empty() else 92.0
	# A trail has its own page. Give it the room normally used by the list,
	# leaving both journal tabs and the return button within reach.
	var reading := _reading_notes == title and not rows.is_empty()
	if not reading:
		_reading_notes = ""
	_quest_page_space()
	if not reading:
		quest_notes_button.text = "Field notes (%d)" % rows.size()
		return false
	quest_notes_button.text = "Chronicle" if _quest_showing_archive else "Objectives"
	var lines: Array[String] = [
		"[font_size=22][color={quest_heading}][b]%s[/b][/color][/font_size]" % title.replace("[", "[lb]"),
		"[font_size=11][color={quest_heading}][b]FIELD NOTES[/b][/color][/font_size]"]
	# Lead with the latest clue while following a trail. Read a finished
	# tale in the order it happened, from the first find to the last.
	for i in rows.size():
		var index := i if _quest_showing_archive else rows.size() - 1 - i
		var note: Dictionary = rows[index]
		lines.append("\n[color={quest_heading}][b]%02d   %s  ·  %s[/b][/color]" % [
			index + 1, str(note.place).replace("[", "[lb]"), str(note.sky).capitalize()])
		lines.append(str(note.text).replace("[", "[lb]"))
		if note.has("song"):
			var beats := PackedStringArray()
			for digit: String in note.song.tune:
				beats.append(digit)
			lines.append("[color={quest_heading}]Your tune   ·   %s[/color]" % "   ".join(beats))
	var page := _quest_markup("\n".join(lines))
	if quest_detail.text != page:
		quest_detail.text = page
		quest_detail.scroll_to_line(0)
	return true


func _show_archived_quest(index: int) -> void:
	if index < 0 or index >= AppState.quest_archive.size():
		return
	var entry: Dictionary = AppState.quest_archive[index]
	var visits: Array = AppState.quest_visits.get(entry.title, []) if rumour_button.visible else []
	quest_track_button.disabled = visits.is_empty()
	quest_track_button.text = "Track" if visits.is_empty() else "Revisit" if visits.size() == 1 else "Revisit (%d)" % visits.size()
	if _set_notes_page(str(entry.title)):
		return
	quest_detail.text = _quest_markup(("[font_size=22][color={quest_heading}][b]%s[/b][/color][/font_size]"
		+ "\n[font_size=11][color={quest_heading}][b]COMPLETED IN[/b][/color][/font_size]"
		+ "\n%s\n\n"
		+ "[font_size=11][color={quest_heading}][b]CHRONICLE[/b][/color][/font_size]"
		+ "\n%s") % [str(entry.get("title", "")),
			str(entry.get("location", "")), str(entry.get("detail", ""))])

func _show_quest(index: int) -> void:
	if index < 0 or index >= _quest_entries.size():
		return
	var entry: Dictionary = _quest_entries[index]
	var campaign := bool(entry.get("_campaign", false)) and quest_guide != null
	quest_track_button.text = "Untrack" if _entry_tracked(entry) else "Track"
	quest_show_button.visible = _quest_window_hidden(entry)
	quest_replay_button.visible = campaign
	sync_campaign_replay()
	if _set_notes_page(str(entry.get("title", ""))):
		return
	var target: int = int(entry.get("target", 0))
	var lines: Array[String] = [
		"[font_size=22][color={quest_heading}][b]%s[/b][/color][/font_size]"
			% str(entry.get("title", "")),
		"[font_size=11][color={quest_heading}][b]QUEST OBJECTIVES[/b][/color][/font_size]",
		"◆  %s" % str(entry.get("objective", "")),
		"",
		"[font_size=11][color={quest_heading}][b]LOCATION[/b][/color][/font_size]",
		"%s" % str(entry.get("location", "unknown"))]
	var opening: Dictionary = AppState.skill_training.get("opening", {})
	if entry.get("title") == "Help for the Watchpost" and opening.get("status") == "active":
		lines.insert(3, "[color=#bce5ad]%s at hand-in[/color]" % str(opening.reward).replace("[", "[lb]"))
	if bool(entry.get("ready", false)):
		lines.append("\n[color={quest_ready}][b]%s[/b][/color]"
			% tr("ELORIA_QUEST_READY"))
	elif target > 0:
		lines.append("\n[font_size=11][color={quest_heading}][b]PROGRESS[/b][/color][/font_size]")
		lines.append("%d of %d complete"
			% [int(entry.get("current", 0)), target])
	var page := _quest_markup("\n".join(lines))
	if quest_detail.text != page:
		quest_detail.text = page

func sync_campaign_replay() -> void:
	if quest_replay_button == null or quest_guide == null:
		return
	var content: Control = quest_guide.get("campaign_content") as Control
	quest_replay_button.disabled = content == null or not bool(content.get("_replay_available"))
	quest_replay_button.text = "Retry current scene" if content != null \
		and bool(content.get("_replay_retry")) else "Replay current scene"

# --- mail --------------------------------------------------------------------

func _sync_mail() -> void:
	var selected: int = _selected_index(mail_list)
	mail_list.clear()
	for message: Dictionary in AppState.mail:
		mail_list.add_item("%s%s  -  %s" % [
			"" if bool(message.get("read", false)) else "* ",
			str(message.get("sender", "")), str(message.get("subject", ""))])
	if AppState.mail.is_empty():
		mail_body.text = "[center]No mail.[/center]"
		return
	var index: int = clampi(selected, 0, AppState.mail.size() - 1)
	mail_list.select(index)
	_show_mail(index)

func _show_mail(index: int) -> void:
	if index < 0 or index >= AppState.mail.size():
		return
	var message: Dictionary = AppState.mail[index]
	mail_body.text = "[b]%s[/b]\nfrom %s\n\n%s" % [
		str(message.get("subject", "")), str(message.get("sender", "")),
		str(message.get("body", ""))]

func _on_mail_selected(index: int) -> void:
	_show_mail(index)
	if index < 0 or index >= AppState.mail.size():
		return
	var message: Dictionary = AppState.mail[index]
	if bool(message.get("read", false)):
		return
	# The read flag is the server's. Asking it to mark the message read is the
	# only way to change it; the list redraws when the new inbox arrives.
	Network.send_chat("#mail read %d" % int(message.get("mail_id", 0)))

# --- item detail -------------------------------------------------------------

## Whether an item description may open this window. The inventory sets it
## before each request: a plain click wants only the line along the bottom of
## the inventory, and Inspect wants the whole card. The state that arrives is
## the same either way - what changes is whether it is shown here.
var detail_popup_allowed := true
## The inventory workspace can present the same authoritative detail inline.
var item_detail_presenter: Callable

func _sync_detail() -> void:
	if item_detail_presenter.is_valid():
		item_detail_presenter.call(AppState.item_detail, detail_popup_allowed)
		return
	if not bool(AppState.item_detail.get("open", false)) or not detail_popup_allowed:
		detail_panel.hide()
		return
	var tiers := preload("res://src/state/item_instance_tiers.gd")
	var tier: String = str(AppState.item_detail.get("instance_tier", "normal"))
	var lines: Array[String] = ["[color=#%s][b]%s[/b][/color]" % [tiers.color(tier).to_html(false),
		tiers.display_name(str(AppState.item_detail.get("name", "")), tier)]]
	var category: String = str(AppState.item_detail.get("category", ""))
	if not category.is_empty():
		lines.append(category)
	if bool(AppState.item_detail.get("equipped", false)):
		lines.append("[color=#%s]Equipped.[/color]" % TextColors.color("inventory_equipped").to_html(false))
	var quantity: int = int(AppState.item_detail.get("quantity", 0))
	if quantity > 1:
		lines.append("Quantity: %d" % quantity)
	for field: String in ["description", "stats"]:
		var value: String = str(AppState.item_detail.get(field, ""))
		if not value.is_empty():
			lines.append("")
			lines.append(value)
	var comparison_name: String = str(AppState.item_detail.get("comparison_name", ""))
	if not comparison_name.is_empty():
		lines.append("")
		lines.append("[b]Compared with %s[/b]" % comparison_name)
		lines.append(str(AppState.item_detail.get("comparison", "")))
	detail_text.text = "\n".join(lines)
	detail_panel.show()
	detail_panel.move_to_front()

# --- merchant ----------------------------------------------------------------

func _sync_merchant() -> void:
	_merchant_request_pending = false
	if not bool(AppState.merchant.get("open", false)):
		merchant_panel.hide()
		_merchant_actor = -1
		return
	var actor_id := int(AppState.merchant.get("actor_id", -1))
	var opening := _merchant_actor != actor_id
	if opening:
		_merchant_mode = "buy"
		_merchant_type = "All"
		merchant_buy_list.deselect_all()
		merchant_sell_list.deselect_all()
		merchant_search.text = ""
		merchant_quantity.text = "1"
	_merchant_actor = actor_id
	merchant_header.text = str(AppState.merchant.get("npc_name", "Merchant"))
	merchant_header.tooltip_text = merchant_header.text
	_refresh_merchant_items(opening)
	merchant_status.text = ""
	merchant_panel.show()
	merchant_panel.move_to_front()

## Browsing must not acknowledge an in-flight trade.
func _refresh_merchant_items(select_first := false) -> void:
	var selected_id := -1
	if merchant_list != null and not merchant_list.get_selected_items().is_empty():
		selected_id = int(merchant_list.get_item_metadata(merchant_list.get_selected_items()[0]))
	var items: Array = AppState.merchant.get("items", [])
	for child: Node in merchant_filters.get_children():
		merchant_filters.remove_child(child)
		child.queue_free()
	var categories: Array[String] = []
	for entry: Dictionary in MerchantCatalog.browse(items, _merchant_mode == "sell", "All", "", 0):
		var category := MerchantCatalog.category(entry)
		if category not in categories: categories.append(category)
	categories.sort()
	categories.push_front("All")
	if _merchant_type not in categories: categories.append(_merchant_type)
	for category: String in categories:
		var chip := Button.new()
		chip.text = category
		chip.toggle_mode = true
		chip.button_pressed = category == _merchant_type
		HUD_STYLE.button(chip)
		chip.pressed.connect(_merchant_filter_changed.bind(category))
		merchant_filters.add_child(chip)
	for selling: bool in [false, true]:
		var list := merchant_sell_list if selling else merchant_buy_list
		list.clear()
		for entry: Dictionary in MerchantCatalog.browse(items, selling, _merchant_type, merchant_search.text, merchant_sort.selected):
			_add_merchant_row(list, entry, selling)
	merchant_list = merchant_buy_list if _merchant_mode == "buy" else merchant_sell_list
	for index: int in range(merchant_list.item_count):
		if int(merchant_list.get_item_metadata(index)) == selected_id:
			merchant_list.select(index)
			break
	if select_first and merchant_list.get_selected_items().is_empty() and merchant_list.item_count > 0:
		merchant_list.select(0)
	if merchant_list.get_selected_items().is_empty():
		merchant_quantity.text = "1"
	else:
		merchant_list.ensure_current_is_visible()
	_sync_merchant_summary()

## Measure actual cells after the containers have assigned the narrower width.
## Only the item viewport is capped; descriptions and trade controls stay available.
func _queue_merchant_fit() -> void:
	if _merchant_fit_pending: return
	_merchant_fit_pending = true
	_fit_merchant_content.call_deferred()

func _fit_merchant_content() -> void:
	await get_tree().process_frame
	_merchant_fit_pending = false
	if not is_instance_valid(merchant_list): return
	if merchant_list.item_count > 0:
		merchant_list.force_update_list_size()
		var content_bottom := merchant_list.get_item_rect(merchant_list.item_count - 1).end.y
		merchant_list.custom_minimum_size.y = clampf(content_bottom + 8.0, 64.0, 200.0)
	# Reset after minimum sizes propagate so searches can shrink as well as grow.
	merchant_panel.reset_size.call_deferred()
	if not merchant_list.get_selected_items().is_empty():
		merchant_list.ensure_current_is_visible.call_deferred()

func _merchant_filter_changed(category: String) -> void:
	_merchant_type = category
	_refresh_merchant_items()

func _merchant_browse_changed(_value: Variant) -> void:
	_refresh_merchant_items()

func _add_merchant_row(list: ItemList, entry: Dictionary, selling: bool) -> void:
	var name := str(entry.get("name", ""))
	var price := _merchant_price_label(entry, selling)
	var amount := "%d gc" % int(entry.get("sell_price" if selling else "buy_price", 0))
	if not selling and int(entry.get("buy_price",0))<=0:amount="Out of stock"
	if selling and int(entry.get("sell_quantity", 1)) > 1:
		amount += "/%d" % int(entry.sell_quantity)
	var label := amount + ("\n×%d" % int(entry.get("owned", 0)) if selling else "")
	var row := list.item_count
	list.add_item(label, _named_icon(int(entry.get("image_id", 0)), name))
	list.set_item_metadata(row, int(entry.get("index", row)))
	list.set_item_tooltip(row, "%s\n%s\n%s: %s\nIn your pack: %d" % [MerchantNames.tooltip(name), MerchantCatalog.category(entry), "Sell price" if selling else "Buy price", price, int(entry.get("owned", 0))])

func _merchant_price_label(entry: Dictionary, selling: bool) -> String:
	var price := int(entry.get("sell_price" if selling else "buy_price", 0))
	if not selling and price<=0:return "Out of stock"
	var lot := maxi(1, int(entry.get("sell_quantity", 1))) if selling else 1
	return "%d gc each" % price if lot == 1 else "%s gc each (%d for %d gc)" % [str(float(price) / lot), lot, price]

func _on_merchant_selected(_index: int, mode: String) -> void:
	merchant_quantity.text = "1"
	_merchant_mode = mode
	merchant_list = merchant_buy_list if mode == "buy" else merchant_sell_list
	merchant_quantity.text = str(maxi(1, int(_merchant_entry().get("sell_quantity", 1)))) if mode == "sell" else "1"
	(merchant_sell_list if mode == "buy" else merchant_buy_list).deselect_all()
	merchant_list.ensure_current_is_visible()
	_sync_merchant_summary()

func _on_merchant_mode(mode: String) -> void:
	merchant_quantity.text = "1"
	_merchant_mode = mode
	merchant_buy_list.deselect_all()
	merchant_sell_list.deselect_all()
	_refresh_merchant_items(true)
	merchant_quantity.text = str(maxi(1, int(_merchant_entry().get("sell_quantity", 1)))) if mode == "sell" else "1"
	_sync_merchant_summary()

func _merchant_entry() -> Dictionary:
	var selected := merchant_list.get_selected_items()
	if selected.is_empty():
		return {}
	var item_index := int(merchant_list.get_item_metadata(selected[0]))
	for entry: Dictionary in AppState.merchant.get("items", []) as Array:
		if int(entry.get("index", -1)) == item_index:
			return entry
	return {}

func _merchant_maximum(entry: Dictionary) -> int:
	if entry.is_empty():
		return 0
	if _merchant_mode == "sell":
		var lot := maxi(1, int(entry.get("sell_quantity", 1)))
		var owned := mini(1000000, int(entry.get("owned", 0)))
		return owned - owned % lot
	var price := int(entry.get("buy_price", 0))
	if price<=0:return 0
	var maximum := mini(1000000, int(AppState.merchant.get("gold", 0)) / price)
	var weight := int(entry.get("emu", 0))
	if weight > 0:
		var free := maxi(0, int(AppState.merchant.get("capacity", 0)) - int(AppState.merchant.get("carried", 0)))
		maximum = mini(maximum, free / weight)
	return maximum

func _merchant_change_quantity(delta: int) -> void:
	var lot := maxi(1, int(_merchant_entry().get("sell_quantity", 1))) if _merchant_mode == "sell" else 1
	merchant_quantity.text = str(clampi(int(merchant_quantity.text) + delta * lot, lot, 1000000))
	_sync_merchant_summary()

func _merchant_set_quantity(value: int) -> void:
	merchant_quantity.text = str(value)
	_sync_merchant_summary()

func _merchant_quantity_preset_pressed(index: int) -> void:
	_commit_merchant_preset(true)
	_merchant_set_quantity(_merchant_quantities.values[index])

func _sync_merchant_quantity_presets() -> void:
	for index: int in range(_merchant_preset_buttons.size()):
		var value: int = _merchant_quantities.values[index]
		_merchant_preset_buttons[index].text = str(value)
		_merchant_preset_buttons[index].tooltip_text = "Set quantity to %d. Right-click to edit." % value

## Commit before the outside click reaches its target, including focusless HUD buttons.
func _input(event: InputEvent) -> void:
	if _merchant_preset_index < 0: return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_end_merchant_preset_edit()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT] \
			and not _merchant_preset_input.get_global_rect().has_point(event.position):
		_commit_merchant_preset(true)

func _merchant_preset_gui_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_commit_merchant_preset(true)
		_merchant_preset_index = index
		var button := _merchant_preset_buttons[index]
		if _merchant_preset_input.get_parent() != button:
			_merchant_preset_input.reparent(button)
		_merchant_preset_input.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_merchant_preset_input.text = str(_merchant_quantities.values[index])
		_merchant_preset_input.tooltip_text = "Enter to save · Escape to cancel · 1–1,000,000"
		_merchant_preset_input.add_theme_color_override("font_color", HUD_STYLE.TEXT)
		_merchant_preset_input.show()
		_merchant_preset_input.grab_focus()
		_merchant_preset_input.deselect()
		_merchant_preset_input.caret_column = _merchant_preset_input.text.length()
		button.accept_event()

func _merchant_preset_edit_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			_end_merchant_preset_edit()
			_merchant_preset_input.accept_event()
		elif event.keycode in [KEY_BACKSPACE, KEY_DELETE, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END, KEY_ENTER, KEY_KP_ENTER, KEY_TAB]:
			return
		elif event.unicode != 0 and not event.ctrl_pressed and not event.meta_pressed \
				and (event.unicode < 48 or event.unicode > 57):
			_merchant_preset_input.accept_event()

func _end_merchant_preset_edit() -> void:
	_merchant_preset_index = -1
	_merchant_preset_input.hide()
	_merchant_preset_input.release_focus()

func _commit_merchant_preset(finish_on_invalid := false) -> void:
	if _merchant_preset_index < 0: return
	var typed := _merchant_preset_input.text.strip_edges()
	if not typed.is_valid_int() or int(typed) < 1 or int(typed) > MerchantQuantities.MAXIMUM:
		_merchant_preset_input.tooltip_text = "Use a whole number from 1 to 1,000,000."
		_merchant_preset_input.add_theme_color_override("font_color", Color("ee8880"))
		if finish_on_invalid: _end_merchant_preset_edit()
		return
	var error := _merchant_quantities.save_value(_merchant_preset_index, int(typed), preferences_path)
	if error != OK:
		_merchant_preset_input.tooltip_text = "Could not save this preset: " + error_string(error)
		_merchant_preset_input.add_theme_color_override("font_color", Color("ee8880"))
		if finish_on_invalid:
			merchant_status.text = "Could not save preset."
			_end_merchant_preset_edit()
		return
	_sync_merchant_quantity_presets()
	_end_merchant_preset_edit()

func _merchant_set_maximum() -> void:
	merchant_quantity.text = str(maxi(1, _merchant_maximum(_merchant_entry())))
	_sync_merchant_summary()

func _sync_merchant_summary(_text: String = "") -> void:
	_queue_merchant_fit()
	merchant_buy_list.visible = _merchant_mode == "buy" and merchant_buy_list.item_count > 0
	merchant_sell_list.visible = _merchant_mode == "sell" and merchant_sell_list.item_count > 0
	merchant_empty_pack.visible = merchant_list.item_count == 0
	merchant_empty_pack.text = "No matching goods. Try another type or search." if _merchant_mode == "buy" else "No matching items this merchant buys in your backpack."
	merchant_buy_mode.set_pressed_no_signal(_merchant_mode == "buy")
	merchant_sell_mode.set_pressed_no_signal(_merchant_mode == "sell")
	var entry := _merchant_entry()
	merchant_trade.disabled = true
	merchant_trade.tooltip_text = ""
	merchant_trade.text = "Buy" if _merchant_mode == "buy" else "Sell"
	if entry.is_empty():
		merchant_selection.text = "Select an item to buy or sell."
		merchant_description.text = "Select an item to read its description."
		merchant_totals.text = "Gold: %d gc · Carry: %d/%d" % [int(AppState.merchant.get("gold", 0)), int(AppState.merchant.get("carried", 0)), int(AppState.merchant.get("capacity", 0))]
		merchant_selected_icon.texture = null
		merchant_trade.text = "Buy" if _merchant_mode == "buy" else "Sell"
		return
	var buying := _merchant_mode == "buy"
	var price := int(entry.get("buy_price" if buying else "sell_price", 0))
	if buying and price<=0:
		merchant_selected_icon.texture=_named_icon(int(entry.get("image_id",0)),str(entry.get("name","")))
		merchant_selection.text=MerchantNames.display(str(entry.get("name","")))+"\nOut of stock"
		merchant_description.text=str(entry.get("description","Restore this merchant’s supply line to unlock purchases."))
		merchant_totals.text="Out of stock · speak with Ilka Tarn about the supply ledger."
		return
	merchant_selection.text = "%s\n%s · %s" % [MerchantNames.display(str(entry.get("name", ""))), MerchantCatalog.category(entry), _merchant_price_label(entry, not buying)]
	merchant_selection.tooltip_text = merchant_selection.text
	merchant_selected_icon.texture = _named_icon(int(entry.get("image_id", 0)), str(entry.get("name", "")))
	var description := str(entry.get("description", "")).strip_edges()
	merchant_description.text = description if not description.is_empty() else "No description available."
	var quantity_text := merchant_quantity.text.strip_edges()
	var valid := quantity_text.is_valid_int() and int(quantity_text) >= 1 and int(quantity_text) <= 1000000
	if not valid:
		merchant_totals.text = "Enter a whole quantity\nbetween 1 and 1,000,000."
		return
	var quantity := int(quantity_text)
	var lot := 1 if buying else maxi(1, int(entry.get("sell_quantity", 1)))
	if quantity % lot != 0:
		merchant_totals.text = "Sell in multiples of %d.\n%d items = %d gc." % [lot, lot, price]
		return
	var maximum := _merchant_maximum(entry)
	merchant_trade.text = "%s %d" % ["Buy" if buying else "Sell", quantity]
	if not buying and maximum == 0 and lot > 1:
		merchant_totals.text = "Need %d items to sell\nfor %d gc." % [lot, price]
		return
	if quantity > maximum:
		merchant_totals.text = "Maximum available: %d\n%s" % [maximum,
			"Not enough gold or free carry space." if buying else "You do not own that many."]
		merchant_trade.tooltip_text = merchant_totals.text
		return
	var total := quantity / lot * price
	var gold_after := int(AppState.merchant.get("gold", 0)) + (-total if buying else total)
	merchant_totals.text = "%s: %d gc · Gold: %d gc\nGold after: %d gc" % ["Cost" if buying else "Receive", total, int(AppState.merchant.get("gold", 0)), gold_after]
	if entry.has("emu"):
		var carry_after := int(AppState.merchant.get("carried", 0)) + int(entry.emu) * quantity * (1 if buying else -1)
		merchant_totals.text += " · Carry after: %d/%d" % [maxi(0, carry_after), int(AppState.merchant.get("capacity", 0))]
	merchant_trade.text = "%s · %d gc" % ["Buy" if buying else "Sell", total]
	merchant_trade.disabled = _merchant_request_pending
	merchant_trade.tooltip_text = "Waiting for the merchant's response." if _merchant_request_pending else ""

## The dedicated shop command accepts an exact quantity in one request. The
## server validates stock, gold, carrying capacity and ownership as before.
func _merchant_trade_command() -> String:
	var quantity_text := merchant_quantity.text.strip_edges()
	if not quantity_text.is_valid_int() or int(quantity_text) < 1 or int(quantity_text) > 1000000:
		merchant_status.text = "Enter a whole quantity between 1 and 1,000,000."
		return ""
	var actor_id: int = int(AppState.merchant.get("actor_id", -1))
	var selected: PackedInt32Array = merchant_list.get_selected_items()
	if actor_id < 0 or selected.is_empty():
		merchant_status.text = "Select an item first."
		return ""
	var item_index: int = int(merchant_list.get_item_metadata(int(selected[0])))
	return "#shop %s %d %d %d" % [_merchant_mode, actor_id, item_index, int(quantity_text)]


func _on_merchant_trade() -> void:
	_sync_merchant_summary()
	if merchant_trade.disabled:
		return
	var command := _merchant_trade_command()
	if command.is_empty():
		return
	var trade_error: Error = Network.send_chat(command)
	if trade_error != OK:
		merchant_status.text = "Merchant request failed: " + error_string(trade_error)
		return
	_merchant_request_pending = true
	_sync_merchant_summary()
	merchant_status.text = "Buying…" if _merchant_mode == "buy" else "Selling…"

# --- marketplace -------------------------------------------------------------

## The Nymara Exchange. Browse and My listings are pages the server states;
## Sell is the player's own pack, read from the inventory the client already
## holds, so listing something never asks for a slot number. Every request is
## the `#auction` command a player could type in chat, and the window redraws
## from the state the server answers with. A server that heard
## `market_window_v2` answers refusals that way too, and pages and searches
## the whole market; v3 adds filters, sorting, and private sales history.
## An older one shows its first twenty rows unpaged.

func toggle_marketplace() -> void:
	if market_panel.visible:
		_close_marketplace()
	else:
		_market_send("#auction ui browse", "Opening the Exchange…")

func _close_marketplace() -> void:
	_market_transmit("#auction close")
	market_price_dialog.hide()
	AppState.close_marketplace()

func _sync_marketplace() -> void:
	if not bool(AppState.marketplace.get("open", false)):
		market_price_dialog.hide()
		market_panel.hide()
		_market_tab = "browse"
		_market_request_msec = -1
		return
	var tab: String = str(AppState.marketplace.get("market_view",
		"mine" if int(AppState.marketplace.get("view", 0)) == 1 else "browse"))
	if tab != _market_tab or not market_panel.visible:
		market_list.deselect_all()
	_market_tab = tab
	_market_request_msec = -1
	var notice: String = str(AppState.marketplace.get("notice", ""))
	match int(AppState.marketplace.get("notice_kind", EloriaProtocol.MARKET_NOTICE_NONE)):
		EloriaProtocol.MARKET_NOTICE_DONE:
			_market_status(notice, "market_completed")
		EloriaProtocol.MARKET_NOTICE_REFUSED:
			_market_status(notice, "market_refused")
		_:
			_market_status("", "ui_disabled")
	if not market_search.has_focus():
		market_search.text = str(AppState.marketplace.get("query", ""))
	_sync_market_filters()
	_render_market()
	market_panel.show()
	market_panel.move_to_front()

func _render_market() -> void:
	var state: Dictionary = AppState.marketplace
	var paged: bool = int(state.get("version", 1)) >= 2
	var selling: bool = _market_tab == "sell"
	var history: bool = _market_tab == "history"
	var advanced: bool = int(state.get("version", 1)) >= 3
	var can_trade := bool(state.get("can_trade", false))
	(market_tabs["sell"] as Button).disabled = not can_trade
	(market_tabs["sell"] as Button).tooltip_text = "Visit an Exchange NPC within four tiles to list new items." if not can_trade else "List an item from your pack."
	market_list.visible = not history
	market_history.visible = history
	(market_tabs["history"] as Button).visible = advanced
	market_filters_box.visible = advanced and not selling
	for tab: String in market_tabs:
		(market_tabs[tab] as Button).set_pressed_no_signal(tab == _market_tab)
	var gold: int = int(state.get("gold", 0))
	var returned: int = int(state.get("returned_items", 0))
	market_header.text = "Proceeds: %s gc    ·    Return escrow: %s item%s" % [
		_market_number(gold), _market_number(returned), "" if returned == 1 else "s"]
	market_collect.disabled = not can_trade or (gold <= 0 and returned <= 0)
	market_collect.tooltip_text = ("Nothing is waiting for you." if market_collect.disabled
		else "Take your sale proceeds and returned items into your pack.")
	if not can_trade:
		market_collect.tooltip_text = "Visit an Exchange NPC within four tiles to collect escrow."
		market_header.text += "    ·    Remote access: prices and voting only"
	market_search_row.visible = paged and not selling
	market_page_row.visible = paged and not selling
	var selected_items: PackedInt32Array = market_list.get_selected_items()
	var previous_key: int = (int(market_list.get_item_metadata(selected_items[0]))
		if not selected_items.is_empty() else -1)
	var previous_index: int = int(selected_items[0]) if not selected_items.is_empty() else 0
	market_list.clear()
	if selling:
		for entry: Dictionary in _market_sell_entries():
			var row: int = market_list.item_count
			market_list.add_item("%s  ×%d" % [str(entry.name), int(entry.quantity)],
				_named_icon(int(entry.image_id), str(entry.name)))
			market_list.set_item_metadata(row, int(entry.slot))
			market_list.set_item_tooltip(row, "%s\nIn your pack: %d" % [
				str(entry.name), int(entry.quantity)])
	elif history:
		_render_market_sales(state.get("history", []) as Array)
	else:
		for listing: Dictionary in state.get("listings", []) as Array:
			_add_market_row(listing)
	var restored := false
	for row: int in range(market_list.item_count):
		if int(market_list.get_item_metadata(row)) == previous_key:
			market_list.select(row)
			restored = true
			break
	if not restored and market_list.item_count > 0:
		market_list.select(clampi(previous_index, 0, market_list.item_count - 1))
		_reset_market_amounts()
	if not market_list.get_selected_items().is_empty():
		market_list.ensure_current_is_visible()
	market_empty.visible = ((state.get("history", []) as Array).is_empty()
		if history else market_list.item_count == 0)
	market_empty.text = _market_empty_text()
	if paged:
		_render_market_page(state)
	var returns: Array = state.get("returns", []) as Array
	market_returns_box.visible = _market_tab == "mine" and not returns.is_empty()
	market_returns.clear()
	for entry: Dictionary in returns:
		var row: int = market_returns.item_count
		market_returns.add_item("%s  ×%d    ·    %s" % [str(entry.get("item_name", "")),
			int(entry.get("quantity", 0)), _market_return_reason(str(entry.get("reason", "")))],
			_named_icon(int(entry.get("image_id", 0)), str(entry.get("item_name", ""))))
		market_returns.set_item_selectable(row, false)
		if str(entry.get("reason", "")) == "expired":
			market_returns.set_item_custom_fg_color(row, TextColors.color("market_expiring"))
	_sync_market_footer()
	# A container grows to fit and never shrinks back; the window is a fixed size.
	market_panel.size = MARKET_SIZE

func _add_market_row(listing: Dictionary) -> void:
	var item_name: String = str(listing.get("item_name", ""))
	var quantity: int = int(listing.get("quantity", 0))
	var price: int = int(listing.get("unit_price", 0))
	var seconds: int = int(listing.get("seconds_left", 0))
	var own: bool = bool(listing.get("own", false))
	# Plain and enchanted copies share a name and an icon; the tier is the
	# only thing on the row that tells them apart.
	var tier: String = str(listing.get("instance_tier", ""))
	var enchanted: bool = tier == "magic" or tier == "rare"
	var label: String = InstanceTiers.display_name(item_name, tier)
	if enchanted:
		label += " (%s)" % tier.capitalize()
	var parts: Array[String] = ["%s  ×%d" % [label, quantity], "%s gc each" % _market_number(price)]
	if _market_tab == "browse":
		parts.append("your listing" if own else str(listing.get("seller", "")))
	parts.append(_market_time_left(seconds))
	var row: int = market_list.item_count
	market_list.add_item("    ·    ".join(PackedStringArray(parts)), _named_icon(int(listing.get("image_id", 0)), item_name))
	market_list.set_item_metadata(row, int(listing.get("listing_id", -1)))
	var copies: String = _market_copy_text(listing)
	market_list.set_item_tooltip(row, "Listing #%d\n%s ×%d at %s gc each (%s gc for all)\nSeller: %s\nExpires: %s%s" % [
		int(listing.get("listing_id", -1)), item_name, quantity, _market_number(price),
		_market_number(price * quantity), str(listing.get("seller", "")), _market_time_left(seconds),
		"" if copies.is_empty() else "\n" + copies])
	if enchanted:
		market_list.set_item_custom_fg_color(row, InstanceTiers.color(tier))
	elif seconds < MARKET_EXPIRING_SECONDS:
		market_list.set_item_custom_fg_color(row, TextColors.color("market_expiring"))
	elif own and _market_tab == "browse":
		market_list.set_item_custom_fg_color(row, TextColors.color("ui_disabled"))

## What an equipment listing holds, or "" when the server did not say
## (stackables, or a server without market_instance_tiers_v1).
func _market_copy_text(listing: Dictionary) -> String:
	if not listing.has("copies"):
		return ""
	var runs: Array = listing.get("copies", []) as Array
	var more: int = int(listing.get("more_copies", 0))
	if runs.size() == 1 and more == 0 and int((runs[0] as Dictionary).get("quantity", 0)) == 1:
		var only: Dictionary = runs[0] as Dictionary
		var effects: Array = only.get("effects", []) as Array
		if str(only.get("tier", "normal")) == "normal" or effects.is_empty():
			return "Plain copy: no enchantments."
		# One wrapped line, so the list keeps its rows.
		return "%s copy: %s" % [str(only.tier).capitalize(), "  ·  ".join(PackedStringArray(effects))]
	var lines: Array[String] = ["Copies, in the order a purchase takes them:"]
	for raw: Variant in runs:
		var run: Dictionary = raw as Dictionary
		var tier: String = str(run.get("tier", "normal"))
		var effects: Array = run.get("effects", []) as Array
		if tier == "normal" or effects.is_empty():
			lines.append("%d plain" % int(run.get("quantity", 0)))
		else:
			lines.append("%d %s: %s" % [int(run.get("quantity", 0)), tier,
				" ".join(PackedStringArray(effects))])
	if more > 0:
		lines.append("…and %d more." % more)
	return "\n".join(PackedStringArray(lines))

func _show_market_copies(listing: Dictionary) -> void:
	var text: String = _market_copy_text(listing)
	market_copies.text = text
	market_copies.visible = not text.is_empty()
	var tier: String = str(listing.get("instance_tier", "normal"))
	market_copies.add_theme_color_override("font_color", InstanceTiers.color(tier)
		if tier == "magic" or tier == "rare" else TextColors.color("ui_label"))

func _render_market_sales(sales: Array) -> void:
	var selected: TreeItem = market_history.get_selected()
	var previous: int = int((selected.get_metadata(0) as Dictionary).get("transaction_id", -1)) if selected else -1
	market_history.clear()
	var tree_root: TreeItem = market_history.create_item()
	var first: TreeItem
	var restored := false
	for sale: Dictionary in sales:
		var row: TreeItem = market_history.create_item(tree_root)
		if first == null:
			first = row
		var item_name: String = str(sale.get("item_name", ""))
		row.set_text(0, item_name)
		row.set_icon(0, _named_icon(int(sale.get("image_id", 0)), item_name))
		row.set_icon_max_width(0, 28)
		row.set_text(1, _market_number(int(sale.get("quantity", 0))))
		row.set_text(2, str(sale.get("buyer", "")))
		row.set_text(3, _market_number(int(sale.get("total", 0))))
		row.set_text(4, _market_sale_time(int(sale.get("created_at", 0))).trim_suffix(" UTC"))
		row.set_text_alignment(1, HORIZONTAL_ALIGNMENT_CENTER)
		row.set_text_alignment(3, HORIZONTAL_ALIGNMENT_RIGHT)
		row.set_text_alignment(4, HORIZONTAL_ALIGNMENT_CENTER)
		row.set_metadata(0, sale)
		var tooltip: String = "Listing #%d · Sale #%d\n%s ×%s at %s gc each\nBought by %s · %s" % [
			int(sale.get("listing_id", 0)), int(sale.get("transaction_id", 0)), item_name,
			_market_number(int(sale.get("quantity", 0))), _market_number(int(sale.get("unit_price", 0))),
			str(sale.get("buyer", "")), _market_sale_time(int(sale.get("created_at", 0)))]
		for column: int in range(5):
			row.set_tooltip_text(column, tooltip)
		if int(sale.get("transaction_id", -1)) == previous:
			row.select(0)
			restored = true
	if not restored and first != null:
		first.select(0)

func _market_sale_time(timestamp: int) -> String:
	return Time.get_datetime_string_from_unix_time(timestamp, true).left(16) + " UTC"

func _render_market_page(state: Dictionary) -> void:
	var total: int = int(state.get("total", 0))
	var offset: int = int(state.get("offset", 0))
	var page_size: int = maxi(1, int(state.get("page_size", 20)))
	var history: bool = _market_tab == "history"
	var shown: int = (state.get("history" if history else "listings", []) as Array).size()
	var noun: String = "sale" if history else "listing"
	var query: String = str(state.get("query", ""))
	var matching: String = "  matching “%s”" % query if not query.is_empty() else ""
	if total == 0:
		market_page_label.text = "No %ss" % noun + matching
	else:
		market_page_label.text = "%s–%s of %s %s%s%s" % [_market_number(offset + 1),
			_market_number(offset + maxi(1, shown)), _market_number(total),
			noun, "" if total == 1 else "s", matching]
	market_previous.disabled = offset <= 0
	market_next.disabled = offset + page_size >= total

func _market_empty_text() -> String:
	var query: String = str(AppState.marketplace.get("query", ""))
	if _market_tab == "history":
		return ("No sales match these filters. Clear filters to see all recorded sales."
			if _market_has_filters() else "No sales yet. Purchases of your listings will appear here.")
	if int(AppState.marketplace.get("version", 1)) >= 3 and _market_has_filters():
		return "No listings match these filters. Try a wider price range or Clear filters."
	match _market_tab:
		"sell":
			return "Your pack holds nothing to list. Gold Coins are the Exchange's currency."
		"mine":
			return ("None of your listings match “%s”." % query if not query.is_empty()
				else "You have no active listings. Sell lists something from your pack.")
	return ("No listings match “%s”." % query if not query.is_empty()
		else "Nothing is listed on the Exchange right now.")

func _market_return_reason(reason: String) -> String:
	match reason:
		"expired":
			return "expired - waiting in return escrow"
		"cancelled":
			return "canceled - waiting in return escrow"
	return "waiting in return escrow"

## What the player can list: their pack, not what they wear, and not the
## currency the Exchange trades in.
func _market_sell_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var slots: Array = AppState.inventory.keys()
	slots.sort()
	for raw_slot: Variant in slots:
		var slot: int = int(raw_slot)
		if slot < 0 or (slot >= MARKET_PACK_SLOTS and slot < 127):
			continue
		var item: Dictionary = AppState.inventory[raw_slot] as Dictionary
		var quantity: int = int(item.get("quantity", 0))
		var item_name: String = str(AppState.inventory_names.get(slot, ""))
		if quantity <= 0 or item_name == "Gold Coins":
			continue
		var image_id: int = int(item.get("image_id", 0))
		entries.append({"slot": slot, "quantity": quantity, "image_id": image_id,
			"name": item_name if not item_name.is_empty() else "Item #%d" % image_id})
	return entries

func _market_entry() -> Dictionary:
	if _market_tab == "history":
		var row: TreeItem = market_history.get_selected()
		return row.get_metadata(0) as Dictionary if row else {}
	var selected: PackedInt32Array = market_list.get_selected_items()
	if selected.is_empty():
		return {}
	var key: int = int(market_list.get_item_metadata(selected[0]))
	if _market_tab == "sell":
		for entry: Dictionary in _market_sell_entries():
			if int(entry.slot) == key:
				return entry
		return {}
	for listing: Dictionary in AppState.marketplace.get("listings", []) as Array:
		if int(listing.get("listing_id", -1)) == key:
			return listing
	return {}

## Gold the player is carrying, or -1 when the client cannot name its slots.
func _market_carried_gold() -> int:
	if AppState.inventory_names.is_empty():
		return -1
	var total := 0
	for raw_slot: Variant in AppState.inventory:
		if str(AppState.inventory_names.get(int(raw_slot), "")) == "Gold Coins":
			total += int((AppState.inventory[raw_slot] as Dictionary).get("quantity", 0))
	return total

## A whole quantity from 1 to `maximum`, or -1.
func _market_quantity(maximum: int) -> int:
	var text: String = market_quantity.text.strip_edges()
	if not text.is_valid_int():
		return -1
	var quantity: int = int(text)
	return quantity if quantity >= 1 and quantity <= maximum else -1

## A whole unit price the server accepts, or -1.
func _market_price() -> int:
	var text: String = market_price.text.strip_edges().replace(",", "")
	if not text.is_valid_int():
		return -1
	var price: int = int(text)
	return price if price >= 1 and price <= MARKET_PRICE_LIMIT else -1

func _reset_market_amounts() -> void:
	var entry: Dictionary = _market_entry()
	# A whole stack is what is usually listed; one is the cautious purchase.
	market_quantity.text = (str(int(entry.get("quantity", 1)))
		if _market_tab == "sell" and not entry.is_empty() else "1")
	if _market_tab == "sell":
		market_price.text = ""

func _on_market_selected(_index: int) -> void:
	_reset_market_amounts()
	_sync_market_footer()

func _market_change_quantity(delta: int) -> void:
	var text: String = market_quantity.text.strip_edges()
	var current: int = int(text) if text.is_valid_int() else 0
	market_quantity.text = str(clampi(current + delta, 1, maxi(1, _market_maximum())))
	_sync_market_footer()

func _market_set_all() -> void:
	market_quantity.text = str(maxi(1, _market_maximum()))
	_sync_market_footer()

func _market_maximum() -> int:
	return int(_market_entry().get("quantity", 1))

func _market_waiting() -> bool:
	return (_market_request_msec >= 0
		and Time.get_ticks_msec() - _market_request_msec < MARKET_REQUEST_MSEC)

func _sync_market_footer(_text: String = "") -> void:
	var buying: bool = _market_tab == "browse"
	var managing: bool = _market_tab == "mine"
	var selling: bool = _market_tab == "sell"
	market_quantity_box.visible = buying or selling
	market_price_box.visible = selling
	market_buy.visible = buying
	market_renew.visible = managing
	market_cancel.visible = managing
	market_sell.visible = selling
	market_reprice.visible = managing
	market_votes.visible = false
	for button: Button in [market_buy, market_renew, market_cancel, market_sell, market_reprice, market_votes]:
		button.disabled = true
		button.tooltip_text = ""
	market_buy.text = "Buy"
	market_sell.text = "List for sale"
	market_totals.text = ""
	market_copies.visible = false
	var waiting: bool = _market_waiting()
	var entry: Dictionary = _market_entry()
	var can_trade := bool(AppState.marketplace.get("can_trade", false))
	if _market_tab == "history":
		market_selected_icon.texture = null
		market_selection.text = "Your completed sales · times shown in UTC"
		if not entry.is_empty():
			market_selected_icon.texture = _named_icon(int(entry.get("image_id", 0)), str(entry.get("item_name", "")))
			market_selection.text = "Listing #%d · %s gc each · %s gc received" % [
				int(entry.get("listing_id", 0)), _market_number(int(entry.get("unit_price", 0))),
				_market_number(int(entry.get("total", 0)))]
		return
	if entry.is_empty():
		market_selected_icon.texture = null
		market_selection.text = ("Select an item from your pack to list it." if selling
			else "Select one of your listings to renew or cancel it." if managing
			else "Select a listing to buy from it.")
		return
	var item_name: String = str(entry.get("name" if selling else "item_name", ""))
	market_selected_icon.texture = _named_icon(int(entry.get("image_id", 0)), item_name)
	var quantity_limit: int = int(entry.get("quantity", 0))
	if not selling:
		_show_market_copies(entry)
	if managing:
		market_reprice.text = "Propose price…" if bool(entry.get("party_owned", false)) else "Edit price…"
		market_reprice.disabled = waiting
		if bool(entry.get("party_owned", false)):
			market_selection.text = "Party-owned listing"
			var run_id := _market_party_run(entry)
			market_totals.text = "Price changes and withdrawals\nrequire the original party's vote."
			market_reprice.disabled = waiting or run_id.is_empty()
			market_votes.visible = true
			market_votes.disabled = waiting or run_id.is_empty()
			market_renew.disabled = true
			market_cancel.disabled = true
			return
		market_selection.text = "%s  ×%d    ·    %s gc each\nExpires in %s." % [item_name,
			quantity_limit, _market_number(int(entry.get("unit_price", 0))),
			_market_time_left(int(entry.get("seconds_left", 0))).trim_suffix(" left")]
		market_totals.text = "Renew: 365 days from now.\nCancel or expiry: back to you\nthrough return escrow."
		market_renew.disabled = waiting
		market_cancel.disabled = waiting or not can_trade
		if not can_trade: market_cancel.tooltip_text = "Visit an Exchange NPC within four tiles to cancel a listing."
		return
	if buying:
		var price: int = int(entry.get("unit_price", 0))
		if bool(entry.get("own", false)):
			market_selection.text = "%s  ×%d    ·    %s gc each\nYour own listing: see My listings." % [
				item_name, quantity_limit, _market_number(price)]
			market_buy.tooltip_text = "The Exchange will not sell you your own listing."
			return
		market_selection.text = "%s\n%s gc each    ·    %d on offer" % [
			item_name, _market_number(price), quantity_limit]
		var quantity: int = _market_quantity(quantity_limit)
		if quantity < 0:
			market_totals.text = "Enter a whole quantity\nfrom 1 to %d." % quantity_limit
			return
		var cost: int = quantity * price
		var carried: int = _market_carried_gold()
		market_totals.text = "Cost: %s gc" % _market_number(cost)
		market_buy.text = "Buy %d" % quantity
		if carried >= 0:
			market_totals.text += "\nYou carry: %s gc" % _market_number(carried)
			if cost > carried:
				market_totals.text += "\nNot enough gold."
				market_buy.tooltip_text = "You need %s gc." % _market_number(cost)
				return
		market_buy.disabled = waiting or not can_trade
		if not can_trade:
			market_buy.tooltip_text = "Visit an Exchange NPC within four tiles to buy items."
			market_totals.text += "\nVisit an Exchange NPC to buy."
		return
	market_selection.text = "%s\n%d in your pack" % [item_name, quantity_limit]
	var amount: int = _market_quantity(quantity_limit)
	if amount < 0:
		market_totals.text = "Enter a whole quantity\nfrom 1 to %d." % quantity_limit
		return
	market_sell.text = "List %d" % amount
	var unit_price: int = _market_price()
	if unit_price < 0:
		market_totals.text = "Enter a price per item\nin whole gold coins."
		return
	market_totals.text = "%s gc if all sell\nListed for 365 days." % _market_number(amount * unit_price)
	market_sell.disabled = waiting or not can_trade

func _market_status(text: String, role: String) -> void:
	market_status.text = text
	TextColors.bind(market_status, role)

## Sends one `#auction` command. The window redraws from the state the server
## answers with; until then the action buttons hold off a second click.
func _market_transmit(command: String) -> Error:
	return market_sender.call(command) if market_sender.is_valid() else Network.send_chat(command)

func _market_send(command: String, waiting_text: String) -> void:
	if command.is_empty():
		return
	var error: Error = _market_transmit(command)
	if error != OK:
		_market_status("The request was not sent: " + error_string(error), "market_refused")
		return
	_market_status(waiting_text, "ui_disabled")
	# Only a version-2 server answers a refusal with a state; an older one
	# answers in chat alone, so holding the buttons would strand them.
	if int(AppState.marketplace.get("version", 1)) >= 2:
		_market_request_msec = Time.get_ticks_msec()
		get_tree().create_timer(MARKET_REQUEST_MSEC / 1000.0).timeout.connect(
			_sync_market_footer.bind(""))
	_sync_market_footer()

func _market_filter_values() -> Dictionary:
	return {"category": market_category.get_item_metadata(market_category.selected),
		"item_type": market_type.get_item_metadata(market_type.selected),
		"sort": MARKET_SORTS[market_sort.selected], "seller": market_seller.text.strip_edges(),
		"min_price": market_min_price.text.strip_edges().replace(",", ""),
		"max_price": market_max_price.text.strip_edges().replace(",", "")}

func _market_has_filters() -> bool:
	var filters: Dictionary = AppState.marketplace.get("filters", {}) as Dictionary
	for key: String in ["category", "item_type", "seller", "min_price", "max_price"]:
		if str(filters.get(key, "")) != "":
			return true
	return not str(AppState.marketplace.get("query", "")).is_empty()

func _market_fill_choice(picker: OptionButton, values: Array, all_text: String, selected: String) -> void:
	picker.clear()
	picker.add_item(all_text)
	picker.set_item_metadata(0, "")
	picker.select(0)
	for value: Variant in values:
		picker.add_item(str(value))
		var index: int = picker.item_count - 1
		picker.set_item_metadata(index, str(value))
		if str(value) == selected:
			picker.select(index)

func _sync_market_filters() -> void:
	var state: Dictionary = AppState.marketplace
	var filters: Dictionary = state.get("filters", {}) as Dictionary
	_market_fill_choice(market_category, state.get("categories", []) as Array,
		"All categories", str(filters.get("category", "")))
	_market_fill_choice(market_type, state.get("types", []) as Array,
		"All item types", str(filters.get("item_type", "")))
	var order_index: int = MARKET_SORTS.find(str(filters.get("sort", "name" if _market_tab == "browse" else "newest")))
	market_sort.select(maxi(0, order_index))
	market_sort.set_item_disabled(MARKET_SORTS.find("expiry"), _market_tab == "history")
	for pair: Array in [[market_seller, "seller"], [market_min_price, "min_price"], [market_max_price, "max_price"]]:
		var field: LineEdit = pair[0] as LineEdit
		if not field.has_focus():
			field.text = str(filters.get(str(pair[1]), ""))
	market_seller.placeholder_text = "Buyer name" if _market_tab == "history" else "Seller name"

func _market_view_command(view: String, offset: int, query: String, filters: Dictionary = {}) -> String:
	if int(AppState.marketplace.get("version", 1)) >= 3:
		return "#auction ui3 " + JSON.stringify({"view": view, "offset": maxi(0, offset),
			"query": query.strip_edges(), "filters": _market_filter_values() if filters.is_empty() else filters})
	var command: String = "#auction ui %s %d" % [view, maxi(0, offset)]
	var words: String = " ".join(query.strip_edges().split(" ", false))
	return command if words.is_empty() else command + " " + words

func _market_buy_command() -> String:
	var entry: Dictionary = _market_entry()
	if _market_tab != "browse" or entry.is_empty() or bool(entry.get("own", false)):
		return ""
	var quantity: int = _market_quantity(int(entry.get("quantity", 0)))
	if quantity < 0:
		return ""
	return "#auction buy %d %d" % [int(entry.listing_id), quantity]

func _market_listing_command(action: String) -> String:
	var entry: Dictionary = _market_entry()
	if _market_tab != "mine" or entry.is_empty():
		return ""
	return "#auction %s %d" % [action, int(entry.listing_id)]

func _market_sell_command() -> String:
	var entry: Dictionary = _market_entry()
	if _market_tab != "sell" or entry.is_empty():
		return ""
	var quantity: int = _market_quantity(int(entry.quantity))
	var price: int = _market_price()
	if quantity < 0 or price < 0:
		return ""
	return "#auction sell %d %d %d" % [int(entry.slot), quantity, price]

func _on_market_tab(tab: String) -> void:
	if tab == "sell" and not bool(AppState.marketplace.get("can_trade", false)):
		_market_status("Visit an Exchange NPC within four tiles to list new items.", "market_refused")
		return
	market_search.text = ""
	if tab == "sell":
		_market_tab = "sell"
		market_list.deselect_all()
		_market_status("", "ui_disabled")
		_render_market()
		return
	for tab_name: String in market_tabs:
		(market_tabs[tab_name] as Button).set_pressed_no_signal(tab_name == tab)
	var defaults: Dictionary = {"sort": "name" if tab == "browse" else "newest"}
	_market_send(_market_view_command(tab, 0, "", defaults), "Opening " + (
		"your sales history…" if tab == "history" else "your listings…" if tab == "mine" else "the Exchange…"))

func _on_market_search(_text: String = "") -> void:
	if int(AppState.marketplace.get("version", 1)) >= 3:
		var filters: Dictionary = _market_filter_values()
		for key: String in ["min_price", "max_price"]:
			var value: String = str(filters[key])
			if not value.is_empty() and (not value.is_valid_int() or int(value) < 0 or int(value) > MARKET_PRICE_LIMIT):
				_market_status("Enter whole, non-negative prices up to 2,000,000,000 gc.", "market_refused")
				return
		if str(filters.min_price) != "" and str(filters.max_price) != "" and int(filters.min_price) > int(filters.max_price):
			_market_status("Minimum price cannot exceed maximum price.", "market_refused")
			return
	var view: String = _market_tab if _market_tab in ["mine", "history"] else "browse"
	_market_send(_market_view_command(view, 0, market_search.text), "Searching…")

func _on_market_filter_changed(_index: int) -> void:
	_on_market_search()

func _on_market_clear_search() -> void:
	market_search.text = ""
	market_category.select(0)
	market_type.select(0)
	market_sort.select(0 if _market_tab == "browse" else MARKET_SORTS.find("newest"))
	market_seller.text = ""
	market_min_price.text = ""
	market_max_price.text = ""
	_on_market_search()

func _on_market_page(direction: int) -> void:
	var state: Dictionary = AppState.marketplace
	var page_size: int = maxi(1, int(state.get("page_size", 20)))
	var view: String = str(state.get("market_view", "mine" if int(state.get("view", 0)) == 1 else "browse"))
	_market_send(_market_view_command(view,
		int(state.get("offset", 0)) + direction * page_size, str(state.get("query", "")),
		state.get("filters", {}) as Dictionary),
		"Turning the page…")

func _market_party_run(entry: Dictionary) -> String:
	return str((AppState.marketplace.get("party_runs", {}) as Dictionary).get(str(int(entry.get("listing_id", 0))), ""))

func _on_market_reprice() -> void:
	var entry := _market_entry()
	if entry.is_empty() or _market_tab != "mine": return
	_market_priced_listing = entry.duplicate(true)
	var party := bool(entry.get("party_owned", false))
	if party and _market_party_run(entry).is_empty(): return
	market_price_dialog.title = ("Propose price · " if party else "Edit price · ") + str(entry.item_name)
	market_price_dialog.ok_button_text = "Propose price · Vote Yes" if party else "Save price"
	_market_price_hint.text = "Current price: %d GC per item. %d items remain.\n" % [int(entry.unit_price), int(entry.quantity)] + ("The original party votes on this price. Any No blocks it; abstentions are neutral and unanswered votes are ignored after 14 days. The current price stays active until approval." if party else "The new price applies to unsold items. Earlier sales and proceeds stay unchanged.")
	market_new_price.value = int(entry.unit_price)
	market_price_dialog.popup_centered(Vector2i(430, 290))

func _on_market_votes() -> void:
	var run_id := _market_party_run(_market_entry())
	if not run_id.is_empty():
		_market_transmit("#gauntletloot " + JSON.stringify({"action": "open", "run_id": run_id}))

func _on_market_buy() -> void:
	if not bool(AppState.marketplace.get("can_trade", false)): return
	_market_send(_market_buy_command(), "Buying…")

func _on_market_renew() -> void:
	_market_send(_market_listing_command("renew"), "Renewing…")

func _on_market_cancel() -> void:
	if not bool(AppState.marketplace.get("can_trade", false)): return
	_market_send(_market_listing_command("cancel"), "Canceling…")

func _on_market_sell() -> void:
	if not bool(AppState.marketplace.get("can_trade", false)): return
	_market_send(_market_sell_command(), "Listing…")

func _on_market_collect() -> void:
	if not bool(AppState.marketplace.get("can_trade", false)): return
	_market_send("#auction collect", "Collecting…")

## How long a listing has left, in the largest unit that is not zero.
func _market_time_left(seconds: int) -> String:
	if seconds == 0xFFFFFFFF:
		return "Party vote required"
	if seconds >= 2 * 86400:
		return "%d days left" % (seconds / 86400)
	if seconds >= 86400:
		return "1 day left"
	if seconds >= 2 * 3600:
		return "%d hours left" % (seconds / 3600)
	if seconds >= 3600:
		return "1 hour left"
	if seconds >= 120:
		return "%d minutes left" % (seconds / 60)
	return "under 2 minutes left"

func _market_number(value: int) -> String:
	var digits: String = str(absi(value))
	var grouped := ""
	while digits.length() > 3:
		grouped = "," + digits.right(3) + grouped
		digits = digits.left(digits.length() - 3)
	return ("-" if value < 0 else "") + digits + grouped

# --- party -------------------------------------------------------------------

## The window exists to answer one question the world view cannot: how is
## somebody doing who is not on your screen. So every row carries health and
## ether as bars or numbers and states where that person is standing, and a member the
## server reports offline keeps their row and says so.
func _sync_party(open_requested: bool = false) -> void:
	var state: Dictionary = AppState.party
	var members: Array = state.get("members", []) as Array
	var companions := _quest_party_members()
	_party_rescue_signature = JSON.stringify(companions)
	var invited_by: String = str(state.get("invited_by", ""))
	var in_party: bool = bool(state.get("in_party", false))
	var can_manage := not in_party
	for raw: Variant in members:
		if bool(raw.get("is_self", false)) and bool(raw.get("leader", false)):
			can_manage = true
	party_add_bot.visible = can_manage
	party_add_bot.disabled = members.size() >= 8
	# Health and location packets refresh the roster without reopening a
	# window the player dismissed. Joining or a new invitation can open it.
	var open_for_change: bool = ((in_party and not _party_was_joined)
		or (not invited_by.is_empty() and invited_by != _party_last_inviter)
		or (not companions.is_empty() and not _party_rescue_present))
	_party_was_joined = in_party
	_party_last_inviter = invited_by
	_party_rescue_present = not companions.is_empty()

	party_invite_label.text = "%s invited you. Accept?" % invited_by
	party_invite_row.visible = not invited_by.is_empty()
	for child: Node in party_rows.get_children():
		party_rows.remove_child(child)
		child.queue_free()

	if not in_party and invited_by.is_empty() and companions.is_empty():
		party_header.tooltip_text = "No party"
		_layout_party()
		party_panel.hide()
		return

	var online_count := 0
	for raw: Variant in members:
		var member: Dictionary = raw as Dictionary
		if bool(member.get("online", false)):
			online_count += 1
		party_rows.add_child(_party_row(member))
	for companion: Dictionary in companions:
		party_rows.add_child(_party_row(companion))
	party_header.tooltip_text = ("Party - %d of %d online" % [online_count, members.size()]
		if not members.is_empty() else "No party")
	if not companions.is_empty():
		party_header.tooltip_text = (party_header.tooltip_text + " · quest crew" if not members.is_empty() else "Quest crew")
	party_leave_button.disabled = members.is_empty()
	_layout_party()
	if open_requested or open_for_change:
		party_panel.show()
		party_panel.move_to_front()

## This run-owned NPC is displayed beside the roster without becoming a ninth
## party member, invitation recipient or gauntlet bot command target.
func _rescue_party_member() -> Dictionary:
	var snapshot: Dictionary = AppState.campaign
	if not AppState.authenticated or str(snapshot.get("kind", "")) != "rescue" or not bool(snapshot.get("active", false)) \
			or EloriaProtocol.map_id_from_reference(str(snapshot.get("map", ""))) != EloriaProtocol.map_id_from_reference(AppState.current_map) \
			or not EloriaProtocol.campaign_rescue_valid(snapshot.get("rescue", {})) \
			or (snapshot.get("rescue", {}) as Dictionary).is_empty():
		return {}
	var actor_id := int((snapshot.get("actors", {}) as Dictionary).get("mother", 0))
	var actor: Dictionary = AppState.actors.get(actor_id, {})
	if actor_id <= 0 or int(actor.get("kind", 0)) != 2:
		return {}
	var mother: Dictionary = (snapshot.rescue as Dictionary).get("mother", {})
	var name := str(actor.get("name", "Injured woman"))
	return {"name":name, "actor_id":actor_id, "narrative_companion":true, "online":true, "health":mother.health,
		"max_health":mother.max_health, "ether":mother.mana, "max_ether":mother.max_mana,
		"map_id":EloriaProtocol.map_id_from_reference(AppState.current_map).replace("_", " ").capitalize(),
		"x":int(actor.get("x", 0)), "y":int(actor.get("y", 0)), "level":10,
		"revives_spent":int(mother.get("revives_spent", 0))}

func _quest_party_members() -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	var mother:=_rescue_party_member()
	if not mother.is_empty():result.append(mother)
	var snapshot: Dictionary=AppState.campaign
	if not AppState.authenticated or str(snapshot.get("kind","")) not in ["shelves","contracts"] or not bool(snapshot.get("active",false)) \
			or EloriaProtocol.map_id_from_reference(str(snapshot.get("map","")))!=EloriaProtocol.map_id_from_reference(AppState.current_map):return result
	var growers: Dictionary=(snapshot.get("shelves",{}) as Dictionary).get("growers",(snapshot.get("shelves",{}) as Dictionary).get("fire",(snapshot.get("shelves",{}) as Dictionary).get("water",{})))
	if str(snapshot.get("kind","")) == "contracts": growers = (snapshot.get("contracts",{}) as Dictionary).get("encounter",{})
	for worker: Dictionary in growers.get("workers",[]):
		var actor: Dictionary=AppState.actors.get(int(worker.actor_id),{})
		if int(actor.get("kind",0))!=2:continue
		result.append({"name":worker.name,"actor_id":int(worker.actor_id),"narrative_companion":true,"gathering_worker":true,"online":true,
			"health":0 if bool(worker.downed) else int(worker.health),"max_health":int(worker.max_health),
			"ether":0,"max_ether":0,"map_id":AppState.current_map,"x":int(actor.get("x",0)),"y":int(actor.get("y",0)),"level":int(growers.get("harvesting_level",10))})
	return result

## Only redraw the two affected rows. This also follows an aim started with
## the cursor already over a name, or a roster refresh under a still cursor.
func _sync_party_spell_hover() -> void:
	var hovered := get_viewport().gui_get_hovered_control() if AppState.pending_spell_target == "actor" else null
	if hovered != null and not hovered.has_meta("party_spell_name"):
		hovered = null
	if _party_spell_hover == hovered:
		return
	if is_instance_valid(_party_spell_hover):
		_party_spell_hover.tooltip_text = _party_spell_tooltip
		_party_spell_hover.queue_redraw()
	_party_spell_hover = hovered
	if hovered != null:
		# The targeting hint replaces the ordinary details tooltip while aiming.
		_party_spell_tooltip = hovered.tooltip_text
		hovered.tooltip_text = ""
		hovered.queue_redraw()

## A portrait, name and both meters share one target. Leave the scroll area,
## window drag handle and bot management buttons to their own controls.
func bind_party_spell_target(surface: Control, member: Dictionary) -> void:
	surface.mouse_filter = Control.MOUSE_FILTER_PASS
	surface.set_meta("party_spell_name", "yourself" if member.get("is_self", false) else str(member.get("name", "")))
	surface.draw.connect(func() -> void:
		if surface == _party_spell_hover:
			var bounds := Rect2(Vector2.ZERO, surface.size)
			surface.draw_rect(bounds, Color("37260745"))
			surface.draw_rect(bounds.grow(-1), Color("ffdc88"), false, 1.5))
	surface.gui_input.connect(func(event: InputEvent) -> void:
		if AppState.pending_spell_target != "actor" or not event is InputEventMouseButton:
			return
		if not event.pressed or event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
		surface.accept_event()
		party_spell_input.emit(member, event.button_index))

func _party_row(member: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.name = "Member" + str(member.get("name", ""))
	row.custom_minimum_size.y = 36
	row.add_theme_constant_override("separation", 7)
	row.set_meta("leader", bool(member.get("leader", false)))
	bind_party_spell_target(row, member)
	var online: bool = bool(member.get("online", false))
	# A row that has stopped updating should look like it has stopped, rather
	# than showing the last health the player had before they vanished.
	var tint: Color = Color(1, 1, 1, 1) if online else Color(1, 1, 1, 0.45)

	row.modulate = tint
	row.tooltip_text = "%s%s\nHealth: %d/%d · Ether: %d/%d\n%s (%d, %d)" % [
		str(member.get("name", "")), (" (leader)" if bool(member.get("leader", false)) else "") + (" (offline)" if not online else ""),
		int(member.get("health", 0)), int(member.get("max_health", 0)),
		int(member.get("ether", 0)), int(member.get("max_ether", 0)),
		str(member.get("map_id", "")), int(member.get("x", 0)), int(member.get("y", 0))]
	if bool(member.get("narrative_companion", false)):
		row.tooltip_text = row.tooltip_text.replace("Ether:", "Mana:") \
			+ "\nLevel 10 quest companion · finite mana\nRevival casts used: %d\nSeparate from the eight player slots." % int(member.get("revives_spent", 0))
	if bool(member.get("gathering_worker",false)):
		row.tooltip_text="%s · Harvesting level %d\nHealth %d/%d\nProtect this worker. Use Heal Target if she falls.\nCrew cargo is shown in the quest window." % [str(member.name),int(member.get("level",10)),int(member.health),int(member.max_health)]
	var portrait: Control = PARTY_MEDALLION.new()
	portrait.name = "Portrait"
	portrait.configure(member)
	row.add_child(portrait)
	var vitals := VBoxContainer.new()
	vitals.name = "Vitals"
	vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vitals.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vitals.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vitals.add_theme_constant_override("separation", 2)
	row.add_child(vitals)
	var header := HBoxContainer.new()
	header.name = "Identity"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vitals.add_child(header)
	var title := Label.new()
	title.name = "Name"
	title.text = str(member.get("name", "")) + (" · you" if bool(member.get("is_self", false)) else "")
	if bool(member.get("narrative_companion", false)):
		title.text += " · companion"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_font_size_override("font_size", 12)
	TextColors.bind(title, "party_text")
	_party_text_contrast(title)
	header.add_child(title)
	var where := Label.new()
	where.name = "Standing"
	where.text = "" if online else "offline"
	if bool(member.get("narrative_companion", false)):
		where.text = "Lv 10"
	if bool(member.get("is_bot", false)) and str(member.get("map_id", "")).is_empty():
		where.text = "standby"
	where.add_theme_font_size_override("font_size", 10)
	TextColors.bind(where, "party_muted")
	_party_text_contrast(where)
	header.add_child(where)

	var low_health := float(member.get("health", 0)) / maxf(1, float(member.get("max_health", 1))) < 0.25
	var health_colour := PARTY_LOW_HEALTH if low_health else PARTY_HEALTH
	var health := _bar("Health", health_colour)
	health.mouse_filter = Control.MOUSE_FILTER_IGNORE
	health.custom_minimum_size = Vector2(0.0, 6.0)
	health.max_value = maxf(1.0, float(member.get("max_health", 1)))
	health.value = float(member.get("health", 0)) if online else 0.0
	vitals.add_child(health)
	health.visible = not _party_numbers
	vitals.add_child(_party_number("HealthNumber", int(member.get("health", 0)), int(member.get("max_health", 0)), health_colour, online))

	var ether := _bar("Ether", PARTY_ETHER)
	ether.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ether.custom_minimum_size = Vector2(0.0, 3.0)
	ether.max_value = maxf(1.0, float(member.get("max_ether", 1)))
	ether.value = float(member.get("ether", 0)) if online else 0.0
	vitals.add_child(ether)
	ether.visible = not _party_numbers
	vitals.add_child(_party_number("EtherNumber", int(member.get("ether", 0)), int(member.get("max_ether", 0)), PARTY_ETHER, online))
	if bool(member.get("is_bot", false)) and party_add_bot.visible:
		var remove := Button.new()
		remove.name = "RemoveBot"
		remove.text = "×"
		remove.tooltip_text = "Remove " + str(member.name)
		_style_party_button(remove)
		remove.pressed.connect(func() -> void: _send_party_command("#party bot remove " + str(member.name)))
		row.add_child(remove)
	return row

func _party_number(node_name: String, current: int, maximum: int, _colour: Color, online: bool) -> Label:
	var number := Label.new()
	number.name = node_name
	number.text = "%d/%d" % [current, maximum] if online else "—/—"
	number.add_theme_font_size_override("font_size", 11)
	TextColors.bind(number, "party_ether" if node_name == "EtherNumber" else "party_health_low" if float(current) / maxf(1, maximum) < 0.25 else "party_health")
	_party_text_contrast(number)
	number.visible = _party_numbers
	return number

func _layout_party() -> void:
	var count := (AppState.party.get("members", []) as Array).size()
	var displayed_count := party_rows.get_child_count()
	var bounds := get_viewport_rect().size
	var dragger := party_panel.get_node("WindowDrag") as WindowDrag
	var bottom := bounds.y - dragger.reserved_bottom
	if is_instance_valid(dragger.bottom_hud):
		bottom = minf(bottom, dragger.bottom_hud.global_position.y)
	var scale := party_panel.get_global_transform().get_scale().abs().max(Vector2.ONE * 0.01)
	var maximum := (Vector2(bounds.x - dragger.reserved_right - dragger.edge_margin,
		bottom - dragger.edge_margin * 2) / scale).max(PARTY_MINIMUM)
	_party_expanded_size.x = clampf(_party_expanded_size.x, PARTY_MINIMUM.x, maximum.x)
	var compact := _party_expanded_size.x < PARTY_NAMES_WIDTH
	party_header.text = "Party" if compact and count > 0 else party_header.tooltip_text
	var row_height := 36.0
	for row: Node in party_rows.get_children():
		(row.get_node("Vitals/Identity") as Control).visible = not compact
		if (row as Control).visible:
			row_height = maxf(row_height, (row as Control).get_combined_minimum_size().y)
	party_scroll.visible = not _party_collapsed and displayed_count > 0
	party_scroll.custom_minimum_size.y = row_height
	var body := _window_body(party_panel)
	(body.get_node("PartyActions") as Control).visible = _party_controls_visible and not _party_collapsed
	party_leave_button.visible = count > 0
	party_leave_button.text = "Leave" if compact else "Leave party"
	party_add_bot.text = "+" if compact else "Add bot"
	(body.get_node("PartyActions/PartyHint") as Control).visible = not compact
	party_status.visible = not _party_collapsed and not party_status.text.is_empty()
	party_collapse.text = "▸" if _party_collapsed else "▾"
	party_collapse.tooltip_text = "Expand party" if _party_collapsed else "Collapse party"
	party_panel.custom_minimum_size = Vector2(PARTY_MINIMUM.x, 0)
	var minimum := party_panel.get_combined_minimum_size()
	if _party_collapsed:
		_party_expanded_size.y = maxf(_party_expanded_size.y, PARTY_MINIMUM.y)
		party_panel.size = Vector2(_party_expanded_size.x, minimum.y)
	else:
		if not _party_custom_size:
			_party_expanded_size.y = minimum.y + (maxf(0, minf(288, party_rows.get_combined_minimum_size().y) - row_height) if displayed_count > 0 else 0)
		party_panel.size = _party_expanded_size.clamp(minimum.max(PARTY_MINIMUM), maximum)
		_party_expanded_size = party_panel.size
	dragger.clamp_into_view()

func resize_party_window(requested: Vector2) -> void:
	_party_custom_size = true
	_party_expanded_size = requested.max(PARTY_MINIMUM)
	_layout_party()

func _on_party_resize_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var click := event as InputEventMouseButton
		_party_resizing = click.pressed
		if click.pressed:
			_party_resize_mouse = click.global_position
			_party_resize_size = party_panel.size
		else:
			_save_party_layout()
		party_resize_grip.accept_event()
	elif event is InputEventMouseMotion and _party_resizing:
		resize_party_window(_party_resize_size + (event as InputEventMouseMotion).global_position - _party_resize_mouse)
		party_resize_grip.accept_event()

func _on_party_option(id: int) -> void:
	if id == 0:
		var was_visible := party_panel.visible
		_party_numbers = not _party_numbers
		party_options.get_popup().set_item_checked(0, _party_numbers)
		_sync_party()
		party_panel.visible = was_visible
		_layout_party()
	elif id == 1:
		_party_custom_size = false
		_party_expanded_size = Vector2(PARTY_WIDTH, 0)
		_layout_party()
	_save_party_layout()

func _queue_party_layout() -> void:
	if _party_layout_queued: return
	_party_layout_queued = true
	get_tree().process_frame.connect(_flush_party_layout, CONNECT_ONE_SHOT)

func _flush_party_layout() -> void:
	_party_layout_queued = false
	_layout_party()

func _toggle_party_collapsed() -> void:
	_party_collapsed = not _party_collapsed
	_layout_party()
	_save_party_layout()

func _save_party_layout() -> void:
	WindowPreferences.store_layout("party_hud", Rect2(party_panel.position, _party_expanded_size), _party_collapsed, preferences_path,
		{"numbers": _party_numbers, "custom_size": _party_custom_size})
	party_layout_saved.emit()

func _sync_achievements() -> void:
	# The live catalogue can change after each kill or harvest. A closed
	# ledger needs neither its textures nor a rebuild of the current page.
	if achievements_panel.visible:
		achievements_panel.sync(AppState.achievements_catalog)

func _on_achievement_title_chosen(wanted: String) -> void:
	var error: Error = Network.send_chat("#title " + wanted)
	if error != OK:
		_sync_achievements()
		achievements_panel.title_failed(error_string(error))

func _on_party_accept() -> void:
	_send_party_command("#party accept")

func _on_party_decline() -> void:
	_send_party_command("#party decline")

func _on_party_leave() -> void:
	_send_party_command("#party leave")

func _send_party_command(command: String) -> void:
	var error: Error = Network.send_chat(command)
	party_status.text = ("Sent to the server; the window updates when it answers."
		if error == OK else "Party request failed: " + error_string(error))
	_layout_party()

func toggle_party() -> void:
	if party_panel.visible:
		party_panel.hide()
		return
	_sync_party(true)
	# Nothing to show is worth saying, rather than a button that does nothing.
	if not party_panel.visible:
		party_status.text = ""
		party_header.text = "No party"
		for child: Node in party_rows.get_children():
			child.queue_free()
		party_panel.show()
		party_panel.move_to_front()

# --- construction ------------------------------------------------------------

## Worn goods look worn here too: a merchant's stock and the exchange both name
## what they are selling, so the name is enough to decide without the server
## restating it per row.
func _named_icon(image_id: int, name: String) -> Texture2D:
	if item_atlas == null:
		return null
	if AppState.is_degraded_item(name):
		var worn: Texture2D = item_atlas.worn_icon_for(image_id)
		if worn != null:
			return worn
	return item_atlas.icon_for(image_id)

func _selected_index(list: ItemList) -> int:
	var selected: PackedInt32Array = list.get_selected_items()
	return int(selected[0]) if not selected.is_empty() else 0

func _build() -> void:
	navigation_label = Label.new()
	navigation_label.name = "NavigationHud"
	navigation_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	navigation_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	navigation_label.position = Vector2(-180.0, 34.0)
	navigation_label.custom_minimum_size = Vector2(360.0, 24.0)
	navigation_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	navigation_label.hide()
	add_child(navigation_label)

	combat_panel = _panel("CombatHud",
		Vector2(-COMBAT_PANEL_SIZE.x * 0.5, 64.0), COMBAT_PANEL_SIZE,
		Control.PRESET_CENTER_TOP)
	combat_panel.gui_input.connect(_on_combat_gui_input)
	var combat_box := VBoxContainer.new()
	combat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combat_box.add_theme_constant_override("separation", 1)
	combat_panel.add_child(combat_box)
	combat_target = Label.new()
	combat_target.name = "CombatTarget"
	combat_target.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combat_target.add_theme_font_size_override("font_size", COMBAT_FONT_SIZE)
	combat_target.add_theme_color_override("font_outline_color", Color.BLACK)
	combat_target.add_theme_constant_override("outline_size", 3)
	combat_target.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	combat_target.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	combat_box.add_child(combat_target)
	combat_target_bar = _bar("CombatTargetBar", Color(0.82, 0.32, 0.28))
	combat_target_hp = _combat_health_row(combat_box, "Foe", combat_target_bar, Color("ffb99e"))
	combat_player_bar = _bar("CombatPlayerBar", Color(0.36, 0.72, 0.42))
	combat_player_hp = _combat_health_row(combat_box, "You", combat_player_bar, Color("aaeac1"))
	combat_event = Label.new()
	combat_event.name = "CombatEvent"
	combat_event.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combat_event.add_theme_font_size_override("font_size", COMBAT_FONT_SIZE)
	combat_event.add_theme_color_override("font_outline_color", Color.BLACK)
	combat_event.add_theme_constant_override("outline_size", 3)
	combat_event.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	combat_box.add_child(combat_event)
	combat_menu = PopupMenu.new()
	combat_menu.name = "CombatHudMenu"
	combat_menu.add_check_item(tr("ELORIA_COMBAT_HUD_PIN"), 0)
	combat_menu.add_item(tr("ELORIA_COMBAT_HUD_HIDE"), 1)
	combat_menu.id_pressed.connect(_on_combat_menu_pressed)
	combat_panel.add_child(combat_menu)

	events_panel = _panel("SpecialEvents", Vector2(12.0, 120.0),
		Vector2(300.0, 52.0), Control.PRESET_TOP_LEFT)
	events_panel.add_theme_stylebox_override("panel",
		_quest_box(Color("151715eb"), Color("a8874c"), 1, 4, 7))
	var notice := HBoxContainer.new()
	events_panel.add_child(notice)
	events_text = Label.new()
	events_text.name = "SpecialEventsText"
	# A sighting can arrive during login, while the hidden container has
	# never laid out its children. Measure wrapping at a real width.
	events_text.custom_minimum_size.x = 240
	events_text.size.x = 240
	events_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	events_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	events_text.add_theme_font_size_override("font_size", 14)
	events_text.add_theme_color_override("font_color", Color("f9dfaa"))
	notice.add_child(events_text)
	var dismiss := Button.new()
	dismiss.name = "Dismiss"
	dismiss.text = "×"
	dismiss.flat = true
	dismiss.custom_minimum_size = Vector2(24, 24)
	dismiss.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	dismiss.tooltip_text = "Hide this notice. Use #event_status for details."
	dismiss.pressed.connect(events_panel.hide)
	notice.add_child(dismiss)

	quest_panel = _window("QuestJournal", "QUEST JOURNAL")
	quest_panel.custom_minimum_size = QUEST_JOURNAL_SIZE
	quest_panel.size = QUEST_JOURNAL_SIZE
	quest_panel.position = Vector2(24.0,
		(720.0 - QUEST_JOURNAL_SIZE.y) * 0.5)
	quest_panel.set_meta(&"visual_style", "eloria_field_journal")
	var quest_backdrop := ColorRect.new()
	quest_backdrop.name = "JournalBackdrop"
	quest_backdrop.color = Color(0.035, 0.03, 0.027, 0.985)
	quest_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quest_panel.add_child(quest_backdrop)
	quest_panel.move_child(quest_backdrop, 0)
	var quest_header := _window_body(quest_panel).get_node("Header") as HBoxContainer
	var quest_close := quest_header.get_node("Close") as Button
	quest_count = Label.new()
	quest_count.name = "QuestCount"
	quest_count.text = "0 ACTIVE"
	quest_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	quest_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	quest_header.add_child(quest_count)
	quest_header.move_child(quest_count, quest_close.get_index())
	quest_record_strip = Label.new()
	quest_record_strip.name = "QuestRecordStrip"
	quest_record_strip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quest_record_strip.clip_text = true
	quest_record_strip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	quest_record_strip.mouse_filter = Control.MOUSE_FILTER_PASS
	quest_record_strip.hide()
	var record := HBoxContainer.new()
	record.name = "QuestRecord"
	_window_body(quest_panel).add_child(record)
	quest_record_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	record.add_child(quest_record_strip)
	rumour_button = Button.new()
	rumour_button.name = "Rumours"
	rumour_button.text = "Rumors"
	_style_quest_button(rumour_button, false)
	rumour_button.add_theme_font_size_override("font_size", 14)
	rumour_button.custom_minimum_size.y = 32
	rumour_button.pressed.connect(_toggle_rumours)
	record.add_child(rumour_button)
	var quest_views := HFlowContainer.new()
	quest_views.name = "QuestViews"
	quest_views.alignment = FlowContainer.ALIGNMENT_CENTER
	quest_views.add_theme_constant_override("h_separation", 8)
	_window_body(quest_panel).add_child(quest_views)
	quest_active_button = Button.new()
	quest_active_button.name = "QuestActive"
	quest_active_button.text = "Active"
	quest_active_button.toggle_mode = true
	quest_active_button.button_pressed = true
	quest_active_button.pressed.connect(_on_quest_view.bind(false))
	quest_views.add_child(quest_active_button)
	quest_done_button = Button.new()
	quest_done_button.name = "QuestDone"
	quest_done_button.text = "Completed (0)"
	quest_done_button.toggle_mode = true
	quest_done_button.pressed.connect(_on_quest_view.bind(true))
	quest_views.add_child(quest_done_button)
	var contracts_button := Button.new(); contracts_button.name = "OpenLandfallContracts"; contracts_button.text = "Contracts"
	contracts_button.tooltip_text = "Browse anywhere. Visit Batu Ensh to accept, report or redeem marks. Away from Landfall, you can also report at the muster or patch."
	contracts_button.pressed.connect(func() -> void:
		if Network.contract_request("board") == OK: quest_panel.hide()
		else: AppState.append_local_message("Could not open the contracts board. Reconnect and try again."))
	quest_views.add_child(contracts_button)
	var quest_columns := VBoxContainer.new()
	quest_columns.name = "QuestColumns"
	quest_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	quest_columns.add_theme_constant_override("separation", 10)
	_window_body(quest_panel).add_child(quest_columns)
	quest_list = ItemList.new()
	quest_list.name = "QuestList"
	quest_list.custom_minimum_size = Vector2(0.0, 170.0)
	quest_list.item_selected.connect(_on_quest_selected)
	quest_list.item_activated.connect(_on_quest_activated)
	quest_columns.add_child(quest_list)
	_isle_invitation = Rumours.Coast.new()
	_isle_invitation.name = "IsleInvitation"
	_isle_invitation.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_isle_invitation.clip_contents = true
	_isle_invitation.hide()
	quest_columns.add_child(_isle_invitation)
	var invitation := Label.new()
	_invitation_title = invitation
	invitation.text = "Stories from\nthe isles"
	invitation.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	invitation.add_theme_color_override("font_color", Color("ffda83"))
	invitation.add_theme_font_size_override("font_size", 21)
	_isle_invitation.add_child(invitation)
	invitation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	invitation.offset_left = 18
	var quest_side := VBoxContainer.new()
	quest_side.name = "QuestDetailSide"
	quest_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	quest_side.add_theme_constant_override("separation", 8)
	quest_columns.add_child(quest_side)
	var quest_record_heading := Label.new()
	quest_record_heading.name = "QuestRecordHeading"
	quest_record_heading.text = "ADVENTURER'S RECORD"
	quest_side.add_child(quest_record_heading)
	_quest_record_heading = quest_record_heading
	var quest_parchment := PanelContainer.new()
	quest_parchment.name = "QuestParchment"
	quest_parchment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quest_parchment.size_flags_vertical = Control.SIZE_EXPAND_FILL
	quest_side.add_child(quest_parchment)
	var quest_parchment_surface := PanelContainer.new()
	quest_parchment_surface.name = "ParchmentTexture"
	quest_parchment_surface.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quest_parchment_surface.size_flags_vertical = Control.SIZE_EXPAND_FILL
	quest_parchment.add_child(quest_parchment_surface)
	quest_detail = RichTextLabel.new()
	quest_detail.name = "QuestDetail"
	quest_detail.bbcode_enabled = true
	quest_detail.scroll_active = true
	quest_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quest_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	quest_parchment_surface.add_child(quest_detail)
	quest_track_button = Button.new()
	quest_track_button.name = "QuestTrack"
	quest_track_button.text = "Track"
	quest_track_button.pressed.connect(_on_quest_track_pressed)
	var quest_actions := HFlowContainer.new()
	quest_actions.name = "QuestActions"
	quest_actions.alignment = FlowContainer.ALIGNMENT_END
	quest_actions.add_theme_constant_override("h_separation", 8)
	quest_side.add_child(quest_actions)
	quest_actions.add_child(quest_track_button)
	_draw_rumour = Button.new()
	_draw_rumour.text = "Surprise me"
	_draw_rumour.tooltip_text = "Read a random rumor without taking a job."
	_draw_rumour.hide()
	_style_quest_button(_draw_rumour, false)
	_draw_rumour.pressed.connect(func() -> void:
		if _landing_contact >= 0 and not _first_job_offered():
			landing_requested.emit(_landing_contact)
		else:
			_toggle_rumours(true))
	quest_actions.add_child(_draw_rumour)
	_invitation_action = Button.new()
	_invitation_action.name = "InvitationAction"
	_invitation_action.hide()
	_style_quest_button(_invitation_action, true)
	_invitation_action.pressed.connect(func() -> void:
		if int(AppState.rumour_link.get("marked", 0)) or MapMarker3D.training_marked(AppState):
			rumours.map_requested.emit()
		else:
			journal_training_requested.emit(_offer_walk))
	quest_actions.add_child(_invitation_action)
	quest_notes_button = Button.new()
	quest_notes_button.name = "QuestFieldNotes"
	quest_notes_button.hide()
	quest_notes_button.pressed.connect(_toggle_notes)
	quest_actions.add_child(quest_notes_button)
	quest_song_button = Button.new()
	quest_song_button.name = "ForgeSong"
	quest_song_button.hide()
	_style_quest_button(quest_song_button, false)
	quest_song_button.pressed.connect(func() -> void:
		if _can_play_nails(_quest_page_title):
			forge_requested.emit({})
		elif not _recorded_song(_quest_page_title).is_empty():
			forge_requested.emit(_recorded_song(_quest_page_title)))
	quest_actions.add_child(quest_song_button)
	button_run_link = Button.new()
	button_run_link.name = "OpenButtonRun"
	button_run_link.text = "Button's Run (puzzle)"
	button_run_link.hide()
	button_run_link.pressed.connect(func() -> void:
		if Network.send_chat("#tutorial button") != OK:
			AppState.append_local_message("Could not open Button's Run. Reconnect and try again."))
	_style_quest_button(button_run_link, false)
	quest_views.add_child(button_run_link)
	quest_show_button = Button.new()
	quest_show_button.name = "QuestShow"
	quest_show_button.text = "Show quest"
	quest_show_button.tooltip_text = "Reopen this quest's gameplay window while keeping it tracked."
	quest_show_button.hide()
	quest_show_button.pressed.connect(_on_quest_show_pressed)
	quest_actions.add_child(quest_show_button)
	quest_replay_button = Button.new()
	quest_replay_button.name = "QuestReplayScene"
	quest_replay_button.text = "Replay current scene"
	quest_replay_button.tooltip_text = "Replay a scene you have already watched here. Quest progress and rewards stay saved."
	quest_replay_button.hide()
	quest_replay_button.pressed.connect(func() -> void:
		if quest_guide != null and not quest_replay_button.disabled:
			quest_guide.request_campaign_replay())
	quest_actions.add_child(quest_replay_button)
	_style_quest_journal(quest_views, quest_parchment,
		quest_parchment_surface, quest_record_heading)
	rumours = Rumours.new()
	_window_body(quest_panel).add_child(rumours)
	rumours.sender = Network.send_chat
	rumours.build(_style_quest_button)
	quest_panel.hidden.connect(_leave_rumours)
	quest_panel.visibility_changed.connect(_fit_quest_journal)
	quest_panel.hidden.connect(func() -> void:
		if not _reading_notes.is_empty():
			_toggle_notes())
	get_viewport().size_changed.connect(_fit_quest_journal)
	AppState.quest_started.connect(_on_quest_started)

	# This is a pinned HUD note, not another modal window. It sits immediately
	# left of the fixed 96-pixel resource rail and leaves the centre view clear.
	tracked_quest = CompactQuestTracker.new()
	tracked_quest.name = "TrackedQuest"
	tracked_quest.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tracked_quest.position = Vector2(-RESERVED_RIGHT_RAIL - QUEST_TRACKER_SIZE.x - 12.0, 18.0)
	tracked_quest.custom_minimum_size = Vector2(QUEST_TRACKER_SIZE.x, 0)
	add_child(tracked_quest)
	tracked_quest.call("configure")
	tracked_quest.z_index = 20
	_quest_clock_timer = Timer.new()
	_quest_clock_timer.name = "QuestClock"
	_quest_clock_timer.wait_time = 1.0
	_quest_clock_timer.timeout.connect(_tick_quest_clock)
	add_child(_quest_clock_timer)
	tracked_quest.set_meta(&"visual_style", "compact_quest_tracker")
	var gesture_button := tracked_quest.get("shortcut") as Button
	_style_quest_button(gesture_button, true)
	gesture_button.button_down.connect(func() -> void: _pressed_contact = _story_contact)
	gesture_button.pressed.connect(_on_quest_shortcut_pressed)
	tracked_quest.connect("map_requested", func() -> void:
		if not story_contact().is_empty():
			story_contact_requested.emit({"kind":"map"}))
	tracked_quest.connect("compact_toggled", _on_tracked_quest_compact)
	tracked_quest.connect("journal_requested", func() -> void: journal_requested.emit(_tracked_quest_title, ""))
	tracked_quest.connect("instructions_toggled", _on_tracked_quest_instructions)
	tracked_quest.connect("hide_requested", _on_quest_hide_pressed)
	tracked_quest.connect("untrack_requested", _on_quest_untrack_pressed)
	tracked_quest_text = RichTextLabel.new()
	tracked_quest_text.name = "TrackedQuestText"
	tracked_quest_text.bbcode_enabled = false
	tracked_quest_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tracked_quest_text.scroll_active = false
	tracked_quest_text.fit_content = true
	tracked_quest_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(tracked_quest.get("details") as VBoxContainer).add_child(tracked_quest_text)
	TextColors.bind(tracked_quest_text, "quest_active", "default_color")
	tracked_quest_text.add_theme_font_size_override("normal_font_size", 14)
	quest_hide_button = tracked_quest.get("hide_button")
	quest_hide_button.name = "HideQuest"
	quest_untrack_button = tracked_quest.get("untrack_button")
	quest_untrack_button.name = "UntrackQuest"
	tracked_quest.hide()

	mail_panel = _window("MailWindow", "Mail")
	var mail_columns := HSplitContainer.new()
	mail_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_window_body(mail_panel).add_child(mail_columns)
	mail_list = ItemList.new()
	mail_list.name = "MailList"
	mail_list.custom_minimum_size = Vector2(240.0, 0.0)
	mail_list.item_selected.connect(_on_mail_selected)
	mail_columns.add_child(mail_list)
	mail_body = RichTextLabel.new()
	mail_body.name = "MailBody"
	mail_body.bbcode_enabled = true
	mail_columns.add_child(mail_body)

	detail_panel = _window("ItemDetail", "Item")
	detail_text = RichTextLabel.new()
	detail_text.name = "ItemDetailText"
	detail_text.bbcode_enabled = true
	detail_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_window_body(detail_panel).add_child(detail_text)

	_build_merchant_window()

	_build_market_window()

	party_panel = _window("PartyWindow", "Party")
	party_panel.z_index = 20
	party_panel.add_theme_stylebox_override("panel", HUD_STYLE.box())
	# Leave the upper-left conversation feed clear on a fresh layout. Explicit
	# player positions still restore unchanged.
	var party_default := Vector2(maxf(12, get_viewport_rect().size.x - WindowDrag.RESERVED_RIGHT_RAIL - PARTY_WIDTH - 18), 56)
	var party_saved := WindowPreferences.stored_rect("party_hud", Rect2(party_default, Vector2(PARTY_WIDTH, 100)), preferences_path)
	party_panel.position = party_saved.position
	_party_collapsed = WindowPreferences.stored_collapsed("party_hud", false, preferences_path)
	var party_saved_options := WindowPreferences.stored_options("party_hud", {}, preferences_path)
	_party_numbers = bool(party_saved_options.get("numbers", false))
	_party_custom_size = bool(party_saved_options.get("custom_size", false))
	_party_expanded_size = party_saved.size if _party_custom_size else Vector2(PARTY_WIDTH, 0)
	var party_dragger := party_panel.get_node("WindowDrag") as WindowDrag
	party_dragger.bottom_hud = get_parent().get_node_or_null("Quickbar") as Control
	party_dragger.moved.connect(func(_to: Vector2) -> void: _save_party_layout())
	var party_body: VBoxContainer = _window_body(party_panel)
	party_body.add_theme_constant_override("separation", 5)
	party_header = party_panel.get_node("Body/Header/Title") as Label
	party_header.add_theme_font_size_override("font_size", 12)
	TextColors.bind(party_header, "party_text")
	party_header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var party_close := party_panel.get_node("Body/Header/Close") as Button
	party_close.text = "×"
	_style_party_button(party_close)
	party_collapse = Button.new()
	party_collapse.name = "Collapse"
	_style_party_button(party_collapse)
	party_collapse.pressed.connect(_toggle_party_collapsed)
	var party_title_row := party_panel.get_node("Body/Header") as HBoxContainer
	party_options = MenuButton.new()
	party_options.name = "Options"
	party_options.text = "…"
	party_options.tooltip_text = "Party display options"
	_style_party_button(party_options)
	party_options.get_popup().add_check_item("Show health/ether numbers", 0)
	party_options.get_popup().set_item_checked(0, _party_numbers)
	party_options.get_popup().add_item("Reset window size", 1)
	party_options.get_popup().id_pressed.connect(_on_party_option)
	party_title_row.add_child(party_options)
	party_title_row.move_child(party_options, 1)
	party_title_row.add_child(party_collapse)
	party_title_row.move_child(party_collapse, 2)
	party_invite_row = HBoxContainer.new()
	party_invite_row.name = "PartyInvite"
	party_invite_row.hide()
	party_body.add_child(party_invite_row)
	party_invite_label = Label.new()
	party_invite_label.name = "PartyInviteLabel"
	party_invite_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_invite_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	party_invite_label.add_theme_font_size_override("font_size", 11)
	party_invite_row.add_child(party_invite_label)
	var accept := Button.new()
	accept.name = "PartyAccept"
	accept.text = "Accept"
	accept.pressed.connect(_on_party_accept)
	_style_party_button(accept)
	party_invite_row.add_child(accept)
	var decline := Button.new()
	decline.name = "PartyDecline"
	decline.text = "Decline"
	decline.pressed.connect(_on_party_decline)
	_style_party_button(decline)
	party_invite_row.add_child(decline)
	party_scroll = ScrollContainer.new()
	party_scroll.name = "PartyScroll"
	party_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	party_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	party_body.add_child(party_scroll)
	party_rows = VBoxContainer.new()
	party_rows.name = "PartyMembers"
	party_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_rows.add_theme_constant_override("separation", 4)
	party_scroll.add_child(party_rows)
	var party_actions := HBoxContainer.new()
	party_actions.name = "PartyActions"
	party_body.add_child(party_actions)
	party_leave_button = Button.new()
	party_leave_button.name = "PartyLeave"
	party_leave_button.text = "Leave party"
	_style_party_button(party_leave_button)
	party_leave_button.pressed.connect(_on_party_leave)
	party_actions.add_child(party_leave_button)
	party_add_bot = preload("res://src/ui/bot_class_picker.gd").new()
	party_add_bot.name = "AddBot"
	_style_party_button(party_add_bot)
	party_add_bot.class_chosen.connect(func(class_id: int) -> void: _send_party_command("#party bot add %d" % class_id))
	party_actions.add_child(party_add_bot)
	# Inviting needs a name, and a name needs typing; the chat command already
	# reads well, so the window points at it rather than growing a text field
	# that would duplicate it.
	var party_hint := Label.new()
	party_hint.name = "PartyHint"
	party_hint.text = "?"
	party_hint.add_theme_font_size_override("font_size", 10)
	party_hint.tooltip_text = "#party invite <name> invites a teammate. #p <message> speaks to the party."
	party_actions.add_child(party_hint)
	var party_spacer := Control.new()
	party_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	party_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_actions.add_child(party_spacer)
	party_resize_grip = Label.new()
	party_resize_grip.name = "ResizeGrip"
	party_resize_grip.text = "◢"
	party_resize_grip.custom_minimum_size = Vector2(18, 18)
	party_resize_grip.mouse_filter = Control.MOUSE_FILTER_STOP
	party_resize_grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	party_resize_grip.tooltip_text = "Drag to resize party"
	party_resize_grip.gui_input.connect(_on_party_resize_input)
	party_actions.add_child(party_resize_grip)
	party_status = Label.new()
	party_status.name = "PartyStatus"
	party_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	party_status.add_theme_font_size_override("font_size", 11)
	party_body.add_child(party_status)
	party_body.move_child(party_actions, party_body.get_child_count() - 1)
	party_panel.minimum_size_changed.connect(_queue_party_layout)
	get_viewport().size_changed.connect(_queue_party_layout)
	if is_instance_valid(party_dragger.bottom_hud):
		party_dragger.bottom_hud.resized.connect(_queue_party_layout)
	_layout_party()
	party_panel.hide()

	achievements_panel = AchievementLedger.new()
	achievements_panel.title_requested.connect(_on_achievement_title_chosen)
	add_child(achievements_panel)

## Low-cost, retained quest chrome. The two source textures are preloaded once,
## and these StyleBoxes are built once with the windows; tracking a quest only
## changes label text and visibility, so a busy scene pays no repeating
## decoration cost.
func _quest_box(background: Color, border: Color, width: int,
		corner: int, margin: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(corner)
	box.set_content_margin_all(margin)
	return box

func _quest_texture_box(texture: Texture2D, margin: float,
		modulation := Color.WHITE) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture
	box.modulate_color = modulation
	box.set_content_margin_all(margin)
	return box

func _style_quest_button(button: Button, primary: bool) -> void:
	var normal_background := QUEST_BURGUNDY if primary else QUEST_STONE
	var hover_background := QUEST_BURGUNDY_HOVER if primary else QUEST_STONE_RAISED
	var normal := _quest_box(normal_background, QUEST_BRASS, 2, 9, 7.0)
	var hover := _quest_box(hover_background, QUEST_BRASS_BRIGHT, 3, 10, 7.0)
	var pressed := _quest_box(QUEST_BURGUNDY, QUEST_BRASS_BRIGHT, 3, 8, 7.0)
	var disabled := _quest_box(Color(0.09, 0.08, 0.07, 0.92),
		Color(0.3, 0.27, 0.22, 0.9), 1, 9, 7.0)
	for raised: StyleBoxFlat in [normal, hover, disabled]:
		raised.border_blend = true
		raised.shadow_color = Color(0.015, 0.01, 0.008, 0.88)
		raised.shadow_size = 3
		raised.shadow_offset = Vector2(0.0, 2.0)
	pressed.border_blend = true
	pressed.shadow_color = Color(0.015, 0.01, 0.008, 0.82)
	pressed.shadow_size = 1
	pressed.shadow_offset = Vector2(0.0, 1.0)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("disabled", disabled)
	TextColors.bind(button, "ui_button", "font_color")
	TextColors.bind(button, "ui_hover", "font_hover_color")
	TextColors.bind(button, "ui_pressed", "font_pressed_color")
	TextColors.bind(button, "ui_disabled", "font_disabled_color")
	button.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	button.add_theme_constant_override("outline_size", 2)
	button.custom_minimum_size.y = maxf(button.custom_minimum_size.y, 38.0)

func _style_quest_journal(quest_views: HFlowContainer,
		parchment: PanelContainer, parchment_surface: PanelContainer,
		record_heading: Label) -> void:
	# The transparent centre of the carved frame reveals JournalBackdrop while
	# its opaque perimeter supplies all of the tactile stone and aged brass.
	var frame := _quest_texture_box(QUEST_CARVED_FRAME_TEXTURE, 56.0)
	quest_panel.add_theme_stylebox_override("panel", frame)
	var body := _window_body(quest_panel)
	body.add_theme_constant_override("separation", 10)
	var header := body.get_node("Header") as HBoxContainer
	header.add_theme_constant_override("separation", 10)
	var title := header.get_node("Title") as Label
	TextColors.bind(title, "quest_heading", "font_color")
	title.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	title.add_theme_constant_override("outline_size", 3)
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	TextColors.bind(quest_count, "quest_heading", "font_color")
	quest_count.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	quest_count.add_theme_constant_override("outline_size", 2)
	quest_count.add_theme_font_size_override("font_size", 12)
	quest_count.custom_minimum_size.x = 92.0
	TextColors.bind(quest_record_strip, "quest_heading", "font_color")
	quest_record_strip.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	quest_record_strip.add_theme_constant_override("outline_size", 2)
	quest_record_strip.add_theme_font_size_override("font_size", 12)
	_style_quest_button(header.get_node("Close") as Button, true)
	for child: Node in quest_views.get_children():
		if child is Button:
			var tab := child as Button
			tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_style_quest_button(tab, false)
	var list_panel := _quest_box(Color(0.055, 0.05, 0.048, 0.98),
		QUEST_BRASS, 2, 3, 8.0)
	quest_list.add_theme_stylebox_override("panel", list_panel)
	var selected := _quest_box(QUEST_BURGUNDY, QUEST_BRASS_BRIGHT, 2, 2, 4.0)
	for state: String in ["cursor", "cursor_unfocused", "selected",
			"selected_focus", "hovered_selected"]:
		quest_list.add_theme_stylebox_override(state, selected)
	quest_list.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	TextColors.bind(quest_list, "quest_active", "font_color")
	TextColors.bind(quest_list, "ui_label", "font_selected_color")
	TextColors.bind(quest_list, "ui_hover", "font_hovered_selected_color")
	quest_list.add_theme_color_override("guide_color", Color(QUEST_BRASS, 0.22))
	quest_list.add_theme_font_size_override("font_size", 14)
	quest_list.add_theme_constant_override("line_separation", 8)
	TextColors.bind(record_heading, "quest_heading", "font_color")
	record_heading.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	record_heading.add_theme_constant_override("outline_size", 2)
	record_heading.add_theme_font_size_override("font_size", 12)
	var page := _quest_box(Color(0.14, 0.075, 0.025, 1.0),
		QUEST_PARCHMENT_DARK, 2, 5, 4.0)
	page.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	page.shadow_size = 5
	page.shadow_offset = Vector2(0.0, 3.0)
	parchment.add_theme_stylebox_override("panel", page)
	parchment_surface.add_theme_stylebox_override("panel",
		_quest_texture_box(QUEST_PARCHMENT_TEXTURE, 14.0,
			Color(0.12, 0.14, 0.15, 1.0)))
	TextColors.bind(quest_detail, "quest_active", "default_color")
	TextColors.bind(quest_detail, "ui_selected", "font_selected_color")
	quest_detail.add_theme_color_override("selection_color", Color(0.55, 0.35, 0.12, 0.28))
	quest_detail.add_theme_font_size_override("normal_font_size", 15)
	_style_quest_button(quest_track_button, true)
	_style_quest_button(quest_show_button, false)
	_style_quest_button(quest_notes_button, false)
	_style_quest_button(quest_replay_button, false)
	quest_track_button.custom_minimum_size.x = 154.0
	quest_track_button.size_flags_horizontal = Control.SIZE_SHRINK_END

func _style_quest_tracker(parchment: PanelContainer,
		parchment_surface: PanelContainer) -> void:
	# The pinned tracker is the torn page from the larger journal, not another
	# heavy window. The parchment itself supplies the edge and small shadow.
	tracked_quest.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var page := _quest_box(Color(0.14, 0.075, 0.025, 0.98),
		QUEST_PARCHMENT_DARK, 2, 5, 3.0)
	page.shadow_color = Color(0.0, 0.0, 0.0, 0.62)
	page.shadow_size = 6
	page.shadow_offset = Vector2(0.0, 3.0)
	parchment.add_theme_stylebox_override("panel", page)
	parchment_surface.add_theme_stylebox_override("panel",
		_quest_texture_box(QUEST_PARCHMENT_TEXTURE, 9.0,
			Color(0.12, 0.14, 0.15, 0.985)))
	TextColors.bind(tracked_quest_text, "quest_active", "default_color")
	tracked_quest_text.add_theme_font_size_override("normal_font_size", 13)

## Tabbed compact shop with a single visible grid and focused transaction.
func _build_merchant_window() -> void:
	merchant_panel = _window("MerchantWindow", "Merchant")
	merchant_panel.custom_minimum_size = Vector2(440, 0)
	merchant_panel.size = merchant_panel.custom_minimum_size
	merchant_panel.position = Vector2(730, 48)
	merchant_panel.add_theme_stylebox_override("panel", _quest_box(Color("15120f"), Color("9a7843"), 1, 3, 8.0))
	var body := _window_body(merchant_panel)
	body.add_theme_constant_override("separation", 4)
	var header := body.get_node("Header") as HBoxContainer
	(header.get_node("Title") as Label).hide()
	merchant_header = Label.new()
	merchant_header.name = "MerchantHeader"
	merchant_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	merchant_header.add_theme_font_size_override("font_size", 16)
	merchant_header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	(header.get_node("Close") as Button).text = "×"
	header.add_child(merchant_header)
	header.move_child(merchant_header, 0)
	var tabs := HBoxContainer.new()
	body.add_child(tabs)
	var browse := HBoxContainer.new()
	body.add_child(browse)
	merchant_search = LineEdit.new()
	merchant_search.placeholder_text = "Search goods…"
	merchant_search.clear_button_enabled = true
	merchant_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	merchant_search.text_changed.connect(_merchant_browse_changed)
	browse.add_child(merchant_search)
	merchant_sort = OptionButton.new()
	for label: String in ["Name A–Z", "Name Z–A", "Price: low first", "Price: high first", "Item type"]:
		merchant_sort.add_item(label)
	merchant_sort.tooltip_text = "Sort goods"
	merchant_sort.item_selected.connect(_merchant_browse_changed)
	browse.add_child(merchant_sort)
	var filter_scroll := ScrollContainer.new()
	filter_scroll.custom_minimum_size.y = 36
	filter_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(filter_scroll)
	merchant_filters = HBoxContainer.new()
	filter_scroll.add_child(merchant_filters)
	for selling: bool in [false, true]:
		var mode := Button.new()
		mode.name = "MerchantSellMode" if selling else "MerchantBuyMode"
		mode.text = "Sell" if selling else "Buy"
		mode.toggle_mode = true
		mode.alignment = HORIZONTAL_ALIGNMENT_LEFT
		mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		HUD_STYLE.button(mode)
		mode.pressed.connect(_on_merchant_mode.bind("sell" if selling else "buy"))
		tabs.add_child(mode)
		var list := ItemList.new()
		list.name = "MerchantBackpack" if selling else "MerchantList"
		list.size_flags_vertical = Control.SIZE_FILL
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.custom_minimum_size.y = 64
		list.max_columns = 6
		list.fixed_column_width = 64
		list.same_column_width = true
		list.icon_mode = ItemList.ICON_MODE_TOP
		list.max_text_lines = 2
		list.fixed_icon_size = Vector2i(36, 36)
		list.icon_scale = 1.0
		list.add_theme_constant_override("icon_margin", 2)
		list.add_theme_font_size_override("font_size", 12)
		TextColors.bind(list, "ui_label", "font_color")
		TextColors.bind(list, "ui_label", "font_selected_color")
		list.add_theme_constant_override("v_separation", 3)
		list.add_theme_constant_override("h_separation", 2)
		list.add_theme_stylebox_override("panel", _quest_box(Color("151310"), Color("76603b"), 0, 0, 4.0))
		list.add_theme_stylebox_override("selected", _quest_box(Color("40331e"), Color("c59a53"), 1, 2, 3.0))
		list.add_theme_stylebox_override("selected_focus", _quest_box(Color("40331e"), Color("c59a53"), 1, 2, 3.0))
		list.item_selected.connect(_on_merchant_selected.bind("sell" if selling else "buy"))
		body.add_child(list)
		list.hide()
		if selling:
			merchant_sell_mode = mode
			merchant_sell_list = list
		else:
			merchant_buy_mode = mode
			merchant_buy_list = list
	merchant_list = merchant_buy_list
	merchant_empty_pack = Label.new()
	merchant_empty_pack.custom_minimum_size = Vector2(400, 40)
	merchant_empty_pack.size_flags_vertical = Control.SIZE_FILL
	merchant_empty_pack.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	merchant_empty_pack.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.add_child(merchant_empty_pack)
	merchant_empty_pack.hide()
	var selection_row := HBoxContainer.new()
	body.add_child(selection_row)
	var description_panel := PanelContainer.new()
	description_panel.name = "MerchantDescriptionPanel"
	description_panel.add_theme_stylebox_override("panel", _quest_box(Color("1c1813"), Color("76603b"), 1, 2, 6.0))
	body.add_child(description_panel)
	merchant_description = RichTextLabel.new()
	merchant_description.name = "MerchantDescription"
	merchant_description.custom_minimum_size.y = 48
	merchant_description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	merchant_description.bbcode_enabled = false
	merchant_description.add_theme_font_size_override("normal_font_size", 13)
	TextColors.bind(merchant_description, "ui_label", "default_color")
	description_panel.add_child(merchant_description)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 14)
	body.add_child(footer)
	merchant_selected_icon = TextureRect.new()
	merchant_selected_icon.custom_minimum_size = Vector2(32, 32)
	merchant_selected_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	merchant_selected_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	selection_row.add_child(merchant_selected_icon)
	merchant_selection = Label.new()
	merchant_selection.name = "MerchantSelection"
	merchant_selection.custom_minimum_size.x = 360
	merchant_selection.add_theme_font_size_override("font_size", 13)
	merchant_selection.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	merchant_selection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	merchant_selection.max_lines_visible = 2
	merchant_selection.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	selection_row.add_child(merchant_selection)
	var quantities := HBoxContainer.new()
	footer.add_child(quantities)
	var quantity_label := Label.new()
	quantity_label.text = "Qty"
	quantities.add_child(quantity_label)
	var stepper := HBoxContainer.new()
	quantities.add_child(stepper)
	var minus := Button.new()
	minus.text = "−"
	minus.pressed.connect(_merchant_change_quantity.bind(-1))
	stepper.add_child(minus)
	merchant_quantity = LineEdit.new()
	merchant_quantity.name = "MerchantQuantity"
	merchant_quantity.text = "1"
	merchant_quantity.custom_minimum_size.x = 66
	merchant_quantity.alignment = HORIZONTAL_ALIGNMENT_CENTER
	merchant_quantity.text_changed.connect(_sync_merchant_summary)
	stepper.add_child(merchant_quantity)
	var plus := Button.new()
	plus.text = "+"
	plus.pressed.connect(_merchant_change_quantity.bind(1))
	stepper.add_child(plus)
	var maximum := Button.new()
	maximum.name = "MerchantMaximum"
	maximum.text = "Max"
	maximum.pressed.connect(_merchant_set_maximum)
	stepper.add_child(maximum)
	var presets := HBoxContainer.new()
	presets.name = "MerchantQuantityPresets"
	presets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	presets.alignment = BoxContainer.ALIGNMENT_END
	presets.add_theme_constant_override("separation", 2)
	footer.add_child(presets)
	_merchant_quantities.load_file(preferences_path)
	for index: int in range(MerchantQuantities.DEFAULTS.size()):
		var amount: int = MerchantQuantities.DEFAULTS[index]
		var shortcut := Button.new()
		shortcut.name = "MerchantQuantity%d" % amount
		shortcut.text = str(amount)
		shortcut.tooltip_text = "Set quantity to %d" % amount
		shortcut.custom_minimum_size = Vector2(40, 32)
		shortcut.clip_text = true
		shortcut.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		shortcut.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		HUD_STYLE.button(shortcut)
		shortcut.pressed.connect(_merchant_quantity_preset_pressed.bind(index))
		shortcut.gui_input.connect(_merchant_preset_gui_input.bind(index))
		_merchant_preset_buttons.append(shortcut)
		presets.add_child(shortcut)
	_sync_merchant_quantity_presets()
	_merchant_preset_input = LineEdit.new()
	_merchant_preset_input.name = "MerchantPresetValue"
	_merchant_preset_input.max_length = 7
	_merchant_preset_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_merchant_preset_input.context_menu_enabled = false
	_merchant_preset_input.add_theme_constant_override("minimum_character_width", 1)
	_merchant_preset_input.add_theme_font_size_override("font_size", 12)
	_merchant_preset_input.add_theme_stylebox_override("normal", HUD_STYLE.box(Color("16120d"), Color("d5aa60"), 2))
	_merchant_preset_input.add_theme_stylebox_override("focus", HUD_STYLE.box(Color("16120d"), Color("ebc982"), 2))
	_merchant_preset_input.text_submitted.connect(func(_text: String) -> void: _commit_merchant_preset())
	_merchant_preset_input.focus_exited.connect(func() -> void: _commit_merchant_preset(true))
	_merchant_preset_input.gui_input.connect(_merchant_preset_edit_input)
	merchant_panel.add_child(_merchant_preset_input)
	_merchant_preset_input.hide()
	merchant_panel.visibility_changed.connect(func() -> void:
		if not merchant_panel.visible: _commit_merchant_preset(true))
	merchant_totals = Label.new()
	merchant_totals.name = "MerchantTotals"
	merchant_totals.custom_minimum_size.x = 400
	merchant_totals.add_theme_font_size_override("font_size", 12)
	merchant_totals.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(merchant_totals)
	var transaction_row := HBoxContainer.new()
	transaction_row.name = "MerchantTransactionRow"
	body.add_child(transaction_row)
	merchant_trade = Button.new()
	merchant_trade.name = "MerchantTrade"
	merchant_trade.text = "Buy"
	merchant_trade.custom_minimum_size = Vector2(140, 34)
	merchant_trade.size_flags_horizontal = Control.SIZE_SHRINK_END
	merchant_trade.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	merchant_trade.add_theme_stylebox_override("normal", _quest_box(Color("5d4320"), Color("d5aa60"), 1, 3, 6.0))
	merchant_trade.add_theme_stylebox_override("hover", _quest_box(Color("77552a"), Color("ebc982"), 1, 3, 6.0))
	merchant_trade.pressed.connect(_on_merchant_trade)
	merchant_status = Label.new()
	merchant_status.name = "MerchantStatus"
	merchant_status.custom_minimum_size.x = 240
	merchant_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	merchant_status.add_theme_font_size_override("font_size", 12)
	merchant_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	transaction_row.add_child(merchant_status)
	transaction_row.add_child(merchant_trade)

func _build_market_window() -> void:
	market_panel = _window("MarketplaceWindow", "Nymara Exchange")
	market_panel.custom_minimum_size = MARKET_SIZE
	market_panel.size = MARKET_SIZE
	# Left of centre, so the tutorial guide's card still has room beside it.
	market_panel.position = Vector2(72.0, 52.0)
	market_panel.add_theme_stylebox_override("panel", _quest_box(Color("15120f"), Color("9a7843"), 1, 3, 12.0))
	var body := _window_body(market_panel)
	body.add_theme_constant_override("separation", 8)
	(body.get_node("Header/Title") as Label).add_theme_font_size_override("font_size", 18)
	var bar := HBoxContainer.new()
	bar.name = "MarketplaceBar"
	bar.add_theme_constant_override("separation", 6)
	body.add_child(bar)
	for tab: Array in [["browse", "Browse"], ["mine", "My listings"], ["history", "Sales history"], ["sell", "Sell"]]:
		var button := Button.new()
		button.name = "Marketplace" + str(tab[0]).capitalize()
		button.text = str(tab[1])
		button.toggle_mode = true
		button.custom_minimum_size.x = 96
		button.pressed.connect(_on_market_tab.bind(str(tab[0])))
		bar.add_child(button)
		market_tabs[str(tab[0])] = button
	market_header = Label.new()
	market_header.name = "MarketplaceHeader"
	market_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	market_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	body.add_child(market_header)
	var bar_spacer := Control.new()
	bar_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(bar_spacer)
	market_collect = Button.new()
	market_collect.name = "MarketplaceCollect"
	market_collect.text = "Collect"
	market_collect.pressed.connect(_on_market_collect)
	bar.add_child(market_collect)
	market_search_row = HBoxContainer.new()
	market_search_row.name = "MarketplaceSearchRow"
	body.add_child(market_search_row)
	market_search = LineEdit.new()
	market_search.name = "MarketplaceSearch"
	market_search.placeholder_text = "Search item names"
	market_search.max_length = 40
	market_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	market_search.text_submitted.connect(_on_market_search)
	market_search_row.add_child(market_search)
	var search := Button.new()
	search.name = "MarketplaceSearchButton"
	search.text = "Search / Apply"
	search.pressed.connect(_on_market_search)
	market_search_row.add_child(search)
	var clear := Button.new()
	clear.name = "MarketplaceClearSearch"
	clear.text = "Clear filters"
	clear.pressed.connect(_on_market_clear_search)
	market_search_row.add_child(clear)
	var refresh := Button.new()
	refresh.text = "Refresh"
	refresh.tooltip_text = "Reload listings or sales with the current filters."
	refresh.pressed.connect(_on_market_search)
	market_search_row.add_child(refresh)
	market_filters_box = VBoxContainer.new()
	market_filters_box.name = "MarketplaceFilters"
	body.add_child(market_filters_box)
	var choices_row := HBoxContainer.new()
	market_filters_box.add_child(choices_row)
	market_category = OptionButton.new()
	market_category.name = "MarketplaceCategory"
	market_category.tooltip_text = "Filter by item category, such as weapons, armor, or resources."
	market_type = OptionButton.new()
	market_type.name = "MarketplaceType"
	market_type.tooltip_text = "Filter by item class or equipment type, such as torso, shield, ranged, or reagent."
	market_sort = OptionButton.new()
	market_sort.name = "MarketplaceSort"
	market_sort.tooltip_text = "Sort all matching results, across every page. Prices are in gold coins."
	for picker: OptionButton in [market_category, market_type, market_sort]:
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.fit_to_longest_item = false
		picker.item_selected.connect(_on_market_filter_changed)
		choices_row.add_child(picker)
	market_category.add_item("All categories")
	market_category.set_item_metadata(0, "")
	market_type.add_item("All item types")
	market_type.set_item_metadata(0, "")
	for label: String in MARKET_SORT_LABELS:
		market_sort.add_item(label)
	var price_row := HBoxContainer.new()
	market_filters_box.add_child(price_row)
	market_seller = LineEdit.new()
	market_seller.name = "MarketplaceSeller"
	market_seller.placeholder_text = "Seller name"
	market_seller.max_length = 40
	market_seller.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	market_seller.text_submitted.connect(_on_market_search)
	price_row.add_child(market_seller)
	var price_filter_label := Label.new()
	price_filter_label.text = "Unit price (gc)"
	price_row.add_child(price_filter_label)
	market_min_price = LineEdit.new()
	market_min_price.name = "MarketplaceMinPrice"
	market_min_price.placeholder_text = "Min"
	market_max_price = LineEdit.new()
	market_max_price.name = "MarketplaceMaxPrice"
	market_max_price.placeholder_text = "Max"
	for field: LineEdit in [market_min_price, market_max_price]:
		field.custom_minimum_size.x = 116
		field.max_length = 13
		field.tooltip_text = "Optional price per item, in gold coins. Leave blank for no limit."
		field.text_submitted.connect(_on_market_search)
		price_row.add_child(field)
	market_list = ItemList.new()
	market_list.name = "MarketplaceList"
	market_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	market_list.fixed_icon_size = Vector2i(32, 32)
	market_list.add_theme_constant_override("icon_margin", 10)
	market_list.add_theme_font_size_override("font_size", 15)
	TextColors.bind(market_list, "ui_label", "font_color")
	TextColors.bind(market_list, "ui_label", "font_selected_color")
	market_list.add_theme_constant_override("v_separation", 5)
	market_list.add_theme_stylebox_override("panel", _quest_box(Color("151310"), Color("76603b"), 1, 2, 4.0))
	market_list.add_theme_stylebox_override("selected", _quest_box(Color("40331e"), Color("c59a53"), 1, 2, 3.0))
	market_list.add_theme_stylebox_override("selected_focus", _quest_box(Color("40331e"), Color("c59a53"), 1, 2, 3.0))
	market_list.item_selected.connect(_on_market_selected)
	body.add_child(market_list)
	market_history = Tree.new()
	market_history.name = "MarketplaceHistory"
	market_history.columns = 5
	market_history.hide_root = true
	market_history.column_titles_visible = true
	market_history.select_mode = Tree.SELECT_ROW
	market_history.size_flags_vertical = Control.SIZE_EXPAND_FILL
	market_history.add_theme_font_size_override("font_size", 14)
	market_history.add_theme_constant_override("v_separation", 8)
	TextColors.bind(market_history, "ui_label", "font_color")
	market_history.add_theme_stylebox_override("panel", _quest_box(Color("151310"), Color("76603b"), 1, 2, 4.0))
	market_history.add_theme_stylebox_override("selected", _quest_box(Color("40331e"), Color("c59a53"), 1, 2, 3.0))
	market_history.add_theme_stylebox_override("selected_focus", _quest_box(Color("40331e"), Color("c59a53"), 1, 2, 3.0))
	for column: int in range(5):
		market_history.set_column_title(column, ["Item", "Qty", "Buyer", "Received (gc)", "Sold at (UTC)"][column])
		market_history.set_column_custom_minimum_width(column, [220, 50, 110, 120, 164][column])
		market_history.set_column_expand(column, column == 0 or column == 2)
	market_history.item_selected.connect(_sync_market_footer)
	body.add_child(market_history)
	market_empty = Label.new()
	market_empty.name = "MarketplaceEmpty"
	market_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	TextColors.bind(market_empty, "ui_disabled", "font_color")
	body.add_child(market_empty)
	market_page_row = HBoxContainer.new()
	market_page_row.name = "MarketplacePages"
	body.add_child(market_page_row)
	market_previous = Button.new()
	market_previous.name = "MarketplacePrevious"
	market_previous.text = "◀ Previous"
	market_previous.pressed.connect(_on_market_page.bind(-1))
	market_page_row.add_child(market_previous)
	market_page_label = Label.new()
	market_page_label.name = "MarketplacePage"
	market_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	market_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	market_page_row.add_child(market_page_label)
	market_next = Button.new()
	market_next.name = "MarketplaceNext"
	market_next.text = "Next ▶"
	market_next.pressed.connect(_on_market_page.bind(1))
	market_page_row.add_child(market_next)
	market_returns_box = VBoxContainer.new()
	market_returns_box.name = "MarketplaceReturnsBox"
	body.add_child(market_returns_box)
	var returns_heading := Label.new()
	returns_heading.text = "Waiting in return escrow - Collect puts these back in your pack"
	returns_heading.add_theme_font_size_override("font_size", 13)
	TextColors.bind(returns_heading, "ui_bright")
	market_returns_box.add_child(returns_heading)
	market_returns = ItemList.new()
	market_returns.name = "MarketplaceReturns"
	market_returns.custom_minimum_size = Vector2(0.0, 64.0)
	market_returns.fixed_icon_size = Vector2i(24, 24)
	market_returns.add_theme_font_size_override("font_size", 13)
	TextColors.bind(market_returns, "ui_label", "font_color")
	market_returns.add_theme_stylebox_override("panel", _quest_box(Color("151310"), Color("76603b"), 1, 2, 4.0))
	market_returns_box.add_child(market_returns)
	market_copies = Label.new()
	market_copies.name = "MarketplaceCopies"
	market_copies.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	market_copies.add_theme_font_size_override("font_size", 13)
	market_copies.visible = false
	# A hidden label is never laid out. Shown at zero width, autowrap would
	# measure one character per line and grow the window, which never shrinks.
	market_copies.size.x = MARKET_SIZE.x - 24.0
	body.add_child(market_copies)
	var footer := HBoxContainer.new()
	footer.name = "MarketplaceFooter"
	footer.add_theme_constant_override("separation", 12)
	body.add_child(footer)
	market_selected_icon = TextureRect.new()
	market_selected_icon.custom_minimum_size = Vector2(44, 44)
	market_selected_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	market_selected_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	footer.add_child(market_selected_icon)
	market_selection = Label.new()
	market_selection.name = "MarketplaceSelection"
	market_selection.custom_minimum_size.x = 170
	market_selection.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	market_selection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(market_selection)
	market_quantity_box = VBoxContainer.new()
	market_quantity_box.name = "MarketplaceQuantityBox"
	footer.add_child(market_quantity_box)
	var quantity_label := Label.new()
	quantity_label.text = "Quantity"
	market_quantity_box.add_child(quantity_label)
	var stepper := HBoxContainer.new()
	market_quantity_box.add_child(stepper)
	var minus := Button.new()
	minus.text = "−"
	minus.pressed.connect(_market_change_quantity.bind(-1))
	stepper.add_child(minus)
	market_quantity = LineEdit.new()
	market_quantity.name = "MarketplaceQuantity"
	market_quantity.text = "1"
	market_quantity.custom_minimum_size.x = 64
	market_quantity.alignment = HORIZONTAL_ALIGNMENT_CENTER
	market_quantity.text_changed.connect(_sync_market_footer)
	stepper.add_child(market_quantity)
	var plus := Button.new()
	plus.text = "+"
	plus.pressed.connect(_market_change_quantity.bind(1))
	stepper.add_child(plus)
	var all := Button.new()
	all.name = "MarketplaceAll"
	all.text = "All"
	all.pressed.connect(_market_set_all)
	stepper.add_child(all)
	market_price_box = VBoxContainer.new()
	market_price_box.name = "MarketplacePriceBox"
	footer.add_child(market_price_box)
	var price_label := Label.new()
	price_label.text = "Price each (gc)"
	market_price_box.add_child(price_label)
	market_price = LineEdit.new()
	market_price.name = "MarketplacePrice"
	market_price.placeholder_text = "gold coins"
	market_price.custom_minimum_size.x = 104
	market_price.alignment = HORIZONTAL_ALIGNMENT_CENTER
	market_price.text_changed.connect(_sync_market_footer)
	market_price.text_submitted.connect(func(_text: String) -> void: _on_market_sell())
	market_price_box.add_child(market_price)
	market_totals = Label.new()
	market_totals.name = "MarketplaceTotals"
	market_totals.custom_minimum_size.x = 140
	market_totals.add_theme_font_size_override("font_size", 13)
	footer.add_child(market_totals)
	market_buy = _market_action_button("MarketplaceBuy", "Buy", _on_market_buy)
	footer.add_child(market_buy)
	market_renew = _market_action_button("MarketplaceRenew", "Renew", _on_market_renew)
	footer.add_child(market_renew)
	market_cancel = _market_action_button("MarketplaceCancel", "Cancel listing", _on_market_cancel)
	footer.add_child(market_cancel)
	market_sell = _market_action_button("MarketplaceSell", "List for sale", _on_market_sell)
	footer.add_child(market_sell)
	market_reprice = _market_action_button("MarketplaceReprice", "Edit price…", _on_market_reprice)
	footer.add_child(market_reprice)
	market_votes = _market_action_button("MarketplaceVotes", "Party votes…", _on_market_votes)
	footer.add_child(market_votes)
	market_price_dialog = ConfirmationDialog.new()
	market_price_dialog.title = "Edit listing price"
	market_price_dialog.ok_button_text = "Save price"
	add_child(market_price_dialog)
	var price_body := VBoxContainer.new()
	price_body.add_theme_constant_override("separation", 12)
	market_price_dialog.add_child(price_body)
	_market_price_hint = Label.new()
	_market_price_hint.size.x = 370
	_market_price_hint.custom_minimum_size.x = 370
	_market_price_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	price_body.add_child(_market_price_hint)
	market_new_price = SpinBox.new()
	market_new_price.min_value = 1
	market_new_price.max_value = MARKET_PRICE_LIMIT
	market_new_price.step = 1
	market_new_price.custom_minimum_size = Vector2(360, 42)
	price_body.add_child(market_new_price)
	market_price_dialog.confirmed.connect(func() -> void:
		market_new_price.apply()
		_market_send("#auction price %d %d" % [int(_market_priced_listing.listing_id), int(market_new_price.value)], "Submitting price…"))
	market_status = Label.new()
	market_status.name = "MarketplaceStatus"
	# One line, trimmed: a wrapping label measured before its first layout
	# asks for a column of single words and stretches the window off screen.
	market_status.clip_text = true
	market_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	market_status.add_theme_font_size_override("font_size", 13)
	body.add_child(market_status)

func _market_action_button(button_name: String, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.name = button_name
	button.text = text
	button.custom_minimum_size = Vector2(108, 40)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_stylebox_override("normal", _quest_box(Color("5d4320"), Color("d5aa60"), 1, 3, 8.0))
	button.add_theme_stylebox_override("hover", _quest_box(Color("77552a"), Color("ebc982"), 1, 3, 8.0))
	button.pressed.connect(action)
	return button

func _combat_health_row(box: VBoxContainer, title: String, bar: ProgressBar, ink: Color) -> Label:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var who := Label.new()
	var hp := Label.new()
	for tag: Label in [who, hp]:
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_theme_font_size_override("font_size", 12)
		tag.add_theme_color_override("font_color", ink)
	who.text = title
	who.custom_minimum_size.x = 33
	who.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(who)
	bar.custom_minimum_size = Vector2(0, 8)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	hp.custom_minimum_size.x = 66
	hp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(hp)
	return hp


func _bar(bar_name: String, colour: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = bar_name
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, 14.0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = colour
	bar.add_theme_stylebox_override("fill", fill)
	return bar

func _panel(panel_name: String, offset: Vector2, size: Vector2,
		preset: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_anchors_preset(preset)
	panel.position = offset
	panel.custom_minimum_size = size
	panel.size = size
	panel.hide()
	add_child(panel)
	return panel

## A centred window with a title row and a close button. Kept clear of the
## fixed right-hand resource rail, which nothing may cover.
func _window(window_name: String, title: String) -> PanelContainer:
	var available: float = 1280.0 - RESERVED_RIGHT_RAIL
	var panel := _panel(window_name,
		Vector2((available - PANEL_SIZE.x) * 0.5, (720.0 - PANEL_SIZE.y) * 0.5),
		PANEL_SIZE, Control.PRESET_TOP_LEFT)
	panel.z_index = 26
	var body := VBoxContainer.new()
	body.name = "Body"
	panel.add_child(body)
	var header := HBoxContainer.new()
	header.name = "Header"
	body.add_child(header)
	WindowDrag.attach(panel, header)
	var title_label := Label.new()
	title_label.name = "Title"
	title_label.text = title
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	var close := Button.new()
	close.name = "Close"
	close.text = "Close"
	close.pressed.connect(func() -> void:
		if panel == merchant_panel:
			AppState.close_merchant()
		elif panel == market_panel:
			_close_marketplace()
		elif panel == detail_panel:
			AppState.close_item_detail()
		else:
			panel.hide())
	header.add_child(close)
	return panel

func _window_body(panel: PanelContainer) -> VBoxContainer:
	return panel.get_node("Body") as VBoxContainer

func _on_text_colors_changed(role: String) -> void:
	if role.is_empty() or role == "inventory_equipped":
		_sync_detail()
	if role.is_empty() or role.begins_with("quest_"):
		_sync_quests()
	if role.is_empty() or role.begins_with("market_"):
		_render_market()

static func _quest_markup(text: String) -> String:
	for role: String in ["quest_heading", "quest_ready"]:
		text = text.replace("{" + role + "}", "#" + TextColors.color(role).to_html(false))
	return text

static func _style_party_button(control: Button) -> void:
	HUD_STYLE.button(control)
	TextColors.bind(control, "party_muted")
	TextColors.bind(control, "party_text", "font_pressed_color")
	TextColors.bind(control, "ui_hover", "font_hover_color")
	TextColors.bind(control, "party_text", "font_hover_pressed_color")

static func _bind_party_labels(parent: Node) -> void:
	for child: Node in parent.get_children():
		if child is Label and not child.has_meta("text_color_role"):
			TextColors.bind(child as Label, "party_text")
		if child is Label:
			_party_text_contrast(child as Label)
		_bind_party_labels(child)

## The HUD editor can hide the roster backing; retain readable text over stone.
static func _party_text_contrast(label: Label) -> void:
	label.add_theme_color_override("font_outline_color", Color(0.025, 0.03, 0.025, 1.0))
	label.add_theme_constant_override("outline_size", 2)
