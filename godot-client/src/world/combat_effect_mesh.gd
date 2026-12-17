class_name CombatEffectMesh
extends RefCounted
## Thin, layered geometry stays legible in Compatibility without bloom.
static func material() -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	result.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	result.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	result.vertex_color_use_as_albedo = true
	result.cull_mode = BaseMaterial3D.CULL_DISABLED
	result.no_depth_test = false
	return result

static func line(mesh: ImmediateMesh, a: Vector3, b: Vector3, width: float,
		color: Color, normal := Vector3.UP) -> void:
	var side := (b - a).cross(normal).normalized() * width * 0.5
	if side.length_squared() < 0.0000001:
		side = Vector3.RIGHT * width * 0.5
	mesh.surface_set_color(color)
	var a_minus := a - side
	var a_plus := a + side
	var b_plus := b + side
	var b_minus := b - side
	mesh.surface_add_vertex(a_minus)
	mesh.surface_add_vertex(a_plus)
	mesh.surface_add_vertex(b_plus)
	mesh.surface_add_vertex(a_minus)
	mesh.surface_add_vertex(b_plus)
	mesh.surface_add_vertex(b_minus)

static func arc(mesh: ImmediateMesh, centre: Vector3, radius: float, width: float,
		color: Color, start := 0.0, sweep := TAU, basis := Basis.IDENTITY) -> void:
	var steps := maxi(3, ceili(absf(sweep) * 12.0))
	var angle := start + sweep * float(0) / steps
	var previous := centre + basis * Vector3(cos(angle), 0, sin(angle)) * radius
	for step: int in steps:
		angle = start + sweep * float(step + 1) / steps
		var next := centre + basis * Vector3(cos(angle), 0, sin(angle)) * radius
		line(mesh, previous, next, width, color, basis.y)
		previous = next

## Sweep a tapered band behind its moving tip. Adjacent segments share
## a radial edge, including where the trail curves steeply around a palm.
static func orbit(mesh: ImmediateMesh, center: Vector3, radius: float, width: float,
		color: Color, head: float, sweep: float, basis := Basis.IDENTITY) -> void:
	var steps := maxi(3, ceili(absf(sweep) * 8.0))
	var spoke := basis * Vector3(cos(head), 0.0, sin(head))
	var inside := center + spoke * (radius - width * 0.5)
	var outside := center + spoke * (radius + width * 0.5)
	var hot := color
	for i in steps:
		var t := (i + 1.0) / steps
		var angle := head - sweep * t
		spoke = basis * Vector3(cos(angle), 0.0, sin(angle))
		var half_width := width * (0.5 - t * 0.40)
		var a := center + spoke * (radius - half_width)
		var b := center + spoke * (radius + half_width)
		var dim := Color(color, color.a * (1.0 - t * t))
		mesh.surface_set_color(hot)
		mesh.surface_add_vertex(inside)
		mesh.surface_add_vertex(outside)
		mesh.surface_set_color(dim)
		mesh.surface_add_vertex(b)
		mesh.surface_add_vertex(b)
		mesh.surface_add_vertex(a)
		mesh.surface_set_color(hot)
		mesh.surface_add_vertex(inside)
		hot = dim
		inside = a
		outside = b

static func spark(mesh: ImmediateMesh, centre: Vector3, size: float, color: Color) -> void:
	mesh.surface_set_color(color)
	var up := centre + Vector3.UP * size
	var down := centre - Vector3.UP * size
	var right := Vector3.RIGHT * size * 0.38
	mesh.surface_add_vertex(up)
	mesh.surface_add_vertex(centre + right)
	mesh.surface_add_vertex(down)
	mesh.surface_add_vertex(up)
	mesh.surface_add_vertex(down)
	mesh.surface_add_vertex(centre - right)
	var forward := Vector3.FORWARD * size * 0.38
	mesh.surface_add_vertex(up)
	mesh.surface_add_vertex(centre + forward)
	mesh.surface_add_vertex(down)
	mesh.surface_add_vertex(up)
	mesh.surface_add_vertex(down)
	mesh.surface_add_vertex(centre - forward)

## A crossed diamond with its brightest row in the middle. The four
## triangles taper to transparent tips so long sparks leave the hand visible.
static func glint(mesh: ImmediateMesh, centre: Vector3, length: float, width: float, color: Color) -> void:
	var height := Vector3.UP * length
	var clear := Color(color, 0.0)
	const AXES := [Vector3.RIGHT, Vector3.FORWARD]
	mesh.surface_set_color(clear)
	for axis: Vector3 in AXES:
		var a := centre - axis * width
		var b := centre + axis * width
		mesh.surface_add_vertex(centre + height)
		mesh.surface_set_color(color)
		mesh.surface_add_vertex(a)
		mesh.surface_add_vertex(b)
		mesh.surface_add_vertex(b)
		mesh.surface_add_vertex(a)
		mesh.surface_set_color(clear)
		mesh.surface_add_vertex(centre - height)

## Two consecutive edges of a tapered trail, fading toward the inside.
static func ribbon(mesh: ImmediateMesh, inner_a: Vector3, outer_a: Vector3,
		inner_b: Vector3, outer_b: Vector3, a: Color, b: Color) -> void:
	mesh.surface_set_color(Color(a, 0.0))
	mesh.surface_add_vertex(inner_a)
	mesh.surface_set_color(a)
	mesh.surface_add_vertex(outer_a)
	mesh.surface_set_color(b)
	mesh.surface_add_vertex(outer_b)
	mesh.surface_add_vertex(outer_b)
	mesh.surface_set_color(Color(b, 0.0))
	mesh.surface_add_vertex(inner_b)
	mesh.surface_add_vertex(inner_a)
