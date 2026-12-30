extends Node
## Plays Eloria's sounds in answer to what the server said happened.
##
## The client had no audio at all. Everything here is triggered by an
## authoritative event - a harvest the server started, an item it put in the
## backpack, a combat outcome it reported, an effect it announced - or by the
## player's own click on a control. Nothing is played on a guess, and nothing
## is played twice for one event: a repeated snapshot that says the same thing
## is not a new event.
##
## Recorded effects and music retain their source licenses and credits in
## assets/audio/CREDITS.txt. build_native_sounds.py converts retained originals.
##
## The script declares no `class_name`: a global class is parsed before the
## autoload singletons are registered, and this reads `AppState` directly.

const AudioMix := preload("res://src/audio/audio_mix.gd")
const MusicProgramPlayer := preload("res://src/audio/music_program_player.gd")
const Jukebox := preload("res://src/audio/jukebox.gd")
signal music_changed(title: String, creator: String)
const GAMEPLAY_AUDIO := "res://data/gameplay_audio.json"
const CATALOG_PATH := "res://assets/audio/catalog.json"
const AUDIO_DIRECTORY := "res://assets/audio/"
## Enough voices for a busy moment without letting one event drown the rest.
const VOICE_COUNT := 8
## The floor between two steps. The server can restate several movement
## commands in one frame; that is one step, not four.
const STEP_INTERVAL_MSEC := 280
const FOOTSTEP_GAIN := 0.32
const FOOTSTEP_VARIANTS := 3
## Continuous rain sits below a gathering cue at the default bus levels.
## Scale the ramp with the ceiling so a storm still takes ~1.4 s to fade.
const RAIN_GAIN := 0.4
const RAIN_FADE_RATE := RAIN_GAIN * 0.7

var soundscape: Node
var _review_panel: Window
var _review_rows: Array = []
var _groups: Dictionary = {}
var _outside := false
var _review_effects: Array[String] = []
var _review_programs: Array[String] = []

var enabled := true:
	set(value):
		enabled = value
		_update_master()
		if not value:
			stop_all(false)
		elif jukebox != null:
			jukebox.set_available(true)
var volume_linear := AudioMix.MASTER_DEFAULT:
	set(value):
		volume_linear = clampf(value, 0.0, 1.0)
		_update_master()

var category_volumes: Dictionary = {}

## The world supplies the surface at the authoritative tile, independent of
## actor presentation updates (which are coalesced until the end of a frame).
var surface_at_tile: Callable

var _streams: Dictionary = {}
var _music_streams: Dictionary = {}
var _music_player: AudioStreamPlayer = null
var _music_track := ""
## Keep the server's latest choice while muted, so enabling audio resumes it.
var _requested_music := ""
var _program_player: Node
var jukebox: Node
var _music_entries: Array = []
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
## What the last authoritative snapshot said, so a restatement is not an event.
var _harvesting := false
var _combat_event := -1
var _last_block := false
var _inventory_totals: Dictionary = {}
## Where the server last said the player was standing, so a step is heard when
## the tile changes rather than on every actor packet.
var _local_tile := Vector2i.ZERO
var _has_local_tile := false
var _last_step_msec := -STEP_INTERVAL_MSEC
var _step_actor_id := -1
var _last_step_variant := -1
var _step_random := RandomNumberGenerator.new()
var _rain_player: AudioStreamPlayer
var _rain_amount := 0.0
var _rain_gain := 0.0

func _ready() -> void:
	name = "AudioDirector"
	AudioMix.ensure_buses()
	_update_master()
	for category: String in AudioMix.CATEGORIES:
		set_category_volume(category, float(AudioMix.CATEGORIES[category].volume))
	_step_random.randomize()
	_load_catalog()
	_program_player = MusicProgramPlayer.new()
	add_child(_program_player)
	_program_player.configure(_music_entries)
	_load_gameplay_audio()
	set_process_input(not (_review_effects.is_empty() and _review_programs.is_empty()))
	_program_player.track_changed.connect(func(title: String, creator: String) -> void:
		music_changed.emit(title, creator))
	jukebox = Jukebox.new()
	add_child(jukebox)
	jukebox.configure(_music_entries, _program_player)
	jukebox.game_playback = _play_game_music
	jukebox.personal_playback = _stop_legacy_music
	jukebox.playback_track = current_music
	jukebox.pause_playback = _pause_legacy_music
	jukebox.music_volume_requested.connect(func(value: float) -> void: set_category_volume("music", value))
	jukebox.update_music_volume(float(category_volumes.get("music", 0.55)))
	AppState.sound_requested.connect(_on_sound_requested)
	AppState.music_requested.connect(_on_music_requested)
	for index: int in range(VOICE_COUNT):
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % index
		add_child(player)
		_voices.append(player)
	AppState.state_changed.connect(_on_state_changed)
	AppState.special_effect_requested.connect(_on_special_effect)

func _update_master() -> void:
	AudioMix.ensure_buses()
	AudioMix.set_volume(AudioMix.MASTER_BUS, volume_linear if enabled else 0.0)

func set_category_volume(category: String, value: float) -> void:
	if not AudioMix.CATEGORIES.has(category):
		return
	category_volumes[category] = clampf(value, 0.0, 1.0)
	AudioMix.set_volume(AudioMix.CATEGORIES[category].bus, category_volumes[category])
	if category == "music" and jukebox != null:
		jukebox.update_music_volume(float(category_volumes[category]))

## The shown precipitation already follows the server's weather transition.
## The caller supplies an empty look indoors or outside an authenticated game.
## Particle visibility is a graphics choice and does not mute the weather.
func set_weather(look: Dictionary) -> void:
	_outside = not look.is_empty()
	_rain_amount = clampf(float(look.get("precipitation", 0.0)), 0.0, 1.0) \
		if int(look.get("fall", 0)) == 1 else 0.0

func _process(delta: float) -> void:
	var rain := _rain_amount * RAIN_GAIN
	if soundscape != null:
		rain *= 1.0 - float(soundscape.storm_mix())
	_rain_gain = move_toward(_rain_gain, rain if enabled else 0.0,
		delta * RAIN_FADE_RATE)
	if _rain_gain <= 0.0:
		if _rain_player != null:
			_rain_player.stop()
		return
	if _rain_player == null:
		if not _streams.has("rain"):
			return
		_rain_player = AudioStreamPlayer.new()
		_rain_player.name = "RainAmbience"
		_rain_player.bus = AudioMix.CATEGORIES.ambience.bus
		_rain_player.stream = AmbientAudioBinder._looping(_streams["rain"] as AudioStream)
		add_child(_rain_player)
	_rain_player.volume_db = linear_to_db(_rain_gain)
	if not _rain_player.playing:
		_rain_player.play()

## The sounds this client knows about, by name.
func sound_names() -> Array[String]:
	var names: Array[String] = []
	for key: Variant in _streams:
		names.append(str(key))
	names.sort()
	return names

## Plays one sound by name. Returns false when audio is off or the name is not
## in the catalog, so a caller can be tested without listening.
func play(name: String, pitch := 1.0, gain := 1.0) -> bool:
	if not enabled or not _streams.has(name):
		return false
	var mixed_gain: float = gain * (FOOTSTEP_GAIN if name.begins_with("footstep") else 1.0)
	return _play_voice(_streams[name], cue_bus(name), pitch, mixed_gain)

func cue_bus(key: String) -> StringName:
	match _groups.get(key, ""):
		"Ambience", "Weather", "Wildlife":
			return AudioMix.CATEGORIES.ambience.bus
		"Movement":
			return AudioMix.CATEGORIES.footsteps.bus
		"Interface":
			return AudioMix.CATEGORIES.interface.bus
		"Combat", "Magic":
			return AudioMix.CATEGORIES.combat.bus
	return AudioMix.bus_for_sound(key)

## Synthesized instruments use the same voice pool, category and mute
## controls as the other things the player can interact with in the world.
func play_activity(stream: AudioStream, pitch: float, gain: float) -> bool:
	if not enabled or stream == null:
		return false
	return _play_voice(stream, AudioMix.CATEGORIES.activity.bus, pitch, gain)

func _play_voice(stream: AudioStream, bus: StringName, pitch: float, gain: float) -> bool:
	var player: AudioStreamPlayer = _voices[_next_voice]
	_next_voice = (_next_voice + 1) % _voices.size()
	player.stream = stream
	player.set_meta("gain", gain)
	player.bus = bus
	player.volume_db = linear_to_db(maxf(0.0001, gain))
	player.pitch_scale = pitch
	player.play()
	return true

## The music beds this client knows about, by name.
func music_names() -> Array[String]:
	var names: Array[String] = []
	for entry: Dictionary in _music_entries:
		names.append(str(entry.name))
	names.sort()
	return names

## What is playing under the map, or "" for silence.
func current_music() -> String:
	if _program_player != null and not str(_program_player.current_track()).is_empty():
		return str(_program_player.current_track())
	return _music_track

## Remember the server's music even while personal playback overrides it.
## Return whether audio is enabled and the server request is understood.
func play_music(track: String) -> bool:
	_requested_music = track
	if jukebox == null:
		return false
	jukebox.request_game(track)
	return enabled and (track.trim_prefix("@").get_slice("|", 0) in _program_player.programs \
		if track.begins_with("@") else _music_streams.has(track))

func _stop_legacy_music() -> void:
	if _music_player != null:
		_music_player.stop()
	_music_track = ""

func _pause_legacy_music(value: bool) -> void:
	if _music_player != null:
		_music_player.stream_paused = value

func _play_game_music(track: String) -> bool:
	if track.begins_with("@"):
		if _music_player != null:
			_music_player.stop()
		_music_track = ""
		return bool(_program_player.request(track)) if enabled and _program_player != null else false
	if _program_player != null:
		_program_player.stop()
	if track == _music_track and _music_player != null and _music_player.playing:
		return not track.is_empty()
	_music_track = ""
	if _music_player != null:
		_music_player.stop()
	if track.is_empty() or not enabled:
		return false
	if not _music_streams.has(track):
		return false
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.name = "Music"
		_music_player.bus = AudioMix.CATEGORIES.music.bus
		add_child(_music_player)
	_music_player.stream = _music_streams[track] as AudioStream
	_music_player.stream_paused = false
	_music_player.volume_db = 0.0
	_music_player.play()
	_music_track = track
	music_changed.emit(track.capitalize(), "")
	return true

func stop_all(clear_music_request := true) -> void:
	if _review_panel != null and _review_panel.visible:
		_review_panel.dismiss()
	if soundscape != null:
		soundscape.stop()
	_rain_amount = 0.0
	_rain_gain = 0.0
	if _rain_player != null:
		_rain_player.stop()
	if _program_player != null:
		_program_player.stop()
	if jukebox != null:
		if clear_music_request:
			jukebox.disconnect_session()
		else:
			jukebox.set_available(false)
	for player: AudioStreamPlayer in _voices:
		player.stop()
	if _music_player != null:
		_music_player.stop()
	_music_track = ""
	if clear_music_request:
		_requested_music = ""
	music_changed.emit("", "")
	if jukebox != null:
		jukebox.changed.emit()

## True while any voice is sounding. Used by the tests rather than by the game.
func is_playing() -> bool:
	for player: AudioStreamPlayer in _voices:
		if player.playing:
			return true
	return false

# Optional core-only cues. Preserve the public catalog for personal playback and fallback.
func _load_gameplay_audio() -> void:
	if not FileAccess.file_exists(GAMEPLAY_AUDIO):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(GAMEPLAY_AUDIO))
	if not data is Dictionary or data.get("schema") != 1 or not data.get("cues") is Array:
		return
	for row: Variant in data.cues:
		if not row is Dictionary:
			continue
		var target := str(row.get("target", ""))
		var kind := str(row.get("kind", ""))
		var ext := ".wav" if kind == "effect" else ".ogg"
		var path := "gameplay/rlgame_" + kind + "_" + target + ext
		if row.get("file") != path or not target.is_valid_identifier():
			continue
		if kind == "effect" and (_streams.has(target) or target == "harbor_bell" or not str(row.get("group", "")).is_empty()):
			var stream := load(AUDIO_DIRECTORY + path) as AudioStreamWAV
			if stream != null:
				_streams[target] = stream
				if not str(row.get("group", "")).is_empty():
					_groups[target] = row.group
				if data.get("review") == true:
					_review_effects.append(target)
		elif kind == "music":
			_program_player.add_gameplay_music(target, path, str(row.get("title", target)))
			if data.get("review") == true:
				_review_programs.append(target)
		if data.get("review") == true:
			_review_rows.append(row)
	if not _groups.is_empty():
		soundscape = preload("res://src/audio/gameplay_soundscape.gd").new()
		add_child(soundscape)


# Local review manifests only. Restart the selected program at its first piece
# without changing the server cue, saved music choices or jukebox library.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not enabled:
		return
	if not event.ctrl_pressed or not event.shift_pressed or event.alt_pressed or event.meta_pressed:
		return
	if event.keycode == KEY_A and not _review_rows.is_empty():
		if _review_panel == null:
			_review_panel = preload("res://src/audio/audio_review.gd").new()
			_review_panel.visible = false
			add_child(_review_panel)
			_review_panel.setup(self, _review_rows)
		_review_panel.show_panel()
		get_viewport().set_input_as_handled()
		return
	if _review_panel != null and _review_panel.visible:
		return
	var effect := int(event.keycode) - KEY_1
	var music := int(event.keycode) - KEY_F1
	if effect >= 0 and effect < mini(9, _review_effects.size()):
		play(_review_effects[effect])
	elif not _review_programs.is_empty() and jukebox.effective_selection().mode == "game":
		var cue := _requested_music
		if music >= 0 and music < mini(12, _review_programs.size()):
			cue = "@" + _review_programs[music]
		elif event.keycode != KEY_0:
			return
		_program_player.stop(false)
		_play_game_music(cue)
	else:
		return
	get_viewport().set_input_as_handled()


func _load_catalog() -> void:
	var file := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return
	for raw_sound: Variant in (parsed as Dictionary).get("sounds", []):
		var sound: Dictionary = raw_sound as Dictionary
		var stream: Resource = load(
			AUDIO_DIRECTORY + str(sound.get("file", "")))
		if stream is AudioStream:
			_streams[str(sound.get("name", ""))] = stream as AudioStream
	for raw_bed: Variant in (parsed as Dictionary).get("music", []):
		var bed: Dictionary = raw_bed as Dictionary
		_music_entries.append(bed)
		# Retain legacy beds for old servers. Program tracks load on demand.
		if str(bed.get("name", "")) not in ["settlement", "wilds", "depths"]:
			continue
		var music: Resource = load(AUDIO_DIRECTORY + str(bed.get("file", "")))
		if music is AudioStream:
			if music is AudioStreamOggVorbis:
				(music as AudioStreamOggVorbis).loop = true
			elif music is AudioStreamWAV:
				var wav := music as AudioStreamWAV
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				wav.loop_end = roundi(wav.get_length() * wav.mix_rate)
			_music_streams[str(bed.get("name", ""))] = music as AudioStream

## Sounds and music the server placed. Everything else this director plays is
## its own answer to authoritative state; these two are things the client had
## no way of knowing - what somebody else is doing, and what the map sounds
## like - so they arrive on the wire instead.
func _on_sound_requested(sound: Dictionary) -> void:
	play(str(sound.get("name", "")), float(sound.get("pitch", 1.0)), float(sound.get("gain", 1.0)))

func _on_music_requested(track: String) -> void:
	play_music(track)

func _on_state_changed(path: StringName) -> void:
	match path:
		&"harvest":
			var harvesting: bool = bool(AppState.harvest.get("active", false))
			if harvesting and not _harvesting:
				play("harvest_start")
			_harvesting = harvesting
		&"actors", &"local_actor":
			_on_local_actor_moved()
		&"map":
			_reset_steps()
		&"inventory":
			_on_inventory_changed()
		&"combat_state":
			_on_combat_changed()
		&"connection":
			if AppState.connection_state == "disconnected":
				_harvesting = false
				_combat_event = -1
				_reset_steps()
				_inventory_totals.clear()
				stop_all()

## A backpack that gained something makes the gathering sound. The comparison
## is against the previous authoritative snapshot, so a restatement that
## changes nothing is silent.
func _on_inventory_changed() -> void:
	var totals: Dictionary = {}
	var gained := false
	for raw_slot: Variant in AppState.inventory:
		var item: Dictionary = AppState.inventory[raw_slot] as Dictionary
		var image_id: int = int(item.get("image_id", 0))
		var quantity: int = int(item.get("quantity", 0))
		totals[image_id] = int(totals.get(image_id, 0)) + quantity
		if quantity > int(_inventory_totals.get(image_id, 0)):
			gained = true
	if gained and not _inventory_totals.is_empty():
		if soundscape != null:
			soundscape.pickup(_harvesting)
		else:
			play("harvest_gather" if _harvesting else "item_pickup")
	_inventory_totals = totals

## A step is heard when the server says the player is standing somewhere else.
## The first tile after login is not a step - the player did not walk there -
## and a burst of movement commands in one frame is still one step.
func _on_local_actor_moved() -> void:
	var actor: Variant = AppState.actors.get(AppState.local_actor_id)
	if actor is not Dictionary:
		return
	if _step_actor_id != AppState.local_actor_id:
		_reset_steps()
		_step_actor_id = AppState.local_actor_id
	var tile := Vector2i(int((actor as Dictionary).get("x", 0)),
		int((actor as Dictionary).get("y", 0)))
	if _has_local_tile and tile == _local_tile:
		return
	var first_sighting: bool = not _has_local_tile
	var displacement := tile - _local_tile
	_local_tile = tile
	_has_local_tile = true
	var now: int = Time.get_ticks_msec()
	if first_sighting or maxi(absi(displacement.x), absi(displacement.y)) > 2:
		return
	if not enabled or now - _last_step_msec < STEP_INTERVAL_MSEC:
		return
	_last_step_msec = now
	var surface := "dirt"
	if surface_at_tile.is_valid():
		surface = str(surface_at_tile.call(tile))
	var variant := _step_random.randi_range(0, FOOTSTEP_VARIANTS - 1)
	if _last_step_variant >= 0:
		variant = (_last_step_variant + _step_random.randi_range(1, FOOTSTEP_VARIANTS - 1)) % FOOTSTEP_VARIANTS
	_last_step_variant = variant
	if surface in ["mud", "ice", "metal"]:
		var detailed := "step_" + surface
		if _streams.has(detailed):
			play(detailed, 0.96 + 0.04 * variant, FOOTSTEP_GAIN)
			return
		surface = "dirt" if surface == "mud" else "stone"
	var sound := "footstep_%s_%d" % [surface, variant + 1]
	if not _streams.has(sound):
		sound = "footstep"
	play(sound, _step_random.randf_range(0.97, 1.03), _step_random.randf_range(0.94, 1.0))

func _reset_steps() -> void:
	_local_tile = Vector2i.ZERO
	_has_local_tile = false
	_step_actor_id = -1
	_last_step_msec = -STEP_INTERVAL_MSEC
	_last_step_variant = -1

func _on_combat_changed() -> void:
	var event: int = int(AppState.combat_state.get("event", 0))
	# A landed, fully absorbed Brace carries an incoming event and zero
	# recent damage. A miss/dodge or a packet without damage is not a block.
	var blocked := event == EloriaProtocol.COMBAT_EVENT_INCOMING and int(
		AppState.combat_state.get("recent_damage", -1)) == 0 and _streams.has("armor_block")
	if event == _combat_event and blocked == _last_block:
		return
	_combat_event = event
	_last_block = blocked
	if blocked:
		play("armor_block")
		return
	match event:
		EloriaProtocol.COMBAT_EVENT_HIT, EloriaProtocol.COMBAT_EVENT_INCOMING:
			if soundscape == null or event != EloriaProtocol.COMBAT_EVENT_HIT or not soundscape.is_arrow():
				play("combat_hit")
		EloriaProtocol.COMBAT_EVENT_MISS, EloriaProtocol.COMBAT_EVENT_DODGE:
			play("combat_miss")

func _on_special_effect(effect: Dictionary) -> void:
	# Melee cues guide the animation. Combat outcomes supply the sound.
	if effect.get("effect") in [EloriaProtocol.MELEE_WARNING_EFFECT, EloriaProtocol.MELEE_CONTACT_EFFECT]:
		return
	if soundscape != null and soundscape.spell(effect):
		return
	play("world_effect")
