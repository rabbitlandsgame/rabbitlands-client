extends RefCounted
## Three small original voices. Synthesize one bell, one spring and a
## rising chirp lazily. Their pitch changes with the nail that was struck.

const RATE := 22050
const PITCH := [1.0, 1.259921, 1.498307] # G, B, D
var _waves: Dictionary = {}


func play(audio: Node, digit: String, voice := "nail") -> void:
	if audio == null or not audio.enabled or digit not in ["1", "2", "3"]:
		return
	if not _waves.has(voice):
		_waves[voice] = _make(voice)
	audio.play_activity(_waves[voice], PITCH[int(digit) - 1], 0.68 if voice == "nail" else 0.52)


static func _make(voice: String) -> AudioStreamWAV:
	var length := 0.60 if voice == "nail" else 0.34
	var samples := roundi(RATE * length)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for index in samples:
		var t := index / float(RATE)
		var phase := TAU * 392.0 * t
		var wave: float
		if voice == "flock":
			# A whistle that scoops into pitch and trills.
			var trill := phase * 2.0 - 16.0 * (1.0 - exp(-42.0 * t)) + 0.72 * sin(58.0 * t)
			wave = sin(trill) * (0.39 + 0.14 * cos(56.0 * t)) * sin(PI * t / length)
		elif voice == "brass":
			wave = (0.35 * sin(phase * 2.0) + 0.19 * sin(phase * 4.0) + 0.08 * sin(phase * 6.02)) * exp(-7.5 * t)
		else:
			# The high partials die first, leaving just the pitch.
			wave = 0.53 * sin(phase) * exp(-6.1 * t) + 0.24 * sin(phase * 2.72) * exp(-13.0 * t) \
				+ 0.11 * sin(phase * 5.35) * exp(-29.0 * t) + 0.06 * sin(phase * 7.91) * exp(-68.0 * t)
		var edge := minf(1.0, minf(t * 500.0, (length - t) * 80.0))
		data.encode_s16(index * 2, roundi(32767.0 * wave * edge))
	var sample := AudioStreamWAV.new()
	sample.mix_rate = RATE
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	sample.data = data
	return sample
