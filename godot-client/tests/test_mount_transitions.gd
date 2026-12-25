extends "res://tests/test_mount_footing.gd"
## Check transitions between clips on the same skeleton. Exercise a stop
## during a stride and a new request before the previous change settles.
const MOUNTS := ["moor_pony", "golden_plains_horse", "giant_rat", TORTOISE, RAPTOR,
	"rabbit", "cave_salamander", "lantern_stag", "cheetah"]
const GAITS := ["idle", "walk", "trot", "gallop"]
var lowest := INF
var first_move := 0.0
var transitions := 0

func _pace(actor: ReplicatedActor3D, models: Dictionary, id: String, pace: int) -> void:
	actor._presentation_speed = [0.0, 1.95, 7.5, 10.0][pace]
	actor.set_mount_state({"mode": "mounted", "mount_id": id,
		"gait": ["cruise", "walk", "cruise", "burst"][pace]}, models)
	actor.play_action([&"idle", &"walk", &"run", &"run"][pace], true)

func _series(actor: ReplicatedActor3D, models: Dictionary, id: String, full: bool) -> void:
	var origin := actor.global_transform
	_pace(actor, models, id, 0)
	var visual: Variant = actor._mount_visual
	visual.set_process(false)
	var rig: Skeleton3D = visual.pony.get_skeleton()
	var rider := actor.get_skeleton()
	var head := rider.find_bone("Head")
	var paws := _paws(visual.pony)
	_check(not paws.is_empty() and head >= 0, id + " contact vertices and head")
	var phases := [.25, .5, .75] if full else [.5]
	for a in 4:
		for b in 4:
			if a == b:
				continue
			for phase: float in phases:
				_pace(actor, models, id, a)
				visual._process(.30)
				var cycle: float = visual.profile.get("cycleLengths", {}).get(visual.action,
					visual.pony.animation_player.get_animation(visual.profile.clips[visual.action]).length)
				visual.elapsed = phase * cycle
				visual._process(0.0)
				var before := (rider.global_transform * rider.get_bone_global_pose(head)).origin
				var label := "%s %s to %s at %.2f" % [id, GAITS[a], GAITS[b], phase]
				transitions += 1
				_pace(actor, models, id, b)
				for frame in 19:
					if phase == .25 and frame == 4:
						_pace(actor, models, id, a)
					visual._process(1.0 / 60.0)
					if frame == 0:
						var moved := before.distance_to((rider.global_transform * rider.get_bone_global_pose(head)).origin)
						first_move = maxf(first_move, moved)
						_check(moved < .035, "%s first head movement %f" % [label, moved])
						_check(visual.action == GAITS[b] and visual.gait_transition.active(), label + " started")
					var height := _lowest(paws, rig) - origin.origin.y
					lowest = minf(lowest, height)
					_check(height > -.006 and is_finite(height), "%s floor %f at %d" % [label, height, frame])
					_check(actor.global_transform.is_equal_approx(origin), label + " server transform")
				_check(not visual.gait_transition.active() and visual.action == GAITS[a if phase == .25 else b],
					label + " settled")
	actor.set_mount_state({}, models)

func _run() -> void:
	var models: Dictionary = Stage.data("models").models
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	var issues := actor.configure({"actor_id": 42, "x": 16, "y": 8, "rotation": 0, "kind": 1, "name": ""},
		CoordinateAdapter.new({"walkingHeight": 0.0}), models.luminous_male,
		Stage.data("animation"), Stage.data("equipment"))
	_check(issues.is_empty(), "Mounted rider")
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.rotation.y = 1.7
	for id: String in MOUNTS:
		_series(actor, models, id, OS.get_cmdline_user_args().has("--all"))
		await process_frame
	actor.queue_free()
	await process_frame
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("MOUNT_TRANSITIONS ", transitions, " checks=", checks, " failures=", failures,
		" lowest=", lowest, " first_head_step=", first_move)
	quit(int(failures > 0))
