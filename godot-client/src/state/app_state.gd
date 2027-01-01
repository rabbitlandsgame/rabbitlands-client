extends Node

const ServerClockScript := preload("res://src/network/server_clock.gd")
const ServerTimePacing := preload("res://src/actors/server_time_pacing.gd")
const PresenceStateScript := preload("res://src/state/presence_state.gd")
const MountDeltaStateScript := preload("res://src/mounts/mount_delta_state.gd")
const NativeCrowd := preload("res://src/runtime/native_crowd.gd")
const QuestSentences := preload("res://src/state/quest_sentences.gd")
## A stamp times the steps read within this long of it. Every write a
## stamping server makes opens with a stamp, so a step read later than a few
## frames after the last one came from a send that carried none.
const FRAME_STAMP_VALID_MSEC := 250
## EL's HUMAN, COMPUTER_CONTROLLED_HUMAN and PKABLE_HUMAN: the actor kinds that
## are players (main.gd `_minimap_actor_type`).
const PLAYER_ACTOR_KINDS: Array[int] = [1, 3, 4]
## Facets of an actor that a command run touched (`changed_facets`), the bits
## NativeCrowdReducer.reduce_run reports (native_crowd_reducer.cpp).
const FACET_MOVE := 1
const FACET_COMMAND := 2
const FACET_FACING := 4
const FACET_SIT := 8
const FACET_COMBAT := 16
const FACET_LIFE := 32
## A command run is flushed inside `_on_packet` once it holds this many
## records, so one flush stays well inside Network's 3-ms dispatch budget,
## which is checked between packets (`_drain_packet_buffer`).
const RUN_FLUSH_RECORDS := 512
## reduce_run's stamp modes: leave stamps alone, stamp remote steps with the
## current server time (the local actor's are taken off), take every stepped
## actor's stamp off.
const RUN_STAMP_NONE := 0
const RUN_STAMP_CURRENT := 1
const RUN_STAMP_CLEAR := 2
## How often the player's own calling, combat lock and gallop endurance are
## restated between riding deltas: as often as the complete tables sent them.
const MOUNT_COUNTDOWN_MSEC := 100
## A whole riding table spread over several frames is closed at the first
## packet that is not part of it, or this long after it began if nothing else
## arrives (mount_delta_state.gd).
const MOUNT_TABLE_CLOSE_MSEC := 500

signal state_changed(path: StringName)
## Slot updates only. Names and glows also redraw inventory, but never move gear.
signal inventory_contents_changed
signal scenery_updated(object: Dictionary)
signal login_succeeded
signal login_failed(message: String)
signal character_created
signal character_creation_failed(message: String)
signal floating_feedback_requested(feedback: Dictionary)
## A full stats refresh can pay a story without a partial XP message.
signal sheet_replaced(before: Dictionary, after: Dictionary)
## Something the server said happened in the world, at an actor and sometimes
## towards another. It is an event rather than state - there is nothing to be
## true a moment later - so it is announced and not stored.
signal special_effect_requested(effect: Dictionary)
## An actor is playing a named animation action - an emote, or anything else
## the server asks for that is not one of the actor commands. An event rather
## than state: it happens once and is over, so nothing keeps it.
signal actor_animation_requested(animation: Dictionary)
## An arrow the server said was loosed, between the two actors it named. Like
## an effect it is an event rather than state: the shot is already resolved by
## the time it arrives, and the damage comes in its own packet.
signal missile_fired(shot: Dictionary)
## An arrow on its way to a tile rather than to an actor - a practice shot, or
## a miss the server placed. Carries the tile because that is where it lands.
signal ground_missile_fired(shot: Dictionary)
## A sound the server placed somewhere on the map, and the music bed it wants
## under the map the player is standing on. Both are events, not state: the
## client owns what is currently sounding.
## The fires the server has placed on this map, keyed by tile. State rather
## than an event: a fire keeps burning, so a client arriving later is told
## about it the same way.
var fires: Dictionary = {}
## The sky over this map, as {"kind": int, "intensity": int}.
var weather: Dictionary = {"kind": 0, "intensity": 0}
## The whole sky from a weather_state_v1 server: {current, target, seconds,
## name, at_msec}; empty while the server speaks only the legacy frames.
var weather_state: Dictionary = {}

## Which quest the NPC is talking about, and which quests have been finished
## this session. `quest_dialogue` is true only while the server has flagged the
## next line and not yet sent it.
var quest_dialogue := false
var current_quest_id := 0
var finished_quests: Array[int] = []
## A quest was finished: {"title", "rewards", "kind"}, the rewards worded by
## the server and split one to a line. An event, not state: the banner shows
## it once (quest_notices.gd) and nothing keeps it.
##
## The server says a finish several ways and this is where they meet. Isle
## stories and the Long Hunt send the finished packet (94) and the sentence
## "<Title> complete. Reward: ..."; a tutorial dispatch sends "Lesson
## complete: <title>. +N Skill XP" and then the packet; some chapters send
## the packet alone and restate the journal; a Measure quest sends no packet,
## only its receipt "You received ..."; a daily contract says "Contract
## complete!" and leaves the board. Whichever arrives first waits a moment
## for the other, so one finish is one event with its title and rewards.
signal quest_completed(event: Dictionary)
## One line of news to show for a moment and let fade (quest_notices.gd):
## {"text", "kind"}, with an optional "action" {"label", "command"} for a
## button and "sound"/"pitch"/"gain" for a sound. An event, not state; the
## line itself is in the chat log.
signal notice_requested(notice: Dictionary)
## The server said "<Title> started.": a quest was accepted just now.
signal quest_started(title: String)
## The server put a line over an actor's head for everyone near them (an
## achievement just earned, a rare mix). `colour` is the wire colour index,
## 0 when it named none.
signal actor_overtext(actor_id: int, text: String, colour: int)
## Quest titles by quest number, learned from what the server says: the wire
## carries the number (93, 94) and names the quest in sentences or rumours.
var quest_titles: Dictionary = {}
## How long a finished packet waits for the sentence that names the quest
## before the event goes out with what is known.
const QUEST_FINISH_SETTLE_SEC := 0.45
## A sentence that told a finish covers the packet that follows it this long,
## and a lesson's line waits this long for its packet.
const QUEST_FINISH_COVER_MSEC := 1500
## A claimed contract leaves the board within this of the server saying so.
const CONTRACT_CLAIM_MSEC := 5000
## The colour the server gives a quest's own lines on the popup channel
## (`quest_progress_popup`, c_blue2). A moderator's message there is bracketed
## or in another colour, and stays a window.
const QUEST_POPUP_COLOUR := 6
var _quest_finish: Dictionary = {}
var _quest_finish_serial := 0
var _quest_detail: Dictionary = {}
var _quest_told_msec := -1000000
var _quest_named_msec := -1000000
var _contract_claim_msec := -1000000
var _journal_left: Dictionary = {}
## False until this login's first achievement catalogue has arrived.
var _achievements_known := false

## The player's buddy list, as {name: online}. The server owns the list and
## states all of it at login, so this is a view of what arrived rather than a
## copy the client maintains.
var buddies: Dictionary = {}
## Pending names have a direction, never an online status.
var friend_requests: Dictionary = {}
## Objects the server placed into this map after it loaded, by object id, and
## the tiles it said are ways off the map.
var world_objects: Dictionary = {}
var teleporters: Array[Vector2i] = []

## A teleport happening at a place. An event: it is over as soon as it is drawn.
signal teleport_seen(teleport: Dictionary)

## One clap of thunder. An event: it happens once and is over.
signal thunder_struck(severity: int)
signal sound_requested(sound: Dictionary)
signal music_requested(track: String)
signal gameplay_message(channel: int, text: String)

var connection_state := "disconnected"
var authenticated := false
var local_actor_id := -1
var current_map := ""
## The land neighbours of the current map by the handle their actors' packets
## carry in the stock "z" field (ELORIA_ADJACENT_MAPS); 0 is the current map.
var adjacent_maps: Dictionary = {}
var lantern_tutorial: Dictionary = {}
var skill_training: Dictionary = {}
var button_run_link: Dictionary = {}
var button_run: Dictionary = {}
## Authoritative field objectives and optional per-view story presentation.
var campaign: Dictionary = {}
var actors: Dictionary = {}
## Optional coarse actor-command reducer from the verified client_runtime
## payload (src/runtime/native_crowd.gd). It exists only for the explicit
## opt-ins (ELORIA_NATIVE_CROWD=1, RABBITLANDS_NATIVE_REDUCER=packet|run) until
## its own A/B makes it a default, so an ordinary run keeps the GDScript path
## unchanged.
var _native_crowd_reducer: Object
## How ADD_ACTOR_COMMAND packets are reduced (NativeCrowd "Reducer modes"):
## "gdscript", "packet" (R1: native, one packet at a time) or "run" (R2).
##
## In "run" mode a command packet is only appended to `_command_run`, without
## decoding. The run is reduced in one native call, with the same result as
## reducing its packets one after another in GDScript, at the first flush
## point: before any other packet (`_on_packet`), at the end of each Network
## dispatch pass (`Network.dispatch_drained`), when the run reaches
## RUN_FLUSH_RECORDS, before a presentation pass takes the changed actors, on a
## connection change, on a reducer change, and at the latest at the end of the
## frame (a deferred call, for callers that feed `_on_packet` directly). So
## nothing reads `actors` between two packets of a run. The difference a
## listener can see is the count of `&"actors"` signals: one per flush instead
## of one per packet. `flush_actor_commands()` is the public flush.
var actor_reducer_mode := "gdscript"
var _command_runs := false
var _command_run: Array[PackedByteArray] = []
var _command_run_records := 0
var _command_run_flush_queued := false
var _reducer_stats: Dictionary = {}
## Facet masks (FACET_*) of the actors in `changed_actors` whose only changes
## since the last `take_changed_actors` were command runs; an id in
## `changed_actors` without an entry changed in some other way (all facets).
## Kept only in "run" mode, and nothing reads it yet: it is the input for a
## facet-dirty presentation path (rust-batch R2). `take_changed_actors` moves
## it to `taken_changed_facets`, the facets of the set it hands over.
var changed_facets: Dictionary = {}
var taken_changed_facets: Dictionary = {}
## The ids of actors written since the presentation last read them. Every
## site that writes `actors` records the id here and `take_changed_actors`
## hands the set over, so a frame with one moving creature costs one actor's
## worth of presentation work rather than the whole map's. REMOVE_ACTOR marks
## the ids it takes away too, so their nodes go without a walk of the table.
var changed_actors: Dictionary = {}
## Bumped whenever the actor table is emptied in bulk (KILL_ALL_ACTORS, a lost
## connection) rather than actor by actor: the one case in which presentation
## has to walk every node to find the ones left over.
var actor_roster_generation := 0
var inventory: Dictionary = {}
var enchanting_recovery: Dictionary = {}
var enchanting: Dictionary = {}
var item_glows: Dictionary = {}
var gear_sets: Dictionary = {}
var companions: Dictionary = {}
var companion_book: Dictionary = {}
var tracked_pact := ""
var enchanting_available := false
var equipment_mixing_available := false
## Whether the server on this connection has shown that it keeps exact
## enchanted equipment copies, which is what disenchanting and refining work
## on. A server that predates them ignores the recovery request outright,
## so the window would wait forever. Supported servers show
## themselves on packets players get all the time: the tier byte on every
## backpack or worn item's detail (any click on a slot asks for one), the
## enchanted list on a storage category, the enchanting announcement at login,
## or a recovery or stored-copy reply.
## Cleared with the connection: the next server may differ. Copies came a
## commit before recovery on the server, and practice worlds refuse recovery,
## so the window still has its own reply deadline.
var enchanting_recovery_available := false
## Slot to the name the server calls what is in it, for the same positions
## `inventory` uses. Kept apart from the entries rather than merged into
## them because the two arrive on their own packets and either may land
## first; a consumer that needs a name asks here and copes with not
## finding one, which is also what an older server gets it.
var inventory_names: Dictionary = {}
var inventory_text := ""
var inventory_text_color := 5
var inventory_metadata_dirty := false
var _inventory_text_generation := 0
## Resolved slot view for the UI; deadlines belong to item types, below.
var inventory_cooldowns: Dictionary = {}
var _item_cooldowns: Dictionary = {}
## Potion consumption can remove the last item before announcing its timer.
var _removed_cooldown_items: Dictionary = {}
var active_spells: Dictionary = {}
var last_spell_result: Dictionary = {}
var death: Dictionary = {}
signal magic_state_received(data: Dictionary)
signal combat_tactics_received(data: Dictionary)
var pending_spell_target := ""
var stats: Dictionary = {}
var game_minute := 0
var game_minute_anchor_msec := 0
## How long the server actually takes between two game minutes, measured
## rather than assumed, so the client can carry the clock forward smoothly
## between packets without hard-coding the server's tick.
var game_minute_interval_msec := 0
var server_timestamp := 0
var chat_lines: Array[Dictionary] = []
## The console retains the connection session independently of the bounded
## recent messages used by HUD consumers, up to its own much larger bound
## (CHAT_HISTORY_LIMIT). Both arrays share line DTOs.
var chat_history: Array[Dictionary] = []
var active_channels: Array[int] = [0, 0, 0]
var active_channel_index := 0
var selected_actor_id := -1
## The server's technique state (ELORIA_MAGIC_STATE kind "techniques"): the
## rows, the real action points, what is readied and held. Empty until a
## techniques_v1 server says otherwise. `received_msec` dates the cooldowns.
var techniques: Dictionary = {}
## Repeat casting as the server states it (kind "autocast"): `enabled` is the
## player's switch, `active` whether a spell is repeating now and which.
var autocast: Dictionary = {}
var combat_tactics: Dictionary = {}
var player_tactics_active := false
var player_tactics_profile := ""
## Debuffs shown under a creature's name. Keep in step with
## status_effect_icons.gd NEGATIVE (that script preloads art; this one must not).
const NEGATIVE_STATUSES := ["poison", "cripple", "expose_heat", "expose_cold",
	"expose_magic", "expose_radiation", "stun", "root", "sunder", "mark", "challenge", "focus_lock"]
var npc_dialogue: Dictionary = {"open": false, "name": "", "text": "",
	"options": [], "quest": false, "quest_id": 0}
var trade: Dictionary = {"open": false, "partner": "", "storage_available": false,
	"source_inventory": {}, "own_offers": {}, "other_offers": {},
	"own_accepts": 0, "other_accepts": 0}
var storage: Dictionary = {"open": false, "categories": [], "category_id": -1,
	"items": {}, "text": ""}
var ground_bags: Dictionary = {}
var ground_bag: Dictionary = {"open": false, "bag_id": -1, "items": {}}
## What the character is currently reading. The server models a book as
## research: pages remaining tick down and the knowledge bit is set on
## completion, so this is derived from the authoritative statistics rather than
## from a page-turning protocol the server has no content for.
var reading: Dictionary = {"active": false, "index": -1, "pages_read": 0,
	"pages_total": 0}
var known_knowledge: Array[int] = []
var selected_knowledge: int = -1
var knowledge_text: String = ""
## The nine Eloria extension windows. Each is a server-push snapshot: the
## server states the whole window and the client renders it, so none of these
## is merged with a previous value or reconstructed from anything else.
var marketplace: Dictionary = _empty_marketplace_state()
var merchant: Dictionary = {"open": false, "actor_id": -1, "npc_name": "",
	"gold": 0, "carried": 0, "capacity": 0, "items": []}
var quest_journal: Array[Dictionary] = []
var contracts_board: Dictionary = {}
## What this character has finished. Held separately from the journal because
## the two answer different questions and arrive in different packets: the
## journal is what is open now, this is the record that outlives the machine.
var quest_archive: Array[Dictionary] = []
## Actual finds by journal title, kept after the last hand-in.
var quest_notes: Dictionary = {}
## Only gestures and watches at the current spot. Each packet replaces these.
var quest_gestures: Dictionary = {}
var forge_score: Dictionary = {}
var quest_watches: Dictionary = {}
var rumour_link: Dictionary = {}
## Conversations earned by the current character, grouped by completed story.
var quest_visits: Dictionary = {}
signal rumour_page(state: Dictionary)
## Worn goods, stated two ways because the two wires carry different identity.
## `degraded_item_names` serves every window that knows an item's name; the
## inventory grid knows only an image id, and a worn item shares its artwork
## with the fresh one, so for those slots the server states the answer.
var degraded_item_names: Dictionary = {}
var worn_slots_mask: int = 0
## Everything countable this character has done: the achievement tallies and
## the achievements themselves, which used to exist only as a chat dump.
var achievements_state: Dictionary = {"counters": [], "completed": []}
## The authored achievement catalogue and this character's progress on it, as
## {worn_title, entries}. Every entry carries its own name, description,
## category, progress and threshold: the catalogue is a server config file, so
## a client copy of it would go stale the first time a threshold moved.
var achievements_catalog: Dictionary = {"worn_title": "", "entries": []}
var leaderboard: Dictionary = {}
var gauntlet_ready: Dictionary = {}
var gauntlet_loot: Dictionary = {}
var gauntlet_progress: Dictionary = {}
var gauntlet_progress_anchor_msec := 0
## The descent the player is in (descent_v1, server message 188): the floor,
## its fog-of-war grid with the explored bits decoded into `mask`, and the
## clock, whole as the server last stated it; empty outside a descent. The
## clock counts on from `descent_anchor_msec`, when it arrived.
var descent: Dictionary = {}
var descent_anchor_msec := 0
## The boss reward's open offer of three, empty when none is open.
var descent_reward: Dictionary = {}
## A procedural descent's floor layouts (descent_layout_v1), section ->
## decoded layout, all of one run (`descent_layout_run`): DescentFloors draws
## them. A layout of another run replaces them all; leaving the descent
## clears them.
var descent_layouts: Dictionary = {}
var descent_layout_run := ""
## What each player on this map is calling themselves, {actor_id: title}. Kept
## apart from the actor's display name, which carries a colour byte, the name
## and the guild tag in one string that every client unpicks by hand.
var actor_titles: Dictionary = {}
## What each NPC shown does for a living, {actor_id: occupation}, drawn as a
## second line under the name. Belongs to the actor rather than to the map:
## the server restates it whenever it shows the actor, so a row goes when its
## actor is removed, and a seamless land crossing that keeps the actors keeps
## their rows too.
var actor_occupations: Dictionary = {}
var actor_mounts: Dictionary = {}
## Retained actors cross land seams before their destination actor and mount
## packets arrive. Keep the same rider mounted while those two records catch up.
var _mount_handoffs: Dictionary = {}
## NPCs with a new quest this player can accept, stated by the server.
var quest_offer_actors: Dictionary = {}
## NPCs this player can hand a quest in to now, stated by the server
## (quest_handins_v1). Empty for a server that does not say.
var quest_handin_actors: Dictionary = {}
## When each timed quest stage runs out, by journal title, on this client's
## own clock in milliseconds (quest_clocks_v1). Empty for a server that
## tells the time only in words.
var quest_clocks: Dictionary = {}
## True lifetime experience per skill, keyed by skill name, and what it has
## bought past the level ceiling. Held separately from `stats` because the
## legacy stats packet carries the same numbers through a 32-bit window and
## the two would disagree above four billion - this one is the truth.
var experience64: Dictionary = {}
## How much ground each actor type stands on, as {actor_type: Vector2i(w, d)}.
## Per species rather than per actor, and stated once at login. A type that
## is absent stands on one tile, which is nearly all of them.
##
## This decides where a model is drawn: the tile an actor reports is the
## anchor of its box, and for an even-sized box the anchor is not the centre,
## so without this a two-by-two creature would be drawn half a tile off the
## ground the server has reserved for it.
var actor_footprints: Dictionary = {}
## The server's clock, learned from stamped frames (Phase 4). Unsynced, and
## unused, until a server that stamps its frames sends the first one.
var server_clock = ServerClockScript.new()
## Players beyond the area of interest as map dots, and the "+N nearby" count.
var presence = PresenceStateScript.new()
## The riding table kept by deltas; see mount_delta_state.gd.
var mount_deltas = MountDeltaStateScript.new()
## Whether this connection has had a stamped frame, the local time the steps
## of the newest one were taken at, and when it was read.
var _frame_stamps_seen := false
var _frame_step_local_msec := 0
var _frame_stamp_read_msec := 0
## Counts presentation passes (`take_changed_actors`), so the steps folded into
## one pass keep the time of the first of them.
var _presentation_pass := 0
var _mount_countdown_msec := 0
## Riding rows of players the server stopped showing (REMOVE_ACTOR). With
## player interest that means out of view rather than gone, and a client on
## complete riding tables is not sent the row again when the rider comes back
## into view, so it is put back then (`_restore_unseen_mount`). Without
## interest a removal means gone and nothing is ever put back. A complete
## table, a whole delta table, a removal by delta, a change of map and
## KILL_ALL_ACTORS each supersede what is kept here.
var _unseen_mount_rows: Dictionary = {}

## The spawn packet's handle is relative to the map we stood on when
## that actor arrived. A seamless crossing keeps the actor, so only the
## resolved map name still tells us which side of the border they are on.
func actor_on_current_map(actor: Dictionary) -> bool:
	var location := str(actor.get("map", ""))
	if location.is_empty():
		return int(actor.get("map_handle", 0)) == 0
	return location == current_map or EloriaProtocol.map_id_from_reference(location) == EloriaProtocol.map_id_from_reference(current_map)

func mark_actor_changed(actor_id: int) -> void:
	changed_actors[actor_id] = true
	if _command_runs:
		changed_facets.erase(actor_id)

func mark_all_actors_changed() -> void:
	for actor_id: Variant in actors:
		changed_actors[actor_id] = true
	if _command_runs:
		changed_facets.clear()

## The changed set, emptied for the next frame. A pending command run is
## reduced first, so a pass never presents actors behind their packets.
func take_changed_actors() -> Dictionary:
	if not _command_run.is_empty():
		flush_actor_commands()
	_presentation_pass += 1
	var taken: Dictionary = changed_actors
	changed_actors = {}
	if _command_runs:
		taken_changed_facets = changed_facets
		changed_facets = {}
	return taken

func mount_state_for_actor(actor_id: int) -> Dictionary:
	var row: Dictionary = actor_mounts.get(actor_id, {})
	var actor: Dictionary = actors.get(actor_id, {})
	var owner: String = str(row.get("owner", "")).to_lower()
	if owner.is_empty() or owner != str(actor.get("name", "")).to_lower():
		return {}
	if row.get("map", "") == actor.get("map", ""):
		return row
	if str(_mount_handoffs.get(actor_id, {}).get("owner", "")) == owner:
		return row
	return {}

func _begin_mount_handoff() -> void:
	var retained: Dictionary = {}
	for actor_id: int in actor_mounts.keys():
		var row: Dictionary = mount_state_for_actor(actor_id)
		if not row.is_empty():
			retained[actor_id] = {"owner": str(row.owner).to_lower(), "confirmed": false}
		else:
			actor_mounts.erase(actor_id)
	_mount_handoffs = retained

func _settle_mount_handoff(actor_id: int) -> void:
	if not _mount_handoffs.has(actor_id):
		return
	var handoff: Dictionary = _mount_handoffs[actor_id]
	var row: Dictionary = actor_mounts.get(actor_id, {})
	var actor: Dictionary = actors.get(actor_id, {})
	if (str(row.get("owner", "")).to_lower() != handoff.owner
			or str(actor.get("name", "")).to_lower() != handoff.owner
			or (handoff.confirmed and row.get("map", "") == actor.get("map", ""))):
		_mount_handoffs.erase(actor_id)

## An ELORIA_MOUNT_DELTAS update (mount_delta_state.gd). It confirms the
## riders carried across a seam that it names; a whole table confirms the rest
## when it closes (`_close_mount_table`). Presentation re-binds only the actors
## the update touched (`&"mount_deltas"`).
func _apply_mount_update(event: Dictionary) -> void:
	if bool(event.get("full", false)):
		_close_mount_table()
	if not mount_deltas.apply(event, actor_mounts, current_map, server_clock,
			Time.get_ticks_msec()):
		return
	if bool(event.get("full", false)):
		_unseen_mount_rows.clear()
	for raw_removed: Variant in event.get("removed", []) as Array:
		_unseen_mount_rows.erase(int(raw_removed))
	for actor_id: int in _mount_handoffs.keys():
		if mount_deltas.changed_ids.has(actor_id):
			_mount_handoffs[actor_id]["confirmed"] = true
			_settle_mount_handoff(actor_id)
	state_changed.emit(&"mount_deltas")

## The whole riding table that was arriving is complete: the rows it did not
## restate go, and the riders carried across a seam that it did not name are
## settled, as a complete table settles them.
func _close_mount_table() -> void:
	if not mount_deltas.full_open():
		return
	var gone: Array = mount_deltas.close_full(actor_mounts)
	for actor_id: int in _mount_handoffs.keys():
		_mount_handoffs[actor_id]["confirmed"] = true
		_settle_mount_handoff(actor_id)
	if not gone.is_empty():
		state_changed.emit(&"mount_deltas")

## A rider the server shows again after a removal gets back the riding row it
## had, when this client is on player interest and nothing newer replaced it.
func _restore_unseen_mount(actor_id: int) -> void:
	var kept: Variant = _unseen_mount_rows.get(actor_id)
	if kept == null:
		return
	_unseen_mount_rows.erase(actor_id)
	if not presence.active or actor_mounts.has(actor_id):
		return
	var row: Dictionary = kept as Dictionary
	var actor: Dictionary = actors.get(actor_id, {}) as Dictionary
	if str(row.get("owner", "")).to_lower() == str(actor.get("name", "")).to_lower():
		actor_mounts[actor_id] = row

## A frame the server stamped with its clock: the clock learns from it, and
## the steps read with it are timed by it (server_time_pacing.gd).
func _observe_frame_time(stamp: int) -> void:
	var now: int = Time.get_ticks_msec()
	server_clock.observe(stamp, now)
	_frame_stamps_seen = true
	_frame_step_local_msec = server_clock.to_local_msec(stamp)
	_frame_stamp_read_msec = now

## The time an actor's step was taken, put on its row for the actor's pacing.
## Every step either carries the time of the stamp it came with or carries
## none: an actor's row keeps its keys from packet to packet, so a step that
## came without a current stamp - a send the server left unstamped, or stamps
## that stopped - must not be timed by the last one, long past. A connection
## that has never had a stamp leaves every actor on arrival-time pacing, and
## the player's own actor stays on it too: its steps answer its own input.
func _stamp_step(actor_id: int, actor_command: int) -> void:
	if not ServerTimePacing.is_step_command(actor_command):
		return
	var actor: Dictionary = actors[actor_id]
	var now: int = Time.get_ticks_msec()
	if (_frame_stamps_seen and actor_id != local_actor_id
			and now - _frame_stamp_read_msec <= FRAME_STAMP_VALID_MSEC):
		ServerTimePacing.stamp(actor, _frame_step_local_msec,
			server_clock.playout_delay_msec(now) / 1000.0, _presentation_pass)
	elif actor.has(ServerTimePacing.STEP_KEY):
		ServerTimePacing.unstamp(actor)

## The same for the native reducer's path. A row can only hold a stamp on a
## connection that has had one (a dropped connection clears both), so there is
## nothing to take off before the first. `stamp_payload` leaves the player's own
## actor alone, but `_stamp_step` also takes a stamp that actor still holds off
## at its next step (one it was given as a remote actor, before YOU_ARE named
## it), so that is done here: one lookup a packet, a scan only while it holds one.
func _stamp_native_steps(payload: PackedByteArray) -> void:
	var own: Variant = actors.get(local_actor_id)
	if own is Dictionary and (own as Dictionary).has(ServerTimePacing.STEP_KEY):
		for offset: int in range(0, payload.size() - 2, 3):
			if (ServerTimePacing.is_step_command(payload[offset + 2])
					and (payload[offset] | (payload[offset + 1] << 8)) == local_actor_id):
				ServerTimePacing.unstamp(own as Dictionary)
				break
	if not _frame_stamps_seen:
		return
	var now: int = Time.get_ticks_msec()
	var current: bool = now - _frame_stamp_read_msec <= FRAME_STAMP_VALID_MSEC
	ServerTimePacing.stamp_payload(actors, payload,
		_frame_step_local_msec if current else -1,
		server_clock.playout_delay_msec(now) / 1000.0, _presentation_pass,
		local_actor_id)

## Players leaving full replication keep their riding row for their return
## (`_unseen_mount_rows`) and, with presence, a dot where they were last drawn
## until the next presence rows place them (presence_state.gd `hand_over`).
func _hand_over_removed(actor_ids: Array) -> void:
	for raw_id: Variant in actor_ids:
		var row: Variant = actor_mounts.get(int(raw_id))
		if row != null:
			_unseen_mount_rows[int(raw_id)] = row
	if not presence.active:
		return
	var now: int = Time.get_ticks_msec()
	for raw_id: Variant in actor_ids:
		var actor_id: int = int(raw_id)
		var actor: Dictionary = actors.get(actor_id, {}) as Dictionary
		if (actor.is_empty() or actor_id == local_actor_id
				or int(actor.get("kind", 0)) not in PLAYER_ACTOR_KINDS
				or str(actor.get("map", current_map)) != current_map):
			continue
		presence.hand_over(actor_id, Vector2i(int(actor.get("x", 0)),
			int(actor.get("y", 0))), now)

## The footprint of an actor type, defaulting to a single tile.
func footprint_for_actor_type(actor_type: int) -> Vector2i:
	var size: Variant = actor_footprints.get(actor_type)
	return size if size is Vector2i else Vector2i.ONE

func post_cap_points_for(skill: String) -> int:
	var row: Variant = experience64.get(skill)
	return int((row as Dictionary).get("post_cap_points", 0)) if row is Dictionary else 0

func is_degraded_item(name: String) -> bool:
	return degraded_item_names.has(name)

func is_worn_slot(slot: int) -> bool:
	return slot >= 0 and slot < 64 and (worn_slots_mask & (1 << slot)) != 0

## True when the server said this player may do the thing named by `bit`. The
## window asks this rather than comparing ranks, so a threshold that moves on
## the server moves here with it.
func guild_may(bit: int) -> bool:
	return (int(guild.get("permissions", 0)) & bit) != 0
## The party, exactly as the server last stated it. `in_party` false with an
## `invited_by` name is a real state - somebody has been asked to join and has
## not answered - so the two are held together rather than as separate flags
## that could disagree.
var party: Dictionary = {"in_party": false, "members": [],
	"invited_by": "", "invite_seconds": 0}
## The chat channel `#gm` arrives on. Eternal Lands' CHAT_GM, which nothing in
## this client had a tab for until the guild window gave it one. The
## permissions bits that go with the guild packet are on `EloriaProtocol`,
## beside the packet they arrive in.
const GUILD_CHAT_CHANNEL := 2

## The player's guild, exactly as the server last stated it. `in_guild` false
## is a real state and not an empty one: it still carries what founding a
## guild costs and the directory of guilds to apply to, which is everything
## the window needs to be useful to somebody who has none.
var guild: Dictionary = {"in_guild": false, "rank": 0, "permissions": 0,
	"create_cost": 0, "create_level": 0, "join_level": 0, "tag": "", "name": "",
	"owner": "", "motd": "", "description": "", "join_info": "", "url": "",
	"members": [], "applicants": [], "allies": [], "colours": [],
	"pending": [], "directory": [], "palette": []}
var item_detail: Dictionary = {"open": false}
var inventory_state: Dictionary = {"gold": 0, "carried": 0, "capacity": 0,
	"items": []}
## Confirmed repeat fire persists between draws. aiming_at lives only
## as long as one nocked arrow and must never be used as a toggle.
var ranging_target := -1
var creature_attackers := {}
## Index the few blue and rare spawns so the HUD needn't scan all actors per frame.
const RankStyle := preload("res://src/ui/world_label_style.gd")
var ranked_creatures: Dictionary[int, bool] = {}
var combat_state: Dictionary = {"active": false, "event": 0, "target_id": -1,
	"target_name": "", "player_health": 0, "player_max_health": 0,
	"target_health": 0, "target_max_health": 0, "recent_damage": 0,
	"updated_msec": 0}
var mail: Array[Dictionary] = []
var navigation: Dictionary = {"active": false, "x": 0, "y": 0, "distance": 0,
	"map_id": "", "label": ""}
var special_events: Array[String] = []

## What power each spell effect will be cast at, and the highest the server
## allows, keyed by the server's effect name. Entirely server-stated: the
## client never works a limit out from a level.
var spell_power: Dictionary = {}
## The game date, the special day in force and what it does, and the whole
## catalogue of days the server can roll. Command 238; empty until it arrives.
var almanac: Dictionary = {}

## The player the server last described, in its own words: who was inspected
## and what they have earned. Never assembled from a request the client
## remembers making.
var player_info: Dictionary = {"open": false, "actor_id": -1, "name": "",
	"achievements": []}

## Map markers the server placed, keyed by its marker id. Purely server-stated:
## the client never invents one and never removes one the server still holds.
var map_markers: Dictionary = {}
## A private cosmetic uses marker coordinates without adding a pin to either map.
const BEACON_MOTH_MARKER := 562
var beacon_moth: Dictionary = {}
## Older servers refresh a marker with REMOVE followed by ADD. Allow those
## packets to cross frames without tearing down the marker's live animation.
## A removal with no replacement still takes effect promptly.
const MAP_MARKER_REFRESH_GRACE := 0.25
var _pending_map_marker_removals: Dictionary = {}

## Adds a line the client wrote for itself - a console command's answer, not
## something the server said. Channel 254 keeps it out of the channel tabs and
## marks it as local wherever chat is rendered.
const LOCAL_CHAT_CHANNEL := 254
## How many recent lines HUD consumers keep; the console uses chat_history.
const CHAT_LINE_LIMIT := 1000
## How many lines the console keeps. A whole session's history grew without
## bound, and every console tab or filter change re-renders all of it.
const CHAT_HISTORY_LIMIT := 5000

func append_local_line(text: String) -> void:
	_record_chat_line({"channel": LOCAL_CHAT_CHANNEL, "text": text,
		"stamp": Time.get_time_string_from_system()})

func _record_chat_line(line: Dictionary) -> void:
	chat_history.append(line)
	if chat_history.size() > CHAT_HISTORY_LIMIT:
		chat_history.pop_front()
	chat_lines.append(line)
	if chat_lines.size() > CHAT_LINE_LIMIT:
		chat_lines.pop_front()
	state_changed.emit(&"chat")

## The game minute carried forward to now. The server states a whole minute at
## a time; this is the same minute plus however far through it the client is,
## measured against the observed interval between two of them, so the sky moves
## instead of stepping once a minute. Falls back to the stated minute until
## two have been seen.
func continuous_game_minute() -> float:
	if game_minute_interval_msec <= 0 or game_minute_anchor_msec <= 0:
		return float(game_minute)
	var elapsed: int = Time.get_ticks_msec() - game_minute_anchor_msec
	var fraction: float = clampf(
		float(elapsed) / float(game_minute_interval_msec), 0.0, 1.0)
	return float(game_minute) + fraction

## Clickable world objects on the current map, keyed by server object id, and
## the authoritative harvesting state. Both are server-declared: nothing here
## is matched by filename or scraped out of chat.
var map_objects: Dictionary = {}
var harvest: Dictionary = {"active": false, "object_id": -1, "resource": ""}

## A server-driven modal question. The server had no way to ask the player
## anything: DISPLAY_POPUP(83) fell through to {"type":"unknown"} and
## POPUP_REPLY(50) had no encoder.
var popup: Dictionary = {"open": false, "popup_id": -1, "title": "", "text": "",
	"options": []}
var _pending_text_popups: Array[Dictionary] = []
var perks: Array[Dictionary] = []
## Every perk that can be bought, as the server prices it, each carrying the
## server's own reason for refusing it where there is one. The client keeps no
## perk table; this is the table, and it arrives again whenever a purchase
## could have changed what is still on offer.
var perk_catalog: Array[Dictionary] = []
## Every attribute a character can buy, in the server's order, with the value
## and the ceiling for each. The legacy stats packet has six attribute slots
## and there are twelve, so the window reads this instead of the packet - and
## reads the names from it too, rather than holding a list that was already
## wrong once.
var attributes: Array[Dictionary] = []
## Lifetime activity totals keyed by the server's own category name, plus the
## order the server listed them in so the window needs no local table.
## How the counters window is arranged, and what fills it: which page each
## total belongs on, what a row opens into, and the achievements with the rung
## each is working towards. All of it the server's - a client grouping
## seventeen totals by a table of its own would be drawing last week's window
## the day a counter moves.
var counter_layout: Dictionary = {
	"categories": [], "breakdowns": {}, "achievements": []}
## The two things the manufacturing window cannot work out for itself: whether
## storage is close enough to mix from, and how a run is going. `served` stays
## false until the first state arrives, which is what tells the window it is
## talking to a server that understands the request at all.
var mix_state: Dictionary = _empty_mix_state()
var activity_counters: Dictionary = {}
var activity_counter_order: Array[String] = []
## Protocol diagnostics. Every undecoded packet and every decode failure used
## to be reduced here and emitted with no listener, so a gap in the client's
## coverage was completely silent. The diagnostics panel reads these.
var unknown_packet_count := 0
var unknown_packets: Dictionary = {}
var recent_protocol_errors: Array[Dictionary] = []
var last_clock_sync_msec := 0
var invasion_assistant: Dictionary = {"open": false}

## A riding delta states the player's own countdowns as deadlines and is not
## resent while they run, so they are counted down here; `&"mount_countdowns"`
## tells the banner and the mounts window, as `&"mount_states"` did when every
## table restated them. One lookup a tick with nothing riding.
func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	if mount_deltas.full_open() and now - mount_deltas.full_opened_msec() > MOUNT_TABLE_CLOSE_MSEC:
		_close_mount_table()
	if now < _mount_countdown_msec:
		return
	_mount_countdown_msec = now + MOUNT_COUNTDOWN_MSEC
	if mount_deltas.refresh(actor_mounts, local_actor_id, now):
		state_changed.emit(&"mount_countdowns")

func _ready() -> void:
	_initialize_native_crowd_reducer()
	Network.connection_state_changed.connect(_on_connection_state_changed)
	Network.packet_received.connect(_on_packet)
	MapSceneCache.set_mismatch_sink(_on_map_digest_mismatch)

## The session's reducer from the environment (NativeCrowd.reducer_mode). The
## default (no variable set) stays on GDScript without touching the loader.
func _initialize_native_crowd_reducer() -> void:
	var chosen: Dictionary = NativeCrowd.reducer_mode(NativeCrowd.reducer_environment())
	if not bool(chosen.wanted):
		_set_actor_reducer(null, "gdscript")
		return
	var selected := select_actor_reducer(str(chosen.mode))
	match str(selected.status):
		"active":
			if str(selected.mode) != str(chosen.mode):
				print("Native reducer mode %s requested, %s used (%s)" % [chosen.mode, selected.mode, selected.reason])
		"runtime_switched_off":
			print("Native reducer requested, but the native runtime is switched off; GDScript reducer kept")
		_:
			push_error("Native reducer requested but unavailable (%s)" % selected.status)

## Chooses how ADD_ACTOR_COMMAND packets are reduced from now on: "gdscript",
## "packet" or "run" (anything else means "gdscript"). A pending run is reduced
## first. The native object comes from NativeCrowd (kill switch and provider
## rule apply); "run" needs `reduce_run` and falls back to "packet" with an
## older payload. Returns {mode, status, reason}. AppState calls it once at
## startup; tests and benchmarks call it to compare modes.
func select_actor_reducer(requested: String) -> Dictionary:
	flush_actor_commands()
	var outcome := {"mode": "gdscript", "status": "disabled", "reason": "script_selected"}
	var reducer: Object = null
	if requested == "packet" or requested == "run":
		var made: Dictionary = NativeCrowd.kernel("reducer", true)
		outcome.status = str(made.status)
		outcome.reason = str(made.status)
		reducer = made.object
		if reducer != null:
			outcome.mode = requested
			outcome.reason = "selected"
			if requested == "run" and not reducer.has_method(&"reduce_run"):
				outcome.mode = "packet"
				outcome.reason = "run_unavailable"
	_set_actor_reducer(reducer, str(outcome.mode))
	return outcome

func _set_actor_reducer(reducer: Object, mode: String) -> void:
	_native_crowd_reducer = reducer
	actor_reducer_mode = mode
	_command_runs = mode == "run"
	if not _command_runs:
		changed_facets.clear()
		taken_changed_facets.clear()
	# A stand-in Network (UI tests replace the autoload's script) may lack the
	# signal; the run's other flush points still apply there.
	if Network.has_signal(&"dispatch_drained"):
		var drained: Signal = Network.dispatch_drained
		if _command_runs and not drained.is_connected(flush_actor_commands):
			drained.connect(flush_actor_commands)
		elif not _command_runs and drained.is_connected(flush_actor_commands):
			drained.disconnect(flush_actor_commands)
	# Session totals: kept across mode changes, so a fail-closed stays visible.
	if _reducer_stats.is_empty():
		_reducer_stats = {"flushes": 0, "segments": 0, "packets": 0, "commands": 0, "applied": 0,
			"changed": 0, "stamped": 0, "unstamped": 0, "script_packets": 0, "largest_run": 0,
			"native_failures": 0, "last_failure": ""}

func native_crowd_reducer_active() -> bool:
	return _native_crowd_reducer != null

## The reducer mode and, for the session's "run" flushes: flushes, native
## calls (segments), packets, commands (records), applied (records for known
## actors), changed (actors published), stamped/unstamped, script_packets
## (packets reduced in GDScript inside a flush: local command 19, a corrupt
## record), largest_run (packets), native_failures and last_failure, plus
## pending_packets (a run not reduced yet).
func actor_reducer_stats() -> Dictionary:
	var out: Dictionary = _reducer_stats.duplicate()
	out["mode"] = actor_reducer_mode
	out["pending_packets"] = _command_run.size()
	return out

## Reduces the pending command run (see `actor_reducer_mode`). Packets the
## native reducer hands back - the local actor's command 19, a record that is
## not a Dictionary - are reduced by the original GDScript loop in their place,
## between the native segments around them. A native result that is not "ok"
## or "fallback" fails closed: the rest of the run is reduced in GDScript and
## the session stays on the GDScript reducer.
func flush_actor_commands() -> void:
	if _command_run.is_empty():
		return
	var payloads: Array[PackedByteArray] = _command_run
	_command_run = []
	_command_run_records = 0
	_reducer_stats.flushes = int(_reducer_stats.flushes) + 1
	_reducer_stats.packets = int(_reducer_stats.packets) + payloads.size()
	_reducer_stats.largest_run = maxi(int(_reducer_stats.largest_run), payloads.size())
	var start := 0
	while start < payloads.size():
		var batch: Array = payloads if start == 0 else payloads.slice(start)
		var reply: Variant = null
		if _native_crowd_reducer != null:
			reply = _native_crowd_reducer.call(&"reduce_run", actors, batch, local_actor_id, _command_run_stamp())
		var result: Dictionary = reply if reply is Dictionary else {}
		var status := str(result.get("status", ""))
		var consumed := int(result.get("consumed", -1))
		if not ((status == "ok" and consumed == batch.size())
				or (status == "fallback" and consumed >= 0 and consumed < batch.size())):
			_fail_closed_run(batch, "%s:%s" % [status, result.get("reason", "")] if reply is Dictionary
				else "no_result")
			return
		_reducer_stats.segments = int(_reducer_stats.segments) + 1
		if consumed > 0:
			_publish_command_run(result)
		if status == "ok":
			return
		_reducer_stats.script_packets = int(_reducer_stats.script_packets) + 1
		_reduce_actor_commands_script(batch[consumed])
		start += consumed + 1

## One native segment's changes: the ids in first-touch order (the order the
## GDScript loop marks them) and their facets, then one `&"actors"` signal.
func _publish_command_run(result: Dictionary) -> void:
	var ids: PackedInt32Array = result.get("changed_ids", PackedInt32Array())
	var masks: PackedInt32Array = result.get("facets", PackedInt32Array())
	for index: int in ids.size():
		var actor_id: int = ids[index]
		if not changed_actors.has(actor_id):
			changed_actors[actor_id] = true
			changed_facets[actor_id] = masks[index]
		elif changed_facets.has(actor_id):
			changed_facets[actor_id] = int(changed_facets[actor_id]) | masks[index]
	_reducer_stats.commands = int(_reducer_stats.commands) + int(result.get("commands", 0))
	_reducer_stats.applied = int(_reducer_stats.applied) + int(result.get("applied", 0))
	_reducer_stats.changed = int(_reducer_stats.changed) + ids.size()
	_reducer_stats.stamped = int(_reducer_stats.stamped) + int(result.get("stamped", 0))
	_reducer_stats.unstamped = int(_reducer_stats.unstamped) + int(result.get("unstamped", 0))
	state_changed.emit(&"actors")

## `_stamp_step`'s inputs for one flush. Every packet of a run arrived after
## the last stamped frame (a stamp packet flushes the run first), so they share
## its time; `now` is read once, at the flush.
func _command_run_stamp() -> Dictionary:
	var now: int = Time.get_ticks_msec()
	var stamp := {"mode": RUN_STAMP_CLEAR, "step_key": ServerTimePacing.STEP_KEY,
		"playout_key": ServerTimePacing.PLAYOUT_KEY, "pass_key": ServerTimePacing.PASS_KEY}
	if _frame_stamps_seen and now - _frame_stamp_read_msec <= FRAME_STAMP_VALID_MSEC:
		stamp["mode"] = RUN_STAMP_CURRENT
		stamp["local_msec"] = _frame_step_local_msec
		stamp["playout_seconds"] = server_clock.playout_delay_msec(now) / 1000.0
		stamp["pass_id"] = _presentation_pass
	return stamp

## The original `"actor_commands"` loop of `_on_packet` for one payload of a
## run (keep the two in step). The coordinate checks already ran when the
## packet was appended; command packets carry no coordinates to convert.
func _reduce_actor_commands_script(payload: PackedByteArray) -> void:
	if payload.size() % 3 != 0:
		# Not reached: only whole 3-byte records join a run. As `"invalid"`.
		recent_protocol_errors.append({"command": EloriaProtocol.ServerMessage.ADD_ACTOR_COMMAND,
			"error": "actor_command_length", "size": payload.size(), "msec": Time.get_ticks_msec()})
		if recent_protocol_errors.size() > 50:
			recent_protocol_errors.pop_front()
		state_changed.emit(&"protocol_errors")
		return
	for offset: int in range(0, payload.size(), 3):
		var actor_id: int = payload[offset] | (payload[offset + 1] << 8)
		if actors.has(actor_id):
			var actor_command: int = payload[offset + 2]
			var actor: Dictionary = actors[actor_id]
			actors[actor_id] = ActorReducer.apply_command(actor, actor_command)
			_stamp_step(actor_id, actor_command)
			if actor_id == local_actor_id and actor_command == 19:
				combat_state = _empty_combat_state()
				state_changed.emit(&"combat_state")
			mark_actor_changed(actor_id)
	state_changed.emit(&"actors")

func _fail_closed_run(payloads: Array, reason: String) -> void:
	push_error("Native reducer run failed (%s); this session continues on the GDScript reducer" % reason)
	_set_actor_reducer(null, "gdscript")
	_reducer_stats.native_failures = int(_reducer_stats.native_failures) + 1
	_reducer_stats.last_failure = reason
	for payload: PackedByteArray in payloads:
		_reduce_actor_commands_script(payload)

func _flush_command_run_deferred() -> void:
	_command_run_flush_queued = false
	flush_actor_commands()

func _try_native_actor_commands(command: int,
		payload: PackedByteArray) -> bool:
	if _native_crowd_reducer == null or command != EloriaProtocol.ServerMessage.ADD_ACTOR_COMMAND:
		return false
	if _command_runs:
		# A malformed packet takes the original path, which reports it; the
		# run before it is reduced first.
		if payload.size() % 3 != 0:
			flush_actor_commands()
			return false
		if not _command_run_flush_queued:
			_command_run_flush_queued = true
			_flush_command_run_deferred.call_deferred()
		_command_run.append(payload)
		_command_run_records += payload.size() / 3
		if _command_run_records >= RUN_FLUSH_RECORDS:
			flush_actor_commands()
		return true
	var result: Dictionary = _native_crowd_reducer.call(
		"reduce_packet", actors, payload, local_actor_id) as Dictionary
	if str(result.get("status", "fallback")) != "ok":
		return false
	var native_changed_ids: PackedInt32Array = result.get(
		"changed_ids", PackedInt32Array()) as PackedInt32Array
	for actor_id: int in native_changed_ids:
		mark_actor_changed(actor_id)
	_stamp_native_steps(payload)
	state_changed.emit(&"actors")
	return true

## A field discovery is a local tracking choice. The saved pact itself is
## always supplied by the server, including after a hunt or an offering.
func pact_target() -> Dictionary:
	if not tracked_pact.is_empty():
		for row: Dictionary in companion_book.get("rows", []):
			if row.get("species") == tracked_pact and row.has("pact") and not row.pact.learned and row.pact.method != "trial":
				return row
	return {}

func track_pact(species: String) -> void:
	tracked_pact = species
	if pact_target().is_empty(): tracked_pact = ""
	state_changed.emit(&"pact_tracking")

## The server said it was built against a different package than the one this
## machine loaded. Said out loud in the console because it is not something the
## client can fix and not something it should hide: nothing about the map is
## trustworthy afterwards, and the symptoms - a door in the wrong place, a
## portal that goes nowhere - look like anything but a stale install.
##
## Installed as a sink rather than checked after the packet, because the two
## halves arrive in either order: the digest can land while the map is still
## being hashed, or minutes after it finished.
func _on_map_digest_mismatch(map_id: String, server: String, local: String) -> void:
	append_local_message(("The %s map here is not the one the server expects "
		+ "(server %s, this install %s). Update the client.") % [
		map_id, server.substr(0, 12), local.substr(0, 12)])

func _on_connection_state_changed(value: String) -> void:
	# The packets of a pending run arrived before this change (a dropped link
	# clears the actors below): reduce them first, as they were reduced then.
	flush_actor_commands()
	connection_state = value
	# "reconnecting" is a waiting state between a drop and the next attempt.
	# The world was already cleared by the "disconnected" that preceded it, so
	# it must not clear anything a second time.
	if value == "disconnected":
		authenticated = false
		local_actor_id = -1
		ranging_target = -1
		creature_attackers.clear()
		ranked_creatures.clear()
		actors.clear()
		actor_roster_generation += 1
		inventory.clear()
		enchanting_recovery.clear()
		enchanting.clear()
		item_glows.clear()
		gear_sets.clear()
		companions.clear()
		companion_book.clear()
		tracked_pact = ""
		enchanting_available = false
		equipment_mixing_available = false
		enchanting_recovery_available = false
		inventory_text = ""
		inventory_cooldowns.clear()
		_item_cooldowns.clear()
		_removed_cooldown_items.clear()
		active_spells.clear()
		last_spell_result.clear()
		death.clear()
		pending_spell_target = ""
		stats.clear()
		game_minute = 0
		game_minute_anchor_msec = 0
		game_minute_interval_msec = 0
		server_timestamp = 0
		# Keep the conversation visible while the player waits in the disconnect
		# console. Explicit logout clears it before another account can sign in.
		if not Network.is_session_disconnect():
			chat_lines.clear()
			chat_history.clear()
			active_channels = [0, 0, 0]
			active_channel_index = 0
		current_map = ""
		adjacent_maps.clear()
		lantern_tutorial.clear()
		skill_training.clear()
		button_run_link.clear()
		button_run.clear()
		campaign.clear()
		selected_actor_id = -1
		techniques.clear()
		autocast.clear()
		combat_tactics.clear()
		player_tactics_active = false
		player_tactics_profile = ""
		npc_dialogue = {"open": false, "name": "", "text": "", "options": [],
			"quest": false, "quest_id": 0}
		trade = _empty_trade_state()
		storage = _empty_storage_state()
		ground_bags.clear()
		ground_bag = _empty_ground_bag_state()
		reading = _empty_reading_state()
		known_knowledge.clear()
		selected_knowledge = -1
		knowledge_text = ""
		marketplace = _empty_marketplace_state()
		merchant = _empty_merchant_state()
		quest_journal.clear()
		contracts_board.clear()
		quest_archive.clear()
		quest_notes.clear()
		quest_gestures.clear()
		forge_score.clear()
		quest_watches.clear()
		rumour_link.clear()
		quest_visits.clear()
		# The catalog half is per-profile and the mask is per-character, so a
		# logout clears both rather than carrying one into the next session.
		degraded_item_names.clear()
		worn_slots_mask = 0
		achievements_state = {"counters": [], "completed": []}
		achievements_catalog = {"worn_title": "", "entries": []}
		_achievements_known = false
		leaderboard.clear()
		gauntlet_ready.clear()
		gauntlet_loot.clear()
		gauntlet_progress.clear()
		gauntlet_progress_anchor_msec = 0
		descent.clear()
		descent_anchor_msec = 0
		descent_reward.clear()
		descent_layouts.clear()
		descent_layout_run = ""
		actor_titles.clear()
		actor_occupations.clear()
		actor_mounts.clear()
		_mount_handoffs.clear()
		mount_deltas.reset()
		_unseen_mount_rows.clear()
		presence.reset()
		server_clock.reset()
		_frame_stamps_seen = false
		quest_offer_actors.clear()
		quest_handin_actors.clear()
		quest_clocks.clear()
		experience64.clear()
		# Per profile rather than per character, but a different server may
		# size its creatures differently, so it is cleared with the rest.
		actor_footprints.clear()
		# Cleared on logout, not on a map change: a party outlives walking
		# through a portal, and the server re-states it at login either way.
		party = _empty_party_state()
		# Cleared with the party and for the same reason: a guild belongs to
		# the character who was logged in, and the server restates it at login.
		guild = _empty_guild_state()
		item_detail = {"open": false}
		almanac = {}
		fires = {}
		weather = {"kind": 0, "intensity": 0}
		weather_state = {}
		quest_dialogue = false
		current_quest_id = 0
		finished_quests = []
		quest_titles.clear()
		_quest_finish = {}
		_quest_finish_serial += 1
		_quest_detail = {}
		_journal_left = {}
		buddies = {}
		friend_requests = {}
		world_objects = {}
		teleporters = []
		inventory_names.clear()
		inventory_state = {"gold": 0, "carried": 0, "capacity": 0, "items": []}
		combat_state = _empty_combat_state()
		mail.clear()
		navigation = _empty_navigation_state()
		special_events.clear()
		map_objects.clear()
		map_markers.clear()
		beacon_moth.clear()
		_pending_map_marker_removals.clear()
		player_info = _empty_player_info()
		spell_power.clear()
		harvest = _empty_harvest_state()
		popup = _empty_popup_state()
		_pending_text_popups.clear()
		perks.clear()
		perk_catalog.clear()
		attributes.clear()
		counter_layout = {
			"categories": [], "breakdowns": {}, "achievements": []}
		mix_state = _empty_mix_state()
		activity_counters.clear()
		activity_counter_order.clear()
		invasion_assistant = {"open": false}
	state_changed.emit(&"connection")

func _empty_mix_state() -> Dictionary:
	return {"served": false, "near_storage": false, "running": false,
		"remaining": 0, "made": 0, "output": "", "interrupted": false}

func _queue_map_marker_removal(marker_id: int) -> void:
	# Unknown ids and repeated removes must not create or extend a deadline.
	if not map_markers.has(marker_id) or _pending_map_marker_removals.has(marker_id):
		return
	var timer: SceneTreeTimer = get_tree().create_timer(
		MAP_MARKER_REFRESH_GRACE, true, false, true)
	_pending_map_marker_removals[marker_id] = timer
	timer.timeout.connect(func() -> void:
		# ADD or disconnect cancels this particular removal. A subsequent
		# REMOVE for the same id owns a different timer and its own deadline.
		if _pending_map_marker_removals.get(marker_id) != timer:
			return
		_pending_map_marker_removals.erase(marker_id)
		if map_markers.erase(marker_id):
			state_changed.emit(&"map_markers"), CONNECT_ONE_SHOT)

func _set_ranging_target(id: int) -> void:
	if ranging_target == id: return
	var shooter: Dictionary = actors.get(local_actor_id, {})
	if ranging_target > 0 and shooter.get("aiming_at", -1) == ranging_target:
		shooter.aiming_at = -1
		mark_actor_changed(local_actor_id)
		state_changed.emit(&"actors")
	ranging_target = id
	state_changed.emit(&"ranging_target")

func _on_packet(command: int, payload: PackedByteArray) -> void:
	# A pending command run is reduced before anything else is handled, so
	# every other packet sees the actors as the packets before it left them.
	if not _command_run.is_empty() and command != EloriaProtocol.ServerMessage.ADD_ACTOR_COMMAND:
		flush_actor_commands()
	# A whole riding table spread over frames ends at the first packet that is
	# not one of them (mount_delta_state.gd).
	if command != EloriaProtocol.ServerMessage.ELORIA_MOUNT_DELTAS and mount_deltas.full_open():
		_close_mount_table()
	var boundary: Dictionary = Network.coordinates.before_packet(command, EloriaProtocol.ServerMessage.CHANGE_MAP)
	if not boundary.ok:
		Network.fail_coordinate_context(boundary.error)
		return
	if command == EloriaProtocol.ServerMessage.ELORIA_COORDINATE_CONTEXT:
		var context: Dictionary = Network.coordinates.receive(payload)
		if not context.ok:
			Network.fail_coordinate_context(context.error)
		elif not Network.coordinates.pending.is_empty():
			Network.clear_coordinate_intents()
		return
	if Network.coordinates.selected and command == EloriaProtocol.ServerMessage.ADD_ACTOR_COMMAND and not Network.coordinates.ready():
		Network.fail_coordinate_context("coordinate_no_active_context")
		return
	if _try_native_actor_commands(command, payload):
		return
	var event := EloriaProtocol.decode_server(command, payload, Network.coordinates.selected)
	if event.type == "change_map":
		var committed: Dictionary = Network.coordinates.commit(str(event.map_name))
		if not committed.ok:
			Network.fail_coordinate_context(committed.error)
			return
	var converted: Dictionary = Network.coordinates.convert(event)
	if not converted.ok:
		Network.fail_coordinate_context(converted.error)
		return
	event = converted.event
	match event.type:
		"invasion_assistant":
			var update: Dictionary = (event.state as Dictionary).duplicate(true)
			var kind: String = str(update.get("kind", ""))
			invasion_assistant["open"] = true
			invasion_assistant[kind] = update
			invasion_assistant["last_kind"] = kind
			state_changed.emit(&"invasion_assistant")
		"login_ok":
			authenticated = true
			login_succeeded.emit()
			state_changed.emit(&"authentication")
		"login_error":
			authenticated = false
			login_failed.emit(event.message)
			state_changed.emit(&"authentication")
		"create_character_ok":
			character_created.emit()
		"create_character_error":
			character_creation_failed.emit(event.message)
		"you_are":
			local_actor_id = event.actor_id
			mark_actor_changed(local_actor_id)
			state_changed.emit(&"local_actor")
		"clock_sync":
			server_timestamp = int(event.server_timestamp)
			last_clock_sync_msec = Time.get_ticks_msec()
			state_changed.emit(&"clock")
		"new_minute":
			var minute_arrived_msec: int = Time.get_ticks_msec()
			# Only a minute that follows the last one measures the pace. An
			# invasion master's #set_clock jumps the clock, and the time since
			# the previous minute says nothing about how fast it is running.
			if (game_minute_anchor_msec > 0
					and int(event.minute) == (game_minute + 1) % 360):
				game_minute_interval_msec = (minute_arrived_msec
					- game_minute_anchor_msec)
			game_minute = int(event.minute)
			game_minute_anchor_msec = minute_arrived_msec
			state_changed.emit(&"clock")
		"change_map":
			current_map = event.map_name
			gauntlet_progress.clear()
			gauntlet_progress_anchor_msec = 0
			state_changed.emit(&"gauntlet_progress")
			_begin_mount_handoff()
			presence.clear_map(current_map)
			_unseen_mount_rows.clear()
			# The new map's objects arrive in their own packet; anything held
			# for the old map is stale the moment the change lands.
			map_objects.clear()
			harvest = _empty_harvest_state()
			marketplace = _empty_marketplace_state()
			merchant = _empty_merchant_state()
			combat_state = _empty_combat_state()
			_set_ranging_target(-1)
			creature_attackers.clear()
			# Actors are the server's to keep or clear: a teleport sends
			# KILL_ALL_ACTORS ahead of the change, a seamless land crossing keeps
			# every actor the client shows and re-files them on its side. The
			# handles of the old map's neighbours are stale, and named afresh.
			adjacent_maps.clear()
			if Network.coordinates.selected:
				adjacent_maps = Network.coordinates.handles.duplicate()
			selected_actor_id = -1
			npc_dialogue = {"open": false, "name": "", "text": "",
				"options": [], "quest": false, "quest_id": 0}
			pending_spell_target = ""
			trade = _empty_trade_state()
			storage = _empty_storage_state()
			ground_bags.clear()
			ground_bag = _empty_ground_bag_state()
			state_changed.emit(&"map_objects")
			state_changed.emit(&"harvest")
			state_changed.emit(&"marketplace")
			state_changed.emit(&"merchant")
			state_changed.emit(&"combat_state")
			state_changed.emit(&"map")
		"adjacent_maps":
			adjacent_maps = (event.maps as Dictionary).duplicate()
			state_changed.emit(&"adjacent_maps")
		"actor_spawn":
			# Which map the actor stands on: its packet's handle names a neighbour,
			# 0 the map the client stands on. Resolved here, once, so neither a
			# change of map nor a new handle table can re-tag it.
			var map_handle: int = int(event.get("map_handle", 0))
			if not Network.coordinates.selected:
				event["map"] = str(adjacent_maps.get(map_handle, current_map)) if map_handle > 0 else current_map
			actors[event.actor_id] = event
			if RankStyle.is_ranked_creature(event):
				ranked_creatures[event.actor_id] = RankStyle.is_rare_spawn(event)
			else:
				ranked_creatures.erase(event.actor_id)
			_restore_unseen_mount(int(event.actor_id))
			_settle_mount_handoff(int(event.actor_id))
			mark_actor_changed(int(event.actor_id))
			state_changed.emit(&"actors")
		"remove_actor":
			_hand_over_removed(event.actor_ids)
			for removed_actor_value: Variant in event.actor_ids:
				var removed_actor_id: int = int(removed_actor_value)
				actors.erase(removed_actor_id)
				creature_attackers.erase(removed_actor_id)
				ranked_creatures.erase(removed_actor_id)
				mark_actor_changed(removed_actor_id)
				actor_occupations.erase(removed_actor_id)
				actor_mounts.erase(removed_actor_id)
				_mount_handoffs.erase(removed_actor_id)
				quest_offer_actors.erase(removed_actor_id)
				quest_handin_actors.erase(removed_actor_id)
				if ranging_target == removed_actor_id or local_actor_id == removed_actor_id:
					_set_ranging_target(-1)
				if selected_actor_id == removed_actor_id:
					selected_actor_id = -1
					state_changed.emit(&"selection")
			state_changed.emit(&"actors")
		"clear_actors":
			Network.coordinate_route_cancelled.emit()
			ranging_target = -1
			creature_attackers.clear()
			ranked_creatures.clear()
			actors.clear()
			actor_roster_generation += 1
			actor_occupations.clear()
			actor_mounts.clear()
			_mount_handoffs.clear()
			_unseen_mount_rows.clear()
			# A relocation: the dots go with the actors, and the server's next
			# presence follows its introductions.
			presence.clear_map(current_map)
			quest_offer_actors.clear()
			quest_handin_actors.clear()
			state_changed.emit(&"actors")
		"actor_commands":
			for raw_command_event: Variant in event.commands:
				var command_event: Dictionary = raw_command_event as Dictionary
				var actor_id: int = int(command_event.get("actor_id", -1))
				if actors.has(actor_id):
					var actor_command: int = int(command_event.get("command", 0))
					var actor: Dictionary = actors[actor_id]
					actors[actor_id] = ActorReducer.apply_command(actor, actor_command)
					_stamp_step(actor_id, actor_command)
					if actor_id == local_actor_id and actor_command == 19:
						combat_state = _empty_combat_state()
						state_changed.emit(&"combat_state")
					mark_actor_changed(actor_id)
			state_changed.emit(&"actors")
		"actor_wear":
			var wear_actor_id: int = int(event.actor_id)
			if actors.has(wear_actor_id):
				var wear_actor: Dictionary = actors[wear_actor_id]
				var wear_visuals: Dictionary = (wear_actor.get("equipment_visuals", {}) as Dictionary).duplicate()
				if wear_actor_id == local_actor_id and int(wear_visuals.get(int(event.part), -1)) != int(event.visual_id):
					sound_requested.emit({"name":"equip_gear", "gain":0.6})
				wear_visuals[int(event.part)] = int(event.visual_id)
				wear_actor["equipment_visuals"] = wear_visuals
				var wear_fallback_parts: Array = (wear_actor.get("equipment_fallback_parts", []) as Array).duplicate()
				if not wear_fallback_parts.has(int(event.part)):
					wear_fallback_parts.append(int(event.part))
				wear_actor["equipment_fallback_parts"] = wear_fallback_parts
				actors[wear_actor_id] = wear_actor
				mark_actor_changed(wear_actor_id)
				state_changed.emit(&"actors")
		"actor_unwear":
			var unwear_actor_id: int = int(event.actor_id)
			if actors.has(unwear_actor_id):
				var unwear_actor: Dictionary = actors[unwear_actor_id]
				var unwear_visuals: Dictionary = (unwear_actor.get("equipment_visuals", {}) as Dictionary).duplicate()
				unwear_visuals.erase(int(event.part))
				unwear_actor["equipment_visuals"] = unwear_visuals
				var unwear_fallback_parts: Array = (unwear_actor.get("equipment_fallback_parts", []) as Array).duplicate()
				unwear_fallback_parts.erase(int(event.part))
				unwear_actor["equipment_fallback_parts"] = unwear_fallback_parts
				actors[unwear_actor_id] = unwear_actor
				mark_actor_changed(unwear_actor_id)
				state_changed.emit(&"actors")
		"actor_damage":
			_apply_actor_health_delta(int(event.actor_id), -int(event.amount))
		"actor_heal":
			_apply_actor_health_delta(int(event.actor_id), int(event.amount))
		"actor_max_health":
			var health_actor_id: int = int(event.actor_id)
			if actors.has(health_actor_id):
				var health_actor: Dictionary = actors[health_actor_id]
				health_actor["max_health"] = int(event.max_health)
				health_actor["health"] = mini(int(health_actor.get("health", 0)),
					int(event.max_health))
				actors[health_actor_id] = health_actor
				mark_actor_changed(health_actor_id)
				state_changed.emit(&"actors")
				if health_actor_id == local_actor_id:
					stats["max_health"] = int(event.max_health)
					stats["health"] = int(health_actor.get("health", 0))
					state_changed.emit(&"stats")
		"stats":
			var previous := stats
			stats = (event.values as Dictionary).duplicate(true)
			if not previous.is_empty():
				sheet_replaced.emit(previous, stats)
			_refresh_reading()
			state_changed.emit(&"stats")
		"partial_stats":
			for stat_key_value: Variant in event.values:
				var stat_key: String = str(stat_key_value)
				var next_value: int = int(event.values[stat_key_value])
				var had_previous: bool = stats.has(stat_key)
				var previous_value: int = int(stats.get(stat_key, next_value))
				stats[stat_key] = next_value
				if had_previous:
					_emit_stat_feedback(stat_key, previous_value, next_value)
			_refresh_reading()
			state_changed.emit(&"stats")
		"inventory":
			_removed_cooldown_items.clear()
			var previous_inventory := inventory.duplicate()
			inventory.clear()
			for raw_item: Variant in event.items:
				var item: Dictionary = raw_item as Dictionary
				inventory[int(item.get("slot", -1))] = item
			for slot: Variant in inventory_names.keys():
				if not inventory.has(slot) or int(inventory[slot].get("image_id", -1)) != int(
						(previous_inventory.get(slot, {}) as Dictionary).get("image_id", -2)):
					inventory_names.erase(slot)
			_inventory_updated()
		"inventory_update":
			var updated_item: Dictionary = event.item as Dictionary
			var updated_slot := int(updated_item.get("slot", -1))
			var previous_item: Dictionary = inventory.get(updated_slot, {}) as Dictionary
			_removed_cooldown_items.erase(updated_slot)
			if int(updated_item.get("quantity", 0)) <= 0 and not previous_item.is_empty():
				_removed_cooldown_items[updated_slot] = previous_item
			if int(previous_item.get("image_id", -1)) != int(updated_item.get("image_id", -2)):
				inventory_names.erase(updated_slot)
			inventory[int(updated_item.get("slot", -1))] = updated_item
			_inventory_updated()
		"inventory_remove":
			for raw_slot: Variant in event.slots:
				if inventory.has(int(raw_slot)):
					_removed_cooldown_items[int(raw_slot)] = inventory[int(raw_slot)]
				inventory.erase(int(raw_slot))
				inventory_names.erase(int(raw_slot))
			_inventory_updated()
		"inventory_text":
			inventory_text = str(event.text)
			inventory_text_color = int(event.get("color", 5))
			_inventory_text_generation += 1
			_expire_inventory_text(_inventory_text_generation)
			state_changed.emit(&"inventory_text")
		"ground_bag":
			var bag: Dictionary = {"bag_id": int(event.bag_id),
				"x": int(event.x), "y": int(event.y)}
			ground_bags[int(event.bag_id)] = bag
			state_changed.emit(&"ground_bags")
		"ground_bags":
			ground_bags.clear()
			for raw_bag: Variant in event.bags:
				var listed_bag: Dictionary = raw_bag as Dictionary
				ground_bags[int(listed_bag.get("bag_id", -1))] = listed_bag.duplicate(true)
			state_changed.emit(&"ground_bags")
		"ground_bag_destroy":
			var destroyed_bag_id: int = int(event.bag_id)
			ground_bags.erase(destroyed_bag_id)
			if int(ground_bag.get("bag_id", -1)) == destroyed_bag_id:
				ground_bag = _empty_ground_bag_state()
				state_changed.emit(&"ground_bag")
			state_changed.emit(&"ground_bags")
		"ground_items":
			var ground_items: Dictionary = {}
			for raw_ground_item: Variant in event.items:
				var ground_item: Dictionary = raw_ground_item as Dictionary
				ground_items[int(ground_item.get("position", -1))] = ground_item
			ground_bag["items"] = ground_items
			ground_bag["open"] = true
			state_changed.emit(&"ground_bag")
		"ground_item":
			var new_ground_item: Dictionary = event.item as Dictionary
			var current_ground_items: Dictionary = (ground_bag.get("items", {}) as Dictionary).duplicate(true)
			current_ground_items[int(new_ground_item.get("position", -1))] = new_ground_item
			ground_bag["items"] = current_ground_items
			ground_bag["open"] = true
			state_changed.emit(&"ground_bag")
		"ground_item_remove":
			var remaining_ground_items: Dictionary = (ground_bag.get("items", {}) as Dictionary).duplicate(true)
			remaining_ground_items.erase(int(event.position))
			ground_bag["items"] = remaining_ground_items
			state_changed.emit(&"ground_bag")
		"ground_bag_close":
			ground_bag = _empty_ground_bag_state()
			state_changed.emit(&"ground_bag")
		"knowledge_list":
			known_knowledge.clear()
			for raw_index: Variant in event.known:
				known_knowledge.append(int(raw_index))
			state_changed.emit(&"knowledge")
			# Spell families are learned from tomes, so the spell windows
			# re-ask what is castable whenever the knowledge list moves.
			state_changed.emit(&"spells")
		"new_knowledge":
			var new_knowledge_index: int = int(event.index)
			if not known_knowledge.has(new_knowledge_index):
				known_knowledge.append(new_knowledge_index)
				known_knowledge.sort()
			state_changed.emit(&"knowledge")
			state_changed.emit(&"spells")
		"knowledge_text":
			knowledge_text = str(event.text)
			state_changed.emit(&"knowledge")
		"trade_partner":
			trade["open"] = true
			trade["partner"] = str(event.name)
			trade["storage_available"] = bool(event.storage_available)
			trade["source_inventory"] = {}
			trade["own_offers"] = {}
			trade["other_offers"] = {}
			trade["own_accepts"] = 0
			trade["other_accepts"] = 0
			state_changed.emit(&"trade")
		"trade_inventory":
			var source_inventory: Dictionary = {}
			for raw_trade_item: Variant in event.items:
				var trade_item: Dictionary = raw_trade_item as Dictionary
				source_inventory[int(trade_item.get("slot", -1))] = trade_item
			trade["source_inventory"] = source_inventory
			trade["open"] = true
			state_changed.emit(&"trade")
		"trade_object":
			var offers_key: String = "other_offers" if bool(event.other) else "own_offers"
			var offers: Dictionary = (trade.get(offers_key, {}) as Dictionary).duplicate(true)
			var offer_slot: int = int(event.slot)
			var prior_quantity: int = 0
			var prior_offer_value: Variant = offers.get(offer_slot)
			if prior_offer_value is Dictionary:
				prior_quantity = int((prior_offer_value as Dictionary).get("quantity", 0))
			offers[offer_slot] = {"image_id": int(event.image_id),
				"quantity": prior_quantity + int(event.quantity),
				"source_type": int(event.source_type), "slot": offer_slot}
			trade[offers_key] = offers
			state_changed.emit(&"trade")
		"trade_remove":
			var remove_key: String = "other_offers" if bool(event.other) else "own_offers"
			var remove_offers: Dictionary = (trade.get(remove_key, {}) as Dictionary).duplicate(true)
			var remove_slot: int = int(event.slot)
			var remove_value: Variant = remove_offers.get(remove_slot)
			if remove_value is Dictionary:
				var remove_offer: Dictionary = (remove_value as Dictionary).duplicate(true)
				var remaining: int = int(remove_offer.get("quantity", 0)) - int(event.quantity)
				if remaining > 0:
					remove_offer["quantity"] = remaining
					remove_offers[remove_slot] = remove_offer
				else:
					remove_offers.erase(remove_slot)
			trade[remove_key] = remove_offers
			state_changed.emit(&"trade")
		"trade_accept":
			# The server reports the phase; the client does not infer it by
			# counting packets. A duplicate or reordered accept therefore
			# cannot leave the two sides disagreeing about the trade.
			var accept_key: String = "other_accepts" if bool(event.other) else "own_accepts"
			trade[accept_key] = clampi(int(event.phase), 0, 2)
			state_changed.emit(&"trade")
		"trade_reject":
			var reject_key: String = "other_accepts" if bool(event.other) else "own_accepts"
			trade[reject_key] = 0
			state_changed.emit(&"trade")
		"trade_exit":
			trade = _empty_trade_state()
			state_changed.emit(&"trade")
		"storage_categories":
			# An empty category list closes storage when its source is out of reach.
			if (event.categories as Array).is_empty():
				close_storage()
				return
			storage["open"] = true
			storage["categories"] = (event.categories as Array).duplicate(true)
			storage["text"] = ""
			# A fresh window: drop descriptions of whatever was open before,
			# so a stale row can never be filtered or sorted into this one.
			storage["described"] = {}
			state_changed.emit(&"storage")
		"storage_items":
			var incoming_category: int = int(event.category_id)
			if incoming_category != int(storage.get("category_id", -1)):
				storage["described"] = {}
			storage["items_category_id"] = incoming_category
			var storage_items: Dictionary = (storage.get("items", {}) as Dictionary).duplicate(true)
			if not bool(event.update):
				storage_items.clear()
			for raw_storage_item: Variant in event.items:
				var storage_item: Dictionary = raw_storage_item as Dictionary
				var storage_position: int = int(storage_item.get("position", -1))
				if int(storage_item.get("quantity", 0)) > 0:
					storage_items[storage_position] = storage_item
				else:
					storage_items.erase(storage_position)
			storage["items"] = storage_items
			storage["category_id"] = int(event.category_id)
			storage["open"] = true
			state_changed.emit(&"storage")
		"storage_state":
			storage["read_only"] = bool(event.get("read_only", false))
			# Keyed by position so it lines up with the stock storage packet.
			# A category the server re-describes replaces its rows outright.
			var described: Dictionary = {}
			for raw_row: Variant in event.rows:
				var row: Dictionary = raw_row as Dictionary
				described[int(row.get("position", -1))] = row
			storage["described"] = described
			storage["described_category_id"] = int(event.category_id)
			storage["category_id"] = int(event.category_id)
			if bool(event.get("enchanted_sent", false)):
				_offer_enchanting_recovery()
			state_changed.emit(&"storage")
		"storage_instances":
			_offer_enchanting_recovery()
			if bool(storage.get("open", false)):
				storage["instances"] = (event.state as Dictionary).duplicate(true)
				state_changed.emit(&"storage_instances")
		"enchanting_recovery":
			_offer_enchanting_recovery()
			enchanting_recovery = (event.state as Dictionary).duplicate(true)
			state_changed.emit(&"enchanting_recovery")
		"enchanting":
			_offer_enchanting_recovery()
			enchanting = (event.state as Dictionary).duplicate(true)
			enchanting_available = bool(enchanting.enabled)
			equipment_mixing_available = bool(enchanting.crafting_supported)
			state_changed.emit(&"enchanting")
		"storage_text":
			storage["text"] = str(event.text)
			state_changed.emit(&"storage")
		"item_cooldowns":
			# Slots identify the item at receipt, not the lifetime of the timer.
			# Merge announcements: the server does not resend the active set.
			var received_msec: int = Time.get_ticks_msec()
			for raw_cooldown: Variant in event.cooldowns:
				var cooldown: Dictionary = raw_cooldown as Dictionary
				var slot: int = int(cooldown.get("slot", -1))
				var item: Dictionary = inventory.get(slot, {})
				if int(item.get("quantity", 0)) <= 0:
					item = _removed_cooldown_items.get(slot, {})
				if item.is_empty():
					continue
				var maximum_seconds: int = int(cooldown.get("maximum_seconds", 0))
				var remaining_seconds: int = int(cooldown.get("remaining_seconds", 0))
				_item_cooldowns[_inventory_cooldown_item_key(item)] = {
					"maximum_msec": maximum_seconds * 1000,
					"end_msec": received_msec + remaining_seconds * 1000}
			_refresh_inventory_cooldowns()
			state_changed.emit(&"inventory_cooldowns")
		"spell_result":
			last_spell_result = {"status": int(event.status), "spell_id": int(event.spell_id)}
			if int(event.status) == 1:
				sound_requested.emit({"name": "spell_cast"})
			# Local aiming has not submitted its cast yet, so this reply belongs
			# to an earlier request (including cancel when replacing a spell).
			# Keep its target and channel pose; otherwise the next click attacks.
			if not Network.magic_pending.is_empty():
				pending_spell_target = "actor" if Network.magic_scope == "target" else "location"
				state_changed.emit(&"spells")
				return
			var spell_action: StringName = &""
			match int(event.status):
				4:
					pending_spell_target = "actor"
					# A target prompt has no recipient/facing yet. The server
					# starts its channel after the click and approach.
				5:
					pending_spell_target = "location"
					spell_action = &"cast_channel_enter"
				_:
					pending_spell_target = ""
					spell_action = SpellPresentation.action_for_spell(int(event.spell_id)) if int(event.status) == 1 else &"cast_exit"
			if int(event.status) == 1 and int(event.get("visual_effect", 255)) != 255:
				var resolved_action := SpellPresentation.action_for_effect(int(event.visual_effect))
				if not resolved_action.is_empty():
					spell_action = resolved_action
			var presentation := {"actor_id": local_actor_id, "action": spell_action}
			if event.has("power"):
				last_spell_result["power"] = int(event.power)
				presentation["power"] = int(event.power)
			if event.has("visual_effect"): presentation["visual_effect"] = int(event.visual_effect)
			if not spell_action.is_empty(): actor_animation_requested.emit(presentation)
			state_changed.emit(&"spells")
		"missile":
			# Aiming is state - the shooter is still drawing - and it lives on
			# the actor it describes, so it disappears with them. Loosing is
			# an event, and it ends the aim the server stated before it.
			var shooter_id: int = int(event.source_actor_id)
			if actors.has(shooter_id):
				var shooter: Dictionary = actors[shooter_id] as Dictionary
				shooter["aiming_at"] = (-1 if bool(event.fired)
					else int(event.target_actor_id))
				actors[shooter_id] = shooter
				mark_actor_changed(shooter_id)
				state_changed.emit(&"actors")
			if bool(event.fired):
				missile_fired.emit({"source_actor_id": shooter_id,
					"target_actor_id": int(event.target_actor_id)})
			else:
				actor_animation_requested.emit({"actor_id": shooter_id, "action": "ranged_draw"})
		"world_object":
			if bool(event.replace):
				world_objects.clear()
			for raw_object: Variant in event.objects as Array:
				var placed: Dictionary = raw_object as Dictionary
				world_objects[int(placed.object_id)] = placed.duplicate(true)
			state_changed.emit(&"world_objects")
		"world_object_removed":
			if world_objects.erase(int(event.object_id)):
				state_changed.emit(&"world_objects")
		"teleporters":
			teleporters = (event.tiles as Array[Vector2i]).duplicate()
			state_changed.emit(&"teleporters")
		"teleport":
			teleport_seen.emit({"arriving": bool(event.arriving),
				"x": int(event.x), "y": int(event.y)})
		"buddy":
			var buddy_name: String = str(event.name)
			match str(event.event):
				"incoming", "outgoing":
					buddies.erase(buddy_name)
					friend_requests[buddy_name] = str(event.event)
				"added":
					friend_requests.erase(buddy_name)
					if not buddies.has(buddy_name):
						buddies[buddy_name] = false
				"removed":
					friend_requests.erase(buddy_name)
					buddies.erase(buddy_name)
				"online", "offline":
					if buddies.has(buddy_name):
						buddies[buddy_name] = event.event == "online"
			state_changed.emit(&"buddies")
		"quest_dialogue_next":
			quest_dialogue = true
			state_changed.emit(&"quest_dialogue")
		"quest_id":
			if bool(event.finished):
				var done: int = int(event.quest_id)
				if not finished_quests.has(done):
					finished_quests.append(done)
				if current_quest_id == done:
					current_quest_id = 0
				state_changed.emit(&"quest_dialogue")
				_quest_finished(done)
			else:
				current_quest_id = int(event.quest_id)
				_quest_named_msec = Time.get_ticks_msec()
				state_changed.emit(&"quest_dialogue")
		"weather":
			weather = {"kind": int(event.kind),
				"intensity": int(event.intensity)}
			weather_state = {}
			state_changed.emit(&"weather")
		"weather_state":
			# The legacy pair kept beside it, as a server without the state
			# would have said it: anything falling is rain, a storm if it
			# lightens; cloud and fog are a clear sky to that pair.
			var target: Array = event.target
			var falling: bool = int(target[0]) > 0 and int(target[1]) > 0
			weather = {"kind": (2 if int(target[6]) > 0 else 1) if falling else 0,
				"intensity": int(target[1]) if falling else 0}
			weather_state = {"current": event.current, "target": event.target,
				"seconds": float(event.seconds), "name": str(event.name),
				"at_msec": Time.get_ticks_msec()}
			state_changed.emit(&"weather")
		"rain":
			# The legacy signal. It carries no kind, so it only ever confirms
			# what the sky frame already said or stops the rain outright -
			# it never invents a storm the whole-sky frame did not state.
			if not bool(event.falling):
				weather = {"kind": 0, "intensity": 0}
				state_changed.emit(&"weather")
			elif int(weather.get("kind", 0)) == 0:
				weather = {"kind": 1, "intensity": int(event.intensity)}
				state_changed.emit(&"weather")
		"thunder":
			thunder_struck.emit(int(event.severity))
		"fire":
			var fire_tile := Vector2i(int(event.x), int(event.y))
			if bool(event.burning):
				fires[fire_tile] = int(event.kind)
			else:
				fires.erase(fire_tile)
			state_changed.emit(&"fires")
		"play_sound":
			sound_requested.emit({"name": str(event.name), "x": int(event.x),
				"y": int(event.y), "gain": float(event.gain)})
		"play_music":
			music_requested.emit(str(event.track))
		"ground_missile":
			# Aiming at a place is state on the shooter, the same as aiming at
			# an actor, so it clears the same way and disappears with them.
			var ground_shooter_id: int = int(event.source_actor_id)
			if actors.has(ground_shooter_id):
				var ground_shooter: Dictionary = actors[ground_shooter_id] as Dictionary
				ground_shooter["aiming_at"] = -1
				if bool(event.fired):
					ground_shooter.erase("aiming_at_tile")
				else:
					ground_shooter["aiming_at_tile"] = Vector2i(int(event.x), int(event.y))
				actors[ground_shooter_id] = ground_shooter
				mark_actor_changed(ground_shooter_id)
				state_changed.emit(&"actors")
			if bool(event.fired):
				ground_missile_fired.emit({
					"source_actor_id": ground_shooter_id,
					"x": int(event.x), "y": int(event.y)})
			else:
				actor_animation_requested.emit({"actor_id": ground_shooter_id, "action": "ranged_draw"})
		"actor_animation":
			actor_animation_requested.emit({"actor_id": int(event.actor_id),
				"action": str(event.action)})
		"special_effect":
			if event.effect == EloriaProtocol.CREATURE_FOCUS_EFFECT:
				if event.target_id == local_actor_id and local_actor_id > 0:
					if event.power == 1 and actors.has(event.actor_id):
						creature_attackers[event.actor_id] = true
						state_changed.emit(&"creature_attackers")
					elif event.power == 2:
						creature_attackers.erase(event.actor_id)
			elif event.effect == EloriaProtocol.RANGING_FOCUS_EFFECT:
				if event.actor_id == local_actor_id and event.target_id > 0:
					if event.power == 1 and actors.has(event.target_id):
						_set_ranging_target(event.target_id)
					elif event.power == 2 and ranging_target == event.target_id:
						_set_ranging_target(-1)
			else:
				special_effect_requested.emit({"effect": int(event.effect),
					"actor_id": int(event.actor_id),
					"target_id": int(event.target_id), "power": int(event.get("power", 1))})
		"actor_buffs":
			# Which visible effects an actor is under, stated per actor. Kept on
			# the actor rather than in a table of its own, so it disappears with
			# the actor it describes.
			var buffed_id: int = int(event.actor_id)
			if actors.has(buffed_id):
				var buffed: Dictionary = actors[buffed_id] as Dictionary
				buffed["buffs"] = int(event.buffs)
				actors[buffed_id] = buffed
				mark_actor_changed(buffed_id)
				state_changed.emit(&"actors")
		"active_spell":
			active_spells[int(event.buff_id)] = {
				"end_msec": Time.get_ticks_msec() + int(event.duration_seconds) * 1000}
			state_changed.emit(&"spells")
		"active_spell_list":
			active_spells.clear()
			for raw_buff: Variant in event.buffs:
				active_spells[int(raw_buff)] = {"end_msec": 0}
			state_changed.emit(&"spells")
		"remove_active_spell":
			active_spells.erase(int(event.buff_id))
			state_changed.emit(&"spells")
		"active_channels":
			active_channels = [0, 0, 0]
			var incoming_channels: Array = event.channels as Array
			for index: int in incoming_channels.size():
				if index < active_channels.size():
					active_channels[index] = int(incoming_channels[index])
				else:
					active_channels.append(int(incoming_channels[index]))
			active_channel_index = clampi(int(event.active_index), 0, 2)
			state_changed.emit(&"channels")
		"chat":
			if int(event.channel) in [0, 1, 3]:
				gameplay_message.emit(int(event.channel), str(event.text))
			# The arrival time rides with the line, the way Eternal Lands
			# stamps every chat line as it lands; rendering may show or hide it.
			var slot := int(event.channel) - 5
			var channel_number := int(active_channels[slot]) if slot >= 0 and slot < active_channels.size() else 0
			# A fourth membership shares legacy display slot 7. The server's
			# explicit numeric header is authoritative, not that display slot.
			if int(event.channel) in [5, 6, 7]:
				var text := str(event.text)
				var end := text.find("] ")
				if text.begins_with("[") and end > 1 and text.substr(1, end - 1).is_valid_int():
					channel_number = int(text.substr(1, end - 1))
			_record_chat_line({"channel": event.channel, "channel_number": channel_number, "text": event.text,
				"colour": int(event.get("colour", 0)),
				"text_runs": event.get("text_runs", []),
				"stamp": Time.get_time_string_from_system()})
			# Channel 255 is the server's read-only popup channel. Tutorial
			# lessons arrive here, not through DISPLAY_POPUP's choice packet.
			if int(event.channel) == 255:
				_show_popup_line(str(event.text), int(event.get("colour", 0)))
			else:
				_hear_quest_line(str(event.text))
		"npc_info":
			# The name, line and replies are separate messages. Never show
			# one speaker's answers under the next speaker's name.
			npc_dialogue = {"open":true, "name":event.name, "text":"", "options":[],
				"quest":false, "quest_id":0}
			state_changed.emit(&"npc_dialogue")
		"npc_text":
			npc_dialogue.erase("comparison")
			npc_dialogue["open"] = true
			npc_dialogue["text"] = event.text
			npc_dialogue["options"] = []
			# The flag describes exactly one line, so it is spent here rather
			# than left set: the next thing the NPC says is small talk again
			# unless the server flags that too.
			npc_dialogue["quest"] = quest_dialogue
			npc_dialogue["quest_id"] = current_quest_id if quest_dialogue else 0
			quest_dialogue = false
			state_changed.emit(&"npc_dialogue")
		"quest_choices":
			if _matches_quest_choices(event.state):
				npc_dialogue["comparison"] = event.state
				state_changed.emit(&"npc_dialogue")
		"npc_options":
			npc_dialogue.erase("comparison")
			npc_dialogue["open"] = true
			npc_dialogue["options"] = event.options
			state_changed.emit(&"npc_dialogue")
		"npc_close":
			npc_dialogue.erase("comparison")
			npc_dialogue["open"] = false
			npc_dialogue["options"] = []
			state_changed.emit(&"npc_dialogue")
		"quest_archive":
			quest_archive = event.entries
			state_changed.emit(&"quest_archive")
		"degraded_items":
			degraded_item_names.clear()
			for raw_name: Variant in event.names:
				degraded_item_names[str(raw_name)] = true
			state_changed.emit(&"degraded_items")
		"worn_slots":
			worn_slots_mask = int(event.mask)
			state_changed.emit(&"worn_slots")
		"achievements_state":
			achievements_state = {"counters": event.counters,
				"completed": event.completed}
			state_changed.emit(&"achievements_state")
		"achievements_catalog":
			var earned: Array[Dictionary] = _newly_earned_achievements(event.entries as Array)
			achievements_catalog = {"worn_title": str(event.worn_title),
				"entries": (event.entries as Array).duplicate()}
			_achievements_known = true
			state_changed.emit(&"achievements_catalog")
			_tell_achievements(earned)
		"actor_overtext":
			if not str(event.text).is_empty():
				actor_overtext.emit(int(event.actor_id), str(event.text), int(event.colour))
		"leaderboard":
			leaderboard = (event.data as Dictionary).duplicate(true)
			state_changed.emit(&"leaderboard")
		"actor_titles":
			# An empty title is a real row: it is how somebody who took theirs
			# off stops wearing it here too.
			for raw_title: Variant in event.titles as Array:
				var row: Dictionary = raw_title as Dictionary
				var actor_id: int = int(row.get("actor_id", 0))
				var worn: String = str(row.get("title", ""))
				if worn.is_empty():
					actor_titles.erase(actor_id)
				else:
					actor_titles[actor_id] = worn
			state_changed.emit(&"actor_titles")
		"mount_states":
			if str(event.map) == current_map:
				actor_mounts = (event.states as Dictionary).duplicate(true)
				_unseen_mount_rows.clear()
				for actor_id: int in _mount_handoffs.keys():
					_mount_handoffs[actor_id]["confirmed"] = true
					_settle_mount_handoff(actor_id)
				state_changed.emit(&"mount_states")
		"mount_update":
			_apply_mount_update(event)
		"server_time":
			_observe_frame_time(int(event.server_ms))
		"presence":
			# Always the map the client stands on: a change of map clears the
			# dots, and the new map's snapshot follows it.
			presence.apply_snapshot(current_map, event.ids, event.tiles, Time.get_ticks_msec())
			presence.set_header(int(event.cap), int(event.nearby_hidden))
			state_changed.emit(&"presence")
		"actor_occupations":
			# An empty row is honoured the way an empty title is: it takes the
			# line off rather than leaving the last one standing.
			for raw_row: Variant in event.occupations as Array:
				var occupation_row: Dictionary = raw_row as Dictionary
				var occupied_id: int = int(occupation_row.get("actor_id", 0))
				var occupation: String = str(occupation_row.get("occupation", "")).strip_edges()
				if occupation.is_empty():
					actor_occupations.erase(occupied_id)
				else:
					actor_occupations[occupied_id] = occupation
			state_changed.emit(&"actor_occupations")
		"quest_offers":
			quest_offer_actors.clear()
			for offered_id: int in event.actor_ids:
				quest_offer_actors[offered_id] = true
			state_changed.emit(&"quest_offers")
		"quest_handins":
			quest_handin_actors.clear()
			for handin_id: int in event.actor_ids:
				quest_handin_actors[handin_id] = true
			state_changed.emit(&"quest_handins")
		"isle_rumours":
			if event.state.view == "link":
				rumour_link = event.state
				state_changed.emit(&"rumour_link")
			elif event.state.view == "visits":
				quest_visits.clear()
				for row: Dictionary in event.state.rows:
					if not quest_visits.has(row.title):
						quest_visits[row.title] = []
					quest_visits[row.title].append(row)
				state_changed.emit(&"quest_visits")
			else:
				if event.state.view == "cards":
					var learned := false
					for row: Dictionary in event.state.rows:
						if quest_titles.get(int(row.id)) != row.title:
							quest_titles[int(row.id)] = row.title
							learned = true
					if learned:
						state_changed.emit(&"quest_titles")
				rumour_page.emit(event.state)
		"quest_actions":
			quest_gestures.clear()
			forge_score.clear()
			quest_watches.clear()
			var started_at := Time.get_ticks_msec()
			for action: Dictionary in event.rows:
				if action.has("forge"):
					forge_score = {"part":action.forge.part, "call":action.forge.call, "title":action.title}
				if action.has("emote"):
					quest_gestures[action.title] = action.emote
				else:
					quest_watches[action.title] = started_at + int(action.seconds) * 1000
			state_changed.emit(&"quest_actions")
		"quest_notes":
			var story := str(event.title)
			var rows := event.rows as Array
			if rows.is_empty():
				quest_notes.erase(story)
			else:
				quest_notes[story] = rows.duplicate(true)
			state_changed.emit(&"quest_notes")
			if event.fresh:
				var latest: Dictionary = rows.back()
				notice_requested.emit({"kind":"find", "title":story, "text":latest.text,
					"sky":latest.sky, "place":latest.place, "sound":"item_pickup", "gain":0.4})
		"quest_clocks":
			# The server says how long is left as it sends; the count runs
			# from here on, so no clock has to agree with another.
			quest_clocks.clear()
			var clocks_at := Time.get_ticks_msec()
			for clock: Dictionary in event.clocks:
				quest_clocks[str(clock.title)] = clocks_at + int(clock.seconds) * 1000
			state_changed.emit(&"quest_clocks")
		"map_digest":
			# Which package the server was built against. Recorded rather than
			# acted on: the map cache is keyed on the package this machine
			# actually has, so a disagreement here cannot make the cache
			# wrong - it says the install is not the one the server expects,
			# which is a thing to be told, not a thing to work around.
			MapSceneCache.note_server_digest(
				str(event.map_id), str(event.digest))
			state_changed.emit(&"map_digest")
		"experience_state":
			experience64.clear()
			for raw_skill: Variant in event.skills:
				var row: Dictionary = raw_skill as Dictionary
				experience64[str(row.get("skill", ""))] = row
			state_changed.emit(&"experience_state")
		"actor_footprints":
			actor_footprints = event.footprints
			# Every actor is drawn on the ground the table now says it holds.
			mark_all_actors_changed()
			state_changed.emit(&"actor_footprints")
		"gauntlet_ready":
			gauntlet_ready = (event.data as Dictionary).duplicate(true)
			state_changed.emit(&"gauntlet_ready")
		"gauntlet_loot":
			gauntlet_loot = (event.data as Dictionary).duplicate(true)
			state_changed.emit(&"gauntlet_loot")
		"gauntlet_progress":
			var progress: Dictionary = event.data
			if progress.has("map_id") and EloriaProtocol.map_id_from_reference(str(progress.map_id)) \
					!= EloriaProtocol.map_id_from_reference(current_map):
				return
			if not bool(progress.get("active", false)) and progress.has("run_id") \
					and not gauntlet_progress.is_empty() and progress.run_id != gauntlet_progress.run_id:
				return
			if bool(progress.get("active", false)) and not gauntlet_progress.is_empty() \
					and progress.run_id == gauntlet_progress.run_id:
				if progress.wave < gauntlet_progress.wave or (progress.wave == gauntlet_progress.wave \
						and progress.arrival_serial < gauntlet_progress.arrival_serial):
					return
			gauntlet_progress = progress.duplicate(true) if bool(progress.get("active", false)) else {}
			gauntlet_progress_anchor_msec = Time.get_ticks_msec()
			state_changed.emit(&"gauntlet_progress")
		"descent_state":
			# Each state is whole; `open` false means the player left.
			var floor_state: Dictionary = event.data
			descent = floor_state.duplicate(true) if bool(floor_state.get("open", false)) else {}
			descent_anchor_msec = Time.get_ticks_msec() if not descent.is_empty() else 0
			if descent.is_empty() and not descent_layouts.is_empty():
				descent_layouts = {}
				descent_layout_run = ""
				state_changed.emit(&"descent_layout")
			state_changed.emit(&"descent")
		"descent_layout":
			var layout: Dictionary = event.data
			if str(layout.run) != descent_layout_run:
				descent_layouts = {}
				descent_layout_run = str(layout.run)
			descent_layouts[str(layout.section)] = layout
			state_changed.emit(&"descent_layout")
		"descent_reward":
			var offer: Dictionary = event.data
			descent_reward = offer.duplicate(true) if bool(offer.get("open", false)) else {}
			state_changed.emit(&"descent_reward")
		"party":
			party = {"in_party": bool(event.in_party),
				"members": event.members,
				"invited_by": str(event.invited_by),
				"invite_seconds": int(event.invite_seconds)}
			state_changed.emit(&"party")
		"guild":
			# Taken whole rather than merged: the packet is a complete
			# statement, so a field it no longer carries has stopped being
			# true rather than kept its last value.
			guild = (event as Dictionary).duplicate(true)
			guild.erase("type")
			state_changed.emit(&"guild")
		"marketplace":
			marketplace = (event as Dictionary).duplicate(true)
			marketplace.erase("type")
			marketplace["open"] = true
			state_changed.emit(&"marketplace")
		"merchant":
			merchant = {"open": true, "actor_id": int(event.actor_id),
				"npc_name": str(event.npc_name), "gold": int(event.gold),
				"carried": int(event.carried), "capacity": int(event.capacity),
				"items": (event.items as Array).duplicate(true)}
			state_changed.emit(&"merchant")
		"quest_journal":
			var listed: Dictionary = {}
			for raw_quest: Variant in event.entries:
				listed[str((raw_quest as Dictionary).get("title", ""))] = true
			var left: Array[String] = []
			for entry: Dictionary in quest_journal:
				if not listed.has(str(entry.get("title", ""))):
					left.append(str(entry.get("title", "")))
			# One quest leaving the journal beside a finish is the quest that
			# finished: it titles a finish no sentence names.
			if left.size() == 1 and not left[0].is_empty():
				_journal_left = {"title": left[0], "msec": Time.get_ticks_msec()}
			quest_journal.clear()
			for raw_quest: Variant in event.entries:
				quest_journal.append((raw_quest as Dictionary).duplicate(true))
			state_changed.emit(&"quest_journal")
		"button_run":
			if event.state.view == "link":
				button_run_link = (event.state as Dictionary).duplicate(true)
				state_changed.emit(&"button_run_link")
			else:
				button_run = (event.state as Dictionary).duplicate(true)
				state_changed.emit(&"button_run")
		"skill_training":
			skill_training = (event.state as Dictionary).duplicate(true)
			state_changed.emit(&"skill_training")
		"tutorial_experience":
			# Overall includes the skill awards. Only float its additional bonus,
			# while leaving the active (possibly borrowed) character's stats alone.
			var skill_total := 0
			for reward: Dictionary in event.rewards:
				if reward.skill != "overall":
					skill_total += int(reward.amount)
			for reward: Dictionary in event.rewards:
				var amount := int(reward.amount)
				if reward.skill == "overall":
					amount -= skill_total
				if amount > 0:
					floating_feedback_requested.emit({"kind":"experience", "skill":reward.skill,
						"amount":amount, "bonus":true, "permanent":event.permanent})
		"lantern_tutorial":
			lantern_tutorial = (event.state as Dictionary).duplicate(true)
			state_changed.emit(&"lantern_tutorial")
		"contracts_board":
			_store_contracts_board(event.state)
		"campaign":
			if str((event.state as Dictionary).get("kind","")) == "contracts":
				_store_contracts_board(event.state.contracts)
			campaign = (event.state as Dictionary).duplicate(true)
			state_changed.emit(&"campaign")
		"almanac":
			almanac = (event as Dictionary).duplicate(true)
			almanac.erase("type")
			state_changed.emit(&"almanac")
		"item_detail":
			item_detail = (event as Dictionary).duplicate(true)
			item_detail["open"] = true
			item_detail.erase("type")
			if bool(event.get("instance_tier_sent", false)):
				_offer_enchanting_recovery()
			state_changed.emit(&"item_detail")
		"inventory_names":
			inventory_names = (event.names as Dictionary).duplicate()
			# The grid did not change, but what the client can say about it
			# did, so anything reading a slot by identity re-asks.
			state_changed.emit(&"inventory")
		"inventory_state":
			inventory_state = {"gold": int(event.gold),
				"carried": int(event.carried), "capacity": int(event.capacity),
				"items": (event.items as Array).duplicate(true)}
			# The organizer describes only the backpack. Keep the separate
			# named equipment rows until their actual grid entries change.
			for slot: int in inventory_names.keys():
				if slot < 36 or slot >= EloriaProtocol.EQUIPMENT_END or not inventory.has(slot):
					inventory_names.erase(slot)
			for entry: Dictionary in inventory_state.items:
				inventory_names[int(entry.slot)] = str(entry.name)
			state_changed.emit(&"inventory_state")
		"combat_state":
			# A defeat ends the engagement; every other event refreshes it.
			var defeated: bool = (int(event.event)
				== EloriaProtocol.COMBAT_EVENT_DEFEAT)
			combat_state = {"active": not defeated, "event": int(event.event),
				"target_id": int(event.target_id),
				"target_name": str(event.target_name),
				"player_health": int(event.player_health),
				"player_max_health": int(event.player_max_health),
				"target_health": int(event.target_health),
				"target_max_health": int(event.target_max_health),
				"recent_damage": int(event.recent_damage),
				"updated_msec": Time.get_ticks_msec()}
			state_changed.emit(&"combat_state")
		"mail":
			mail.clear()
			for raw_message: Variant in event.messages:
				mail.append((raw_message as Dictionary).duplicate(true))
			state_changed.emit(&"mail")
		"move_intent":
			Network.apply_move_intent_state(event)
			state_changed.emit(&"move_intent")
		"navigation":
			navigation = {"active": bool(event.active), "x": int(event.x),
				"y": int(event.y), "distance": int(event.distance),
				"map_id": str(event.map_id), "label": str(event.label)}
			state_changed.emit(&"navigation")
		"special_events":
			special_events.clear()
			for raw_line: Variant in event.lines:
				special_events.append(str(raw_line))
			state_changed.emit(&"special_events")
		"magic_state":
			var magic: Dictionary = event.data
			if magic.get("kind") == "item_glows":
				item_glows = preload("res://src/ui/item_glow.gd").validated(magic.get("slots"), EloriaProtocol.EQUIPMENT_END - 1)
				state_changed.emit(&"inventory")
			elif magic.get("kind") == "death":
				death = magic.duplicate(true)
				death["received_msec"] = Time.get_ticks_msec()
				state_changed.emit(&"death")
			elif magic.get("kind") == "actor_death":
				var dead_id := int(magic.get("actor_id", -1))
				if actors.has(dead_id):
					actors[dead_id]["death_presentation"] = magic.duplicate(true)
					actors[dead_id]["death_presentation"]["received_msec"] = Time.get_ticks_msec()
					mark_actor_changed(dead_id)
					state_changed.emit(&"actors")
			elif magic.get("kind") == "techniques":
				techniques = magic.duplicate(true)
				techniques["received_msec"] = Time.get_ticks_msec()
				state_changed.emit(&"techniques")
			elif magic.get("kind") == "pact_mark_v1":
				var pact_id := int(magic.actor)
				if actors.has(pact_id):
					actors[pact_id]["pact_mark"] = magic.duplicate()
					mark_actor_changed(pact_id)
					state_changed.emit(&"actors")
			elif magic.get("kind") == "companions_v1":
				companions = magic.duplicate(true)
				companions["received_msec"] = Time.get_ticks_msec()
				if magic.has("book"):
					companion_book = companions.book
					if not tracked_pact.is_empty() and pact_target().is_empty(): track_pact("")
				state_changed.emit(&"companions")
			elif magic.get("kind") == "gear_sets_v1":
				gear_sets = magic.duplicate(true)
				state_changed.emit(&"gear_sets")
			elif magic.get("kind") == "combat_tactics":
				combat_tactics = magic.duplicate(true)
				player_tactics_active = bool(magic.get("player_active", false))
				# The editor can switch to a companion while our own plan is running.
				if magic.subject == "self":
					player_tactics_profile = magic.plan.profiles[int(magic.plan.selected)].name
				combat_tactics_received.emit(combat_tactics)
				state_changed.emit(&"combat_tactics")
			elif magic.get("kind") == "combat_tactics_status":
				player_tactics_active = bool(magic.get("player_active", false))
				if magic.get("subject") == combat_tactics.get("subject"):
					combat_tactics.status = magic.status
					combat_tactics.active = magic.active
				state_changed.emit(&"combat_tactics")
			elif magic.get("kind") == "autocast":
				autocast = magic.duplicate(true)
				state_changed.emit(&"autocast")
			elif magic.get("kind") in ["creature_status", "actor_status"]:
				var status_actor_id := int(magic.get("actor_id", -1))
				if actors.has(status_actor_id) and magic.get("effects") is Array:
					var status_actor: Dictionary = actors[status_actor_id]
					status_actor["negative_statuses"] = (magic.effects as Array).filter(
						func(effect: Variant) -> bool: return effect in NEGATIVE_STATUSES)
					status_actor["status_effects"] = (magic.effects as Array).duplicate()
					if magic.has("equipment_glows"):
						status_actor["equipment_glows"] = preload("res://src/ui/item_glow.gd").validated(magic.equipment_glows, 12)
					mark_actor_changed(status_actor_id)
					state_changed.emit(&"actors")
			else:
				magic_state_received.emit(magic)
		"spell_power":
			spell_power.clear()
			for raw_effect: Variant in event.effects:
				var described: Dictionary = raw_effect as Dictionary
				spell_power[str(described.get("effect", ""))] = {
					"preferred": int(described.get("preferred", 1)),
					"limit": int(described.get("limit", 1))}
			state_changed.emit(&"spell_power")
		"player_info":
			player_info = {"open": true, "actor_id": int(event.actor_id),
				"name": str(event.name),
				"title": str(event.get("title", "")),
				"achievements": (event.achievements as Array).duplicate()}
			state_changed.emit(&"player_info")
		"map_marker":
			var marker_id: int = int(event.marker_id)
			_pending_map_marker_removals.erase(marker_id)
			var marker: Dictionary = {
				"marker_id": int(event.marker_id), "x": int(event.x),
				"y": int(event.y), "map_id": str(event.map_id),
				"label": str(event.label)}
			if event.has("actor_id"):
				marker["actor_id"] = int(event.actor_id)
			if marker_id == BEACON_MOTH_MARKER:
				if beacon_moth != marker:
					beacon_moth = marker
					state_changed.emit(&"beacon_moth")
				return
			if map_markers.get(marker_id) == marker:
				return
			map_markers[marker_id] = marker
			state_changed.emit(&"map_markers")
		"remove_map_marker":
			if int(event.marker_id) == BEACON_MOTH_MARKER:
				beacon_moth.clear()
				state_changed.emit(&"beacon_moth")
			else:
				_queue_map_marker_removal(int(event.marker_id))
		"map_objects":
			# The list arrives in chunks; only the first clears what was there.
			var rebuild := bool(event.first)
			if bool(event.first):
				map_objects.clear()
			for raw_object: Variant in event.objects:
				var map_object: Dictionary = (raw_object as Dictionary).duplicate(true)
				var object_id := int(map_object.get("object_id", -1))
				var refresh := map_object.has("scenery") and map_objects.has(object_id)
				map_objects[object_id] = map_object
				if refresh:
					# No geometry, waypoints or minimap marks changed on this swing.
					scenery_updated.emit(map_object)
				else:
					rebuild = true
			if rebuild:
				state_changed.emit(&"map_objects")
		"harvest_state":
			harvest = {"active": bool(event.active),
				"object_id": int(event.object_id), "resource": str(event.resource)}
			state_changed.emit(&"harvest")
		"popup":
			# Only one popup at a time, matching the legacy client's refusal to
			# open a second window for an id it is already showing.
			var same_popup: bool = (bool(popup.get("open", false))
				and int(popup.get("popup_id", -1)) == int(event.popup_id))
			if not same_popup:
				popup = {"open": true, "popup_id": int(event.popup_id),
					"title": str(event.title), "text": str(event.text),
					"options": (event.options as Array).duplicate(true)}
				state_changed.emit(&"popup")
		"perks":
			perks.clear()
			for raw_perk: Variant in event.perks:
				perks.append((raw_perk as Dictionary).duplicate(true))
			state_changed.emit(&"perks")
		"perk_catalog":
			perk_catalog.clear()
			for raw_perk: Variant in event.perks:
				perk_catalog.append((raw_perk as Dictionary).duplicate(true))
			state_changed.emit(&"perk_catalog")
		"attribute_state":
			attributes.clear()
			for raw_attribute: Variant in event.attributes:
				attributes.append((raw_attribute as Dictionary).duplicate(true))
			state_changed.emit(&"attributes")
		"mix_state":
			# A finished run keeps the name of what it was making and the
			# count that came out; the queue reads both before deciding
			# whether to send the next batch, and does not send one at all
			# when another action interrupted this one.
			mix_state = {
				"served": true,
				"storage_known": bool(event.get("storage_known", false)),
				"storage_recipes": event.get("storage_recipes", []),
				"near_storage": bool(event.get("near_storage", false)),
				"running": bool(event.get("running", false)),
				"remaining": int(event.get("remaining", 0)),
				"made": int(event.get("made", 0)),
				"output": str(event.get("output", "")),
				"interrupted": bool(event.get("interrupted", false)),
				"rare": bool(event.get("rare", false)),
				"spoiled": str(event.get("spoiled", "")),
			}
			state_changed.emit(&"mix_state")
		"counter_layout":
			counter_layout = {
				"categories": event.get("categories", []),
				"breakdowns": event.get("breakdowns", {}),
				"achievements": event.get("achievements", [])}
			state_changed.emit(&"counters")
		"activity_counters":
			if bool(event.full):
				activity_counters.clear()
				activity_counter_order.clear()
			for raw_counter: Variant in event.counters:
				var counter: Dictionary = raw_counter as Dictionary
				var counter_name: String = str(counter.get("name", ""))
				if counter_name.is_empty():
					continue
				if not activity_counters.has(counter_name):
					activity_counter_order.append(counter_name)
				activity_counters[counter_name] = int(counter.get("total", 0))
			state_changed.emit(&"counters")
		"ping_request":
			Network.send_frame(EloriaProtocol.encode(EloriaProtocol.ClientMessage.PING_RESPONSE))
		"invalid":
			recent_protocol_errors.append({"command": command,
				"error": str(event.error), "size": payload.size(),
				"msec": Time.get_ticks_msec()})
			if recent_protocol_errors.size() > 50:
				recent_protocol_errors.pop_front()
			state_changed.emit(&"protocol_errors")
		"unknown":
			unknown_packet_count += 1
			var record: Dictionary = unknown_packets.get(command,
				{"count": 0, "size": 0, "msec": 0})
			record["count"] = int(record.get("count", 0)) + 1
			record["size"] = payload.size()
			record["msec"] = Time.get_ticks_msec()
			unknown_packets[command] = record
			state_changed.emit(&"protocol_unknown")

func append_local_message(text: String, channel: int = 255, chat_role: String = "") -> void:
	_record_chat_line({"channel": channel, "text": text, "colour": 0,
		"chat_role": chat_role, "stamp": Time.get_time_string_from_system()})

func active_channel_number() -> int:
	if active_channel_index < 0 or active_channel_index >= active_channels.size():
		return 0
	return active_channels[active_channel_index]

func select_actor(actor_id: int) -> void:
	selected_actor_id = actor_id if actors.has(actor_id) else -1
	state_changed.emit(&"selection")

func _apply_actor_health_delta(actor_id: int, amount: int) -> void:
	if amount == 0 or not actors.has(actor_id):
		return
	var actor: Dictionary = actors[actor_id]
	var maximum: int = maxi(0, int(actor.get("max_health", 0)))
	var health: int = clampi(int(actor.get("health", 0)) + amount, 0, maximum)
	if health == int(actor.get("health", 0)):
		return
	if int(actor.get("health", 0)) <= 0 and health > 0:
		actor["command"] = 7
		actor["in_combat"] = false
		actor.erase("death_presentation")
	actor["health"] = health
	actor["alive"] = health > 0
	actors[actor_id] = actor
	mark_actor_changed(actor_id)
	state_changed.emit(&"actors")
	if actor_id == local_actor_id:
		stats["health"] = health
		state_changed.emit(&"stats")

func _emit_stat_feedback(stat_key: String, previous_value: int,
		next_value: int) -> void:
	if next_value <= previous_value:
		return
	if stat_key.ends_with("_exp_next"):
		return
	if stat_key.ends_with("_exp"):
		var skill_key: String = stat_key.trim_suffix("_exp")
		floating_feedback_requested.emit({
			"kind": "experience", "skill": skill_key,
			"amount": next_value - previous_value, "value": next_value})
	elif stat_key.ends_with("_base"):
		var skill_key: String = stat_key.trim_suffix("_base")
		if not skill_key in ["attack", "defense", "harvesting", "alchemy",
				"magic", "potion", "summoning", "manufacturing", "crafting",
				"engineering", "tailoring", "ranging", "overall"]:
			return
		floating_feedback_requested.emit({
			"kind": "level", "skill": skill_key, "level": next_value})

## The popup is closed by the client once its answer is on the wire, or when
## the player dismisses it. The server does not send a close packet.
func close_popup() -> void:
	popup = (_pending_text_popups.pop_front() if not _pending_text_popups.is_empty()
		else _empty_popup_state())
	state_changed.emit(&"popup")

## Whole seconds left on a quest's timed stage: 0 once it has run out, -1
## when the quest has no clock.
func quest_seconds_left(title: String) -> int:
	if not quest_clocks.has(title):
		return -1
	return maxi(0, ceili((int(quest_clocks[title]) - Time.get_ticks_msec()) / 1000.0))

## The entries of a new catalogue that the one before it did not have done.
## The first catalogue after a login is where things stand, not news.
func _newly_earned_achievements(entries: Array) -> Array[Dictionary]:
	var earned: Array[Dictionary] = []
	if not _achievements_known:
		return earned
	var had: Dictionary = {}
	for raw: Variant in achievements_catalog.get("entries", []) as Array:
		var before: Dictionary = raw as Dictionary
		had[str(before.get("key", ""))] = bool(before.get("done", false))
	for raw: Variant in entries:
		var entry: Dictionary = raw as Dictionary
		var key := str(entry.get("key", ""))
		# An entry the last catalogue did not list at all is a catalogue that
		# grew, not something this player just did.
		if bool(entry.get("done", false)) and had.has(key) and not bool(had[key]):
			earned.append(entry)
	return earned

## An achievement is said where it is seen, with a sound, and a title it
## carries can be worn from the notice: the command is the one the
## achievements window's title picker sends.
func _tell_achievements(earned: Array[Dictionary]) -> void:
	for entry: Dictionary in earned:
		var achievement := str(entry.get("name", "")).strip_edges()
		if not achievement.is_empty():
			notice_requested.emit({"text": "Achievement unlocked: " + achievement, "kind": "achievement",
				"achievement": achievement,
				"sound": "level_up", "pitch": 1.19, "gain": 0.8})
		var title := str(entry.get("title", "")).strip_edges()
		if title.is_empty():
			continue
		var notice := {"text": "Title earned: " + title, "kind": "title"}
		if title != str(achievements_catalog.get("worn_title", "")):
			notice["action"] = {"label": "Wear", "command": "#title " + title,
				"done": "Wearing: " + title, "tooltip": "Wear this title under your name"}
		notice_requested.emit(notice)

## A line on the server's popup channel. The sentence that says a quest is
## finished goes to the banner. One line of a quest's progress ("3 of 10",
## the next step, where to report) is a notice that fades by itself: a
## window with an OK button for it stopped play, and refused the spell wheel
## and the technique ring until it was dismissed. A titled lesson of several
## lines is still a window, and so is anything a moderator sends.
func _show_popup_line(message: String, colour: int = QUEST_POPUP_COLOUR) -> void:
	var done: Dictionary = QuestSentences.completion(message)
	if not done.is_empty():
		_tell_quest_completion(str(done.title), done.rewards, "quest", true)
		return
	var started := QuestSentences.started_title(message)
	if not started.is_empty() and current_quest_id > 0 \
			and Time.get_ticks_msec() - _quest_named_msec <= QUEST_FINISH_COVER_MSEC:
		_learn_quest_title(current_quest_id, started)
	if not started.is_empty():
		quest_started.emit(started)
	var line := message.strip_edges()
	if colour == QUEST_POPUP_COLOUR and not line.is_empty() and not line.contains("\n") \
			and not line.begins_with("["):
		# Use the actual journal names. Some titles include a colon.
		var progress_for := started
		if progress_for.is_empty():
			for entry: Dictionary in quest_journal:
				var title := str(entry.get("title", ""))
				if title.length() > progress_for.length() and line.begins_with(title + ": "):
					progress_for = title
		notice_requested.emit({"text": line, "kind": "progress", "title": progress_for})
		return
	_show_text_popup(message)

## A line of ordinary server text that may be about a quest: a lesson's
## reward line, a campaign quest's receipt, a claimed contract.
func _hear_quest_line(message: String) -> void:
	var lesson: Dictionary = QuestSentences.lesson(message)
	if not lesson.is_empty():
		# Every paid step of a tutorial says this; only the one a finished
		# packet stands beside is a quest finished.
		_tell_quest_completion(str(lesson.title), lesson.rewards, "lesson", false)
		return
	var received: Array[String] = QuestSentences.receipt(message)
	if not received.is_empty():
		_tell_quest_completion(str(campaign.get("title", "")), received, "campaign", true)
		return
	if message.strip_edges().begins_with(QuestSentences.CONTRACT_MARK):
		# The board comes back without the row a moment later
		# (`_store_contracts_board`), and its posted pay with it.
		_contract_claim_msec = Time.get_ticks_msec()
		_flush_quest_finish()
		_hold_quest_finish({"id": 0, "title": "", "rewards": [], "kind": "contract"})

func _learn_quest_title(quest_id: int, title: String) -> void:
	if quest_id <= 0 or title.is_empty() or str(quest_titles.get(quest_id, "")) == title:
		return
	quest_titles[quest_id] = title
	state_changed.emit(&"quest_titles")

## The server finished a quest (94). The sentence that names it and its
## rewards is sent beside it, before or after.
func _quest_finished(quest_id: int) -> void:
	var now := Time.get_ticks_msec()
	if now - _quest_told_msec <= QUEST_FINISH_COVER_MSEC:
		# The sentence came first and has already been announced.
		_quest_told_msec = -1000000
		return
	_flush_quest_finish()
	var event := {"id": quest_id, "title": str(quest_titles.get(quest_id, "")),
		"rewards": [], "kind": "quest"}
	if not _quest_detail.is_empty() and now - int(_quest_detail.msec) <= QUEST_FINISH_COVER_MSEC:
		event.merge(_quest_detail, true)
		event.erase("msec")
		_quest_detail = {}
		_learn_quest_title(quest_id, str(event.title))
		quest_completed.emit(event)
		return
	_hold_quest_finish(event)

func _hold_quest_finish(event: Dictionary) -> void:
	_quest_finish = event
	_quest_finish_serial += 1
	var serial := _quest_finish_serial
	get_tree().create_timer(QUEST_FINISH_SETTLE_SEC).timeout.connect(func() -> void:
		if serial == _quest_finish_serial:
			_flush_quest_finish())

## Announce a finish that is still waiting, with what is known about it.
func _flush_quest_finish() -> void:
	if _quest_finish.is_empty():
		return
	var event := _quest_finish
	_quest_finish = {}
	_quest_finish_serial += 1
	if str(event.title).is_empty() and not _journal_left.is_empty() \
			and Time.get_ticks_msec() - int(_journal_left.msec) <= QUEST_FINISH_COVER_MSEC:
		event.title = _journal_left.title
	_journal_left = {}
	quest_completed.emit(event)

## A sentence that names a finished quest and what it paid. It completes the
## finish that is waiting for it. With none waiting, a sentence that
## `stands_alone` is the event itself and covers the packet that may follow;
## any other waits for its packet.
func _tell_quest_completion(title: String, rewards: Array, kind: String, stands_alone: bool) -> void:
	if not _quest_finish.is_empty():
		var event := _quest_finish
		_quest_finish = {}
		_quest_finish_serial += 1
		if not title.is_empty():
			event.title = title
		event.rewards = rewards
		if str(event.kind) == "quest":
			event.kind = kind
		_learn_quest_title(int(event.get("id", 0)), str(event.title))
		quest_completed.emit(event)
	elif stands_alone:
		_quest_told_msec = Time.get_ticks_msec()
		quest_completed.emit({"id": 0, "title": title, "rewards": rewards, "kind": kind})
	else:
		_quest_detail = {"title": title, "rewards": rewards, "kind": kind,
			"msec": Time.get_ticks_msec()}

func _show_text_popup(message: String) -> void:
	message = message.strip_edges()
	if message.is_empty():
		return
	var split_at: int = message.find("\n")
	var incoming: Dictionary = {"open": true, "popup_id": -1, "options": [],
		"title": message.substr(0, split_at).strip_edges() if split_at >= 0 else "Quest progress",
		"text": message.substr(split_at + 1).strip_edges() if split_at >= 0 else message}
	# A notification must not swallow a question awaiting the player's reply.
	if bool(popup.get("open", false)) and int(popup.get("popup_id", -1)) >= 0:
		_pending_text_popups.append(incoming)
		return
	popup = incoming
	state_changed.emit(&"popup")

## The reading slice is a typed reduction of the three research statistics, so
## the window never re-reads raw slot numbers. Index 1024 is the server's
## "reading nothing" value.
func _refresh_reading() -> void:
	var index: int = int(stats.get("researching", 1024))
	var total: int = maxi(0, int(stats.get("research_total", 0)))
	var completed: int = clampi(int(stats.get("research_completed", 0)), 0, total)
	var next_reading: Dictionary = {
		"active": index >= 0 and index < 1024 and total > 0,
		"index": index, "pages_read": completed, "pages_total": total}
	if next_reading == reading:
		return
	reading = next_reading
	state_changed.emit(&"reading")

func _empty_reading_state() -> Dictionary:
	return {"active": false, "index": -1, "pages_read": 0, "pages_total": 0}

func close_marketplace() -> void:
	marketplace = _empty_marketplace_state()
	state_changed.emit(&"marketplace")

func _store_contracts_board(value: Dictionary) -> void:
	var changed := not contracts_board.is_empty() and int(value.get("reset_token",0)) != int(contracts_board.get("reset_token",0))
	if Time.get_ticks_msec() - _contract_claim_msec <= CONTRACT_CLAIM_MSEC:
		# The contract the server has just said is complete is the row that
		# left; a row given up or expired leaves without that sentence.
		var kept: Dictionary = {}
		for row: Variant in value.get("accepted", []):
			if row is Dictionary: kept[str((row as Dictionary).get("id", ""))] = true
		for row: Variant in contracts_board.get("accepted", []):
			if row is Dictionary and not kept.has(str((row as Dictionary).get("id", ""))):
				_contract_claim_msec = -1000000
				_tell_quest_completion(str((row as Dictionary).get("title", "")),
					QuestSentences.contract_rewards((row as Dictionary).get("reward", {})), "contract", true)
				break
	contracts_board = value.duplicate(true)
	if changed:
		var affected: Array = contracts_board.get("reset_skills",[])
		var row := EloriaProtocol.ContractsProtocol.current(campaign) if str(campaign.get("kind","")) == "contracts" else {}
		var clear_current := str(row.get("skill",campaign.get("key",""))) in affected and str(campaign.get("kind","")) == "contracts"
		if clear_current: campaign = {}
		state_changed.emit(&"contracts_reset")
		if clear_current: state_changed.emit(&"campaign")
	state_changed.emit(&"contracts")

func close_merchant() -> void:
	merchant = _empty_merchant_state()
	state_changed.emit(&"merchant")

func _expire_inventory_text(generation: int) -> void:
	await get_tree().create_timer(8.0).timeout
	if generation == _inventory_text_generation:
		inventory_text = ""
		state_changed.emit(&"inventory_text")

func close_item_detail() -> void:
	item_detail = {"open": false}
	state_changed.emit(&"item_detail")

## See `enchanting_recovery_available`. Said once per connection, before the
## packet's own part, so whatever that part redraws already sees it.
func _offer_enchanting_recovery() -> void:
	if enchanting_recovery_available:
		return
	enchanting_recovery_available = true
	state_changed.emit(&"enchanting_recovery_available")

func close_player_info() -> void:
	player_info = _empty_player_info()
	state_changed.emit(&"player_info")

func _empty_player_info() -> Dictionary:
	return {"open": false, "actor_id": -1, "name": "", "title": "",
		"achievements": []}

func _empty_party_state() -> Dictionary:
	return {"in_party": false, "members": [], "invited_by": "",
		"invite_seconds": 0}

func _empty_guild_state() -> Dictionary:
	return {"in_guild": false, "rank": 0, "permissions": 0, "create_cost": 0,
		"create_level": 0, "join_level": 0, "tag": "", "name": "", "owner": "",
		"motd": "", "description": "", "join_info": "", "url": "",
		"members": [], "applicants": [], "allies": [], "colours": [],
		"pending": [], "directory": [], "palette": []}

func _empty_marketplace_state() -> Dictionary:
	return {"open": false, "gold": 0, "returned_items": 0, "listings": [],
		"view": 0, "version": 1, "offset": 0, "total": 0, "page_size": 0,
		"query": "", "notice": "", "notice_kind": 0, "returns": []}

func _empty_merchant_state() -> Dictionary:
	return {"open": false, "actor_id": -1, "npc_name": "", "gold": 0,
		"carried": 0, "capacity": 0, "items": []}

func _empty_combat_state() -> Dictionary:
	return {"active": false, "event": 0, "target_id": -1, "target_name": "",
		"player_health": 0, "player_max_health": 0, "target_health": 0,
		"target_max_health": 0, "recent_damage": 0, "updated_msec": 0}

func _empty_navigation_state() -> Dictionary:
	return {"active": false, "x": 0, "y": 0, "distance": 0, "map_id": "",
		"label": ""}

func _empty_harvest_state() -> Dictionary:
	return {"active": false, "object_id": -1, "resource": ""}

func _empty_popup_state() -> Dictionary:
	return {"open": false, "popup_id": -1, "title": "", "text": "", "options": []}

## Decoration only. Keep the original order, labels and response IDs.
## A different topic from the same person must never inherit their star.
func marked_rumour_reply(option: Dictionary) -> bool:
	var marked := int(rumour_link.get("marked", 0))
	if marked == 0 or npc_dialogue.get("name") != rumour_link.who:
		return false
	var label: String = option.get("label", "")
	var title: String = quest_titles.get(marked, "")
	if not title.is_empty() and label == "Is there work? (%s)" % title:
		return true
	for people: Array in quest_visits.values():
		for visit: Dictionary in people:
			if int(visit.id) == marked and int(visit.actor) == int(option.get("actor_id", -1)) \
					and visit.who == rumour_link.who and visit.ask == label:
				return true
	return false


## A comparison is only a decoration for the open question. It must
## match all of the original replies, in order, plus the exit at the end.
func _matches_quest_choices(card: Dictionary) -> bool:
	var options: Array = npc_dialogue.get("options", [])
	if not npc_dialogue.get("open", false) or not npc_dialogue.get("quest", false) \
			or int(npc_dialogue.get("quest_id", 0)) != int(card.quest_id) \
			or options.size() != card.rows.size() + 1:
		return false
	for i in options.size():
		var expected := 900 if i == card.rows.size() else int(card.rows[i].id)
		if int(options[i].actor_id) != int(card.actor_id) or int(options[i].response_id) != expected:
			return false
	return true


func close_dialogue() -> void:
	npc_dialogue.erase("comparison")
	npc_dialogue["open"] = false
	npc_dialogue["options"] = []
	state_changed.emit(&"npc_dialogue")

## The stock inventory wire format identifies types by image and trait flags.
## Quantity and position can change without changing the item on cooldown.
func _inventory_cooldown_item_key(item: Dictionary) -> Vector2i:
	return Vector2i(int(item.get("image_id", -1)), int(item.get("flags", 0)))

func _refresh_inventory_cooldowns() -> void:
	var now := Time.get_ticks_msec()
	for key: Variant in _item_cooldowns.keys():
		if int(_item_cooldowns[key].get("end_msec", 0)) <= now:
			_item_cooldowns.erase(key)
	inventory_cooldowns.clear()
	for slot: Variant in inventory:
		var item: Dictionary = inventory[slot]
		if int(item.get("quantity", 0)) <= 0:
			continue
		var key := _inventory_cooldown_item_key(item)
		if _item_cooldowns.has(key):
			inventory_cooldowns[slot] = _item_cooldowns[key]

func _inventory_updated() -> void:
	inventory_metadata_dirty = true
	_refresh_inventory_cooldowns()
	state_changed.emit(&"inventory")
	inventory_contents_changed.emit()
	if bool(trade.get("open", false)):
		trade["source_inventory"] = inventory.duplicate(true)
		state_changed.emit(&"trade")

func _empty_trade_state() -> Dictionary:
	return {"open": false, "partner": "", "storage_available": false,
		"source_inventory": {}, "own_offers": {}, "other_offers": {},
		"own_accepts": 0, "other_accepts": 0}

func close_storage() -> void:
	storage = _empty_storage_state()
	state_changed.emit(&"storage")

func _empty_storage_state() -> Dictionary:
	return {"open": false, "categories": [], "category_id": -1,
		"items": {}, "described": {}, "text": "", "read_only": false}

func begin_ground_bag_inspection(bag_id: int) -> void:
	ground_bag["bag_id"] = bag_id
	ground_bag["open"] = false
	ground_bag["items"] = {}
	state_changed.emit(&"ground_bag")

func close_ground_bag() -> void:
	ground_bag = _empty_ground_bag_state()
	state_changed.emit(&"ground_bag")

func _empty_ground_bag_state() -> Dictionary:
	return {"open": false, "bag_id": -1, "items": {}}

func select_knowledge(index: int) -> void:
	selected_knowledge = index
	knowledge_text = ""
	state_changed.emit(&"knowledge")
