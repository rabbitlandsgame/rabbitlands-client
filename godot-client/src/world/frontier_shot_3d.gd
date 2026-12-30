extends Node3D
## One budgeted effect for a whole creature shot. FIRE is authoritative.
## The visible projectile waits for the actual animated release, including
## when the rig is scaled, turning, paused or running at a reduced rate.
const BOLT_LENGTH := .41
const COLORS := {
	&"cinder": Color("ff7b32"), &"frost": Color("80dfff"),
	&"gale": Color("b0acff"), &"tide": Color("39efdc"),
	&"thorn": Color("93e849"), &"shade": Color("d26bff"),
	&"stone": Color("ffcc68"),
}
var _source: ReplicatedActor3D
var _target: Node3D
var _sequence: int
var _kind: StringName
var _shaft: Node3D
var _mesh: ImmediateMesh
var _material: StandardMaterial3D
var _ink: Color
var _time := 0.0
var _travel := 0.0
var _start: Vector3
var _end: Vector3

func configure(source: ReplicatedActor3D, target: Node3D) -> void:
	_source = source
	_target = target
	_sequence = source.frontier_shot.sequence
	_kind = source.frontier_shot.kind
	if _kind in [&"arrow", &"bolt"]:
		_shaft = RangerBow3D.instantiate_arrow()
		if _shaft != null:
			add_child(_shaft)
			_shaft.hide()
	else:
		_ink = COLORS.get(_kind, Color.WHITE)
		_mesh = ImmediateMesh.new()
		_material = CombatEffectMesh.material()
		var glow := MeshInstance3D.new()
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glow.mesh = _mesh
		add_child(glow)
	# Sample after the AnimationPlayer updates this frame's bone positions.
	process_priority = 1

func _process(delta: float) -> void:
	_time += delta
	if _travel > 0.0:
		_spell_flight()
		return
	if not is_instance_valid(_source) or not is_instance_valid(_target) \
			or not _source.is_inside_tree() or not _target.is_inside_tree() or _time > 2.0:
		queue_free()
		return
	var shot := _source.frontier_shot
	if shot == null or shot.sequence != _sequence or _source.current_action != shot.action:
		queue_free()
		return
	var charge := _source.presentation_action_time() / shot.release
	_start = _source.ranged_release_origin()
	_end = _target.global_position
	if _target is ReplicatedActor3D:
		_end += Vector3.UP * clampf((_target as ReplicatedActor3D).head_height() * .56, .25, 2.65)
	global_position = _start
	if charge < 1.0:
		if _mesh != null:
			_charge(charge)
		elif _shaft != null and charge > .42:
			_load_shaft(charge)
		return
	if _mesh == null:
		if _shaft != null:
			_shaft.queue_free()
		var flight := MissileFlight3D.new()
		add_child(flight)
		flight.configure(_start, _end - Vector3.UP, _start, false,
			BOLT_LENGTH if _kind == &"bolt" else 0.0)
		flight.tree_exiting.connect(queue_free)
		set_process(false)
	else:
		_travel = clampf(_start.distance_to(_end) / 20.0, .14, .64)
		_time = 0.0
		_spell_flight()

func _load_shaft(charge: float) -> void:
	var direction := _start.direction_to(_end)
	if direction == Vector3.ZERO:
		return
	var up := Vector3.RIGHT if absf(direction.y) > .99 else Vector3.UP
	var heading := Basis.looking_at(direction, up)
	var length := BOLT_LENGTH if _kind == &"bolt" else MissileFlight3D.ARROW_LENGTH
	heading.z *= length / MissileFlight3D.ARROW_LENGTH
	var tail := _start - direction * length if _kind == &"bolt" else _start
	_shaft.global_transform = Transform3D(heading, tail)
	_shaft.show()
	_shaft.scale.z *= smoothstep(.42, .61, charge)

func _charge(charge: float) -> void:
	_mesh.clear_surfaces()
	if charge < .05:
		return
	var power := smoothstep(.05, .85, charge)
	var radius := (.09 + .11 * sin(charge * PI)) * power
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	var plane := Basis(Vector3.RIGHT, .92).rotated(Vector3.UP, charge * 4.0)
	for i in 2:
		var angle := charge * 8.0 + i * PI
		CombatEffectMesh.orbit(_mesh, Vector3.ZERO, radius, .028 * power,
			Color(_ink, power), angle, 2.45, plane)
	CombatEffectMesh.glint(_mesh, Vector3.ZERO, .27 * power, .135 * power, _ink)
	CombatEffectMesh.spark(_mesh, Vector3.ZERO, .105 * power, Color.WHITE)
	_mesh.surface_end()

func _point(t: float) -> Vector3:
	return _start.lerp(_end, t) + Vector3.UP * (.64 * t * (1.0 - t))

func _spell_flight() -> void:
	var t := minf(_time / _travel, 1.0)
	var burst := maxf(0.0, (_time - _travel) / .18)
	if burst >= 1.0:
		queue_free()
		return
	global_position = _point(t)
	var view := get_viewport().get_camera_3d()
	var normal := view.global_basis.z if view != null else Vector3.UP
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	var first := maxf(0.0, (_time - .095) / _travel)
	if first < t:
		var last := _point(first) - global_position
		var edge := Vector3.ZERO
		var tint := Color(_ink, 0.0)
		for step in range(1, 9):
			var f := step / 8.0
			var point := _point(lerpf(first, t, f)) - global_position
			var side := (point - last).cross(normal).normalized() * .11 * f
			var hot := Color(_ink, f * f)
			CombatEffectMesh.ribbon(_mesh, last - edge, last, point - side, point, tint, hot)
			CombatEffectMesh.ribbon(_mesh, last + edge, last, point + side, point, tint, hot)
			CombatEffectMesh.line(_mesh, last, point, .035 * f, Color(_ink.lightened(.56), f), normal)
			if step % 3 == 0 and burst == 0.0:
				var fleck := point + side * sin(27.0 * _time + step) * 1.8
				CombatEffectMesh.glint(_mesh, fleck, .07 * f, .03 * f, hot)
			last = point
			edge = side
			tint = hot
	if burst > 0.0:
		for i in 8:
			var angle := TAU * i / 8.0
			var ray := Vector3(cos(angle), sin(angle), sin(angle * 3.0))
			CombatEffectMesh.line(_mesh, ray * .33 * burst, ray * (.17 + .3 * burst),
				.026, Color(_ink, 1.0 - burst), normal)
	CombatEffectMesh.glint(_mesh, Vector3.ZERO, .24, .18, Color(_ink, 1.0 - burst))
	CombatEffectMesh.spark(_mesh, Vector3.ZERO, .14 * (1.0 - burst), Color.WHITE)
	_mesh.surface_end()
