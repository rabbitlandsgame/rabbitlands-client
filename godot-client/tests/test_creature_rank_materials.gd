extends SceneTree
## Exercise the older GLB material layouts with a normal and a promoted
## instance sharing the same underlying meshes.
const RANK := preload("res://src/actors/frontier_rank.gd")
const TIERS := preload("res://src/state/item_instance_tiers.gd")
var registry: Dictionary
var adapter := CoordinateAdapter.new({"walkingHeight": 0.0, "metresPerTile": 1.0})
var failures := 0
var surfaces := 0

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _make(dto: Dictionary, model: Dictionary) -> ReplicatedActor3D:
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	var clips: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(model.animationMap))
	var errors := actor.configure(dto, adapter, model, clips)
	check(errors.is_empty(), str(dto.name) + str(errors))
	return actor

func _inspect(mesh: MeshInstance3D, index: int, name: String, rare: bool) -> void:
	var source := mesh.mesh.surface_get_material(index) as StandardMaterial3D
	var dye := mesh.get_surface_override_material(index) as ShaderMaterial
	check(dye != null and dye.shader == RANK.DYE, name + " rank material")
	if dye == null or source == null:
		return
	surfaces += 1
	var color := TIERS.color("rare" if rare else "magic")
	check(dye.get_shader_parameter("rank_color") == color and dye.get_shader_parameter("rare") == rare,
		name + " item palette")
	check(dye.get_shader_parameter("base_texture") == source.albedo_texture
		and dye.get_shader_parameter("base_color") == source.albedo_color
		and dye.get_shader_parameter("use_vertex_color") == source.vertex_color_use_as_albedo,
		name + " texture and vertex paint")
	check(dye.get_shader_parameter("cull_back_faces") == (source.cull_mode == BaseMaterial3D.CULL_BACK),
		name + " wing culling")
	if source.normal_enabled:
		check(dye.get_shader_parameter("normal_texture") == source.normal_texture
			and is_equal_approx(dye.get_shader_parameter("normal_strength"), source.normal_scale),
			name + " normal detail")
	check(is_equal_approx(dye.get_shader_parameter("roughness"), source.roughness)
		and is_equal_approx(dye.get_shader_parameter("metallic"), source.metallic)
		and is_equal_approx(dye.get_shader_parameter("specular"), source.metallic_specular),
		name + " surface finish")
	if source.metallic_texture != null:
		check(dye.get_shader_parameter("metallic_roughness") == source.metallic_texture
			and source.metallic_texture == source.roughness_texture, name + " packed material map")

func _exercise(ordinary: Dictionary, mini: Dictionary, rare: Dictionary) -> void:
	var key: String = registry.actorTypes[str(ordinary.actor_type)]
	var model: Dictionary = registry.models[key]
	var peer := _make(ordinary, model)
	var actor := _make(mini, model)
	var meshes := actor._native_model.find_children("*", "MeshInstance3D", true, false)
	check(not meshes.is_empty(), key + " loaded")
	for dto: Dictionary in [mini, rare, mini]:
		var gold := dto == rare
		actor.apply_server_state(dto, adapter, true)
		var badge := actor._boss_rank_label
		check((is_instance_valid(badge) and badge.visible) == gold
			and actor._nameplate.text == ordinary.name, key + " rare badge and species")
		if not actor._frontier_creature:
			check(actor._native_model.scale.is_equal_approx(peer._native_model.scale)
				and is_equal_approx(actor.head_height(), peer.head_height()), key + " original proportions")
		for mesh: MeshInstance3D in meshes:
			for i in mesh.mesh.get_surface_count():
				_inspect(mesh, i, key, gold)
	for node: MeshInstance3D in peer._native_model.find_children("*", "MeshInstance3D", true, false):
		for i in node.mesh.get_surface_count():
			check(node.get_surface_override_material(i) == null, key + " unaffected peer")
	actor.set_boss_rank(2)
	for mesh: MeshInstance3D in meshes:
		for i in mesh.mesh.get_surface_count():
			check(mesh.get_surface_override_material(i) == null, key + " named boss uses original art")
	actor.apply_server_state(rare, adapter, true)
	actor.play_action(&"death", true)
	actor._corpse_temporary = true
	actor._death_elapsed = actor._death_duration() + actor.CREATURE_DISSOLVE_DELAY_SECONDS + .25
	actor._update_corpse_pose()
	check(actor._corpse_dissolve != null, key + " dissolve started")
	actor.apply_server_state(ordinary, adapter, true)
	for mesh: MeshInstance3D in meshes:
		for i in mesh.mesh.get_surface_count():
			check(mesh.get_surface_override_material(i) == null, key + " normal next life")
	check(not actor._native_model.has_meta(&"_frontier_paints"), key + " released materials")
	actor.free()
	peer.free()

func _run() -> void:
	registry = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	# Fur, packed PBR, separate equipment, textured and vertex-painted wings.
	for id: int in [685, 205, 649, 723, 718]:
		var key: String = registry.actorTypes[str(id)]
		var dto := {"actor_type": id, "actor_id": id, "name": key.capitalize(), "kind": 5,
			"rotation": 0, "x": 5, "y": 5, "health": 100, "max_health": 100, "scale": 1.25}
		_exercise(dto, dto.merged({"name": "Miniboss " + dto.name, "boss_rank": 1}, true),
			dto.merged({"name": "Rare " + dto.name, "boss_rank": 1}, true))
		await process_frame
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	print("Creature rank surface checks=", surfaces, " failures=", failures)
	quit(1 if failures else 0)
