class_name MissileFlight3D
extends Node3D
## Cosmetic flight over the authoritative shot. A tapered streak follows
## the actual arc and stays legible when the optional prop art is absent.
const FLIGHT_SECONDS := 0.25
const ARROW_PATH := RangerBow3D.ARROW_PATH
const ARROW_LENGTH := 0.84034
var origin := Vector3.ZERO
var destination := Vector3.ZERO
var elapsed := 0.0
var flight_seconds := FLIGHT_SECONDS
var _arc_height := 0.12
var _arrow: Node3D
var _bolt_length := 0.0
var _trail := ImmediateMesh.new()
var _trail_material := CombatEffectMesh.material()
var _trail_node: MeshInstance3D

func configure(from_position: Vector3, to_position: Vector3,
		release_origin: Variant = null, ground_target := false, bolt_length := 0.0) -> void:
	_bolt_length = bolt_length
	origin = release_origin as Vector3 if release_origin is Vector3 else from_position + Vector3.UP * 1.1
	destination = to_position + Vector3.UP * (0.06 if ground_target else 1.0)
	var distance := origin.distance_to(destination)
	flight_seconds = clampf(distance / 28.0, 0.12, 0.65)
	_arc_height = clampf(distance * 0.025, 0.04, 0.45)
	global_position = origin
	_arrow = RangerBow3D.instantiate_arrow()
	if _arrow != null:
		_arrow.name = "Shaft"
		add_child(_arrow)
	_trail_node = MeshInstance3D.new()
	_trail_node.name = "Trail"
	_trail_node.mesh = _trail
	_trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_trail_node)
	_update_visual(0.0)

func point_at(progress: float) -> Vector3:
	return origin.lerp(destination, progress) + Vector3.UP * (4.0 * _arc_height * progress * (1.0-progress))

func _direction(progress: float) -> Vector3:
	return (destination - origin + Vector3.UP * (4.0 * _arc_height * (1.0 - 2.0 * progress))).normalized()

## Bows release at the nock. Crossbows and cannons release at the point,
## so the shorter shaft starts behind the tip for their whole flight.
## The flight clock and reported landing stay fixed.
func _tail_at(progress: float) -> Vector3:
	if _arrow == null:
		return point_at(progress)
	var behind := _bolt_length if _bolt_length > 0.0 else progress * ARROW_LENGTH
	return point_at(progress) - _direction(progress) * behind

func _update_visual(progress: float) -> void:
	global_position = point_at(progress)
	var tangent := _direction(progress)
	if _arrow != null and tangent.length_squared() > 0.00001:
		var up := Vector3.RIGHT if absf(tangent.dot(Vector3.UP)) > 0.99 else Vector3.UP
		var heading := Basis.looking_at(tangent, up)
		if _bolt_length > 0.0:
			heading.z *= _bolt_length / ARROW_LENGTH
		_arrow.global_transform = Transform3D(heading, _tail_at(progress))
	_trail.clear_surfaces()
	_trail.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _trail_material)
	var tail_fraction := minf(progress, 0.055 / flight_seconds)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var normal := camera.global_basis.z if camera != null else Vector3.UP
	var last := to_local(_tail_at(progress - tail_fraction))
	var previous_side := Vector3.ZERO
	var previous_ink := Color.TRANSPARENT
	for i in range(1, 9):
		var t := float(i) / 8.0
		var point := to_local(_tail_at(progress - tail_fraction * (1.0 - t)))
		var side := (point - last).cross(normal).normalized() * 0.052 * t
		var ink := Color(1.0, 0.64 + 0.25 * t, 0.23 + 0.44 * t, 0.65 * t * t)
		CombatEffectMesh.ribbon(_trail, last - previous_side, last, point - side, point, previous_ink, ink)
		CombatEffectMesh.ribbon(_trail, last + previous_side, last, point + side, point, previous_ink, ink)
		CombatEffectMesh.line(_trail, last, point, 0.022 * t, ink, normal)
		previous_side = side
		previous_ink = ink
		last = point
	if progress > 0.0:
		CombatEffectMesh.spark(_trail, last, 0.063, Color(1.0, 0.92, 0.64, 0.84))
	_trail.surface_end()

func _process(delta: float) -> void:
	elapsed += delta
	var progress := clampf(elapsed / flight_seconds, 0.0, 1.0)
	_update_visual(progress)
	if progress >= 1.0:
		queue_free()
