extends RefCounted
## Display pass for the continent. The immutable prototype id identifies a
## measured slot even when the importer renames siblings. A whole draw batch,
## its hidden fade/pick sources and any lazy sources must show the same art.
## A blank choice deliberately keeps the original in part of the landscape.
const Art := preload("res://src/world/isle_art.gd")
const MeshPool := preload("res://src/world/external_mesh_pool.gd")
const SLOTS := "res://data/world/isle-scenery.json"
static var _slots: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SLOTS))

## The skyline bake reads the same slots. Townhouse entrances and their
## neighbouring batch members have explicit assignments, so their facades
## match across camera ranges and do not depend on loader traversal order.
static func choice(slot: Dictionary, asset: String, cell: Vector2i, building := "") -> String:
	if slot.has("buildings"):
		return str(slot.buildings.get(asset, {}).get(building, ""))
	var region := asset.get_slice("__chunk_", 0)
	var variants: Array = slot.get(region, slot.get("default", []))
	if variants.is_empty():
		return ""
	var seed_value := cell.x + 2 * cell.y + str(slot.name).hash()
	return str(variants[posmod(seed_value, variants.size())])

static func _chunk(manifest: WorldManifest) -> bool:
	return manifest != null and manifest.asset_id().contains("__chunk_") \
		and manifest.data.has("continentGeography")

static func _cell(asset: String) -> Vector2i:
	var suffix := asset.get_slice("__chunk_", 1)
	return Vector2i(int(suffix.get_slice("_", 0)), int(suffix.get_slice("_", 1)))

## A prepared hit returns from the worker before the map has nodes. Decode
## just this cell's visuals there. The pool retains only weak references.
static func preload_chunk(manifest: WorldManifest) -> Array[Mesh]:
	var held: Array[Mesh] = []
	if not _chunk(manifest):
		return held
	var asset := manifest.asset_id()
	var cell := _cell(asset)
	var wanted := {}
	for uri: String in manifest.data.get("externalMeshes", {}):
		var key := uri.get_file().get_basename()
		if not _slots.has(key):
			continue
		var slot: Dictionary = _slots[key]
		if slot.has("buildings"):
			for candidate: String in slot.buildings.get(asset, {}).values():
				wanted[candidate] = true
			continue
		var id := choice(slot, asset, cell)
		if not id.is_empty():
			wanted[id] = true
		if id == "V12":
			wanted["V40"] = true
	for id: String in wanted:
		held.append(Art.mesh(id))
	return held

## Trail packages have a static pile on the interactive reward tile. The
## server's Cache now supplies the chest and its pick shape. Hide just that
## pile after the pristine snapshot, keeping all other trail dressing.
static func _replace_trail_cache(root: Node, manifest: WorldManifest) -> int:
	if manifest == null or manifest.data.get("gauntlet", {}).get("style", "") != "trail":
		return 0
	var pattern := "Kit_crates_0_*" if manifest.asset_id() == "harrowcrag_gauntlet" else "Kit_cache_0_*"
	for item: Dictionary in manifest.data.get("interactives", []):
		if item.get("kind") != "cache" or item.get("position", []).size() < 3:
			continue
		var tile := Vector2(item.position[0], item.position[2])
		for pile: MeshInstance3D in root.find_children(pattern, "MeshInstance3D", true, false):
			if pile.has_meta("static_batch") or not pile.visible:
				continue
			var point := Vector2(pile.position.x, pile.position.z)
			if point.distance_squared_to(tile) < 0.75 * 0.75:
				# WorldLoader already snapshots and restores node visibility.
				pile.hide()
				return 1
	return 0

static func apply(root: Node, manifest: WorldManifest, snapshot: Array, record: bool) -> int:
	if not _chunk(manifest):
		return _replace_trail_cache(root, manifest)
	var asset := manifest.asset_id()
	var cell := _cell(asset)
	var selected := {}
	var batches := {}
	var changed := 0
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		if not child.has_meta(MeshPool.POOLED_META):
			continue
		var key := str(child.get_meta(MeshPool.POOLED_META))
		if not _slots.has(key):
			continue
		var slot: Dictionary = _slots[key]
		var source := child as MeshInstance3D
		var batch: MultiMeshInstance3D
		if child.has_meta("static_batch"):
			batch = child.get_meta("static_batch") as MultiMeshInstance3D
		var building := str(source.get_parent().name) if slot.has("buildings") else ""
		var group := key if building.is_empty() else building
		if not selected.has(group):
			var id := choice(slot, asset, cell, building)
			selected[group] = null if id.is_empty() else Art.mesh(id)
		var mesh := selected[group] as Mesh
		if mesh == null or source.mesh == null:
			continue
		if record:
			snapshot.append([source, &"mesh", source.mesh])
		source.mesh = mesh
		source.material_override = null
		# Prepared templates carry their old surface as an instance override.
		source.set_surface_override_material(0, null)
		changed += 1
		if batch != null and batch.multimesh != null and not batches.has(batch):
			batches[batch] = true
			# The loader creates private buffers, including on prepared hits.
			# Keep every transform, index and distance class intact.
			if record:
				# PackedScene keeps resources by reference until the save.
				# Don't edit the buffer retained by the pristine snapshot.
				snapshot.append([batch, &"multimesh", batch.multimesh])
				batch.multimesh = batch.multimesh.duplicate(false)
			batch.multimesh.mesh = mesh
			batch.material_override = null
		if mesh.get_meta(&"rl_isle_visual", "") == "V12" and batch == null:
			# The liana's pivot is the branch at the top. Only a free-standing
			# tree can own it, so it can never hang off a hidden batch source.
			var vine := Art.prop("V40")
			vine.position = Vector3(-1.74, 5.3, 3.56)
			source.add_child(vine)
	return changed

## Only the legacy deferred writer needs to put the original slots back.
## Geometry preparation ends before this pass, so its stored mesh never changes.
static func swap(rows: Array) -> void:
	for row: Array in rows:
		var target: Object = row[0]
		if is_instance_valid(target):
			var current: Resource = target.get(row[1])
			target.set(row[1], row[2])
			row[2] = current
