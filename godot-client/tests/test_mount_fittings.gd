extends SceneTree
## The browser and the desktop fallback draw the same joined strap as the
## native renderer. The live parity fixture is test_rust_mounted_reins.gd.
const Portrait := preload("res://src/mounts/mount_portrait.gd")
const Profiles := preload("res://src/mounts/mount_profiles.gd")
const Tack := preload("res://src/mounts/borrowed_mount_tack.gd")
var checks := 0
var failures := 0

class Probe extends "res://src/mounts/mount_reins.gd":
	var vertices := PackedVector3Array()

	func _triangle(a: Vector3, b: Vector3, c: Vector3) -> void:
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)

func _init() -> void:
	call_deferred("run")

func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _check_strip(probe: Probe, points: PackedVector3Array, fitted: bool, label: String) -> void:
	probe.vertices.clear()
	probe._strip(points, fitted)
	var vertices := probe.vertices
	var count := points.size() - 1
	expect(vertices.size() == count * 24, label + " keeps four unindexed quads per segment")
	if vertices.size() != count * 24:
		return
	for segment: int in count:
		var start := segment * 24
		var adjacent := ((segment + 1) % count) * 24
		for face: int in 4:
			var i := start + face * 6
			var next := start + ((face + 1) % 4) * 6
			var width := float(probe.settings.widthMetres if face % 2 == 0 else probe.settings.thicknessMetres)
			expect(vertices[i].is_finite() and vertices[i + 5].is_finite(), label + " finite endpoints")
			expect(absf(vertices[i].distance_to(vertices[i + 1]) - width) < 0.000002, label + " width at start")
			expect(absf(vertices[i + 4].distance_to(vertices[i + 5]) - width) < 0.000002, label + " width at end")
			expect(vertices[i + 1] == vertices[next] and vertices[i + 4] == vertices[next + 5], label + " side edge")
			if segment + 1 < count or points[0] == points[-1]:
				expect(vertices[i + 5] == vertices[adjacent + face * 6], label + " watertight bend")

func _check_irons(mount: Dictionary, label: String) -> void:
	var settings: Dictionary = mount.borrowedTack
	# Solve at two scene scales. The foot offset is in rider metres while
	# the saddle, skirt and attachment are in the mount's native units.
	for metres: float in [0.9, 1.7]:
		var fit := Tack.Fit.new(settings, mount, metres)
		var origin := _v(settings.positionNative) - _v(mount.seatPositionNative)
		for side: int in [-1, 1]:
			var mirror := Vector3(side, 1, 1)
			var rest: Vector3 = Tack.IRON * mirror
			var target := (_v(mount.footOffsetMetres) + Tack.SOLE_METRES) * mirror
			var moved := fit.point(rest, Tack.Part.METAL)
			expect(((origin + moved) * metres).distance_to(target) < 0.00002, label + " iron follows boot")
			var basis := fit.differential(rest, Tack.Part.METAL, moved)
			expect(basis.is_finite() and basis.determinant() > 0, label + " preserves iron winding")

func _check_saddle(id: String, mount: Dictionary) -> void:
	var preview := Portrait.new()
	root.add_child(preview)
	preview.configure(id)
	var piece := preview.find_child("BorrowedPonySaddle", true, false) as MeshInstance3D
	expect(piece != null, id + " mounts a fitted saddle")
	if piece != null:
		var material := piece.get_active_material(0) as ShaderMaterial
		expect(material != null and material.shader == Tack.Materials.SADDLE, id + " leather finish")
		if material != null:
			for channel in ["paint", "leather_normal", "surface_map"]:
				expect(material.get_shader_parameter(channel) is Texture2D, id + " keeps pony " + channel)
			expect(material.get_shader_parameter("trim") == Color(mount.borrowedTack.trimColour),
				id + " has its own trim")
		var arrays := piece.mesh.surface_get_arrays(0)
		var tags: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		expect(tags.size() == points.size() * 4 and arrays[Mesh.ARRAY_TEX_UV].size() == points.size(),
			id + " every vertex carries the original position, part and UV")
		var seen := {}
		var fit := Tack.Fit.new(mount.borrowedTack, mount, preview.actor.get_skeleton().global_basis.y.length())
		var origin := _v(mount.borrowedTack.positionNative)
		for i in points.size():
			var j := i * 4
			var p := Vector3(tags[j], tags[j + 1], tags[j + 2])
			var part := int(tags[j + 3])
			seen[part] = true
			var point := fit.point(p, part)
			var basis := fit.differential(p, part, point)
			expect(basis.is_finite() and basis.determinant() > .00001 and normals[i].is_normalized() and
				points[i].distance_to(origin + point) < .00002, id + " consistent saddle frame")
		for part: int in Tack.Part.values():
			expect(seen.has(part), id + " includes saddle piece " + str(part))
		for i in range(0, indices.size(), 3):
			var a := tags[4 * indices[i] + 3]
			expect(a == tags[4 * indices[i + 1] + 3] and a == tags[4 * indices[i + 2] + 3],
				id + " no triangle spans two materials")
	preview.free()


func run() -> void:
	for id: String in Profiles.PATHS:
		var mount := Profiles.read(id)
		var p := Probe.new()
		root.add_child(p)
		p.configure(mount.reins)
		expect(mount.reins.has("parkedGripMetres") and p.pommel == _v(mount.reins.parkedGripMetres),
			id + " uses its own saddle when both hands are busy")
		expect(p.pommel.is_finite() and p.pommel.x > 0 and p.pommel.z > 0 and p.pommel.length() < .35,
			id + " attachment is beside the pommel")
		var sockets: Dictionary = mount.reins.bridleAnchorsNative
		var left := _v(sockets.l)
		var right := _v(sockets.r)
		expect(left.x > right.x, id + " reins stay on their own side")
		var sections := PackedVector3Array()
		for path: Array in mount.reins.get("bridlePathsNative", []):
			var points := PackedVector3Array()
			for point: Array in path:
				points.append(_v(point))
			expect(points.size() >= 2 and points.size() <= 64, id + " native path budget")
			_check_strip(p, points, true, id)
			sections.append_array(points)
		if mount.has("borrowedTack"):
			expect(sections.has(left) and sections.has(right), id + " both sockets lie on the harness")
			_check_irons(mount, id)
			_check_saddle(id, mount)
		_check_strip(p, PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3(0, 2, 1),
				Vector3(0, 2, 2), Vector3(1, 2, 2)]), false, id + " vertical rein")
		p.free()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Mount fittings: ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
