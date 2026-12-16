extends RefCounted
## Each descent section is built in its own frame from a decoded server layout.
## Keep that frame on the section so an arrival, a parked run and a later
## switch back to painted can all draw the same marks. No extra scene nodes,
## lights, walk faces or per-frame work.

const FLOOR := preload("res://src/world/look/descent_floor.gdshader")
const STONE := preload("res://src/world/look/descent_stone.gdshader")
const FADED := preload("res://src/world/look/descent_stone_faded.gdshader")
const PLAN := &"descent_paving"
const GATE := &"descent_threshold"
const DENSITY := 4  # contact samples per layout cell
# descent_layout_v1. The tagged surfaces are the builder's own shell only.
const ROOM := 1
const HALL := 2
const DOOR := 3
const PILLAR := 4
const STYLES := {"descent_flagstone": 0, "descent_rock_stone": 1,
	"descent_tread_stone": 2, "descent_way_on_dark": 3}


static func install(section: Node3D, layout: Dictionary, zero: Vector3, unit: Vector3) -> void:
	var step := unit - zero
	if is_zero_approx(step.x) or is_zero_approx(step.z):
		return
	section.set_meta(PLAN, {"layout": layout, "frame": Vector4(zero.x, zero.z, 1. / step.x, 1. / step.z)})
	if LookProfile.enabled():
		_paint_section(section)


static func paint(root: Node) -> int:
	var changed := 0
	for section: Node in root.find_children("Section_*_floor", "Node3D", true, false):
		if section.has_meta(PLAN):
			changed += _paint_section(section)
	return changed


static func _room(code: int) -> bool:
	return code == ROOM or code == PILLAR


## Flood only the connected masonry, stopping at every threshold. A room
## centre is in half-cells. Store the signed distance to it per tile, plus a
## radius in eighths of a cell. Clip the seal to the room's inscribed disc.
static func _chamber(start: int, w: int, cells: PackedByteArray,
		visited: PackedByteArray, marks: PackedByteArray) -> void:
	var group := PackedInt32Array([start])
	visited[start] = 1
	var lo := Vector2i(start % w, start / w)
	var hi := lo
	var head := 0
	var edges := PackedInt32Array()
	while head < group.size():
		var index := group[head]
		head += 1
		var point := Vector2i(index % w, index / w)
		lo = lo.min(point)
		hi = hi.max(point)
		for next: int in [index - 1, index + 1, index - w, index + w]:
			if next < 0 or next >= cells.size() or absi(next % w - point.x) > 1:
				continue
			if not _room(cells[next]):
				edges.append(next)
			elif not visited[next]:
				group.append(next)
				visited[next] = 1

	var centre := hi + lo + Vector2i.ONE
	var radius := minf(hi.x - lo.x + 1, hi.y - lo.y + 1) * 0.5
	for other: int in edges:
		var d := (Vector2i(other % w, other / w) * 2 + Vector2i.ONE - centre).abs()
		radius = minf(radius, Vector2((d - Vector2i.ONE).max(Vector2i.ZERO)).length() * 0.5)
	# Small antechambers get just the worn stone. Wider halls get larger
	# work but retain an unmarked band around their torches and doors.
	if radius < 1.9:
		return
	var size := clampi(roundi(radius * 5.7), 8, 49)
	for index: int in group:
		marks[4 * index] = clampi(128 + 2 * (index % w) - centre.x, 0, 255)
		marks[4 * index + 1] = clampi(128 + 2 * (index / w) - centre.y, 0, 255)
		marks[4 * index + 2] = size


static func _contact(image: Image, cell: Vector2, radius: float) -> void:
	var p := cell * DENSITY
	var r := radius * DENSITY
	for y: int in range(maxi(0, floori(p.y - r)), mini(image.get_height(), ceili(p.y + r))):
		for x: int in range(maxi(0, floori(p.x - r)), mini(image.get_width(), ceili(p.x + r))):
			var f := (Vector2(x + .5, y + .5) - p).length_squared() / (r * r)
			if f < 1.:
				var value := image.get_pixel(x, y)
				value.b = maxf(value.b, (1. - f) * (1. - f))
				image.set_pixel(x, y, value)


## Two small maps. Linear filtering and mip levels soften the stone edges
## and footprints. The seal centre and doorway direction must stay exact.
static func fields(layout: Dictionary) -> Dictionary:
	var w := int(layout.width)
	var h := int(layout.height)
	var cells: PackedByteArray = layout.cells
	var tiles := float(layout.get("cell_tiles", 2))
	var visited := PackedByteArray()
	visited.resize(w * h)
	var marks := PackedByteArray()
	marks.resize(w * h * 4)
	var stamp := Image.create_empty(w * DENSITY, h * DENSITY, false, Image.FORMAT_RGBA8)
	stamp.fill(Color(0., 0., 0., 1.))
	for index: int in cells.size():
		var code := cells[index]
		if not (_room(code) or code == HALL or code == DOOR):
			continue
		var cell := Vector2i(index % w, index / w)
		stamp.fill_rect(Rect2i(cell * DENSITY, Vector2i.ONE * DENSITY),
			Color(1., 1. if code == HALL or code == DOOR else 0., 0., 1.))
		if _room(code) and not visited[index]:
			_chamber(index, w, cells, visited, marks)
		if code == DOOR:
			var across := (cell.x > 0 and _room(cells[index - 1])) \
				or (cell.x + 1 < w and _room(cells[index + 1]))
			marks[4 * index + 3] = 1 if across else 2
		elif code == PILLAR:
			marks[4 * index + 3] = 3

	for index: int in cells.size():
		if cells[index] == PILLAR:
			_contact(stamp, Vector2(index % w, index / w) + Vector2(.5, .5), 1.)
	for prop: Dictionary in layout.get("props", []):
		var centre := Vector2(float(prop.get("x", 0)), float(prop.get("y", 0))) / tiles
		_contact(stamp, centre, clampf((.72 + float(prop.get("block", .4))) / tiles, .52, 1.4))
	stamp.generate_mipmaps()
	var info := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, marks)
	return {"masonry": ImageTexture.create_from_image(stamp), "plan": ImageTexture.create_from_image(info)}


static func _paint_section(section: Node) -> int:
	var source: Dictionary = section.get_meta(PLAN)
	var layout: Dictionary = source.layout
	var up := Vector4.ZERO
	var down := Vector4.ZERO
	var shell: Array[MeshInstance3D] = []
	for child: Node in section.get_children():
		var part := child as MeshInstance3D
		if part == null or part.mesh == null or part.mesh.get_surface_count() < 1:
			continue
		var initial := part.get_active_material(0) as BaseMaterial3D
		if initial == null or not STYLES.has(initial.resource_name):
			continue
		if part.has_meta(GATE):
			var threshold: Dictionary = part.get_meta(GATE)
			if threshold.up:
				up = threshold.plane
			else:
				down = threshold.plane
		shell.append(part)
	if shell.is_empty():
		return 0
	var maps := fields(layout)
	var sunken: bool = layout.get("theme") == "sunken"
	var buried: bool = layout.get("theme") == "undercity"
	var enamel := Color("307a79") if sunken else (Color("485586") if buried else Color("506665"))
	var metal := Color("e6bc73") if not buried else Color("b7d8db")
	var wall: ShaderMaterial
	var count := 0
	for part: MeshInstance3D in shell:
		for surface: int in part.mesh.get_surface_count():
			var old := part.get_active_material(surface) as BaseMaterial3D
			if old == null or not STYLES.has(old.resource_name):
				continue
			var kind: int = STYLES[old.resource_name]
			var shared_wall := kind == 1 and not part.has_meta(GATE)
			if shared_wall and wall != null:
				part.set_surface_override_material(surface, wall)
				count += 1
				continue
			var painted := ShaderMaterial.new()
			painted.shader = FLOOR if kind == 0 else STONE
			painted.set_meta(LookProfile.SOURCE_META, old)
			painted.set_shader_parameter(&"frame", source.frame)
			painted.set_shader_parameter(&"enamel", enamel)
			painted.set_shader_parameter(&"bronze", metal)
			if old.albedo_texture != null:
				painted.set_shader_parameter(&"stone", old.albedo_texture)
			if kind == 0:
				painted.set_shader_parameter(&"masonry", maps.masonry)
				painted.set_shader_parameter(&"plan", maps.plan)
				painted.set_shader_parameter(&"tiles", float(layout.get("cell_tiles", 2)))
				painted.set_shader_parameter(&"up", up)
				painted.set_shader_parameter(&"down", down)
				painted.set_shader_parameter(&"boss", layout.get("style") == "boss")
				painted.set_shader_parameter(&"paving", old.albedo_color)
			else:
				painted.set_meta(LookFade.FADED_SHADER_META, FADED)
				painted.set_shader_parameter(&"kind", kind)
				painted.set_shader_parameter(&"tint", old.albedo_color)
				if part.has_meta(GATE):
					var gate: Dictionary = part.get_meta(GATE)
					painted.set_shader_parameter(&"entrance", gate.plane)
					painted.set_shader_parameter(&"rises", gate.up)
					painted.set_shader_parameter(&"height", gate.height)
					painted.set_shader_parameter(&"face_depth", gate.depth)
					painted.set_shader_parameter(&"half_span", gate.half_span)
				if shared_wall:
					wall = painted
			part.set_surface_override_material(surface, painted)
			count += 1
	return count
