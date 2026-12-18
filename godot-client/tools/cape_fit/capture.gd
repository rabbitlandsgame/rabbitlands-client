extends "res://tests/test_cape_approved_motion.gd"
## Offline cloth fitting input. Run in an isolated Godot project with the
## native assets and optional mounted math extension available. See
## docs/human-equipment-fit.md. All output goes to a new staging directory.

const CLIPS := [&"idle", &"walk", &"run", &"combat_idle", &"attack_primary", &"attack_secondary"]
const FLURRIES := [&"attack_flurry", &"attack_flurry_secondary"]
const ARCHERY := [&"ranged_draw", &"ranged_hold", &"ranged_attack"]
const ACTIVITY := [&"alternate_idle", &"defend", &"cast_aggressive", &"cast_defensive", &"heal",
	&"cast_channel_enter", &"cast_channel", &"cast_exit", &"pain", &"harvest", &"pickup", &"drop",
	&"emote_agree", &"emote_bow", &"emote_cheer", &"emote_dance", &"emote_drill", &"emote_flag",
	&"emote_flex", &"emote_glare", &"emote_greet", &"emote_meditate", &"emote_nod", &"emote_reel",
	&"emote_refuse", &"emote_rest", &"emote_shiver", &"emote_shrug", &"emote_tumble",
	&"seated_idle", &"stand"]
const FRAMES := 16
const PASSES := ["base", "melee", "bow", "draw", "activity", "playback", "armed", "flurry", "paired", "heavy", "pole", "stock", "transfer", "rider"]
# A shaped upper back changes where the free cloth starts swinging.
# Measure it again in the client, including the actual live weights.
const WORN := ["worn", "guard", "raise", "lower", "aim", "ready"]

const MOUNTS := ["moor_pony", "crystalback_tortoise", "golden_plains_horse", "rabbit",
	"jadefeather_raptor", "giant_rat", "lantern_stag", "cave_salamander", "cheetah"]
const GAITS := ["idle", "walk", "cruise", "burst", "cruise", "idle"]
const UPPER := [&"cast_aggressive", &"cast_defensive", &"ranged_draw", &"ranged_attack",
	&"heal", &"cast_channel_enter"]

var _mode := OS.get_environment("RL_CAPE_PASS")
var _folder := OS.get_environment("RL_CAPE_STAGE").path_join(_mode)
var _files := 0

func _run() -> void:
	if (_mode not in PASSES and _mode not in WORN) or not _folder.is_absolute_path() or DirAccess.dir_exists_absolute(_folder):
		push_error("Set RL_CAPE_PASS and an absolute RL_CAPE_STAGE. Each pass needs a fresh folder.")
		quit(1)
		return
	if _mode in WORN:
		HUMAN_FIT.archive_path = _folder.get_base_dir().path_join("human-fit.bin")
		if not FileAccess.file_exists(HUMAN_FIT.archive_path):
			push_error("Pack the staged cape fits before measuring the finished drape")
			quit(1)
			return
	if DirAccess.make_dir_recursive_absolute(_folder) != OK:
		push_error("Unable to create the cape fitting folder")
		quit(1)
		return
	_models = _json("res://data/actors/models.json").models
	_equipment = _json("res://data/actors/equipment.json")
	RLHeadLibrary.retain_seconds = 0.0
	for sex: String in ["male", "female"]:
		if _mode == "rider":
			for item: int in [0, 184]:
				for mount: String in MOUNTS:
					await _capture_rider(mount, sex, item)
		else:
			await _capture_outfits(sex)
	await _shutdown_fixture()
	print("Cape fitting ", _mode, " wrote ", _files, " files with ", _failures.size(), " failures")
	quit(int(not _failures.is_empty()))

func _write(name: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(_folder.path_join(name), FileAccess.WRITE)
	if file == null:
		_check(false, "Could not write " + name)
		return
	file.store_buffer(bytes)
	file.close()
	_files += 1

func _matrix(t: Transform3D) -> PackedFloat32Array:
	return PackedFloat32Array([t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x,
		t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y,
		t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z])

func _collect(poses: PackedFloat32Array, rig: Skeleton3D) -> void:
	rig.force_update_all_bone_transforms()
	for bone: int in rig.get_bone_count():
		poses.append_array(_matrix(rig.get_bone_global_pose(bone)))

func _reference_garment(actor: ReplicatedActor3D) -> void:
	# Always measure from the original garment. An older set of fitted
	# panels in the checkout must not influence the next bake.
	# Begin each kit in the same frame. Otherwise the many walks and
	# runs accumulate hundreds of meters of travel by the last outfit.
	actor.global_position = Vector3.ZERO
	actor.rotation.y = PI
	var node := actor._equipment_nodes[2][0] as MeshInstance3D
	node.mesh = HUMAN_FIT.mounted_source(node.mesh)
	# Use the fitted yoke constraint for deep bends, even on the raw mesh.
	# All measurement passes are independent of the installed fit archive.
	actor._cape_cloth.call("configure_approved_motion", actor,
		str(node.get_meta("cape_approved_profile")), node if _mode in ["activity", "playback", "armed", "flurry", "paired", "heavy", "pole", "stock", "transfer"] else null)
	ReplicatedActor3D._fabric_lines.clear()
	actor._tell_cloth_what_is_worn()
	actor._cape_cloth.active = false
	actor._cape_cloth.call("reset")

func _capture_outfits(sex: String) -> void:
	var actor := ReplicatedActor3D.new()
	actor.apply_render_quality(1, true)
	root.add_child(actor)
	var model: Dictionary = _models["luminous_" + sex]
	var errors := actor.configure({"actor_id": 900, "kind": 1, "name": "", "x": 0, "y": 0,
		"rotation": -32768, "appearance": {}, "equipment_visuals": {}},
		CoordinateAdapter.new({"walkingHeight": 0.0}), model,
		_json(str(model.animationMap)), _equipment)
	_check(errors.is_empty(), "Actor setup " + str(errors))
	if not errors.is_empty():
		actor.free()
		return
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.global_position = Vector3.ZERO
	actor.rotation.y = PI
	actor._advance_facing_offset(1.0)
	var rig := actor.get_skeleton()
	_check(rig.get_bone_count() == 77, "Expected Human rig")
	var player := actor.animation_player
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if _mode == "base":
		var info := {"names": [], "rest": []}
		for bone: int in rig.get_bone_count():
			info.names.append(str(rig.get_bone_name(bone)))
			info.rest.append_array(Array(_matrix(rig.get_bone_global_rest(bone))))
		_write(sex + ".json", JSON.stringify(info).to_utf8_buffer())
	for item: int in [0] + range(184, 248):
		var gear := {2: 5}
		if item:
			gear[5] = item
		if _mode in ["melee", "armed", "flurry", "guard"]:
			gear.merge({0: 114, 1: 106, 4: 171, 6: 192})
		elif _mode == "paired":
			gear.merge({0: 114, 1: 160, 4: 171, 6: 192})
		elif _mode in ["heavy", "pole"]:
			gear.merge({0: 146 if _mode == "heavy" else 134, 4: 171, 6: 192})
		elif _mode in ["bow", "draw", "transfer", "lower", "raise", "aim"]:
			gear.merge({0: 164, 4: 174, 6: 195})
		var prefix := "%s-%d" % [sex, item]
		if _mode in WORN:
			if _mode == "ready":
				gear.merge({0: 139, 4: 174, 6: 195})
			actor.apply_equipment_visuals(gear)
			actor._cape_cloth.active = false
			var cape := actor._equipment_nodes[2][0] as MeshInstance3D
			if cape.get_blend_shape_count() != HUMAN_FIT.CORRECTIONS.size() \
					or str(cape.mesh.get_meta(HUMAN_FIT.OUTFIT, "")) != prefix:
				_check(false, "Missing staged fit for " + prefix)
				break
			match _mode:
				"worn":
					_capture_playback(actor, prefix, [&"idle", &"alternate_idle"] + CLIPS.slice(1) + ACTIVITY.slice(1))
				"guard":
					_capture_playback(actor, prefix, CLIPS + FLURRIES)
				"aim", "ready":
					_capture_playback(actor, prefix, CLIPS.slice(0, 4) + ARCHERY)
				"lower":
					_capture_playback(actor, prefix, CLIPS.slice(0, 4), &"ranged_hold")
				"raise":
					_capture_playback(actor, prefix, [&"idle"] + ARCHERY)
			actor.set_process(false)
			await process_frame
			continue
		if _mode == "stock":
			# Two hands on a stock lift a different shoulder from a bow.
			# Record the individual support-arm path for each barrel length.
			for weapon: int in [139, 166, 167, 168, 185]:
				gear.merge({0: weapon, 4: 174, 6: 195}, true)
				actor.apply_equipment_visuals(gear)
				_reference_garment(actor)
				_check(actor._weapon_carry.holds_bolt_weapon(), prefix + " stock " + str(weapon))
				_capture_playback(actor, prefix + "-" + str(weapon), CLIPS.slice(0, 4) + ARCHERY)
			actor.set_process(false)
			await process_frame
			continue
		actor.apply_equipment_visuals(gear)
		_reference_garment(actor)
		if _mode == "base":
			_geometry(actor, sex, item, prefix)
		if _mode == "transfer":
			# The yoke meets a different part of the collar on the first
			# frame at 30, 60 and 120 Hz. Keep the full transfer at each rate.
			for hz: int in [30, 60, 120]:
				_capture_playback(actor, prefix, ARCHERY, &"idle", hz)
				_capture_playback(actor, prefix, [&"idle", &"walk", &"run", &"combat_idle"], &"ranged_hold", hz)
			actor.set_process(false)
			await process_frame
			continue
		if _mode in ["playback", "armed"]:
			if _mode == "armed":
				_capture_playback(actor, prefix, CLIPS)
				# A remote archer can enter a hold or release directly. Capture
				# the diagonal arm swing during crossfade from a relaxed pose.
				gear.erase(1)
				gear.merge({0: 164, 4: 174, 6: 195}, true)
				actor.apply_equipment_visuals(gear)
				_reference_garment(actor)
				_capture_playback(actor, prefix, ARCHERY)
			else:
				_capture_playback(actor, prefix, CLIPS + ACTIVITY)
			actor.set_process(false)
			await process_frame
			continue
		var actions := ARCHERY if _mode == "draw" else ACTIVITY if _mode == "activity" else CLIPS
		if _mode == "flurry":
			actions = FLURRIES
		elif _mode in ["paired", "heavy", "pole"]:
			actions = CLIPS + FLURRIES
		if _mode in ["paired", "flurry", "heavy", "pole"]:
			_capture_playback(actor, prefix + "-play", actions)
		for action: StringName in actions:
			actor.play_action(action, true)
			if _mode == "flurry":
				_check(str(player.assigned_animation).contains("Human_Shield_Flurry_"), prefix + " shielded " + action)
			elif _mode == "paired" and action in [&"attack_secondary", &"attack_flurry"]:
				var selected := player.get_animation(player.assigned_animation)
				_check(selected.get_meta(&"attack_hand", "") == "l", prefix + " left hand " + action)
			actor._advance_facing_offset(1.0)
			var clip := player.assigned_animation
			var data := PackedFloat32Array()
			player.stop(true)
			player.play(clip, 0.0)
			player.advance(0.0)
			for frame: int in range(-30, FRAMES):
				player.seek(player.current_animation_length * maxi(frame, 0) / FRAMES, true)
				if actor._weapon_carry.active:
					actor._weapon_carry.call("_process_modification_with_delta", STEP)
				actor._cape_cloth.call("_process_modification_with_delta", STEP)
				rig.force_update_all_bone_transforms()
				if frame >= 0:
					_collect(data, rig)
			_write(prefix + "-" + action + ".bin", data.to_byte_array())
		actor.set_process(false)
		await process_frame
	actor.free()
	await process_frame

## Sample complete transitions as well as the phase grid. The solver's
## momentum depends on how the body reaches a pose, especially in a turn,
## a tumble, or a sprint from a standstill. Keep normal body playback speed.
func _capture_playback(actor: ReplicatedActor3D, prefix: String, actions: Array,
		start: StringName = &"idle", hz := 60) -> void:
	var interval := 1.0 / float(hz)
	var samples := ceili(FRAMES * hz / 60.0)
	var suffix := "-%d" % hz if _mode == "transfer" else ""
	var player := actor.animation_player
	var rig := actor.get_skeleton()
	for action: StringName in actions:
		actor._presentation_speed = 0.0
		actor.play_action(start, true)
		for i: int in 25:
			_step_actor(actor, 0.0, interval)
		var speed := 5.0 if action == &"run" else 1.67 if action == &"walk" else 0.0
		actor._presentation_speed = speed
		if _mode in WORN:
			# Request an animated transition. During the manual frame
			# steps only the script advances the cloth modifier.
			actor._cape_cloth.active = true
		actor.play_action(action)
		if _mode in WORN:
			actor._cape_cloth.active = false
		player.advance(0.0)
		var duration := player.current_animation_length / maxf(absf(player.speed_scale), .15)
		var count := maxi(int(duration / interval), samples)
		var data := PackedFloat32Array()
		var blend := PackedFloat32Array()
		var last := 0
		for sample: int in samples:
			var next := maxi(1, int(count * (sample + .65) / samples))
			if _mode in ["transfer", "lower", "raise"]:
				# The first few frames crossing the collar are shorter than a
				# full-clip sample. Measure the live bow blend on each tick.
				next = sample + 1
			for tick: int in range(last, next):
				_step_actor(actor, speed, interval)
			last = next
			_collect(data, rig)
			if _mode in WORN:
				var cape := actor._equipment_nodes[2][0] as MeshInstance3D
				for k: int in HUMAN_FIT.CORRECTIONS.size():
					blend.append(cape.get_blend_shape_value(k))
			elif _mode == "transfer":
				blend.append(actor._weapon_carry._aim.weight)
		if _mode in WORN:
			_write(prefix + "-" + action + ".weights", blend.to_byte_array())
		if _mode == "transfer":
			# A direct release reaches full draw more quickly than a hold.
			var target := 1.0 if start == &"idle" else 0.0
			# At 30 Hz the short release crosses half its blend in one tick.
			var valid := blend[0] > 0.0 and blend[0] < 1.0 and is_equal_approx(blend[-1], target)
			for i: int in range(1, blend.size()):
				valid = valid and absf(blend[i] - target) <= absf(blend[i - 1] - target)
			_check(valid, prefix + " bow weight " + action + suffix)
			_write(prefix + "-" + action + suffix + ".weights", blend.to_byte_array())
		_write(prefix + "-" + action + suffix + ".bin", data.to_byte_array())

func _step_actor(actor: ReplicatedActor3D, speed: float, interval: float) -> void:
	actor.animation_player.advance(interval)
	actor._advance_facing_offset(interval)
	actor.global_position += actor.global_basis * Vector3(0, 0, -speed * interval)
	if actor._weapon_carry.active:
		actor._weapon_carry.call("_process_modification_with_delta", interval)
	actor._cape_cloth.call("_process_modification_with_delta", interval)
	actor.get_skeleton().force_update_all_bone_transforms()

func _geometry(actor: ReplicatedActor3D, sex: String, item: int, prefix: String) -> void:
	var layer := 0
	for child: Node in actor.get_node("NativeModel").find_children("*", "MeshInstance3D", true, false):
		var node := child as MeshInstance3D
		if not node.is_visible_in_tree() or node.mesh == null or node.skin == null:
			continue
		var label := ""
		if item == 0 and str(node.name) in ["body", "wardrobe_shirt", "wardrobe_belt"]:
			label = sex + "-" + node.name
		elif child in actor._equipment_nodes.get(2, []):
			label = prefix + "-cape"
		elif child in actor._equipment_nodes.get(5, []):
			label = prefix + "-torso-" + str(layer)
			layer += 1
		if not label.is_empty():
			for surface: int in node.mesh.get_surface_count():
				_save_surface(node, actor.get_skeleton(), label + "-" + str(surface), surface)

func _save_surface(node: MeshInstance3D, rig: Skeleton3D, file: String, surface: int) -> void:
	var rows := node.mesh.surface_get_arrays(surface)
	var count: int = rows[Mesh.ARRAY_VERTEX].size()
	var header := PackedInt32Array([count, rows[Mesh.ARRAY_INDEX].size(), node.skin.get_bind_count(),
		rows[Mesh.ARRAY_WEIGHTS].size() / count])
	var data := header.to_byte_array()
	for key: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES,
			Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		if rows[key] == null:
			var blank := PackedFloat32Array()
			blank.resize(count * (2 if key == Mesh.ARRAY_TEX_UV else 3))
			data.append_array(blank.to_byte_array())
		else:
			data.append_array(rows[key].to_byte_array())
	for i: int in node.skin.get_bind_count():
		var name := node.skin.get_bind_name(i)
		var bone := rig.find_bone(name) if name != &"" else node.skin.get_bind_bone(i)
		_check(bone >= 0 and bone < rig.get_bone_count(), file + " resolves a bind")
		data.append_array(PackedInt32Array([bone]).to_byte_array())
		data.append_array(_matrix(node.skin.get_bind_pose(i)).to_byte_array())
	_write(file + ".dat", data)

func _capture_rider(mount: String, sex: String, item: int) -> void:
	var prefix := "%s-%d-%s" % [sex, item, mount]
	var actor := _spawn("luminous_" + sex, item,
		{"rl_head": {"sex": sex, "hair": "none", "beard": "none"}})
	actor.rotation.y = .47
	_reference_garment(actor)
	_sample(actor, &"idle", .4)
	var rig := actor.get_skeleton()
	actor.set_mount_state({"mode": "mounted", "mount_id": mount, "gait": "idle", "step_us": 600000}, _models)
	var visual := actor._mount_visual as Node3D
	_check(is_instance_valid(visual), "Unable to equip " + mount)
	if not is_instance_valid(visual):
		actor.queue_free()
		await process_frame
		return
	visual.call("set_animation_tier", AnimationGate.Tier.FULL, AnimationGate.Tier.HALF, false, false)
	visual.set_process(false)
	visual.call("_process", STEP)
	var data := PackedFloat32Array()
	for phase: String in GAITS:
		actor.set_mount_state({"mode": "mounted", "mount_id": mount, "gait": phase, "step_us": 200000}, _models)
		actor.current_action = &"idle" if phase == "idle" else &"run"
		actor._presentation_speed = {"idle": 0.0, "walk": 1.67, "cruise": 5.0, "burst": 7.5}[phase]
		for i: int in 90:
			if phase != "idle":
				actor.global_position += actor.global_basis * Vector3(0, 0, -actor._presentation_speed * STEP)
			visual.call("_process", STEP)
			_collect(data, rig)
	_write(prefix + ".bin", data.to_byte_array())
	if mount == "moor_pony":
		_capture_upper(actor, visual, prefix)
	actor.set_mount_state({}, _models)
	actor.queue_free()
	await process_frame

func _capture_upper(actor: ReplicatedActor3D, visual: Node3D, prefix: String) -> void:
	var upper := visual.get("upper") as RefCounted
	var data := PackedFloat32Array()
	for moving: bool in [false, true]:
		actor.set_mount_state({"mode": "mounted", "mount_id": "moor_pony",
			"gait": "cruise" if moving else "idle", "step_us": 200000}, _models)
		actor._presentation_speed = 5.0 if moving else 0.0
		actor._segment_start = actor.global_position
		actor._segment_duration = 100.0 if moving else 0.0
		actor.server_target = actor.global_position + actor.global_basis * Vector3(0, 0, -500) if moving else actor.global_position
		for action: StringName in UPPER:
			upper.call("begin_return")
			actor.play_action(&"run" if moving else &"idle")
			for frame: int in 30:
				visual.call("_process", STEP)
			if action == &"cast_aggressive":
				actor.set_spell_variant(2)
			elif action == &"cast_defensive":
				actor.set_spell_variant(75)
			elif action == &"heal":
				actor.set_spell_variant(3)
			_check(upper.get("clips").has(action), "Missing mounted clip " + str(action))
			actor.play_action(action, true)
			for frame: int in 60:
				if moving:
					actor.global_position += actor.global_basis * Vector3(0, 0, -5.0 * STEP)
				visual.call("_process", STEP)
				_collect(data, actor.get_skeleton())
	_write(prefix + "-upper.bin", data.to_byte_array())
