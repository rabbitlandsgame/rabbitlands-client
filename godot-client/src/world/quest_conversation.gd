extends Node
## A short, deliberate walk to a quest speaker. Use an ordinary movement
## request followed by an ordinary conversation, never a scripted answer.
## The server decides where the path ends and checks the interaction again.

const HELP_ODO := 6100 # campaign_runtime.START
const SPEAK := 4
const WALK := 18
const TIMEOUT_MSEC := 18000

var walk: Callable
var talk: Callable
var locked: Callable
var speaker := -1
var _name := ""
var _tile: Vector2i
var _map := ""
var _closest := 0
var _deadline := 0


func _ready() -> void:
	cancel()
	walk = Network.move_to
	talk = Network.touch_actor
	Network.movement_requested.connect(func(_goal: Vector2i) -> void: cancel())
	Network.coordinate_route_cancelled.connect(cancel)
	Network.connection_state_changed.connect(func(_status: String) -> void: cancel())


static func _local_npc(id: int) -> bool:
	var npc: Dictionary = AppState.actors.get(id, {})
	return int(npc.get("kind", 0)) == 2 and not int(npc.get("map_handle", 0)) \
		and npc.has("x") and npc.has("y") and not str(npc.get("name", "")).is_empty()


static func _distance(npc: Dictionary) -> int:
	var player: Dictionary = AppState.actors.get(AppState.local_actor_id, {})
	if not player.has("x") or not player.has("y"):
		return -1
	return maxi(absi(int(npc.x) - int(player.x)), absi(int(npc.y) - int(player.y)))


static func _has_business(id: int) -> bool:
	if AppState.quest_offer_actors.has(id) or AppState.quest_handin_actors.has(id):
		return true
	for pin: int in MapMarker3D.QUEST_PINS:
		if int(AppState.map_markers.get(pin, {}).get("actor_id", -1)) == id:
			return true
	return false


## A bare campaign offer is local to one of the three landing contacts.
## Never substitute a remote copy or a player with a similar name.
static func landing_contact() -> int:
	for id: int in AppState.actors:
		var npc: Dictionary = AppState.actors[id]
		if npc.get("name", "") not in ["Hemmen", "Gate Warden Ilyon", "Ferryman Caldus"]:
			continue
		if _local_npc(id):
			var distance := _distance(npc)
			if distance >= 0 and distance <= SPEAK:
				return id
	return -1


func ask_about_landing(id: int) -> bool:
	if id < 0 or _blocked() or landing_contact() != id:
		return false
	cancel()
	return talk.call(id) == OK


## The invitation offers a walk only while the actual giver is nearby.
static func nash_on_plaza() -> int:
	if AppState.skill_training.get("opening", {}).get("status") == "offered":
		for id: int in AppState.quest_offer_actors:
			if _local_npc(id) and AppState.actors[id].name == "Nash":
				var distance := _distance(AppState.actors[id])
				if distance > SPEAK and distance <= WALK:
					return id
	return -1


func _blocked() -> bool:
	return not AppState.authenticated or not AppState.rumour_link.get("enabled", false) \
		or not AppState.pending_spell_target.is_empty() or not Network.magic_pending.is_empty() \
		or AppState.combat_state.get("active", false) or AppState.death.get("dead", false) \
		or AppState.trade.get("open", false) or AppState.storage.get("open", false) \
		or AppState.npc_dialogue.get("open", false) or (locked.is_valid() and locked.call())


func begin(id: int, run := false) -> bool:
	cancel()
	if not _local_npc(id) or not _has_business(id) or _blocked():
		return false
	var npc: Dictionary = AppState.actors[id]
	var distance := _distance(npc)
	if distance <= SPEAK or distance > WALK:
		return false
	var goal := Vector2i(int(npc.x), int(npc.y))
	# The movement signal cancels any older destination. Arm only after
	# this request succeeds, and never retry automatically.
	if walk.call(goal, run) != OK:
		return false
	speaker = id
	_name = str(npc.name)
	_tile = goal
	_map = AppState.current_map
	_closest = distance
	_deadline = Time.get_ticks_msec() + TIMEOUT_MSEC
	set_process(true)
	set_process_input(true)
	return true


func cancel() -> void:
	speaker = -1
	set_process(false)
	set_process_input(false)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton
			and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		cancel()


func _process(_delta: float) -> void:
	if _map != AppState.current_map or not _local_npc(speaker) or not _has_business(speaker) or _blocked():
		cancel()
		return
	var npc: Dictionary = AppState.actors[speaker]
	var distance := _distance(npc)
	if _name != npc.name or _tile != Vector2i(int(npc.x), int(npc.y)) or distance < 0 or distance > _closest + 4:
		cancel()
	elif Time.get_ticks_msec() > _deadline:
		cancel()
		AppState.append_local_message("Could not reach %s. Walk closer to speak." % _name)
	elif distance <= SPEAK:
		var arrived := speaker
		cancel()
		if talk.call(arrived) != OK:
			AppState.append_local_message("Could not speak to %s. Try again." % _name)
	else:
		_closest = mini(_closest, distance)
