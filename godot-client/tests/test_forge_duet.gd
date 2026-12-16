extends SceneTree
## Every call, both parts, repeated notes, a bad tap and the saved refrain.
const Duet := preload("res://src/state/forge_duet.gd")
const Chimes := preload("res://src/audio/forge_chimes.gd")
const Protocol := preload("res://src/network/protocol.gd")

var checks := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _init() -> void:
	for order: String in ["123", "132", "213", "231", "312", "321"]:
		for last: String in order.left(2):
			for part: String in ["brass", "flock"]:
				_play(order, last, part)
	_wire()
	_sound()
	print("Forge duet: %d checks, %d failures." % [checks, failures])
	quit(1 if failures else 0)


func _play(order: String, last: String, part: String) -> void:
	var song := Duet.new({"part":part, "call":order + last})
	var answer := order[2] + order[1] + order[0] if part == "brass" else order
	var longer := last + answer if part == "brass" else order + last
	_check(song.prompt() == order and song.pattern() == answer and song.command().is_empty(), "First round.")
	_check(song.tap("") == Duet.Result.IGNORED and song.tap("12") == Duet.Result.IGNORED, "Only one nail.")
	_check(song.tap(answer[0]) == Duet.Result.NOTE and song.tap(answer[0]) == Duet.Result.MISS
		and song.entered == answer[0], "A mistake keeps the right notes.")
	song.tap(answer[1])
	_check(song.tap(answer[2]) == Duet.Result.ROUND and song.pattern() == longer, "One extra note.")
	for digit: String in longer:
		song.tap(digit)
	_check(song.verse == 2 and song.command().is_empty(), "The player composes the last bar.")
	for digit: String in "1132":
		song.tap(digit)
	song.undo()
	_check(song.command().is_empty() and song.entered == "113", "One step back.")
	_check(song.tap("3") == Duet.Result.COMPOSED, "Repeats are valid.")
	_check(song.tap("2") == Duet.Result.IGNORED and song.command() == "#quests knock " + answer + longer + " 1133",
		"Only a finished answer goes to Pim.")
	var replay := Duet.new({"part":part, "tune":"1133"})
	_check(replay.tap("1") == Duet.Result.IGNORED and replay.command().is_empty() and replay.saved == "1133",
		"Free play never changes a saved tune.")


func _wire() -> void:
	var offer := {"title":"The Fourth Knock", "emote":"cheer", "forge":{"part":"flock", "call":"3123"}}
	var event := {"event":"quest_actions", "version":1, "rows":[offer]}
	_check(Protocol.decode_lantern(JSON.stringify(event).to_utf8_buffer()).type == "quest_actions", "Valid score.")
	for wrong: Variant in [null, 4, "", "123", "12321", "1234", "12x3", "2\n31", true, {}]:
		offer.forge["call"] = wrong
		_check(Protocol.decode_lantern(JSON.stringify(event).to_utf8_buffer()).type == "invalid", "Reject a bad note.")
	offer.forge["call"] = "1232"
	offer.forge.part = "listen"
	_check(Protocol.decode_lantern(JSON.stringify(event).to_utf8_buffer()).type == "invalid", "No watch on a gesture.")
	offer.erase("emote")
	offer.seconds = 6
	_check(Protocol.decode_lantern(JSON.stringify(event).to_utf8_buffer()).type == "quest_actions", "Listen.")
	offer.forge.part = "brass"
	_check(Protocol.decode_lantern(JSON.stringify(event).to_utf8_buffer()).type == "invalid", "No gesture on a watch.")
	var find := {"step":4, "sky":"day", "place":"Landfall Town", "text":"A sparrow sings.",
		"song":{"tune":"2211", "part":"brass"}}
	var page := {"event":"quest_notes", "version":1, "title":"The Fourth Knock", "fresh":false, "rows":[find]}
	_check(Protocol.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type == "quest_notes", "Saved tune.")
	for song: Variant in [null, [], {}, {"tune":"111", "part":"brass"}, {"tune":"3123", "part":"wrong"}]:
		find.song = song
		_check(Protocol.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type == "invalid", "Refuse a forged note.")


func _sound() -> void:
	var waves := []
	for key: String in ["nail", "brass", "flock"]:
		var wave := Chimes._make(key)
		var data := wave.data
		_check(wave.format == AudioStreamWAV.FORMAT_16_BITS and wave.mix_rate == 22050 and not wave.stereo,
			"Mono note.")
		_check(data.size() > 14000 and data.decode_s16(0) == 0 and absi(data.decode_s16(data.size()-2)) < 40,
			"Short attack and no clicks at either end.")
		var peak := 0
		for i in range(0, data.size(), 2):
			peak = maxi(peak, absi(data.decode_s16(i)))
		_check(peak > 8000 and peak < 30000 and data not in waves, "Distinct voices with headroom.")
		waves.append(data)
