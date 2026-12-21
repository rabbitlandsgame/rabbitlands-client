extends RefCounted
## The same upright, finial and canvas as the working harbour standard.
## Towns fly their own colours. A passenger boat flies the far port's flag.
## All placements are visual children. A ship remains a single server action.

const Waymarks := preload("res://src/world/look/island_waymarks.gd")
const FITTINGS := "res://assets/world/heraldry/harbour.glb"
const STANDARDS := "res://data/world/town-standards.json"
const DEPARTURES := "res://data/world/boat-pennants.json"
const IRON := &"dark_iron"
const GILT := &"crownwater_gilt"
const CANVAS := &"canvas_awning"
const CLOTH_SIZE := Vector2(1.50, 2.856)
const CLOTH_MIN := Vector3(0., 3.332, .03)
const POLE_HEIGHT := 6.8
# Trade, façade yaw, jamb side and the building that supports the sign.
# Use the painted door as the origin. The apothecary's tile is off to one side.
const WATCH_HOUSE_DOOR := 59208
const CONTRACTS_LABEL := "Daily contracts"
const LANDFALL_SHOPS := {
	59201: ["inn", -48.66, 1., "blue_005"],
	59202: ["wares", 16.10, 1., "blue_006"],
	59203: ["flower", 16.10, -1., "dome_arcade_004"],
	59204: ["magic", 16.10, 1., "dome_arcade_006"],
	59205: ["forge", -48.66, -1., "dome_arcade_003"],
	59207: ["capes", -163.90, -1., "dome_arcade_008"],
	WATCH_HOUSE_DOOR: ["contracts", -91.08, 1., "blue_001"],
	59211: ["books", -163.90, 1., "blue_010"],
	59213: ["potion", 16.10, 1., "dome_arcade_005"],
}
# Sill and crown of the timber doors in the two rear-facing townhouse meshes.
const REAR_OPENINGS := {
	59207: Vector2(.41, 2.66),
	59211: Vector2(.46, 3.00),
}
static var _parts := {}
static var _iron: StandardMaterial3D
static var _gold: StandardMaterial3D
static var _silks := {}
static var _fleet: Dictionary
static var _streets: Dictionary


static func _metal(colour: String, metalness: float) -> StandardMaterial3D:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(colour)
	metal.metallic = metalness
	metal.roughness = .42
	return metal


static func _fittings() -> void:
	if not _parts.is_empty():
		return
	# Autoloads parse this script before the first editor import can process
	# the GLB. Load it once in the existing main-thread preparation step.
	var fittings := load(FITTINGS) as PackedScene
	var source := fittings.instantiate()
	for child in source.find_children("*", "MeshInstance3D", true, false):
		var piece := child as MeshInstance3D
		var part := StringName(String(piece.name).get_slice("__", 1))
		_parts[part] = Waymarks.refine_cloth(piece.mesh) if part == CANVAS else piece.mesh
	source.free()
	_iron = _metal("41333a", .38)
	_gold = _metal("ecaf4c", .58)


static func _piece(parent: Node3D, part: StringName, material: Material, at: Vector3,
		size: Vector3, angle := 0.) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = _parts[part]
	piece.name = part
	piece.material_override = material
	piece.position = at
	piece.rotation.x = angle
	piece.scale = size
	piece.visibility_range_end = 115.
	if part == CANVAS:
		piece.extra_cull_margin = .5
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	parent.add_child(piece)
	return piece


## Material overrides allocate their render handles lazily. Do this on the
## main thread before any scenery worker can be loading an adjacent island.
## A just-arrived vessel can then use its destination's cloth immediately.
static func prepare() -> void:
	_fittings()
	_iron.get_rid()
	_gold.get_rid()
	for region: String in Waymarks.CLOTH:
		_fabric(region, "", false).get_rid()
		_fabric(region, "", true).get_rid()
	for trade: String in Waymarks.TRADES:
		_fabric("landfall", trade, false).get_rid()
	_fabric("rabbit_lands", "", true).get_rid()


static func _fabric(region: String, trade: String, pennant: bool) -> ShaderMaterial:
	var key := "%s/%s/%s" % [region, trade, pennant]
	if not _silks.has(key):
		var dye := ShaderMaterial.new()
		Waymarks.embroider(dye, region, trade, pennant)
		dye.set_meta(LookFade.FADED_SHADER_META, Waymarks.BANNER)
		_silks[key] = dye
	return _silks[key]


static func _canvas(rig: Node3D, region: String, anchor: Vector3, size: Vector2,
		trade := "", pennant := false) -> void:
	var scale := Vector3(1., size.y / CLOTH_SIZE.y, size.x / CLOTH_SIZE.x)
	var panel := _piece(rig, CANVAS, _fabric(region, trade, pennant), anchor - CLOTH_MIN * scale, scale)
	if pennant:
		panel.set_meta(&"passage_cloth", true)


static func _spar(rig: Node3D, length: float, weight: float, horizontal := false) -> void:
	var axis := Vector3.BACK if horizontal else Vector3.UP
	var turn := PI * .5 if horizontal else 0.
	_piece(rig, IRON, _iron, Vector3.ZERO, Vector3(weight, length / POLE_HEIGHT, weight), turn)
	var cap := weight * .82
	_piece(rig, GILT, _gold, axis * (length - POLE_HEIGHT * cap), Vector3.ONE * cap, turn)


static func standard(region: String, scale: float, trade := "") -> Node3D:
	_fittings()
	var rig := Node3D.new()
	rig.name = "TownStandard"
	_spar(rig, 6.72, .96)
	if trade.is_empty():
		_canvas(rig, region, Vector3(0., 3.23, .056), Vector2(1.78, 3.07))
	else:
		# The open market has no lintel. Bolt the same shop bracket to
		# the upright beside the vendor, clear of the striped awning.
		var board := signboard(region, trade)
		board.position = Vector3(0., 6.22, -.29)
		board.scale = Vector3.ONE * 1.23
		rig.add_child(board)
	rig.scale = Vector3.ONE * scale
	return rig


## Attach at the authored map coordinates, independent of cell transforms.
static func dress_cell(root: Node3D, region: String, cell: String) -> void:
	if _streets.is_empty():
		_streets = JSON.parse_string(FileAccess.get_file_as_string(STANDARDS))
	var town: Dictionary = _streets.get(region, {})
	if not town.has(cell):
		return
	var local := root.transform.affine_inverse()
	for placement: Array in town[cell]:
		var trade := str(placement[5]) if placement.size() > 5 else ""
		var rig := standard(region, float(placement[4]), trade)
		rig.position = Vector3(placement[0], placement[1], placement[2])
		rig.rotation_degrees.y = float(placement[3])
		rig.transform = local * rig.transform
		root.add_child(rig, true)


static func signboard(region: String, trade: String) -> Node3D:
	_fittings()
	var rig := Node3D.new()
	rig.name = "TradeSign"
	# The bracket enters the stone rather than hovering over the jamb.
	_spar(rig, 2.03, .63, true)
	_piece(rig, IRON, _iron, Vector3(0., -.65, .23), Vector3(.75, .14, .75))
	_piece(rig, GILT, _gold, Vector3(0., -.06, .23), Vector3(1.06, .018, 1.06), PI * .5)
	for z: float in [.54, 1.79]:
		_piece(rig, GILT, _gold, Vector3(0., -.187, z), Vector3(.35, .035, .35))
	_canvas(rig, region, Vector3(0., -2.23, .42), Vector2(1.50, 2.10), trade)
	return rig


## Attach at the actual mast, in each vessel's model coordinates. The open
## deck of the large two-masted ship has its staff on the boarding side.
static func flag(voyage: Dictionary) -> Node3D:
	_fittings()
	var rig := Node3D.new()
	rig.name = "PassageFlag"
	var size := Vector2(2.38, 1.48)
	var length := 3.22
	var weight := .62
	var yaw := 0.
	var cant := 0.
	match str(voyage.vessel):
		"lake", "packet":
			# Keep the near flag across the hull and angle the other away
			# from the pier standards at the paired berths.
			size = Vector2(2.76, 1.72)
			length = 3.04
			yaw = -4. if voyage.side > 0 else 140.
			rig.position = Vector3(-1.01, 1.89, 0.) if voyage.vessel == "lake" else Vector3(-.89, 2.31, -.16)
		"ship":
			# Lean the staff out over the rail. The mainsail overlaps the
			# near side more from the path down to the mooring.
			var side := float(voyage.side)
			rig.position = Vector3(-.62, 1.81, 3.04 * side)
			size = Vector2(3.54, 2.21)
			length = 6.14
			weight = .93
			yaw = 82. if side > 0 else 130.
			cant = 8. if side > 0 else -2.
		"rescue":
			rig.position = Vector3(0., 5.74, 0.)
			yaw = 80.
	rig.basis = Basis(Vector3.RIGHT, deg_to_rad(cant)) * Basis(Vector3.UP, deg_to_rad(yaw))
	_spar(rig, length, weight)
	_canvas(rig, voyage.region, Vector3(0., length - size.y - .13, .04), size, "", true)
	return rig


## The vertex shader bows the fly into the wind, so the imported flat
## rectangle is a poor target at a grazing angle. Two convex halves span
## the gust at the fly, tighten at the pole and leave the V notch open.
static func fit_pennant_pick(body: StaticBody3D, panel: MeshInstance3D) -> bool:
	if not panel.has_meta(&"passage_cloth"):
		return false
	var socket := body.global_transform.affine_inverse() * panel.global_transform
	for half: float in [-1., 1.]:
		var vertices := PackedVector3Array()
		# Coordinates before scaling, as in harbour_banner.gdshader.
		for y: float in [0., half * CLOTH_SIZE.y * .5]:
			for width: float in [0., 1.23 if y == 0. else CLOTH_SIZE.x]:
				var t := width / CLOTH_SIZE.x
				for side: float in [-1., 1.]:
					var wind := .16 * t + side * (.055 + .275 * t)
					var sag := -.075 * t + half * .068 * t
					var p := CLOTH_MIN + Vector3(wind, y + CLOTH_SIZE.y * .5 + sag, width)
					vertices.append(socket.basis * p)
		var shape := ConvexPolygonShape3D.new()
		shape.points = vertices
		var target := CollisionShape3D.new()
		target.shape = shape
		target.position = socket.origin
		body.add_child(target)
	return true


## Object ids recur across the isles. Verify both map and boarding tile.
static func sailing(region: String, oid: int, tile: Vector2i) -> Dictionary:
	if _fleet.is_empty():
		_fleet = JSON.parse_string(FileAccess.get_file_as_string(DEPARTURES))
	var here: Dictionary = _fleet.get(region, {})
	var record: Dictionary = here.get(str(oid), {})
	if record.is_empty() or tile != Vector2i(record.tile[0], record.tile[1]):
		return {}
	return record


static func shop(region: String, oid: int, door: Vector3) -> Dictionary:
	if region == "landfall" and LANDFALL_SHOPS.has(oid):
		var facade: Array = LANDFALL_SHOPS[oid]
		var side := float(facade[2])
		# The four street facades share the same front step. Anchor the
		# spar in the masonry below the balcony. Its canvas clears the sill.
		var socket := Vector3(1.39 * side, 3.81, -.54).rotated(Vector3.UP, deg_to_rad(facade[1]))
		return {"trade": facade[0], "at": door + socket, "facade_yaw": facade[1],
			"yaw": float(facade[1]) - 10. * side,
			"host": StringName("Authored_sw_isle_kit_sw_townhouse_" + str(facade[3]))}
	return {}
