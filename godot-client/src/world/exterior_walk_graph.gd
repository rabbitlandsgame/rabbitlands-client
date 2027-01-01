extends AStar2D

## Local vertices are patches of mutually reachable ground. A directed edge
## between maps always ends on the actual arrival patch of a surveyed lane.
## The server paths to each crossing or intermediate tile and checks every step.
const INDEX := "res://data/maps/exterior-walk-continent-v2.bin"
const CROSSING_COST := 12.0
## Keep even the fallback server search within its discovery budget on
## long detours. Split by estimated walking distance around obstacles.
const MAX_STRETCH := 320.0
const BLOCKED_CLICK_RADIUS := 19 # Server click_reach.RINGS
const ISOLATED := 65535

var _regions: Dictionary = {}
var _owners := PackedStringArray([""])
var _components := PackedInt32Array([0])
var _links: Dictionary = {}
var _lanes: Dictionary = {}
var _tiles: Dictionary = {}
var _body_start := 0

func load_survey(survey: String) -> bool:
	if not _regions.is_empty():
		return true
	var file := FileAccess.open(INDEX, FileAccess.READ)
	if file == null:
		return false
	var header: Variant = JSON.parse_string(file.get_line())
	if not header is Dictionary or header.get("version") != 1 \
			or header.get("survey") != FileAccess.get_sha256(survey):
		return false
	_body_start = file.get_position()
	var graph := file.get_buffer(int(header.graphBytes)).decompress(
		int(header.graphSize), FileAccess.COMPRESSION_DEFLATE)
	if graph.size() != int(header.graphSize):
		return false
	# tools/build_exterior_walk.py stores the vertices in map order.
	var vertices := 0
	for info: Dictionary in header.regions.values():
		vertices += int(info.nodes)
	reserve_space(vertices)
	var offset := 0
	for region: String in header.regions:
		var info: Dictionary = header.regions[region]
		info.origin = Vector2i(int(info.x), int(info.y))
		_regions[region] = info
		for i in int(info.nodes):
			add_point(_owners.size(), Vector2(info.origin + _pair(graph, offset)))
			_owners.append(region)
			_components.append(graph.decode_u16(offset + 4))
			offset += 6
	for i in int(header.edges):
		_link(graph.decode_u16(offset), graph.decode_u16(offset + 2))
		offset += 4
	while offset < graph.size():
		var edge := _pair(graph, offset)
		var count := graph.decode_u16(offset + 4)
		offset += 6
		_link(edge.x, edge.y)
		var options: Array[Vector2i] = []
		for i in count:
			options.append(_pair(graph, offset))
			offset += 4
		_lanes[edge] = options
	return true

static func _pair(data: PackedByteArray, offset: int) -> Vector2i:
	return Vector2i(data.decode_u16(offset), data.decode_u16(offset + 2))

func _link(a: int, b: int) -> void:
	connect_points(a, b, false)
	var source := _components[a]
	var target := _components[b]
	if source != target:
		if not _links.has(source):
			_links[source] = {}
		_links[source][target] = true

## Flood only the connected areas, once per blocked click. This lets the ring
## search skip one-way ledges without running a path search for each tile.
func _reachable_from(start: int) -> Dictionary:
	var open: Array[int] = [_components[start]]
	var seen := {_components[start]: true}
	while not open.is_empty():
		for area: int in _links.get(open.pop_back(), {}):
			if not seen.has(area):
				seen[area] = true
				open.append(area)
	return seen

func covers(source: String, destination: String) -> bool:
	return _regions.has(source) and _regions.has(destination)

func _compute_cost(from_id: int, to_id: int) -> float:
	# Discourage crossing and immediately coming back for a tiny shortcut.
	var distance := get_point_position(from_id).distance_to(get_point_position(to_id))
	return distance if _owners[from_id] == _owners[to_id] else distance + CROSSING_COST

func _filter_neighbor(from_id: int, neighbor_id: int) -> bool:
	# Enabled only when the goal is reachable without leaving this map.
	return _owners[from_id] != _owners[neighbor_id]

func _lookup(region: String) -> PackedByteArray:
	if _tiles.has(region):
		# Keep the active map cached when the player changes destinations.
		var cached: PackedByteArray = _tiles[region]
		_tiles.erase(region)
		_tiles[region] = cached
		return cached
	var info: Dictionary = _regions[region]
	var file := FileAccess.open(INDEX, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	file.seek(_body_start + int(info.offset))
	var size := int(info.width) * int(info.height) * 2
	var grid := file.get_buffer(int(info.length)).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	if grid.size() != size:
		return PackedByteArray()
	if _tiles.size() >= 2:
		_tiles.erase(_tiles.keys()[0])
	_tiles[region] = grid
	return grid

func _sector(region: String, tile: Vector2i, approach_from := 0) -> int:
	var info: Dictionary = _regions[region]
	var width := int(info.width)
	var height := int(info.height)
	if tile.x < 0 or tile.y < 0 or tile.x >= width or tile.y >= height:
		return 0
	var grid := _lookup(region)
	if grid.is_empty():
		return 0
	var id := grid.decode_u16((tile.y * width + tile.x) * 2)
	if id == ISOLATED:
		return 0
	if id > 0 or approach_from == 0:
		return id
	# A rock, tree or storage building can cover the destination. Use the
	# server's ring order for the approach, keeping the actual click intact.
	var reachable := _reachable_from(approach_from)
	for radius in range(1, BLOCKED_CLICK_RADIUS + 1):
		for x in range(maxi(0, tile.x - radius), mini(width, tile.x + radius + 1)):
			for y in range(maxi(0, tile.y - radius), mini(height, tile.y + radius + 1)):
				if maxi(absi(x - tile.x), absi(y - tile.y)) != radius:
					continue
				id = grid.decode_u16((y * width + x) * 2)
				if id > 0 and id != ISOLATED and reachable.has(_components[id]):
					return id
	return 0

func same_patch(region: String, first: Vector2i, second: Vector2i) -> bool:
	if first == second:
		return true
	var a := _sector(region, first)
	return a != 0 and a == _sector(region, second)

## Route the whole trip together. Two visits to one map can be on opposite
## sides of a ridge, or even on two patches joined only through a neighbour.
func route(source: String, start: Vector2i, destination: String, goal: Vector2i) -> Array[Dictionary]:
	var legs: Array[Dictionary] = []
	var a := _sector(source, start)
	var b := _sector(destination, goal, a)
	if a == 0 or b == 0 or a == b:
		return legs
	# A short straight line across a mountain can still be a very long walk.
	neighbor_filter_enabled = _components[a] == _components[b]
	var origin: Vector2i = _regions[source].origin + start
	var end: Vector2i = _regions[destination].origin + goal
	var path := get_id_path(a, b)
	var stretch := 0.0
	for i in range(1, path.size()):
		var before := path[i - 1]
		var after := path[i]
		var here := _owners[before]
		var there := _owners[after]
		if here == there:
			stretch += get_point_position(before).distance_to(get_point_position(after))
			if stretch > MAX_STRETCH:
				# The centre is a verified ordinary tile, never a transfer.
				var via: Vector2i = Vector2i(get_point_position(before)) - _regions[here].origin
				legs.append({"tile": via})
				stretch = get_point_position(before).distance_to(get_point_position(after))
			continue
		stretch = 0.0
		var options: Array[Vector2i] = _lanes[Vector2i(before, after)]
		var from := Vector2(origin) if i <= 2 else get_point_position(path[i - 2])
		var to := Vector2(end) if i + 2 >= path.size() else get_point_position(path[i + 1])
		var best := INF
		var crossing := options[0]
		for tile in options:
			var at := Vector2(_regions[here].origin + tile)
			var cost := from.distance_to(at) + at.distance_to(to)
			if cost < best:
				crossing = tile
				best = cost
		var arrival: Vector2i = crossing + _regions[here].origin - _regions[there].origin
		legs.append({"tile": crossing, "next_map": there, "arrival": arrival})
	return legs
