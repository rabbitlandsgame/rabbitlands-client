extends BaseButton
## A local shortcut to the same coat preview as the keyboard-friendly menu.
## Painted originals use two swatch colours. Tints and markings come straight
## from the animal's material preset. No mesh, texture or viewport per button.
const Coats := preload("res://src/mounts/mount_coats.gd")
var coat: String
var mount_id := ""
var colour := Color.WHITE
var accent := Color.BLACK
var pattern := 0

func _init(id: String) -> void:
	coat = id
	name = coat.to_pascal_case()
	custom_minimum_size = Vector2(36, 32)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	toggle_mode = true
	tooltip_text = Coats.LABELS[coat]
	accessibility_name = "Preview %s coat" % tooltip_text
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func preview(animal: String, chosen: String, available: bool) -> void:
	if mount_id != animal:
		mount_id = animal
		if coat == "original":
			var pair: Array = Coats.catalogue().originalSwatches.get(animal, ["867769", "4b3e36"])
			colour = Color(pair[0])
			accent = Color(pair[1])
			pattern = -1
		else:
			var preset := Coats.preset(animal, coat)
			colour = Color(preset.colour)
			accent = Color(preset.accent)
			pattern = int(preset.pattern)
		queue_redraw()
	if disabled == available:
		disabled = not available
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
		self_modulate.a = 1.0 if available else .42
	if button_pressed != (chosen == coat):
		set_pressed_no_signal(chosen == coat)

func _draw() -> void:
	var p := (size * .5).round()
	var hover := is_hovered() and not disabled
	var rim := Color("efc36b") if button_pressed else Color("788588")
	if has_focus() or hover:
		rim = Color("fff1cb")
	if has_focus():
		draw_arc(p, 15.0, 0, TAU, 48, Color("f9f0d9"), 1.0, true)
	draw_circle(p, 13.5 if button_pressed else 12.0, rim, true, -1, true)
	draw_circle(p, 11.3, Color("10161a"), true, -1, true)
	draw_circle(p, 10.2, colour, true, -1, true)
	match pattern:
		-1:
			draw_arc(p, 6.2, -.13, 2.57, 24, accent, 7.0, true)
		1:
			for dot: Vector2 in [Vector2(-5, -3), Vector2(2, -5), Vector2(-1, 1), Vector2(6, 2), Vector2(-4, 6)]:
				draw_circle(p + dot, 2.2, accent, true, -1, true)
		2:
			for i in range(-1, 2):
				var offset := Vector2(i * 4.9, i * 2.5)
				var stroke := Vector2(4.1, -8.2) * (1.0 if i == 0 else .79)
				draw_line(p + offset - stroke, p + offset + stroke, accent, 3.1, true)
	draw_arc(p, 9.1, 3.28, 5.16, 18, Color(1, .98, .94, .42), 1.5, true)
	draw_arc(p, 9.2, .25, 2.36, 18, Color(.03, .02, .02, .23), 1.5, true)
