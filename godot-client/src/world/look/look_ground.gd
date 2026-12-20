class_name LookGround
extends RefCounted

const InteriorLight := preload("res://src/world/look/look_interior.gd")
const DescentArt := preload("res://src/world/look/look_descent.gd")
const PracticeArt := preload("res://src/world/look/look_practice.gd")
const TrailArt := preload("res://src/world/look/look_trail.gd")
const GroundShade := preload("res://src/world/look/ground_shade.gd")
const SHADER_CUTOUT := preload("res://src/world/look/painted_ground_cutout.gdshader")
## Look pass layer L2: gives the ground a value hierarchy - pale roads over a
## deeper, richer verge - by swapping its materials for painted ones as each
## region, chunk and neighbour is finished. Does nothing unless
## LookProfile.enabled().
##
## The ground has no per-class materials to retune. Grass and road colour on
## the continent come from four sources, and each gets a painted stand-in that
## keeps its texture, UVs and colour and adds the paint (see
## painted_ground_paint.gdshaderinc):
##
## - Terrain_*: one texture tinted by vertex colour. The exporter paints its
##   worn roads into that vertex colour, so the shader finds them by colour.
## - AuthoredGround_<region>Base: the biome blend. Its shader is copied at run
##   time with the paint spliced onto its albedo, so it follows whatever
##   biome_blend.gdshader becomes; if the splice no longer fits, the blend is
##   left as it is and a warning says so.
## - AuthoredGround_<region>_<patch>: tinted overlays (yards, forecourts, leaf
##   litter), lifted a little, cut to the footprint the exporter wrote into
##   their vertex alpha (which the import never read) with a crisp, broken
##   edge. Pale paving keeps almost all of its geometry, as develop draws it.
## - Walk_*: the worn-road decks, painted as paths whatever their colour and
##   cut at their rim the same way, so a road no longer ends in a hard step
##   along the terrain cells, with a dark edging band beyond it. A road that
##   runs through pale paving is painted darker than the paving, not lighter.
##
## One painted material is made per source material and shared by every mesh
## that used it (the biome blend is already one material per node). A root is
## painted with its region's trims (the `ground` section of its region file,
## LookProfile.ground_value), and its roads
## learn where its pale paving lies from the paving patches' bounds. They go in
## as surface overrides, never into the shared material or the mesh, and only
## after the loader has taken its cache snapshot, so a map cache written with
## the pass on holds the loader's own materials and a client started without
## it reads develop's ground. A batched mesh is skipped: its MultiMesh draws
## the mesh's own material and the ground carries collision, which the batcher
## refuses anyway. Every material made names the one it stands in for
## (LookProfile.SOURCE_META), so LookSwitch can put the loader's own back when
## the player switches the look off.
##
## Continent maps are painted where the loader finishes them, which covers the
## active territory's chunks, every neighbour region and their chunks, on the
## worker or main thread alike. A map outside the continent is painted after
## main has bound it instead, because its scene script (Lantern Reach's among
## them) switches vertex colour on for every material only then.

const SHADER_OPAQUE := preload("res://src/world/look/painted_ground.gdshader")
const SHADER_TWO_SIDED := preload("res://src/world/look/painted_ground_two_sided.gdshader")
const SHADER_OVERLAY := preload("res://src/world/look/painted_ground_overlay.gdshader")
const SHADER_BLEND := preload("res://src/world/look/painted_ground_blend.gdshader")
const SHADER_DECK := preload("res://src/world/look/painted_ground_deck.gdshader")
## The depth pre-passes of SHADER_DECK and SHADER_OVERLAY for the Mobile
## renderer (`mobile_prepass`, `prepass_shader`). Loaded the first time Mobile
## asks for one, never preloaded: the renderer translates a shader as soon as
## it is loaded (and the RenderingDevice renderers start compiling it), and
## Forward+ and Compatibility never draw these.
const DECK_PREPASS_PATH := "res://src/world/look/painted_ground_deck_prepass.gdshader"
const OVERLAY_PREPASS_PATH := "res://src/world/look/painted_ground_overlay_prepass.gdshader"
const RendererFamily := preload("res://src/runtime/renderer_family.gd")

const BIOME_SHADER_PATH := "res://src/world/biome_blend.gdshader"
const CONTINENT_WATER_PATH := "res://src/world/continent_water.gdshader"
## The continent's water with a soft edge where it meets the ground
## (LookProfile.WATER_SHORE_*), which `decode_continent_sea` draws the sea's
## copy with at a quality whose `water_shore` is true.
const SHADER_WATER_SHORE := preload("res://src/world/look/continent_water_shore.gdshader")
const PAINT_INCLUDE := "res://src/world/look/painted_ground_paint.gdshaderinc"
## The line of the biome blend the paint is spliced onto.
const BIOME_ALBEDO_LINE := "ALBEDO = color / total;"
const BIOME_PAINTED_LINE := "if (look_debug > 0) { ALBEDO = vec3(0.0); " \
	+ "EMISSION = look_debug_colour(%s, vec3(1.0), continent_xz); } " \
	+ "else { ALBEDO = look_paint(color / total, %s, vec3(1.0), " \
	+ "continent_xz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz); }"
## The paint weighs the biome by its mean colour at a spot, its layers' mean
## texels (their smallest mips) mixed by the masks, as the other ground
## classes are weighed by their texture's mean. Weighed by each texel instead,
## the verge's depth (chosen by how green the colour is, over a narrow range)
## followed the grain, darkening the greener texels and sparing the browner
## ones, and drew the south gate's field as a camouflage mottle. Spliced in
## before fragment() because it reads the blend's own samplers and tint
## functions; a blend that no longer has them keeps the per-texel reference.
const BIOME_REFERENCE_NAMES := ["region_weights", "secondary_weights", "base_tint_at(",
	"secondary_tint_at(", "base_albedo_3", "secondary_albedo_3", "void fragment()"]
const BIOME_REFERENCE_CALL := "look_biome_reference(region_weights, secondary_weights)"
const BIOME_REFERENCE_FUNCTION := """
// Look pass (layer L2): the blend's mean colour here, for weighing the paint.
vec3 look_biome_mean(int index, bool secondary) {
	if (secondary) {
		if (index == 0) return textureLod(secondary_albedo_0, vec2(0.5), 16.0).rgb;
		if (index == 1) return textureLod(secondary_albedo_1, vec2(0.5), 16.0).rgb;
		if (index == 2) return textureLod(secondary_albedo_2, vec2(0.5), 16.0).rgb;
		return textureLod(secondary_albedo_3, vec2(0.5), 16.0).rgb;
	}
	if (index == 0) return textureLod(base_albedo_0, vec2(0.5), 16.0).rgb;
	if (index == 1) return textureLod(base_albedo_1, vec2(0.5), 16.0).rgb;
	if (index == 2) return textureLod(base_albedo_2, vec2(0.5), 16.0).rgb;
	return textureLod(base_albedo_3, vec2(0.5), 16.0).rgb;
}

vec3 look_biome_reference(vec4 weights, vec4 secondary) {
	vec3 mean = vec3(0.0);
	float total = 0.0;
	for (int index = 0; index < 4; index++) {
		float weight = max(weights[index], 0.0);
		if (weight <= (1.0 / 255.0)) {
			continue;
		}
		vec3 base = look_biome_mean(index, false) * base_tint_at(index);
		vec3 other = look_biome_mean(index, true) * secondary_tint_at(index);
		mean += mix(base, other, clamp(secondary[index], 0.0, 1.0)) * weight;
		total += weight;
	}
	return mean / max(total, 0.00001);
}

"""

## Marks a material this layer made, so painting a root twice is harmless.
const PAINTED_META := &"look_painted_ground"
## Marks the copy of a kit paving deck's mesh that carries a coverage.
const KIT_MESH_META := &"look_kit_paving_mesh"
## Marks a painted material that carries the steep-face rock layer, with the
## region it was painted for (`set_rock_face`); a road composite of one keeps
## it (RoadGround.rebind).
const ROCK_META := &"look_rock_face_region"
## The global shader uniform (project.godot [shader_globals], a float, 1 by
## default) every painted ground material multiplies into its look_rock_metres
## as it draws (painted_ground_paint.gdshaderinc look_rock_repeat): the
## graphics quality's switch for the steep-face rock layer (`apply_quality`).
const ROCK_FACE_GLOBAL := &"rl_rock_face"
## The global shader uniform (project.godot [shader_globals], a float, 1 by
## default) the soft-edged water (SHADER_WATER_SHORE) multiplies its fade and
## foam by: the graphics quality's switch for the water's edge, set with the
## rock face's by `apply_quality`, so seas already painted follow a change.
const WATER_SHORE_GLOBAL := &"rl_water_shore"
## Marks a painted material's Mobile depth pre-pass (`mobile_prepass`).
const PREPASS_META := &"look_mobile_prepass"
## WorldLoader.BATCH_META: the node is hidden and a MultiMesh draws it.
const BATCH_META := &"static_batch"

enum Kind { NONE = -1, TERRAIN = 0, BIOME = 1, PATCH = 2, DECK = 3 }

## Class textures as built by `class_texture`, by name.
static var _class_mutex := Mutex.new()
static var _class_textures: Dictionary = {}
## Where `paint_array` keeps its arrays among them, by their layers' names
## (false: one did not load).
const PAINT_ARRAY_KEY := "__paint_array__:"
static var _biome_mutex := Mutex.new()
static var _biome_tried := false
static var _biome_shader: Shader
static var _biome_uniforms := PackedStringArray()
## `prepass_shader`'s loaded shaders, by path. Paint runs on the loader's
## worker threads too.
static var _prepass_mutex := Mutex.new()
static var _prepass_shaders: Dictionary = {}
## The switch `apply_quality` last gave ROCK_FACE_GLOBAL (the project's
## default, 1, before it first runs).
static var _rock_face_switch := 1.0

## Paints a continent map as the loader finishes it. Interior floors can
## prepare their texture here but wait for their scenery materials at bind.
static func paint_loaded(root: Node, manifest: WorldManifest) -> int:
	if root == null or manifest == null:
		return 0
	if not manifest.data.has("continentGeography"):
		if manifest.asset_id() in InteriorLight.MAPS and LookProfile.enabled_for(root):
			InteriorLight.prepare(root, manifest.asset_id())
		return 0
	# Asked against the root, so a switch that lands while a worker paints it
	# marks it for main to put right (LookProfile.enabled_for).
	if not LookProfile.enabled_for(root):
		return 0
	GroundShade.install(root, manifest)
	decode_continent_sea(root, region_of(manifest))
	# One tint for the whole continent: its rivers run on across the regions'
	# borders (Amberwood's western river crosses four of them).
	decode_inland_water(root)
	return paint(root, region_of(manifest), sun_heading_of(manifest))

## Both painted modes sample the islands' sea bed on all renderers. Make
## a surface override so the loader's material stays intact for Original.
## Full painted on linear renderers also decodes the sea to linear albedo
## at LookProfile.CONTINENT_SEA_VALUE. A region whose sea meets no other's
## may name its own
## (`water.sea_value`, `sea_chroma`, and `sea_tint`, a multiplier on the
## decoded linear colour): sw_isle's lagoon sea read navy-teal where its
## concept paints turquoise. With `water_shore` on a linear renderer the
## copy is drawn by SHADER_WATER_SHORE (`set_water_shore`): the water closes
## over its first decimetres of depth, tinting the bed it covers turquoise
## (LookProfile.WATER_SHORE_CLEAR, WATER_SHORE_SHALLOW), and carries a thin
## broken foam line, so the shoreline no longer zigzags along the terrain's
## 2 m facets; the elevated lakes and rivers on the same cells fade in over a
## few centimetres and carry no foam (LookProfile.WATER_SHORE_INLAND), and
## over steep ground and objects the sea closes within centimetres and lays no
## foam (LookProfile.WATER_SHORE_FOAM_UP). At LOW the water is opaque
## and skips scene depth. A sea painted at LOW keeps that until its chunk
## is painted again, and one painted above LOW follows LOW at once through
## WATER_SHORE_GLOBAL. Returns the surfaces changed.
static func decode_continent_sea(root: Node, region := "") -> int:
	if root == null or not LookProfile.enabled():
		return 0
	var decode := LookProfile.full_painted() and LookProfile.linear_renderer()
	var bed: Dictionary = root.get_meta(GroundShade.SEA_META, {})
	if not decode and bed.is_empty():
		return 0
	var value := float(LookProfile.region_value(region, "water", "sea_value",
		LookProfile.CONTINENT_SEA_VALUE))
	var chroma := float(LookProfile.region_value(region, "water", "sea_chroma",
		LookProfile.CONTINENT_SEA_CHROMA))
	var tint: Color = LookProfile.region_value(region, "water", "sea_tint", Color.WHITE)
	var shore := LookProfile.linear_renderer() and bool(LookProfile.quality_value("water_shore"))
	var changed := 0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface: int in mesh_instance.get_surface_override_material_count():
			var sea := mesh_instance.get_surface_override_material(surface) as ShaderMaterial
			if sea == null or sea.shader == null or sea.has_meta(PAINTED_META) \
					or sea.shader.resource_path != CONTINENT_WATER_PATH:
				continue
			var decoded := sea.duplicate() as ShaderMaterial
			decoded.set_meta(PAINTED_META, true)
			decoded.set_meta(LookProfile.SOURCE_META, sea)
			decoded.set_shader_parameter(&"look_decode_albedo", decode)
			if not bed.is_empty():
				decoded.set_shader_parameter(&"look_sea_bed", bed.texture)
				decoded.set_shader_parameter(&"look_bed_bounds", bed.bounds)
			decoded.set_shader_parameter(&"look_sea_value", value)
			decoded.set_shader_parameter(&"look_sea_chroma", chroma)
			decoded.set_shader_parameter(&"look_sea_tint", Vector3(tint.r, tint.g, tint.b))
			if shore:
				set_water_shore(decoded)
			mesh_instance.set_surface_override_material(surface, decoded)
			changed += 1
	return changed

## Gives a decoded continent sea the soft-edged shader (SHADER_WATER_SHORE)
## and the shore constants, keeping every parameter it had.
static func set_water_shore(sea: ShaderMaterial) -> void:
	var kept := {}
	if sea.shader != null:
		for entry: Dictionary in sea.shader.get_shader_uniform_list():
			var name := StringName(str(entry.get("name", "")))
			var value: Variant = sea.get_shader_parameter(name)
			if value != null:
				kept[name] = value
	sea.shader = SHADER_WATER_SHORE
	# Its fixed place in the transparent pass: after the painted ground's
	# blended copies (`glaze_priority`), before every effect.
	sea.render_priority = LookProfile.WATER_SHORE_PRIORITY
	for name: StringName in kept:
		sea.set_shader_parameter(name, kept[name])
	sea.set_shader_parameter(&"look_shore_depth", LookProfile.WATER_SHORE_DEPTH)
	sea.set_shader_parameter(&"look_shore_wobble", LookProfile.WATER_SHORE_WOBBLE)
	sea.set_shader_parameter(&"look_shore_foam", LookProfile.WATER_SHORE_FOAM)
	var foam := LookProfile.WATER_SHORE_FOAM_COLOUR
	sea.set_shader_parameter(&"look_shore_foam_colour", Vector3(foam.r, foam.g, foam.b))
	sea.set_shader_parameter(&"look_shore_foam_up", LookProfile.WATER_SHORE_FOAM_UP)
	sea.set_shader_parameter(&"look_shore_inland", LookProfile.WATER_SHORE_INLAND)
	sea.set_shader_parameter(&"look_shore_clear", LookProfile.WATER_SHORE_CLEAR)
	sea.set_shader_parameter(&"look_shore_shallow", LookProfile.WATER_SHORE_SHALLOW)

## Linear renderers only (Forward+ and Mobile): the rivers, canals, lakes,
## pools and small seas drawn by a StandardMaterial3D (the continent
## exporter's authored_<river>_water, the tutorial islands' `sea`, a lagoon's
## pool) take a copy whose tint is multiplied by the region's
## `water.inland_tint` (LookProfile.INLAND_WATER_TINT where it has none), as a
## surface override, so the loader's cache keeps its own material. Their
## colours were picked in the compatibility renderer:
## lit as linear albedo in Forward+ and greyed by the grade, Manymouth's cyan
## channels (126, 207, 229) came out milky (149, 180, 183), as pale as the
## painted roads beside them, and Stillglass's pool went slate. Returns the
## surfaces changed.
static func decode_inland_water(root: Node, region := "") -> int:
	if not LookProfile.full_painted() or root == null or not LookProfile.linear_renderer():
		return 0
	var tint: Color = LookProfile.region_value(region, "water", "inland_tint",
		LookProfile.INLAND_WATER_TINT)
	var made := {}
	var changed := 0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null or mesh_instance.material_override != null:
			continue
		for surface: int in mesh_instance.mesh.get_surface_count():
			var source := mesh_instance.get_active_material(surface) as BaseMaterial3D
			if source == null or source.has_meta(PAINTED_META) \
					or not inland_water(String(mesh_instance.name), source):
				continue
			var key := source.get_instance_id()
			if not made.has(key):
				var decoded := source.duplicate() as BaseMaterial3D
				decoded.set_meta(PAINTED_META, true)
				decoded.set_meta(LookProfile.SOURCE_META, source)
				var colour := source.albedo_color
				decoded.albedo_color = Color(colour.r * tint.r, colour.g * tint.g,
					colour.b * tint.b, colour.a)
				made[key] = decoded
			mesh_instance.set_surface_override_material(surface, made[key])
			changed += 1
	return changed

## True when a mesh is inland water drawn by a StandardMaterial3D: its node is
## a Water_ mesh, or its material is named for water or is a map's `sea`
## (never sea foam, nor a sea rock).
static func inland_water(node_name: String, material: BaseMaterial3D) -> bool:
	var material_name := material.resource_name.to_lower()
	if material_name.contains("foam") or material_name.contains("rock"):
		return false
	return node_name.begins_with("Water_") or node_name.begins_with("Scenery_Water") \
		or water_named(material_name)

## True when a material's name says it is water: "water" or "sea" as a word of
## it (water_pool, authored_amberwood_western_river_water, a map's `sea`), not
## inside another word. Crownwater's own materials (authored_crownwater_...,
## crownwater_marble) contain "water": taken for it, every road deck in the
## region was tinted as a river and never painted.
static func water_named(material_name: String) -> bool:
	for word: String in material_name.to_lower().split("_", false):
		if word == "water" or word == "sea":
			return true
	return false

## Paints a map outside the continent once main has bound it and its scene
## script has set its materials up. The two dressed interiors have their
## own floor lighting and never receive a daylight grade.
static func paint_bound(root: Node, manifest: WorldManifest) -> int:
	if root == null or manifest == null:
		return 0
	if manifest.asset_id() in InteriorLight.MAPS:
		return InteriorLight.paint(root, manifest.asset_id()) if LookProfile.enabled_for(root) else 0
	if manifest.data.get("descentFrame") is Dictionary:
		return DescentArt.paint(root) if LookProfile.enabled_for(root) else 0
	if manifest.data.has("practiceGround"):
		if LookProfile.enabled_for(root) and outdoor(manifest):
			return PracticeArt.paint(root, manifest, class_texture)
		return 0
	# Only trails with a plan can paint the road continuously around
	# a shared material boundary. Other gauntlets keep the loader grade.
	if manifest.data.get("gauntlet") is Dictionary:
		if outdoor(manifest) and LookProfile.enabled_for(root):
			LookFoliage.keep_chroma(root, region_of(manifest), [], manifest.data.has("trailGround"))
			return TrailArt.paint(root, manifest, class_texture)
		return 0
	if manifest.data.has("continentGeography") or not outdoor(manifest):
		return 0
	if not LookProfile.enabled_for(root):
		return 0
	decode_water(root, region_of(manifest))
	decode_inland_water(root, region_of(manifest))
	var painted := paint(root, region_of(manifest), sun_heading_of(manifest))
	# The map's signature colours (its file's `props.keep_words`), as the
	# continent's regions have theirs kept where their crowns are painted:
	# after the paint, so only what it left alone is kept.
	LookFoliage.keep_chroma(root, region_of(manifest))
	return painted

## Linear renderers only (Forward+ and Mobile): a sea whose shader's colours
## were picked in the compatibility renderer (named in `region`'s file,
## `water.decode_albedo`, LookProfile.water_decode_value) is told to decode
## them to linear albedo, at that entry's value. Its scene script puts the
## shader on as a material override, which `paint` leaves alone. Returns the
## meshes changed.
static func decode_water(root: Node, region := "") -> int:
	if not LookProfile.full_painted() or root == null or not LookProfile.linear_renderer():
		return 0
	var changed := 0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var water := (node as MeshInstance3D).material_override as ShaderMaterial
		if water == null or water.shader == null:
			continue
		var sea_value := LookProfile.water_decode_value(region, water.shader.resource_path)
		if sea_value <= 0.0:
			continue
		water.set_shader_parameter(&"look_decode_albedo", true)
		water.set_shader_parameter(&"look_sea_value", sea_value)
		changed += 1
	return changed

## Where the manifest's sun stands across the ground: a unit xz vector towards
## it, from its declared `direction` (the way its light travels) or
## `rotationDegrees`, as WorldEnvironmentBinder aims it; zero when it declares
## neither. Only the heading matters, which the hour does not turn
## (DayNightBinder moves the elevation), and every continent region and its
## chunks declare the same one.
static func sun_heading_of(manifest: WorldManifest) -> Vector2:
	var environment: Variant = manifest.data.get("environment") if manifest != null else null
	var sun: Variant = (environment as Dictionary).get("sun") if environment is Dictionary else null
	if sun is not Dictionary:
		return Vector2.ZERO
	var travel := Vector3.ZERO
	var rotation: Variant = (sun as Dictionary).get("rotationDegrees")
	var direction: Variant = (sun as Dictionary).get("direction")
	if rotation is Array and (rotation as Array).size() >= 3:
		var angles := Vector3(float(rotation[0]), float(rotation[1]), float(rotation[2]))
		travel = Basis.from_euler(angles * (PI / 180.0)) * Vector3.FORWARD
	elif direction is Array and (direction as Array).size() >= 3:
		travel = Vector3(float(direction[0]), float(direction[1]), float(direction[2]))
	var across := Vector2(-travel.x, -travel.z)
	return across.normalized() if across.length() > 0.0001 else Vector2.ZERO

## The region a manifest paints as: a continent chunk's own region
## (`<region>__chunk_<x>_<z>`), or the map itself.
static func region_of(manifest: WorldManifest) -> String:
	return manifest.asset_id().get_slice("__chunk_", 0)

## Paints every ground surface under `root`, with `region`'s trims, its
## banks turned towards `sun_heading` (a unit xz vector towards the sun, from
## `sun_heading_of`; zero, every bank shaded alike) spared the slope shade.
## Safe to call again on a root it has already painted.
static func paint(root: Node, region := "", sun_heading := Vector2.ZERO) -> int:
	if not LookProfile.enabled() or root == null:
		return 0
	var ground: Array[MeshInstance3D] = []
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null or mesh_instance.material_override != null \
				or mesh_instance.has_meta(BATCH_META):
			continue
		if kind_of(String(mesh_instance.name)) != Kind.NONE:
			ground.append(mesh_instance)
	var paving := paving_rects(ground, region)
	var areas := material_areas(ground)
	var made: Dictionary = {}
	var surfaces := 0
	for mesh_instance: MeshInstance3D in ground:
		var kind := kind_of(String(mesh_instance.name))
		var kit := kind == Kind.DECK and is_kit_paving(String(mesh_instance.name), region) \
			and feather_kit_paving(mesh_instance)
		for surface: int in mesh_instance.mesh.get_surface_count():
			var source: Material = mesh_instance.get_active_material(surface)
			if source == null or source.has_meta(PAINTED_META):
				continue
			var area: Rect2 = areas.get(source.get_instance_id(), Rect2())
			var key: Variant = "kit_%d" % source.get_instance_id() if kit else source.get_instance_id()
			if not made.has(key):
				made[key] = paint_kit_paving(source, mesh_instance.mesh, surface, region, area) \
					if kit else painted_for(source, kind, mesh_instance.mesh, surface,
						region, paving, area)
				if made[key] is ShaderMaterial:
					(made[key] as ShaderMaterial).set_shader_parameter(&"look_sun_heading",
						sun_heading)
					GroundShade.bind_material(root, made[key])
					mobile_prepass(made[key])
			var painted: Material = made[key]
			if painted == null:
				continue
			mesh_instance.set_surface_override_material(surface, painted)
			surfaces += 1
	var materials := 0
	for value: Variant in made.values():
		if value != null:
			materials += 1
	if surfaces > 0:
		print("look_ground stage=painted root=%s surfaces=%d materials=%d"
			% [root.name, surfaces, materials])
	return surfaces

## Under the Mobile renderer, gives a painted deck or patch (SHADER_DECK,
## SHADER_OVERLAY) the depth pre-pass Forward+ runs for it and Mobile does
## not, as its next pass: a copy of it, uniforms and all, drawn with its
## `prepass_shader` in the opaque pass. Forward+ draws every blended ground
## surface's fully covered fragments into depth before anything blends, so on
## the Four Gates plaza the decks hid the
## cobble patches below them and each deck's edging band, drawn behind its
## plane, failed against the other decks' roads. Mobile draws these surfaces
## in its transparent pass alone, nearest last and writing no depth: a patch
## nearer the camera than a deck's middle painted over the deck, and every
## band that crosses another deck drew a black seam along the junction (stage
## A sign-off, section 8). With the pre-pass the blended pass is the one
## Forward+ draws, against the same depth.
##
## Returns the pre-pass, or null for any other renderer or material. Forward+
## and Compatibility get nothing, so they draw exactly as before. Call it once
## the material's uniforms are final: the copy takes them as they are then
## (only look_sun_heading follows, and the pre-pass draws no paint). Calling it
## again returns the pre-pass already chained. The pre-pass never opens the
## occluder fade's hole: OccluderFade keeps every surface this paints solid
## (LookFade.keeps_solid), so no faded copy of a deck or patch is ever drawn.
static func mobile_prepass(material: Material, rendering_method := "") -> ShaderMaterial:
	var painted := material as ShaderMaterial
	if painted == null:
		return null
	var method := RendererFamily.method() if rendering_method.is_empty() else rendering_method
	if method != RendererFamily.MOBILE:
		return null
	if painted.shader != SHADER_DECK and painted.shader != SHADER_OVERLAY:
		return null
	if painted.next_pass != null and painted.next_pass.has_meta(PREPASS_META):
		return painted.next_pass as ShaderMaterial
	# A glaze (a yard at PATCH_OPACITY, a tinted-down albedo) never reaches
	# the pre-pass threshold anywhere, so Forward+ writes none of its depth:
	# no pre-pass to draw.
	if not reaches_prepass(painted):
		return null
	var shader := prepass_shader(painted.shader)
	if shader == null:
		return null
	var prepass := painted.duplicate() as ShaderMaterial
	for meta: StringName in prepass.get_meta_list():
		prepass.remove_meta(meta)
	prepass.shader = shader
	prepass.next_pass = painted.next_pass
	prepass.set_meta(PREPASS_META, true)
	painted.next_pass = prepass
	return prepass

## The Mobile depth pre-pass shader of a painted ground `shader`
## (painted_ground_deck_prepass for SHADER_DECK, painted_ground_overlay_prepass
## for SHADER_OVERLAY), or null for any other. Loaded on first use, once. On a
## loader worker that first load can wait a frame for the main thread to serve
## a RenderingServer call, as the loader's other shader work can; nothing joins
## a live loader worker (ContinentChunkStream polls), so it never blocks. The
## load runs outside `_prepass_mutex`: main paints too (`paint_bound`), and a
## main thread waiting on that lock for a worker whose load waits on the main
## thread would never wake. Two first loads at once get the one cached Shader.
static func prepass_shader(shader: Shader) -> Shader:
	var path := DECK_PREPASS_PATH if shader == SHADER_DECK \
		else OVERLAY_PREPASS_PATH if shader == SHADER_OVERLAY else ""
	if path.is_empty():
		return null
	_prepass_mutex.lock()
	var found := _prepass_shaders.get(path) as Shader
	_prepass_mutex.unlock()
	if found != null:
		return found
	var loaded := load(path) as Shader
	_prepass_mutex.lock()
	found = _prepass_shaders.get(path) as Shader
	if found == null and loaded != null:
		found = loaded
		_prepass_shaders[path] = found
	_prepass_mutex.unlock()
	return found

## Forward+'s depth pre-pass keeps a blended fragment whose alpha reaches
## this (opaque_prepass_threshold); painted_ground_surface's pre-pass uses it.
const PREPASS_THRESHOLD := 0.99

## True when some fragment of `painted` can reach PREPASS_THRESHOLD: its
## opacity and its tint's alpha, which every fragment's alpha is scaled by,
## reach it together.
static func reaches_prepass(painted: ShaderMaterial) -> bool:
	var opacity: Variant = painted.get_shader_parameter(&"look_opacity")
	var tint: Variant = painted.get_shader_parameter(&"albedo_color")
	var scale := (1.0 if opacity == null else float(opacity)) \
		* (1.0 if not tint is Color else (tint as Color).a)
	return scale >= PREPASS_THRESHOLD

## True when a walk deck is one of `region`'s opaque kit paving pieces
## (`ground.kit_paving`, LookProfile.KIT_PAVING_CHUNK_METRES).
static func is_kit_paving(node_name: String, region: String) -> bool:
	var lowered := node_name.to_lower()
	for word: Variant in LookProfile.kit_paving(region):
		if lowered.contains(str(word)):
			return true
	return false

## Gives a kit paving deck the coverage the exporter gives a road deck
## (`kit_paving_mesh`), as a copy of its mesh made once. The copy draws the
## same under the loader's own opaque material, which reads no vertex colour,
## so switching the look off needs nothing put back. False when the mesh has
## a vertex colour of its own (the piece is no longer what the tool drew).
static func feather_kit_paving(mesh_instance: MeshInstance3D) -> bool:
	var mesh := mesh_instance.mesh
	if mesh.has_meta(KIT_MESH_META):
		return true
	for surface: int in mesh.get_surface_count():
		if (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0:
			return false
	var copy := kit_paving_mesh(mesh)
	copy.set_meta(KIT_MESH_META, true)
	mesh_instance.mesh = copy
	return true

## `mesh` with a coverage in its vertex alpha: 0 at every vertex on its outer
## edge, 1 elsewhere, white throughout. The outer edge is every edge only one
## triangle uses, vertices joined by position first, but two kinds:
## - a T-junction: a strip's round end is a fan whose spokes span two of the
##   strip's rows, so a spoke and the strip's end edges lie along one line with
##   their triangles either side of it;
## - a join: garden_paving.py gave each triangle to the publish chunk
##   (LookProfile.KIT_PAVING_CHUNK_METRES across about the piece's origin) its
##   centroid falls in, so an open edge within KIT_PAVING_JOIN_METRES of the
##   chunk's side whose missing neighbour (its triangle mirrored across it)
##   would centre beyond that side meets the next chunk's piece. A walk's own
##   side, where it crosses the chunk's, is not one.
## Two walks whose sides run together keep both edges: their triangles lie on
## the same side.
static func kit_paving_mesh(mesh: Mesh) -> ArrayMesh:
	var copy := ArrayMesh.new()
	copy.resource_name = mesh.resource_name
	var half := LookProfile.KIT_PAVING_CHUNK_METRES * 0.5
	for surface: int in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null \
			else PackedInt32Array(range(vertices.size()))
		var joined := PackedInt32Array()
		var places := {}
		var positions := PackedVector3Array()
		for vertex: Vector3 in vertices:
			var place := Vector3i((vertex * 1000.0).round())
			if not places.has(place):
				places[place] = positions.size()
				positions.append(vertex)
			joined.append(int(places[place]))
		# Each edge: how many triangles use it, and the centroid of the last.
		var edges := {}
		for start: int in range(0, indices.size() - 2, 3):
			var centroid := (positions[joined[indices[start]]] + positions[joined[indices[start + 1]]]
				+ positions[joined[indices[start + 2]]]) / 3.0
			for corner: int in 3:
				var a := joined[indices[start + corner]]
				var b := joined[indices[start + (corner + 1) % 3]]
				var edge := Vector2i(mini(a, b), maxi(a, b))
				var seen: Array = edges.get(edge, [0, centroid])
				edges[edge] = [int(seen[0]) + 1, centroid]
		var open: Array[Vector2i] = []
		var cells := {}
		for edge: Vector2i in edges:
			if int((edges[edge] as Array)[0]) != 1:
				continue
			open.append(edge)
			var cell := Vector2i(((_xz(positions[edge.x]) + _xz(positions[edge.y])) * 0.25).floor())
			if not cells.has(cell):
				cells[cell] = []
			(cells[cell] as Array).append(edge)
		var inside := {}
		for edge: Vector2i in open:
			var centroid: Vector3 = (edges[edge] as Array)[1]
			var middle := (positions[edge.x] + positions[edge.y]) * 0.5
			if _kit_join(middle, middle * 2.0 - centroid, half):
				inside[edge] = true
				continue
			var spot := _xz(middle)
			var cell := Vector2i((spot * 0.5).floor())
			for step: int in 9:
				for other: Vector2i in cells.get(cell + Vector2i(step % 3 - 1, step / 3 - 1), []):
					if other == edge:
						continue
					var a := _xz(positions[other.x])
					var b := _xz(positions[other.y])
					if Geometry2D.get_closest_point_to_segment(spot, a, b).distance_to(spot) < 0.01 \
							and _side(a, b, centroid) * _side(a, b, (edges[other] as Array)[1]) < 0.0:
						inside[edge] = true
						inside[other] = true
		var outer := {}
		for edge: Vector2i in open:
			if not inside.has(edge):
				outer[edge.x] = true
				outer[edge.y] = true
		var colours := PackedColorArray()
		colours.resize(vertices.size())
		for index: int in vertices.size():
			colours[index] = Color(1, 1, 1, 0.0 if outer.has(joined[index]) else 1.0)
		arrays[Mesh.ARRAY_COLOR] = colours
		copy.add_surface_from_arrays(mesh.surface_get_primitive_type(surface), arrays)
		if mesh is ArrayMesh:
			copy.surface_set_name(surface, (mesh as ArrayMesh).surface_get_name(surface))
		copy.surface_set_material(surface, mesh.surface_get_material(surface))
	return copy

static func _xz(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)

## Which side of the line through `a` and `b` (x, z) `point` lies on.
static func _side(a: Vector2, b: Vector2, point: Vector3) -> float:
	return signf((b.x - a.x) * (point.z - a.y) - (b.y - a.y) * (point.x - a.x))

## True when an open edge at `middle` whose missing neighbour would centre at
## `mirrored` was cut along the side of the chunk `half` metres about the origin.
static func _kit_join(middle: Vector3, mirrored: Vector3, half: float) -> bool:
	var near := LookProfile.KIT_PAVING_JOIN_METRES
	return (absf(absf(middle.x) - half) <= near and absf(mirrored.x) > half) \
		or (absf(absf(middle.z) - half) <= near and absf(mirrored.z) > half)

## The painted stand-in for a kit paving deck's opaque `source`: made blended
## and painted as an authored paving patch is (`painted_for`), then drawn in
## its own texture and colour, as a kept inlay is, and cut along the coverage
## `kit_paving_mesh` gave it at LookProfile.KIT_PAVING_RIM. Painted as paving, Landfall's
## garden walks took its warm paving tint and flagstone and read brown again,
## the dirt garden_paving.py paved them in cream limestone to replace (owner,
## 2026-10-02). Names `source` as the material it stands in for.
static func paint_kit_paving(source: Material, mesh: Mesh, surface: int, region: String,
		area: Rect2) -> Material:
	var standard := source as BaseMaterial3D
	if standard == null or standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return null
	var blended := standard.duplicate() as BaseMaterial3D
	blended.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	var painted := painted_for(blended, Kind.PATCH, mesh, surface, region, PackedVector4Array(), area) \
		as ShaderMaterial
	if painted == null:
		return null
	painted.set_meta(LookProfile.SOURCE_META, source)
	painted.set_shader_parameter(&"look_yard", 0.0)
	painted.set_shader_parameter(&"look_keep", 1.0)
	painted.set_shader_parameter(&"look_keep_tint", Vector3.ONE)
	painted.set_shader_parameter(&"look_keep_chroma", 1.0)
	painted.set_shader_parameter(&"look_surface_tint", Vector3.ONE)
	painted.set_shader_parameter(&"look_class_metres", 0.0)
	painted.set_shader_parameter(&"look_opacity", 1.0)
	painted.set_shader_parameter(&"look_rim", LookProfile.KIT_PAVING_RIM)
	painted.set_shader_parameter(&"look_rim_lobe",
		Vector2(LookProfile.KIT_PAVING_RIM_LOBE.x, LookProfile.RIM_LOBE_METRES))
	painted.set_shader_parameter(&"look_rim_grain", LookProfile.KIT_PAVING_RIM_LOBE.y)
	return painted

## The ground class a mesh belongs to, from the names the continent exporter
## and the island scenes give it.
static func kind_of(node_name: String) -> Kind:
	if node_name.begins_with("Water_") or node_name.begins_with("Scenery_Water"):
		return Kind.NONE
	if node_name.begins_with("Terrain_") or node_name.begins_with("Walk_Terrain"):
		return Kind.TERRAIN
	if node_name.begins_with("AuthoredGround_"):
		return Kind.PATCH
	if node_name.begins_with("Walk_"):
		return Kind.DECK
	return Kind.NONE

## Pale stone paving: an authored patch whose tint is bright and nearly grey
## (LookProfile.PAVING_TINT_VALUE), warm or neutral stone rather than grass,
## snow or granite, and not beach sand (`stone_tint`, `sand_tint`). Roads
## through it go darker than it.
static func is_paving(material: Material) -> bool:
	var standard := material as BaseMaterial3D
	if standard == null or standard.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var tint := standard.albedo_color
	return tint.v >= LookProfile.PAVING_TINT_VALUE \
		and tint.s <= LookProfile.PAVING_TINT_SATURATION \
		and stone_tint(tint) and not sand_tint(tint)

## The preserved paint patches use a neutral tint so their colours come
## from the texture. A leaf bed or a chalk outcrop can pass the stone test
## and incorrectly turn every road inside its bounding box into paving.
static func is_road_paving(material: Material, region: String) -> bool:
	return is_paving(material) and not is_kept_patch(material, region)

## Worn cobble or stone: a patch nearly as grey as paving if not as pale (the
## east gate's forecourt), drawn solid rather than as a glaze
## (LookProfile.COBBLE_TINT); stone by its hue, not grass or snow, and not sand.
static func is_cobble(material: Material) -> bool:
	var standard := material as BaseMaterial3D
	if standard == null or standard.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var tint := standard.albedo_color
	return tint.v >= LookProfile.COBBLE_TINT.x and tint.s <= LookProfile.COBBLE_TINT.y \
		and stone_tint(tint) and not sand_tint(tint)

## True when a patch's tint is warm or neutral stone: its green does not lead
## both its red and blue (a pale grass meadow, #b8eba8, is not paving) and its
## blue does not lead its red (granite, #b3b5bf, a cave's snow or scree, a
## lilac scree scatter are not). LookProfile.STONE_TINT_LEAD.
static func stone_tint(tint: Color) -> bool:
	return tint.g - maxf(tint.r, tint.b) <= LookProfile.STONE_TINT_LEAD.x \
		and tint.b - tint.r <= LookProfile.STONE_TINT_LEAD.y \
		and not LookProfile.green_tint(tint)

## A green meadow or pasture: a blended patch whose tint is green by
## LookProfile.green_tint (the life passes' Grass preset regions, Sunmane's
## pastures, Verdant's lime clearing). Painted as its own colour at
## LookProfile.MEADOW_VALUE and MEADOW_CHROMA, solid inside its coverage, and
## grown with grass (LookGrassBeds reads the same test).
static func is_meadow(material: Material) -> bool:
	var standard := material as BaseMaterial3D
	return standard != null and standard.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
		and LookProfile.green_tint(standard.albedo_color)

## Bare rock: a blended patch in a pale, nearly grey tint that is not stone
## paving or cobble by its hue (LookProfile.ROCK_TINT): Whitehorn's granite
## crags (#b3b5bf), the Amethyst Barrens' lilac scree. Drawn solid in its own
## colour, as develop draws it: as a PATCH_OPACITY yard glaze over the snow
## beneath, Whitehorn's granite read as dirty snow (luminance 166 against
## the snow's 197, develop 135 against 237) and lost its texture.
static func is_rock(material: Material) -> bool:
	var standard := material as BaseMaterial3D
	if standard == null or standard.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var tint := standard.albedo_color
	return tint.v >= LookProfile.ROCK_TINT.x and tint.s <= LookProfile.ROCK_TINT.y \
		and not LookProfile.green_tint(tint) and not sand_tint(tint) \
		and not is_paving(standard) and not is_cobble(standard)

## The render priority of a painted blended copy of a source at
## `source_priority`: shifted by LookProfile.GROUND_GLAZE_PRIORITY_SHIFT, so
## the copies keep their order among themselves, and kept under
## LookProfile.WATER_SHORE_PRIORITY within Godot's range, so the soft-edged sea
## always blends over the ground beneath it rather than failing it by depth.
static func glaze_priority(source_priority: int) -> int:
	return clampi(source_priority + LookProfile.GROUND_GLAZE_PRIORITY_SHIFT,
		Material.RENDER_PRIORITY_MIN, LookProfile.WATER_SHORE_PRIORITY - 1)

## A forest-floor moss patch (LookProfile.FOREST_FLOOR_*): a blended patch
## whose material name contains FOREST_FLOOR_WORD and whose tint is a muted,
## not green earth. Authored at opacity 0.4, it is cut at FOREST_FLOOR_RIM so
## it draws as a dappled floor rather than almost not at all.
static func is_forest_floor(material: Material) -> bool:
	var standard := material as BaseMaterial3D
	if standard == null or standard.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var tint := standard.albedo_color
	return String(standard.resource_name).to_lower().contains(LookProfile.FOREST_FLOOR_WORD) \
		and tint.v <= LookProfile.FOREST_FLOOR_TINT.x and tint.s <= LookProfile.FOREST_FLOOR_TINT.y \
		and not LookProfile.green_tint(tint)

## True when `region`'s file names this blended patch as a decorative inlay
## (`ground.keep_patches`: words contained in its material's name, which the
## continent exporter writes as authored_<region>_<patch id>). It is drawn
## solid in its own colour, at the region's signature chroma, instead of being
## classed by its tint: sw_isle's arrival rosette (a cobalt ring round a gilt
## centre on the limestone plaza) was a yard and a sand glaze by tint, and a
## yard inside pale paving is worn into its cobble, so the rosette at the spawn
## read as a brown stain.
static func is_kept_patch(material: Material, region: String) -> bool:
	var standard := material as BaseMaterial3D
	if standard == null or standard.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var material_name := String(standard.resource_name).to_lower()
	for word: Variant in LookProfile.keep_patches(region):
		if material_name.contains(str(word)):
			return true
	return false

## True when a patch's tint is pale beach sand (LookProfile.SAND_TINT): the
## life passes' sand banks and beaches, #fff5d1. A glaze over the ground
## rather than paving, and no grass grows on it.
static func sand_tint(tint: Color) -> bool:
	return tint.v >= LookProfile.SAND_TINT.x and tint.s >= LookProfile.SAND_TINT.y

## True when a patch's tint is a mid-value warm earth (LookProfile.SOIL_TINT):
## the isles' ploughed fields. It only picks the `soil` class texture; the
## patch is painted as the glaze it was.
static func soil_tint(tint: Color) -> bool:
	return tint.v <= LookProfile.SOIL_TINT.x and tint.s >= LookProfile.SOIL_TINT.y \
		and tint.r - tint.b >= LookProfile.SOIL_TINT.z and not LookProfile.green_tint(tint)

## The continent-space bounds (min x, min z, max x, max z) of the pale paving
## among `ground`, the largest first. Mesh space is the continent frame (see
## painted_ground_surface.gdshaderinc), so a mesh's own AABB is enough and no
## vertex has to be read back.
static func paving_rects(ground: Array[MeshInstance3D], region := "") -> PackedVector4Array:
	var boxes: Array[AABB] = []
	for mesh_instance: MeshInstance3D in ground:
		if kind_of(String(mesh_instance.name)) != Kind.PATCH:
			continue
		var material := mesh_instance.get_active_material(0)
		if material != null and not material.has_meta(PAINTED_META) and is_road_paving(material, region):
			boxes.append(mesh_instance.get_aabb())
	boxes.sort_custom(func(a: AABB, b: AABB) -> bool:
		return a.size.x * a.size.z > b.size.x * b.size.z)
	var rects := PackedVector4Array()
	for box: AABB in boxes.slice(0, LookProfile.PAVING_RECTS_MAX):
		rects.append(Vector4(box.position.x, box.position.z, box.end.x, box.end.z))
	return rects

## Where each source material among `ground` lies: the continent-space
## rectangle (x, z) its meshes cover, by the material's instance id. Mesh
## space is the continent frame, so the meshes' own AABBs are enough. A
## painted material is handed the region borders near this area (LookBorders).
static func material_areas(ground: Array[MeshInstance3D]) -> Dictionary:
	var areas := {}
	for mesh_instance: MeshInstance3D in ground:
		var box := mesh_instance.get_aabb()
		var area := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		for surface: int in mesh_instance.mesh.get_surface_count():
			var source: Material = mesh_instance.get_active_material(surface)
			if source == null:
				continue
			var key := source.get_instance_id()
			areas[key] = (areas[key] as Rect2).merge(area) if areas.has(key) else area
	return areas

## The painted stand-in for `source`, or null when it is not ground this
## layer paints (water, bridge timber, an invisible threshold, a cut-out).
## `region` picks the ground trims; `paving` is where the root's pale paving
## lies, for its roads; `area` is where its meshes lie, for the borders its
## trims fade across (none when empty).
static func painted_for(source: Material, kind: Kind, mesh: Mesh, surface: int,
		region := "", paving := PackedVector4Array(), area := Rect2()) -> Material:
	var has_colour: bool = mesh != null and (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
	return painted_source_for(source, kind, has_colour, region, paving, area)

## Portable road fields retain the authored material and colour contract, but
## have no road mesh. Use the same maintained styling without a dummy mesh.
static func painted_source_for(source: Material, kind: Kind, has_colour: bool,
		region := "", paving := PackedVector4Array(), area := Rect2()) -> Material:
	if source is ShaderMaterial:
		var shader := (source as ShaderMaterial).shader
		if shader != null and shader.resource_path == BIOME_SHADER_PATH:
			return _painted_biome(source as ShaderMaterial, region, area)
		return null
	var standard := source as BaseMaterial3D
	if standard == null or standard.albedo_color.a <= 0.01:
		return null
	var shader: Shader
	var blended := false
	match standard.transparency:
		BaseMaterial3D.TRANSPARENCY_DISABLED:
			if standard.cull_mode == BaseMaterial3D.CULL_BACK:
				shader = SHADER_OPAQUE
			elif standard.cull_mode == BaseMaterial3D.CULL_DISABLED:
				shader = SHADER_TWO_SIDED
		BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS:
			shader = SHADER_DECK if kind == Kind.DECK else SHADER_OVERLAY
			blended = true
		BaseMaterial3D.TRANSPARENCY_ALPHA:
			shader = SHADER_BLEND
			blended = true
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
			if kind == Kind.PATCH:
				shader = SHADER_CUTOUT
				blended = true
	if shader == null:
		return null
	# An opaque deck without vertex colour is a bridge's timber or cobble, not
	# a worn road: it stays a bridge.
	if kind == Kind.DECK and not blended and not standard.vertex_color_use_as_albedo:
		return null
	var painted := ShaderMaterial.new()
	painted.resource_name = standard.resource_name
	painted.set_meta(LookProfile.SOURCE_META, source)
	painted.shader = shader
	# The exporter's fallback terrain sits 6 mm under the authored ground.
	# On Ringholm's steep faces that projects to less than a millimetre,
	# and the dark fallback breaks through as the view rotates. Give just
	# this layer 3 mm more depth at 30 m. The orthographic shadow pass,
	# authored lawns, road fields and the walk surface stay in place.
	if kind == Kind.TERRAIN and not blended and standard.resource_name == "continental_ground":
		painted.set_shader_parameter(&"look_depth_push", 0.0011)
	# A blended copy draws before the soft-edged sea (`glaze_priority`); an
	# opaque one keeps its source's priority.
	painted.render_priority = glaze_priority(standard.render_priority) if blended \
		else standard.render_priority
	painted.next_pass = standard.next_pass
	# A blended painted surface dithers itself out if OccluderFade fades it
	# (layer L3, LookFade); it already carries the dither.
	if blended:
		painted.set_meta(LookFade.FADED_SHADER_META, shader)
	painted.set_shader_parameter(&"albedo_texture", standard.albedo_texture)
	painted.set_shader_parameter(&"albedo_color", standard.albedo_color)
	painted.set_shader_parameter(&"use_vertex_albedo",
		standard.vertex_color_use_as_albedo and has_colour)
	painted.set_shader_parameter(&"vertex_albedo_srgb", standard.vertex_color_is_srgb)
	painted.set_shader_parameter(&"use_vertex_alpha", blended and has_colour
		and kind != Kind.TERRAIN)
	var meadow := kind == Kind.PATCH and is_meadow(standard)
	var kept := kind == Kind.PATCH and not meadow and is_kept_patch(standard, region)
	var rock := kind == Kind.PATCH and not meadow and not kept and is_rock(standard)
	var paved := kind == Kind.PATCH and is_paving(standard) and not kept
	var forest_floor := kind == Kind.PATCH and blended and not meadow and not kept \
		and not rock and not paved and is_forest_floor(standard)
	if LookProfile.grade_group(region) == "landfall_isles" and kind == Kind.PATCH:
		var label := String(standard.resource_name)
		if forest_floor or label.contains("_painted-litter-") or label.contains("_painted-chalk-") \
				or label.contains("_painted-duff-") or label.contains("_painted-meadow-"):
			painted.set_shader_parameter(&"look_natural_cover", true)
	var rim := LookProfile.DECK_RIM
	var rim_lobe := LookProfile.DECK_RIM_LOBE
	var lobe_metres := LookProfile.RIM_LOBE_METRES
	if kind == Kind.PATCH:
		rim = LookProfile.PAVING_RIM if paved \
			else LookProfile.MEADOW_RIM if meadow \
			else LookProfile.FOREST_FLOOR_RIM if forest_floor else LookProfile.PATCH_RIM
		rim_lobe = LookProfile.PAVING_RIM_LOBE if paved \
			else LookProfile.MEADOW_RIM_LOBE if meadow \
			else LookProfile.FOREST_FLOOR_RIM_LOBE if forest_floor else LookProfile.PATCH_RIM_LOBE
		if forest_floor:
			lobe_metres = LookProfile.FOREST_FLOOR_LOBE_METRES
			# On a cliff or a step's riser it gives way to the stone: the
			# exporter scales its coverage by the smoothed slope and the
			# facet's own; what is left of the look's own per-facet cut is
			# LookProfile.FOREST_FLOOR_STEEP (0).
			painted.set_shader_parameter(&"look_rim_steep", LookProfile.FOREST_FLOOR_STEEP)
			# Its moss takes part of the region's grass green (`ground.verge_grass_pull`).
			painted.set_shader_parameter(&"look_grass_yard", LookProfile.FOREST_FLOOR_GRASS)
			painted.set_shader_parameter(&"look_rock_up", LookProfile.ROCK_FACE_UP)
			painted.set_shader_parameter(&"look_rock_wobble", LookProfile.ROCK_FACE_WOBBLE)
	painted.set_shader_parameter(&"look_rim", rim)
	painted.set_shader_parameter(&"look_rim_lobe", Vector2(rim_lobe.x, lobe_metres))
	painted.set_shader_parameter(&"look_rim_grain", rim_lobe.y)
	# A region's class texture for this surface (`ground.class_textures`).
	var slot := class_slot(standard, kind, meadow, kept, rock)
	var chosen: Variant = LookProfile.region_value(region, "ground", "class_textures", {})
	if not slot.is_empty() and chosen is Dictionary and (chosen as Dictionary).has(slot):
		var texture_name := str((chosen as Dictionary)[slot])
		var detail := class_texture(texture_name)
		if detail != null:
			painted.set_shader_parameter(&"look_class_texture", detail)
			painted.set_shader_parameter(&"look_class_metres",
				float((LookProfile.CLASS_TEXTURES[texture_name] as Dictionary)["metres"]))
			painted.set_shader_parameter(&"look_class_hue", LookProfile.CLASS_TEXTURE_HUE)
	# The steep-face rock layer, on opaque terrain and base ground only.
	if takes_rock_face(kind, blended):
		set_rock_face(painted, region)
	var opacity := 1.0
	if meadow:
		opacity = LookProfile.MEADOW_OPACITY
	elif kind == Kind.PATCH and not is_cobble(standard) and not rock and not kept:
		opacity = LookProfile.PATCH_OPACITY
	painted.set_shader_parameter(&"look_opacity", opacity)
	# `ground.paving_tint` names a region's own (sw_isle's limestone courts read
	# near-white, L0.72 s0.20, at the shared one).
	var surface_tint: Color = LookProfile.region_value(region, "ground", "paving_tint",
		LookProfile.PAVING_SURFACE_TINT) if paved else Color.WHITE
	painted.set_shader_parameter(&"look_surface_tint",
		Vector3(surface_tint.r, surface_tint.g, surface_tint.b))
	painted.set_shader_parameter(&"look_rim_noise_metres", LookProfile.RIM_NOISE_METRES)
	# A deck painted as its own colour (deck_path below 1) keeps as little
	# of the road's edging as of its paint.
	var deck_path := deck_path_of(region) if kind == Kind.DECK else 0.0
	painted.set_shader_parameter(&"look_edge_band", LookProfile.EDGE_BAND * deck_path)
	painted.set_shader_parameter(&"look_edge_band_paving",
		LookProfile.EDGE_BAND_PAVING * deck_path)
	painted.set_shader_parameter(&"look_edge_band_from", LookProfile.EDGE_BAND_FROM)
	painted.set_shader_parameter(&"look_edge_band_push", LookProfile.EDGE_BAND_PUSH_METRES)
	painted.set_shader_parameter(&"has_normal_texture",
		standard.normal_enabled and standard.normal_texture != null)
	painted.set_shader_parameter(&"normal_texture", standard.normal_texture)
	painted.set_shader_parameter(&"normal_scale", standard.normal_scale)
	painted.set_shader_parameter(&"roughness_value", standard.roughness)
	painted.set_shader_parameter(&"metallic_value", standard.metallic)
	painted.set_shader_parameter(&"specular_value", standard.metallic_specular)
	painted.set_shader_parameter(&"uv1_scale", standard.uv1_scale)
	painted.set_shader_parameter(&"uv1_offset", standard.uv1_offset)
	# An opaque patch is a base surface the biome blend did not take over:
	# verge, not a yard. So is a kit lawn laid over the terrain in the region's
	# base material (`is_base_lawn`): it is painted exactly as the base beside it.
	var class_kind := kind
	if (kind == Kind.PATCH and not blended) or (kind == Kind.TERRAIN and is_base_lawn(standard)):
		class_kind = Kind.BIOME
	# A road deck finds a road in its own vertex colour only where its region
	# names that colour (`ground.deck_road_colour`); the terrain always does.
	var road_detect := standard.vertex_color_use_as_albedo and has_colour \
		and ((kind == Kind.TERRAIN and class_kind == Kind.TERRAIN)
			or (kind == Kind.DECK and deck_road_of(region) != null))
	_set_paint(painted, class_kind, road_detect,
		region, paving if kind == Kind.DECK or (kind == Kind.PATCH and blended
			and not is_paving(standard) and not meadow and not kept) else PackedVector4Array(), area)
	if meadow:
		# A meadow keeps its own green, at the meadow's value and chroma,
		# rather than the yard glaze: glazed at PATCH_OPACITY and taken for
		# soil where its texture leads red, Sunmane's pastures went khaki with
		# grey-lilac blotches (hue 58 to 43) and Mirrorhold's hub meadow the
		# scree's grey (saturation 0.57 to 0.16).
		painted.set_shader_parameter(&"look_yard", 0.0)
		painted.set_shader_parameter(&"look_keep", 1.0)
		# And the region's grass green, as the verge round it takes it
		# (`ground.verge_grass_pull`).
		painted.set_shader_parameter(&"look_grass_keep", 1.0)
		# `ground.meadow_tint` turns its hue as well (a multiplier on the
		# linear colour, as deck_tint is): sw_isle's lawns kept their own
		# olive at hue 60-64 where its editor and concept draw them 66-75.
		var value := float(_trim(region, "meadow_value", LookProfile.MEADOW_VALUE))
		var meadow_tint: Color = LookProfile.region_value(region, "ground", "meadow_tint", Color.WHITE)
		painted.set_shader_parameter(&"look_keep_tint",
			Vector3(meadow_tint.r, meadow_tint.g, meadow_tint.b) * value)
		painted.set_shader_parameter(&"look_keep_chroma", float(_trim(region, "meadow_chroma",
			LookProfile.MEADOW_CHROMA_FORWARD if LookProfile.linear_renderer()
				else LookProfile.MEADOW_CHROMA)))
	elif kept:
		# A named inlay keeps its own texture and colour, its chroma raised
		# as the region's signature props are (`props.keep_chroma`) so the
		# grade does not grey it.
		painted.set_shader_parameter(&"look_yard", 0.0)
		painted.set_shader_parameter(&"look_keep", 1.0)
		painted.set_shader_parameter(&"look_keep_tint", Vector3.ONE)
		painted.set_shader_parameter(&"look_keep_chroma", float(LookProfile.region_value(region,
			"props", "keep_chroma", LookProfile.KEEP_CHROMA_FORWARD if LookProfile.linear_renderer()
				else LookProfile.KEEP_CHROMA)) if LookProfile.full_painted() else 1.0)
	elif rock:
		# Rock keeps its own texture and colour at its region's rock value.
		painted.set_shader_parameter(&"look_yard", 0.0)
		painted.set_shader_parameter(&"look_keep", 1.0)
		var rock_value := float(_trim(region, "rock_value", LookProfile.ROCK_VALUE))
		painted.set_shader_parameter(&"look_keep_tint", Vector3(rock_value, rock_value, rock_value))
		painted.set_shader_parameter(&"look_keep_chroma", 1.0)
	return painted

## How far a region's vegetated ground is pulled to its grass green
## (`ground.verge_grass_pull`), and the value it is drawn at
## (`verge_grass_value`), as the current look takes them: whole in Painted
## ground, where they were measured, and LookProfile.VERGE_GRASS_FULL of them
## in Full painted, whose grade and grass beds do part of the same work.
static func grass_pull_of(region: String) -> float:
	var pull := clampf(float(_trim(region, "verge_grass_pull", LookProfile.VERGE_GRASS_PULL)), 0.0, 1.0)
	return pull * LookProfile.VERGE_GRASS_FULL.x if LookProfile.full_painted() else pull

static func grass_value_of(region: String) -> float:
	var value := float(_trim(region, "verge_grass_value", LookProfile.VERGE_GRASS_VALUE))
	return 1.0 + (value - 1.0) * LookProfile.VERGE_GRASS_FULL.y if LookProfile.full_painted() else value

## A lawn mesh laid over the terrain in the region's base material: a
## `Walk_Terrain*` mesh (Kind.TERRAIN) whose material is the continent
## exporter's base ground, `authored_<region>Base`. The west gate's cliff
## blocks carry one along their rim (Walk_Terrain_lf_cliff_lawn_wg, in
## continent coordinates under translation-only parents, vertex colours from
## the bake, alpha 255): painted as terrain it would spare its pale drifts the
## verge's trims and look for the road colour, neither of which the base
## beside it does, so it is classed as the base instead.
static func is_base_lawn(material: BaseMaterial3D) -> bool:
	if material == null or material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return false
	var material_name := String(material.resource_name)
	return material_name.begins_with("authored_") and material_name.ends_with("Base")

## How much of a road the region's walk decks are painted as
## (`ground.deck_path`): 1, every deck a road whatever its colour, unless the
## region says its decks are its ground. The tutorial maps' courts and yards
## are Walk_ decks from wall to wall, told apart by their own colours: painted
## as roads they all came out one road-beige (four maps identical frames),
## and a region tint could give each map only one colour (Reedway's cart
## tracks lost in its meadow, Bellwatch's packed road the court's cream,
## Cinderbank's brick and timber the pavers' khaki).
static func deck_path_of(region: String) -> float:
	return clampf(float(LookProfile.region_value(region, "ground", "deck_path", 1.0)),
		0.0, 1.0)

## The class texture slot a painted surface fills (LookProfile.CLASS_TEXTURE_SLOTS),
## or "" for none: a worn walk deck, pale paving, a sand glaze, a green
## meadow, bare rock (`is_rock`; the isles' coastal gravel) or bare soil
## (`soil_tint`; their ploughed fields). A kept patch (a mosaic, a signature
## surface) keeps its own texture.
static func class_slot(material: BaseMaterial3D, kind: Kind, meadow: bool, kept: bool,
		rock := false) -> String:
	if kind == Kind.DECK:
		return "deck"
	if kind != Kind.PATCH or kept:
		return ""
	if meadow:
		return "meadow"
	if rock:
		return "rock"
	if is_paving(material):
		return "paving"
	if sand_tint(material.albedo_color) and not is_cobble(material):
		return "sand"
	if soil_tint(material.albedo_color) and not is_cobble(material):
		return "soil"
	return ""

## Whether a painted surface of `kind` takes the steep-face rock layer
## (LookProfile.ROCK_FACE_TEXTURE): the opaque terrain and an opaque authored
## patch (the base ground the biome blend did not take over). Blended patches
## and walk decks lie over them and keep their own textures.
static func takes_rock_face(kind: Kind, blended: bool) -> bool:
	return not blended and (kind == Kind.TERRAIN or kind == Kind.PATCH)

## The rock face's repeat in metres a material painted for `region` carries
## (look_rock_metres), or 0 where it never draws it: in a region whose
## `ground.rock_face` is 0, or when its texture does not load. The graphics
## quality is not in it: the shader multiplies it by ROCK_FACE_GLOBAL as it
## draws (`apply_quality`), so a material painted at one quality follows the
## next without being visited.
static func rock_face_metres(region: String) -> float:
	if float(LookProfile.region_value(region, "ground", "rock_face", 1.0)) <= 0.0:
		return 0.0
	var entry: Variant = LookProfile.CLASS_TEXTURES.get(LookProfile.ROCK_FACE_TEXTURE)
	var metres := float((entry as Dictionary)["metres"]) if entry is Dictionary else 0.0
	# `ground.rock_face_metres`: the region's own repeat (tall sea cliffs read
	# better at a larger one than low banks).
	return maxf(float(LookProfile.region_value(region, "ground", "rock_face_metres", metres)), 0.0) \
		if metres > 0.0 else 0.0

## The graphics quality's switch for the rock layer: 1 at a quality whose
## `rock_face` is true (MEDIUM, HIGH), 0 where it is false (LOW, or
## ELORIA_LOOK_QUALITY_TRIM rock_face=0 for a measurement).
static func rock_face_switch() -> float:
	return 1.0 if bool(LookProfile.quality_value("rock_face")) else 0.0

## The graphics quality's switch for the water's soft edge: 1 at a quality
## whose `water_shore` is true (MEDIUM, HIGH), 0 where it is false (LOW, or
## ELORIA_LOOK_QUALITY_TRIM water_shore=0 for a measurement).
static func water_shore_switch() -> float:
	return 1.0 if bool(LookProfile.quality_value("water_shore")) else 0.0

## The quality was read or changed (main's _apply_graphics_quality, the
## trailer camera): gives ROCK_FACE_GLOBAL the quality's switch
## (`rock_face_switch`). Every painted ground material, road composites
## included, reads that one value as it draws, so roots already loaded, still
## being painted on a loader worker or waiting to be installed, parked behind
## an interior and prewarmed all follow at once, and nothing walks them. Main
## thread. Returns the switch.
static func apply_quality() -> float:
	_rock_face_switch = rock_face_switch()
	RenderingServer.global_shader_parameter_set(ROCK_FACE_GLOBAL, _rock_face_switch)
	RenderingServer.global_shader_parameter_set(WATER_SHORE_GLOBAL, water_shore_switch())
	return _rock_face_switch

## The rock face's repeat `painted` draws with now: its look_rock_metres times
## the switch `apply_quality` last gave ROCK_FACE_GLOBAL, as the shader's
## look_rock_repeat takes it. 0 where it draws no rock.
static func rock_face_drawn(painted: Material) -> float:
	var shader := painted as ShaderMaterial
	if shader == null:
		return 0.0
	var metres: Variant = shader.get_shader_parameter(&"look_rock_metres")
	return (float(metres) if metres != null else 0.0) * _rock_face_switch

## Gives a painted terrain material the rock layer's texture and constants,
## and marks it (ROCK_META, the region). Off (look_rock_metres 0) where
## `rock_face_metres` is 0; at LOW it keeps its repeat and ROCK_FACE_GLOBAL
## switches it off (`apply_quality`).
static func set_rock_face(painted: ShaderMaterial, region: String) -> void:
	painted.set_meta(ROCK_META, region)
	var detail := class_texture(LookProfile.ROCK_FACE_TEXTURE)
	painted.set_shader_parameter(&"look_rock_texture", detail)
	painted.set_shader_parameter(&"look_rock_metres",
		rock_face_metres(region) if detail != null else 0.0)
	painted.set_shader_parameter(&"look_rock_up", LookProfile.ROCK_FACE_UP)
	painted.set_shader_parameter(&"look_rock_wobble", LookProfile.ROCK_FACE_WOBBLE)
	painted.set_shader_parameter(&"look_rock_hue", LookProfile.ROCK_FACE_HUE)
	painted.set_shader_parameter(&"look_rock_value", LookProfile.ROCK_FACE_VALUE)
	painted.set_shader_parameter(&"look_rock_grain", LookProfile.ROCK_FACE_GRAIN)
	# `ground.rock_face_stone_from`: where the region's stone begins.
	var stone_up := LookProfile.ROCK_FACE_STONE_UP
	var stone_from: Variant = LookProfile.region_value(region, "ground", "rock_face_stone_from", null)
	if stone_from != null:
		stone_up = Vector2(float(stone_from), float(stone_from) - (stone_up.x - stone_up.y))
	painted.set_shader_parameter(&"look_rock_stone_up", stone_up)
	painted.set_shader_parameter(&"look_rock_stone_flat", LookProfile.ROCK_FACE_STONE_FLAT)
	painted.set_shader_parameter(&"look_rock_stone_sheer", LookProfile.ROCK_FACE_STONE_SHEER)
	painted.set_shader_parameter(&"look_rock_sheer", LookProfile.ROCK_FACE_SHEER)
	painted.set_shader_parameter(&"look_riser", LookProfile.GROUND_RISER_UP)
	painted.set_shader_parameter(&"look_rock_moss_hue", LookProfile.ROCK_FACE_MOSS_HUE)
	painted.set_shader_parameter(&"look_rock_broad", LookProfile.ROCK_FACE_BROAD)
	painted.set_shader_parameter(&"look_rock_drift", LookProfile.ROCK_FACE_DRIFT)
	painted.set_shader_parameter(&"look_rock_crack", LookProfile.ROCK_FACE_CRACK)
	painted.set_shader_parameter(&"look_rock_plane", LookProfile.ROCK_FACE_PLANE)
	painted.set_shader_parameter(&"look_rock_bank", LookProfile.ROCK_FACE_BANK)
	# `ground.rock_face_stone_cut` 1: the region's stone is cut at a wandering
	# edge (LookProfile.ROCK_FACE_STONE_CUT); 0, the default, keeps its fade.
	var stone_cut := LookProfile.ROCK_FACE_STONE_CUT
	if float(LookProfile.region_value(region, "ground", "rock_face_stone_cut", 0.0)) <= 0.0:
		stone_cut.x = 0.0
	painted.set_shader_parameter(&"look_rock_stone_cut", stone_cut)
	painted.set_shader_parameter(&"look_steep_side", LookProfile.GROUND_STEEP_SIDE)
	# `ground.rock_face_own`, `rock_face_colour`: stone in a colour of its own
	# (LookProfile.ROCK_FACE_OWN); black: the rock face's own mean colour.
	painted.set_shader_parameter(&"look_rock_own", clampf(float(LookProfile.region_value(region,
		"ground", "rock_face_own", LookProfile.ROCK_FACE_OWN)), 0.0, 1.0))
	var own_colour: Color = LookProfile.region_value(region, "ground", "rock_face_colour", Color.BLACK)
	own_colour = own_colour.srgb_to_linear()
	painted.set_shader_parameter(&"look_rock_own_colour",
		Vector3(own_colour.r, own_colour.g, own_colour.b))

## The default painted grass tiles' repeats in metres, a layer each.
static func grass_metres() -> Vector3:
	return _paint_metres(_paint_layers(LookProfile.GRASS_PAINT_TEXTURES))

## The default painted grass tiles (LookProfile.GRASS_PAINT_TEXTURES) as one
## array texture (`paint_array`).
static func grass_textures() -> Texture2DArray:
	return paint_array(_paint_layers(LookProfile.GRASS_PAINT_TEXTURES))

## One to three tile names as a set's three layers: fewer are repeated in turn.
static func _paint_layers(names: Array) -> Array:
	var layers: Array = []
	for index: int in 3:
		layers.append(str(names[index % names.size()]) if not names.is_empty() else "")
	return layers

## Three layers' repeats in metres.
static func _paint_metres(layers: Array) -> Vector3:
	var metres := Vector3.ZERO
	for index: int in mini(layers.size(), 3):
		var entry: Variant = LookProfile.CLASS_TEXTURES.get(layers[index])
		metres[index] = float((entry as Dictionary)["metres"]) if entry is Dictionary else 0.0
	return metres

## How far a region's ground that is not vegetation goes to a paint set
## (`ground.paint_all`) and the value it is drawn at (`paint_all_value`), as
## the current look takes them (LookProfile.VERGE_GRASS_FULL in Full painted,
## as the grass pull).
static func paint_all_of(region: String) -> float:
	var share := clampf(float(_trim(region, "paint_all", LookProfile.PAINT_ALL)), 0.0, 1.0)
	return share * LookProfile.VERGE_GRASS_FULL.x if LookProfile.full_painted() else share

static func paint_all_value_of(region: String) -> float:
	var value := float(_trim(region, "paint_all_value", LookProfile.PAINT_ALL_VALUE))
	return 1.0 + (value - 1.0) * LookProfile.VERGE_GRASS_FULL.y if LookProfile.full_painted() else value

## Where a region's bare paint set gives way to its shore
## (`ground.paint_all_shore`, `paint_all_shore_from`): the continent heights
## (gone at x, whole at y), or zero where it runs to the waterline.
static func paint_all_shore_of(region: String) -> Vector2:
	var whole := maxf(float(_trim(region, "paint_all_shore", LookProfile.PAINT_ALL_SHORE)), 0.0)
	if whole <= 0.0:
		return Vector2.ZERO
	var gone := float(_trim(region, "paint_all_shore_from", whole - LookProfile.PAINT_ALL_SHORE_BAND))
	return Vector2(minf(gone, whole - 0.01), whole)

## What a region's painted ground draws with (LookProfile.PAINT_SET_MAX): {}
## when it neither pulls its vegetation to a grass green nor paints the rest
## of its verge, else `array` (one array texture: the vegetated set's three
## layers, then the bare set's three where it is another set), `metres` (the
## vegetated layers' repeats), `bare_metres` (the bare layers' repeats; zero without
## `paint_all`) and `bare_first` (the bare set's first layer: 0 or 3).
static func paint_set_of(region: String) -> Dictionary:
	var all := paint_all_of(region)
	if grass_pull_of(region) <= 0.0 and all <= 0.0:
		return {}
	var named: Variant = LookProfile.region_value(region, "ground", "paint_textures", null)
	var names := _paint_layers(named as Array if named is Array else LookProfile.GRASS_PAINT_TEXTURES)
	var layers: Array = names.duplicate()
	var bare_names: Array = names
	var bare_first := 0.0
	var bare: Variant = LookProfile.region_value(region, "ground", "paint_bare_textures", null)
	if all > 0.0 and bare is Array:
		bare_names = _paint_layers(bare as Array)
		if bare_names != names:
			layers.append_array(bare_names)
			bare_first = 3.0
	var array := paint_array(layers)
	if array == null:
		return {}
	return {"array": array, "metres": _paint_metres(names),
		"bare_metres": _paint_metres(bare_names) if all > 0.0 else Vector3.ZERO, "bare_first": bare_first}

## What `region`'s vegetated ground is painted with, to tell two regions'
## paint apart at their border: its tiles' names and how far they are brought
## to its tint; [] when it draws none (`paint_set_of`).
static func grass_paint_of(region: String) -> Array:
	if paint_set_of(region).is_empty():
		return []
	var named: Variant = LookProfile.region_value(region, "ground", "paint_textures", null)
	return [_paint_layers(named as Array if named is Array else LookProfile.GRASS_PAINT_TEXTURES),
		clampf(float(_trim(region, "paint_tint", LookProfile.GRASS_PAINT.y)), 0.0, 1.0)]

## And the paint over the rest of its verge (`ground.paint_all`): its tiles'
## names, its share and value, the shore it rises from, how much of the verge
## it keeps and its share on rock; [] when it draws none.
static func bare_paint_of(region: String) -> Array:
	var all := paint_all_of(region)
	if all <= 0.0 or paint_set_of(region).is_empty():
		return []
	var named: Variant = LookProfile.region_value(region, "ground", "paint_textures", null)
	var bare: Variant = LookProfile.region_value(region, "ground", "paint_bare_textures", null)
	var names: Variant = bare if bare is Array else named
	return [_paint_layers(names as Array if names is Array else LookProfile.GRASS_PAINT_TEXTURES),
		all, paint_all_value_of(region), paint_all_shore_of(region),
		clampf(float(_trim(region, "paint_all_keep", LookProfile.PAINT_ALL_KEEP)), 0.0, 1.0),
		clampf(float(_trim(region, "paint_steep", LookProfile.PAINT_STEEP)), 0.0, 1.0)]

## The tiles `layers` names (LookProfile.CLASS_TEXTURES) as one array texture
## with mipmaps, GRASS_PAINT_SIZE pixels square, or null when one does not
## load. Built once per list of names and shared, off the lock like
## `class_texture`.
static func paint_array(layers: Array) -> Texture2DArray:
	var key := PAINT_ARRAY_KEY + ",".join(PackedStringArray(layers))
	_class_mutex.lock()
	var known: Variant = _class_textures.get(key)
	_class_mutex.unlock()
	if known is Texture2DArray:
		return known
	if known is bool:
		return null
	var images: Array[Image] = []
	for texture_name: Variant in layers:
		var entry: Variant = LookProfile.CLASS_TEXTURES.get(texture_name)
		var source: Texture2D = null
		if entry is Dictionary:
			source = load(str((entry as Dictionary)["path"])) as Texture2D
		var image: Image = source.get_image() if source != null else null
		if image == null or image.is_empty():
			push_warning("look_ground: painted tile %s did not load" % str(texture_name))
			images.clear()
			break
		image = image.duplicate() as Image
		if image.is_compressed():
			image.decompress()
		image.clear_mipmaps()
		image.convert(Image.FORMAT_RGB8)
		if image.get_width() != LookProfile.GRASS_PAINT_SIZE or image.get_height() != LookProfile.GRASS_PAINT_SIZE:
			image.resize(LookProfile.GRASS_PAINT_SIZE, LookProfile.GRASS_PAINT_SIZE, Image.INTERPOLATE_LANCZOS)
		image.generate_mipmaps()
		images.append(image)
	var built: Texture2DArray = null
	if images.size() == layers.size() and not images.is_empty():
		built = Texture2DArray.new()
		if built.create_from_images(images) != OK:
			built = null
	_class_mutex.lock()
	if _class_textures.get(key) is Texture2DArray:
		built = _class_textures[key]
	else:
		_class_textures[key] = built if built != null else false
	_class_mutex.unlock()
	return built

## The class texture `texture_name` names (LookProfile.CLASS_TEXTURES), with
## mipmaps. Authored import settings provide the chain before play; older
## import products retain the runtime fallback. Built once and shared. Loader
## workers call this too, so nothing is built under the lock: two that race
## keep the first texture published.
static func class_texture(texture_name: String) -> Texture2D:
	_class_mutex.lock()
	var known: Variant = _class_textures.get(texture_name)
	_class_mutex.unlock()
	if known is Texture2D:
		return known
	var entry: Variant = LookProfile.CLASS_TEXTURES.get(texture_name)
	if entry is not Dictionary:
		return null
	var source := load(str((entry as Dictionary)["path"])) as Texture2D
	if source == null:
		push_warning("look_ground: class texture %s did not load" % texture_name)
		return null
	var built := _class_texture_with_mipmaps(source)
	_class_mutex.lock()
	if _class_textures.get(texture_name) is Texture2D:
		built = _class_textures[texture_name]
	else:
		_class_textures[texture_name] = built
	_class_mutex.unlock()
	return built

static func _class_texture_has_mipmaps(source: Texture2D) -> bool:
	if source.has_mipmaps(): return true
	# Godot 4.7.2 exposes Texture2D mip metadata, but CompressedTexture2D
	# reports zero even for its complete imported chain. Inspect only the
	# recognized native metadata header; unknown products keep the old fallback.
	if not source is CompressedTexture2D: return false
	var file := FileAccess.open((source as CompressedTexture2D).get_load_path(),FileAccess.READ)
	if file == null or file.get_length() <= 52: return false
	return _class_texture_header_has_mipmaps(file.get_buffer(52),source.get_width(),source.get_height())

static func _class_texture_header_has_mipmaps(header: PackedByteArray, width: int, height: int) -> bool:
	# CompressedTexture2D v1: GST2, version, dimensions, format flags, limit,
	# three reserved words, then image format/dimensions/mip count/pixel format.
	if header.size() != 52 or header.slice(0,4).get_string_from_ascii() != "GST2" \
			or header.decode_u32(4) != 1 or width <= 0 or height <= 0 \
			or header.decode_u32(8) != width or header.decode_u32(12) != height \
			or (header.decode_u32(16) & (1 << 23)) == 0 \
			or header.decode_u32(36) > 3 or header.decode_u16(40) != width or header.decode_u16(42) != height \
			or header.decode_u32(48) >= Image.FORMAT_MAX:
		return false
	var maximum := 0
	var dimension := maxi(width,height)
	while dimension > 1:
		dimension >>= 1
		maximum += 1
	return header.decode_u32(44) > 0 and header.decode_u32(44) <= maximum

static func _class_texture_with_mipmaps(source: Texture2D, diagnostics: Dictionary = {}) -> Texture2D:
	# Texture2D exposes this CPU-side metadata. Asking get_image() merely to
	# inspect an imported chain would read its pixels back from the renderer.
	if _class_texture_has_mipmaps(source):
		return source
	if not diagnostics.is_empty(): diagnostics["pixel_reads"] = int(diagnostics.get("pixel_reads",0))+1
	var image := source.get_image()
	if image != null and not image.has_mipmaps() \
			and (not image.is_compressed() or image.decompress() == OK):
		image.generate_mipmaps()
		return ImageTexture.create_from_image(image)
	return source

## The colour (display sRGB) a region's walk decks carry in their vertex
## colour where they are road (`ground.deck_road_colour`), or null.
static func deck_road_of(region: String) -> Variant:
	var colour: Variant = LookProfile.region_value(region, "ground", "deck_road_colour", null)
	return colour if colour is Color else null

static func _painted_biome(source: ShaderMaterial, region: String,
		area := Rect2()) -> ShaderMaterial:
	var shader := _biome_painted_shader()
	if shader == null:
		return null
	var painted := ShaderMaterial.new()
	painted.resource_name = source.resource_name
	painted.set_meta(LookProfile.SOURCE_META, source)
	painted.shader = shader
	painted.render_priority = source.render_priority
	painted.next_pass = source.next_pass
	for uniform_name: String in _biome_uniforms:
		painted.set_shader_parameter(uniform_name, source.get_shader_parameter(uniform_name))
	_set_paint(painted, Kind.BIOME, false, region, PackedVector4Array(), area)
	return painted

## The biome blend with the paint spliced onto its albedo, made once and
## shared. Chunks load on worker threads, so the first two can race here.
static func _biome_painted_shader() -> Shader:
	_biome_mutex.lock()
	if not _biome_tried:
		_biome_tried = true
		var source := load(BIOME_SHADER_PATH) as Shader
		var code := source.code if source != null else ""
		var header_end := code.find(";", code.find("render_mode"))
		if code.count(BIOME_ALBEDO_LINE) != 1 or code.find("render_mode") < 0 \
				or header_end < 0:
			push_warning("look_ground: biome_blend.gdshader no longer has the line "
				+ "the paint is spliced onto; the biome blend is left unpainted")
		else:
			var reference := "color / total"
			var fragment := code.find("void fragment()")
			var spliceable := true
			for needle: String in BIOME_REFERENCE_NAMES:
				spliceable = spliceable and code.contains(needle)
			if spliceable and code.count("void fragment()") == 1:
				code = code.insert(fragment, BIOME_REFERENCE_FUNCTION)
				reference = BIOME_REFERENCE_CALL
			else:
				push_warning("look_ground: biome_blend.gdshader's layers are not where the "
					+ "paint expects them; the biome is weighed texel by texel")
			code = code.replace(BIOME_ALBEDO_LINE, BIOME_PAINTED_LINE % [reference, reference])
			code = code.insert(header_end + 1, "\n#include \"%s\"\n" % PAINT_INCLUDE)
			var shader := Shader.new()
			shader.code = code
			_biome_shader = shader
			var uniform_pattern := RegEx.create_from_string(
				"(?m)^\\s*uniform\\s+\\w+\\s+(\\w+)")
			for found: RegExMatch in uniform_pattern.search_all(source.code):
				_biome_uniforms.append(found.get_string(1))
	var result := _biome_shader
	_biome_mutex.unlock()
	return result

static func _set_paint(painted: ShaderMaterial, kind: Kind, road_detect: bool,
		region: String, paving: PackedVector4Array, area := Rect2()) -> void:
	painted.set_meta(PAINTED_META, true)
	painted.set_shader_parameter(&"look_local_saturation",
		1.0 if LookProfile.full_painted() else LookProfile.GROUND_LOCAL_SATURATION)
	painted.set_shader_parameter(&"look_class", int(kind))
	painted.set_shader_parameter(&"look_isles", LookProfile.grade_group(region) == "landfall_isles")
	painted.set_shader_parameter(&"look_debug",
		clampi(OS.get_environment(LookProfile.GROUND_DEBUG_VARIABLE).to_int(), 0, 5))
	_set_border(painted, LookBorders.near(region, area, LookProfile.BORDER_FEATHER_METRES)
		if area.has_area() else {}, region)
	var deck_path := deck_path_of(region) if kind == Kind.DECK else 0.0
	painted.set_shader_parameter(&"look_path_force", deck_path)
	painted.set_shader_parameter(&"look_yard", 1.0 if kind == Kind.PATCH else 0.0)
	# A deck that is not a road keeps its own colour, whatever its hue, times
	# its region's tint and at its chroma: the grade warms and greys a pale
	# court (Bellwatch's cream went grey, Reedway's meadow olive-brown).
	painted.set_shader_parameter(&"look_keep", 1.0 - deck_path if kind == Kind.DECK else 0.0)
	var keep_tint: Color = LookProfile.region_value(region, "ground", "deck_tint", Color.WHITE)
	painted.set_shader_parameter(&"look_keep_tint", Vector3(keep_tint.r, keep_tint.g, keep_tint.b))
	painted.set_shader_parameter(&"look_keep_chroma",
		float(LookProfile.region_value(region, "ground", "deck_chroma", 1.0)))
	# And its texture's grain about its mean, scaled (`ground.deck_grain`): a
	# pale court tinted up towards AgX's shoulder lost its flagstones' tone
	# blocks (Bellwatch's and Stillglass's court spread 25 to 11).
	painted.set_shader_parameter(&"look_keep_grain",
		float(LookProfile.region_value(region, "ground", "deck_grain", 1.0)))
	painted.set_shader_parameter(&"look_pale", 0.0 if kind == Kind.BIOME else 1.0)
	painted.set_shader_parameter(&"look_road_detect", 1.0 if road_detect else 0.0)
	var road := LookProfile.TERRAIN_ROAD_COLOUR
	var tolerance := LookProfile.TERRAIN_ROAD_TOLERANCE
	var deck_road: Variant = deck_road_of(region) if kind == Kind.DECK else null
	if deck_road is Color:
		# The shader divides by the terrain exporter's grain divisor (0.92).
		road = (deck_road as Color).srgb_to_linear() * 0.92
		tolerance = LookProfile.DECK_ROAD_TOLERANCE
	painted.set_shader_parameter(&"look_road_colour", Vector3(road.r, road.g, road.b))
	painted.set_shader_parameter(&"look_road_tolerance", tolerance)
	painted.set_shader_parameter(&"look_path_luma",
		_trim(region, "path_luma", LookProfile.PATH_LUMA))
	painted.set_shader_parameter(&"look_path_lift_max", LookProfile.PATH_LIFT_MAX)
	var tint: Color = _trim(region, "path_tint", LookProfile.PATH_TINT)
	painted.set_shader_parameter(&"look_path_tint", Vector3(tint.r, tint.g, tint.b))
	painted.set_shader_parameter(&"look_path_chroma",
		_trim(region, "path_chroma", LookProfile.PATH_CHROMA))
	# A region may flatten its roads' grain (`ground.path_detail`, the power
	# the texture's grain is raised to, and `ground.path_fine`, the mottle):
	# at the defaults a honey-sand or cart-track texture's dark flecks read as
	# a leopard mottle (Mirrorhold, Reedway). Baked per chunk and not faded
	# across a border, so only for grain a neighbour's road does not share.
	painted.set_shader_parameter(&"look_path_detail",
		_trim(region, "path_detail", LookProfile.PATH_DETAIL))
	painted.set_shader_parameter(&"look_path_fine_metres", LookProfile.PATH_FINE_METRES)
	painted.set_shader_parameter(&"look_path_fine",
		_trim(region, "path_fine", LookProfile.PATH_FINE))
	var rects := paving.duplicate()
	rects.resize(LookProfile.PAVING_RECTS_MAX)
	painted.set_shader_parameter(&"look_paving_rects", rects)
	painted.set_shader_parameter(&"look_paving_count", mini(paving.size(),
		LookProfile.PAVING_RECTS_MAX))
	painted.set_shader_parameter(&"look_paving_inset", LookProfile.PAVING_INSET_METRES)
	painted.set_shader_parameter(&"look_paving_luma", LookProfile.ROAD_UNDER_PAVING_LUMA)
	painted.set_shader_parameter(&"look_paving_chroma", LookProfile.ROAD_UNDER_PAVING_CHROMA)
	var paving_tint := LookProfile.ROAD_UNDER_PAVING_TINT
	painted.set_shader_parameter(&"look_paving_tint",
		Vector3(paving_tint.r, paving_tint.g, paving_tint.b))
	painted.set_shader_parameter(&"look_compat_chroma", LookProfile.COMPAT_CHROMA)
	painted.set_shader_parameter(&"look_yard_luma", LookProfile.YARD_LUMA)
	painted.set_shader_parameter(&"look_yard_lift_max", LookProfile.YARD_LIFT_MAX)
	painted.set_shader_parameter(&"look_yard_saturation", LookProfile.YARD_SATURATION)
	painted.set_shader_parameter(&"look_pale_luma", LookProfile.PALE_LUMA)
	painted.set_shader_parameter(&"look_gold_hue", LookProfile.GOLD_HUE)
	painted.set_shader_parameter(&"look_gold_saturation", LookProfile.GOLD_SATURATION)
	painted.set_shader_parameter(&"look_gold_value", LookProfile.GOLD_VALUE)
	# These boosts compensated for Full painted's global desaturation. Without
	# that grade they turn the gold trails orange; keep their authored chroma.
	painted.set_shader_parameter(&"look_gold_chroma",
		LookProfile.GOLD_CHROMA if LookProfile.full_painted() else 1.0)
	painted.set_shader_parameter(&"look_gold_chroma_compat",
		LookProfile.GOLD_CHROMA_COMPAT if LookProfile.full_painted() else 1.0)
	painted.set_shader_parameter(&"look_gold_value_compat", LookProfile.GOLD_VALUE_COMPAT)
	painted.set_shader_parameter(&"look_verge_value_green",
		_trim(region, "verge_value_green", LookProfile.VERGE_VALUE_GREEN))
	painted.set_shader_parameter(&"look_verge_value_earth",
		_trim(region, "verge_value_earth", LookProfile.VERGE_VALUE_EARTH))
	painted.set_shader_parameter(&"look_verge_saturation",
		_trim(region, "verge_saturation", LookProfile.VERGE_SATURATION))
	painted.set_shader_parameter(&"look_verge_green_red",
		_trim(region, "verge_green_red", LookProfile.VERGE_GREEN_RED))
	painted.set_shader_parameter(&"look_verge_earth_red",
		_trim(region, "verge_earth_red", LookProfile.VERGE_EARTH_RED))
	var grass_tint: Color = _trim(region, "verge_grass_tint", LookProfile.VERGE_GRASS_TINT)
	painted.set_shader_parameter(&"look_verge_grass_tint",
		Vector3(grass_tint.r, grass_tint.g, grass_tint.b))
	painted.set_shader_parameter(&"look_verge_grass_pull", grass_pull_of(region))
	painted.set_shader_parameter(&"look_verge_grass_value", grass_value_of(region))
	painted.set_shader_parameter(&"look_verge_grass_blue",
		_trim(region, "verge_grass_blue", LookProfile.VERGE_GRASS_BLUE))
	painted.set_shader_parameter(&"look_verge_grass_red",
		_trim(region, "verge_grass_red", LookProfile.VERGE_GRASS_RED))
	# The painted tiles, where the region takes a grass green or paints the
	# rest of its verge (`paint_set_of`; the default grass tiles or its own).
	var paint_set := paint_set_of(region)
	painted.set_shader_parameter(&"look_grass_textures", paint_set.get("array"))
	painted.set_shader_parameter(&"look_grass_metres", paint_set.get("metres", Vector3.ZERO))
	painted.set_shader_parameter(&"look_grass_paint", Vector3(LookProfile.GRASS_PAINT.x,
		clampf(float(_trim(region, "paint_tint", LookProfile.GRASS_PAINT.y)), 0.0, 1.0),
		LookProfile.GRASS_PAINT.z))
	painted.set_shader_parameter(&"look_bare_paint",
		Vector2(paint_all_of(region), paint_all_value_of(region)) if not paint_set.is_empty() else Vector2(0.0, 1.0))
	painted.set_shader_parameter(&"look_bare_metres", paint_set.get("bare_metres", Vector3.ZERO))
	painted.set_shader_parameter(&"look_bare_first", float(paint_set.get("bare_first", 0.0)))
	painted.set_shader_parameter(&"look_bare_shore", paint_all_shore_of(region))
	painted.set_shader_parameter(&"look_bare_keep", clampf(float(_trim(region, "paint_all_keep",
		LookProfile.PAINT_ALL_KEEP)), 0.0, 1.0))
	painted.set_shader_parameter(&"look_paint_steep", clampf(float(_trim(region, "paint_steep",
		LookProfile.PAINT_STEEP)), 0.0, 1.0))
	painted.set_shader_parameter(&"look_verge_fine_metres", LookProfile.VERGE_FINE_METRES)
	painted.set_shader_parameter(&"look_verge_fine", LookProfile.VERGE_FINE)
	# `ground.verge_grain`: how much of its texture's grain the verge keeps (a
	# region whose base is one vertex colour per 2 m and a detail tile, sw_isle,
	# needs all of it, or its ground reads as smooth vertex colour).
	painted.set_shader_parameter(&"look_verge_grain",
		float(LookProfile.region_value(region, "ground", "verge_grain", LookProfile.VERGE_GRAIN)))
	# `ground.verge_grain_steep`: how much of it a steep face keeps (1: all).
	painted.set_shader_parameter(&"look_verge_grain_steep",
		float(LookProfile.region_value(region, "ground", "verge_grain_steep", 1.0)))
	painted.set_shader_parameter(&"look_variation_metres", LookProfile.VARIATION_METRES)
	painted.set_shader_parameter(&"look_variation", LookProfile.VARIATION)
	painted.set_shader_parameter(&"look_variation_hue", LookProfile.VARIATION_HUE)
	painted.set_shader_parameter(&"look_path_variation_share",
		LookProfile.PATH_VARIATION_SHARE)
	painted.set_shader_parameter(&"look_slope_up", LookProfile.SLOPE_UP)
	painted.set_shader_parameter(&"look_road_slope", LookProfile.ROAD_SLOPE_UP)
	painted.set_shader_parameter(&"look_slope_shade", LookProfile.SLOPE_SHADE)

## Turns a painted road field's material into a country road
## (LookProfile.PATH_CALM to PATH_COVER_KNEE): calmer grain, broad mottle and
## damp patches, and the damp-earth rim inside its cut. RoadGround calls it on
## the one material it paints a chunk's road field with; every other painted
## material keeps the shader's defaults, which are off. A walk deck is left
## out on purpose: the rim reads the coverage ramp a road field carries, and
## on Four Gates' gravel gate paths (decks) it drew brown earth tongues into
## grey gravel (road captures, 2026-11-29). The shader still keeps it to a
## material painted as a path, outside the pale paving.
static func set_country_road(painted: ShaderMaterial) -> void:
	# The islands' narrower trails have little space outside the worn centre.
	# Feather through the outer strip and tighten the scale of the brushwork.
	var isles := bool(painted.get_shader_parameter(&"look_isles"))
	if isles:
		painted.set_shader_parameter(&"look_rim", Vector3(0.45, 0.34, 0.16))
		painted.set_shader_parameter(&"look_rim_lobe", Vector2(0.20, 2.15))
	painted.set_shader_parameter(&"look_path_calm", LookProfile.PATH_CALM)
	painted.set_shader_parameter(&"look_path_mottle", LookProfile.PATH_MOTTLE)
	painted.set_shader_parameter(&"look_path_damp", LookProfile.PATH_DAMP)
	var damp_tint := LookProfile.PATH_DAMP_TINT
	painted.set_shader_parameter(&"look_path_damp_tint",
		Vector3(damp_tint.r, damp_tint.g, damp_tint.b))
	painted.set_shader_parameter(&"look_path_rim", Vector4(0.82, 0.39, 0.17, 2.4) if isles else LookProfile.PATH_RIM)
	painted.set_shader_parameter(&"look_path_knee", LookProfile.PATH_COVER_KNEE)
	painted.set_shader_parameter(&"look_path_tuft", Vector2(0.46, 0.46) if isles else LookProfile.PATH_TUFT)
	painted.set_shader_parameter(&"look_path_worn", 0.16 if isles else LookProfile.PATH_WORN)

## Hands a painted material the region borders near it and each neighbour's
## trims, for the paint to fade its own into (LookBorders; `border` is
## LookBorders.near's answer, empty away from every border).
## `region` is the material's own: where a neighbour's paint differs from
## its, the paint fades out towards their border (`grass_paint_of`,
## `bare_paint_of`).
static func _set_border(painted: ShaderMaterial, border: Dictionary, region := "") -> void:
	var segments: PackedVector4Array = border.get("segments", PackedVector4Array())
	var slots: PackedFloat32Array = border.get("slots", PackedFloat32Array())
	var neighbours: PackedStringArray = border.get("neighbours", PackedStringArray())
	var count := segments.size()
	segments = segments.duplicate()
	slots = slots.duplicate()
	segments.resize(LookProfile.BORDER_SEGMENTS_MAX)
	slots.resize(LookProfile.BORDER_SEGMENTS_MAX)
	painted.set_shader_parameter(&"look_border_segments", segments)
	painted.set_shader_parameter(&"look_border_neighbour", slots)
	painted.set_shader_parameter(&"look_border_count", count)
	painted.set_shader_parameter(&"look_border_feather", LookProfile.BORDER_FEATHER_METRES)
	var lumas := PackedFloat32Array()
	var tints := PackedVector3Array()
	var chromas := PackedFloat32Array()
	var verges := PackedVector4Array()
	var earth_reds := PackedFloat32Array()
	var grasses := PackedVector4Array()
	var grass_values := PackedFloat32Array()
	var grass_trims := PackedVector2Array()
	var paints := PackedVector2Array()
	var own_grass := grass_paint_of(region)
	var own_bare := bare_paint_of(region)
	for slot: int in LookProfile.BORDER_NEIGHBOURS_MAX:
		var neighbour := neighbours[slot] if slot < neighbours.size() else ""
		lumas.append(float(_trim(neighbour, "path_luma", LookProfile.PATH_LUMA)))
		var tint: Color = _trim(neighbour, "path_tint", LookProfile.PATH_TINT)
		tints.append(Vector3(tint.r, tint.g, tint.b))
		chromas.append(float(_trim(neighbour, "path_chroma", LookProfile.PATH_CHROMA)))
		verges.append(Vector4(
			float(_trim(neighbour, "verge_value_green", LookProfile.VERGE_VALUE_GREEN)),
			float(_trim(neighbour, "verge_value_earth", LookProfile.VERGE_VALUE_EARTH)),
			float(_trim(neighbour, "verge_saturation", LookProfile.VERGE_SATURATION)),
			float(_trim(neighbour, "verge_green_red", LookProfile.VERGE_GREEN_RED))))
		earth_reds.append(float(_trim(neighbour, "verge_earth_red", LookProfile.VERGE_EARTH_RED)))
		var grass_tint: Color = _trim(neighbour, "verge_grass_tint", LookProfile.VERGE_GRASS_TINT)
		grasses.append(Vector4(grass_tint.r, grass_tint.g, grass_tint.b, grass_pull_of(neighbour)))
		grass_values.append(grass_value_of(neighbour))
		grass_trims.append(Vector2(float(_trim(neighbour, "verge_grass_red", LookProfile.VERGE_GRASS_RED)),
			float(_trim(neighbour, "verge_grass_blue", LookProfile.VERGE_GRASS_BLUE))))
		paints.append(Vector2.ZERO if neighbour.is_empty() else Vector2(
			0.0 if grass_paint_of(neighbour) == own_grass else 1.0,
			0.0 if bare_paint_of(neighbour) == own_bare else 1.0))
	painted.set_shader_parameter(&"look_border_path_luma", lumas)
	painted.set_shader_parameter(&"look_border_path_tint", tints)
	painted.set_shader_parameter(&"look_border_path_chroma", chromas)
	painted.set_shader_parameter(&"look_border_verge", verges)
	painted.set_shader_parameter(&"look_border_verge_earth_red", earth_reds)
	painted.set_shader_parameter(&"look_border_verge_grass", grasses)
	painted.set_shader_parameter(&"look_border_verge_grass_value", grass_values)
	painted.set_shader_parameter(&"look_border_verge_grass_trim", grass_trims)
	painted.set_shader_parameter(&"look_border_paint", paints)

static func _trim(region: String, key: String, fallback: Variant) -> Variant:
	return LookProfile.ground_value(region, key, fallback)

## An outdoor map declares a sun and does not disable it, as LookGrade reads it.
static func outdoor(manifest: WorldManifest) -> bool:
	var environment: Variant = manifest.data.get("environment")
	if environment is not Dictionary:
		return false
	var sun: Variant = (environment as Dictionary).get("sun")
	return sun is Dictionary and bool((sun as Dictionary).get("enabled", true))
