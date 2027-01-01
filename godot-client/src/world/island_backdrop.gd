extends RefCounted
## A budgeted view of the actual land and water beyond the last fully
## resident cell. A high ridge can look straight down over a hundred metres
## of cells which cannot afford to load all of their trees and buildings.
## These meshes are visual only. They never join cells, ground actors,
## satisfy an arrival, cast shadows or hold a collision shape.

const Relief := preload("res://src/world/island_relief.gd")
const Scenery := preload("res://src/world/island_scenery.gd")
const Reader := preload("res://src/world/island_surface_arrays.gd")
const Roads := preload("res://src/world/road_ground/road_ground.gd")
const Seasons := preload("res://src/world/season_surfaces.gd")
const RESERVE := 6 * 1024 * 1024
const REACH := 220.0
const MAX_CELLS := 28

var _scenery: Scenery
var _fields := {}
var _reserve_key := ""
var _relief: Relief
var _no_field := false
var _wanted := {}
var _drawn := {}
var _skipped := {}
var _materials := {}
var _pending := {}
# A territory can leave the tree before the pool picks up its last read.
# Only the main thread owns this small list of task IDs.
static var _orphaned: Array[int] = []
var _task := -1
var _request := ""
var _fallback_water := false
var _position := Vector3.ZERO
var _generation := -1
var _calendar_bound := false
var _revision := -1
var _focus := Vector3.INF
var _queue: Array[String] = []
var bytes := 0


static func supports(source: WorldManifest) -> bool:
	var geography: Variant = source.data.get("continentGeography")
	return geography is Dictionary and geography.get("translation") is Array \
		and geography.translation.size() == 3 and source.data.has("groundShade") \
		and LookProfile.grade_group(source.asset_id()) == "landfall_isles" \
		and DisplayServer.get_name() != "headless" and not OS.has_feature("web")


## The stream shares one field-cost table across all of its entries.
## Changing the graphics tier must also change the scenery reservation.
func configure(identity: String, fields: Dictionary) -> void:
	_fields = fields
	_reserve_key = "backdrop:" + identity
	_fields[_reserve_key] = RESERVE
	_fields["landfall_horizon"] = Relief.RESERVE
	sync_quality()


func sync_quality() -> bool:
	var draw := Scenery.enabled()
	if _reserve_key.is_empty() or draw == (_scenery != null):
		return false
	# The horizon's radius and the sky's clear-weather haze change together.
	release_horizon()
	if draw:
		_scenery = Scenery.new()
	else:
		_scenery.clear()
		_scenery = null
	_fields[_reserve_key] = RESERVE + (Scenery.RESERVE if draw else 0)
	return true


## Never ask the worker to access a Node or a rendering resource. The only
## handoff is through the pool's completion barrier, one cell per stream.
static func _decode(path: String, suffix: String, slot: Dictionary) -> void:
	slot.surfaces = Reader.read(path, suffix)


static func _details(path: String, suffix: String, slot: Dictionary, archive: RefCounted, cached: Array) -> void:
	slot.groups = archive.read(path, suffix, cached)


func _horizon(stream: ContinentChunkStream, active: bool) -> void:
	if not active or not Relief.enabled():
		release_horizon()
		return
	if _no_field:
		return
	if not is_instance_valid(_relief):
		var coast := Relief.new()
		if not coast.build():
			_no_field = true
			coast.free()
			return
		_relief = coast
		coast.bind_sea(_materials.get("water") as ShaderMaterial)
		stream.add_child(coast)
	_relief.align_to(stream.focus, _position)


## An island being parked, retired or demoted to a neighbour stops
## updating. Release the one shared horizon before the next one takes over.
func release_horizon() -> void:
	if is_instance_valid(_relief):
		_relief.visible = false
		_relief.queue_free()
		_relief = null


func update(stream: ContinentChunkStream, active := true) -> void:
	if stream.cells.is_empty():
		release_horizon()
		return
	var generation := LookProfile.switch_generation()
	# The first almanac can arrive after the initial cells. Subsequent
	# months update the existing material, even with a stationary camera.
	var calendar_ready := not _calendar_bound and Seasons.current_season() >= 0
	if _revision != stream.revision or _focus.distance_squared_to(stream.focus) > 16.0 \
			or _generation != generation or calendar_ready:
		_focus = stream.focus
		var new_cell := _revision != stream.revision
		_revision = stream.revision
		_select(stream)
		if _generation != generation or not _materials.has("terrain") or (new_cell and _fallback_water) or calendar_ready:
			_generation = generation
			_bind(stream)
	_horizon(stream, active)
	if _scenery != null:
		_scenery.upload(stream)
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _wanted.has(_request) and not stream.cells.has(_request):
			if _pending.has("surfaces"):
				_attach(stream, _request, _pending.surfaces)
			elif _scenery != null and _drawn.has(_request):
				_scenery.accept(_request, _pending.groups)
		_pending = {}
		_request = ""
	if not _materials.has("terrain"):
		return
	# Ground always gets the worker first. Only decorate a cell with a
	# surface, and only when there is room for another upload.
	var terrain := not _queue.is_empty()
	if terrain:
		_request = _queue.pop_front()
	elif _scenery != null:
		_request = _scenery.next(_wanted, _drawn)
	if _request.is_empty():
		return
	var entry: Dictionary = _wanted[_request]
	var path := str(entry.path).get_base_dir().path_join("world.glb")
	var suffix := stream.territory.asset_id() + "_" + _request
	_pending = {}
	if terrain:
		_task = WorkerThreadPool.add_task(_decode.bind(path, suffix, _pending), false, "Distant island ground")
	else:
		_task = WorkerThreadPool.add_task(_details.bind(path, suffix, _pending, _scenery.archive,
			_scenery.cached()), false, "Distant island scenery")


func _select(stream: ContinentChunkStream) -> void:
	var candidates: Array[Dictionary] = []
	var reach := minf(stream.preload_distance, REACH)
	for entry: Dictionary in stream.entries:
		if stream.cells.has(entry.id) or _skipped.has(entry.id):
			continue
		var distance := ContinentChunkStream.bounds_distance(stream.focus, entry.bounds)
		if distance <= reach:
			candidates.append({"entry": entry, "distance": distance})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.distance < b.distance)
	_wanted.clear()
	_queue.clear()
	var distances := {}
	for candidate: Dictionary in candidates:
		var entry: Dictionary = candidate.entry
		_wanted[entry.id] = entry
		distances[entry.id] = candidate.distance
		if not _drawn.has(entry.id) and entry.id != _request:
			_queue.append(entry.id)
		if _wanted.size() >= MAX_CELLS:
			break
	for identity: String in _drawn.keys():
		if not _wanted.has(identity):
			remove(identity)
	if _scenery != null:
		_scenery.prioritize(distances)


## All of a territory's terrain surfaces use the same continental ground
## texture, vertex palette and metre frame. Borrow the resident material under
## any local road overlay. Never project a neighbour's road field onto it.
func _bind(stream: ContinentChunkStream) -> void:
	_calendar_bound = Seasons.current_season() >= 0
	var shift: Array = stream.territory.data.continentGeography.translation
	_position = -Vector3(shift[0], shift[1], shift[2])
	_materials.clear()
	for resident: Dictionary in stream.cells.values():
		var cell: Node3D = resident.root
		for key: String in ["terrain", "water"]:
			if _materials.has(key):
				continue
			var label := ("Terrain_" if key == "terrain" else "Water_") + stream.territory.asset_id()
			var surface := cell.find_child(label + "_" + str(resident.entry.id), true, false) as MeshInstance3D
			if surface == null or surface.mesh == null or surface.mesh.get_surface_count() == 0:
				continue
			var material := surface.get_active_material(0)
			# The resident may already have a seasonal copy over the road
			# composition. Unwrap both layers, keeping the underlying paint.
			if material != null and material.has_meta(Seasons.SOURCE_META):
				material = material.get_meta(Seasons.SOURCE_META) as Material
			if material != null and material.has_meta(Roads.MATERIAL_META):
				material = material.get_meta(Roads.MATERIAL_META) as Material
			if key == "terrain" and material != null and _calendar_bound:
				material = Seasons.distant_ground(material, surface.mesh, cell, stream.territory)
			if material != null:
				_materials[key] = material
		if _materials.size() == 2:
			break
	_fallback_water = not _materials.has("water")
	if _fallback_water:
		var water := ShaderMaterial.new()
		water.shader = preload("res://src/world/continent_water.gdshader")
		water.set_shader_parameter(&"water_to_continent", Transform3D.IDENTITY)
		_materials.water = water
	if is_instance_valid(_relief):
		_relief.bind_sea(_materials.water as ShaderMaterial)
	for cell: Dictionary in _drawn.values():
		for key: String in cell.meshes:
			cell.meshes[key].material_override = _materials.get(key)


func _attach(stream: ContinentChunkStream, identity: String, surfaces: Dictionary) -> void:
	if surfaces.is_empty():
		_skipped[identity] = true
		return
	var cost := 0
	for arrays: Array in surfaces.values():
		# Positions, normals/tangents, UVs, colour, indices and per-mesh
		# overhead, including room for CPU storage on the graphics backend.
		cost += 4096 + 64 * arrays[Mesh.ARRAY_VERTEX].size() + 4 * arrays[Mesh.ARRAY_INDEX].size()
	if bytes + cost > RESERVE:
		_queue.clear()
		return
	var meshes := {}
	for key: String in surfaces:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[key])
		var surface := MeshInstance3D.new()
		surface.name = "Distant_" + key + "_" + identity
		surface.mesh = mesh
		surface.material_override = _materials.get(key)
		surface.position = _position
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stream.add_child(surface)
		meshes[key] = surface
	_drawn[identity] = {"meshes": meshes, "bytes": cost}
	bytes += cost


func remove(identity: String) -> void:
	if not _drawn.has(identity):
		return
	var cell: Dictionary = _drawn[identity]
	if _scenery != null:
		_scenery.remove(identity)
	_drawn.erase(identity)
	bytes -= int(cell.bytes)
	for mesh: MeshInstance3D in cell.meshes.values():
		mesh.visible = false
		mesh.queue_free()


## The detached task owns only its path and CPU data. Never synchronously
## join a worker that could be queued behind an import waiting on the GPU.
func leave() -> void:
	if _task >= 0:
		_orphaned.append(_task)
		_task = -1
		_pending = {}
		_request = ""
	_revision = -1


static func orphans_pending() -> int:
	return _orphaned.size()


static func reap() -> void:
	for i in range(_orphaned.size() - 1, -1, -1):
		var task := _orphaned[i]
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_orphaned.remove_at(i)
