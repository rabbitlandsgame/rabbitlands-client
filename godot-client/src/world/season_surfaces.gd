extends RefCounted
## Seasonal copies of outdoor scenery materials, independent of appearance mode.
## Original meshes, textures and cached map scenes remain the source of truth.

const META := &"rl_season_surface"
const SOURCE_META := &"rl_season_source"
const STAMP_META := &"rl_season_surfaces_generation"
const INCLUDE := "res://src/world/season_surface.gdshaderinc"
const ISLAND_INCLUDE := "res://src/world/island_season_surface.gdshaderinc"
const RoadGround := preload("res://src/world/road_ground/road_ground.gd")
const STANDARD := "shader_type spatial;\nrender_mode %s;\n#define LOOK_STANDARD_RESTING\n" \
	+ "#include \"res://src/world/look/look_faded_standard.gdshaderinc\"\n"
## Place this after the base's uniforms. Original on WebGL includes the
## paint source but compiles its whole declaration block out.
const TIDE_FALLBACK := """
#ifndef LOOK_GROUND_SHADE_DECLARED
uniform sampler2D look_tide_map : filter_linear, repeat_disable;
uniform vec4 look_tide_bounds = vec4(0.0);
#endif
"""
const ISLAND_VERTEX := """
	rl_position = VERTEX;
	rl_up = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
	// A tree or a tall tower belongs to the climate at its foot. The
	// continent's continuous terrain and deck meshes use each vertex.
	vec3 foot = rl_kind == RL_GROUND || rl_kind == RL_PAVING ? VERTEX : vec3(0.0, rl_height.x, 0.0);
	rl_climate = vec2((MODEL_MATRIX * vec4(foot, 1.0)).y, 0.0);
#ifdef RL_SEABED
	if (rl_season == 0.0 && rl_snow_line.y > 0.0 && rl_climate.x > rl_snow_line.x && look_tide_bounds.z > 0.0) {
		rl_climate.y = rl_bank(look_tide_map, look_tide_bounds, VERTEX.xz);
	}
#endif
"""
const ISLAND_FRAGMENT := """
	float rl_contact = 0.0;
#ifdef LOOK_GROUND_SHADE_DECLARED
	// The island paint already darkened the ground around tree roots and
	// walls. Restore that grounding on the snow that covers the paint.
	if (rl_kind == RL_GROUND && rl_season == 0.0) {
		rl_contact = look_contact(rl_position.xz);
	}
#endif
#ifdef RL_ROAD_COVERAGE
	rl_apply(ALBEDO, ROUGHNESS, METALLIC, RL_ROAD_COVERAGE, rl_contact);
#else
	rl_apply(ALBEDO, ROUGHNESS, METALLIC, 0.0, rl_contact);
#endif
"""
## The first five kinds also belong to the original season_surface.gdshaderinc.
enum Kind { NONE = -1, GROUND, LEAVES, EVERGREEN, SHRUB, ROOF, PAVING, BUILDING, LITTER }
enum Style { DEFAULT, ISLAND, ISLAND_BANK }
const WARM_REGIONS := ["amethyst_barrens", "verdant_stair", "verdant_reach",
	"ssarathi_ruins", "manymouth_delta", "cinder_wastes", "sw_isle"]
const EVERGREEN_WORDS := ["pine", "fir", "spruce", "cedar", "cypress", "palm", "juniper"]
const TREE_WORDS := ["tree", "oak", "maple", "birch", "willow", "beech", "elm", "sapling"]

## Only Landfall's desert and tropical regions keep summer foliage all year.
const WARM_ISLANDS := ["ringholm", "coilmere", "suncoil"]
## Metres above sea level at the first drifts and at deep snow. Shared
## across island boundaries so a change of active map cannot move the line.
const ISLAND_SNOW_LINE := Vector2(18.0, 142.0)
## Warm-coloured kits also grow outside the regions that name them for paint.
const AMBER_WORDS := ["kit-autumn-", "golden-larch", "golden-birch", "russet-oak"]
## Most served roofs share an atlas with their building, down to its doorstep.
const BUILDING_WORDS := ["townhouse", "cottage", "house", "gatehouse", "tower",
	"bastion", "keep", "temple", "hall", "windmill", "hut", "chapel", "treehouse", "lighthouse"]

## Only present for a Landfall territory or a streamed cell of one.
## A zero line inside this profile means explicit, absolute snow cover.
class IslandClimate:
	var line: Vector2
	var bed: Dictionary
	var amber_floor := false

	func _init(snow_line: Vector2, sea_bed := {}) -> void:
		line = snow_line
		bed = sea_bed

static var _season := -1
static var _materials: Dictionary = {} # Weak caches must not keep retired chunks alive.
static var _standard_shaders: Dictionary = {} # A fixed set of culling/fade variants.
static var _shaders: Dictionary = {} # Road programs leave with their last material.
static var _binds := 0

static func set_season(season: Dictionary) -> bool:
	var index := int(season.get("index", -1))
	if index < -1 or index > 3:
		index = -1
	if index == _season:
		return false
	_season = index
	for key: String in _materials.keys():
		var material: ShaderMaterial = (_materials[key] as WeakRef).get_ref() as ShaderMaterial
		if material == null:
			_materials.erase(key)
		else:
			material.set_shader_parameter(&"rl_season", float(index))
	return true

static func current_season() -> int:
	return _season

static func _landfall(manifest: WorldManifest) -> bool:
	return manifest != null and manifest.data.has("continentGeography") \
		and LookProfile.grade_group(LookGround.region_of(manifest)) == "landfall_isles"

static func _warm_island(manifest: WorldManifest) -> bool:
	return manifest != null and LookGround.region_of(manifest) in WARM_ISLANDS and _landfall(manifest)

static func grass_season(manifest: WorldManifest) -> int:
	return -1 if _warm_island(manifest) else _season

static func snow_line(manifest: WorldManifest) -> Vector2:
	if not _landfall(manifest):
		return Vector2.ZERO
	var settings: Dictionary = (manifest.data.get("environment", {}) as Dictionary).get("seasons", {}) as Dictionary
	return Vector2.ZERO if settings.has("snowCover") else ISLAND_SNOW_LINE

static func _island_climate(root: Node, manifest: WorldManifest) -> IslandClimate:
	if not _landfall(manifest):
		return null
	var line := snow_line(manifest)
	var climate := IslandClimate.new(line, LookGround.GroundShade.sea_bed(root, manifest) if line.y > 0.0 else {})
	var paint: Variant = LookProfile.region_value(LookGround.region_of(manifest), "ground", "paint_bare_textures", null)
	climate.amber_floor = paint is Array and "painted_ambergrass" in paint
	return climate

static func snow_cover(manifest: WorldManifest) -> float:
	if manifest == null or not DayNightBinder.drives(manifest):
		return 0.0
	var settings: Dictionary = (manifest.data.get("environment", {}) as Dictionary).get("seasons", {}) as Dictionary
	if settings.has("snowCover"):
		return clampf(float(settings.snowCover), 0.0, 1.0)
	var region := LookGround.region_of(manifest)
	if region in WARM_REGIONS or _warm_island(manifest):
		return 0.0
	return 0.45 if region in ["sunmane_steppe", "spindle_hill", "tollholm"] else 1.0

static func apply(root: Node, manifest: WorldManifest, force := false, targets: Array = []) -> int:
	if root == null or manifest == null or not DayNightBinder.drives(manifest) or _season < 0:
		return 0
	var generation := LookProfile.switch_generation()
	if targets.is_empty() and not force and int(root.get_meta(STAMP_META, -1)) == generation:
		return 0
	_binds += 1
	if _binds % 32 == 0:
		for cache: Dictionary in [_materials, _shaders]:
			for key: String in cache.keys():
				if (cache[key] as WeakRef).get_ref() == null:
					cache.erase(key)
	var changed := 0
	var region := LookGround.region_of(manifest)
	var snow := snow_cover(manifest)
	var warm_island := _warm_island(manifest)
	if warm_island and snow == 0.0:
		return 0
	var foliage := 0.0 if region in WARM_REGIONS or warm_island else 1.0
	var climate := _island_climate(root, manifest)
	var autumn_words := LookProfile.foliage_words(region, "leaf_words") if climate != null else []
	var nodes: Array[Node] = []
	nodes.assign(targets if not targets.is_empty() else root.find_children("*", "MeshInstance3D", true, false))
	if targets.is_empty() and root is MeshInstance3D:
		nodes.push_front(root)
	for node: Node in nodes:
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null:
			continue
		var label := _label(mesh_node, root)
		for surface: int in mesh_node.mesh.get_surface_count():
			var source: Material = mesh_node.get_active_material(surface)
			if source == null or source.has_meta(META):
				continue
			var kind := island_kind(label, source, region) if climate != null else kind_of(label, source, region)
			if kind == Kind.NONE:
				continue
			# Red and gold species have little green even in their sunlit leaves.
			# Use the region's leaf selection in Original as well as painted modes.
			var amber := climate != null and (kind == Kind.LEAVES or kind == Kind.SHRUB) and (
				LookFoliage._named_with(label, AMBER_WORDS) or LookFoliage._named_with(label, autumn_words))
			var seasonal := material_for(source, kind, mesh_node.mesh, snow, foliage, climate, amber)
			if seasonal == null:
				continue
			if mesh_node.material_override != null:
				mesh_node.material_override = seasonal
			else:
				mesh_node.set_surface_override_material(surface, seasonal)
			# A hidden batch member needs the same seasonal surface when lifted
			# out for camera fading; the MultiMesh draws it the rest of the time.
			var batch: Variant = mesh_node.get_meta(LookFoliage.BATCH_META) \
				if mesh_node.has_meta(LookFoliage.BATCH_META) else null
			if batch is MultiMeshInstance3D and mesh_node.mesh.get_surface_count() == 1:
				var batch_source: Material = batch.material_override
				if batch_source == null:
					batch_source = source
				if not batch_source.has_meta(META):
					batch.material_override = material_for(batch_source, kind, mesh_node.mesh, snow, foliage, climate, amber)
			changed += 1
	if targets.is_empty():
		root.set_meta(STAMP_META, generation)
	return changed

## The backdrop borrows one road-free terrain material for the whole
## territory. Use the same height datum and river field as the near cells.
static func distant_ground(source: Material, mesh: Mesh, cell: Node, manifest: WorldManifest) -> Material:
	var snow := snow_cover(manifest)
	var foliage := 0.0 if _warm_island(manifest) else 1.0
	if snow == 0.0 and foliage == 0.0:
		return source
	var result := material_for(source, Kind.GROUND, mesh, snow, foliage, _island_climate(cell, manifest))
	return result if result != null else source

static func _label(node: Node, root: Node) -> String:
	var label := String(node.name)
	var parent := node.get_parent()
	# Imported kit meshes sometimes keep their species on the parent wrapper.
	for _level: int in range(2):
		if parent == null or parent == root:
			break
		label += " " + String(parent.name)
		parent = parent.get_parent()
	return label.to_lower()

static func kind_of(label: String, source: Material, region := "") -> Kind:
	label = label.to_lower()
	var original := source
	while original != null and original.has_meta(LookProfile.SOURCE_META):
		original = original.get_meta(LookProfile.SOURCE_META) as Material
	var name := original.resource_name.to_lower() if original != null else ""
	if label.contains("water_") or label.contains("scenery_water") or LookGround.water_named(name):
		return Kind.NONE
	if label.contains("terrain_") or label.contains("authoredground_") or label.contains("walk_") \
			or LookGround.is_kit_paving(label, region):
		return Kind.GROUND
	if label.contains("_wood") or name.begins_with("bark_"):
		return Kind.NONE
	if (label.contains("flower") or label.contains("blossom")) \
			and not label.contains("tree") and not label.contains("_canopy"):
		return Kind.NONE
	for word: String in EVERGREEN_WORDS:
		if label.contains(word):
			return Kind.EVERGREEN
	if name in LookProfile.CROWN_MATERIALS or label.contains("_canopy"):
		return Kind.LEAVES
	if label.contains("kit-"):
		for word: String in TREE_WORDS:
			if label.contains(word):
				return Kind.LEAVES
		for word: String in LookProfile.KIT_SHRUB_WORDS:
			if label.contains(word) and not label.contains("raft") and not label.contains("basket"):
				return Kind.SHRUB
	if label.contains("roof") and not label.contains("interior"):
		return Kind.ROOF
	return Kind.NONE

## Landfall kits name roofs, paving, litter and individual species.
static func island_kind(label: String, source: Material, region := "") -> Kind:
	label = label.to_lower()
	var original := RoadGround._source_of(source)
	var name := original.resource_name.to_lower() if original != null else ""
	if label.contains("water_") or label.contains("scenery_water") or LookGround.water_named(name):
		return Kind.NONE
	if label.contains("terrain_") or label.begins_with("walk_terrain"):
		return Kind.GROUND
	if label.contains("authoredground_"):
		if LookGround.is_cobble(original) and not LookGround.is_kept_patch(original, region):
			return Kind.PAVING
		return Kind.GROUND
	if label.contains("walk_") or LookGround.is_kit_paving(label, region):
		return Kind.PAVING
	if label.contains("_wood") or name.begins_with("bark_"):
		return Kind.NONE
	# Match whole species words. The wrapper can include the region ("pinebrow")
	# or a prop such as "firewood", neither of which makes it a conifer.
	var species := label.get_slice(" ", 0) if label.begins_with("kit-") else label
	var parts := species.replace("_", "-").replace(" ", "-").split("-", false)
	if "flower" in parts or "blossom" in parts or "bougainvillea" in parts:
		return Kind.NONE
	if "roof" in parts and not label.contains("interior"):
		return Kind.ROOF
	for word: String in parts:
		if word in LookProfile.KIT_NOT_FOLIAGE_WORDS:
			return Kind.NONE
	for word: String in parts:
		if word in EVERGREEN_WORDS or word in ["olive", "lemon"]:
			return Kind.EVERGREEN
	if name in LookProfile.CROWN_MATERIALS or label.contains("_canopy"):
		return Kind.LEAVES
	if label.contains("kit-"):
		if label.contains("kit-leaf-pile") or label.contains("kit-fallen-leaves"):
			return Kind.LITTER
		for word: String in parts:
			if word in TREE_WORDS or word in ["chestnut", "larch"]:
				return Kind.LEAVES
			if word in LookProfile.KIT_SHRUB_WORDS:
				return Kind.SHRUB
			if word in BUILDING_WORDS:
				return Kind.BUILDING
	return Kind.NONE

static func material_for(source: Material, kind: Kind, mesh: Mesh, snow: float,
		foliage := 1.0, climate: IslandClimate = null, amber := false) -> ShaderMaterial:
	if source == null or mesh == null:
		return null
	if source.has_meta(META):
		return source as ShaderMaterial
	var style := Style.DEFAULT
	var key := "%d:%d:%d:%s:%s" % [source.get_instance_id(), mesh.get_instance_id(), kind, snow, foliage]
	if climate != null:
		style = Style.ISLAND
		if kind == Kind.GROUND:
			amber = climate.amber_floor
		key += ":island:%s:%s" % [amber, climate.line]
		if kind == Kind.GROUND and int(climate.bed.get("channels", 0)) == 2:
			style = Style.ISLAND_BANK
			key += ":%d:%s" % [climate.bed.texture.get_instance_id(), climate.bed.bounds]
	if _materials.has(key):
		var cached := (_materials[key] as WeakRef).get_ref() as ShaderMaterial
		if cached != null:
			return cached
	var result: ShaderMaterial
	var native := source as BaseMaterial3D
	if native != null:
		if not LookFade.reproduces(native):
			return null
		var cull := "cull_disabled" if native.cull_mode == BaseMaterial3D.CULL_DISABLED else "cull_back"
		result = ShaderMaterial.new()
		result.shader = _standard_shader(cull, false, style)
		LookFade.copy_standard_surface(native, result)
		result.set_shader_parameter(&"use_vertex_albedo", native.vertex_color_use_as_albedo)
		result.set_shader_parameter(&"vertex_albedo_srgb", native.vertex_color_is_srgb)
		result.set_shader_parameter(&"alpha_mode", 0 if native.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED \
			else 1 if native.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 2)
		result.set_shader_parameter(&"alpha_scissor_threshold", native.alpha_scissor_threshold)
		result.set_meta(LookFade.FADED_SHADER_META, _standard_shader(cull, true, style))
	elif source is ShaderMaterial:
		var shader_source := source as ShaderMaterial
		if shader_source.shader == null:
			return null
		result = shader_source.duplicate() as ShaderMaterial
		result.shader = _shader(shader_source.shader, style)
		if source.has_meta(LookFade.FADED_SHADER_META):
			result.set_meta(LookFade.FADED_SHADER_META, _shader(source.get_meta(LookFade.FADED_SHADER_META) as Shader, style))
	else:
		return null
	if result.shader == null:
		return null
	result.resource_name = source.resource_name
	result.render_priority = source.render_priority
	result.next_pass = source.next_pass
	result.set_meta(META, true)
	result.set_meta(SOURCE_META, source)
	result.set_meta(LookProfile.SOURCE_META, source)
	var box := mesh.get_aabb()
	var original := source
	while original.has_meta(LookProfile.SOURCE_META):
		original = original.get_meta(LookProfile.SOURCE_META) as Material
	var whole_crown := original.resource_name.to_lower() in LookProfile.CROWN_MATERIALS
	result.set_shader_parameter(&"rl_season", float(_season))
	result.set_shader_parameter(&"rl_kind", int(kind))
	result.set_shader_parameter(&"rl_snow", snow)
	if climate != null:
		result.set_shader_parameter(&"rl_snow_line", climate.line)
		result.set_shader_parameter(&"rl_amber", amber)
		if kind == Kind.GROUND and snow > 0.0 and LookProfile.linear_renderer():
			result.set_shader_parameter(&"rl_snow_paint", LookGround.class_texture("painted_snow"))
		if style == Style.ISLAND_BANK:
			result.set_shader_parameter(&"look_tide_map", climate.bed.texture)
			result.set_shader_parameter(&"look_tide_bounds", climate.bed.bounds)
	result.set_shader_parameter(&"rl_foliage", foliage)
	result.set_shader_parameter(&"rl_mixed_crown", not whole_crown)
	result.set_shader_parameter(&"rl_height", Vector2(box.position.y, maxf(box.size.y, 0.01)))
	result.set_shader_parameter(&"rl_seed", float(posmod(source.resource_name.hash(), 997)) / 997.0)
	_materials[key] = weakref(result)
	return result

static func _standard_shader(cull: String, faded: bool, style: Style) -> Shader:
	var key := ("standard_faded:" if faded else "standard:") + cull + ":" + str(style)
	if not _standard_shaders.has(key):
		var code := STANDARD % cull
		if faded:
			code = code.replace("#define LOOK_STANDARD_RESTING", "")
		_standard_shaders[key] = _wrap(code, style)
	return _standard_shaders[key] as Shader

static func _shader(source: Shader, style: Style) -> Shader:
	if source == null:
		return null
	var key := str(source.get_instance_id()) + ":" + str(style)
	if _shaders.has(key):
		var cached := (_shaders[key] as WeakRef).get_ref() as Shader
		if cached != null:
			return cached
	var result := _wrap(source.code, style)
	if result != null:
		_shaders[key] = weakref(result)
	return result

static func _wrap(original: String, style: Style) -> Shader:
	var code := _expand(original)
	var header_end := code.find(";", maxi(0, code.find("render_mode")))
	if header_end < 0:
		return null
	if style == Style.DEFAULT:
		code = code.insert(header_end + 1, "\n" + FileAccess.get_file_as_string(INCLUDE) + "\n")
		code = _insert_function(code, "vertex", "\nrl_position = VERTEX;\n" \
			+ "rl_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;\n")
		code = _insert_function(code, "fragment", "\nrl_apply(ALBEDO, ROUGHNESS, METALLIC);\n")
	else:
		var prelude := "\n" + FileAccess.get_file_as_string(ISLAND_INCLUDE) + "\n"
		var bank := style == Style.ISLAND_BANK
		if bank:
			prelude += "#define RL_SEABED\n"
		code = code.insert(header_end + 1, prelude)
		# Sample the resting mesh, before the painted crown's wind moves it.
		code = _insert_function(code, "vertex", ISLAND_VERTEX, true, TIDE_FALLBACK if bank else "")
		code = _insert_function(code, "fragment", ISLAND_FRAGMENT)
	if code.is_empty():
		push_warning("seasons: unsupported scenery shader left unchanged")
		return null
	var result := Shader.new()
	result.code = code
	return result

static func _expand(code: String) -> String:
	var pattern := RegEx.create_from_string("(?m)^\\s*#include\\s+\"([^\"]+)\"")
	for _depth: int in range(12):
		var matches := pattern.search_all(code)
		if matches.is_empty():
			return code
		matches.reverse()
		for found: RegExMatch in matches:
			var body := FileAccess.get_file_as_string(found.get_string(1))
			code = code.substr(0, found.get_start()) + body + code.substr(found.get_end())
	return code

static func _insert_function(code: String, function: String, body: String, at_start := false,
		declarations := "") -> String:
	var signature := RegEx.create_from_string("void\\s+" + function + "\\s*\\([^)]*\\)\\s*\\{").search(code)
	if signature == null:
		return code + declarations + "\nvoid " + function + "() {\n" + body + "}\n"
	if at_start:
		return code.insert(signature.get_end(), body).insert(signature.get_start(), declarations)
	# Skip comments as single tokens. Copying the expanded ground shader once
	# per comment made the first seasonal bind expensive on chunks with roads.
	var tokens := RegEx.create_from_string("(?s)/\\*.*?\\*/|//[^\\n]*|[{}]")
	var depth := 1
	for token: RegExMatch in tokens.search_all(code, signature.get_end()):
		if token.get_string() == "{":
			depth += 1
		elif token.get_string() == "}":
			depth -= 1
			if depth == 0:
				return code.insert(token.get_start(), body)
	return ""
