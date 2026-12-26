extends RefCounted
## Read the existing paint on opaque, single-atlas hand props. A carried bow,
## its drawn version and another player's bow can share one finished material.
const Thorns := preload("res://src/actors/thorned_root_rim.gd")
const FINISH := preload("res://src/actors/equipment_finish.gdshader")
const MAX_CACHED := 144
static var _materials := {}


static func clear() -> void:
	Thorns.clear()
	_materials.clear()


static func apply(root: Node3D, path: String) -> void:
	if path.get_base_dir() != "res://assets/actors/native/equipment":
		return
	var name := path.get_file().get_basename()
	var response := _response(name)
	var blade := _blade(name)
	var pickaxe := name == "pickaxe"
	for child: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if child.mesh == null or child.material_override != null or child.name == "RestString":
			continue
		if name == "thorned_root_shield":
			child.mesh = Thorns.fitted(child.mesh)
		for index in child.mesh.get_surface_count():
			var source := child.get_active_material(index) as StandardMaterial3D
			if not _painted(source):
				continue
			var key := [source.albedo_texture.get_instance_id(), source.albedo_color, response, blade, pickaxe]
			if not _materials.has(key):
				var finish := ShaderMaterial.new()
				finish.resource_name = source.resource_name
				finish.shader = FINISH
				finish.set_shader_parameter("paint", source.albedo_texture)
				finish.set_shader_parameter("dye", source.albedo_color)
				finish.set_shader_parameter("response", response)
				finish.set_shader_parameter("blade", blade)
				finish.set_shader_parameter("pickaxe", pickaxe)
				if _materials.size() >= MAX_CACHED:
					_materials.erase(_materials.keys()[0])
				_materials[key] = finish
			child.set_surface_override_material(index, _materials[key])


# Skip strings, grips, transparent decals and assets with their own PBR finish.
static func _painted(material: StandardMaterial3D) -> bool:
	return material != null and material.albedo_texture != null \
		and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
		and material.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL \
		and material.cull_mode == BaseMaterial3D.CULL_BACK and not material.vertex_color_use_as_albedo \
		and is_equal_approx(material.roughness, .72) and is_zero_approx(material.metallic) \
		and not material.emission_enabled and not material.normal_enabled and not material.ao_enabled \
		and material.metallic_texture == null and material.roughness_texture == null and material.next_pass == null


static func _blade(name: String) -> bool:
	return name in ["militia_arming_sword", "knightly_cavalry_sword", "frontier_cutlass",
		"amberwood_leafblade", "sunmane_steppe_saber", "rondel_dagger", "ring_guard_parrying_dagger",
		"gladius", "heavy_falchion", "swept_hilt_rapier", "knightly_greatsword", "highland_claymore",
		"flamberge_zweihander", "executioners_sword", "arcane_flame_greatblade",
		"segmented_whip_sword", "double_ended_twinblade", "void_glass_greatblade"]


# Steel coverage, gilding, crystal and hot inlay. Calibrated per family.
# The artist's colour and tooling still decide the response at each pixel.
static func _response(name: String) -> Vector4:
	match name:
		"ice_crystal_shield", "arcane_crystal_shield", "crystal_prism_staff", \
		"arcane_crystal_cudgel", "arcane_focus_wand", "arcane_double_staff", "void_glass_greatblade":
			return Vector4(.90, .86, 1.0, 0.0)
		"stormglass_shield_spear", "storm_tuning_fork_spear", "gravity_anchor_weapon", \
		"polarity_war_hammer", "rune_battle_gauntlet", "mariners_trident", "folding_crescent_bow":
			return Vector4(.96, .92, .65, 0.0)
		"arcane_flame_greatblade", "molten_forge_shield", "phoenix_feather_spear":
			return Vector4(.95, .81, 0.0, 1.0)
		"mechanical_lantern_shield", "lantern_flail", "alchemical_hand_cannon", "alchemist_cannon":
			return Vector4(.86, .97, .25, .66)
		"wooden_round_shield", "woodsmans_hatchet", "frontier_barricade_shield", "crossbowmans_pavise", \
		"fighting_quarterstaff", "studded_frontier_club", "amberwood_longbow", "sunmane_recurve_bow", \
		"amberwood_branch_bowblade", "frontier_hand_crossbow", "siege_great_crossbow", "serpent_coil_whip":
			return Vector4(.77, .36, 0.0, 0.0)
		"amberwood_living_bark_shield", "thorned_root_shield", "living_vine_bow":
			return Vector4(.39, .25, .28, 0.0)
		"polished_mirror_shield", "knightly_lion_shield", "engraved_war_chakram", "radiant_sun_disc_chakram":
			return Vector4(1.0, 1.0, .15, 0.0)
	return Vector4(.94, .74, 0.0, 0.0)
