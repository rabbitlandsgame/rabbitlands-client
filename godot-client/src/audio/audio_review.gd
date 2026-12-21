extends Window
## Local audition only. No export, saving, playlists or changes to the server selection.
const Mix := preload("res://src/audio/audio_mix.gd")
var host: Node
var rows: Array
var results := ItemList.new()
var search := LineEdit.new()
var filter := OptionButton.new()
var status := Label.new()
var _solo := AudioStreamPlayer.new()
var _paused := false

func setup(director: Node, cues: Array) -> void:
	host = director
	rows = cues
	title = "Rabbit Lands  |  Audio playtest"
	transient = true
	exclusive = true
	unresizable = false
	min_size = Vector2i(360, 280)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 14)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	margin.add_child(stack)
	var header := Label.new()
	header.text = "Audio review   /   %d cues" % rows.size()
	header.add_theme_font_size_override("font_size", 22)
	stack.add_child(header)
	var bar := HBoxContainer.new()
	stack.add_child(bar)
	search.placeholder_text = "Find a cue or event"
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(search)
	for label: String in ["All", "Effects", "Ambience", "Music"]:
		filter.add_item(label)
	bar.add_child(filter)
	results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	results.allow_reselect = true
	stack.add_child(results)
	status.text = "Select a row to listen. Escape returns to the game."
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(status)
	var actions := HBoxContainer.new()
	stack.add_child(actions)
	for label: String in ["Replay", "Stop", "Back to game"]:
		var button := Button.new()
		button.text = label
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(button)
		match label:
			"Replay": button.pressed.connect(_replay)
			"Stop": button.pressed.connect(_stop)
			_: button.pressed.connect(dismiss)
	add_child(_solo)
	close_requested.connect(dismiss)
	window_input.connect(_keys)
	results.item_selected.connect(listen)
	search.text_changed.connect(func(_term: String) -> void: refresh())
	filter.item_selected.connect(func(_index: int) -> void: refresh())
	search.text_submitted.connect(func(_term: String) -> void: _replay())
	refresh()

func _keys(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or (event.ctrl_pressed and event.shift_pressed and event.keycode == KEY_A):
			dismiss()

func show_panel() -> void:
	if visible:
		return
	popup_centered_clamped(Vector2i(630, 570), 0.95)
	search.grab_focus()

func refresh() -> void:
	results.clear()
	for row: Dictionary in rows:
		var kind := "Music" if row.kind == "music" else ("Ambience" if row.get("group") == "Ambience" else "Effects")
		if filter.selected > 0 and filter.get_item_text(filter.selected) != kind:
			continue
		var label := "%s   /   %s    ·    %s" % [kind, row.title, row.target]
		if search.text.strip_edges().is_empty() or search.text.strip_edges().to_lower() in label.to_lower():
			var index := results.add_item(label)
			results.set_item_metadata(index, row)
	if results.item_count == 0:
		status.text = "No matching cues."

func _replay() -> void:
	if results.item_count:
		var selected := results.get_selected_items()
		var index := selected[0] if not selected.is_empty() else 0
		results.select(index)
		listen(index)

func listen(index: int) -> void:
	if not host.enabled:
		status.text = "Enable sound in Settings to listen."
		return
	var row: Dictionary = results.get_item_metadata(index)
	_solo.stop()
	var music: bool = row.kind == "music"
	var loop: bool = row.get("group") == "Ambience"
	var stream: AudioStream = host._program_player._stream("rlgame_music_" + str(row.target)) if music else host._streams.get(row.target)
	if stream == null:
		status.text = "Unable to load " + str(row.title)
		return
	if not _paused:
		host._program_player.set_paused(true)
		host._pause_legacy_music(true)
		_paused = true
	if host.soundscape != null:
		host.soundscape.audition("__solo__")
	_solo.bus = Mix.CATEGORIES.music.bus if music else host.cue_bus(row.target)
	_solo.stream = AmbientAudioBinder._looping(stream) if loop else stream
	_solo.play()
	status.text = "%s   /   %.2f s%s" % [row.title, stream.get_length(), "   /   looping" if loop else ""]

func _stop() -> void:
	_solo.stop()
	_solo.stream = null
	if host.soundscape != null:
		host.soundscape.audition("")
	if _paused:
		host._program_player.set_paused(false)
		host._pause_legacy_music(false)
		_paused = false
	status.text = "Game audio restored."

func dismiss() -> void:
	_stop()
	hide()
