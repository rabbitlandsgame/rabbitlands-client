extends RefCounted
## The older standing clips on these rigs use a different leg arrangement
## from the grounded actions. Keep body placement through a guard or flinch
## by taking the planted first pose of that model's own attack. Gaze, ears,
## tail, breathing and reactions are posed over this base by CreatureMotion.
##
## Guard-only entries keep their original ambient movement. The original
## seven clips, RESET tracks and the importer's shared cache stay intact.
const Clearance := preload("res://src/actors/creature_clearance.gd")
const Support := preload("res://src/actors/creature_support.gd")
const Automaton := preload("res://src/actors/automaton_motion.gd")
const Sapling := preload("res://src/actors/sapling_strike.gd")
const Strikes := preload("res://src/actors/creature_strikes.gd")
const Wasp := preload("res://src/actors/wasp_sting.gd")
const Roll := preload("res://src/actors/armadillo_roll.gd")
const Scuttle := preload("res://src/actors/creature_scuttle.gd")
const Contact := preload("res://src/actors/creature_contact.gd")
# No reference from the cache keeps a creature or library resident.
static var _prepared: Dictionary = {}

const GUARD := [
	"river_otter", "riverglass_otter", "moss_badger", "mossback_badger", "autumn_antler_stag", "crown_antler_stag",
	"glowhorn_sheep", "moss_horn_ram", "whitehorn_ice_ram", "berry_bramble_boar",
	"brambleback_boar", "mossback_boar", "autumn_bramble_boar", "moor_pony",
	"gnoll", "crag_ogre", "moss_bugbear", "mire_goblin", "skeleton", "gremlin", "coal_kobold",
	"ice_wolverine", "azure_axolotl", "giant_badger", "cave_salamander", "ice_snow_leopard",
]
const STANDING := [
	"moss_bear", "crystal_polar_bear", "autumn_crown_stag", "elderwood_stag",
	"frosthorn_elk", "cobalt_ibex", "giant_mole", "golden_bison", "whitehorn_yak",
	"golden_plains_horse", "stormmane_lion", "crystal_dire_wolf", "briarhide_wolf",
	"moorland_dire_wolf", "thornhide_wolf", "thornbark_wolf", "red_fox",
	"mossbound_hound", "moss_armored_hound", "dire_wolf",
]

# The full-length reference lunges begin and end with holds. Keep the
# complete launch, contact and landing between them. In live combat a new
# round can start two seconds after the last. Leave room for recovery,
# including a short readable pause on return to guard.
const LONG_LUNGE := [
	"red_fox", "dire_wolf", "moorland_dire_wolf", "thornbark_wolf",
	"thornhide_wolf", "briarhide_wolf", "crystal_dire_wolf",
	"mossbound_hound", "moss_armored_hound",
]
const CROUCH := .60
const RECOVERED := 4.67

# Linear blending through a curled, upside-down pose sweeps the snout
# or tail through the floor. Use the outgoing arc's pose and give it
# clearance during the unroll. Heights are in native units, time in seconds.
static func interrupt(id: String, player: AnimationPlayer, next: StringName) -> Vector2:
	var t := player.current_animation_position
	if id == "giant_wasp" and player.has_animation(&"stance/attack_primary"):
		return Wasp.interrupt(t / player.current_animation_length)
	if id == "slime":
		# Its flexible belly spreads during the bounce. Carry the
		# compressed part of that bounce through an early release.
		var compression := smoothstep(.31, .46, t) * (1.0 - smoothstep(.49, .58, t))
		return Vector2(.022 * compression, .09 * compression)
	if id in Contact.Pounce.BOUNDS:
		return Contact.Pounce.interrupt(id, t / player.current_animation_length)
	if id != "armadillo":
		return Vector2.ZERO
	var s := minf(t, player.current_animation_length - t)
	var w := smoothstep(.16, .55, s)
	return Vector2(.405 * w, (.16 if next == &"attack_primary" else .23) * sqrt(w))

# For these rigs, blending the otherwise matching endpoints briefly
# folds paws or blade tips. Their prepared guards are already the planted
# opening frame of the lunge. Keep the additive head and tail fade.
static func matched_guard(id: String, action: StringName, outgoing: StringName, playing: bool) -> bool:
	if id not in Scuttle.STEPS and id not in ["moss_armored_hound", "crystal_dire_wolf"]:
		return false
	if action == &"attack_primary":
		return outgoing in [&"idle", &"combat_idle", &"turn"]
	return not playing and outgoing == &"attack_primary" and action in [&"idle", &"combat_idle"]

static func strike_start(id: String, duration: float) -> float:
	return CROUCH if id in LONG_LUNGE and is_equal_approx(duration, 5.0) else 0.0

static func strike_rate(id: String, duration: float, authored_rate: float) -> float:
	if strike_start(id, duration) > 0.0:
		# Keep the paw contact near .75 s even at a distant animation tier.
		return maxf(authored_rate, (RECOVERED - CROUCH) / 1.14)
	return maxf(authored_rate, duration / 1.6)

static func build(id: String, player: AnimationPlayer, resolver: AnimationResolver,
		skeleton: Skeleton3D, model: Node3D) -> void:
	var sapling := id == "sapling_sprite" and Sapling.Rig.prepare(model, skeleton)
	var machine := id == "arcane_crystal_automaton" and Automaton.prepare(model, skeleton)
	var fitted := sapling or machine
	var rolling := id == "armadillo" and Roll.prepare(model, skeleton)
	var sting := id == "giant_wasp" and Wasp.prepare(model, skeleton)
	var planted := id in GUARD or id in STANDING
	if not fitted and not planted and not rolling and not sting and id != "giant_centipede" and id not in Contact.Keys.HEIGHT and not Strikes.supports(id) \
			and id not in Contact.Glide.PATHS and id not in Contact.Pounce.BOUNDS and id not in Scuttle.STEPS \
			and id not in Support.BRACED and id not in Clearance.BENDS and id not in Clearance.OFFSETS:
		return
	if not player.has_animation_library(&""):
		return
	var native := player.get_animation_library(&"")
	var old: Dictionary = _prepared.get(id, {})
	if old.get("source", 0) == native.get_instance_id() and old.get("fitted", false) == fitted:
		var shared: AnimationLibrary = old.library.get_ref()
		if shared != null:
			player.add_animation_library(&"stance", shared)
			return
	var library := AnimationLibrary.new()
	if machine:
		Automaton.build(player, resolver, library)
	elif sapling:
		Sapling.build(player, resolver, library)
	else:
		if planted or id in Scuttle.STEPS:
			_plant(player, resolver, library, id in STANDING, id in Scuttle.STEPS or id in ["skeleton", "gremlin", "coal_kobold"])
		Contact.build(id, player, resolver, library)
		Strikes.build(id, player, resolver, library, skeleton)
		Scuttle.build(id, player, resolver, library)
		if rolling:
			Roll.build(player, resolver, library, skeleton)
		if sting:
			Wasp.build(player, resolver, library, skeleton)
		Support.build(id, player, resolver, library, skeleton)
		Clearance.build(id, player, resolver, library, skeleton)
	if not library.get_animation_list().is_empty():
		_prepared[id] = {"source": native.get_instance_id(), "library": weakref(library), "fitted": fitted}
		player.add_animation_library(&"stance", library)

static func _plant(player: AnimationPlayer, resolver: AnimationResolver,
		library: AnimationLibrary, standing: bool, guard_only: bool) -> void:
	var source := resolver.clip_for_action(&"attack_primary")
	if not player.has_animation(source):
		return
	var strike := player.get_animation(source)
	for action: StringName in [&"idle", &"combat_idle", &"pain"]:
		if (action == &"idle" and not standing) or (guard_only and action == &"pain"):
			continue
		var original := resolver.clip_for_action(action)
		if not player.has_animation(original):
			continue
		var clip := player.get_animation(original)
		var pose := Animation.new()
		pose.length = clip.length
		pose.loop_mode = clip.loop_mode
		for index in strike.get_track_count():
			var type := strike.track_get_type(index)
			if type not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D,
					Animation.TYPE_SCALE_3D, Animation.TYPE_BLEND_SHAPE] \
					or not strike.track_is_enabled(index) or strike.track_get_key_count(index) == 0:
				continue
			var track := pose.add_track(type)
			pose.track_set_path(track, strike.track_get_path(index))
			pose.track_insert_key(track, 0.0, strike.track_get_key_value(index, 0))
		if pose.get_track_count() > 0:
			library.add_animation(action, pose)
