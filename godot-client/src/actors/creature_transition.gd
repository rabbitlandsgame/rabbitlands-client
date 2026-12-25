extends "res://src/actors/limb_transition.gd"
## Fade from the actual outgoing skeleton into one fully evaluated pose.
## Creature clips are sparse. Each still needs the native mixer's RESET
## values for omitted bones and corrective shapes. Let that mixer finish
## before blending. This keeps RESET out of the *visible* crossfade, even
## on the first long tick at a reduced animation rate.
##
## Interpolate rotations in model space, but retain local translations.
## Blending both ends of a rotating limb in model space shortens the bone.
## A fresh action can pick up a mixed pose without replaying either clip.

# Each rig uses its own joint names. Select the last point in each
# two-link support chain. A few creatures also brace with their hands.
const Automaton := preload("res://src/actors/automaton_motion.gd")
const QUADRUPED := ["leg_a_l_03", "leg_a_r_03", "leg_b_l_03", "leg_b_r_03"]
const HIND_FEET := ["back_leg_foot_l", "back_leg_foot_r"]
const ANKLES_TITLE := ["Back_Leg_Ankle_L", "Back_Leg_Ankle_R", "Front_Leg_Ankle_L", "Front_Leg_Ankle_R"]
const SHORT_LEGS := ["leg_a_l_02", "leg_a_r_02", "leg_b_l_02", "leg_b_r_02"]
const FEET_LR := ["foot_l", "foot_r"]
const BIPED := ["leg_a_l_03", "leg_a_r_03"]
const FORE_SHIN := ["back_leg_ankle_l", "back_leg_ankle_r", "front_leg_lower_l", "front_leg_lower_r"]
const ANKLES := ["back_leg_ankle_l", "back_leg_ankle_r", "front_leg_ankle_l", "front_leg_ankle_r"]
const FORE_PAW := ["Back_Leg_Ankle_L", "Back_Leg_Ankle_R", "Front_Leg_Foot_L", "Front_Leg_Foot_R"]
const HERON := ["HeronPhysical_L_Foot", "HeronPhysical_R_Foot"]
const HIND_PAW := ["Back_Leg_Foot_L", "Back_Leg_Foot_R", "Front_Leg_Ankle_L", "Front_Leg_Ankle_R"]
const DISTAL := ["RL_fore_left_distal", "RL_fore_right_distal", "RL_hind_left_distal", "RL_hind_right_distal"]

const FEET := {
	"arcane_crystal_automaton": Automaton.TIPS,
	"amethyst_stone_golem": ["Bone_007", "Bone_012", "Bone_017"],
	"arcane_core_colossus": HIND_FEET,
	"ashen_wolf": ["Bone_035", "Bone_029", "Bone_014", "Bone_020"],
	"autumn_antler_stag": ["front_leg_ankle_l", "front_leg_ankle_r", "back_leg_upper_l", "back_leg_toe_r"],
	"autumn_bark_treant": HIND_FEET,
	"autumn_bramble_boar": HIND_PAW,
	"autumn_crown_stag": ["back_leg_toe_l", "front_leg_ankle_r", "back_leg_toe_r", "front_leg_ankle_l"],
	"azure_axolotl": HIND_FEET,
	"azure_hyena": ["Bone_029", "Bone_008", "Bone_013", "Bone_036"],
	"baboon": DISTAL,
	"barnacle_ogre": ["Bone_023", "Bone_018"],
	"berry_bramble_boar": ANKLES_TITLE,
	"black_iron_death_knight": ["Bone_013", "Bone_018"],
	"brambleback_boar": ANKLES_TITLE,
	"briarhide_wolf": ["Front_Leg_Lower_R", "Front_Leg_Lower_L", "Back_Leg_Foot_R", "Back_Leg_Foot_L"],
	"centaur": QUADRUPED,
	"cerberus": QUADRUPED,
	"cheetah": QUADRUPED,
	"coal_kobold": ["back_leg_ankle_r", "back_leg_toe_l"],
	"cobalt_ibex": FORE_SHIN,
	"coralcrest_heron": HERON,
	"crag_ogre": HIND_FEET,
	"crimson_duelist": ["Bone_012", "Bone_017"],
	"crown_antler_stag": ANKLES,
	"crownwater_temple_guard": ["Bone_013", "Bone_018"],
	"crystal_dire_wolf": HIND_PAW,
	"crystal_polar_bear": ["front_leg_lower_r", "back_leg_lower_l", "back_leg_lower_r", "front_leg_lower_l"],
	"dire_wolf": FORE_PAW,
	"donkey": QUADRUPED,
	"dragon_turtle": QUADRUPED,
	"drowned_lich_king": ["Bone_018", "Bone_014"],
	"drowned_pirate": ["Bone_030", "Bone_025"],
	"dusk_camel": FORE_SHIN,
	"elderwood_stag": ["back_leg_leaf_l", "front_leg_lower_r", "back_leg_leaf_r", "front_leg_lower_l"],
	"elephant": SHORT_LEGS,
	"emerald_canopy_dragon": ["RL_Emerald_foot_R", "RL_Emerald_foot_L"],
	"frilled_lizard": QUADRUPED,
	"frost_stone_golem": ["Bone_017", "Bone_021", "Bone_010"],
	"frosthorn_elk": ANKLES,
	"gargoyle": BIPED,
	"ghoul": BIPED,
	"giant_ant": ["RL_Ant_fore_plus_2", "RL_Ant_mid_plus_2", "RL_Ant_hind_plus_2", "RL_Ant_fore_minus_2", "RL_Ant_mid_minus_2"],
	"giant_antlion": ["RL_Antlion_hind_plus_2", "RL_Antlion_mid_minus_2", "RL_Antlion_fore_plus_2", "RL_Antlion_fore_minus_2", "RL_Antlion_mid_plus_2", "RL_Antlion_hind_minus_2"],
	"giant_badger": ["Bone_033", "Bone_027", "Bone_015", "Bone_020"],
	"giant_wasp": ["RL_Wasp_fore_minus_2", "RL_Wasp_fore_plus_2", "RL_Wasp_mid_minus_2", "RL_Wasp_mid_plus_2", "RL_Wasp_hind_minus_2", "RL_Wasp_hind_plus_2"],
	"giraffe": QUADRUPED,
	"glacier_paladin": ["Bone_010", "Bone_014"],
	"glacier_titan": ["Bone_008", "Bone_013"],
	"glacier_troll": ["back_leg_lower_l_2", "back_leg_foot_r", "hand_l"],
	"glowhorn_sheep": ANKLES,
	"gnoll": BIPED,
	"golden_bison": FORE_PAW,
	"golden_plains_horse": FORE_SHIN,
	"goose": BIPED,
	"gremlin": BIPED,
	"heartwood_treant": ["front_leg_foot_l", "front_leg_foot_r"],
	"highland_orc": HIND_FEET,
	"hippopotamus": SHORT_LEGS,
	"hobgoblin": BIPED,
	"ice_snow_leopard": ["Front_Leg_Lower_R", "Back_Leg_Lower_R", "Front_Leg_Lower_L", "Back_Leg_Lower_L"],
	"ice_wolverine": ["front_leg_lower_r_2", "front_leg_lower_l_2", "back_leg_ankle_l", "back_leg_ankle_r"],
	"iguana": QUADRUPED,
	"imp": BIPED,
	"ironhorn_minotaur": ["back_leg_lower_l_2", "back_leg_lower_r_2"],
	"jackalope": QUADRUPED,
	"jadefeather_raptor": ["RL_Raptor_hind_3_L", "RL_Raptor_hind_3_R"],
	"lantern_stag": ["back_leg_foot_l", "front_leg_lower_r", "back_leg_foot_r", "front_leg_lower_l"],
	"leopard": QUADRUPED,
	"living_armor": BIPED,
	"macaw": BIPED,
	"magpie": BIPED,
	"mallard_duck": BIPED,
	"manticore": QUADRUPED,
	"mire_goblin": ["back_leg_lower_r_2", "back_leg_foot_l"],
	"mire_kelpie": ["Bone_032", "Bone_007", "Bone_011", "Bone_037"],
	"mongoose": QUADRUPED,
	"moonlit_unicorn": FORE_SHIN,
	"moonshadow_lynx": ANKLES_TITLE,
	"moor_heron": HERON,
	"moor_pony": FORE_SHIN,
	"moorland_dire_wolf": FORE_PAW,
	"moors_spectral_knight": ["Bone_031", "Bone_026"],
	"moss_armored_hound": HIND_PAW,
	"moss_badger": ["front_leg_ankle_r", "back_leg_ankle_r"],
	"moss_bear": FORE_SHIN,
	"moss_bearded_giant": ["anatomical_hip_62", "anatomical_hip_63"],
	"moss_bugbear": ["back_leg_lower_r", "back_leg_lower_l_2"],
	"moss_horn_ram": ["front_leg_lower_r", "back_leg_lower_r", "front_leg_lower_l", "back_leg_ankle_l"],
	"moss_stone_troll": HIND_FEET,
	"mossback_badger": ANKLES_TITLE,
	"mossback_boar": FORE_PAW,
	"mossbound_hound": ANKLES,
	"mossbound_stone_golem": FEET_LR,
	"mummy": BIPED,
	"obsidian_bear": ["Bone_013", "Bone_026", "Bone_020", "Bone_008"],
	"orangutan": DISTAL,
	"ostrich": BIPED,
	"owlbear": ["front_leg_foot_l", "front_leg_lower_r", "back_leg_foot_l", "back_leg_foot_r"],
	"pelican": BIPED,
	"penguin": BIPED,
	"peryton": QUADRUPED,
	"pheasant": BIPED,
	"plains_griffin": ["RL_Plains_fore_right_paw", "RL_Plains_fore_left_paw", "RL_Plains_hind_right_paw", "RL_Plains_hind_left_paw"],
	"puma": QUADRUPED,
	"qilin": QUADRUPED,
	"rabbit": QUADRUPED,
	"raven": BIPED,
	"red_fox": ANKLES_TITLE,
	"reed_mask_hunter": ["Bone_008", "Bone_013"],
	"river_capybara": ["front_leg_foot_r", "back_leg_lower_r", "back_leg_lower_l", "front_leg_foot_l"],
	"river_lizardfolk": ["back_leg_ankle_l", "back_leg_lower_r"],
	"river_stone_golem": ["Bone_015", "Bone_010"],
	"riverglass_otter": ["Bone_017", "Bone_011"],
	"rooster": BIPED,
	"rune_stone_golem": ["Bone_010", "Bone_006"],
	"russet_faun": ["back_leg_foot_l", "back_leg_lower_r"],
	"sapling_sprite": FEET_LR,
	"shadow_warg": ["front_leg_ankle_r", "front_leg_ankle_l", "back_leg_foot_l", "back_leg_foot_r"],
	"skunk": QUADRUPED,
	"skystripe_antelope": ["Bone_033", "Bone_022", "Bone_012", "Bone_017"],
	"snapping_turtle": QUADRUPED,
	"snow_yeti": HIND_FEET,
	"spectral_forest_duelist": ["Bone_030", "Bone_026"],
	"spectral_moors_knight": ["Bone_015", "Bone_020"],
	"sphinx": BIPED,
	"sporefolk": ["back_leg_lower_r_2", "back_leg_lower_l_2"],
	"storm_chimera": ["RL_Chimera_hind_right_3", "RL_Chimera_hind_left_3", "RL_Chimera_fore_right_4", "RL_Chimera_fore_left_4"],
	"stormmane_lion": ["Front_Leg_Lower_R", "Back_Leg_Lower_L", "Back_Leg_Lower_R", "Front_Leg_Lower_L"],
	"suncrest_heron": HERON,
	"sunken_stone_colossus": ["Bone_015", "Bone_005", "Bone_019", "Bone_009"],
	"sunmane_foal_dun": FORE_SHIN,
	"sunmane_foal_grey": FORE_SHIN,
	"swamp_heron": ["AnkleLeg_R", "AnkleLeg_L"],
	"swan": BIPED,
	"tengu": BIPED,
	"thornbark_wolf": FORE_PAW,
	"thornhide_wolf": ["Front_Leg_Ankle_R", "Front_Leg_Ankle_L", "Back_Leg_Foot_L"],
	"thornwood_dryad_queen": FEET_LR,
	"thunder_ram": ["Bone_015", "Bone_028", "Bone_006", "Bone_023"],
	"tidal_crystal_lion": ["Front_Leg_Foot_R", "Back_Leg_Lower_R", "Back_Leg_Lower_L", "Front_Leg_Foot_L"],
	"turkey": BIPED,
	"two_headed_giant": BIPED,
	"vampire": BIPED,
	"verdant_cyclops": HIND_FEET,
	"verdant_treant": ["Bone_006", "Bone_010"],
	"walrus": DISTAL,
	"whitehorn_ice_ram": ANKLES,
	"whitehorn_yak": HIND_PAW,
	"wombat": SHORT_LEGS,
	"zebra": QUADRUPED,
	"zombie": BIPED,
}

# A few soles, closed fists and hanging accessories reach far past
# their pivot. Tips are measured in local millimetres. Palms only
# need help near the ground. Props swing clear around their own pin.
enum Tip { SOLE, PALM, PIVOT }
const LANDMARKS := {
	"crag_ogre": {
		"tail_1": [Vector3i(207, 747, -199), Tip.PIVOT],
	},
	"spectral_forest_duelist": {
		"Bone_030": [Vector3i(-7, 185, 257), Tip.SOLE],
	},
	"moss_bearded_giant": {
		"Bone_055": [Vector3i(-214, 1135, -287), Tip.PIVOT],
	},
	"frost_stone_golem": {
		"Bone_017": [Vector3i(-121, 156, -333), Tip.SOLE],
		"Bone_010": [Vector3i(115, 215, 64), Tip.PALM],
	},
	"amethyst_stone_golem": {
		"Bone_017": [Vector3i(59, 155, 31), Tip.PALM],
	},
	"rune_stone_golem": {
		"Bone_006": [Vector3i(-95, 297, -240), Tip.SOLE],
	},
	"glacier_troll": {
		"hand_l": [Vector3i(-154, 213, -18), Tip.PALM],
	},
	"riverglass_otter": {
		"Bone_017": [Vector3i(-5, 252, -58), Tip.SOLE],
		"Bone_011": [Vector3i(-30, 253, -34), Tip.SOLE],
	},
	"tidal_crystal_lion": {
		"Front_Leg_Foot_L": [Vector3i(95, 380, -48), Tip.SOLE],
	},
	"autumn_antler_stag": {
		"back_leg_upper_l": [Vector3i(-25, 140, -59), Tip.SOLE],
		"back_leg_toe_r": [Vector3i(-3, 139, -56), Tip.SOLE],
	},
	"moss_armored_hound": {
		"Back_Leg_Foot_R": [Vector3i(-125, 107, 16), Tip.SOLE],
	},
	"moorland_dire_wolf": {
		"Back_Leg_Ankle_R": [Vector3i(72, 57, 99), Tip.SOLE],
	},
	"moss_badger": {
		"Bone_004": [Vector3i(-6, 213, 71), Tip.PIVOT],
	},
}
var _player: AnimationPlayer
var _clip: StringName
var _start := 0.0
var _duration := 0.0
var _lift := 0.0
var _phase := 0.0
var _parts: Array[MeshInstance3D] = []
var _shapes: Array[PackedFloat32Array] = []

# A transferred rig can contain a long disused branch. Its untouched
# local transforms follow the animated parent automatically. Identify
# the keyed chains once for each resident pair of animation libraries.
static var _chains := {}

func _select(id: String) -> void:
	var source := 0
	if _player.has_animation_library(&""):
		source = _player.get_animation_library(&"").get_instance_id()
	var stance := 0
	if _player.has_animation_library(&"stance"):
		stance = _player.get_animation_library(&"stance").get_instance_id()
	var old: Dictionary = _chains.get(id, {})
	var count := _rig.get_bone_count()
	if source and old.get("source", 0) == source and old.stance == stance and old.parents.size() == count:
		_parents = old.parents
		_bones = old.bones
		return
	var keyed := PackedByteArray()
	keyed.resize(count)
	_parents.resize(count)
	for i in count:
		_parents[i] = _rig.get_bone_parent(i)
		if _parents[i] < 0:
			keyed[i] = 1
	for bone in _feet:
		keyed[bone] = 1
		# The solver turns both links, so include every attachment to
		# those joints. For example, the wolves have unkeyed helpers
		# branching off the forelegs that still drive skin weights.
		var lower := _parents[bone]
		for link: int in [lower, _parents[lower]]:
			for child: int in _rig.get_bone_children(link):
				keyed[child] = 1
	for bone in _props:
		keyed[bone] = 1
		for child in _rig.get_bone_children(bone):
			keyed[child] = 1
	for name in _player.get_animation_list():
		if name == &"RESET":
			continue
		var clip := _player.get_animation(name)
		for i in clip.get_track_count():
			var kind := clip.track_get_type(i)
			if kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D]:
				continue
			var path := clip.track_get_path(i)
			if path.get_subname_count() == 1:
				var bone := _rig.find_bone(path.get_subname(0))
				if bone >= 0:
					keyed[bone] = 1
	for i in range(count - 1, -1, -1):
		if keyed[i] and _parents[i] >= 0:
			keyed[_parents[i]] = 1
	for i in count:
		if keyed[i]:
			_bones.append(i)
	_chains[id] = {"source": source, "stance": stance, "parents": _parents, "bones": _bones}

func prepare(id: String, player: AnimationPlayer, rig: Skeleton3D, model: Node3D) -> void:
	_player = player
	_rig = rig
	# Non-uniform stretch on an ancestor introduces shear in model
	# space. Preserve the squash from each local joint on these rigs.
	_elastic = id in ["slime", "levitating_jellyfish", "stalactite_maw"]
	var markers: Dictionary = LANDMARKS.get(id, {})
	for name: String in markers:
		var joint := rig.find_bone(name)
		if joint < 0:
			continue
		var marker: Array = markers[name]
		_tips[joint] = Vector3(marker[0]) * .001
		match marker[1]:
			Tip.PIVOT:
				_props.append(joint)
			Tip.PALM:
				_palms.append(joint)
	var contacts: Array = FEET.get(id, [])
	if id == "sapling_sprite" and rig.find_bone("RL_Sapling_stem") >= 0:
		contacts = ["RL_Sapling_foot_l", "RL_Sapling_foot_r"]
	for name: String in contacts:
		var foot := rig.find_bone(name)
		if foot >= 0 and rig.get_bone_parent(foot) >= 0 and rig.get_bone_parent(rig.get_bone_parent(foot)) >= 0:
			_feet.append(foot)
	_select(id)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if part.skin == null or part.get_blend_shape_count() == 0:
			continue
		_parts.append(part)
		_shapes.append(PackedFloat32Array())

func start(clip: StringName, at: float, duration: float, lift: float) -> void:
	_stop()
	if duration <= .0001:
		return
	_clip = clip
	_start = at
	_duration = duration
	_lift = lift
	_phase = 0.0
	_capture()
	for i in _parts.size():
		var part := _parts[i]
		var weights := PackedFloat32Array()
		weights.resize(part.get_blend_shape_count())
		for channel in weights.size():
			weights[channel] = part.get_blend_shape_value(channel)
		_shapes[i] = weights
	_player.mixer_applied.connect(_apply)

func _stop() -> void:
	if _player.mixer_applied.is_connected(_apply):
		_player.mixer_applied.disconnect(_apply)

func _apply() -> void:
	if _player.assigned_animation != _clip or not _player.is_playing():
		_stop()
		return
	var t := (_player.current_animation_position - _start) / _duration
	if t >= .99999 or t < _phase - .0001:
		_stop()
		return
	_phase = t
	var lift := 4.0 * _lift * t * (1.0 - t)
	if _elastic:
		for i in _bones:
			var local := _source[i].interpolate_with(_rig.get_bone_pose(i), t)
			if _parents[i] < 0:
				local.origin.y += lift
			_rig.set_bone_pose(i, local)
	else:
		_blend_rig(t, lift)
	for i in _parts.size():
		var part := _parts[i]
		var weights := _shapes[i]
		for channel in weights.size():
			var current := part.get_blend_shape_value(channel)
			if weights[channel] != current:
				part.set_blend_shape_value(channel, lerpf(weights[channel], current, t))
