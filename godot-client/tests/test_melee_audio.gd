extends SceneTree
## Melee presentation shares the special-effect packet with spells.

var failures := 0

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var state := root.get_node("AppState")
	var director: Node = load("res://src/audio/audio_director.gd").new()
	root.add_child(director)
	state.local_actor_id = 1

	state._on_packet(79, PackedByteArray([EloriaProtocol.MELEE_WARNING_EFFECT, 2, 0, 1, 0, 6]))
	_expect(not director.is_playing(), "Melee windup should be silent")
	director.stop_all()
	state._on_packet(79, PackedByteArray([EloriaProtocol.MELEE_CONTACT_EFFECT, 2, 0, 1, 0]))
	_expect(not director.is_playing(), "Melee targeting should be silent")
	director.stop_all()

	state._on_packet(227, PackedByteArray([
		EloriaProtocol.COMBAT_EVENT_INCOMING, 2, 0, 15, 0, 20, 0, 30, 0, 30, 0, 5, 0, 83, 0]))
	_expect(director.is_playing(), "Incoming damage should still play the hit sound")
	director.stop_all()
	state._on_packet(79, PackedByteArray([2, 2, 0, 1, 0]))
	# The extended sound set schedules spell impacts on a timer.
	await process_frame
	await process_frame
	_expect(director.is_playing(), "A targeted spell should still play a sound")
	director.stop_all()
	director.queue_free()
	await process_frame
	quit(failures)

func _expect(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
