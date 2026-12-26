extends SceneTree

class TimedActor extends ReplicatedActor3D:
	var clock_msec := 100000

	func _movement_time_msec() -> int:
		return clock_msec

class SeatedProbe extends Node3D:
	var requested: StringName
	func play_action(action: StringName, _restart: bool) -> void:
		requested = action

var failures := 0
var checks := 0
var adapter := CoordinateAdapter.new({"metresPerTile": 1.0})

func _init() -> void:
	call_deferred("run")

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
	else:
		print("PASS: ", message)

func spawn_actor() -> TimedActor:
	var actor := TimedActor.new()
	root.add_child(actor)
	actor.apply_server_state(state(0, 0, 32, false), adapter, true)
	return actor

func state(x: int, y: int, command: int, haste: bool) -> Dictionary:
	return {"x": x, "y": y, "rotation": 0, "command": command,
		"buffs": EloriaProtocol.ACTOR_BUFF_DOUBLE_SPEED if haste else 0}

func advance(actor: TimedActor, seconds: float) -> void:
	actor.clock_msec += roundi(seconds * 1000.0)
	actor._physics_process(seconds)

func add_animation_fixture(actor: TimedActor) -> void:
	actor.resolver = AnimationResolver.new(JSON.parse_string(
		FileAccess.get_file_as_string("res://data/animations/luminous.json")))
	var player := AnimationPlayer.new()
	actor.add_child(player)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var library := AnimationLibrary.new()
	for clip: String in actor.resolver.required_clips():
		var animation := Animation.new()
		animation.length = 0.1
		if actor.resolver.looping_clips.has(clip):
			animation.loop_mode = Animation.LOOP_LINEAR
		library.add_animation(clip, animation)
	player.add_animation_library("", library)
	actor.animation_player = player
	player.animation_finished.connect(actor._on_animation_finished)

func check_post_combat_movement() -> void:
	for command: int in [22, 32]:
		var action: StringName = &"run" if command == 32 else &"walk"
		# Commands from one socket read are reduced before the actor is drawn.
		# A combat-end command behind the step must not hide its locomotion.
		var actor := spawn_actor()
		add_animation_fixture(actor)
		var dto := state(0, 0, 46, false)
		dto["in_combat"] = true
		dto = ActorReducer.apply_command(dto, command)
		dto = ActorReducer.apply_command(dto, 19)
		actor.apply_server_state(dto, adapter)
		expect(actor.current_action == action,
			"coalesced combat end keeps the %s to the bag" % action)
		var before := actor.global_position
		advance(actor, actor._segment_duration * 0.5)
		expect(actor.global_position.distance_to(before) > 0.1 and actor.current_action == action,
			"the body moves with the %s animation during bag approach" % action)
		actor.free()

		# The same transition can arrive after the first movement frame, or
		# be restated by a later health/equipment update during interpolation.
		actor = spawn_actor()
		add_animation_fixture(actor)
		dto = ActorReducer.apply_command(state(0, 0, 19, false), command)
		actor.apply_server_state(dto, adapter)
		advance(actor, actor._segment_duration * 0.25)
		dto = ActorReducer.apply_command(dto, 19)
		actor.apply_server_state(dto, adapter)
		expect(actor.current_action == action,
			"a later combat-end packet keeps the active %s" % action)
		actor.apply_server_state(dto, adapter)
		expect(actor.current_action == action,
			"a repeated combat-end state keeps the active %s" % action)
		actor.play_action(&"pain", true)
		actor.animation_player.advance(0.11)
		expect(actor.current_action == action,
			"a finished hit reaction resumes the %s while approaching the bag" % action)
		advance(actor, 2.0)
		actor.apply_server_state(dto, adapter)
		expect(actor.current_action == &"idle" and actor.global_position.is_equal_approx(actor.server_target),
			"arrival at the bag idles without restarting the %s" % action)
		actor.play_action(&"pain", true)
		actor.animation_player.advance(0.11)
		expect(actor.current_action == &"idle", "a stationary hit reaction still returns to idle")
		actor.free()

func check_creature_arrival() -> void:
	for early: bool in [false, true]:
		var actor := spawn_actor()
		add_animation_fixture(actor)
		actor._is_creature = true
		actor._wild_id = "mire_goblin"
		var step := ActorReducer.apply_command(state(0, 0, 7, false), 21)
		actor.apply_server_state(step, adapter)
		advance(actor, actor._segment_duration * .46)
		var start := actor.global_position
		var end := actor.server_target
		var moving := actor._segment_duration - actor._segment_elapsed
		var interval := actor._smoothed_server_interval
		var entry := ActorReducer.apply_command(ActorReducer.apply_command(step, 44), 18)
		if early:
			actor.meet_melee(.25)
			expect(actor._segment_duration <= .18, "a technique can precede combat entry")
			advance(actor, .045)
		var at_entry := actor.global_position
		actor.apply_server_state(entry, adapter)
		expect(actor.global_position == at_entry and actor.server_target == end,
			"meeting the blow never changes the current position or the destination")
		var left := actor._segment_duration - actor._segment_elapsed
		expect(left > .0 and left < moving and left <= .21 and actor._travel_speed() <= 5.001,
			"a creature finishes its buffered diagonal at a bounded pace")
		expect(actor._smoothed_server_interval == interval and actor.is_processing(),
			"the last stride retains the learned walking cadence")
		actor.apply_server_state(entry, adapter)
		expect(is_equal_approx(actor._segment_duration - actor._segment_elapsed, left),
			"a repeated combat entry cannot restart the approach")
		advance(actor, left * .5)
		actor._process(.01)
		expect(actor.global_position.is_equal_approx(at_entry.lerp(end, .5)) \
				and actor.current_action in [&"walk", &"run"] and actor._travel_yaw_active,
			"the feet stay in stride during the approach")
		advance(actor, left * .5 + .001)
		actor._process(.01)
		expect(actor.global_position == end and actor.current_action == &"combat_idle" \
				and not actor._travel_yaw_active and actor._movement_coast_remaining == .0 \
				and not actor.is_processing(), "the last step plants in guard without running on the spot")
		expect(start.distance_to(end) > .5 and actor.desired_facing_yaw() == actor._target_yaw,
			"the turn survives the last step")
		actor.free()
	var actor := spawn_actor()
	add_animation_fixture(actor)
	actor.apply_server_state(state(1, 1, 21, false), adapter)
	var duration := actor._segment_duration
	actor.meet_melee(.15)
	expect(actor._segment_duration == duration, "a rider's step keeps its original pace")
	actor._is_creature = true
	actor._wild_id = "mire_goblin"
	actor._cinematic_active = true
	actor.meet_melee(.15)
	expect(actor._segment_duration == duration, "cinematic motion retains its own clock")
	actor._cinematic_active = false
	actor.meet_melee(.15)
	expect(actor._segment_duration >= sqrt(2.) / 5. - .001, "a full diagonal does not jump to meet a short windup")
	actor.free()

func check_multicombat_idle() -> void:
	var actor := spawn_actor()
	add_animation_fixture(actor)
	var dto := ActorReducer.apply_command(state(0, 0, 7, false), 18)
	actor.apply_server_state(dto, adapter)
	dto = ActorReducer.apply_command(dto, 46)
	actor.apply_server_state(dto, adapter)
	actor.animation_player.advance(0.11)
	expect(actor.current_action == &"combat_idle", "a completed strike recovers to fighting idle")
	# Killing the current target turns us toward another aggressor while
	# the same combat engagement and attack clock continue.
	for command: int in range(38, 46):
		dto = ActorReducer.apply_command(dto, command)
		actor.apply_server_state(dto, adapter)
		expect(actor.current_action == &"combat_idle",
			"retarget turn %d keeps fighting idle during multi combat" % command)
		expect(is_equal_approx(actor.desired_facing_yaw(),
			actor.target_yaw_for_state(0.0, command, 0, adapter)),
			"retarget turn %d still faces the next attacker" % command)
	dto = ActorReducer.apply_command(dto, 7)
	actor.apply_server_state(dto, adapter)
	expect(actor.current_action == &"combat_idle", "a resting update keeps the active combat stance")
	actor.predict_turn(PI / 4.0)
	expect(actor.current_action == &"combat_idle", "a predicted turn also keeps fighting idle")
	# A buffered approach can finish after combat has already started.
	dto = ActorReducer.apply_command(dto, 22)
	actor.apply_server_state(dto, adapter)
	expect(actor.current_action == &"walk", "an active combat step still walks")
	advance(actor, 2.0)
	expect(actor.current_action == &"combat_idle", "a completed combat step returns to fighting idle")
	actor.apply_server_state(dto, adapter)
	expect(actor.current_action == &"combat_idle", "a restated completed step keeps fighting idle")
	dto = ActorReducer.apply_command(dto, 19)
	actor.apply_server_state(dto, adapter)
	expect(actor.current_action == &"idle", "leaving the final fight returns to normal standing idle")
	dto = ActorReducer.apply_command(dto, 38)
	actor.apply_server_state(dto, adapter)
	expect(actor.current_action == &"turn", "turning outside combat keeps its normal standing pose")
	actor.free()

func check_damage_reactions() -> void:
	var actor := spawn_actor()
	add_animation_fixture(actor)
	actor.apply_server_state(state(0,0,7,false), adapter, true)
	expect(not actor.receive_damage_reaction(0) and not actor.receive_damage_reaction(-2)
		and actor.current_action == &"idle", "misses and zero damage do not trigger a hit reaction")
	expect(actor.receive_damage_reaction(2) and actor.current_action == &"pain",
		"confirmed stationary damage plays the existing hit clip")
	actor.animation_player.advance(0.04)
	var elapsed := actor.presentation_action_time()
	expect(not actor.receive_damage_reaction(3) and is_equal_approx(actor.presentation_action_time(),elapsed),
		"repeated hits do not restart a reaction")
	actor.animation_player.advance(0.11)
	expect(actor.current_action == &"idle" and not actor.receive_damage_reaction(2),
		"a completed clip still observes the reaction cooldown")
	for action: StringName in [&"attack_primary", &"cast", &"walk"]:
		actor._last_damage_reaction_msec = -actor.DAMAGE_REACTION_COOLDOWN_MSEC
		actor.play_action(&"idle", true)
		expect(actor.receive_damage_reaction(1), "a fresh idle reaction can start before %s" % action)
		actor.play_action(action, true)
		actor.animation_player.advance(0.03)
		elapsed = actor.presentation_action_time()
		expect(actor.current_action == action and not actor.receive_damage_reaction(1)
			and is_equal_approx(actor.presentation_action_time(),elapsed),
			"%s interrupts a reaction and later hits cannot cancel it" % action)
	actor.play_action(&"combat_idle", true)
	actor._last_damage_reaction_msec = -actor.DAMAGE_REACTION_COOLDOWN_MSEC
	for guard: String in ["_cinematic_active", "_ranged_aiming", "_crowd_hidden"]:
		actor.set(guard, true)
		expect(not actor.receive_damage_reaction(1) and actor.current_action == &"combat_idle",
			"%s keeps control of the actor during damage" % guard)
		actor.set(guard, false)
	actor._drawn = false
	expect(not actor.receive_damage_reaction(1), "a culled actor does not start an unseen hit clip")
	actor._drawn = true
	for guard: String in ["_segment_duration", "_movement_coast_remaining"]:
		actor.set(guard, 0.1)
		expect(not actor.receive_damage_reaction(1), "%s prevents a hit clip replacing active travel" % guard)
		actor.set(guard, 0.0)
	var mount := SeatedProbe.new()
	actor._mount_visual = mount
	var standing_clip := actor.animation_player.assigned_animation
	actor.receive_damage_reaction(1)
	expect(mount.requested == &"pain" and actor.animation_player.assigned_animation == standing_clip,
		"a mounted hit goes to the seated layer and leaves the full-body clip alone")
	actor._mount_visual = null
	mount.free()
	expect(actor.receive_damage_reaction(1), "a stationary combat guard can react without losing combat state")
	actor._in_combat = true
	actor.animation_player.advance(0.11)
	expect(actor.current_action == &"combat_idle", "a guard reaction returns to the combat stance")
	actor.play_action(&"death", true)
	expect(not actor.receive_damage_reaction(1) and actor.current_action == &"death",
		"damage feedback cannot replace a death")
	actor.free()

func check_damage_feedback_wiring() -> void:
	# Use the real accepted-health feedback entry point without constructing a
	# map or socket. Disabled floating numbers isolate the independent reaction.
	var main: Control = load("res://src/app/main.gd").new()
	main._hud_element_options = {"damage_numbers_self":false,
		"damage_numbers_players":false, "damage_numbers_creatures":false}
	var actor := spawn_actor()
	add_animation_fixture(actor)
	actor.apply_server_state(state(0,0,7,false), adapter, true)
	main._report_health_change(900, 20, 20, actor)
	main._report_health_change(900, 20, 20, actor)
	main._report_health_change(900, 21, 25, actor)
	expect(actor.current_action == &"idle", "first snapshots, unchanged health and healing do not request hit motion")
	main._report_health_change(900, 18, 25, actor)
	expect(actor.current_action == &"pain", "accepted health loss triggers hit motion even with floating numbers disabled")
	actor.animation_player.advance(0.11)
	actor._last_damage_reaction_msec = -actor.DAMAGE_REACTION_COOLDOWN_MSEC
	main._report_health_change(900, 0, 25, actor)
	expect(actor.current_action == &"idle", "lethal health loss leaves the death presentation in control")
	actor.free()
	main.free()

func check_post_combat_pace() -> void:
	for command: int in [22, 32]:
		var pace := 0.2 if command == 32 else 0.6
		var action := "running" if command == 32 else "walking"
		var actor := spawn_actor()
		# A brief fight after the first approach step must not become the
		# first cadence sample: there is no established history to outvote it.
		actor.apply_server_state(state(1, 0, command, false), adapter)
		advance(actor, pace)
		var dto := ActorReducer.apply_command(state(1, 0, command, false), 18)
		actor.apply_server_state(dto, adapter)
		advance(actor, 0.2)
		dto = ActorReducer.apply_command(dto, 19)
		dto = ActorReducer.apply_command(dto, command)
		actor.apply_server_state(dto, adapter)
		expect(is_equal_approx(actor._smoothed_server_interval, pace),
			"a short fight does not teach a slower %s pace (%.3f s/tile)" % [action, actor._smoothed_server_interval])
		expect(actor._segment_duration <= pace * actor.arrival_margin + 0.005,
			"the first %s step onto the bag keeps its normal duration (%.3f s)" % [action, actor._segment_duration])
		actor.free()

		# A late packet earns a buffer during travel. A completed fight must
		# not spend that old buffer slowing the single step onto the bag.
		actor = spawn_actor()
		for tile: int in range(1, 13):
			actor.apply_server_state(state(tile, 0, command, false), adapter)
			advance(actor, pace)
		advance(actor, 0.18 if command == 32 else 0.3)
		actor.apply_server_state(state(13, 0, command, false), adapter)
		expect(actor._jitter_allowance > 0.1, "late packets still buffer an active %s route" % action)
		dto = ActorReducer.apply_command(state(13, 0, command, false), 18)
		actor.apply_server_state(dto, adapter)
		advance(actor, 3.0)
		dto = ActorReducer.apply_command(dto, 19)
		dto = ActorReducer.apply_command(dto, command)
		actor.apply_server_state(dto, adapter)
		expect(actor._segment_duration <= pace * actor.arrival_margin + 0.005,
			"pre-fight network buffering does not slow the %s onto the bag (%.3f s)" % [action, actor._segment_duration])
		actor.free()

	# Even when the transition is folded into a step and the intermediate
	# combat flag is never drawn, retain the learned pace and haste.
	var actor := spawn_actor()
	actor._pace_histories[3] = PackedFloat32Array([0.105, 0.105, 0.105])
	actor.apply_server_state(state(1, 0, 32, true), adapter)
	advance(actor, 0.5)
	actor._jitter_allowance = 0.2
	var dto := ActorReducer.apply_command(state(1, 0, 32, true), 18)
	dto = ActorReducer.apply_command(dto, 32)
	dto = ActorReducer.apply_command(dto, 19)
	actor.apply_server_state(dto, adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.105),
		"coalesced combat transitions preserve the learned hasted pace")
	expect(actor._segment_duration <= 0.105 * actor.arrival_margin + 0.005,
		"a coalesced combat end clears the old buffer for a hasted bag step")
	actor.free()

func run() -> void:
	check_post_combat_movement()
	check_multicombat_idle()
	check_creature_arrival()
	check_damage_reactions()
	check_damage_feedback_wiring()
	check_post_combat_pace()
	for running: bool in [false, true]:
		var ordinary := spawn_actor()
		var pace := 0.2 if running else 0.6
		var lag := 0.0
		for tile: int in range(1, 61):
			ordinary.apply_server_state(state(tile, 0, 32 if running else 22, false), adapter)
			advance(ordinary, pace)
			lag = maxf(lag, ordinary.global_position.distance_to(ordinary.server_target))
		expect(lag < 0.5, "ordinary %s keeps a bounded movement buffer" % ("running" if running else "walking"))
		ordinary.free()

	# Current maps use one metre per tile. A hasted run sends ten tiles a
	# second, so the nominal nine-metre presentation limit must not accumulate
	# an ever-growing gap and trigger the eight-metre teleport safeguard.
	var actor := spawn_actor()
	actor._pace_histories[3] = PackedFloat32Array([0.1, 0.1, 0.1])
	var furthest_behind := 0.0
	var snaps := 0
	for tile: int in range(1, 301):
		var previous := actor.global_position
		actor.apply_server_state(state(tile, 0, 32, true), adapter)
		if actor.global_position.distance_to(previous) > 1.0:
			snaps += 1
		advance(actor, 0.1)
		furthest_behind = maxf(furthest_behind,
			actor.global_position.distance_to(actor.server_target))
	expect(snaps == 0, "a thirty-second hasted run never snaps to catch up")
	expect(furthest_behind < 1.5,
		"a hasted run stays within its small interpolation buffer (gap %.3f)" % furthest_behind)
	advance(actor, 1.5)
	expect(actor.global_position.is_equal_approx(actor.server_target),
		"stopping a hasted run settles on the authoritative destination")
	actor.free()

	# Once both gaits have observations, each keeps its own measured pace.
	actor = spawn_actor()
	actor._pace_histories[1] = PackedFloat32Array([0.22, 0.22, 0.22])
	actor._pace_histories[3] = PackedFloat32Array([0.105, 0.105, 0.105])
	actor.apply_server_state(state(1, 0, 32, true), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.105),
		"a measured hasted pace takes precedence over its estimated counterpart")
	advance(actor, 0.105)
	actor.apply_server_state(state(2, 0, 32, false), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.22),
		"an observed running history survives haste ending")
	actor.free()

	actor = spawn_actor()
	actor.apply_server_state(state(1, 0, 32, false), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.2),
		"the first running step starts at the running pace")
	actor.free()
	actor = spawn_actor()
	actor.apply_server_state(state(1, 0, 32, true), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.1),
		"the first hasted running step starts at half the running interval")
	actor.free()
	actor = spawn_actor()
	actor.apply_server_state(state(1, 0, 22, true), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.3),
		"a hasted walking start keeps its separate walking pace")
	actor.free()

	# Use a non-default measured pace: haste changes the known interval by
	# exactly half before its first packet gap has arrived to teach a history.
	actor = spawn_actor()
	actor._pace_histories[1] = PackedFloat32Array([0.24, 0.24, 0.24])
	actor.apply_server_state(state(1, 0, 32, false), adapter)
	advance(actor, 0.24)
	actor.apply_server_state(state(2, 0, 32, true), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.12),
		"activating haste immediately halves the measured running interval")
	actor.free()
	actor = spawn_actor()
	actor._pace_histories[3] = PackedFloat32Array([0.12, 0.12, 0.12])
	actor.apply_server_state(state(1, 0, 32, true), adapter)
	advance(actor, 0.12)
	actor.apply_server_state(state(2, 0, 32, false), adapter)
	expect(is_equal_approx(actor._smoothed_server_interval, 0.24),
		"expiring haste immediately restores the measured running interval")
	actor.free()

	# Alternating diagonal/straight steps must retain the same ground speed.
	actor = spawn_actor()
	actor._pace_histories[3] = PackedFloat32Array([0.1, 0.1, 0.1])
	var x := 0
	var y := 0
	var diagonal_gap := 0.0
	for step: int in range(200):
		x += 1
		var diagonal := step % 2 == 0
		if diagonal:
			y += 1
		actor.apply_server_state(state(x, y, 31 if diagonal else 32, true), adapter)
		advance(actor, 0.1 * (sqrt(2.0) if diagonal else 1.0))
		diagonal_gap = maxf(diagonal_gap, actor.global_position.distance_to(actor.server_target))
	expect(diagonal_gap < 1.5,
		"alternating hasted diagonal and straight steps keep a bounded gap (%.3f)" % diagonal_gap)
	actor.free()
	print("ACTOR MOVEMENT: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
