extends Node
## A short, deliberate walk to a quest speaker. Use an ordinary movement
## request followed by an ordinary conversation, never a scripted answer.
## The server decides where the path ends and checks the interaction again.

const HELP_ODO := 6100 # campaign_runtime.START
const Guiding := preload("res://src/world/campaign_guidance.gd")
const LANDING := 534
const WATCHPOST := 535
const GUIDE_PINS := {"watchpost": WATCHPOST, "signed_ashore": LANDING, "field_dispatch": MapMarker3D.DISPATCH_ID}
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
var _guide_action: Dictionary = {}
var _referral := {}
var story_contact: Callable


func _ready() -> void:
	cancel()
	walk = Network.move_to
	talk = Network.touch_actor
	Network.movement_requested.connect(func(_goal: Vector2i) -> void: cancel())
	Network.coordinate_route_cancelled.connect(cancel)
	Network.connection_state_changed.connect(func(_status: String) -> void: cancel())


static func _local_npc(id: int) -> bool:
	var npc: Dictionary = AppState.actors.get(id, {})
	return int(npc.get("kind", 0)) == 2 and AppState.actor_on_current_map(npc) \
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


## Both guides issue a pin for the current errand. Its speaker may be
## hidden behind the player's nameplate when a map walk ends. Use the
## actual pin and the local actor, never a name search or the NPC who
## commissioned a gathering job.
static func guide_action(guide: Dictionary) -> Dictionary:
	var kind: String = guide.get("tutorial", "")
	var step: String = guide.get("control", "")
	# A spell or summon may name a patrol outside the current shop.
	# Follow this leg before presenting the controls for the task itself.
	if kind in ["field_dispatch", "signed_ashore"] and guide.has("waypoint"):
		step = "world"
	elif kind == "field_dispatch" and step == "summoning" and guide.get("item") == "Otter" \
			and int(guide.get("target_actor", 0)) > 0:
		# Save the lifetime of a first call for the fight. Walk to the
		# marked animal first, then offer Summoning within reach.
		var destination: Dictionary = _pin(MapMarker3D.DISPATCH_ID, false)
		var prey: Dictionary = AppState.actors.get(int(guide.target_actor), {})
		if destination.is_empty() or _distance(prey if not prey.is_empty() else destination) <= 6:
			return {}
		step = "world"
	elif kind == "signed_ashore" and int(guide.get("target_actor", 0)) > 0:
		step = "dialogue"
	elif kind == "signed_ashore" and guide.get("key") in ["causeway_mid", "ferry_quay", "temple_door"]:
		step = "world"
	if kind not in ["watchpost", "signed_ashore", "field_dispatch"] or not guide.get("active", false) \
			or guide.get("paused", false) or guide.get("map") != AppState.current_map \
			or step not in ["world", "dialogue"]:
		return {}
	var marker: int = GUIDE_PINS[kind]
	# A private escort has its own field marker but no public island offers.
	var escort := kind == "field_dispatch" and step == "world" and str(guide.get("key", "")).begins_with("late_cart_")
	var pin := _pin(marker, escort)
	if pin.is_empty():
		return {}
	# The new guide and the marker can arrive on separate frames. Don't
	# borrow the previous step's walk while waiting for the matching pin.
	var target: Array = guide.get("target", [])
	if target.size() == 2 and (pin.get("x") != target[0] or pin.get("y") != target[1]):
		return {}
	var id := int(pin.get("actor_id", -1))
	if int(guide.get("target_actor", 0)) != maxi(0, id) and guide.has("target_actor"):
		return _show_map()
	if step == "dialogue" and _local_npc(id):
		if AppState.actors[id].name != guide.get("target_id"):
			return _show_map()
		var contact := _contact(id, guide.get("key", ""))
		if contact.kind != "map":
			return contact
	if target.size() != 2:
		return _show_map()
	if guide.has("door_id"):
		var door_id := int(guide.door_id)
		var door: Dictionary = AppState.map_objects.get(door_id, {})
		var distance := _distance(pin)
		if distance >= 0 and distance <= WALK and door.get("x") == pin.x and door.get("y") == pin.y \
				and int(door.get("kind", -1)) == EloriaProtocol.MAP_OBJECT_INTERACTIVE:
			if guide.get("waypoint") == "ferry":
				var tile := Vector2i(pin.x, pin.y)
				var passage := MapObject3D.Heraldry.sailing(str(pin.map_id), door_id, tile)
				if pin.map_id != "reedfall" or passage.get("region") != "greenlight":
					return _show_map()
				return {"kind":"ferry", "map":AppState.current_map, "key":guide.key, "tile":tile,
					"id":door_id, "label":"Board boat", "tip":"Walk aboard the free boat to Greenlight."}
			return _door(Vector2i(pin.x, pin.y), guide.key, door_id, guide.get("waypoint") == "leave")
	if step == "world" and (kind == "field_dispatch" or (kind == "signed_ashore" and guide.has("loot_bag"))):
		if guide.has("loot_bag") and AppState.ground_bag.get("open", false) \
				and AppState.ground_bag.get("bag_id") == guide.loot_bag:
			return {}
		var task := _field_target(guide, pin, id)
		if not task.is_empty():
			return task
	return _waypoint(marker, pin, str(guide.get("key", "")))


const WATCH_ACTIONS := {
	"Nell's satchel": {"id":55860, "label":"Search", "tip":"Look for clues in Nell's satchel."},
	"Relief cart": {"id":55866, "label":"Check cart", "tip":"Look behind the sacks for the driver."},
	"Road lantern": {"id":55867, "label":"Light lantern", "tip":"Show the driver the path to the post."},
}

## Identify a particular local drop or animal, never the nearest actor or
## bag by name. Walking to its marker carries no pending combat or loot.
static func _field_target(guide: Dictionary, pin: Dictionary, id: int) -> Dictionary:
	if id <= 0 and WATCH_ACTIONS.has(guide.get("target_id")):
		var site: Dictionary = WATCH_ACTIONS[guide.target_id]
		var bag: Dictionary = AppState.map_objects.get(site.id, {})
		# The guide can park the player two squares beside the object so
		# their character and the marker do not cover the clue.
		var distance := _distance(bag) if not bag.is_empty() else -1
		if distance >= 0 and distance <= 4 and bag.get("label") == guide.target_id \
				and bag.get("kind") == EloriaProtocol.MAP_OBJECT_INTERACTIVE and bag.y == pin.y \
				and absi(int(bag.x) - int(pin.x)) in [0, 2]:
			return {"kind":"search", "map":AppState.current_map, "key":guide.key, "id":site.id,
				"tile":Vector2i(bag.x, bag.y), "label":site.label, "tip":site.tip}
	if guide.has("loot_bag"):
		var bid := int(guide.loot_bag)
		var bag: Dictionary = AppState.ground_bags.get(bid, {})
		if id > 0 or guide.get("item") not in ["", "Raw Meat", "Wood Plank"] or bag.is_empty() or bag.x != pin.x or bag.y != pin.y:
			return {}
		var distance := _distance(bag)
		if distance < 0 or distance > WALK:
			return {}
		return {"kind":"bag", "map":AppState.current_map, "key":guide.key, "bag":bid,
			"tile":Vector2i(bag.x, bag.y), "label":"Open bag",
			"tip":"Approach the marked bag and open it. Choose what to take."}
	if not guide.has("quarry") or id <= 0 or id == AppState.local_actor_id:
		return {}
	var animal: Dictionary = AppState.actors.get(id, {})
	if int(animal.get("kind", 0)) != ReplicatedActor3D.CREATURE_ACTOR_KIND or not AppState.actor_on_current_map(animal) \
			or animal.get("name") != guide.quarry or not animal.has("x") or not animal.has("y") \
			or not animal.get("alive", true) or int(animal.get("health", 0)) <= 0:
		return {}
	if AppState.ranging_target == id:
		return {"kind":"hunt", "map":AppState.current_map, "key":guide.key, "actor":id,
			"name":guide.quarry, "shoot":false, "stop":true, "label":"Stop shooting",
			"tip":"Stop shooting this %s. Nearby attackers may still fight you." % guide.quarry}
	var distance := _distance(animal)
	if distance < 0:
		return {}
	if distance > 6:
		# A live quarry can leave its last reported tile while the player
		# is walking. Use its attached marker, even if we reached the old
		# pin. Approaching the animal still never queues an attack.
		return _waypoint(MapMarker3D.DISPATCH_ID, pin.merged({"x":animal.x, "y":animal.y}, true), guide.key)
	var verb := "Shoot" if guide.shoot else "Attack"
	var name := str(guide.quarry)
	if guide.get("key") in ["t10_2", "t35_3"]:
		# Both patrols ask for the companion's first strike. Prefer the
		# lesson Otter even when another member of the pack was called first.
		var chosen: Dictionary = {}
		for pet: Dictionary in AppState.companions.get("active", []):
			if not pet.here:
				continue
			if chosen.is_empty() or pet.species == "river_otter":
				chosen = pet
			if pet.species == "river_otter":
				break
		if chosen.is_empty():
			return {}
		return {"kind":"hunt", "map":AppState.current_map, "key":guide.key, "actor":id,
			"name":name, "shoot":false, "companion":int(chosen.id),
			"label":"Send " + (str(chosen.name) if str(chosen.name).length() <= 12 else "companion"),
			"tip":"Send %s to attack the marked %s first." % [chosen.name, name]}
	return {"kind":"hunt", "map":AppState.current_map, "key":guide.key, "actor":id,
		"name":name, "shoot":guide.shoot, "label":verb + (" " + name if name.length() <= 12 else ""),
		"tip":"%s the marked %s with your equipped weapon." % [verb, name]}


## A conversation ending in just Goodbye has no decision left to make.
## A blank list can still be waiting for its replies and must stay open.
static func farewell_only() -> bool:
	var replies: Array = AppState.npc_dialogue.get("options", [])
	return AppState.npc_dialogue.get("open", false) and replies.size() == 1 \
		and replies[0].get("response_id") == 900 and not AppState.npc_dialogue.has("comparison")


## Esc usually closes a conversation locally. A waiting escort partner
## also needs to withdraw consent at the server, even if the ready request
## is still in flight. These are the PAIR and CANCEL choices at Ilyon.
static func escort_speaker() -> int:
	if AppState.npc_dialogue.get("open", false):
		for row: Dictionary in AppState.npc_dialogue.get("options", []):
			if row.get("response_id") in [4498, 4499]:
				return int(row.get("actor_id", -1))
	return -1


static func _pin(marker: int, escort := false) -> Dictionary:
	if not AppState.authenticated or (not escort and not AppState.rumour_link.get("enabled", false)) \
			or (AppState.npc_dialogue.get("open", false) and not farewell_only()) or AppState.combat_state.get("active", false) \
			or AppState.trade.get("open", false) or AppState.storage.get("open", false):
		return {}
	var pin: Dictionary = AppState.map_markers.get(marker, {})
	if farewell_only() and pin.get("actor_id") == AppState.npc_dialogue.options[0].get("actor_id"):
		return {}
	return pin if pin.get("map_id") == EloriaProtocol.map_id_from_reference(AppState.current_map) else {}


static func _show_map() -> Dictionary:
	return {"kind":"map", "label":"View map", "tip":"Click the gold quest label to walk there."}


static func _door(tile: Vector2i, key: String, id: int, leaving: bool) -> Dictionary:
	return {"kind":"door", "map":AppState.current_map, "key":key, "tile":tile, "id":id, "exit":leaving,
		"label":"Go outside" if leaving else "Go inside", "tip":"Walk to the marked door and use it."}


## Only walk to a point the server is already showing on this map.
## A long walk has no queued interaction, even when the pin is an NPC.
static func _waypoint(marker: int, pin: Dictionary, key: String, door_at := Callable()) -> Dictionary:
	if not pin.has("x") or not pin.has("y"):
		return _show_map()
	var distance := _distance(pin)
	var tile := Vector2i(int(pin.x), int(pin.y))
	if door_at.is_valid() and distance >= 0 and distance <= WALK and int(pin.get("actor_id", -1)) <= 0:
		var door: Dictionary = door_at.call(tile)
		if not door.is_empty():
			return _door(tile, key, door.id, door.exit)
	if distance <= 0:
		return _show_map()
	var label := str(pin.get("label", ""))
	return {"kind":"travel", "marker":marker, "map":AppState.current_map, "key":key,
		"tile":tile, "pin_label":label, "pin_actor":int(pin.get("actor_id", -1)),
		"label":"Walk there", "tip":"Walk to the gold marker. Hold Shift to run.\n" + label}


static func campaign_action(snapshot: Dictionary, door_at := Callable()) -> Dictionary:
	if not AppState.authenticated or AppState.npc_dialogue.get("open", false) \
			or AppState.combat_state.get("active", false) or AppState.trade.get("open", false) \
			or AppState.storage.get("open", false) or snapshot.get("completed", false):
		return {}
	var choices := Guiding.navigation_targets(snapshot, AppState.current_map, true)
	if choices.is_empty():
		return {}
	if choices.size() > 1:
		return _show_map()
	var pin := choices[0]
	var at: Array = pin.get("tile", [])
	if at.size() != 2:
		return {}
	return _waypoint(-1, {"x":at[0], "y":at[1], "label":pin.get("label", "")},
		str([snapshot.get("run_id"), snapshot.get("key"), snapshot.get("stage")]), door_at)


## The story marker is absent during a riddle. A rumour, an earlier
## story or a nearby NPC with another errand cannot stand in for it.
static func story_action(title: String, door_at := Callable()) -> Dictionary:
	var pin := _pin(MapMarker3D.STORY_ID)
	var label := str(pin.get("label", ""))
	# questline_marker.pin also names the road or the exit on this leg.
	var crossing := label.begins_with("Road to ") and label.ends_with(" — " + title)
	if title.is_empty() or not (label == title or crossing or label == "Leave this building for " + title):
		return {}
	var action := _contact(int(pin.get("actor_id", -1)), title)
	if action.kind == "map":
		action = _waypoint(MapMarker3D.STORY_ID, pin, title, door_at)
	action.story = title
	return action


static func _contact(id: int, key: String) -> Dictionary:
	if not _local_npc(id):
		return _show_map()
	var npc: Dictionary = AppState.actors[id]
	var distance := _distance(npc)
	if distance < 0 or distance > WALK:
		return _show_map()
	var title := str(npc.name)
	var short: String = {"Gate Warden Ilyon":"Ilyon", "Ferryman Caldus":"Caldus"}.get(title, title.get_slice(" ", 0))
	var walking := distance > SPEAK
	return {"kind":"walk" if walking else "talk", "actor":id, "name":title,
		"key":key, "map":AppState.current_map,
		"label":("Walk to " if walking else "Talk to ") + short,
		"tip":("Walk to %s. Press Esc on the way to cancel the request to talk." if walking
			else "Open the conversation with %s.") % title}


func _current_action(action: Dictionary) -> Dictionary:
	if action.has("story"):
		return story_contact.call() if story_contact.is_valid() else {}
	return guide_action(AppState.lantern_tutorial)


func ask_guide(action: Dictionary, run := false) -> bool:
	if not action.has("actor") or _blocked() or action != _current_action(action):
		return false
	if action.kind == "walk":
		if not begin(action.actor, run):
			return false
		_guide_action = action
		return true
	cancel()
	return talk.call(action.actor) == OK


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
	# A personal NPC can stand on walkable ground. Use the server's
	# adjacent approach point, but keep following the actual speaker.
	var destination := goal
	var pin := _pin(MapMarker3D.DISPATCH_ID)
	var guide := AppState.lantern_tutorial
	if pin.get("actor_id") == id and guide.get("target_actor") == id and guide.get("target_id") == npc.name \
			and guide.get("tutorial") == "field_dispatch" and guide.get("control") == "dialogue" \
			and guide.get("map") == AppState.current_map and pin.has("x") and pin.has("y"):
		var point := Vector2i(pin.x, pin.y)
		var target: Array = guide.get("target", [])
		var gap := (point - goal).abs()
		if target.size() == 2 and point == Vector2i(target[0], target[1]) and maxi(gap.x, gap.y) <= 2:
			destination = point
	# The movement signal cancels any older destination. Arm only after
	# this request succeeds, and never retry automatically.
	if walk.call(destination, run) != OK:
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


## A referral can originate outside Nash's visibility radius. Bind the
## trip to his actual server pin, then wait for the matching local NPC.
func visit_beacon(pin: Dictionary, move: Callable) -> bool:
	if _blocked() or pin != _pin(MapMarker3D.TRAINING_ID) or int(pin.get("actor_id", -1)) <= 0 \
			or not pin.has("x") or not pin.has("y") or _distance(pin) < 0:
		return false
	cancel()
	var tile := Vector2i(pin.x, pin.y)
	if _distance(pin) > SPEAK and move.call(tile, true) != OK:
		return false
	_referral = pin.duplicate()
	_map = AppState.current_map
	_tile = tile
	_name = "Nash"
	speaker = int(pin.actor_id)
	_closest = _distance(pin)
	_deadline = Time.get_ticks_msec() + TIMEOUT_MSEC
	set_process(true)
	set_process_input(true)
	return true


func cancel() -> void:
	_guide_action = {}
	_referral = {}
	speaker = -1
	set_process(false)
	set_process_input(false)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton
			and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		cancel()


func _process(_delta: float) -> void:
	if not _referral.is_empty():
		var gap := _distance(_referral)
		if _blocked() or _map != AppState.current_map or gap < 0 or gap > _closest + 4 \
				or _referral != _pin(MapMarker3D.TRAINING_ID):
			cancel()
			return
		if gap < _closest:
			_closest = gap
			_deadline = Time.get_ticks_msec() + TIMEOUT_MSEC
		if gap > SPEAK and Time.get_ticks_msec() <= _deadline:
			return
	if _map != AppState.current_map or not _local_npc(speaker) or not _has_business(speaker) or _blocked():
		cancel()
		return
	if not _guide_action.is_empty():
		var live := _current_action(_guide_action)
		if live.get("actor") != speaker or live.get("key") != _guide_action.key:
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
