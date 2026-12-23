extends OptionButton
## A local expression for the close-up. It follows a preview through rig
## changes without writing anything to the appearance or to saved looks.
const STYLE := preload("res://src/ui/appearance_style.gd")
const OPTIONS := {
	"auto": "Auto", "still": "Neutral", "smile": "Smile", "grin": "Grin",
	"talk": "Talk", "surprise": "Surprise", "angry": "Angry", "frown": "Frown",
	"sad": "Sad", "sneer": "Sneer", "pucker": "Pucker", "squint": "Squint",
	"blink": "Eyes shut", "wry": "Wry smile",
}
var _target: RLFaceExpression
var _held := false
var _override := false


func _init() -> void:
	name = "Face"
	accessibility_name = "Preview expression"
	tooltip_text = "Preview a facial expression. Auto follows the animation."
	add_theme_constant_override("icon_max_width", 18)
	for label: String in OPTIONS.values():
		add_icon_item(STYLE.icon("Face"), label)
	select(0)
	item_selected.connect(_show_expression)
	hide()


func bind_preview(head: RLHeadRig) -> void:
	var face := head.expression() if is_instance_valid(head) and not head.portrait_pose() else null
	if is_instance_valid(_target) and _target == face:
		return
	_release()
	_target = face
	visible = is_instance_valid(face)
	if visible:
		_show_expression(selected)


func reset() -> void:
	_release()
	select(0)


func _release() -> void:
	if is_instance_valid(_target):
		if _held:
			_target.hold_neutral(false)
		if _override:
			_target.set_talking(false)
			_target.clear_expression(0.0)
			_target.advance(0.0)
	_held = false
	_override = false


func _show_expression(index: int) -> void:
	if not is_instance_valid(_target):
		return
	var pose: String = OPTIONS.keys()[index]
	if pose == "auto" or pose == "still":
		_release()
		if pose == "still":
			_target.hold_neutral(true)
			_held = true
		return
	if _held:
		_target.hold_neutral(false)
		_held = false
	# A frozen body stays exactly where it is. Write the chosen face now,
	# so changing a shape while paused never depends on another frame.
	var instant := not _target.can_process()
	if instant and _target.blink_amount() > 0.0:
		# A natural blink would otherwise mask every pose until Resume.
		# Start the new expression with open eyes and the same blink settings.
		_target.hold_neutral(true)
		_target.hold_neutral(false)
	_target.set_talking(pose == "talk")
	var amount := 0.8 if pose in ["grin", "smile", "angry"] else 1.0
	_target.set_expression("neutral" if pose == "talk" else pose, amount, 0.0 if instant else 0.15)
	if instant:
		_target.advance(0.0)
	_override = true
