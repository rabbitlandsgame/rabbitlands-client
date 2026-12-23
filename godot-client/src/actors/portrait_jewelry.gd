extends RefCounted
## A head-bone socket and two instances of one shared casting. The source
## inlay and stud are retained by fit_portrait_jewelry.py. The attachment
## lives on this actor only and follows its model scale, animation and layers.

const DATA := "res://data/actors/portrait_jewelry.json"
const METAL := preload("res://src/actors/portrait_jewelry.gdshader")
const SOCKET := &"PortraitJewelry"
static var _source: Dictionary = {}
static var _pieces := {}

static func present(skeleton: Skeleton3D, sex: String, style: int, headwear: int,
		face: RLHeadAppearance, layers: int, native_model: Node3D, native_shape: Dictionary) -> void:
	if skeleton == null:
		return
	var socket := skeleton.get_node_or_null(NodePath(SOCKET)) as BoneAttachment3D
	if style < 1 or style > 4:
		if socket != null:
			skeleton.remove_child(socket)
			socket.queue_free()
		return
	var head := skeleton.find_bone("Head")
	if head < 0:
		return
	if socket == null:
		socket = BoneAttachment3D.new()
		socket.name = SOCKET
		socket.bone_name = &"Head"
		skeleton.add_child(socket)
		for side: String in ["Right", "Left"]:
			var piece := MeshInstance3D.new()
			piece.name = "Earring" + side
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			piece.visibility_range_end = 12.0
			piece.visibility_range_end_margin = 1.0
			socket.add_child(piece)
	# Closed helmets and hoods cover the lobe. Open headwear has a
	# validated entry in the fitted headwear registry.
	socket.visible = headwear == 0 or (RLHeadwearFit.has_piece(headwear)
		and not bool(RLHeadwearFit.piece(headwear).get("coversHair", false)))
	var female := sex == "female"
	var to_head := skeleton.get_bone_global_rest(head).affine_inverse()
	var pin := Vector3(0.0744, 1.5943, -0.0117) if female else Vector3(0.073, 1.5982, -0.0143)
	if face != null:
		# The distal vertex and its signed id_ear_size displacements at LOD0.
		var size := clampf(float(face.controls.get("ear_size", 0.0)), -1.0, 1.0)
		pin = Vector3(0.081, 1.5930, -0.01197) if female else Vector3(0.075, 1.6054, -0.01519)
		pin += Vector3(-0.0003, -0.00786 if female else -0.00675, 0.00072) * size
	elif CharacterProportions.value(native_shape, "ear_size") != 50.0:
		# Keep the pin on the same ear vertex as the native face scales.
		var frame := CharacterProportions.face_frame(native_model, skeleton)
		if not frame.is_empty():
			var shape := CharacterProportions.face_shape(native_shape)
			pin = to_head.affine_inverse() * CharacterProportions.face_point(to_head * pin, frame, shape)
	for i in 2:
		var mesh := socket.get_child(i) as MeshInstance3D
		var side := -1.0 if i == 0 else 1.0
		var turn := Basis(Vector3.UP, side * 0.54) * Basis(Vector3.BACK, side * 0.16)
		mesh.layers = layers
		mesh.mesh = _piece(style)
		mesh.transform = to_head * Transform3D(turn, Vector3(pin.x * side, pin.y, pin.z))

static func _piece(style: int) -> ArrayMesh:
	if _pieces.has(style):
		return _pieces[style]
	if _source.is_empty():
		_source = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var drop := style >= 3
	var radius := 0.0078 if drop else 0.0116
	_cast(builder, _source.ring, Vector3(0, -radius, 0),
		Vector3(radius * 1.92, radius * 2, 0.0033), false)
	_cast(builder, _source.stud, Vector3(0, 0, 0.0012), Vector3(0.0058, 0.0058, 0.0044), false)
	if drop:
		_cast(builder, _source.stud, Vector3(0, -0.0205, 0.0006), Vector3(0.0102, 0.0144, 0.0066), true)
	builder.index()
	builder.generate_normals()
	var material := ShaderMaterial.new()
	material.shader = METAL
	material.set_shader_parameter("alloy", Color("dee3ef") if style == 2 else Color("ffc45e"))
	material.set_shader_parameter("stone", Color("1bc6a2") if style == 4 else Color("e7761f"))
	builder.set_material(material)
	var mesh := builder.commit()
	mesh.resource_name = "Ear ornament %d" % style
	_pieces[style] = mesh
	return mesh

static func _cast(builder: SurfaceTool, shape: Dictionary, offset: Vector3, size: Vector3, gem: bool) -> void:
	for index: int in shape.indices:
		var p: Array = shape.points[index]
		builder.set_color(Color.WHITE if gem else Color.BLACK)
		builder.add_vertex(offset + Vector3(p[0], p[1], p[2]) * size)
