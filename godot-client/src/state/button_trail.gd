extends RefCounted
## Button's path through a small page of the watch journal. The server replays
## the directions on its own map. No clicks, hints or failed paths are sent.

const KEYS := ["coat", "T02", "T05", "T04", "T09"]
const DIR := {"u": Vector2i.UP, "r": Vector2i.RIGHT, "d": Vector2i.DOWN, "l": Vector2i.LEFT}
const SEARCH_LIMIT := 12000

var width: int
var height: int
var cells: String
var total: int
var found := 0
var moves := ""
var at: int
# At index n, the tile entered and where Button came to rest after n moves.
# The two differ on a burrow. Both tiles belong to that step when rewinding.
var entrances: Array[int] = []
var stops: Array[int] = []
var tracks: Dictionary = {}
var links: Array[Dictionary] = []
var _solutions := {"a": [], "b": []}
var _searched := 0


static func valid_grid(grid: Variant) -> bool:
	if not grid is Array or grid.size() not in range(3, 7) or not grid[0] is String:
		return false
	var span: int = grid[0].length()
	if span < 5 or span > 7:
		return false
	for row: Variant in grid:
		if not row is String or row.length() != span:
			return false
		for glyph: String in row:
			if not "S.*#=oab".contains(glyph):
				return false
	var tiles := "".join(grid)
	return tiles.count("S") == 1 and tiles.count("a") == 1 and tiles.count("b") == 1 \
			and tiles.count("o") in [0, 2] and tiles.count("*") in range(2, 5)


func _init(grid: Array) -> void:
	width = grid[0].length()
	height = grid.size()
	cells = "".join(grid)
	total = cells.count("*")
	at = cells.find("S")
	entrances.append(at)
	stops.append(at)
	tracks[at] = 0
	for index in cells.length():
		var neighbours := {}
		for direction: String in DIR:
			var offset: Vector2i = DIR[direction]
			var near := tile(coord(index) + offset)
			if near >= 0 and cells[near] == "=":
				near = tile(coord(near) + offset)
			if near < 0 or cells[near] in ["#", "="]:
				continue
			var end := near
			if cells[near] == "o":
				end = cells.rfind("o") if near == cells.find("o") else cells.find("o")
			neighbours[direction] = Vector2i(near, end)
		links.append(neighbours)


func coord(index: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(index % width, index / width)


func tile(pos: Vector2i) -> int:
	if pos.x < 0 or pos.y < 0 or pos.x >= width or pos.y >= height:
		return -1
	return pos.y * width + pos.x


func exit_id() -> String:
	return cells[at] if cells[at] in ["a", "b"] else ""


func legal(direction: String) -> bool:
	if not links[at].has(direction) or not exit_id().is_empty():
		return false
	var step: Vector2i = links[at][direction]
	return not tracks.has(step.x) and not tracks.has(step.y) \
			and (found == total or cells[step.x] not in ["a", "b"])


func advance(direction: String) -> bool:
	if not legal(direction):
		return false
	var step: Vector2i = links[at][direction]
	moves += direction
	entrances.append(step.x)
	stops.append(step.y)
	tracks[step.x] = moves.length()
	tracks[step.y] = moves.length()
	at = step.y
	if cells[at] == "*":
		found += 1
	return true


func rewind(count: int) -> void:
	while moves.length() > maxi(0, count):
		if cells[at] == "*":
			found -= 1
		tracks.erase(entrances.pop_back())
		tracks.erase(stops.pop_back())
		moves = moves.left(-1)
		at = stops.back()


func restore(path: String) -> bool:
	rewind(0)
	for direction: String in path:
		if not advance(direction):
			rewind(0)
			return false
	return true


func hint(side: String) -> int:
	# Find a solution sharing as much of THIS trail as possible. If the player
	# is in a cul-de-sac, point at the closest useful step to rewind to.
	if not _searched:
		var here := moves
		rewind(0)
		_search()
		restore(here)
	var best := ""
	var keep := -1
	for route: String in _solutions.get(side, []):
		var common := 0
		while common < mini(route.length(), moves.length()) and route[common] == moves[common]:
			common += 1
		if common > keep or (common == keep and route.length() < best.length()):
			keep = common
			best = route
	if keep < 0 or best == moves:
		return -1
	if keep < moves.length():
		return stops[keep]
	return links[at][best[keep]].x


func _search() -> void:
	# The five pages each have fewer than 2,500 positions. Bound work even if
	# a different server sends a completely open board.
	_searched += 1
	if not exit_id().is_empty():
		_solutions[exit_id()].append(moves)
		return
	for direction: String in links[at]:
		if _searched >= SEARCH_LIMIT:
			return
		if advance(direction):
			_search()
			rewind(moves.length() - 1)
