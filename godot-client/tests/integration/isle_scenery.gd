extends SceneTree
## A small, deterministic sample of the actual authored chunks with all 52
## exterior variants. Exercise the pristine cook and a lazy fade source too.
const Archive := preload("res://src/world/island_scenery_archive.gd")
const Art := preload("res://src/world/isle_art.gd")
const Scenery := preload("res://src/world/isle_scenery.gd")
const Lifecycle := preload("res://src/world/prepared_scene_lifecycle.gd")
const MAP := "res://../eloria-assets/maps/continent-v2/%s/client/chunks/%s/world.json"
const CELLS := [
	"warrenmead/12_10", "landfall/09_09", "boarsend/12_09", "coilmere/07_07",
	"suncoil/13_11", "whitepeak/12_12", "landfall/08_10", "landfall/09_10",
	"landfall/08_09", "reedfall/10_10", "coilmere/08_11", "twinbrook/08_10",
	"stagheath/15_09", "landfall/08_11", "saltsound/05_12", "whitepeak/11_12",
	"brambleshaw/09_11", "greenlight/09_12", "greenlight/11_13", "saltsound/12_13",
	"landfall/09_11", "landfall/10_11",
]
var failures := 0
var checks := 0
var seen := {}
var restored := 0
var skyline := Archive.new()
var source_hash := {}
var houses := 0
var trees := 0

func _init() -> void:
	run.call_deferred()

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	# The geometry cooker requires real MultiMesh buffers. Godot's dummy
	# renderer has no buffers to copy, so run the live placements there.
	var can_cook := DisplayServer.get_name() != "headless"
	for cell: String in CELLS:
		var path := ProjectSettings.globalize_path(MAP % [cell.get_slice("/", 0), cell.get_slice("/", 1)])
		var loader := WorldLoader.new()
		root.add_child(loader)
		loader.geometry_capture = can_cook and cell in ["warrenmead/12_10", "coilmere/08_11", "boarsend/12_09"]
		loader.load_world(path.simplify_path())
		expect(loader.world_root != null, "load " + cell)
		if loader.world_root != null:
			var held := Scenery.preload_chunk(loader.manifest)
			if loader.geometry_capture:
				var before := physics(loader.world_root)
				loader._apply_world_distance()
				expect(not before.is_empty() and before == physics(loader.world_root), "walk and pick " + cell)
				check_snapshot(loader)
			var distant := distant_positions(path.simplify_path(), cell)
			var placements := 0
			for node: MeshInstance3D in loader.world_root.find_children("*", "MeshInstance3D", true, false):
				if node.mesh == null or not node.mesh.has_meta(&"rl_isle_visual"):
					continue
				var id: String = node.mesh.get_meta(&"rl_isle_visual")
				expect(held.has(node.mesh), "preload shares " + id)
				if node.has_meta("static_batch"):
					var batch: MultiMeshInstance3D = node.get_meta("static_batch")
					expect(batch.multimesh.mesh == node.mesh and batch.visible, "live batch " + id)
				else:
					expect(node.visible, "live placement " + id)
				if id == "V40":
					expect(node.get_parent().mesh.get_meta(&"rl_isle_visual") == "V12", "anchored liana")
				else:
					placements += 1
				if cell in ["landfall/08_10", "landfall/09_10"]:
					expect(id not in ["T12", "T13"], "shop door alignment " + cell)
				if id in ["T09", "T10", "T11", "T12", "T13", "T14"]:
					houses += 1
					expect(matches(distant, id, node.global_position), "distant house " + str(node.get_parent().name))
				elif id.begins_with("V") and int(id.substr(1)) <= 13 and distant.has(node.global_position):
					trees += 1
					expect(matches(distant, id, node.global_position), "distant tree " + id + " in " + cell)
				seen[id] = true
			expect(placements > 0 and placements == loader.load_phases.isleVisuals, "placements " + cell)
		loader.unload_world()
		loader.free()
		await process_frame
	for index: int in range(1, 41):
		expect(seen.has("V%02d" % index), "vegetation %d" % index)
	for index: int in [9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 22, 23]:
		expect(seen.has("T%02d" % index), "settlement %d" % index)
	expect(houses == 68 and trees > 0, "skyline matches %d houses and %d tall trees" % [houses, trees])
	if can_cook:
		expect(restored > 0, "checked a lazy batch")
	await trail_caches()
	print("ISLE SCENERY ", CELLS.size(), " chunks, ", seen.size(), " models, ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)

func distant_positions(path: String, cell: String) -> Dictionary:
	var result := {}
	for group: Dictionary in skyline.read(path.get_base_dir().path_join("world.glb"), cell.replace("/", "_"), []):
		var poses: PackedVector3Array = group.poses
		for index in range(3, poses.size(), 4):
			if not result.has(poses[index]):
				result[poses[index]] = []
			result[poses[index]].append(group.key)
	return result

func matches(distant: Dictionary, id: String, at: Vector3) -> bool:
	if not source_hash.has(id):
		source_hash[id] = FileAccess.get_sha256(Art.path(id))
	return source_hash[id] in distant.get(at, [])

func physics(scene: Node) -> Dictionary:
	var result := {}
	for node: CollisionShape3D in scene.find_children("*", "CollisionShape3D", true, false):
		result[node] = [node.shape, node.global_transform, node.disabled]
	return result

func check_snapshot(loader: WorldLoader) -> void:
	var snapshot := loader.take_geometry_snapshot()
	expect(snapshot != null, "pristine snapshot")
	if snapshot == null:
		return
	var pristine := snapshot.instantiate()
	for node: MeshInstance3D in pristine.find_children("*", "MeshInstance3D", true, false):
		expect(node.mesh == null or not node.mesh.has_meta(&"rl_isle_visual"), "clean source " + str(node.name))
	for node: MultiMeshInstance3D in pristine.find_children("*", "MultiMeshInstance3D", true, false):
		expect(not node.multimesh.mesh.has_meta(&"rl_isle_visual"), "clean batch " + str(node.name))
	pristine.free()
	var reduced := PreparedPlacements.cook_reduce(snapshot, loader.manifest, loader.manifest.asset_id())
	expect(reduced.has("scene"), "prepared template")
	if reduced.is_empty():
		return
	var copy := WorldLoader.new()
	root.add_child(copy)
	copy.manifest = loader.manifest
	copy.world_root = Lifecycle.instantiate({"status": "hit", "resource": reduced.scene, "entry": {}})
	copy.add_child(copy.world_root)
	copy._resolve_batch_links()
	PreparedPlacements.install(copy.world_root, copy.manifest, {})
	copy._apply_world_distance()
	for handle: PreparedPlacements.Handle in PreparedPlacements.handles(copy.world_root):
		if not handle.mesh().has_meta(&"rl_isle_visual"):
			continue
		var source := handle.restore()
		expect(source != null and source.mesh == handle.batch().multimesh.mesh and not source.visible,
			"lazy source has live foliage")
		restored += 1
		break
	copy.unload_world()
	copy.free()

func trail_caches() -> void:
	var maps := ["barrow_run", "bund_run", "coil_causeway", "drowned_arcades", "harrowcrag",
		"ice_stair", "red_canyon", "resin_road", "resonant_cut"]
	for trail: String in maps:
		var path := "res://../eloria-assets/maps/gauntlets/%s_gauntlet/client/world.json" % trail
		var loader := WorldLoader.new()
		root.add_child(loader)
		loader.load_world(ProjectSettings.globalize_path(path).simplify_path())
		expect(loader.world_root != null and loader.load_phases.get("isleVisuals") == 1,
			"one static reward pile replaced in " + trail)
		if loader.world_root != null:
			var hidden := 0
			var pattern := "Kit_crates_0_*" if trail == "harrowcrag" else "Kit_cache_0_*"
			for pile: MeshInstance3D in loader.world_root.find_children(pattern, "MeshInstance3D", true, false):
				if not pile.visible and not pile.has_meta("static_batch"):
					hidden += 1
			expect(hidden == 1, "no second chest in " + trail)
		loader.unload_world()
		loader.free()
		await process_frame
