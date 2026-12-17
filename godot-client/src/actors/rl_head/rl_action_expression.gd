extends RefCounted
## A small set of action cues for heads with live expression shapes.
## The action clock drives effort, while a separate fade follows interruptions.
## The face node owns all mesh writes, blink correctives and portrait holds.

const FOCUS := {"ex_brow_down": 0.56, "ex_squint": 0.32, "ex_frown": 0.14}
const EFFORT := {"ex_brow_down": 0.76, "ex_squint": 0.43, "ex_sneer": 0.37, "ex_jaw_open": 0.17}
const ACTIONS := {
	&"emote_greet": {"ex_smile": 0.73, "ex_squint": 0.22, "ex_brow_up": 0.38},
	&"emote_agree": {"ex_smile": 0.57, "ex_squint": 0.16},
	&"emote_nod": {"ex_smile": 0.32, "ex_brow_up": 0.15},
	&"emote_cheer": {"ex_grin": 0.42, "ex_smile": 0.34, "ex_brow_up": 0.43, "ex_squint": 0.28, "ex_jaw_open": 0.10},
	&"emote_dance": {"ex_grin": 0.26, "ex_smile": 0.34, "ex_squint": 0.26, "ex_brow_up": 0.24},
	&"emote_glare": {"ex_brow_down": 0.96, "ex_squint": 0.46, "ex_frown": 0.67, "ex_sneer": 0.25},
	&"emote_refuse": {"ex_brow_down": 0.49, "ex_frown": 0.67},
	&"emote_shrug": {"ex_brow_sad": 0.62, "ex_brow_up": 0.37, "ex_eyes_wide": 0.37, "ex_pucker": 0.26},
	&"emote_shiver": {"ex_brow_sad": 0.62, "ex_squint": 0.62, "ex_frown": 0.54},
	&"emote_flex": EFFORT,
	&"emote_meditate": {"ex_blink_l": 1.0, "ex_blink_r": 1.0, "ex_smile": 0.17},
	&"combat_idle": {"ex_brow_down": 0.28, "ex_squint": 0.12},
	&"ranged_draw": FOCUS, &"ranged_hold": FOCUS, &"ranged_attack": FOCUS,
	&"cast": FOCUS, &"cast_channel_enter": FOCUS, &"cast_channel": FOCUS,
	&"cast_aggressive": EFFORT, &"cast_defensive": FOCUS,
	&"attack_primary": EFFORT, &"attack_secondary": EFFORT,
	&"pain": {"ex_brow_sad": 0.81, "ex_squint": 0.84, "ex_frown": 0.64, "ex_jaw_open": 0.32},
	&"death": {"ex_blink_l": 1.0, "ex_blink_r": 1.0, "ex_jaw_open": 0.15},
}

var weights := {}
var _action := &""
var _source := {}
var _fade := 1.0
var _gain := 1.0


func reset() -> void:
	_action = &""
	_source.clear()
	weights.clear()
	_fade = 1.0
	_gain = 1.0


func advance(actor: ReplicatedActor3D, delta: float) -> bool:
	var action := actor.current_action if actor != null and ACTIONS.has(actor.current_action) else &""
	if _action != action:
		_source = weights.duplicate()
		_action = action
		_fade = 0.0
	var gain := _strength(actor)
	if _fade >= 1.0 and is_equal_approx(gain, _gain):
		return false
	_gain = gain
	var duration := 0.18
	if _action == &"pain":
		duration = 0.055
	elif _action in [&"death", &"emote_meditate"]:
		duration = 0.38
	_fade = minf(_fade + delta / duration, 1.0)
	var mix := smoothstep(0.0, 1.0, _fade)
	var target: Dictionary = ACTIONS.get(_action, {})
	weights.clear()
	if _fade < 1.0:
		for key: String in _source:
			weights[key] = float(_source[key]) * (1.0 - mix)
	for key: String in target:
		weights[key] = float(weights.get(key, 0.0)) + float(target[key]) * gain * mix
	return true


func _strength(actor: ReplicatedActor3D) -> float:
	match _action:
		&"attack_primary", &"attack_secondary":
			var time := actor.presentation_action_time()
			var hit := HumanAttackLibrary.CONTACT
			return 0.38 + 0.62 * smoothstep(0.0, hit, time) * (1.0 - smoothstep(hit, hit + 0.43, time))
		&"pain":
			var phase := actor.presentation_action_time() / maxf(0.001, actor.presentation_action_length())
			return 1.0 - smoothstep(0.23, 0.94, phase)
	return 1.0
