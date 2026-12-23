extends RefCounted
## A text cue for the live speaker. Only the portrait owner advances this
## clock. Replays, combat, network animation and the skeleton stay untouched.
## Vectors are jaw, rounded mouth and lifted corners at 13 samples/second.
const RATE := 13.0
var _cues := PackedVector3Array()
var _question := false
var _upbeat := false
var seconds := 0.0

func begin(text: String) -> void:
	seconds = 0.0
	_cues = PackedVector3Array([Vector3.ZERO])
	_question = text.contains("?")
	_upbeat = text.contains("!")
	var previous := ""
	for letter: String in text.to_lower().substr(0, 480):
		if letter in ".,!?…\n":
			for pause in (2 if letter == "," else 4):
				_cues.append(Vector3.ZERO)
		elif letter in "mbp":
			_cues.append(Vector3(0, 0.06, 0.01))
		elif letter in "ou":
			_cues.append(Vector3(0.27, 0.33, 0.0))
		elif letter in "aiye":
			_cues.append(Vector3(0.38 if letter == "a" else 0.26, 0.02, 0.19))
		elif letter == " ":
			_cues.append(Vector3.ZERO)
		elif letter != previous:
			_cues.append(Vector3(0.115, 0.025, 0.06))
		previous = letter
	_cues.append(Vector3.ZERO)

func sample() -> Dictionary:
	var t := seconds
	var end := (_cues.size() - 1) / RATE
	var index := int(t * RATE)
	var mouth := Vector3.ZERO
	if index + 1 < _cues.size():
		mouth = _cues[index].lerp(_cues[index + 1], smoothstep(0.0, 1.0, t * RATE - index))
	var listen := smoothstep(end, end + 0.35, t)
	var ease := smoothstep(0.0, 0.16, t)
	var question := smoothstep(end - 0.56, end, t) * (1.0 - listen) if _question else 0.0
	var nod := 0.5 + 0.5 * sin(t * 2.6 + 0.34)
	var brow := ease * (0.042 + 0.21 * question + 0.088 * nod + 0.08 * listen)
	var smile := mouth.z + ease * (0.11 if _upbeat else 0.03) + 0.105 * listen
	# A short close and reopen. The eyes occasionally shift
	# to the listener's other eye and return with a blink.
	var phase := fposmod(t + 1.93, 3.43)
	var blink := smoothstep(0.0, 0.07, phase) * (1.0 - smoothstep(0.084, 0.207, phase))
	var glance := smoothstep(0.50, 0.63, phase) * (1.0 - smoothstep(1.41, 1.62, phase))
	var look := Vector2(0.042 - 0.076 * glance, 0.008 + 0.014 * sin(t * 1.9) - 0.023 * listen)
	return {"look": look * ease, "weights": {"ex_blink_l": blink, "ex_blink_r": blink,
		"ex_brow_up": brow, "ex_eyes_wide": 0.085 * question * (1.0 - blink),
		"ex_smile": smile, "ex_wry": 0.29 * question * ease,
		"ex_pucker": mouth.y, "ex_jaw_open": mouth.x,
		"ex_squint": 0.065 * listen * (1.0 - blink)}}
