extends Node3D
## Live leather straps between the existing bridle and posed finger grips.
## Like the live bowstring, this attachment does not replace a source model.
const Materials := preload("res://src/mounts/mount_materials.gd")

var surface := ImmediateMesh.new()
var settings: Dictionary
## Offset from the pelvis to the raised front of this saddle, in metres.
## Mirror the width to secure a rein on each side when both hands are busy.
var pommel := Vector3(.055, .12, .21)
var _legacy_points: Dictionary = {}
var _legacy_lengths: Dictionary = {}
var _legacy_grip_points: Dictionary = {}
var _native_provider: WeakRef
var _native_rider := 0
var last_points: Dictionary:
	get: return _native_geometry().get("points", _legacy_points)
var last_lengths: Dictionary:
	get: return _native_geometry().get("lengths", _legacy_lengths)
var last_grip_points: Dictionary:
	get: return _native_geometry().get("gripPoints", _legacy_grip_points)
var straps: MeshInstance3D

func configure(profile: Dictionary) -> void:
	settings = profile
	if profile.has("parkedGripMetres"):
		var grip: Array = profile.parkedGripMetres
		pommel = Vector3(grip[0], grip[1], grip[2])
	var material := ShaderMaterial.new()
	material.shader = Materials.REIN
	material.set_shader_parameter("leather", Color(str(settings.colour)))
	material.set_shader_parameter("segments", int(settings.segments))
	# A full halter adds the noseband first and then both cheek pieces.
	# Locate their keepers by the actual lengths of the fitted strips.
	var paths: Array = settings.get("bridlePathsNative", [])
	if paths.size() == 3:
		var first: int = paths[0].size() - 1
		material.set_shader_parameter("cheek_starts", Vector2i(first, first + paths[1].size() - 1))
	straps = MeshInstance3D.new()
	straps.name = "LiveReins"
	straps.mesh = surface
	straps.material_override = material
	add_child(straps)

func set_native_provider(backend: RefCounted, rider: int) -> void:
	_native_provider = weakref(backend) if backend != null else null
	_native_rider = rider

func _native_geometry() -> Dictionary:
	var backend = _native_provider.get_ref() if _native_provider != null else null
	return backend.mounted_rein_snapshot(_native_rider, true) if backend != null else {}

func native_presentation_stats() -> Dictionary:
	var backend = _native_provider.get_ref() if _native_provider != null else null
	return backend.mounted_rein_snapshot(_native_rider, false) if backend != null else {"available": false, "backend": "legacy"}

func grip_world(rig: Skeleton3D, side: String) -> Vector3:
	# The line passes through the curled fingers rather than ending at the
	# wrist socket. These bones belong to the unchanged canonical player rig.
	var middle := rig.get_bone_global_pose(rig.find_bone("middle_02_" + side)).origin
	var ring := rig.get_bone_global_pose(rig.find_bone("ring_02_" + side)).origin
	return rig.to_global((middle + ring) * .5)

func grip_exit_world(rig: Skeleton3D, side: String) -> Vector3:
	var index := rig.get_bone_global_pose(rig.find_bone("index_02_" + side)).origin
	var thumb := rig.get_bone_global_pose(rig.find_bone("thumb_02_" + side)).origin
	return rig.to_global((index + thumb) * .5)

func update_contact(anchors: Dictionary, rig: Skeleton3D, seat_basis: Basis, grips: Dictionary = {}, bridle_paths: Array[PackedVector3Array] = []) -> void:
	set_native_provider(null, 0)
	if straps.mesh != surface:
		straps.mesh = surface
	visible = true
	last_points.clear()
	last_lengths.clear()
	last_grip_points.clear()
	surface.clear_surfaces()
	surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: String in ["l", "r"]:
		var start: Vector3 = anchors[side]
		var finish := grip_world(rig, side)
		if grips.has(side):
			finish = grips[side][0]
		var sign_value := 1.0 if side == "l" else -1.0
		var points := PackedVector3Array()
		var length := 0.0
		var count := int(settings.segments)
		for index: int in range(count + 1):
			var u := float(index) / count
			var slack := sin(PI * u)
			var point := start.lerp(finish, u)
			# Run outside either side of the mane, with a little hanging slack.
			point += seat_basis.x * sign_value * float(settings.sideClearanceMetres) * slack
			point += Vector3.DOWN * float(settings.sagMetres) * slack
			if index > 0:
				length += point.distance_to(to_global(points[index - 1]))
			points.append(to_local(point))
		_strip(points)
		# The incoming strap enters between the curled fingers, crosses the
		# palm and emerges beside the thumb. A short hanging end makes the
		# actual hold readable from the game camera as well as the side.
		var exit := grip_exit_world(rig, side)
		if grips.has(side):
			exit = grips[side][1]
		var tail := exit + Vector3.DOWN * float(settings.looseEndLengthMetres)
		tail += seat_basis.x * sign_value * float(settings.looseEndSpreadMetres) - seat_basis.z * .025
		var grip_points := PackedVector3Array([to_local(finish), to_local(exit)])
		for index: int in range(1, 9):
			var u := float(index) / 8.0
			var point := exit.lerp(tail, u)
			point += seat_basis.x * sign_value * .015 * sin(PI * u)
			grip_points.append(to_local(point))
		_strip(grip_points)
		last_points[side] = points
		last_lengths[side] = length
		last_grip_points[side] = grip_points
	for path: PackedVector3Array in bridle_paths:
		var points := PackedVector3Array()
		for point: Vector3 in path:
			points.append(to_local(point))
		_strip(points, true)
	surface.surface_end()

# Keep this ring construction in sync with MountedReinRenderer::strip.
# Each joint has one rectangular section, shared by the two neighbours.
func _strip(points: PackedVector3Array, fitted := false) -> void:
	var end := points.size() - 1
	if end < 1:
		return
	var loop := end >= 3 and points[0].distance_squared_to(points[end]) < 1e-10
	var axis := Vector3.ZERO
	if fitted:
		# A noseband lies flat on the muzzle, with its width perpendicular
		# to the plane of the loop. Open chin straps use the same convention.
		for i: int in range(1, end):
			axis += (points[i] - points[0]).cross(points[i + 1] - points[0])
		axis = axis.normalized() if axis.length_squared() > 1e-12 else Vector3.ZERO
	var roll := deg_to_rad(float(settings.crossSectionRollDegrees))
	var up := global_basis.inverse() * Vector3.UP
	var across := Vector3.ZERO
	var previous := Vector3.ZERO
	var a: Array[Vector3] = []
	var first: Array[Vector3] = []
	for i: int in range(end + 1):
		var p := points[0] if loop and i == end else points[i]
		var before := points[i - 1] if i > 0 else (points[end - 1] if loop else p)
		var after := points[i + 1] if i < end else (points[1] if loop else p)
		var leaving := (after - p).normalized()
		var direction := (p - before).normalized() + leaving
		if direction.length_squared() < 1e-8:
			direction = leaving
		if direction.is_zero_approx():
			direction = previous if i > 0 else Vector3.FORWARD
		direction = direction.normalized()

		var planar := axis - direction * axis.dot(direction)
		if planar.length_squared() > 1e-6:
			across = planar.normalized()
		elif i == 0:
			across = up - direction * up.dot(direction)
			if across.length_squared() < 1e-6:
				var side := Vector3.RIGHT if absf(direction.x) < .9 else Vector3.BACK
				across = side - direction * side.dot(direction)
			across = across.normalized().rotated(direction, roll)
		else:
			# Parallel transport keeps the free strap from flipping at vertical.
			var d := 1.0 + previous.dot(direction)
			if d > .001:
				across -= (previous + direction) * (across.dot(direction) / d)
			across = (across - direction * across.dot(direction)).normalized()
		previous = direction
		var wide := across * float(settings.widthMetres) * .5
		var thin := direction.cross(across) * float(settings.thicknessMetres) * .5
		var b: Array[Vector3] = [p + wide + thin, p - wide + thin, p - wide - thin, p + wide - thin]
		if loop and i == 0:
			first = b
		if loop and i == end:
			b = first
		if i > 0:
			for face: int in range(4):
				var next := (face + 1) % 4
				_triangle(a[face], a[next], b[next])
				_triangle(a[face], b[next], b[face])
		a = b

func _triangle(a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b - a).cross(c - a).normalized()
	for point: Vector3 in [a, b, c]:
		surface.surface_set_normal(normal)
		surface.surface_add_vertex(point)
