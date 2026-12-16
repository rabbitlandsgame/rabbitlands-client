extends Control
## Waiting and the actual quest live on the server. This is an untimed
## instrument. Listen again at any time or use the numbered score.

signal cheer_requested
const Stage := preload("res://src/ui/forge_stage.gd")
const Duet := preload("res://src/state/forge_duet.gd")
const Chimes := preload("res://src/audio/forge_chimes.gd")
const SIZE := Vector2(764, 476)
const GOLD := Color("ffdb91")
const PAPER := Color("fff3dc")
const DIM := Color("d2c8c8")
const NAMES := ["Low", "Middle", "High"]
enum Voice { QUIET, WATCH, PIM, PLAYER, BIRDS }

var audio: Node
var sender: Callable
var reduced_motion: Callable
var duet: Duet
var _live := {}
var _progress: Duet
var _chimes := Chimes.new()
var _stage: Stage
var _title: Label
var _round: Label
var _instruction: Label
var _feedback: Label
var _keys: Array[Button] = []
var _places: Array[Label] = []
var _again: Button
var _help: Button
var _finish: Button
var _voice := Voice.QUIET
var _phrase := ""
var _head := 0
var _next := 0.0
var _draw_in := 0.0
var _miss := false


func _ready() -> void:
	name = "TheFourthKnock"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	_stage = Stage.new()
	_stage.name = "PimsForge"
	_stage.size = SIZE
	add_child(_stage)
	_build()
	resized.connect(_fit)
	_fit()
	close()


func _fit() -> void:
	var factor := minf(1.0, minf((size.x - 16) / SIZE.x, (size.y - 16) / SIZE.y))
	_stage.scale = Vector2.ONE * maxf(0.1, factor)
	_stage.position = ((size - SIZE * _stage.scale) * 0.5).round()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("100d1a9c"))


func _label(node_name: String, rect: Rect2, points: int, tint: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.position = rect.position
	label.size = rect.size
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", tint)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_child(label)
	return label


func _style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(6)
	style.set_border_width_all(1)
	style.set_content_margin_all(0)
	style.bg_color = bg
	style.border_color = border
	return style


func _button(node_name: String, rect: Rect2, caption: String, pressed: Callable, key := false) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = caption
	button.position = rect.position
	button.size = rect.size
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", PAPER)
	button.add_theme_color_override("font_disabled_color", Color("938796"))
	button.add_theme_stylebox_override("normal", _style(Color("292739"), Color("946947")))
	button.add_theme_stylebox_override("pressed", _style(Color("914629"), GOLD))
	button.add_theme_stylebox_override("hover", _style(Color("664433"), GOLD))
	button.add_theme_stylebox_override("disabled", _style(Color("1c1c2b"), Color("4d4252")))
	button.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, PAPER))
	if key:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.pressed.connect(pressed)
	_stage.add_child(button)
	return button


func _build() -> void:
	_title = _label("Story", Rect2(31, 13, 380, 46), 27, GOLD)
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Georgia", "Liberation Serif", "Noto Serif", "serif"])
	_title.add_theme_font_override("font", serif)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.text = "The Fourth Knock"
	_round = _label("Round", Rect2(404, 13, 282, 46), 15, GOLD)
	_round.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_button("Close", Rect2(702, 18, 39, 36), "×", close).tooltip_text = "Close  ·  Esc"
	for index in 3:
		var x: float = Stage.CENTRES[index]
		var text := "%d   %s" % [index + 1, NAMES[index]]
		var tag := _label("Pitch%d" % index, Rect2(x-56, 229, 112, 31), 17, Stage.TINT[index])
		tag.text = text
		var key := _button("Nail%d" % (index + 1), Rect2(x-60, 86, 120, 179), "", tap.bind(index), true)
		key.accessibility_name = text
		key.mouse_entered.connect(_hover.bind(index))
		key.mouse_exited.connect(_hover.bind(-1))
		_keys.append(key)
	_instruction = _label("Direction", Rect2(34, 294, 696, 32), 21, PAPER)
	for i in Duet.LENGTH:
		var slot := _label("Beat%d" % i, Rect2(0, 331, 50, 37), 21, PAPER)
		slot.add_theme_stylebox_override("normal", _style(Color("272635"), Color("785646")))
		_places.append(slot)
	_feedback = _label("Advice", Rect2(34, 373, 696, 28), 15, DIM)
	_again = _button("Listen", Rect2(40, 410, 212, 42), "", listen)
	_help = _button("Help", Rect2(276, 410, 212, 42), "", help)
	_finish = _button("Finish", Rect2(512, 410, 212, 42), "", finish)


func _hover(index: int) -> void:
	_stage.hover = index
	_stage.queue_redraw()


## The six-second watch plays in the world. Restating the same watch
## must not restart the sound or drop a partly completed answer.
func sync_score(score: Dictionary, seconds_left: float) -> void:
	if _live == score:
		return
	_live = score.duplicate()
	_progress = null
	if visible and duet.saved.is_empty():
		close()
	if _voice == Voice.WATCH:
		_stop()
	if not visible and score.get("part") == "listen" and seconds_left > 3.2:
		_play(score["call"], Voice.WATCH, minf(1.0, seconds_left - 3.1))


func open_score() -> void:
	if _live.get("part") not in ["flock", "brass"]:
		return
	if _progress == null:
		_progress = Duet.new(_live)
	_open(_progress)


func replay(song: Dictionary) -> void:
	_open(Duet.new(song))


func _open(model: Duet) -> void:
	_stop()
	duet = model
	_miss = false
	_stage.part = model.part
	_stage.pulse = 0.0
	_stage.motion = not (reduced_motion.is_valid() and reduced_motion.call())
	_stage.hover = -1
	show()
	move_to_front()
	set_process(true)
	_fit()
	listen()


func _stop() -> void:
	_voice = Voice.QUIET
	_head = 0
	_phrase = ""
	_next = 0.0
	set_process(visible)


func close() -> void:
	hide()
	_stop()
	duet = null


func clear_session() -> void:
	close()
	_live.clear()
	_progress = null

func _play(notes: String, voice: Voice, delay := 0.24) -> void:
	_phrase = notes
	_voice = voice
	_head = 0
	_next = delay
	set_process(true)


func _process(delta: float) -> void:
	if _voice != Voice.QUIET:
		_next -= delta
		if _next <= 0.0:
			_beat()
	if not visible:
		return
	_stage.clock += delta
	var fading := _stage.pulse > 0
	_stage.pulse = maxf(0, _stage.pulse - delta * 2.85)
	_draw_in -= delta
	if (_stage.motion or fading) and (_draw_in <= 0.0 or (fading and _stage.pulse == 0)):
		_stage.queue_redraw()
		_draw_in = 1.0 / 24.0


func _beat() -> void:
	if _head >= _phrase.length():
		_stop()
	else:
		var digit := _phrase[_head]
		var who := -1
		if _voice == Voice.WATCH:
			_chimes.play(audio, digit, "flock" if _head == 3 else "nail")
		else:
			if _voice == Voice.BIRDS:
				who = _head % 2
			_chimes.play(audio, digit, "nail" if who < 0 else "flock" if who == 0 else duet.part)
			_stage.strike(int(digit) - 1, who)
		_head += 1
		_next = 0.73 if _voice == Voice.WATCH else 0.60 if _voice == Voice.PIM else 0.38
	if visible:
		_refresh()


func listen() -> void:
	if not visible:
		return
	if not duet.saved.is_empty():
		_play(duet.saved, Voice.BIRDS)
	elif duet.verse < 2:
		_play(duet.prompt(), Voice.PIM)
	elif not duet.entered.is_empty():
		_play(duet.entered, Voice.PLAYER)
	_refresh()


func tap(index: int) -> void:
	if not visible or index < 0 or index >= _keys.size():
		return
	_stop()
	var digit := str(index + 1)
	if duet.saved.is_empty() and duet.entered.length() == Duet.LENGTH:
		_play(duet.entered, Voice.BIRDS)
		_refresh()
		return
	_chimes.play(audio, digit)
	_stage.strike(index)
	var result := duet.tap(digit)
	_miss = result == Duet.Result.MISS
	if result == Duet.Result.ROUND and duet.verse < 2:
		_play(duet.prompt(), Voice.PIM, 0.85)
	elif result == Duet.Result.COMPOSED:
		_play(duet.entered, Voice.BIRDS, 0.58)
	_refresh()


func help() -> void:
	if not visible or not duet.saved.is_empty():
		return
	_stop()
	_miss = false
	if duet.verse == 2:
		duet.undo()
	else:
		duet.hint = not duet.hint
	_refresh()


func finish() -> void:
	if not visible:
		return
	if not duet.saved.is_empty():
		close()
	elif duet.verse < 2:
		close()
		cheer_requested.emit()
	elif not duet.command().is_empty():
		if sender.is_valid() and sender.call(duet.command()) == OK:
			close()
		else:
			_feedback.text = "Could not reach Pim. Your notes are still here. Try again."


func _refresh() -> void:
	var replaying := not duet.saved.is_empty()
	var making := duet.verse == 2
	var full := duet.entered.length() == Duet.LENGTH
	var listening := _voice == Voice.PIM
	var winding := duet.part == "brass"
	var subtitle := "BRASS BIRD" if winding else "SOOT SPARROWS"
	_round.text = subtitle + ("   ·   YOUR SONG" if replaying else "   ·   %d / 3" % (duet.verse + 1))
	_stage.partner = making
	_stage.guide = -1
	_help.visible = not replaying
	_help.disabled = making and duet.entered.is_empty()
	_finish.disabled = making and not replaying and not full
	_finish.tooltip_text = ""
	_again.disabled = making and not replaying and duet.entered.is_empty()
	_again.text = "Hear your tune   R" if making else "Hear again   R"
	_help.text = "Undo   ⌫" if making else "Hide notes   H" if duet.hint else "Show notes   H"
	_finish.text = "Back to notes" if replaying else "Finish duet" if making else "Let Pim play"
	if replaying:
		_instruction.text = "The song you taught them"
		_feedback.text = "Play along on the nails. Your tune stays in your field notes."
	elif making:
		_instruction.text = "They’re singing your tune!" if full else "Teach them a tune of your own"
		_feedback.text = ("Finish to save these notes, then talk to Pim." if full else
			"Play any four notes. You can use a nail more than once.")
	elif listening:
		_instruction.text = "Watch Pim play" if duet.verse == 0 else "One more note this time"
		_feedback.text = "You’ll wind these notes backwards." if winding else "You’ll play the same notes in order."
	else:
		_instruction.text = "Wind the notes backwards" if winding else "Echo the notes in order"
		_feedback.text = "Tap a nail or press 1, 2 or 3. Take your time."
		if _miss or duet.hint:
			var next := int(duet.pattern()[duet.entered.length()]) - 1
			_stage.guide = next
			_feedback.text = ("Try " if _miss else "Tap ") + "%d  ·  %s" % [next+1, NAMES[next]]
			if _miss and not duet.entered.is_empty():
				_feedback.text += ". Your other notes still count."
	if not making:
		_finish.tooltip_text = "Cheer for Pim and let him play. Same reward, no personal tune."
	_show_places(listening, replaying)
	_stage.queue_redraw()


func _show_places(listening: bool, replaying: bool) -> void:
	var notes := duet.saved if replaying else _phrase.left(_head) if listening else duet.entered
	var count := 3 if duet.verse == 0 else 4
	for i in _places.size():
		var slot := _places[i]
		slot.visible = i < count
		if not slot.visible:
			continue
		slot.position.x = (SIZE.x - count * 60) / 2 + 5 + i * 60
		var digit := notes[i] if i < notes.length() else ""
		var reveal := not listening and digit.is_empty() and duet.verse < 2 and duet.hint
		if reveal:
			digit = duet.pattern()[i]
		var color := Color("786d75") if digit.is_empty() else Stage.TINT[int(digit)-1] as Color
		if reveal:
			color = color.darkened(0.36)
		slot.add_theme_color_override("font_color", color)
		slot.text = "·" if digit.is_empty() else digit


func handle_key(event: InputEventKey) -> bool:
	if not event.pressed or not visible or event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return false
	var key := event.keycode if event.keycode else event.physical_keycode
	if event.echo:
		return true
	if key == KEY_ESCAPE or event.is_action_pressed("cancel"):
		close()
	elif key >= KEY_1 and key <= KEY_3:
		tap(key - KEY_1)
	elif key >= KEY_KP_1 and key <= KEY_KP_3:
		tap(key - KEY_KP_1)
	elif key == KEY_R:
		listen()
	elif (key == KEY_H and duet.verse < 2) or (key == KEY_BACKSPACE and duet.verse == 2):
		help()
	else:
		return false
	return true
