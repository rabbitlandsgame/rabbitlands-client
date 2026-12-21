extends Node
## Optional private additions. Only listen when this build carries the extended set.
const Mix := preload("res://src/audio/audio_mix.gd")
const BEDS := {
	"inn": "taproom_air", "shop": "market_air", "woodland_day": "woods_day",
	"delta_day": "reed_marsh", "snow_day": "snow_ridge", "steppe_day": "steppe_breeze",
	"coast_day": "rock_surf", "wild_night": "wild_dark", "fire_dungeon": "fire_depths",
	"mystic_cave": "vault_resonance", "cave": "mine_air", "barrow": "barrow_air",
	"temple": "temple_air", "ancient_temple": "temple_air",
}
const SPELLS := {
	0:"venom_hit", 1:"heal_land", 2:"heat_hit", 3:"ward_on", 4:"heal_land",
	5:"ward_break", 6:"veil_fall", 9:"heal_land", 10:"drain_pull", 12:"heal_land",
	18:"blink_arrive", 74:"ward_on", 75:"ward_on", 76:"ward_on", 77:"ward_on",
	78:"ward_on", 79:"ward_break", 80:"ward_on", 83:"magic_impact", 84:"frost_hit",
	85:"radiant_hit", 86:"drain_pull",
}
const ANIMALS := {
	"crowned moss bear":"crown_roar", "wolf":"wolf_alert", "hound":"wolf_alert",
	"boar":"boar_rush", "bear":"bear_challenge", "stag":"stag_alarm", "crab":"shell_attack",
	"beetle":"shell_attack", "scorpion":"shell_attack", "owl":"wing_lift", "heron":"wing_lift",
	"moth":"wing_lift", "golem":"golem_move",
}
const EVENT_PHASES := {
	"The Turning Ways|Deep Ways":"drop_lever",
	"Road of Lanterns|Escort":"caravan_start", "Resonant Bloom|Bloom":"bloom_wake",
	"Vault of Burdens|Extraction":"vault_timer", "The Breaking Sky|Prepare":"sky_warning",
	"Many Roads Fair|Opening":"fair_start", "The Crowned Menace|Apex":"crown_roar",
}
const CRAFT := {"tailoring":"tailor_pull", "potion":"potion_cork", "alchemy":"alchemy_react",
	"engineering":"gear_lock", "crafting":"craft_jewel", "summoning":"craft_summon"}
const WELLS := ["Cool water restores 5 food; the well can be used every five minutes.",
	"The spring is warm and mineral; it restores you.", "Cold water from the garden well.",
	"Rainwater from the cistern."]

var host: Node
var state: Node
var preview := ""
var _players: Dictionary = {}
var _levels: Dictionary = {}
var _last: Dictionary = {}
var _skills: Dictionary = {}
var _edges: Dictionary = {}
var _map := ""
var _generation := 0
var _update := 0.0
var _detail := 0.0
var _bed := ""
var _weather := ""
var _shot_at := -10000
var _suppress_pickup := -1
var _pickup_due := -1
var _pickup := ""
var _release_at := -1
var _shot_target := -1

func _ready() -> void:
	host = get_parent()
	state = get_node("/root/AppState")
	state.state_changed.connect(_changed)
	state.quest_started.connect(func(_title: String) -> void: cue("quest_take"))
	state.missile_fired.connect(_shot)
	state.ground_missile_fired.connect(_shot)
	state.magic_state_received.connect(_magic)
	state.gameplay_message.connect(_message)
	var path := "res://data/manufacturing/recipes.json"
	if FileAccess.file_exists(path):
		var recipes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for row: Dictionary in recipes.get("recipes", []):
			_skills[row.output] = row.skill

func cue(key: String, cooldown := 280, gain := 0.8) -> void:
	if key.is_empty() or not host.enabled:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last.get(key, -100000)) < cooldown:
		return
	_last[key] = now
	host.play(key, 1.0, gain)

func _later(key: String, delay: float) -> void:
	var ticket := _generation
	await get_tree().create_timer(clampf(delay, 0.0, 5.0)).timeout
	if ticket == _generation and is_inside_tree():
		cue(key, 180)

func _shot(row: Dictionary) -> void:
	if int(row.get("source_actor_id", -1)) != state.local_actor_id:
		return
	cue("bow_release", 120)
	if int(row.get("target_actor_id", -1)) >= 0:
		_shot_target = int(row.target_actor_id)
		_shot_at = Time.get_ticks_msec()
		_later("arrow_land", 0.32)

func is_arrow() -> bool:
	return Time.get_ticks_msec() - _shot_at < 600 and state.combat_state.get("target_id") == _shot_target

func _magic(row: Dictionary) -> void:
	if row.get("kind") in ["spell_impact", "burst"]:
		spell(row)

func spell(row: Dictionary) -> bool:
	var key := str(SPELLS.get(int(row.get("effect", -1)), ""))
	if key.is_empty() or not host._streams.has(key):
		return false
	if state.local_actor_id in [row.get("actor_id"), row.get("target_id")]:
		_later(key, float(row.get("release_delay", 0.0)) + float(row.get("flight_duration", 0.0)))
	return true

static func harvest_key(resource: String) -> String:
	match resource.to_lower():
		"copper", "iron ore", "slate", "sulfur", "silver", "coal", "flint", "bog iron", "salt":
			return "mine_strike"
		"crystal", "ember crystal", "geode", "quartz", "stormglass":
			return "ore_crystal"
		"reed", "kelp", "lotus", "pearl", "shell", "watercress":
			return "gather_wet"
	return "harvest_gather"

func pickup(harvesting: bool) -> void:
	# The inventory packet can precede the receipt for a batch or a rare find.
	if Time.get_ticks_msec() < _suppress_pickup:
		return
	_pickup = harvest_key(str(state.harvest.get("resource", ""))) if harvesting else "item_pickup"
	if not host._streams.has(_pickup):
		_pickup = "harvest_gather" if harvesting else "item_pickup"
	_pickup_due = Time.get_ticks_msec() + 160

func _reward(key: String) -> void:
	_pickup_due = -1
	_suppress_pickup = Time.get_ticks_msec() + 260
	cue(key)

func _edge(key: String, value: Variant) -> bool:
	if _edges.get(key) == value:
		return false
	_edges[key] = value
	return true

func _mix(row: Dictionary) -> void:
	if not _edge("mix", [row.get("running"), row.get("output"), row.get("made"), row.get("spoiled")]):
		return
	if row.get("running", false) or row.get("interrupted", false):
		return
	if not str(row.get("spoiled", "")).is_empty():
		cue("craft_fail")
	elif int(row.get("made", 0)) > 0:
		var item := str(row.get("output", ""))
		var skill := str(_skills.get(item, ""))
		var sound := str(CRAFT.get(skill, "craft_finish"))
		if item.to_lower().ends_with(" bar") or item.to_lower().ends_with(" ingot"):
			sound = "smelt_quench"
		elif skill == "manufacturing" and _contains(item.to_lower(), ["sword", "armor", "shield", "helm", "axe", "mail", "dagger", "blade"]):
			sound = "hammer_shape"
		_reward(sound)

static func _contains(value: String, fragments: Array) -> bool:
	for part: String in fragments:
		if value.contains(part):
			return true
	return false

func _combat(row: Dictionary) -> void:
	if not row.get("active", false):
		_edges.erase("target")
		_edges.erase("low")
		return
	var target := str(row.get("target_name", "")).to_lower()
	if _edge("target", row.get("target_id", -1)):
		for part: String in ANIMALS:
			if part in target:
				cue(ANIMALS[part], 6500)
				break
	var hp := int(row.get("player_health", 0))
	var low := hp > 0 and hp * 5 <= int(row.get("player_max_health", 0))
	if _edge("low", low) and low:
		cue("hurt_low", 12000)

func _changed(path: StringName) -> void:
	match path:
		&"map":
			var current := str(state.current_map).get_file().get_basename().to_lower()
			if current != _map:
				_generation += 1
				_pickup_due = -1
				_release_at = -1
				if not _map.is_empty() and current.ends_with("_secrets"):
					cue("secret_found")
				_map = current
				_shot_at = -10000
				_edges.erase("event")
				_edges.erase("target")
				_edges.erase("wave")
				_update = 0
		&"spells":
			var result: Dictionary = state.last_spell_result
			if _edge("blink", result) and result.get("status") == 1 and result.get("spell_id") == 5:
				cue("blink_arrive")
		&"storage":
			if _edge("storage", state.storage.get("open", false)) and _edges.storage:
				cue("storage_open")
		&"death":
			var dead := bool(state.death.get("dead", false))
			var was_dead := bool(_edges.get("dead", false))
			if _edge("dead", dead) and (dead or was_dead):
				cue("downed" if dead else "return_play")
		&"mix_state":
			_mix(state.mix_state)
		&"combat_state":
			_combat(state.combat_state)
		&"trade":
			var ready := int(state.trade.get("own_accepts", 0)) == 2 and int(state.trade.get("other_accepts", 0)) == 2
			if not state.trade.get("open", false) and _edges.get("trade", false):
				_reward("trade_seal")
			_edges.trade = ready
		&"gauntlet_ready":
			if _edge("ready", state.gauntlet_ready.get("can_start", false)) and _edges.ready:
				cue("gauntlet_ready")
		&"gauntlet_progress":
			var run: Dictionary = state.gauntlet_progress
			_release_at = -1
			if run.get("phase") == "fighting":
				if _edge("wave", [run.run_id, run.wave, run.get("arrival_serial", 0)]):
					cue("wave_start", 1500)
				if run.get("release_remaining_ms") != null:
					_release_at = Time.get_ticks_msec() + int(run.release_remaining_ms)
		&"special_events":
			_local_event()
		&"connection":
			if state.connection_state == "disconnected":
				_edges.clear()
				_map = ""
				_last.clear()
				stop()

func _local_event() -> void:
	var lines: Array = state.special_events
	if lines.size() < 2:
		_edges.erase("event")
		return
	var parts := str(lines[1]).split(" | ")
	if parts.size() == 2 and parts[0] == _map:
		var phase := str(lines[0]) + "|" + parts[1]
		if _edge("event", phase):
			cue(EVENT_PHASES.get(phase, ""), 6500)

# Raw server receipts share channel 0 with name-prefixed local chat.
# Match the receipt at the start of the line. Do not store any message.
func _message(channel: int, text: String) -> void:
	if channel == 1:
		cue("mail_notice", 4000, 0.45)
		return
	if channel not in [0, 3]:
		return
	if text.begins_with("From the cache: "):
		_reward("cache_open")
	elif text.begins_with("You found a ") and text.ends_with(" while harvesting!"):
		_reward("rare_find")
	elif text.begins_with("You bought ") or text.begins_with("You sold "):
		_reward("trade_seal")
	elif text.begins_with("You used ") and " and summoned " in text:
		cue("summon_enter")
	elif text.begins_with("You used ") and ":" in text:
		cue("potion_drink")
	elif text in WELLS:
		cue("water_fill")
	elif text == "The waystone takes you home.":
		cue("waystone_travel")
	elif text == "The gate gives, and you step through.":
		cue("gate_pass")
	elif text.begins_with("You must wait ") or text.begins_with("You cannot ") or text.begins_with("Make room "):
		cue("ui_denied", 1000)

func _area() -> String:
	var program := str(host._requested_music).trim_prefix("@").get_slice("|", 0)
	var player: Dictionary = state.actors.get(state.local_actor_id, {})
	var tile := Vector2i(int(player.get("x", -1)), int(player.get("y", -1)))
	if _map == "landfall_town":
		if program == "shop" and Rect2i(210, 20, 13, 9).has_point(tile):
			return "forge_air"
	if _map == "four-gates-mirrorsmith-forge" and program == "shop":
		return "forge_air"
	# The Landing Register is at (124,228) and the Unlit Boat entrance at (107,250).
	# Limit the harbor bed to the settlement instead of the entire 564-tile region.
	if _map == "landfall" and program in ["hamlet_day", "town_night"]:
		if tile.distance_to(Vector2i(118, 236)) < 64.0:
			return "harbor_water"
	if _map in ["crownwater", "westhaven"] and program == "town_night":
		return "rock_surf"
	return BEDS.get(program, "")

func _refresh() -> void:
	_bed = _area() if state.authenticated else ""
	_weather = ""
	if state.authenticated and host._outside:
		var kind := str(state.weather_state.get("name", "")).to_lower().replace(" ", "_")
		_weather = {"ashfall":"ash_drift", "sandstorm":"sand_gusts",
			"thunderstorm":"thunder_rain"}.get(kind, "")
		if int(state.weather.get("kind", 0)) == 2:
			_weather = "thunder_rain"
	var wanted: Array = [preview] if not preview.is_empty() else [_bed, _weather]
	for key: String in wanted:
		if key.is_empty() or _players.has(key) or not host._streams.has(key):
			continue
		var player := AudioStreamPlayer.new()
		player.bus = Mix.CATEGORIES.ambience.bus
		player.stream = AmbientAudioBinder._looping(host._streams[key])
		player.volume_db = -80.0
		add_child(player)
		player.play()
		_players[key] = player
		_levels[key] = 0.0

func storm_mix() -> float:
	return float(_levels.get("thunder_rain", 0.0))

func audition(key: String) -> void:
	preview = key
	_update = 0.0

func stop() -> void:
	_generation += 1
	_pickup_due = -1
	_release_at = -1
	preview = ""
	for player: AudioStreamPlayer in _players.values():
		player.stop()
		player.queue_free()
	_levels.clear()
	_players.clear()
	_update = 0.0

func _process(delta: float) -> void:
	if not host.enabled:
		return
	var now := Time.get_ticks_msec()
	if _pickup_due >= 0 and now >= _pickup_due:
		_pickup_due = -1
		cue(_pickup, 100, 1.0)
	if _release_at >= 0 and _release_at - now <= 5000:
		if _release_at > now:
			cue("timer_low", 12000)
		_release_at = -1
	_update -= delta
	if _update <= 0:
		_update = 0.3
		_refresh()
	_detail -= delta
	if _detail <= 0:
		_detail = randf_range(18, 46)
		if preview.is_empty():
			if _bed in ["harbor_water", "rock_surf"]:
				cue("harbor_gull", 16000, 0.42)
			elif _bed in ["vault_resonance", "mine_air"]:
				cue("mine_drop", 16000, 0.47)
	for key: String in _players.keys():
		var desired := 0.0
		if not preview.is_empty():
			desired = 1.0 if key == preview else 0.0
		elif key == _weather:
			desired = 1.0
		elif key == _bed:
			desired = 0.85 if _weather.is_empty() else 0.32
		var level := move_toward(float(_levels[key]), desired, delta * 1.4)
		var player: AudioStreamPlayer = _players[key]
		_levels[key] = level
		player.volume_db = linear_to_db(maxf(0.0001, level))
		if level == 0.0 and desired == 0.0:
			player.stop()
			player.queue_free()
			_players.erase(key)
			_levels.erase(key)
