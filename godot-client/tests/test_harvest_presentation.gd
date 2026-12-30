extends SceneTree
## The harvest presentation (owner-approved 2026-10-14): a continent-v2
## package's harvestables entries present each node - its model variant, its
## exact yaw, a pick shaped to its footprint, its grouping, and promoted
## scenery bound to a kit placement already standing in its chunk. No
## harvestable is marked on the maps (owner 2026-11-14). A package from before
## (no harvestablesSchema) presents every node as it always did, except that a
## node whose label's own model is retired stands a variant marked
## `standsAlone`, or the ring when the label has none; the underground's seams
## and pans take the client's own table instead. Runtime nodes
## are painted by the look pass as the identical kit plant beside them is, and
## a region file's foliage.crown_tint tints its tree crowns, faded across the
## old continent's borders.
##
## eloria-assets/maps/continent-v2/_continent_v2/harvest_presentation.py
## writes the package side; its tests are tests/test_harvest_presentation.py
## there.

const REGISTRY := "res://data/world/objects.json"
const SCHEMA := "eloria-harvest-presentation-v1"

var failures := 0
var main: Control

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var previous_look := OS.get_environment(LookProfile.ENABLE_VARIABLE)
	OS.set_environment(LookProfile.ENABLE_VARIABLE, "1")
	var catalog: Dictionary = _json(REGISTRY)
	var adapter := CoordinateAdapter.new({"metresPerTile": 1.0, "serverOrigin": [0.0, 0.0]})
	_check_node_presentation(adapter, catalog)
	_check_retired_label_fallback(adapter, catalog)
	_check_underground_presentation(catalog)
	_check_wall_placement(adapter, catalog)
	_check_promoted_scenery(adapter, catalog)
	_check_look_parity(adapter)
	_check_crown_tint()
	_check_map_presentation_of()
	await _check_main(catalog)
	LookBorders.reload()
	LookProfile.reload_regions()
	OS.set_environment(LookProfile.ENABLE_VARIABLE, previous_look)
	print("harvest presentation tests: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	quit(failures)

# --- one node -----------------------------------------------------------------

func _check_node_presentation(adapter: CoordinateAdapter, catalog: Dictionary) -> void:
	var resources: Dictionary = (catalog.harvestables as Dictionary).resources
	var label := "Sage" if resources.has("Sage") else str(resources.keys()[0])
	# An entry with no presentation stands exactly as before: seeded yaw and
	# scale, a 0.9 m cylinder, its own map marker.
	var plain := _object(adapter, catalog, label, 41)
	var plain_model := plain.get_node_or_null("Model") as Node3D
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var yaw := rng.randf() * TAU
	var scale := rng.randf_range(0.92, 1.08)
	_expect(plain_model != null and is_equal_approx(plain_model.rotation.y, yaw)
		and is_equal_approx(plain_model.scale.x, scale),
		"a node without presentation keeps the yaw and scale its object id seeds")
	_expect(plain.get_node("PickShape").shape is CylinderShape3D
		and is_equal_approx((plain.get_node("PickShape").shape as CylinderShape3D).radius, 0.9),
		"and the 0.9 m pick cylinder")
	_expect(plain.get_node_or_null("MapMarker") == null and not plain.grouped,
		"and no map marker: harvestables are not drawn on the maps (owner 2026-11-14)")

	# A row segment: its yaw is exact, its footprint is its pick, and it stands
	# at scale 1 so butted segments meet.
	var row := _object(adapter, catalog, label, 42,
		{"yaw": 90.0, "footprint": [3.0, 0.9], "grouping": "north-farm", "grouped": true})
	var row_model := row.get_node_or_null("Model") as Node3D
	_expect(row_model != null and is_equal_approx(row_model.rotation.y, deg_to_rad(90.0))
		and row_model.scale.is_equal_approx(Vector3.ONE),
		"a package's yaw is applied exactly and a footprint stands its model at scale 1")
	var pick := row.get_node("PickShape") as CollisionShape3D
	var box := pick.shape as BoxShape3D
	_expect(box != null and is_equal_approx(box.size.x, 3.0) and is_equal_approx(box.size.z, 0.9)
		and box.size.y >= 1.2 and is_equal_approx(pick.rotation.y, deg_to_rad(90.0)),
		"the footprint is picked with a box of its length and width, turned with the row")
	_expect(row.grouped and row.grouping == "north-farm" and row.get_node_or_null("MapMarker") == null,
		"a grouped node has no map marker of its own")
	var thin := _object(adapter, catalog, label, 43, {"footprint": [2.0, 0.2]})
	_expect(is_equal_approx(((thin.get_node("PickShape") as CollisionShape3D).shape as BoxShape3D).size.z,
		MapObject3D.FOOTPRINT_PICK_MINIMUM),
		"a thin footprint is still a target a player can hit")
	_expect(is_equal_approx((thin.get_node("PickShape") as CollisionShape3D).rotation.y,
		(thin.get_node("Model") as Node3D).rotation.y),
		"and without a yaw its box turns with the seeded model")
	var named_only := _object(adapter, catalog, label, 44, {"grouping": "unlisted"})
	_expect(not named_only.grouped and named_only.get_node_or_null("MapMarker") == null,
		"a grouping the package does not list does not group the node, which is unmarked too")

	# Variants: the registry's list for the label, chosen by the package or by
	# the object id, the same on every client. Live models only: a retired one
	# stands nothing of its own.
	var models: Dictionary = (catalog.harvestables as Dictionary).models
	var choices: Array = []
	for model_id: String in ["isle_sage", "sage_clump_b", "isle_olive"]:
		if models.has(model_id) and not bool((models[model_id] as Dictionary).get("retired", false)):
			choices.append(model_id)
	var varied: Dictionary = catalog.duplicate(true)
	(varied.harvestables as Dictionary)["variants"] = {label: choices}
	var stated := _object(adapter, varied, label, 45, {"variant": 1})
	_expect(choices.size() == 3 and stated.model_id == choices[1],
		"a package's variant picks that model from the label's list: " + stated.model_id)
	var wrapped := _object(adapter, varied, label, 46, {"variant": 4.0})
	_expect(wrapped.model_id == choices[1], "a JSON variant past the list wraps round it")
	var seen := {}
	for identity: int in range(100, 130):
		var picked := _object(adapter, varied, label, identity, {"footprint": [1.5, 1.5]})
		_expect(picked.model_id == choices[MapObject3D.variant_index(identity, choices.size())],
			"a laid-out node without a stated variant has its object id pick one (%d)" % identity)
		seen[picked.model_id] = true
		picked.free()
	_expect(seen.size() == choices.size(), "and thirty nodes stand every variant")
	var unlaid := _object(adapter, varied, label, 48)
	_expect(unlaid.model_id == str(resources[label]),
		"a node its package does not lay out keeps the label's own model: " + unlaid.model_id)
	_expect(MapObject3D.variant_index(77, 1) == 0 and MapObject3D.variant_index(77, 3, 5) == 2,
		"one model is always variant 0, and a stated variant is taken modulo the list")
	var ghost: Dictionary = catalog.duplicate(true)
	(ghost.harvestables as Dictionary)["variants"] = {label: ["not_a_model"]}
	var fallback := _object(adapter, ghost, label, 47, {"variant": 0})
	_expect(fallback.model_id == str(resources[label]),
		"a listed variant the registry does not describe falls back to the label's model")

# --- stand-alone and retired models on nodes with no authored layout ------------------------------
# The 2026-10-19 playtest map review, finding 6: such a node stands only a variant
# that stands alone (a clump or a mat reads right at its seeded yaw). A row, hedge,
# seam, bank, strand, drift or pan needs the footprint and yaw a package states, so
# a node of a label with none keeps the retired model's ring and name.

func _check_retired_label_fallback(adapter: CoordinateAdapter, catalog: Dictionary) -> void:
	var harvest: Dictionary = catalog.harvestables
	var models: Dictionary = harvest.models
	var variants: Dictionary = harvest.get("variants", {})
	var alone := {}
	for listed_label: String in variants:
		for model_id: Variant in variants[listed_label]:
			var entry: Dictionary = models.get(str(model_id), {})
			_expect(entry.get("standsAlone") is bool,
				"every listed variant says whether it stands alone: " + str(model_id))
			if bool(entry.get("standsAlone", false)):
				alone[str(model_id)] = true
	for model_id: String in ["reed_clump_a", "reed_clump_b", "reed_clump_c", "watercress_mat_a",
			"watercress_mat_b", "isle_h19_lavender_meadow", "isle_h20_lavender_bankside", "rosemary_clump_a", "rosemary_clump_b"]:
		_expect(alone.has(model_id), "a clump or mat stands alone: " + model_id)
	for shaped: String in ["Bramble", "Hearthroot", "Cotton", "Clay", "Salt", "Kelp", "Shell"]:
		for model_id: Variant in variants.get(shaped, []):
			_expect(not alone.has(str(model_id)),
				"a row, hedge, face, strand, drift or pan does not: " + str(model_id))
	_expect(not alone.has("lavender_clump_b"), "nor the lavender row on its tilled strip")

	# Reed's own model is retired and its clumps all stand alone: the clump the
	# object id picks, at the yaw and scale the object id seeds.
	_expect(bool((models.get(str(harvest.resources.get("Reed", "")), {}) as Dictionary).get("retired", false)),
		"Reed's own model is retired")
	var reeds: Array = (variants.get("Reed", []) as Array).filter(
		func(model_id: Variant) -> bool: return alone.has(str(model_id)))
	var reed := _object(adapter, catalog, "Reed", 4101)
	var reed_model := reed.get_node_or_null("Model") as Node3D
	var rng := RandomNumberGenerator.new()
	rng.seed = 4101
	var yaw := rng.randf() * TAU
	var scale := rng.randf_range(0.92, 1.08)
	_expect(not reeds.is_empty() and reed.model_id == reeds[MapObject3D.variant_index(4101, reeds.size())],
		"an undescribed Reed node stands the reed clump its object id picks: " + reed.model_id)
	_expect(reed_model != null and is_equal_approx(reed_model.rotation.y, yaw)
		and is_equal_approx(reed_model.scale.x, scale) and not reed.get_node("Ring").visible,
		"at its seeded yaw and scale, with no idle ring")
	reed.free()
	# Both meadow and bankside lavender stand alone. A node keeps the same
	# flower on every visit, including when the map supplies no layout.
	var flowers: Array = variants.Lavender
	var visited := {}
	for identity: int in range(4110, 4116):
		var lavender := _object(adapter, catalog, "Lavender", identity)
		_expect(lavender.model_id == flowers[MapObject3D.variant_index(identity, flowers.size())],
			"field lavender %d uses its seeded plant: %s" % [identity, lavender.model_id])
		visited[lavender.model_id] = true
		lavender.free()
	_expect(visited.size() == 2, "the field includes both lavender varieties")

	# Cotton's own model is retired and its only variant is a crop row: no row at
	# a random yaw.
	_expect(bool((models.get(str(harvest.resources.get("Cotton", "")), {}) as Dictionary).get("retired", false)),
		"Cotton's own model is retired")
	var cotton := _object(adapter, catalog, "Cotton", 4102)
	_expect(cotton.model_id.is_empty() and cotton.get_node_or_null("Model") == null,
		"an undescribed Cotton node stands no row: " + cotton.model_id)
	_expect((cotton.get_node("Ring") as MeshInstance3D).visible
		and cotton.label == "Cotton" and not cotton.has_node("ResourceLabel"),
		"unmodelled Cotton keeps its ring and identity without an overhead name")
	cotton.free()
	# The older stand-alone plants retain the retired model's provenance.
	var standalones := {"Bramble": "bramble_bush_a", "Hearthroot": "hearthroot_clump_a",
		"Kelp": "kelp_heap_a", "Shell": "shell_heap_a"}
	for standalone_label: String in standalones:
		var own: Dictionary = models.get(str(harvest.resources.get(standalone_label, "")), {})
		_expect(str(harvest.resources.get(standalone_label, "")) == standalones[standalone_label]
			and bool(own.get("imported", false)) and not bool(own.get("retired", false))
			and not own.has("standsAlone")
			and bool((models.get(str(own.get("replaces", "")), {}) as Dictionary).get("retired", false)),
			"%s answers with its stand-alone model, which is no patch variant" % standalone_label)
		_expect(not (variants.get(standalone_label, []) as Array).has(standalones[standalone_label]),
			"and its patch variants are unchanged: " + standalone_label)
	for mineral: String in ["Coal", "Flint", "Salt", "Quartz", "Clay", "Bog Iron"]:
		var sample := _object(adapter, catalog, mineral, 4102)
		var entry: Dictionary = models[harvest.resources[mineral]]
		_expect(sample.model_id == harvest.resources[mineral] and entry.get("mineralSample", false)
			and sample.has_node("Model") and sample.label == mineral and not sample.has_node("ResourceLabel"),
			mineral + " keeps its ore model and identity without an overhead name")
		sample.free()
	var bramble := _object(adapter, catalog, "Bramble", 4102)
	var bramble_model := bramble.get_node_or_null("Model") as Node3D
	rng.seed = 4102
	var bramble_yaw := rng.randf() * TAU
	var bramble_scale := rng.randf_range(0.92, 1.08)
	_expect(bramble.model_id == "bramble_bush_a" and bramble_model != null
		and is_equal_approx(bramble_model.rotation.y, bramble_yaw)
		and is_equal_approx(bramble_model.scale.x, bramble_scale),
		"an undescribed Bramble node stands the bush at its seeded yaw and scale: " + bramble.model_id)
	_expect(not (bramble.get_node("Ring") as MeshInstance3D).visible,
		"with no idle ring")
	bramble.free()
	# A package yaw still turns it (the coverage pass states one on every node).
	var shell := _object(adapter, catalog, "Shell", 4104, {"yaw": 75.0, "grouping": "beach"})
	var shell_model := shell.get_node_or_null("Model") as Node3D
	_expect(shell.model_id == "shell_heap_a" and shell_model != null
		and is_equal_approx(shell_model.rotation.y, deg_to_rad(75.0)),
		"an undescribed Shell node stands the heap at its package's yaw")
	shell.free()
	# Laid out by its package, the same label stands its hedge where it is told.
	var hedges: Array = variants.get("Bramble", [])
	var hedge := _object(adapter, catalog, "Bramble", 4103,
		{"variant": 1, "yaw": 30.0, "footprint": [2.8, 0.8]})
	var hedge_model := hedge.get_node_or_null("Model") as Node3D
	_expect(hedges.size() > 1 and hedge.model_id == str(hedges[1]) and hedge_model != null
		and is_equal_approx(hedge_model.rotation.y, deg_to_rad(30.0)),
		"a laid-out Bramble node stands its stated hedge at its stated yaw")
	hedge.free()

# --- the underground's seams and pans ----------------------------------------------
# The underground package (landfall_insides) states no harvest presentation. The
# client's own table (underground-scenery.json harvestPresentation) lays out its
# Quartz, Salt, Kelp and Shell seams, pans, strands and drifts (whose labels had
# only a retired model until their stand-alone models of 2026-11-15).

func _check_underground_presentation(catalog: Dictionary) -> void:
	var scenery := preload("res://src/world/underground_scenery.gd")
	var table: Dictionary = scenery.harvest_presentation("landfall_insides")
	_expect(scenery.harvest_presentation("landfall").is_empty(), "no other map takes the underground's table")
	var package := _json("res://../eloria-assets/maps/continent-v2/landfall_insides/client/world.json")
	var harvest: Dictionary = catalog.harvestables
	var variants: Dictionary = harvest.get("variants", {})
	var needed := 0
	var laid := 0
	var stated := 0
	for value: Variant in package.get("harvestables", []):
		var node := value as Dictionary
		var resource := str(node.resource)
		var own: Dictionary = (harvest.models as Dictionary).get(str(harvest.resources.get(resource, "")), {})
		var listed: Array = variants.get(resource, [])
		var alone := listed.any(func(model_id: Variant) -> bool:
			return bool((harvest.models as Dictionary).get(str(model_id), {}).get("standsAlone", false)))
		var hint: Dictionary = table.get(str(int(node.objectId)), {})
		# A vein node (pass 2) is set into its wall: it states its seam, yaw and inset.
		if str(hint.get("placement", "")) == "wall":
			var seams: Array = (harvest.get("wallVariants", {}) as Dictionary).get(resource, [])
			_expect(str(hint.get("resource", "")) == resource and hint.get("variant") is float
				and int(hint.variant) >= 0 and (seams.is_empty() or int(hint.variant) < seams.size())
				and hint.get("yaw") is float and hint.get("inset") is float,
				"underground wall node %d (%s) states its seam, yaw and inset" % [int(node.objectId), resource])
			stated += 1
			continue
		# A label whose own model is retired and whose variants need a stated
		# footprint must be laid out; a label with its own model may be (Flint's
		# seams face the room), and then states a valid variant too.
		var must := bool(own.get("retired", false)) and not listed.is_empty() and not alone
		if not must and hint.is_empty():
			continue
		_expect(str(hint.get("resource", "")) == resource and hint.get("variant") is float
			and int(hint.variant) >= 0 and int(hint.variant) < listed.size() and hint.get("yaw") is float,
			"underground %s node %d states its variant and yaw" % [resource, int(node.objectId)])
		needed += 1 if must else 0
		laid += 1
		stated += 1
	# Since 2026-11-15 Kelp, Shell, Quartz and Salt also answer with a stand-alone
	# model; the table still lays out the shore and seam nodes it always did, and
	# the other labels' nodes still need it.
	_expect(needed >= 7 and laid >= 7 and stated == table.size(),
		"the table lays out the underground's shore and seam nodes and names no other (%d laid out, %d needing it, %d of %d stated)"
		% [laid, needed, stated, table.size()])

# --- wall nodes (pass 2) ----------------------------------------------------------
# One portable mineral serves both a wall and a free-standing deposit. The
# placement determines its position. Older map-specific overrides still work.

func _check_wall_placement(adapter: CoordinateAdapter, catalog: Dictionary) -> void:
	var harvest: Dictionary = catalog.harvestables
	var walls: Dictionary = harvest.get("wallVariants", {})
	for label: Variant in walls:
		for model_id: Variant in walls[label]:
			var entry: Dictionary = (harvest.models as Dictionary).get(str(model_id), {})
			_expect(str(entry.get("label", "")) == str(label) and model_id == harvest.resources[label]
				and entry.get("standsAlone", false) and entry.get("mineralSample", false)
				and not entry.has("placement") and not entry.has("resourcePalette"),
				"%s uses its own painted ore in either placement" % label)
			var deposit := _object(adapter, catalog, label, 66,
				{"placement": "wall", "variant": 2, "yaw": 90.0, "inset": 0.75})
			_expect(deposit.model_id == model_id and deposit.has_node("Model")
				and is_equal_approx(deposit.get_node("PickShape").position.x, -0.75),
				"%s accepts older wall ordinals and moves its pick with the ore" % label)
			deposit.free()
	# the mechanism, on a registry of its own: Coal with one wall seam
	var test_catalog: Dictionary = catalog.duplicate(true)
	var models: Dictionary = test_catalog.harvestables.models
	var own_id := str(test_catalog.harvestables.resources.get("Coal", ""))
	var seam: Dictionary = (models.get(own_id, {}) as Dictionary).duplicate()
	seam["placement"] = "wall"
	seam["standsAlone"] = false
	models["test_coal_wall"] = seam
	test_catalog.harvestables["wallVariants"] = {"Coal": ["test_coal_wall"]}
	var wall := _object(adapter, test_catalog, "Coal", 61,
		{"placement": "wall", "variant": 0.0, "yaw": 90.0, "inset": 0.8})
	var model := wall.get_node_or_null("Model") as Node3D
	_expect(wall.is_wall_placed() and wall.model_id == "test_coal_wall" and model != null
		and model.position.is_equal_approx(Vector3(-0.8, 0, 0))
		and is_equal_approx(model.rotation.y, deg_to_rad(90.0)),
		"a wall node stands its label's wall seam, set back into the face against its facing")
	var pick := wall.get_node("PickShape") as CollisionShape3D
	_expect(is_equal_approx(pick.position.x, -0.8) and is_equal_approx(pick.position.z, 0.0),
		"and is picked where its seam stands")
	var floor_node := _object(adapter, test_catalog, "Coal", 62, {"variant": 0.0, "yaw": 90.0})
	_expect(not floor_node.is_wall_placed() and floor_node.model_id == own_id
		and (floor_node.get_node("Model") as Node3D).position.is_zero_approx(),
		"a node without the wall placement keeps the label's own model on its tile")
	var bare := _object(adapter, catalog, "Toadstool", 63, {"placement": "wall", "variant": 0.0, "yaw": 0.0, "inset": 0.5})
	_expect(bare.is_wall_placed() and not bare.model_id.begins_with("rl_toadstool_wall"),
		"a wall node of a label without wall seams keeps its label's art")
	for node: Node in [wall, floor_node, bare]:
		node.free()

# --- promoted scenery ---------------------------------------------------------

func _check_promoted_scenery(adapter: CoordinateAdapter, catalog: Dictionary) -> void:
	var node := _object(adapter, catalog, "Olive", 106,
		{"bind": {"node": "Authored_landfall_kit_olive_tree_1_017", "chunk": "08_10", "height": 5.2}})
	_expect(node.get_node_or_null("Model") == null and node.bound_node_name == "Authored_landfall_kit_olive_tree_1_017"
		and node.model_id == "bound_Authored_landfall_kit_olive_tree_1_017",
		"promoted scenery stands no model of its own")
	var ring := node.get_node("Ring") as MeshInstance3D
	_expect(not ring.visible, "and keeps its ring hidden until it is harvested")
	node.set_active(true)
	_expect(ring.visible, "the ring still marks the tree being harvested")
	node.set_active(false)
	_expect(is_equal_approx((node.get_node("PickShape").shape as CylinderShape3D).height, 5.2),
		"its own pick stands as tall as the placed tree")
	# The placed tree, hidden by the loader's static batching (its MultiMesh draws it).
	var cell := Node3D.new()
	root.add_child(cell)
	var tree := _kit_tree(cell, "Authored_landfall_kit_olive_tree_1_017", Vector3(30, 0, 40))
	(tree.get_child(0) as MeshInstance3D).visible = false
	var batch := MultiMeshInstance3D.new()
	cell.add_child(batch)
	(tree.get_child(0) as MeshInstance3D).set_meta(WorldLoader.BATCH_META, batch)
	_expect(node.bind_placement(tree) and node.placement_bound(),
		"the pick binds to the placed mesh, batched or not")
	var body := tree.get_node_or_null("MapObjectPickProxy") as StaticBody3D
	_expect(body != null and body.collision_layer == MapObject3D.PICK_LAYER
		and MapObject3D.from_pick_collider(body) == node,
		"and clicking the tree is clicking the node")
	node.release_placement()
	_expect(not node.placement_bound(), "a chunk streaming out lets the binding go")
	cell.free()

# --- look parity ---------------------------------------------------------------

func _check_look_parity(adapter: CoordinateAdapter) -> void:
	var atlas := StandardMaterial3D.new()
	atlas.resource_name = "Material_0"
	atlas.cull_mode = BaseMaterial3D.CULL_DISABLED
	var chunk := Node3D.new()
	chunk.name = "ImportedWorld_parity__chunk_8_10"
	root.add_child(chunk)
	var placed := _mesh(chunk, "kit-olive-tree-1", atlas, Vector3(4, 5, 4), Vector3(10, 0, 10))
	LookFoliage.paint(chunk, "parity")
	# A runtime node whose model is the same kit plant.
	var node := MapObject3D.new()
	root.add_child(node)
	node.configure({"object_id": 9, "kind": EloriaProtocol.MAP_OBJECT_HARVEST, "x": 12, "y": 12,
		"label": "Nothing The Registry Knows", "detail": ""}, adapter, {})
	var model := Node3D.new()
	model.name = "Model"
	node.add_child(model)
	var twin := MeshInstance3D.new()
	twin.name = "kit-olive-tree-1"
	twin.mesh = placed.mesh
	model.add_child(twin)
	var surfaces := LookFoliage.paint_object(node, "parity", node.transform)
	var a := placed.get_surface_override_material(0) as ShaderMaterial
	var b := twin.get_surface_override_material(0) as ShaderMaterial
	_expect(surfaces >= 1 and a != null and b != null and a.shader == b.shader,
		"a runtime node is painted with the shader the kit plant beside it takes")
	var differing := []
	if a != null and b != null:
		for uniform: Dictionary in a.shader.get_shader_uniform_list():
			var key := StringName(uniform.name)
			if key != &"look_seed" and a.get_shader_parameter(key) != b.get_shader_parameter(key):
				differing.append(String(key))
	_expect(differing.is_empty(), "and every parameter but its jitter seed: %s" % [differing])
	_expect(LookSwitch.revert(node) >= 1 and twin.get_surface_override_material(0) == null,
		"switching the look off gives the node its own material back")
	node.free()
	chunk.free()

# --- crown tint ------------------------------------------------------------------

func _check_crown_tint() -> void:
	var problems := LookProfile.define_region("tint_west", {"id": "tint_west", "schema": 1,
		"foliage": {"crown_tint": [0.75, 1.0, 0.625]}})
	_expect(problems.is_empty(), "foliage.crown_tint is a region colour key: %s" % [problems])
	_expect(not LookProfile.define_region("tint_bad", {"id": "tint_bad", "schema": 1,
		"foliage": {"crown_tint": "leafy"}}).is_empty(), "and a malformed one is reported")
	LookProfile.define_region("tint_east", {"id": "tint_east", "schema": 1})
	LookBorders.define({
		"tint_west": [[0, 0], [100, 0], [100, 100], [0, 100]],
		"tint_east": [[100, 0], [100, 100], [200, 100], [200, 0]],
		"tint_far": [[400, 0], [500, 0], [500, 100], [400, 100]],
	})
	var feather := LookProfile.BORDER_FEATHER_METRES
	_expect(LookFoliage.crown_tint_at("tint_west", Vector2(10, 50)) == Color(0.75, 1.0, 0.625),
		"a region's crowns take its tint")
	_expect(LookFoliage.crown_tint_at("tint_west", Vector2(100, 50)) == Color(0.875, 1.0, 0.8125)
		and LookFoliage.crown_tint_at("tint_east", Vector2(100, 50)) == Color(0.875, 1.0, 0.8125),
		"on the border line both sides meet at the mean")
	_expect(LookFoliage.crown_tint_at("tint_east", Vector2(100 + feather + 1, 50)) == Color.WHITE,
		"a feather inside the neighbour is its own")
	_expect(LookFoliage.crown_tints_near("tint_far").is_empty(),
		"a region with no tint and no tinted neighbour works nothing out per crown")
	var atlas := StandardMaterial3D.new()
	atlas.resource_name = "Material_0"
	atlas.cull_mode = BaseMaterial3D.CULL_DISABLED
	var chunk := Node3D.new()
	root.add_child(chunk)
	var oak := _mesh(chunk, "kit-green-oak-1", atlas, Vector3(5, 7, 5), Vector3(10, 0, 50))
	var shrub := _mesh(chunk, "kit-green-shrub-1", atlas.duplicate(), Vector3(2, 2, 2), Vector3(12, 0, 50))
	# The root's frame is its territory's; the meta says where that lies.
	var shifted := _mesh(chunk, "kit-green-oak-2", atlas, Vector3(5, 7, 5), Vector3(0, 0, 50))
	shifted.reparent(Node3D.new())
	var border_chunk := Node3D.new()
	root.add_child(border_chunk)
	border_chunk.set_meta(LookFoliage.CONTINENT_META, Vector2(100, 0))
	var moved := _mesh(border_chunk, "kit-green-oak-3", atlas, Vector3(5, 7, 5), Vector3(0, 0, 50))
	LookFoliage.paint(chunk, "tint_west")
	LookFoliage.paint(border_chunk, "tint_west")
	_expect(_tint_of(oak) == Vector3(0.75, 1.0, 0.625), "a tree crown is painted with the tint")
	_expect(_tint_of(shrub) == Vector3.ONE, "a shrub is not a tree crown and keeps white")
	_expect(_tint_of(moved) == Vector3(0.875, 1.0, 0.8125),
		"a crown is placed by its territory's translation before the border is asked")
	var plain := Node3D.new()
	root.add_child(plain)
	var untinted := _mesh(plain, "kit-green-oak-1", atlas, Vector3(5, 7, 5), Vector3(10, 0, 50))
	LookFoliage.paint(plain, "tint_far")
	_expect(_tint_of(untinted) == Vector3.ONE, "a region that sets none paints its crowns as before")
	shifted.get_parent().free()
	chunk.free()
	border_chunk.free()
	plain.free()

func _tint_of(node: MeshInstance3D) -> Vector3:
	var painted := node.get_surface_override_material(0) as ShaderMaterial
	if painted == null:
		return Vector3(-1, -1, -1)
	var value: Variant = painted.get_shader_parameter(&"look_crown_tint")
	return value if value is Vector3 else Vector3(-1, -1, -1)

# --- the package ---------------------------------------------------------------------

func _check_map_presentation_of() -> void:
	var script: Script = load("res://src/app/main.gd")
	_expect(script != null and script.can_instantiate(), "main.gd compiles")
	if script == null:
		return
	var manifest := _manifest()
	var read: Dictionary = script.call("map_presentation_of", "landfall", manifest.data,
		{"7": {"height": 2.0, "radius": 1.1}})
	var nodes: Dictionary = read.nodes
	_expect(nodes.has(100) and nodes[100].get("grouped", false) and nodes[100].get("yaw") == 90.0,
		"a package entry presents its node, keyed by its object id as an int")
	_expect(not nodes.has(103) or not nodes[103].has("grouped"),
		"a node outside every grouping is not grouped")
	_expect(nodes.has(104) and (nodes[104].bind as Dictionary).node == "Authored_landfall_kit_olive_tree_1_017",
		"and promoted scenery keeps its binding")
	_expect(nodes.has(7) and (nodes[7].pick as Dictionary).radius == 1.1,
		"a lantern map's authored pick is the same presentation, scoped to its map")
	_expect((read.groupings as Array).size() == 1, "the groupings are read")
	var old := manifest.data.duplicate(true)
	old.erase("harvestablesSchema")
	var before: Dictionary = script.call("map_presentation_of", "landfall", old, {})
	_expect((before.nodes as Dictionary).is_empty() and (before.groupings as Array).is_empty(),
		"a package without the schema presents nothing (the older packages' harvestables are other records)")
	# The client's own table (the underground's) presents the nodes a package
	# leaves bare; a node the package presents keeps the package's.
	var authored := {"1201": {"resource": "Quartz", "variant": 0.0, "yaw": 241.054},
		"100": {"variant": 0.0, "yaw": 5.0}, "not an id": {"variant": 1.0}, "1302": "malformed"}
	var bare: Dictionary = script.call("map_presentation_of", "landfall_insides", {}, {}, authored)
	var quartz: Dictionary = (bare.nodes as Dictionary).get(1201, {})
	_expect(quartz.get("variant") == 0.0 and quartz.get("yaw") == 241.054 and not quartz.has("resource"),
		"a client-authored entry presents a node the package leaves bare")
	_expect((bare.nodes as Dictionary).size() == 2, "and nothing malformed is read")
	var mixed: Dictionary = script.call("map_presentation_of", "landfall", manifest.data, {}, authored)
	_expect(mixed.nodes[100].get("yaw") == 90.0 and mixed.nodes[100].get("variant") == 1.0,
		"a node its package presents keeps the package's presentation")

func _manifest() -> WorldManifest:
	var manifest := WorldManifest.new()
	var row := [{"objectId": 100, "id": "m-100", "resource": "Sage", "serverTile": [10, 10],
			"yaw": 90.0, "footprint": [3.0, 0.9], "grouping": "north-farm", "variant": 1.0},
		{"objectId": 101.0, "id": "m-101", "resource": "Sage", "serverTile": [13, 10],
			"yaw": 90.0, "footprint": [3.0, 0.9], "grouping": "north-farm"},
		{"objectId": 102, "id": "m-102", "resource": "Sage", "serverTile": [16, 10],
			"grouping": "north-farm"},
		{"objectId": 103, "id": "m-103", "resource": "Sage", "serverTile": [30, 30]},
		{"objectId": 104, "id": "m-104", "resource": "Olive", "serverTile": [40, 40],
			"bind": {"node": "Authored_landfall_kit_olive_tree_1_017", "assetId": "x", "chunk": "08_10",
				"height": 5.2}}]
	manifest.data = {"asset": {"id": "landfall"},
		"continentGeography": {"translation": [1000.0, 0.0, 2000.0]},
		"harvestablesSchema": SCHEMA, "harvestables": row,
		"harvestGroupings": [{"id": "north-farm", "name": "North Wall farm", "resources": ["Sage"],
			"centre": [13.5, -10.5], "centreTile": [13, 10], "nodeCount": 3,
			"objectIds": [100, 101, 102]}]}
	return manifest

# --- main --------------------------------------------------------------------------------

func _check_main(catalog: Dictionary) -> void:
	root.size = Vector2i(1280, 720)
	main = load("res://src/app/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	var state: Node = root.get_node("AppState")
	root.get_node("Network").set_process(false)
	var chunks := ContinentChunkStream.new()
	main.world_root.add_child(chunks)
	main.world_loader.world_root = chunks
	main._watch_chunk_surfaces()
	_expect(chunks.cell_retiring.is_connected(main._on_chunk_cell_retiring),
		"a chunk streaming out is watched")
	var manifest := _manifest()
	main.world_loader.manifest = manifest
	state.current_map = "landfall"
	var objects := {}
	for entry: Dictionary in manifest.data.harvestables:
		var tile: Array = entry.serverTile
		var identity := int(entry.objectId)
		objects[identity] = {"object_id": identity, "kind": EloriaProtocol.MAP_OBJECT_HARVEST,
			"x": int(tile[0]), "y": int(tile[1]), "label": str(entry.resource), "detail": ""}
	state.map_objects = objects
	# Listed while the map was still loading: built without its presentation.
	main._sync_map_objects()
	var early: MapObject3D = main.map_object_nodes[100]
	_expect(early.presentation.is_empty(), "an object listed before its map binds has no presentation")
	main._bind_map_presentation(manifest)
	main._sync_map_objects()
	await process_frame
	var sage: MapObject3D = main.map_object_nodes[100]
	_expect(sage != early and sage.grouped and is_equal_approx(
		(sage.get_node("Model") as Node3D).rotation.y, deg_to_rad(90.0)),
		"the map's binding builds it again with its package's presentation")
	# Harvestables are found in the world, not read off the map (owner
	# 2026-11-14): neither a grouping nor a single node is marked or named.
	var marks: Array[Dictionary] = main._collect_minimap_marks()
	var harvest := marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("type") == &"harvest" or mark.has("grouping"))
	_expect(harvest.is_empty(), "the maps mark no harvestable (%d harvest marks)" % harvest.size())
	var named := false
	for point: Dictionary in main._collect_map_waypoints():
		named = named or str(point.get("label", "")) == "North Wall farm"
	_expect(not named, "and the full map names no harvest grouping")

	# Promoted scenery binds to its placement as its chunk arrives, lets go as
	# it streams out and binds again when it is back.
	var olive: MapObject3D = main.map_object_nodes[104]
	_expect(olive.get_node_or_null("Model") == null and not olive.placement_bound(),
		"a promoted tree waits for its chunk")
	var cell := Node3D.new()
	cell.name = "Cell_08_10"
	chunks.add_child(cell)
	_kit_tree(cell, "Authored_landfall_kit_olive_tree_1_017", Vector3(40, 0, -40))
	chunks.cells["08_10"] = {"root": cell}
	chunks.cell_ready.emit("08_10", cell)
	# The surface refresh binds on the physics frame after the chunk is ready
	# (main._flush_surface_refresh). Headless, process frames are not locked to
	# physics ticks, so a fixed count of process frames may pass before one.
	await physics_frame
	await process_frame
	_expect(olive.placement_bound(), "and binds to the placed tree when the chunk is ready")
	chunks.cell_retiring.emit("08_10", cell)
	_expect(not olive.placement_bound(), "a retiring chunk takes the binding with it")
	chunks.cell_ready.emit("08_10", cell)
	await physics_frame
	await process_frame
	_expect(olive.placement_bound(), "and it binds again when the chunk is back")
	_check_tapping(state, cell, olive)
	chunks.cells.erase("08_10")

	# A package from before: its nodes are unmarked too.
	var old := WorldManifest.new()
	old.data = {"asset": {"id": "landfall"}, "continentGeography": {"translation": [0.0, 0.0, 0.0]},
		"harvestables": []}
	main._bind_map_presentation(old)
	for raw: Variant in main.map_object_nodes.values():
		(raw as Node).queue_free()
	main.map_object_nodes.clear()
	main._sync_map_objects()
	await process_frame
	marks = main._collect_minimap_marks()
	harvest = marks.filter(func(mark: Dictionary) -> bool:
		return mark.get("type") == &"harvest" or mark.has("grouping"))
	_expect(harvest.is_empty() and main.map_object_nodes.size() == 5,
		"a package without the presentation marks none of its five nodes")
	_expect((main.map_object_nodes[100] as MapObject3D).get_node_or_null("MapMarker") == null,
		"and stands no per-node marker")

	# The lantern island's authored pick shapes are the same presentation,
	# read for their own map only.
	state.map_objects = {}
	main._sync_map_objects()
	main.world_loader.manifest = null
	state.current_map = "cinderbank"
	var island := WorldManifest.new()
	island.data = {"asset": {"id": "cinderbank"}}
	main._bind_map_presentation(island)
	state.map_objects = {7310: {"object_id": 7310, "kind": EloriaProtocol.MAP_OBJECT_HARVEST,
		"x": 60, "y": 70, "label": "Iron Ore", "detail": ""}}
	main._sync_map_objects()
	var seam: MapObject3D = main.map_object_nodes[7310]
	var seam_pick := seam.get_node("PickShape").shape as CylinderShape3D
	_expect(seam.get_node_or_null("Model") == null and seam.model_id == "map_authored_7310"
		and seam_pick != null and is_equal_approx(seam_pick.radius, 1.25)
		and is_equal_approx(seam_pick.height, 1.9),
		"Cinderbank's authored ore seam takes its layout's pick and stands no model")
	state.current_map = "landfall"
	main._bind_map_presentation(island)
	main.map_object_nodes.clear()
	(seam as Node).queue_free()
	main._sync_map_objects()
	var elsewhere: MapObject3D = main.map_object_nodes[7310]
	_expect(elsewhere.model_id != "map_authored_7310" and not elsewhere.presentation.has("pick"),
		"and the same object id on another map does not take it")
	state.map_objects = {}
	main._sync_map_objects()
	await process_frame

# --- helpers --------------------------------------------------------------------------------

func _tree_update(left: int, chunk := "08_10") -> PackedByteArray:
	var body := PackedByteArray([0, 1, 0, 0xc8, 0xaf, EloriaProtocol.MAP_OBJECT_SCENERY, 42, 0, 40, 0])
	body.append_array("Resin".to_utf8_buffer())
	body.append(0)
	var detail := "%s|Authored_tree|cut|%d|Tap tree · Resin\n" % [chunk, left]
	detail += "Hatchet · %d left" % left if left > 0 else "Recovering"
	body.append_array(detail.to_utf8_buffer())
	body.append(0)
	return body

func _check_tapping(state: Node, cell: Node3D, olive: MapObject3D) -> void:
	var tree := _kit_tree(cell, "Authored_tree", Vector3(42, 0, -40))
	var command := EloriaProtocol.ServerMessage.ELORIA_MAP_OBJECTS
	_expect(EloriaProtocol.decode_server(command, _tree_update(5)).type == "invalid",
		"impossible field stock is rejected")
	for chunk in ["12345", "0__10", "-1_01", "10_+2"]:
		_expect(EloriaProtocol.decode_server(command, _tree_update(3, chunk)).type == "invalid",
			"field bindings require a valid chunk id")
	var was_authenticated: bool = state.authenticated
	state.authenticated = true
	state._on_packet(command, _tree_update(3))
	state.authenticated = was_authenticated
	var site: MapObject3D = main.map_object_nodes[45000]
	_expect(site.is_harvestable() and site.placement_bound() and site.get_node_or_null("Model") == null
		and site.get_node_or_null("MapMarker") == null, "the existing tree becomes a harvest target")
	var proxy := tree.get_node("MapObjectPickProxy") as StaticBody3D
	_expect(site.get_node_or_null("PickShape") == null, "no pick remains on the unloaded tile")
	_expect(proxy.get_child(0).shape is CylinderShape3D and MapObject3D.from_pick_collider(proxy) == site,
		"only the trunk catches the click")
	var title := site.get_node("ObjectLabel") as Label3D
	_expect(not title.visible, "no permanent labels in the landscape")
	site.update_label_focus(true)
	_expect(title.visible and title.text.contains("Hatchet · 3 left"), "hover shows the supply and tool")
	var camera: Camera3D = main.gameplay_camera
	var original := camera.global_transform
	camera.global_position = site.global_position + Vector3(0, 6, 12)
	camera.look_at(site.global_position)
	site.update_label_focus(true, camera)
	var scale_factor := MapObject3D.screen_pixels_per_unit(camera) * title.pixel_size
	var above := camera.unproject_position(title.global_position) + title.offset * Vector2(1, -1) * scale_factor
	var centre := camera.unproject_position(site.global_position + Vector3.UP * .6)
	_expect(absf(above.x - centre.x) < 1 and above.y < centre.y,
		"label stays with its own placement in a row of scenery")
	var banner := Rect2(above - Vector2(60, 38), Vector2(120, 76))
	site.update_label_focus(true, camera, [banner])
	var shifted := camera.unproject_position(title.global_position) + title.offset * Vector2(1, -1) * scale_factor
	_expect(not banner.has_point(shifted), "the label moves clear of the player banner")
	camera.global_transform = original
	state._on_packet(command, _tree_update(0))
	_expect(title.text.contains("Recovering") and main.map_object_nodes[45000] == site
		and main.map_object_nodes[104] == olive, "a spent site updates without replacing any map object")
	state._on_packet(command, _tree_update(3))
	_expect(title.text.contains("3 left"), "recovery is visible even under a stationary pointer")
	state.map_objects.erase(45000)
	main._sync_map_objects()

func _object(adapter: CoordinateAdapter, catalog: Dictionary, label: String, object_id: int,
		presentation: Dictionary = {}) -> MapObject3D:
	var node := MapObject3D.new()
	root.add_child(node)
	node.configure({"object_id": object_id, "kind": EloriaProtocol.MAP_OBJECT_HARVEST,
		"x": 10, "y": 10, "label": label, "detail": ""}, adapter, catalog, false, presentation)
	return node

func _kit_tree(parent: Node, node_name: String, at: Vector3) -> Node3D:
	var placement := Node3D.new()
	placement.name = node_name
	placement.position = at
	parent.add_child(placement)
	var trunk := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(4, 5, 4)
	trunk.mesh = box
	placement.add_child(trunk)
	return placement

func _mesh(parent: Node, node_name: String, material: Material, size: Vector3,
		at: Vector3) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var tool := SurfaceTool.new()
	tool.create_from(box, 0)
	var arrays := tool.commit_to_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for index: int in vertices.size():
		vertices[index].y += size.y * 0.5
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node

static func _json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _expect(value: bool, label: String) -> void:
	if value:
		return
	failures += 1
	push_error("FAIL: " + label)
