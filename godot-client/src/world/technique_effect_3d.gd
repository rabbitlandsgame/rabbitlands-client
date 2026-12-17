extends Node3D
## Bounded transient combat cues. Uses the same draw path in game and preview;
## no hit tests, actor movement, status duration, or gameplay state live here.
const Presentation = preload("res://src/world/technique_presentation.gd")
const TechniqueClips := preload("res://src/actors/technique_animation_library.gd")
const MAX_LIFETIME := 2.1
var key := ""
var phase := "strike"
var hit := false
var elapsed := 0.0
var contact := 0.0
var lifetime := 1.3
var _source: WeakRef
var _target: WeakRef
var _target_point := Vector3.ZERO
var _target_floor := Vector3.ZERO
var _origin := Vector3.ZERO
var _forward := Vector3.FORWARD
var _right := Vector3.RIGHT
var _attached_trail := false
var _release_point := Vector3.ZERO
var _mesh := ImmediateMesh.new()
var _material := CombatEffectMesh.material()
var geometry: MeshInstance3D

func configure(technique: String, event_phase: String, source: Node3D, target: Node3D,
		landed: bool, live := true) -> void:
	key = technique
	phase = event_phase
	hit = landed
	_source = weakref(source)
	_target = weakref(target) if is_instance_valid(target) else null
	_target_floor = target.global_position if is_instance_valid(target) else source.global_position
	_target_point = _target_floor + Vector3.UP
	global_position = source.global_position
	contact = Presentation.contact_delay(key, phase, source.global_position.distance_to(_target_floor))
	lifetime = minf(MAX_LIFETIME, contact + (1.5 if key in Presentation.SUPPORT else 0.85))
	if phase in ["strike", "counter"] and contact > 0.0 and source is ReplicatedActor3D \
			and source.combat_presentation != null and key != "shield_bash":
		_attached_trail = source.combat_presentation.begin_technique_trail(contact, Presentation.color_for(key))
	if phase == "shot":
		_release_point = to_local(source.ranged_release_origin()) if source is ReplicatedActor3D \
			else to_local(source.global_position + Vector3.UP * 1.2)
	geometry = MeshInstance3D.new()
	geometry.name = "TechniqueCue"
	geometry.mesh = _mesh
	geometry.layers = 1
	geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(geometry)
	# The combat limit counts the entire scene tree, including subviewports.
	if live: add_to_group("technique_visual_effects")
	sample(0.0)

func _process(delta: float) -> void:
	sample(elapsed + delta)
	if elapsed >= lifetime: queue_free()

func sample(time: float) -> void:
	elapsed = time
	_mesh.clear_surfaces()
	var source := _source.get_ref() as Node3D if _source != null else null
	if not is_instance_valid(source) or not Presentation.PROFILES.has(key): return
	_origin = to_local(source.global_position)
	var target := _target.get_ref() as Node3D if _target != null else null
	if is_instance_valid(target):
		_target_floor = target.global_position
		_target_point = target.spell_target_position() if target.has_method("spell_target_position") else _target_floor + Vector3.UP
	elif _target == null:
		_target_floor = source.global_position
		_target_point = source.global_position + Vector3.UP
	var offset := _target_floor - source.global_position
	offset.y = 0
	_forward = offset.normalized() if offset.length_squared() > 0.01 else -source.global_basis.z.normalized()
	_right = _forward.cross(Vector3.UP).normalized()
	var p := clampf((elapsed - contact) / maxf(0.01, lifetime - contact), 0.0, 1.0)
	var color := Presentation.color_for(key)
	color.a = 0.75 * (1.0 - p) * smoothstep(0.0, 0.06, elapsed + 0.01)
	if elapsed >= lifetime: return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	if phase not in ["impact", "pulse"]: _source_cue(source, p, color)
	if elapsed >= contact and (hit or phase == "pulse"):
		_impact_cue(to_local(_target_point), to_local(_target_floor), p, color)
	# Keeps a harmless vertex surface for a miss after its swing has faded.
	CombatEffectMesh.spark(_mesh, _origin, 0.001, Color.TRANSPARENT)
	_mesh.surface_end()

func _line(a: Vector3, b: Vector3, width: float, color: Color) -> void:
	CombatEffectMesh.line(_mesh, a, b, width, color, Vector3.UP)

func _arc(center: Vector3, radius: float, width: float, color: Color, start := 0.0, sweep := TAU, basis := Basis.IDENTITY) -> void:
	CombatEffectMesh.arc(_mesh, center, radius, width, color, start, sweep, basis)

func _motes(center: Vector3, p: float, color: Color, count := 12, radius := 0.8, rising := false) -> void:
	for i: int in count:
		var angle := i * 2.39996
		var speed := 0.4 + float(i % 4) * 0.18
		var height := (0.1 + p * 1.3) if rising else (sin(p * PI) * 0.55 - p * p * 0.35)
		var at := center + Vector3(cos(angle) * p * radius * speed, height, sin(angle) * p * radius * speed)
		CombatEffectMesh.spark(_mesh, at, (0.025 + float(i % 3) * 0.009) * (1.0 - p), color)

# Time the tip to cross the target direction at the clip's contact frame.
# Sampling the analytic sweep also works in previews and on slow frames.
func _sweep(color: Color, overhead: bool) -> void:
	if _attached_trail: return
	var age := elapsed - contact
	var cut := 0.11 if key == "flurry" else 0.18
	var head := smoothstep(-cut, cut, age)
	var tail := smoothstep(-cut * 0.15, cut * 1.65, age)
	if head <= tail:
		return
	var height := 0.36 if key == "hamstring" else 1.02
	var pivot := _origin + Vector3.UP * height + _forward * 0.19
	var across := Vector3.DOWN if overhead else _right
	var lean := -0.18
	if key == "sunder": lean = -0.65
	if key == "executioners_stroke": lean = 0.42
	if key == "flurry": lean = 0.34
	across = across.rotated(_forward, lean)
	var reach := 0.91 if overhead else 1.04
	var width := 0.24 if overhead else 0.16
	var fade := 1.0 - smoothstep(cut * 0.42, cut * 1.65, age)
	var last_outer := Vector3.ZERO
	var last_inner := Vector3.ZERO
	var last_color := Color.TRANSPARENT
	const STEPS := 22
	for i in STEPS + 1:
		var t := float(i) / STEPS
		var angle := (lerpf(tail, head, t) - 0.5) * (2.13 if overhead else 2.95)
		var axis := _forward * cos(angle) + across * sin(angle)
		var outer := pivot + axis * reach
		var inside := outer - axis * width * sin(PI * t)
		var hot := color.lerp(Color.WHITE, t * 0.74)
		hot.a = color.a * fade * t
		if i > 0:
			# Translucent fan under a thin, bright cutting edge.
			CombatEffectMesh.ribbon(_mesh, last_inner, last_outer, inside, outer, last_color, hot)
			CombatEffectMesh.line(_mesh, last_outer, outer, 0.024 * t, hot,
				_forward.cross(across))
		last_inner = inside
		last_outer = outer
		last_color = hot

func _thrust(chest: Vector3, color: Color) -> void:
	if _attached_trail: return
	var age := elapsed - contact
	var reach := smoothstep(-0.18, 0.015, age)
	var fade := 1.0 - smoothstep(0.015, 0.22, age)
	if reach * fade <= 0.0:
		return
	var tip := chest + _forward * (0.35 + 0.96 * reach)
	var start := chest.lerp(tip, 1.0 - fade)
	var bright := Color(color.lerp(Color.WHITE, 0.68), color.a * reach * fade)
	_line(start, tip, 0.045 * fade, bright)
	for side: int in [-1, 1]:
		var offset := _right * side * (0.17 if key == "keep_at_bay" else 0.075) * fade
		_line(start + offset, tip, 0.018 * fade, Color(color, bright.a * 0.68))

func _view_frame() -> Basis:
	var camera := get_viewport().get_camera_3d()
	return camera.global_basis.orthonormalized() if camera != null else Basis.IDENTITY

func _contact_flare(center: Vector3, color: Color) -> void:
	var t := (elapsed - contact) / 0.24
	if t >= 1.0:
		return
	# A short, depth-tested burst at the near surface of the target.
	# Spreading sparks in the camera plane also reads from overhead.
	var view := _view_frame()
	center += view.z * 0.21 - _forward * 0.12
	var flash := Color(color.lerp(Color.WHITE, 0.7), 0.98 * (1.0 - t))
	for i in 8:
		var angle := i * TAU / 8.0 + 0.37 + 0.24 * sin(i * 1.83)
		var axis := view.x * cos(angle) + view.y * sin(angle)
		var length := 0.21 + (i % 3) * 0.14
		var head := 0.2 + length * t * (2.0 - t)
		var tail := maxf(0.0, head - 0.32 * (1.0 - t))
		var side := view.z.cross(axis) * (0.046 * (1.0 - t))
		var base := center + axis * tail + Vector3.DOWN * (t * t * 0.15)
		var tip := center + axis * head + Vector3.DOWN * (t * t * 0.22)
		CombatEffectMesh.ribbon(_mesh, base - side, base, tip, tip, flash, Color(color, 0.15))
		CombatEffectMesh.ribbon(_mesh, base + side, base, tip, tip, flash, Color(color, 0.15))

# An expanding wave with a soft skirt facing inward. The crest is raised
# so the effect is still visible at grazing camera angles.
func _wave(center: Vector3, radius: float, width: float, color: Color) -> void:
	var last := Vector3.RIGHT
	for i in range(1, 49):
		var angle := i * TAU / 48.0
		var axis := Vector3(cos(angle), 0.0, sin(angle))
		var inner := center + Vector3.UP * width * 0.63
		CombatEffectMesh.ribbon(_mesh, inner + last * (radius - width), center + last * radius,
			inner + axis * (radius - width), center + axis * radius, color, color)
		last = axis

func _breath(center: Vector3, color: Color) -> void:
	for i in 2:
		var phase := clampf((elapsed - i * 0.16) / 1.24, 0.0, 1.0)
		if phase <= 0.0 or phase >= 1.0: continue
		var previous := Vector3.ZERO
		var last := Color.TRANSPARENT
		for j in 25:
			var t := j / 24.0
			var h := phase * 1.45 - 0.45 * (1.0 - t)
			var angle := PI * i + h * 11.6 + elapsed * 1.4
			var r := 0.34 + 0.18 * sin(PI * h)
			var point := center + Vector3(cos(angle) * r, 0.05 + h * 1.72, sin(angle) * r)
			var strength := maxf(0.0, sin(PI * h)) * t * (1.0 - smoothstep(0.78, 1.0, t))
			var tint := Color(color.lerp(Color.WHITE, t * 0.52), strength)
			if j > 0 and h > 0.0 and h < 1.02:
				CombatEffectMesh.ribbon(_mesh, previous + Vector3.DOWN * 0.11, previous,
					point + Vector3.DOWN * 0.11, point, last, tint)
				_line(previous, point, 0.024 * t, tint)
			previous = point
			last = tint

# Project the rim from the actual grip through the bash, including the
# blend from guard. A bare-handed parry keeps its analytic guard plane.
func _shield_cue(source: Node3D, chest: Vector3, color: Color) -> void:
	var bash := key == "shield_bash"
	var fade := 1.0 - smoothstep(0.36, 0.53, elapsed) if bash else 1.0 - smoothstep(0.66, 0.91, elapsed)
	if fade <= 0.0: return
	var brace := smoothstep(0.0, 0.18, elapsed)
	var shove := 0.0
	if bash:
		shove = smoothstep(contact - 0.16, contact, elapsed) * (1.0 - smoothstep(contact, contact + 0.18, elapsed))
	var normal := _forward
	var center := chest + normal * (0.31 + 0.14 * brace + 0.33 * shove)
	var equipped := false
	if source is ReplicatedActor3D:
		var visual := int(source._equipment_visuals.get(1, 0))
		var skeleton: Skeleton3D = source.get_skeleton()
		var hand: int = skeleton.find_bone(&"hand_l") if skeleton != null and visual >= 106 and visual <= 125 else -1
		if hand >= 0:
			var grip: Transform3D = global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_pose(hand)
			normal = (grip.basis * TechniqueClips.SHIELD_NORMAL).normalized()
			center = grip * TechniqueClips.SHIELD_CENTER + normal * 0.042
			equipped = true
		else:
			center += to_local(source.spell_target_position()) - chest
	var right := normal.cross(Vector3.UP).normalized()
	if right.is_zero_approx(): right = _right
	var up := right.cross(normal)
	var plane := Basis(right, normal, up)
	var extent := (0.40 + 0.045 * shove) * brace
	color.a *= fade
	var glow := Color(color.lerp(Color.WHITE, 0.24), color.a * 0.65)
	var last := right * extent
	for i in range(1, 33):
		var angle := i * TAU / 32.0
		var edge := (right * cos(angle) + up * sin(angle)) * extent
		var inner := center + normal * (0.07 if equipped else 0.14)
		CombatEffectMesh.ribbon(_mesh, inner + last * 0.74, center + last,
			inner + edge * 0.74, center + edge, glow, glow)
		last = edge
	for side: int in [-1, 1]:
		_arc(center, extent, 0.026, color, PI * 0.5, PI * side * brace, plane)
		if equipped: continue
		var span := right * side * (0.12 + 0.18 * brace)
		_line(center + span, center - up * 0.34, 0.04, color)
		_line(center + span, center + span * 0.84 + up * 0.17, 0.022, color)
	CombatEffectMesh.spark(_mesh, center + normal * 0.06, 0.07 + 0.05 * shove, color)

# A short gust at the push-off, then the weight settles back onto the
# rear foot. Only the dodge leaves a mark at the original world position.
func _withdraw(color: Color) -> void:
	var dodge := key == "step_back"
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var start := 0.06 if i == 0 else (0.49 if dodge else 0.18)
		var t := (elapsed - start) / (0.44 if dodge else 0.67)
		if t <= 0.0 or t >= 1.0: continue
		var push := t * (2.0 - t)
		var center := Vector3.ZERO if dodge and i == 0 else _origin
		center += _right * side * (0.13 if dodge else 0.04)
		var radius := 0.08 + (0.42 if dodge else 0.58) * push
		var height := (0.11 if dodge else 0.19) * sin(t * PI)
		var last := Vector3.ZERO
		var inner := Vector3.ZERO
		var previous := Color.TRANSPARENT
		for j in 17:
			var s := j / 16.0
			var turn := (s + 0.32 * t) * PI * 1.18 - 0.57
			var axis := _forward * cos(turn) + _right * side * sin(turn)
			var tip := center + axis * radius + Vector3.UP * (0.035 + height * s)
			var base := tip - axis * (0.16 * sin(PI * s)) + Vector3.UP * height * (1.0 - s)
			var light := Color(color.lerp(Color.WHITE, s * 0.55), sin(PI * s) * sin(PI * t) * 0.72)
			if j > 0:
				CombatEffectMesh.ribbon(_mesh, inner, last, base, tip, previous, light)
			last = tip
			inner = base
			previous = light
		_motes(center, t, Color(color, 0.52 * (1.0 - t)), 6, radius)

func _source_cue(source: Node3D, p: float, color: Color) -> void:
	var chest := _origin + Vector3.UP * 1.0
	var axis := Basis(_right, Vector3.UP, -_forward).orthonormalized()
	match key:
		"heavy_blow", "executioners_stroke", "sunder":
			_sweep(color, true)
		"measured_strike", "lunge", "backstab", "keep_at_bay":
			_thrust(chest, color)
		"cleave", "flurry", "hamstring":
			_sweep(color, false)
		"shield_bash", "brace", "riposte":
			if key == "riposte" and phase == "counter":
				_thrust(chest, color)
				return
			_shield_cue(source, chest, color)
		"intercept":
			var end := to_local(_target_point)
			for i: int in 6:
				var a := float(i) / 6.0
				var b := float(i + 1) / 6.0
				_line(chest.lerp(end, a) + Vector3.UP * sin(a * PI) * 0.35, chest.lerp(end, b) + Vector3.UP * sin(b * PI) * 0.35, 0.025, color)
			var travel := smoothstep(0.0, 0.52, elapsed)
			var light := chest.lerp(end, travel) + Vector3.UP * sin(travel * PI) * 0.35
			CombatEffectMesh.spark(_mesh, light, 0.115 * sin(travel * PI), color)
			_arc(_origin + Vector3.UP * 0.06, 0.48, 0.025, color, 0, TAU * 0.75)
		"fighting_retreat", "step_back":
			_withdraw(color)
		"charge":
			if phase == "land":
				var land := minf(elapsed / 0.53, 1.0)
				_wave(_origin + Vector3.UP * 0.04, 0.25 + land * (2.0 - land) * 0.74,
					0.18, Color(color, 0.92 * (1.0 - land)))
				_motes(_origin, p, color, 10, 0.9)
				return
			if phase == "strike":
				_thrust(chest, color)
				return
			if elapsed > 0.38: return
			color.a *= 1.0 - smoothstep(0.28, 0.38, elapsed)
			for side: int in [-1, 1]:
				var at := _origin + _right * side * 0.30 + Vector3.UP * 0.12
				_line(at - _forward * (0.25 + p * 0.7), at + _forward * 0.25, 0.045, color)
			_motes(_origin, p, Color(color, color.a * 0.5), 10, 0.65)
		"challenge", "provoke", "war_cry":
			for i in 3:
				var wave := clampf((elapsed - i * 0.14) / 0.92, 0.0, 1.0)
				if wave <= 0.0 or wave >= 1.0: continue
				var reach := 2.8 if key == "war_cry" else 1.4
				var center := _origin + Vector3.UP * (0.12 + i * 0.23 + 0.16 * sin(wave * PI))
				var tone := Color(color, 0.67 * sin(PI * pow(wave, 0.7)))
				var radius := 0.30 + wave * (2.0 - wave) * reach
				_wave(center, radius, 0.10 + 0.08 * wave, tone)
		"second_wind":
			var center := _origin
			if source is ReplicatedActor3D:
				var torso := to_local(source.spell_target_position())
				center.x = torso.x
				center.z = torso.z
			_motes(center + Vector3.UP * 0.2, p, color, 16, 0.6, true)
			_breath(center, color)
		_:
			# One short pulse at release. The missile itself belongs to the server.
			if phase == "shot" and key in Presentation.RANGED and elapsed < 0.24:
				var t := elapsed / 0.24
				var launch := _release_point + _forward * (0.12 + t * 0.34)
				var pulse := Color(color, color.a * (1.0 - t))
				_arc(launch, 0.05 + 0.26 * t, 0.028 * (1.0 - t), pulse,
					0.0, TAU, axis * Basis(Vector3.RIGHT, PI * 0.5))
				_motes(launch, t, pulse, 6, 0.35)

func _impact_cue(center: Vector3, floor: Vector3, p: float, color: Color) -> void:
	if key not in Presentation.SUPPORT or phase == "counter":
		# Low cuts cross below the torso. Use a fraction of the target's
		# own height so the flash also scales to other body sizes.
		var at := center
		if key in ["hamstring", "cleave", "sunder"]:
			at = floor.lerp(center, 0.39)
		elif key not in Presentation.RANGED and key != "shield_bash":
			at = floor.lerp(center, 0.78)
		_contact_flare(at, color)
	match key:
		"shield_bash":
			_arc(center, 0.16 + p * 0.48, 0.04 * (1.0 - p), color, 0, TAU,
				Basis(_right, _forward, Vector3.UP))
			for i: int in 3:
				var angle := elapsed * 4 + i * TAU / 3
				CombatEffectMesh.spark(_mesh, center + Vector3(cos(angle) * 0.21, 0.65, sin(angle) * 0.21), 0.045, color)
		"sunder":
			for side: int in [-1, 1]:
				_line(center + Vector3.UP * 0.3, center + _right * side * (0.16 + p * 0.22), 0.045, color)
				_line(center + _right * side * (0.16 + p * 0.22), center + Vector3.DOWN * 0.35 + _right * side * 0.10, 0.035, color)
			_motes(center, p, color, 14, 0.85)
		"hamstring", "pinning_shot":
			_arc(floor + Vector3.UP * 0.09, 0.20 + p * 0.3, 0.04, color, -elapsed, TAU * 0.85)
			for side: int in [-1, 1]:
				_line(floor + _right * side * 0.4 + Vector3.UP * 0.04, floor + _right * side * 0.14 + Vector3.UP * 0.25, 0.035, color)
		"mark_target", "challenge", "provoke", "aimed_shot":
			var view := _view_frame()
			var width := 0.29 + 0.21 * (1.0 - smoothstep(0.0, 0.26, p))
			for side: int in [-1, 1]:
				for top: int in [-1, 1]:
					var corner := center + (view.x * side + view.y * top) * width
					CombatEffectMesh.line(_mesh, corner, corner - view.x * side * 0.13, 0.032, color, view.z)
					CombatEffectMesh.line(_mesh, corner, corner - view.y * top * 0.13, 0.032, color, view.z)
		"backstab", "executioners_stroke":
			for side: int in [-1, 1]:
				_line(center + _right * side * 0.32 + Vector3.UP * 0.3, center - _right * side * 0.32 + Vector3.DOWN * 0.3, 0.065 * (1.0 - p), color)
			_motes(center, p, color, 10, 0.5)
		"keep_at_bay":
			for i: int in 3:
				_arc(floor + _forward * (p * 0.6 + i * 0.15) + Vector3.UP * 0.15, 0.35 + i * 0.14, 0.035, color, atan2(_forward.z, _forward.x) - 0.7, 1.4)
		"intercept", "brace", "war_cry", "second_wind":
			_arc(floor + Vector3.UP * 0.06, 0.25 + p * 0.65, 0.025, color)
			_motes(floor + Vector3.UP * 0.10, p, color, 14, 0.7, true)
		_:
			_motes(center, p, color, 18 if key in ["heavy_blow", "volley", "charge"] else 9, 0.9)
			_arc(floor + Vector3.UP * 0.05, 0.12 + p * 0.6, 0.018, Color(color, color.a * 0.4), 0, TAU * 0.8)
