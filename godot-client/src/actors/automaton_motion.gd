extends RefCounted
## Carry the armillary on six hinged supports. The two side crystals
## follow the equatorial hoop and can tip out on their own bearings.
## All metal and crystal pieces are rigid, even during a collapse.
const Articulation := preload("res://src/actors/creature_articulation.gd")
const DATA := "res://data/actors/automaton_skin.json"
const TAG := "RL_Automaton_"
const JOINTS := [
	"case", "collar", "meridian", "axis", "orb", "hoop", "shard_r", "shard_l",
	"fore_r", "pad_fore_r", "tip_fore_r", "mid_r", "pad_mid_r", "tip_mid_r", "hind_r", "pad_hind_r", "tip_hind_r",
	"fore_l", "pad_fore_l", "tip_fore_l", "mid_l", "pad_mid_l", "tip_mid_l", "hind_l", "pad_hind_l", "tip_hind_l",
]
const PARENT := [-1, 0, 1, 1, 1, 1, 5, 5, 0, 8, 9, 0, 11, 12, 0, 14, 15, 0, 17, 18, 0, 20, 21, 0, 23, 24]
const HUB := Vector3(0., 1.216, 0.)
# Pivots and actual contact vertices in the source mesh. The rear pods
# sit considerably higher in the neutral export than their front pair.
const P := [
	Vector3(0., .507, 0.), Vector3(0., .787, 0.), HUB, HUB, HUB, HUB,
	Vector3(-.595, 1.216, 0.), Vector3(.595, 1.216, 0.),
	Vector3(-.113, .40, .258), Vector3(-.201, .55, .491), Vector3(-.292188, .049805, .64414),
	Vector3(-.276, .492, -.010), Vector3(-.538, .569, -.087), Vector3(-.547208, .044669, -.108014),
	Vector3(-.197, .512, -.276), Vector3(-.399, .712, -.488), Vector3(-.44563, .307433, -.507394),
	Vector3(.111, .40, .259), Vector3(.219, .55, .487), Vector3(.317089, .056445, .6375),
	Vector3(.262, .467, .0), Vector3(.503, .551, -.075), Vector3(.487635, .052772, -.091274),
	Vector3(.171, .484, -.297), Vector3(.406, .682, -.522), Vector3(.465091, .313784, -.700434),
]
const STAND := [
	Vector3(-.302, 0., .601), Vector3(-.568, 0., -.043), Vector3(-.376, 0., -.517),
	Vector3(.302, 0., .601), Vector3(.568, 0., -.043), Vector3(.376, 0., -.517),
]
const TIPS := ["RL_Automaton_tip_fore_r", "RL_Automaton_tip_mid_r", "RL_Automaton_tip_hind_r",
	"RL_Automaton_tip_fore_l", "RL_Automaton_tip_mid_l", "RL_Automaton_tip_hind_l"]

static func prepare(model: Node3D, rig: Skeleton3D) -> bool:
	return rig != null and rig.find_bone("wing_1_r") >= 0 \
		and Articulation.prepare(model, rig, TAG, JOINTS, PARENT, P, .0, DATA, 4532)

static func build(player: AnimationPlayer, resolver: AnimationResolver, library: AnimationLibrary) -> void:
	Articulation.build(player, resolver, library, TAG, motion)

static func motion(action: StringName, prefix: String, length: float, loop: Animation.LoopMode) -> Animation:
	var clip := Animation.new()
	clip.length = length
	clip.loop_mode = loop
	for name: String in JOINTS:
		var slot := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(slot, NodePath(prefix + name))
	var at := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(at, NodePath(prefix + "case"))
	var count := 96 if action in [&"walk", &"run"] else 60
	for i in count + 1:
		_key(clip, at, action, float(i) / count)
	return clip

static func _key(clip: Animation, at: int, action: StringName, t: float) -> void:
	var time := t * clip.length
	var guard := action in [&"combat_idle", &"pain", &"attack_primary"]
	var travel := action in [&"walk", &"run"]
	var running := action == &"run"
	var phase := (2.0 if running else 1.0) * t
	var step := sin(TAU * phase) if travel else .0
	var bob := absf(step)
	var wind := .0
	var drive := .0
	var follow := .0
	var tick := .0
	if action == &"attack_primary":
		wind = smoothstep(.0, .19, t) - smoothstep(.19, .37, t)
		drive = smoothstep(.175, .38, t) - smoothstep(.51, .70, t)
		follow = smoothstep(.43, .63, t) - smoothstep(.67, .95, t)
		tick = smoothstep(.32, .50, t)
	var power := smoothstep(.0, .16, t) - smoothstep(.19, .82, t) if action == &"pain" else .0
	var collapse := smoothstep(.1, .67, t) if action == &"death" else .0
	var bounce := sin(PI * smoothstep(.62, .90, t)) if action == &"death" else .0
	var look := sin(TAU * t) if action in [&"idle", &"combat_idle"] else .0
	var shift := .024 + .012 * look + .031 * bob + .013 * wind - .018 * drive - .022 * collapse + .012 * bounce
	var press := -.051 * wind + .103 * drive + .04 * follow - .038 * power
	var centre: Vector3 = P[0] + Vector3(.018 * step, shift, press)
	clip.position_track_insert_key(at, time, centre)
	clip.rotation_track_insert_key(0, time, Quaternion.IDENTITY)
	var line := (6. if guard or running else .0) + 2. * look - 13. * wind + 12. * drive + 11. * follow
	line += 3. * bob - 22. * power + 121. * collapse - 13. * bounce
	var bank := -5. * step + 9. * wind - 6. * drive + 9. * power - 15. * collapse
	clip.rotation_track_insert_key(1, time, _pose(line, .0, bank))
	# Counter-rotate the inner bands while the shard comes across the
	# body. Complete a whole revolution when powering down.
	var turn := t if looped(action) else .0
	var roll := 360. * (turn + collapse) + 32. * drive + 49. * follow + 12. * power
	clip.rotation_track_insert_key(2, time, _pose(.0, -roll, 4. * step))
	clip.rotation_track_insert_key(3, time, _pose(.0, .0, 8. * look + 25. * power + 47. * collapse))
	clip.rotation_track_insert_key(4, time, _pose(roll, roll, .0))
	var yaw := 12. * look + 5. * step - 35. * wind + (76. + 27. * tick) * drive + 105. * follow
	clip.rotation_track_insert_key(5, time, _pose(.0, yaw, .0))
	var focus := 7. * look - 24. * wind + 46. * drive + 16. * follow + 14. * power
	clip.rotation_track_insert_key(6, time, _pose(.0, roll, focus))
	clip.rotation_track_insert_key(7, time, _pose(.0, -roll, -focus * .44))
	for leg in 6:
		var offset := _stride(fposmod(phase + .5 * (leg % 2), 1.), running) if travel else Vector3.ZERO
		var target: Vector3 = STAND[leg] * (1. + .08 * collapse) + offset
		_leg(clip, time, 8 + leg * 3, centre, target)

static func looped(action: StringName) -> bool:
	return action in [&"idle", &"combat_idle", &"walk", &"run"]

static func _pose(pitch: float, yaw: float, roll: float) -> Quaternion:
	return Quaternion.from_euler(Vector3(pitch, yaw, roll) * (PI / 180.0))

static func _stride(t: float, running: bool) -> Vector3:
	var length := .109 if running else .087
	if t < .5:
		return Vector3(0., 0., length * (1. - 4. * t))
	var swing := 2. * t - 1.
	return Vector3(.0, (.135 if running else .089) * sin(PI * swing), length * (2. * smoothstep(.0, 1., swing) - 1.))

static func _leg(clip: Animation, time: float, index: int, centre: Vector3, target: Vector3) -> void:
	var base: Vector3 = centre + P[index] - P[0]
	var arm: Vector3 = P[index + 1] - P[index]
	var pad: Vector3 = P[index + 2] - P[index + 1]
	var hinge: Quaternion
	var lower: Quaternion
	var reach := target
	# The rear right foot rolls over a three-point sole. Adjust the
	# height for its outer corners before recording the final key.
	for solve in (2 if index == 14 else 1):
		var axis := (reach - base).normalized()
		var span := clampf(base.distance_to(reach), absf(arm.length() - pad.length()) + .001, arm.length() + pad.length())
		var pole := Vector3(base.x, .16, base.z).slide(axis).normalized()
		var along := (arm.length_squared() - pad.length_squared() + span * span) / (2.0 * span)
		var elbow := axis * along + pole * sqrt(maxf(.0, arm.length_squared() - along * along))
		hinge = Quaternion(arm.normalized(), elbow.normalized())
		lower = Quaternion(pad.normalized(), (axis * span - elbow).normalized())
		if index == 14 and solve == 0:
			var inner := lower * Vector3(.017911, .001619, -.03881)
			var outer := lower * Vector3(.049406, .000136, -.053597)
			reach.y -= minf(.0, minf(inner.y, outer.y))
	clip.rotation_track_insert_key(index, time, hinge)
	clip.rotation_track_insert_key(index + 1, time, (hinge.inverse() * lower).normalized())
	clip.rotation_track_insert_key(index + 2, time, Quaternion.IDENTITY)
