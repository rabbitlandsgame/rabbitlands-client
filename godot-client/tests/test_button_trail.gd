extends SceneTree
## The first five grids. The game reads these from the server. Keep the
## exercises here so a rule change cannot strand a player in a shipped trail.

const Trail := preload("res://src/state/button_trail.gd")
const P := preload("res://src/network/protocol.gd")
const GRIDS := [
	["....a",".*#*.","S...b"],
	["..#..a","*.=*.#","S.#=..","..=..b","#.#*.#"],
	["a..#o.","#.*#.*","..o##.","*.##..","S....b"],
	["a..#*.#",".*..o..",".#.=..b",".o..#..","S..=.*#"],
	["a..#*..",".#.*=..","*o#..o.","..=.#.*",".#..#..","S..#..b"],
]
var failures := 0


func _init() -> void:
	_run.call_deferred()


func _expect(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error(detail)


func _reach(trail: Trail, side: String) -> String:
	# Walk with the hint alone, as a player who needs a hand could.
	for i in trail.cells.length():
		var before := trail.moves
		var hint := trail.hint(side)
		_expect(trail.moves == before, "A hint must leave the player in place.")
		if trail.tracks.has(hint):
			trail.rewind(trail.tracks[hint])
		else:
			for direction: String in trail.links[trail.at]:
				if trail.links[trail.at][direction].x == hint:
					trail.advance(direction)
					break
		if before == trail.moves:
			break
		if not trail.exit_id().is_empty():
			break
	_expect(trail.exit_id() == side and trail.found == trail.total, "Hint reaches " + side)
	_expect(trail._searched < Trail.SEARCH_LIMIT, "All paths fit the hint search budget.")
	return trail.moves


func _decode(page: Dictionary) -> String:
	return P.decode_lantern(JSON.stringify(page).to_utf8_buffer()).type


func _run() -> void:
	_expect(P.CLIENT_CAPABILITIES.has("button_run_v1"), "Trails require their own capability.")
	var packet := {"event":"button_run", "version":1, "view":"open", "focus":"coat", "pages":[]}
	for index in GRIDS.size():
		var grid: Array = GRIDS[index]
		_expect(Trail.valid_grid(grid), "Grid " + str(index))
		var trail := Trail.new(grid)
		var page := {"key":Trail.KEYS[index], "title":"A short trail", "job":"The gate",
			"story":"A little rabbit", "chosen":"b", "grid":grid, "exits":{}}
		for side: String in ["a", "b"]:
			var moves := _reach(trail, side)
			_expect(not trail.advance("u"), "An exit ends the run.")
			page.exits[side] = {"name":"Lamp", "effect":"Light", "path":moves, "ending":"Safe."}
			trail.rewind(0)
			_expect(trail.found == 0 and trail.tracks.size() == 1 and trail.stops.size() == 1,
				"Undo removes finds, both tunnel mouths and the complete trail.")
			_expect(trail.restore(moves) and trail.exit_id() == side, "Every remembered trail replays.")
			trail.rewind(0)
		packet.pages.append(page)
	_expect(_decode(packet) == "button_run", "All ten paths fit one message.")
	var dead_end := Trail.new(GRIDS[0])
	_expect(dead_end.restore("rrr") and not dead_end.legal("r"), "Exits wait for both buttons.")
	_expect(dead_end.tracks.has(dead_end.hint("a")), "An impossible prefix points back to a safe step.")
	_reach(dead_end, "a")
	for bad: Variant in [null, 3, "", [], [[], [], []], ["S.*.a", null, "b..*."],
			["S.*.a", "....@", "b..*."], ["S.*.a", "o....", "b..*."], ["S.*.a", "....", "b..*."]]:
		var copy := packet.duplicate(true)
		copy.pages[0].grid = bad
		_expect(_decode(copy) == "invalid", "Reject a bad map " + str(bad))
	for bad: Variant in ["", "r", "rrrr", "a", "bad\n#reset", 1, null, ["u"]]:
		var copy := packet.duplicate(true)
		copy.pages[0].exits.b.path = bad
		_expect(_decode(copy) == "invalid", "Reject a bad route " + str(bad))
	for bad: Dictionary in [{"version":2}, {"pages":[]}, {"focus":"T00"}, {"view":"link"},
			{"view":"error", "message":false}, {"view":"saved", "focus":""}]:
		var copy := packet.duplicate(true)
		copy.merge(bad, true)
		_expect(_decode(copy) == "invalid", "Reject bad page state.")
	print("Button trails: ", failures, " failures")
	quit(failures)
