extends Node
## Keeps worlds in memory across a building's door, and builds the building
## before the player reaches it.
##
## Parking. Entering an interior from the map it belongs to (its parent:
## registry `interiorOf`/`parentRegion`, or the manifest's
## `asset.parentRegion`) keeps that map's world: `leave` takes the tree from
## the WorldLoader with `release_world`, detached and not freed, and `take`
## hands it back for `WorldLoader.adopt_world` on the way out. Detached, a
## parked tree draws nothing, collides with nothing, processes nothing and is
## outside every walk of the live scene (SecretSections, the cutaway, groups);
## a continent territory's chunk stream pauses itself on leaving the tree
## (ContinentChunkStream._exit_tree) and resumes on re-entering it, with all
## its cells still resident. Leaving the interior for its parent parks the
## interior the same way, so going back and forth costs a re-attach both ways.
## Actors, ground bags and map objects are not parked: they belong to the
## server's session, which sends them again after every CHANGE_MAP
## (KILL_ALL_ACTORS, actors, NPCs, map objects; eloria/world.py _change_map).
##
## Preloading. On a map with doors into an interior flagged
## `preloadOnApproach` in the registry, walking within
## WorldParkPolicy.PRELOAD_RADIUS_TILES of one starts that interior's world on
## a worker (WorldLoader.prepare_detached: manifest, package, collision,
## materials and the scenery's models, all off the tree), then publishes it on
## the main thread in slices of at most `preload_slice_usec`: the worker's
## tree is released, the prepared models are installed one at a time and the
## placed scenery is instanced under the still-detached root
## (interior_scenery_stepper.gd). The map change then adopts it (`take`).
## A preload starts only once the player's own arrival on the map has loaded
## (`observe`'s `settled`), so it never competes with the arrival's chunks.
## A built interior the player has not entered - preloaded, or parked after a
## visit - stays while the player stays in its area; only memory-budget
## pressure lets it go then, and it is built again at a door
## (world_park_policy.gd).
##
## Shader keys. A preload must not compile shaders on the main thread mid-walk
## (a new material key costs one 70 ms frame cold): binding the parent builds
## and holds every key the interior's shell binds, and one material of each
## custom shader its scenery's dressing adds (the Town's palette tint),
## behind the arrival curtain (interior_material_warmup.gd). A parent bound
## with no curtain up (a walk over its border: a seamless handoff) spreads the
## same work instead: its file and JSON on a worker, then - once the player's
## arrival has loaded - one material a frame, so no gameplay frame carries the
## whole warm-up or more than one new key or shader; the interior's preload
## waits until it has run.
## Measured rendered for the Town (2026-10-27, a bare scene): whole, one
## frame of 155-187 ms with Godot's shader cache warm (304-379 ms cold);
## spread, its worst frames 21-55 ms warm (one cached key each), 77-274 ms on
## a first run with an empty cache.
##
## Memory. An interior is estimated from its textures, shell and scenery:
## each image's pixels from its header, or its VRAM sidecar's size when the
## client uploads that instead (texture_footprint.gd). Read on a small worker
## when the parent binds; a preload waits for it, and the estimate travels
## with the built world. The budget the kept worlds share, and whether anything
## is built ahead of the player at all, are the machine's memory class's
## (`configure`, memory_budgets.gd; 2026-11): 384 MiB and no preloading - near a
## door or before anticipated travel - on a small machine, 1,792 MiB with
## preloading otherwise. A world is parked only when its estimate fits what the
## other kept worlds leave of the budget (`leave`).
##
## Scenery of worlds left behind (FIX-MEM, 2026-11). Most of what a world
## costs is not its tree but the models its scenery places, which GlbSceneCache
## keeps for the session (the Landfall underground: about 1.4 GiB of textures
## in 177 models), so refusing to park a world used to free only its nodes.
## The park names the world being built or shown to GlbSceneCache
## (`set_world_scope`: the destination from `leave`, the bound map, a preload
## while it publishes), and keeps the worlds the player has left: a world freed
## here (refused, evicted, a dropped preload) or let go by a map change that is
## not a seamless crossing - and, at the next such change, the worlds a
## seamless crossing walked out of. A world is resident again once it is the
## destination, bound, parked or preloading. A few times a second while there
## is work (`_step_scenery_release`), GlbSceneCache drops the rows only left
## worlds used, once nothing holds them (a parked world's or a retiring tree's
## instances do). On a small machine all of them go (`scenery_release` "all":
## models kept from a left world pin the driver memory blocks its freed ones
## shared, so the process kept its private bytes; measured, FIX-MEM). Medium
## and large keep every model until logout, as before ("off"): the memory-class
## approval covers small machines only (memory-classes plan, budget table).
## ELORIA_WORLD_SCENERY_RELEASE=budget applies the budget rule on any class
## (left worlds' models go least recently used first only while what they keep
## is over what the class's park budget leaves beside the parked and preloaded
## worlds), =all the small rule, =0 keeps every model until logout. The
## browser build is off: it retires sources by its own file pins
## (browser_source_retirement.gd). Each burst of releases prints one
## `scenery_released` line.
##
## Policy, limits and eviction rules: world_park_policy.gd. Every park,
## re-attach, preload start/ready/hit/miss/drop and eviction prints one
## `world_park {...}` line with its timings and is kept in `events`.
## ELORIA_WORLD_PARK=0 turns all of this off (every map change loads cold).
const InteriorLight := preload("res://src/world/look/look_interior.gd")
const InteriorNames := preload("res://src/world/interior_names.gd")
const Policy := preload("res://src/world/world_park_policy.gd")
const SceneryStepper := preload("res://src/world/interior_scenery_stepper.gd")
const UndergroundScenery := preload("res://src/world/underground_scenery.gd")
const ResourceAdmission := preload("res://src/runtime/resource_admission.gd")
const RetirementBudget := preload("res://src/world/resource_retirement_budget.gd")
const MaterialWarmup := preload("res://src/world/interior_material_warmup.gd")
const TextureFootprint := preload("res://src/world/texture_footprint.gd")
const VramTextures := preload("res://src/world/vram_textures.gd")
const MemoryBudgets := preload("res://src/runtime/memory_budgets.gd")

## Main-thread microseconds a preload may spend publishing in one frame.
const PUBLISH_SLICE_USEC := 4000
## Freeing an evicted tree: nodes and microseconds per frame (shared with the
## streams' retirements through RetirementBudget).
const RETIRE_NODES_PER_FRAME := 64
const RETIRE_BUDGET_USEC := 2000
const SWITCH_ENVIRONMENT := "ELORIA_WORLD_PARK"
const WARMUP_ENVIRONMENT := "ELORIA_INTERIOR_WARMUP"
const EVENT_LIMIT := 100
## Scenery of left worlds (see "Scenery of worlds left behind"): the switch,
## its modes, and how often a pass runs while there is work and while there
## is none (but left worlds still keep rows).
const SCENERY_RELEASE_ENVIRONMENT := "ELORIA_WORLD_SCENERY_RELEASE"
const SCENERY_RELEASE_BUDGET := "budget"
const SCENERY_RELEASE_ALL := "all"
const SCENERY_RELEASE_OFF := "off"
const SCENERY_RELEASE_PASS_MSEC := 500
const SCENERY_RELEASE_IDLE_PASS_MSEC := 5000

## The map registry (data/maps/registry.json `maps`).
var registry: Dictionary = {}
var enabled := true
## Interiors whose parking is held (WorldParkPolicy.HELD_INTERIORS).
var held_interiors: Dictionary = Policy.HELD_INTERIORS.duplicate()
## The bytes parked and preloaded worlds may hold together: the memory class's
## (`configure`; Main lowers it further in the browser).
var budget_bytes := Policy.BUDGET_BYTES
## Whether interiors are built ahead of the player, near a door or before
## anticipated (scripted) travel: off on small machines (`configure`).
var preload_enabled := true
## This session's memory class (memory_budgets.gd) once `configure` has run.
var memory_class := ""
var preload_slice_usec := PUBLISH_SLICE_USEC
## Build a flagged interior's shader keys when its parent binds
## (ELORIA_INTERIOR_WARMUP=0 turns it off, for measuring).
var warm_materials := true
## The worker's entry point: (path, cache_enabled, visual_paths) -> WorldLoader.
## Tests substitute a builder that needs no package on disk.
var prepare_function: Callable = WorldLoader.prepare_detached
## Browser geometry cannot be constructed on a worker. Keep parking and byte
## prefetch, but build a first whole interior on Main behind its arrival curtain.
var _browser_background := OS.has_feature("web")
var _browser_prefetched := false
## A test's clock in milliseconds; negative uses the engine's.
var now_override := -1
var events: Array[Dictionary] = []
var counters := {"park": 0, "unpark": 0, "evict": 0, "preload_start": 0,
	"preload_ready": 0, "preload_hit": 0, "preload_miss": 0, "preload_drop": 0, "refresh": 0}

## map id -> {"resident": Dictionary, "at_msec": int, "bytes": int}
var _parked: Dictionary = {}
## The interior building in the background: {} or {"map", "path", "state"
## ("running" | "publishing" | "ready"), "thread", "resident", "stepper",
## "started_usec", "worker_usec", "publish_usec", "max_slice_usec",
## "far_since_msec", "ready_msec", "bytes", "door"}.
var _preload: Dictionary = {}
## Workers whose result nobody wants any more: reaped once they finish, never
## joined while running (a worker may wait on the main thread).
var _orphans: Array[Dictionary] = []
## Evicted trees, freed a slice at a time: {"map", "reason", "stack", "freed"}.
var _retiring: Array[Dictionary] = []
var _draining := false
var _parents: Dictionary = {}
var _parent_pattern: RegEx
## The map whose doors are indexed, its door object ids -> interior map id,
## and each door's fallback tile (the interior manifest's return tile).
var _bound_map := ""
var _doors: Dictionary = {}
var _door_tiles: Dictionary = {}
## interior map id -> {object id: return tile} read from its manifest, and
## its scenery's model paths; read once a session.
var _portal_index: Dictionary = {}
var _interior_names: Dictionary = {}
## interior map id -> the materials holding its shell's shader keys for the
## session (_warm_interior).
var _warmed: Dictionary = {}
## interior map id -> its shell GLB's path (from its manifest, read once).
var _shell_glbs: Dictionary = {}
## interior map id -> a warm-up spread over frames (`_step_warmups`): {"glb",
## "thread" (its plan, until collected), "plan", "next", "after_of",
## "coloured", "materials", "keys", "began_usec", "main_usec",
## "max_step_usec", "frames"}.
var _warming: Dictionary = {}
## Plan workers of cancelled warm-ups, reaped once they finish.
var _warm_orphans: Array[Thread] = []
var _scenery_configs: Dictionary = {}
var _scenery_paths: Dictionary = {}
## interior map id -> its estimated bytes once built (textures by their
## headers or sidecars, the shell GLB, a floor); read once a session.
var _interior_bytes: Dictionary = {}
## interior map id -> {"thread", "began_usec"}: estimates still being read.
var _estimating: Dictionary = {}
## Interiors a kept build of expired while the player stood by: not preloaded
## again until the player has walked away from their doors.
var _stale: Dictionary = {}
var _retry_at: Dictionary = {}
var _waiting_since := -1
## The destination `take` last handed a world for (a preload hit's map).
var _last_taken := ""
## The bound map once `observe` has been told the player's arrival on it has
## loaded: a spread warm-up waits for it, so its frames never stack on the
## arrival's own chunk loads.
var _settled_map := ""
## The bound map's one `preload_disabled` record has been made (preloading
## off for the memory class; reset by every bind).
var _preload_disabled_noted := false
## How the scenery of left worlds is released (`configure`: the class's rule
## or the ELORIA_WORLD_SCENERY_RELEASE switch, `scenery_release_mode`):
## SCENERY_RELEASE_BUDGET, _ALL or _OFF (a park never configured keeps every
## model, as before).
var scenery_release := SCENERY_RELEASE_OFF
## How long a left world's model must be unused before it goes (tests set 0).
var scenery_release_grace_msec := GlbSceneCache.WORLD_RELEASE_GRACE_MSEC
## The worlds the player has left (map id -> true; see "Scenery of worlds left
## behind"); the worlds a seamless crossing walked out of, left at the next
## change of map that is not one; the destination of the map change under way
## (from `leave` until its bind).
var _left: Dictionary = {}
var _crossed: Dictionary = {}
var _arriving := ""
## When the next scenery pass may run (engine ticks, msec), and the burst of
## releases under way: {"began_msec", "released", "released_bytes",
## "released_unmeasured", "passes", "left" (the worlds released for)}.
var _release_due_msec := 0
var _release_burst: Dictionary = {}

## Reads the registry and this machine's memory class (on the main thread, as
## Main does at startup: the class's first question probes the adapter), which
## sets `budget_bytes`, `preload_enabled` and `memory_class` and is recorded
## once as a `budget` event.
func configure(maps: Dictionary) -> void:
	registry = maps
	enabled = OS.get_environment(SWITCH_ENVIRONMENT) != "0"
	warm_materials = OS.get_environment(WARMUP_ENVIRONMENT) != "0"
	var machine := MemoryBudgets.current()
	memory_class = str(machine.get("class", MemoryBudgets.MEDIUM))
	budget_bytes = Policy.budget_for(memory_class)
	preload_enabled = Policy.preload_allowed(memory_class)
	scenery_release = scenery_release_mode(memory_class)
	_record("budget", "", {"memory_class": memory_class, "class_source": str(machine.get("source", "")),
		"budget_mib": _mib(budget_bytes), "preload": preload_enabled, "scenery_release": scenery_release})
	_parents.clear()
	_portal_index.clear()
	_interior_names.clear()
	_scenery_configs.clear()
	_scenery_paths.clear()
	_interior_bytes.clear()
	_stale.clear()

func _now() -> int:
	return now_override if now_override >= 0 else Time.get_ticks_msec()

## The scenery release for a machine of `memory_class` (see "Scenery of worlds
## left behind"): by default SCENERY_RELEASE_ALL on a small machine (a left
## world keeps no model: models kept from a left world sit among its freed
## ones in the driver's memory blocks, and on the iGPU proxy keeping 370 MiB
## of the underground's left the process's private bytes where they were,
## FIX-MEM report), SCENERY_RELEASE_OFF otherwise: medium and large keep every
## model until logout, as before 2026-11 (the memory-class approval covers small
## machines only). ELORIA_WORLD_SCENERY_RELEASE=all or =budget forces a rule on
## every class, =0/off keeps every model until logout on every class. Always
## off in the browser (its sources are retired by file pins).
static func scenery_release_mode(memory_class_name := "") -> String:
	if OS.has_feature("web"):
		return SCENERY_RELEASE_OFF
	var value := OS.get_environment(SCENERY_RELEASE_ENVIRONMENT).strip_edges().to_lower()
	if value in ["0", "off", "false", "no"]:
		return SCENERY_RELEASE_OFF
	if value in [SCENERY_RELEASE_ALL, SCENERY_RELEASE_BUDGET]:
		return value
	return SCENERY_RELEASE_ALL if memory_class_name == MemoryBudgets.SMALL else SCENERY_RELEASE_OFF

# --------------------------------------------------------------------------
# Relations
# --------------------------------------------------------------------------

## The map `map_id` is an interior of, or "". Registry relationships are
## authoritative regardless of publication status (regional rooms, caves and
## secret areas use several statuses). Otherwise an interior row can name its
## parent in the manifest's `asset.parentRegion` (read once, by text).
func parent_of(map_id: String) -> String:
	map_id = MapRegistry.normalize_server_map_id(map_id)
	if map_id.is_empty():
		return ""
	if _parents.has(map_id):
		return str(_parents[map_id])
	var parent := ""
	var entry := MapRegistry.resolve(registry, map_id)
	var status := str(entry.get("status", ""))
	for key: String in ["parentRegion", "interiorOf", "insidesOf"]:
		if not str(entry.get(key, "")).is_empty():
			parent = MapRegistry.normalize_server_map_id(str(entry[key]))
			break
	if parent.is_empty() and status.contains("interior"):
		parent = _manifest_parent(ProjectSettings.globalize_path(str(entry.get("manifest", ""))))
	_parents[map_id] = parent
	return parent

func _manifest_parent(path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	if _parent_pattern == null:
		_parent_pattern = RegEx.new()
		_parent_pattern.compile("\"parentRegion\"\\s*:\\s*\"([^\"]*)\"")
	var found := _parent_pattern.search(FileAccess.get_file_as_string(path))
	return MapRegistry.normalize_server_map_id(found.get_string(1)) if found != null else ""

func _relations(from: String, to: String) -> Dictionary:
	return {from: parent_of(from), to: parent_of(to)}

func _flagged(map_id: String) -> bool:
	return bool(MapRegistry.resolve(registry, map_id).get("preloadOnApproach", false))

func has_parked(map_id: String) -> bool:
	return _parked.has(MapRegistry.normalize_server_map_id(map_id))

func parked_maps() -> Array:
	return _parked.keys()

func preload_state(map_id := "") -> String:
	if _preload.is_empty() or (not map_id.is_empty() and str(_preload.map) != map_id):
		return ""
	return str(_preload.state)

# --------------------------------------------------------------------------
# Doors
# --------------------------------------------------------------------------

## Indexes the doors on `map_id` that lead into a flagged interior of it.
## Called once a map is bound (Main._on_world_loaded): reads each such
## interior's manifest portals and scenery list the first time only, and warms
## its shell's shader keys - at once behind the arrival curtain (`curtained`),
## else spread over the frames that follow (a walk over the map's border).
func bind_map(map_id: String, curtained := true) -> int:
	_bound_map = MapRegistry.normalize_server_map_id(map_id)
	# The world shown from now on (see "Scenery of worlds left behind").
	_arriving = ""
	_note_resident(_bound_map)
	GlbSceneCache.set_world_scope(_bound_map)
	if _settled_map != _bound_map:
		_settled_map = ""
	_doors.clear()
	_door_tiles.clear()
	_preload_disabled_noted = false
	if not enabled or _bound_map.is_empty():
		return 0
	for key: Variant in registry:
		var entry: Variant = registry[key]
		if entry is not Dictionary or not bool((entry as Dictionary).get("preloadOnApproach", false)):
			continue
		var interior := MapRegistry.normalize_server_map_id(str(key))
		if parent_of(interior) != _bound_map:
			continue
		if not _portal_index.has(interior):
			var manifest := _read_manifest(entry as Dictionary)
			_portal_index[interior] = _portals_of(interior, manifest)
			if not manifest.is_empty():
				_interior_names[interior] = InteriorNames.new(manifest)
			_read_scenery(interior)
			if not manifest.is_empty() and manifest.get("asset") is Dictionary \
					and not str((manifest.asset as Dictionary).get("glb", "")).is_empty():
				_shell_glbs[interior] = str(manifest._path).get_base_dir().path_join(
					str((manifest.asset as Dictionary).glb))
			_estimate_interior(interior, manifest)
		_warm_interior(interior, curtained)
		var portals: Dictionary = _portal_index[interior]
		for object_id: int in (portals.get(_bound_map, {}) as Dictionary):
			_doors[object_id] = interior
			_door_tiles[object_id] = (portals[_bound_map] as Dictionary)[object_id]
	# An interior entered without its parent bound first (signing in inside
	# it) is estimated on its own load frame, for parking it on the way out.
	if _flagged(_bound_map) and not _interior_bytes.has(_bound_map):
		if not _scenery_paths.has(_bound_map):
			_read_scenery(_bound_map)
		_estimate_interior(_bound_map, _read_manifest(MapRegistry.resolve(registry, _bound_map)))
	return _doors.size()

## Reuse the door scan when available. A direct login or an unprepared
## interior can also need its section names before the world is loaded.
func interior_names(entry: Dictionary) -> InteriorNames:
	var key := MapRegistry.normalize_server_map_id(str(entry.get("registryKey", "")))
	if not _interior_names.has(key):
		if not (entry.has("sections") or entry.has("interiorOf") or entry.get("preloadOnApproach", false)):
			return null
		_interior_names[key] = InteriorNames.new(_read_manifest(entry))
	var index: InteriorNames = _interior_names[key]
	return null if index.names.is_empty() else index

## An interior's manifest, parsed, with its own path under "_path"; {} when
## it is missing or unreadable.
static func _read_manifest(entry: Dictionary) -> Dictionary:
	var path := ProjectSettings.globalize_path(str(entry.get("manifest", "")))
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is not Dictionary:
		return {}
	(parsed as Dictionary)["_path"] = path
	return parsed

## {exterior map id: {object id: Vector2i return tile}} from an interior's
## manifest `portals` (its exits name the exterior map they lead to; one object
## id serves a door's two ends).
static func _portals_of(interior: String, manifest: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for value: Variant in manifest.get("portals", []) as Array:
		if value is not Dictionary:
			continue
		var portal := value as Dictionary
		var destination := MapRegistry.normalize_server_map_id(str(portal.get("destinationMap", "")))
		var identity: Variant = portal.get("objectId")
		if destination.is_empty() or destination == interior or (identity is not int and identity is not float):
			continue
		var tile: Variant = portal.get("destinationTile", [])
		if not result.has(destination):
			result[destination] = {}
		(result[destination] as Dictionary)[int(identity)] = Vector2i(int(tile[0]), int(tile[1])) \
			if tile is Array and (tile as Array).size() >= 2 else Vector2i(-100000, -100000)
	return result

## Builds the shader of every material key the interior's shell binds and
## holds its materials for the session, so the preload's worker shares those
## shaders instead of compiling them mid-walk (interior_material_warmup.gd has
## the measurements). Behind the arrival curtain (`curtained`) on the parent's
## map-load frame, all at once; without one, spread (`_step_warmups`). Once a
## session; a spread warm-up cut short by travel starts again at the next bind.
func _warm_interior(interior: String, curtained := true) -> void:
	if OS.has_feature("web") and (not curtained or not WebPrototype.map_ready(interior)): return
	if not warm_materials or _warmed.has(interior) or _warming.has(interior):
		return
	var glb := str(_shell_glbs.get(interior, ""))
	if glb.is_empty():
		return
	# The scenery's config (read at bind) names the shaders its dressing adds:
	# the tint of a placement with a palette (the Town's lichen and stone).
	var config: Dictionary = _scenery_configs.get(interior, {})
	if curtained:
		var result := MaterialWarmup.warm(glb, config)
		_warmed[interior] = result.materials
		_record("warm", interior, {"keys": int(result.keys), "shaders": int(result.shaders),
			"materials": (result.materials as Array).size(),
			"warm_ms": float(result.usec) / 1000.0, "error": str(result.error), "spread": false})
		return
	var job := {"glb": glb, "thread": null, "plan": {}, "next": 0, "after_of": null, "coloured": false,
		"materials": [], "keys": {}, "shaders": 0, "began_usec": Time.get_ticks_usec(), "main_usec": 0,
		"max_step_usec": 0, "frames": 0}
	var thread := Thread.new()
	if thread.start(_plan_warmup.bind(glb, config)) == OK:
		job["thread"] = thread
	else:
		job["plan"] = _plan_warmup(glb, config)
	_warming[interior] = job
	_record("warm_spread", interior, {"reason": "no_curtain"})

## The spread warm-up's plan (a worker): the shell GLB read, parsed and cut
## into one materials-only GLB per material, then a step per shader the
## scenery `config` (only read) adds. Reads files only.
static func _plan_warmup(glb: String, config: Dictionary = {}) -> Dictionary:
	return MaterialWarmup.plan(glb, config)

## One frame of the spread warm-ups: collects a finished plan, then builds one
## material (so a draw compiles at most one new shader key) of the first job
## whose plan is in, once the player's arrival on the bound map has loaded
## (`observe`'s `settled`). A finished job holds its materials as `warm` does.
func _step_warmups() -> void:
	if _warming.is_empty() or _settled_map.is_empty() or _settled_map != _bound_map:
		return
	for interior: String in _warming.keys():
		var job: Dictionary = _warming[interior]
		var thread: Thread = job.thread
		if thread != null:
			if thread.is_alive():
				continue
			job["plan"] = thread.wait_to_finish()
			job["thread"] = null
		var plan: Dictionary = job.plan
		var steps: Array = plan.get("steps", [])
		var began := Time.get_ticks_usec()
		var built: Material = null
		# The previous material's after-pass copy is its own frame's key.
		if job.after_of != null:
			built = MaterialWarmup.after_pass(job.after_of as BaseMaterial3D, bool(job.coloured))
			job["after_of"] = null
			if built != null:
				built.get_rid()
		while built == null and int(job.next) < steps.size():
			var step: Dictionary = steps[int(job.next)]
			job["next"] = int(job.next) + 1
			built = MaterialWarmup.build_step(step)
			if built is BaseMaterial3D:
				job["after_of"] = built
				job["coloured"] = bool(step.get("coloured", false))
		if built is BaseMaterial3D:
			(job.keys as Dictionary)[MaterialWarmup.signature(built as BaseMaterial3D)] = true
		elif built != null:
			# A scenery shader's material (a {"shader"} step): its own frame too.
			job["shaders"] = int(job.shaders) + 1
		if built != null:
			(job.materials as Array).append(built)
		var spent := Time.get_ticks_usec() - began
		job["main_usec"] = int(job.main_usec) + spent
		job["max_step_usec"] = maxi(int(job.max_step_usec), spent)
		job["frames"] = int(job.frames) + 1
		if job.after_of == null and int(job.next) >= steps.size():
			_warming.erase(interior)
			_warmed[interior] = job.materials
			_record("warm", interior, {"keys": (job.keys as Dictionary).size(), "shaders": int(job.shaders),
				"materials": (job.materials as Array).size(), "warm_ms": float(job.main_usec) / 1000.0,
				"error": str(plan.get("error", "")), "spread": true, "frames": int(job.frames),
				"max_step_ms": float(job.max_step_usec) / 1000.0,
				"plan_ms": float(plan.get("usec", 0)) / 1000.0,
				"seconds": float(Time.get_ticks_usec() - int(job.began_usec)) / 1000000.0})
		return

## Warm-ups still being spread (tests, diagnostics): their interiors.
func warming() -> Array:
	return _warming.keys()

## Drops the spread warm-ups still running (travel, logout): a plan worker
## only reads files, and is reaped once it finishes.
func _cancel_warmups(reason: String) -> void:
	for interior: String in _warming.keys():
		var job: Dictionary = _warming[interior]
		var thread: Thread = job.thread
		if thread != null:
			if thread.is_alive():
				_warm_orphans.append(thread)
			else:
				thread.wait_to_finish()
		_record("warm_cancelled", interior, {"reason": reason, "built": (job.materials as Array).size()})
	_warming.clear()

func _reap_warm_orphans(wait := false) -> void:
	var remaining: Array[Thread] = []
	for thread: Thread in _warm_orphans:
		if thread.is_alive() and not wait:
			remaining.append(thread)
		else:
			thread.wait_to_finish()
	_warm_orphans = remaining

## Starts reading an interior's estimated bytes once built (once a session,
## from bind_map): the shell GLB's images and every scenery model's, each
## image counted once, plus the shell's geometry and a floor
## (WorldParkPolicy.interior_estimate). The files are read and the embedded
## images hashed (to find their sidecars) on a worker: ~20 MB for the Town.
func _estimate_interior(interior: String, manifest: Dictionary) -> void:
	if OS.has_feature("web") and not WebPrototype.map_ready(interior): return
	if _interior_bytes.has(interior) or _estimating.has(interior) or manifest.is_empty() \
			or manifest.get("asset") is not Dictionary:
		return
	var glb := str(manifest._path).get_base_dir().path_join(str((manifest.asset as Dictionary).get("glb", "world.glb")))
	var sources := PackedStringArray()
	for source: String in _scenery_paths.get(interior, PackedStringArray()) as PackedStringArray:
		sources.append(ProjectSettings.globalize_path(source))
	# Asked on the main thread first: a worker asking first is told none.
	VramTextures.usable_formats()
	var began := Time.get_ticks_usec()
	var thread := Thread.new()
	if thread.start(_measure.bind(glb, sources)) != OK:
		_store_estimate(interior, _measure(glb, sources), began)
		return
	_estimating[interior] = {"thread": thread, "began_usec": began}

## What `_estimate_interior` reads (any thread): texture, image and GLB bytes.
static func _measure(glb: String, sources: PackedStringArray) -> Dictionary:
	var seen: Dictionary = {}
	var shell := TextureFootprint.glb_texture_bytes(glb, seen)
	var scenery := 0
	for source: String in sources:
		scenery += TextureFootprint.glb_texture_bytes(source, seen)
	var file := FileAccess.open(glb, FileAccess.READ)
	return {"shell": shell, "scenery": scenery, "images": seen.size(),
		"glb_bytes": file.get_length() if file != null else 0}

func _store_estimate(interior: String, measured: Dictionary, began_usec: int) -> void:
	var textures := int(measured.get("shell", 0)) + int(measured.get("scenery", 0))
	_interior_bytes[interior] = Policy.interior_estimate(textures, int(measured.get("glb_bytes", 0))) \
		if textures > 0 else Policy.whole_map_estimate(int(measured.get("glb_bytes", 0)))
	var light_bytes := InteriorLight.resident_bytes(interior)
	_interior_bytes[interior] += light_bytes
	_record("estimate", interior, {"floor_light_mib": _mib(light_bytes), "shell_texture_mib": _mib(int(measured.get("shell", 0))),
		"scenery_texture_mib": _mib(int(measured.get("scenery", 0))),
		"estimated_mib": _mib(int(_interior_bytes[interior])), "images": int(measured.get("images", 0)),
		"read_ms": float(Time.get_ticks_usec() - began_usec) / 1000.0})

## Collects the estimates whose worker is done; with `wait`, waits for the
## rest (they read files only and never wait on the main thread).
func finish_estimates(wait := false) -> void:
	for interior: String in _estimating.keys():
		var job: Dictionary = _estimating[interior]
		var thread: Thread = job.thread
		if thread.is_alive() and not wait:
			continue
		_store_estimate(interior, thread.wait_to_finish() as Dictionary, int(job.began_usec))
		_estimating.erase(interior)

## Estimates still being read (tests, diagnostics).
func estimates_pending() -> int:
	return _estimating.size()

## An interior's scenery config and model list, read once (on a map-load
## frame, by bind_map) so no gameplay frame parses it.
func _read_scenery(interior: String) -> void:
	var config := UndergroundScenery.config_for(interior)
	_scenery_configs[interior] = config
	_scenery_paths[interior] = UndergroundScenery.asset_paths(interior, config)

## Doors indexed on the bound map: object id -> interior map id.
func doors() -> Dictionary:
	return _doors

## Each frame the player stands on `map_id` at `tile`: starts, keeps or drops
## the preload of the interior whose door is nearest. `map_objects` is the
## server's object list for the map (AppState.map_objects: id -> {x, y, ...});
## a door the server has not listed yet falls back to its return tile.
## `settled` is false while the player's arrival on the map is still loading
## (Main: the curtain is up, or the streamed cells around them are not all
## resident): nothing new starts then, so a preload never competes with the
## arrival's own chunks. With preloading off for the memory class
## (`preload_enabled`) nothing is started - near a door or for `anticipated`
## travel - and the first time on the bound map that one would have been
## (within PRELOAD_RADIUS_TILES, or anticipated) is recorded once as
## `preload_disabled`; parked interiors' clocks are kept as always.
func observe(map_id: String, tile: Vector2i, map_objects: Dictionary = {}, settled := true,
		anticipated := PackedStringArray()) -> void:
	if not enabled or MapRegistry.normalize_server_map_id(map_id) != _bound_map:
		return
	if settled:
		_settled_map = _bound_map
	if not preload_enabled and not _preload.is_empty():
		_drop_preload("class") # Turned off while one was building.
	var now := _now()
	var nearest: Dictionary = {}
	var nearest_door: Dictionary = {}
	for object_id: int in _doors:
		var at: Vector2i = _door_tiles[object_id]
		var listed: Variant = map_objects.get(object_id)
		if listed is Dictionary:
			at = Vector2i(int((listed as Dictionary).get("x", at.x)), int((listed as Dictionary).get("y", at.y)))
		var interior := str(_doors[object_id])
		var distance := Policy.tile_distance(tile, at)
		if distance < float(nearest.get(interior, INF)):
			nearest[interior] = distance
			nearest_door[interior] = object_id
	# A scripted departure can cross the parent before reaching its door. Start
	# its destination during the conversation and keep it across reading pauses.
	# The ordinary settled, shader warm-up and memory limits still apply.
	for requested: String in anticipated:
		var interior := MapRegistry.normalize_server_map_id(requested)
		if not _flagged(interior) or parent_of(interior) != _bound_map: continue
		nearest[interior] = 0.0
		nearest_door[interior] = -1
		# A parked destination is already prepared. It must not preempt a
		# different nearby preload, which would restart again below each frame.
		if not _parked.has(interior) and not _preload.is_empty() and str(_preload.map) != interior and settled:
			_drop_preload("anticipated_travel")
		nearest = _prioritize(nearest, interior)
		break # One background slot; the first eligible destination has priority.
	_browser_prefetched = false
	if _browser_background and not nearest.is_empty():
		var closest := str(nearest.keys()[0])
		for interior: String in nearest:
			if float(nearest[interior]) < float(nearest[closest]): closest = interior
		nearest = _prioritize(nearest, closest)
	for interior: String in nearest:
		if _parked.has(interior):
			# A parked interior is the preload already done, and is kept as one:
			# its clock is held while the player stays in its area (within
			# PRELOAD_DROP_TILES of a door) and runs once they leave it.
			var row: Dictionary = _parked[interior]
			if float(nearest[interior]) <= Policy.PRELOAD_DROP_TILES and now - int(row.at_msec) >= 1000:
				row["at_msec"] = now
				counters.refresh += 1
			continue
		if not preload_enabled:
			_note_preload_disabled(interior, float(nearest[interior]), int(nearest_door[interior]))
			continue
		if not _preload.is_empty() and str(_preload.map) != interior:
			continue # One preload at a time; the other is judged below.
		_judge_preload(interior, float(nearest[interior]), int(nearest_door[interior]), now, settled)
		if _browser_background and _browser_prefetched:
			break # At most the nearest eligible door's bytes, never every room.
	if not _preload.is_empty() and not nearest.has(str(_preload.map)):
		_judge_preload(str(_preload.map), INF, -1, now, settled)

## One `preload_disabled` record per bind: the first time a preload of
## `interior` would have been judged near a door (`door`, an object id) or
## for anticipated travel (`door` -1) while preloading is off.
func _note_preload_disabled(interior: String, distance: float, door: int) -> void:
	if _preload_disabled_noted or distance > Policy.PRELOAD_RADIUS_TILES:
		return
	_preload_disabled_noted = true
	_record("preload_disabled", interior, {"reason": "class", "memory_class": memory_class,
		"trigger": "approach" if door >= 0 else "anticipated", "door": door,
		"distance_tiles": snappedf(distance, 0.1), "budget_mib": _mib(budget_bytes)})

static func _prioritize(distances: Dictionary, interior: String) -> Dictionary:
	var ordered := {interior: distances[interior]}
	ordered.merge(distances)
	return ordered

func _judge_preload(interior: String, distance: float, door: int, now: int, settled := true) -> void:
	var state := {"active": not _preload.is_empty(),
		"far_since_msec": int(_preload.get("far_since_msec", -1)),
		"retry_at_msec": int(_retry_at.get(interior, 0)),
		"stale": _stale.has(interior), "settled": settled}
	if _estimating.has(interior) or _warming.has(interior):
		# Its size is still being read (nothing starts before the budget knows
		# it), or its shader keys are still being warmed over frames (the
		# worker would compile them mid-walk).
		state["settled"] = false
	var action := Policy.preload_action(state, distance, now)
	if not _preload.is_empty():
		_preload["far_since_msec"] = int(state.far_since_msec)
	if not bool(state.stale) and _stale.has(interior):
		_stale.erase(interior)
		# Walked away (past the start radius), or back at one of its doors.
		_record("rearmed" if distance <= Policy.PRELOAD_REARM_TILES else "stale_cleared",
			interior, {"distance_tiles": snappedf(distance, 0.1)})
	if action == "start":
		start_preload(interior, door, distance)
	elif action == "drop":
		_drop_preload("far")

# --------------------------------------------------------------------------
# Preloading
# --------------------------------------------------------------------------

## Starts building `interior` on a worker. Returns false when it cannot start
## (preloading off for the memory class: a `preload_skip` with reason
## "class"; no package, a thread error, a preload already running).
func start_preload(interior: String, door := -1, distance := INF) -> bool:
	interior = MapRegistry.normalize_server_map_id(interior)
	if not preload_enabled:
		_record("preload_skip", interior, {"reason": "class", "memory_class": memory_class})
		return false
	if _browser_background:
		_browser_prefetched = true
		if not WebPrototype.map_ready(interior): WebPrototype.ensure_map(interior)
		return false
	if not _preload.is_empty() or _parked.has(interior):
		return false
	# Cancellation only abandons a worker's result; it cannot interrupt its
	# texture uploads. Keep the single background slot occupied until tick()
	# has reaped that result, rather than stacking whole-world builds.
	if not _orphans.is_empty():
		return false
	var entry := MapRegistry.resolve(registry, interior)
	var path := ProjectSettings.globalize_path(str(entry.get("manifest", "")))
	if path.is_empty() or not FileAccess.file_exists(path):
		_retry_at[interior] = _now() + Policy.PRELOAD_RETRY_MSEC
		_record("preload_skip", interior, {"reason": "package_missing"})
		return false
	if OS.has_feature("web") and not _interior_bytes.has(interior):
		_estimate_interior(interior, _read_manifest(entry))
		finish_estimates(false)
		if not _interior_bytes.has(interior): return false
	if _estimating.has(interior):
		finish_estimates(true)
	var bytes := int(_interior_bytes.get(interior, _estimate_package(path)))
	if bytes > budget_bytes:
		# It could never be kept: nothing is evicted for it and nothing built.
		_retry_at[interior] = _now() + Policy.PRELOAD_RETRY_MSEC
		_record("preload_skip", interior, {"reason": "budget", "estimated_mib": _mib(bytes),
			"budget_mib": _mib(budget_bytes)})
		return false
	var parked_rows := {}
	for map_id: String in _parked:
		parked_rows[map_id] = {"at_msec": int(_parked[map_id].at_msec), "bytes": int(_parked[map_id].bytes)}
	for map_id: String in Policy.over_budget(parked_rows, bytes, budget_bytes):
		_evict(map_id, "budget")
	if not _scenery_paths.has(interior):
		_read_scenery(interior)
	var visuals := GlbSceneCache.missing(_scenery_paths[interior] as PackedStringArray)
	var thread := Thread.new()
	var error := thread.start(prepare_function.bind(path, MapSceneCache.is_enabled(), visuals))
	if error != OK:
		_retry_at[interior] = _now() + Policy.PRELOAD_RETRY_MSEC
		_record("preload_failed", interior, {"error": error_string(error)})
		return false
	_preload = {"map": interior, "path": path, "state": "running", "thread": thread,
		"started_usec": Time.get_ticks_usec(), "worker_usec": 0, "publish_usec": 0,
		"max_slice_usec": 0, "slices": 0, "far_since_msec": -1, "ready_msec": -1,
		"bytes": bytes, "door": door}
	_note_resident(interior)
	counters.preload_start += 1
	_record("preload_start", interior, {"door": door, "distance_tiles": snappedf(distance, 0.1),
		"models_to_prepare": visuals.size(), "estimated_mib": _mib(bytes)})
	return true

## Collects a finished worker's world, on the main thread. `force` publishes
## even when ResourceAdmission has already granted this frame's publication
## (a map change is waiting for it).
func _poll_preload(force := false) -> void:
	if _preload.is_empty() or str(_preload.state) != "running":
		return
	var thread: Thread = _preload.thread
	if thread == null or thread.is_alive():
		return
	if not force and not ResourceAdmission.can_publish():
		return
	var began := Time.get_ticks_usec()
	var builder := thread.wait_to_finish() as WorldLoader
	_preload.thread = null
	_preload.worker_usec = began - int(_preload.started_usec)
	var interior := str(_preload.map)
	if builder == null:
		_fail_preload("builder_missing")
		return
	var scope := GlbSceneCache.world_scope()
	GlbSceneCache.set_world_scope(interior)
	var resident := builder.release_world(true, true)
	GlbSceneCache.set_world_scope(scope)
	builder.free()
	var root := resident.get("root") as Node3D
	if root == null:
		_fail_preload("load_failed")
		return
	var visuals: Dictionary = resident.get("visuals", {})
	resident["visuals"] = {}
	_preload.resident = resident
	if bool(resident.get("scenery_pending", false)):
		resident["scenery_pending"] = false
		_preload.stepper = SceneryStepper.new(interior, root, visuals,
			_scenery_configs.get(interior, {}) as Dictionary)
		_preload.state = "publishing"
	else:
		# No scenery to lay: hand any prepared models to the adopter.
		resident["visuals"] = visuals
		_preload.state = "ready"
	var spent := Time.get_ticks_usec() - began
	_preload.publish_usec = int(_preload.publish_usec) + spent
	_preload.max_slice_usec = maxi(int(_preload.max_slice_usec), spent)
	_preload.slices = int(_preload.slices) + 1
	if str(_preload.state) == "ready":
		_ready_preload()

## One slice of the publication (all of it when `budget_usec` is 0).
func _publish_slice(budget_usec: int) -> void:
	if _preload.is_empty() or str(_preload.state) != "publishing":
		return
	var stepper: SceneryStepper = _preload.stepper
	var began := Time.get_ticks_usec()
	# The models it installs and places are the interior's (see "Scenery of
	# worlds left behind"), whatever map the player stands on.
	var scope := GlbSceneCache.world_scope()
	GlbSceneCache.set_world_scope(str(_preload.map))
	var done: bool = stepper.step(budget_usec)
	GlbSceneCache.set_world_scope(scope)
	var spent := Time.get_ticks_usec() - began
	_preload.publish_usec = int(_preload.publish_usec) + spent
	_preload.max_slice_usec = maxi(int(_preload.max_slice_usec), spent)
	_preload.slices = int(_preload.slices) + 1
	if done:
		_preload.state = "ready"
		_ready_preload()

func _ready_preload() -> void:
	counters.preload_ready += 1
	_preload.ready_msec = _now()
	# The estimate travels with the world, for parking it later.
	(_preload.resident as Dictionary)["park_bytes"] = int(_preload.bytes)
	var stepper: SceneryStepper = _preload.get("stepper")
	_record("preload_ready", str(_preload.map), {
		"worker_ms": float(_preload.worker_usec) / 1000.0,
		"publish_ms": float(_preload.publish_usec) / 1000.0,
		"max_slice_ms": float(_preload.max_slice_usec) / 1000.0,
		"slices": int(_preload.slices),
		"placements": int(stepper.count) if stepper != null else 0,
		"placements_failed": int(stepper.failed) if stepper != null else 0,
		"cache": str((_preload.resident as Dictionary).get("cache_status", ""))})

func _fail_preload(reason: String) -> void:
	var interior := str(_preload.map)
	_retry_at[interior] = _now() + Policy.PRELOAD_RETRY_MSEC
	_record("preload_failed", interior, {"reason": reason})
	_preload = {}

func _drop_preload(reason: String) -> void:
	if _preload.is_empty():
		return
	var interior := str(_preload.map)
	var thread: Thread = _preload.get("thread")
	if thread != null:
		if thread.is_alive():
			_orphans.append({"thread": thread, "map": interior})
		else:
			_discard_builder(thread.wait_to_finish() as WorldLoader, interior)
	var resident: Dictionary = _preload.get("resident", {})
	if not resident.is_empty():
		(resident.get("visuals", {}) as Dictionary).clear()
		_retire_tree(resident.get("root") as Node3D, interior, "preload_" + reason)
	counters.preload_drop += 1
	_record("preload_drop", interior, {"reason": reason, "state": str(_preload.state)})
	_preload = {}
	_waiting_since = -1
	_mark_left(interior)

func _discard_builder(builder: WorldLoader, map_id: String) -> void:
	if builder == null:
		return
	var resident := builder.release_world(true, false)
	builder.free()
	(resident.get("visuals", {}) as Dictionary).clear()
	_retire_tree(resident.get("root") as Node3D, map_id, "orphan")

func _reap_orphans() -> void:
	var remaining: Array[Dictionary] = []
	for orphan: Dictionary in _orphans:
		var thread: Thread = orphan.thread
		if thread.is_alive():
			remaining.append(orphan)
			continue
		_discard_builder(thread.wait_to_finish() as WorldLoader, str(orphan.map))
	_orphans = remaining

# --------------------------------------------------------------------------
# The map change
# --------------------------------------------------------------------------

## The world kept for `map_id` - parked, or preloaded and published - for
## WorldLoader.adopt_world, or {} when there is none ready. A preload still
## publishing is finished here, in one go; one whose worker is still running
## is not ready (see `should_wait`).
func take(map_id: String) -> Dictionary:
	map_id = MapRegistry.normalize_server_map_id(map_id)
	_last_taken = ""
	if not enabled:
		return {}
	if _parked.has(map_id):
		var row: Dictionary = _parked[map_id]
		_parked.erase(map_id)
		counters.unpark += 1
		_last_taken = map_id
		_arriving = map_id # Resident while the map change adopts it.
		_record("unpark", map_id, {"parked_s": float(_now() - int(row.at_msec)) / 1000.0})
		return row.resident
	if _preload.is_empty() or str(_preload.map) != map_id:
		return {}
	_poll_preload(true)
	if _preload.is_empty():
		return {}
	var state_at_take := str(_preload.state)
	var began := Time.get_ticks_usec()
	if state_at_take == "publishing":
		_publish_slice(0)
	if str(_preload.state) != "ready":
		return {}
	var resident: Dictionary = _preload.resident
	counters.preload_hit += 1
	_last_taken = map_id
	_arriving = map_id # Resident while the map change adopts it.
	_record("preload_hit", map_id, {"state": state_at_take,
		"finish_ms": float(Time.get_ticks_usec() - began) / 1000.0,
		"waited_ms": float(_now() - _waiting_since) if _waiting_since >= 0 else 0.0})
	_preload = {}
	_waiting_since = -1
	return resident

## Whether the map change to `map_id` should wait (behind the curtain) for a
## preload whose worker is still running. False once it is ready - `take` then
## hands it over - or after WorldParkPolicy.PRELOAD_WAIT_LIMIT_MSEC.
func should_wait(map_id: String) -> bool:
	map_id = MapRegistry.normalize_server_map_id(map_id)
	if not enabled or _preload.is_empty() or str(_preload.map) != map_id:
		_waiting_since = -1
		return false
	# Not collected here: a worker that finished since the caller's `take` is
	# waited for one more frame, and the next `take` collects and hands it over.
	if str(_preload.state) != "running":
		return false
	var now := _now()
	if _waiting_since < 0:
		_waiting_since = now
		_record("preload_wait", map_id, {})
	if now - _waiting_since > Policy.PRELOAD_WAIT_LIMIT_MSEC:
		_record("preload_wait_timeout", map_id, {"waited_ms": now - _waiting_since})
		return false
	return true

## The map change from `from` to `to` is happening now, before the new world
## is adopted or loaded: evicts what this travel ends, and parks the world
## `loader` holds when the policy keeps it (WorldParkPolicy.should_park).
## `loader` is null when the world was already handed elsewhere (a seamless
## crossing). Returns true when the world was parked. Names `to` as the world
## being built to GlbSceneCache, and notes `from` as left unless it was parked
## or the crossing was seamless (see "Scenery of worlds left behind").
func leave(loader: WorldLoader, from: String, to: String) -> bool:
	from = MapRegistry.normalize_server_map_id(from)
	to = MapRegistry.normalize_server_map_id(to)
	_arriving = to
	_note_resident(to)
	GlbSceneCache.set_world_scope(to)
	var parked := _leave(loader, from, to)
	_depart(from, to, loader == null)
	return parked

func _leave(loader: WorldLoader, from: String, to: String) -> bool:
	var kept_destination := _last_taken == to
	_last_taken = ""
	_bound_map = ""
	_settled_map = ""
	_doors.clear()
	_door_tiles.clear()
	# A warm-up spread over frames goes with its parent: entering the interior
	# without its preload loads it behind the curtain, and the next bind of
	# the parent warms it again (its keys stay compiled while anything of them
	# lives, such as the parked interior).
	_cancel_warmups("travel")
	for map_id: String in Policy.evicted_by_travel(_parked.keys(), to):
		_evict(map_id, "travel")
	if not _preload.is_empty():
		if str(_preload.map) == to:
			counters.preload_miss += 1
			_record("preload_miss", to, {"reason": "not_ready", "state": str(_preload.state)})
			_drop_preload("superseded")
		else:
			_drop_preload("travel")
	elif enabled and preload_enabled and not kept_destination and _flagged(to) and parent_of(to) == from \
			and not from.is_empty():
		# With preloading off for the memory class an entry is cold by design,
		# not a miss (the bind's `preload_disabled` record says so).
		counters.preload_miss += 1
		_record("preload_miss", to, {"reason": "not_started"})
	if not enabled or loader == null or not is_instance_valid(loader.world_root) \
			or not Policy.should_park(from, to, _relations(from, to), held_interiors):
		return false
	var began := Time.get_ticks_usec()
	var resident := loader.release_world(true)
	var root := resident.get("root") as Node3D
	if root == null:
		return false
	var detach_usec := Time.get_ticks_usec() - began
	var bytes := _estimate_resident(resident)
	# Only what the other kept worlds leave of the budget (a world of this map
	# already parked is replaced below, so it does not count); nothing is
	# evicted to make room. Travel has evicted every other parked world but the
	# destination by now, so this is the whole budget unless one is still kept.
	var room := Policy.remaining(_kept_rows(from), budget_bytes)
	if bytes > room:
		_retire_tree(root, from, "budget")
		_record("park_refused", from, {"into": to, "estimated_mib": _mib(bytes),
			"remaining_mib": _mib(room), "budget_mib": _mib(budget_bytes), "memory_class": memory_class})
		return false
	if _parked.has(from):
		# A world of this map already parked (one loaded again without being
		# taken back: a seamless crossing's handoff, a character intro) is
		# freed, never overwritten and leaked.
		_evict(from, "replaced")
	_parked[from] = {"resident": resident, "at_msec": _now(), "bytes": bytes}
	counters.park += 1
	_record("park", from, {"into": to, "detach_ms": float(detach_usec) / 1000.0,
		"estimated_mib": _mib(bytes), "streamed": root is ContinentChunkStream})
	return true

## Main reports how long adopting a kept world took on the map-change frame
## (re-attach plus the bind that follows it).
func note_adopted(map_id: String, usec: int) -> void:
	_record("adopted", MapRegistry.normalize_server_map_id(map_id), {"adopt_ms": float(usec) / 1000.0})

## Drops everything kept and building (logout, a closed client). What it
## drops counts as left (its scenery goes once nothing holds it).
func clear() -> void:
	for map_id: String in _parked.keys():
		_evict(map_id, "clear")
	_drop_preload("clear")
	_cancel_warmups("clear")
	_bound_map = ""
	_settled_map = ""
	_doors.clear()
	_door_tiles.clear()
	_last_taken = ""
	_arriving = ""
	_crossed.clear()

## Frees every evicted tree at once (closing the client: no frame budget then).
func release_now() -> void:
	for job: Dictionary in _retiring:
		var root: Variant = (job.stack as Array).front() if not (job.stack as Array).is_empty() else null
		if is_instance_valid(root):
			(root as Node).free()
	_retiring.clear()

## No worker is running for this park (closing waits for this).
func is_idle() -> bool:
	_reap_orphans()
	_reap_warm_orphans()
	finish_estimates()
	var running: Thread = _preload.get("thread") if not _preload.is_empty() else null
	var planning := false
	for job: Dictionary in _warming.values():
		planning = planning or (job.thread != null and (job.thread as Thread).is_alive())
	return _orphans.is_empty() and _estimating.is_empty() and _warm_orphans.is_empty() and not planning \
		and (running == null or not running.is_alive())

# --------------------------------------------------------------------------
# Eviction and freeing
# --------------------------------------------------------------------------

func _evict(map_id: String, reason: String) -> void:
	if not _parked.has(map_id):
		return
	var row: Dictionary = _parked[map_id]
	_parked.erase(map_id)
	counters.evict += 1
	_record("evict", map_id, {"reason": reason, "parked_s": float(_now() - int(row.at_msec)) / 1000.0})
	_retire_tree((row.resident as Dictionary).get("root") as Node3D, map_id, reason)

## Frees a tree nobody will show again, a slice at a time. A parked tree is
## already off the tree; anything still attached is detached first.
func _retire_tree(root: Node3D, map_id: String, reason: String) -> void:
	if not is_instance_valid(root):
		return
	# Nobody shows it again: its scenery may go once its nodes are freed.
	_mark_left(map_id)
	ResourceAdmission.retiring(root)
	if root is ContinentChunkStream:
		(root as ContinentChunkStream).pause_streaming()
	if root.get_parent() != null:
		root.get_parent().remove_child(root)
	_retiring.append({"map": map_id, "reason": reason, "stack": [root], "freed": 0,
		"began_usec": Time.get_ticks_usec()})

func _drain_retiring() -> int:
	if _retiring.is_empty() or _draining:
		return 0
	var allowance := RetirementBudget.begin_slice(self, RETIRE_NODES_PER_FRAME, RETIRE_BUDGET_USEC)
	if allowance.is_empty():
		return 0
	_draining = true
	var began := Time.get_ticks_usec()
	var freed := 0
	while not _retiring.is_empty() and freed < int(allowance.nodes) \
			and Time.get_ticks_usec() - began < int(allowance.usec):
		var job: Dictionary = _retiring[0]
		var stack: Array = job.stack
		if stack.is_empty():
			_record("retired", str(job.map), {"reason": str(job.reason), "nodes": int(job.freed),
				"seconds": float(Time.get_ticks_usec() - int(job.began_usec)) / 1000000.0})
			_retiring.pop_front()
			continue
		var node: Variant = stack.back()
		if not is_instance_valid(node):
			stack.pop_back()
		elif (node as Node).get_child_count() > 0:
			# One branch at a time, last child first (no sibling shifting).
			stack.append((node as Node).get_child((node as Node).get_child_count() - 1))
		else:
			stack.pop_back()
			(node as Node).free()
			job.freed = int(job.freed) + 1
			freed += 1
	_draining = false
	RetirementBudget.end_slice(allowance, freed, Time.get_ticks_usec() - began, not _retiring.is_empty())
	return freed

## Trees still being freed (diagnostics, tests).
func retiring_count() -> int:
	return _retiring.size()

# --------------------------------------------------------------------------
# Scenery of worlds left behind
# --------------------------------------------------------------------------

## Whether `map_id`'s world is shown, being loaded, parked or preloading.
func _resident(map_id: String) -> bool:
	return not map_id.is_empty() and (map_id == _bound_map or map_id == _arriving or _parked.has(map_id)
		or (not _preload.is_empty() and str(_preload.map) == map_id))

## `map_id` is resident again: its scenery is its own once more.
func _note_resident(map_id: String) -> void:
	if map_id.is_empty():
		return
	_left.erase(map_id)
	_crossed.erase(map_id)

## `map_id`'s world is gone (freed here, or let go by a map change) unless it
## is resident; the next scenery pass runs soon.
func _mark_left(map_id: String) -> void:
	if map_id.is_empty() or _resident(map_id):
		return
	_left[map_id] = true
	_crossed.erase(map_id)
	_release_due_msec = 0

## The map change from `from` to `to` is done with `from`: kept (parked),
## handed on by a seamless crossing (left at the next change that is not one,
## with the worlds such crossings walked out of before), or left.
func _depart(from: String, to: String, seamless: bool) -> void:
	if from.is_empty() or from == to or _resident(from):
		return
	if seamless:
		_crossed[from] = true
		return
	_mark_left(from)
	for map_id: String in _crossed.keys():
		_mark_left(map_id)
	_crossed.clear()

## The worlds the player has left (map ids), for diagnostics and tests.
func left_worlds() -> Array:
	return _left.keys()

## Runs one scenery pass now (tests, diagnostics), whatever the clock says.
func release_scenery_now() -> Dictionary:
	return _step_scenery_release(true)

## One scenery pass when one is due: the next frame while the last pass left
## work (out of time, or rows still to measure) and no tree is being freed;
## every SCENERY_RELEASE_PASS_MSEC while a tree is being freed, left worlds'
## models are still held or the last pass released; every
## SCENERY_RELEASE_IDLE_PASS_MSEC otherwise, while any world is left. A pass
## spends at most GlbSceneCache.WORLD_RELEASE_SLICE_USEC (2 ms, the same as a
## frame's tree retirement, which it does not share: a tree being freed would
## halve both). GlbSceneCache drops what only left
## worlds used, down to what the class budget leaves beside the kept worlds
## (none with SCENERY_RELEASE_ALL). A burst of releases ends with one
## `scenery_released` record once a pass releases nothing more and no tree is
## being freed, or once no world is left any more (the player went back in).
## Returns the pass's report, {} when none ran.
func _step_scenery_release(force := false) -> Dictionary:
	if scenery_release == SCENERY_RELEASE_OFF:
		return {}
	if _left.is_empty():
		_close_release_burst({}, 0)
		return {}
	var now := Time.get_ticks_msec()
	if not force and now < _release_due_msec:
		return {}
	var left := {}
	for map_id: String in _left.keys():
		if _resident(map_id):
			_left.erase(map_id)
		else:
			left[map_id] = true
	if left.is_empty():
		_close_release_burst({}, 0)
		return {}
	var allowance := 0 if scenery_release == SCENERY_RELEASE_ALL else maxi(0, budget_bytes - kept_bytes())
	var report := GlbSceneCache.release_left_worlds(left, allowance, -1,
		GlbSceneCache.WORLD_RELEASE_SLICE_USEC, scenery_release_grace_msec)
	var released := int(report.get("released", 0))
	if released > 0:
		if _release_burst.is_empty():
			_release_burst = {"began_msec": now, "released": 0, "released_bytes": 0,
				"released_unmeasured": 0, "passes": 0, "left": {}}
		(_release_burst.left as Dictionary).merge(left)
		_release_burst["released"] = int(_release_burst.released) + released
		_release_burst["released_bytes"] = int(_release_burst.released_bytes) + int(report.released_bytes)
		_release_burst["released_unmeasured"] = int(_release_burst.released_unmeasured) \
			+ int(report.released_unmeasured)
	if not _release_burst.is_empty():
		_release_burst["passes"] = int(_release_burst.passes) + 1
	var busy := int(report.get("waiting", 0)) > 0 or bool(report.get("more", false)) or not _retiring.is_empty()
	if released == 0 and not bool(report.get("more", false)) and _retiring.is_empty():
		_close_release_burst(report, allowance)
	# Work left once no tree is being freed: the next frame (a slice a frame);
	# while one is (its models come free as its last nodes go), or while left
	# worlds' models are still held: a few times a second.
	if bool(report.get("more", false)) and _retiring.is_empty():
		_release_due_msec = now
	else:
		_release_due_msec = now + (SCENERY_RELEASE_PASS_MSEC if busy or released > 0 else SCENERY_RELEASE_IDLE_PASS_MSEC)
	return report

## Records the burst of releases under way, if any, as one `scenery_released`
## line: its totals, and what the last pass (`report`, {} for none) kept.
func _close_release_burst(report: Dictionary, allowance: int) -> void:
	if _release_burst.is_empty():
		return
	_record("scenery_released", "", {"mode": scenery_release, "left": (_release_burst.left as Dictionary).keys(),
		"released": int(_release_burst.released), "released_mib": _mib(int(_release_burst.released_bytes)),
		"released_unmeasured": int(_release_burst.released_unmeasured),
		"retained": int(report.get("retained", 0)), "retained_mib": _mib(int(report.get("retained_bytes", 0))),
		"waiting": int(report.get("waiting", 0)), "allowance_mib": _mib(allowance),
		"passes": int(_release_burst.passes),
		"seconds": float(Time.get_ticks_msec() - int(_release_burst.began_msec)) / 1000.0})
	_release_burst = {}

# --------------------------------------------------------------------------
# Frames
# --------------------------------------------------------------------------

func _process(_delta: float) -> void:
	tick()

## One frame's work: reaps finished orphans, collects a finished preload,
## publishes one slice, evicts what has been parked too long, frees a slice of
## evicted trees.
func tick() -> void:
	_reap_orphans()
	if not _estimating.is_empty():
		finish_estimates()
	_poll_preload()
	_publish_slice(preload_slice_usec)
	var now := _now()
	# The parent of the interior the player is in stays parked while they are
	# inside: going back out is the trip the park is for.
	var parent := parent_of(_bound_map) if enabled and not _bound_map.is_empty() else ""
	if not parent.is_empty() and _parked.has(parent):
		var row: Dictionary = _parked[parent]
		if now - int(row.at_msec) >= 1000:
			row["at_msec"] = now
			counters.refresh += 1
	# A finished preload nobody has entered is not timed: it goes with the
	# player leaving its area (`observe`), with travel, or under pressure.
	_relieve_pressure()
	for map_id: String in Policy.expired(_parked, now):
		_evict(map_id, "ttl")
		_mark_stale(map_id)
	_step_warmups()
	_reap_warm_orphans()
	_drain_retiring()
	_step_scenery_release()

## Memory-budget pressure: while the kept worlds' estimates (parked worlds and
## a preload) are over `budget_bytes` together, the preload goes first, then
## the oldest parked world; an interior let go while its doors are indexed is
## not built again until the player comes back to a door.
func _relieve_pressure() -> void:
	if not Policy.under_pressure(_kept_rows(), budget_bytes):
		return
	if not _preload.is_empty():
		var interior := str(_preload.map)
		_drop_preload("budget")
		_mark_stale(interior)
	var parked_rows := {}
	for map_id: String in _parked:
		parked_rows[map_id] = {"at_msec": int(_parked[map_id].at_msec), "bytes": int(_parked[map_id].bytes)}
	for map_id: String in Policy.over_budget(parked_rows, 0, budget_bytes):
		_evict(map_id, "budget")
		_mark_stale(map_id)

## The kept worlds' estimates, for the budget rules: id -> {"bytes": int} for
## every parked world but `except`, and "preload" for an interior building or
## built in the background.
func _kept_rows(except := "") -> Dictionary:
	var kept := {}
	for map_id: String in _parked:
		if map_id != except:
			kept[map_id] = {"bytes": int(_parked[map_id].bytes)}
	if not _preload.is_empty():
		kept["preload"] = {"bytes": int(_preload.get("bytes", 0))}
	return kept

## The estimated bytes the kept worlds (parked and preloaded) hold together,
## against `budget_bytes` (diagnostics, the memory census).
func kept_bytes() -> int:
	var total := 0
	for row: Dictionary in _kept_rows().values():
		total += int(row.bytes)
	return total

## A kept build of `interior` let go while the player may still stand by one
## of its doors on the bound map: it is not built again until they come back
## to a door (PRELOAD_REARM_TILES) or walk away.
func _mark_stale(interior: String) -> void:
	if _doors.values().has(interior):
		_stale[interior] = true

func _exit_tree() -> void:
	# Nothing parked survives the client; a running worker is left to finish
	# (Main._close_client waits for is_idle before quitting). An estimate's
	# worker and a warm-up's plan only read files: they are joined here.
	finish_estimates(true)
	_cancel_warmups("exit")
	_reap_warm_orphans(true)
	for map_id: String in _parked.keys():
		_evict(map_id, "exit")
	if not _preload.is_empty() and _preload.get("resident") is Dictionary:
		_retire_tree((_preload.resident as Dictionary).get("root") as Node3D, str(_preload.map), "exit")
	release_now()

# --------------------------------------------------------------------------
# Estimates and records
# --------------------------------------------------------------------------

## A package's estimate from its GLB's size alone (every continent package
## names its GLB world.glb beside the manifest); the manifest itself is not
## parsed on a gameplay frame.
static func _estimate_package(manifest_path: String) -> int:
	var file := FileAccess.open(manifest_path.get_base_dir().path_join("world.glb"), FileAccess.READ)
	return Policy.whole_map_estimate(file.get_length() if file != null else 0)

## A world about to be parked: a streamed territory's own resident bytes, an
## interior's texture estimate (carried by a preloaded world, or read when its
## parent bound), else the GLB-size guess.
func _estimate_resident(resident: Dictionary) -> int:
	var root := resident.get("root") as Node3D
	if root is ContinentChunkStream:
		return int((root as ContinentChunkStream).resident_bytes)
	if resident.has("park_bytes"):
		return int(resident.park_bytes)
	var manifest := resident.get("manifest") as WorldManifest
	if manifest == null:
		return Policy.whole_map_estimate(0)
	var known: Variant = _interior_bytes.get(MapRegistry.normalize_server_map_id(manifest.asset_id()))
	if known != null:
		resident["park_bytes"] = int(known)
		return int(known)
	var file := FileAccess.open(manifest.glb_path(), FileAccess.READ)
	return Policy.whole_map_estimate(file.get_length() if file != null else 0)

static func _mib(bytes: int) -> float:
	return snappedf(float(bytes) / 1048576.0, 0.1)

func diagnostic_snapshot() -> Dictionary:
	var parked := {}
	for map_id: String in _parked:
		var row: Dictionary = _parked[map_id]
		parked[map_id] = {"parked_s": float(_now() - int(row.at_msec)) / 1000.0,
			"estimated_mib": _mib(int(row.bytes))}
	var building := {}
	if not _preload.is_empty():
		building = {"map": str(_preload.map), "state": str(_preload.state),
			"max_slice_ms": float(_preload.max_slice_usec) / 1000.0}
	var estimates := {}
	for interior: String in _interior_bytes:
		estimates[interior] = _mib(int(_interior_bytes[interior]))
	return {"enabled": enabled, "bound_map": _bound_map, "doors": _doors.size(),
		"memory_class": memory_class, "budget_mib": _mib(budget_bytes), "kept_mib": _mib(kept_bytes()),
		"preload_enabled": preload_enabled,
		"parked": parked, "preload": building, "orphans": _orphans.size(),
		"retiring": _retiring.size(), "counters": counters.duplicate(),
		"estimated_mib": estimates, "stale": _stale.keys(), "warming": _warming.keys(),
		"warmed": _warmed.keys(), "scenery_release": scenery_release, "left": _left.keys(),
		"crossed": _crossed.keys(), "arriving": _arriving}

func _record(kind: String, map_id: String, details: Dictionary) -> void:
	var event := {"event": kind, "map": map_id, "at_ms": Time.get_ticks_msec()}
	event.merge(details)
	events.append(event)
	if events.size() > EVENT_LIMIT:
		events.pop_front()
	print("world_park ", JSON.stringify(event))
