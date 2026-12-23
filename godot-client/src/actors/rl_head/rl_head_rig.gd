class_name RLHeadRig
extends Node3D
## The RL head on one actor's skeleton: the head module, its hair and facial
## hair, their identity shapes, materials and level of detail.
##
## Built by `attach` as a child of the actor's Skeleton3D, after the actor's
## animation import (NativeAnimationImporter folds every blend shape present at
## import time into its RESET defaults; see its `_blend_shape_defaults`, which
## also skips `id_`/`ex_`/`hl_` shapes as a second guard). ReplicatedActor3D
## builds one for a Human at High quality (and for the lab's `rl_head`
## override at any quality); nothing here runs for any other actor.
##
## Asset contract (assets/actors/native/rl_heads/ and the maps in
## assets/actors/native/rl_head_textures/, read by RLHeadLibrary):
##   * rl_head_<sex>.glb: a mesh skinned to spine_03, neck_01 and Head with the
##     body's inverse binds, at the scene root. Mesh nodes `rl_head_lod<k>`
##     (or one `rl_head`, which is LOD 0); materials rl_skin, rl_eye, rl_lash,
##     rl_brow and optionally rl_mouth; blend shapes `id_<control>_p/_n` and
##     `ex_<expression>`; `asset.extras.rlHead` with the controls, the
##     expressions and the body cut (RLHeadBodyCut).
##   * hair/<style>.glb: its own skeleton, rooted at `hair_root` on the body's
##     Head rest, plus optional spring chains; meshes `hair_lod<k>` or `hair`,
##     materials rl_hair_clump and rl_hair_card; `asset.extras.rlHair` for the
##     springs (RLHairMotion) and `headSHA256`, the head build it was fitted
##     to. Grooming blend shapes, read when present and a no-op when absent:
##     `hl_length_p/_n` and `hl_volume_p/_n` (weight 1 = the full change, 0 =
##     as authored) for the hair length and volume. COLOR_0.A is each point's
##     keep level for the hair's fine detail (1 core geometry, flyaway and wisp
##     cards 0.5-0.95, messy extras 0.05-0.45), which the hair shader compares
##     with the `hair_detail` instance uniform (RLHeadAppearance.hair_detail /
##     100; see rl_hair.gdshader).
##   * beards/<style>.glb: skinned like the head, meshes `beard_lod<k>` or
##     `beard`, material rl_beard, and the head's `id_` and `ex_` shape names.
##     `stubble` with no file is painted by the skin shader.
##
## A `legacy:<style>` hairstyle is not built here: the actor draws its own
## fitted hairstyle (ReplicatedActor3D._add_hair_variant, the one path every
## quality uses), and this rig only paints the hairline under it.
##
## Identity is blend-shape weights - changing a control never rebuilds a mesh
## - and per-actor colours are instance uniforms on shared materials (in the
## Compatibility renderer material uniforms on per-face copies of them,
## RLHeadLibrary.material_values).
## Expressions belong to the RLFaceExpression child, which never writes `id_`
## shapes; this never writes `ex_` shapes.
##
## The levels shown are drawn with their identity baked in (RLHeadIdentityBake:
## one cached mesh per distinct face and level, shared by every actor wearing
## it, keeping only the `ex_` shapes live), so a crowd does not deform up to 46
## identity shapes per part every frame. Each mesh node keeps its source mesh
## (SOURCE_MESH_META) and falls back to it, with the identity weights set live,
## while its bake is pending, when the bake budget is spent, for the levels not
## shown, and for good once `set_control` edits a face interactively (the lab).
##
## Every rig counts as one user of RLHeadLibrary's shared caches from its
## creation to its deletion; the last one to go releases them (heads, beards,
## textures, materials, the body cuts and the headwear refits), so switching
## every Human down from High frees the High head's memory as develop's own
## High portrait does.

signal changed

const NODE_NAME := "RLHead"
const HAIR_ONLY_NODE_NAME := "RLHairModule"
## The BoneAttachment3D the hair hangs from. ReplicatedActor3D hides every
## skeleton child named AppearanceHair_* under hair-covering headwear.
const HAIR_NODE_NAME := "AppearanceHair_RL"
## On every head, beard and hair mesh this rig makes: CharacterProportions'
## body refinement and the other legacy finishing passes leave such meshes alone.
const MESH_META := &"rl_head"
## Hair and facial hair cast no shadows: at the game's shadow-map resolution
## locks and cards shadow the face and neck as hard, splotchy shapes (owner
## review 2026-10-27). The head itself still shadows the neck.
const HAIR_SHADOWS := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const REBOUND_SKIN_POOL := preload("res://src/actors/rebound_skin_pool.gd")
const IDENTITY_BAKE := preload("res://src/actors/rl_head/rl_head_identity_bake.gd")
## On every head, beard and hair mesh node: the shared, unbaked mesh it was
## built with, which carries the live identity shapes.
const SOURCE_MESH_META := &"rl_source_mesh"
## On every head, beard and hair mesh node: the asset's LOD level it draws
## (`_lod<k>`; 0 for the first). Levels from 1 on are drawn still where
## RLHeadIdentityBake.still_enabled says so (see _bake_shown).
const LOD_LEVEL_META := &"rl_lod_level"
## Where the next LOD takes over, in metres from the camera, by quality, when
## an asset ships more than one: HIGH draws lod0 to 10 m, lod1 to 25 m and lod2
## beyond; MEDIUM starts at lod1 and hands over to lod2 at 18 m; LOW is lod2.
## (The game builds the RL head only at HIGH; MEDIUM and LOW are the lab's.)
## Every level of the head carries the same rim and the same shapes, so a
## hand-over never opens the neck seam.
##
## Exactly one level is visible at a time, switched here by distance rather
## than by visibility ranges: a range-culled skinned instance with blend
## shapes is still deformed every frame, and in the compatibility renderer
## three per actor doubled a 40-actor crowd's frame time (18.4 ms against
## 9.2 ms with the unused levels hidden; .local/rl-heads evidence).
## The Compatibility renderer hands HIGH's first level over at
## COMPATIBILITY_FIRST_LEVEL_METRES instead (see lod_edges).
const LOD_DISTANCES := {
	ActorRenderQuality.Quality.HIGH: [10.0, 25.0],
	ActorRenderQuality.Quality.MEDIUM: [18.0],
	ActorRenderQuality.Quality.LOW: [],
}
## Hysteresis either side of a hand-over, so an actor on the line does not flicker.
const LOD_MARGIN := 1.0
## Frames between distance checks. One per-frame callback checks the rigs in
## turn, a sixth of them each frame, instead of a _process on every rig.
const LOD_CHECK_FRAMES := 6
## Live expressions (blinks, action cues, scripted expressions and speech) are drawn
## for at most MAX_EXPRESSIVE faces, the nearest the camera within
## EXPRESSIVE_RANGE metres, ranked every LOD_CHECK_FRAMES frames. Every other
## face is drawn from still bakes at every level (RLHeadIdentityBake
## `still`: no live shape is deformed per frame, the mouth is left out) and
## its RLFaceExpression does not run. The gameplay camera starts 26 m out,
## where a face is a few dozen pixels high and a blink one or two; the
## creation preview, the lab and a camera zoomed in close stay within the
## range. A held portrait pose, a rig drawn without a camera (headless runs)
## and a rig with a single level keep their expressions. Hair has no live
## shapes and is always drawn still.
const EXPRESSIVE_RANGE := 8.0
const MAX_EXPRESSIVE := 8
## The Compatibility renderer skins every surface of every drawn mesh with a
## transform-feedback pass a frame, and a mesh with live shapes takes a
## blend-shape pass per surface besides: there HIGH's first level ends at 6 m
## (25-40 pixels of head at 720p from there to 10 m, where Forward+ hands over),
## and the nearest 4 faces within 4 m draw their expressions (the creation
## preview and a camera zoomed in close). 160 Humans 10 m out: 1.21x develop's
## High frame time with Forward+'s values, 1.10x with these (2026-10-29).
const COMPATIBILITY_FIRST_LEVEL_METRES := 6.0
const COMPATIBILITY_EXPRESSIVE_RANGE := 4.0
const COMPATIBILITY_MAX_EXPRESSIVE := 4
## The head's instance uniforms this rig writes (RLFaceExpression writes
## `eye_look` and `lid_closure`).
const INSTANCE_UNIFORMS := ["skin_color", "lip_tint", "brow_color", "hair_color",
	"freckles", "liner", "stubble", "eye_color", "hairline", "brow_style", "brow_thickness",
	"liner_wing", "eye_style_paint"]
## Shader values identity controls may drive (a control's `uniforms` in
## rlHead.controls), with the value they have when no control moves them.
## They reach the shaders packed, as `eye_style_paint` (x iris_scale, y
## eye_paint): the head shaders already declare the 16 instance uniforms
## Godot allows.
const CONTROL_UNIFORMS := {"iris_scale": 1.0, "eye_paint": 0.0}
## How much hair colour the skin paints on the scalp and hairline while a
## hairstyle is drawn (features2 B); none on a bald head, nor while the chosen
## hairstyle's file is missing.
# The scalp mask extends beyond several fitted styles. Keep the shadow
# subtle so saturated dyes do not leave a painted stripe on the forehead.
const HAIRLINE_UNDER_HAIR := 0.05
const SCALP_OVERLAY := preload("res://src/actors/rl_head/rl_head_scalp_overlay.gd")
## The hair-shape blend shapes (see the asset contract above).
const HAIR_LENGTH_SHAPES := ["hl_length_p", "hl_length_n"]
const HAIR_VOLUME_SHAPES := ["hl_volume_p", "hl_volume_n"]
## Optional fitted offset for the retained native skull; never a player field.
const NATIVE_HAIR_FIT_SHAPE := "hl_native_fit"
## The instance uniforms on an RL hairstyle's meshes. A beard uses the
## default detail of 0.5 unless the sideburns are under a hood.
const HAIR_INSTANCE_UNIFORMS := ["hair_color", "hair_detail", "eye_color", "skin_color", "lid_closure"]
const AGE := preload("res://src/actors/character_age.gd")
const HAIR_MODULE_LOOKUP := preload("res://src/actors/rl_head/rl_head_hair_modules.gd")

var appearance: RLHeadAppearance
var quality: int = ActorRenderQuality.QUALITY_DEFAULT
## The lab's switch for secondary hair motion. RLHairMotion still applies its
## own quality, distance and count limits on top.
var hair_motion_allowed := true
## The actor's animated-head culling envelope, set on every mesh made here.
var cull_margin := 0.0
## The render layers of the actor's body, given to every mesh made here so the
## dialogue portrait's layer lease and the cameras see the head as the body.
var mesh_layers := 1

var _skeleton: Skeleton3D
var _head_info: Dictionary = {}
var _head_lods: Array = []
var _beard_lods: Array = []
var _beard_style := ""
var _beard_edge := 0.0
var _beard_covered := false
var _hair_lods: Array = []
var _hair_style := ""
## The actor draws this face's hair itself (a `legacy:` style, or the
## fallback when an RL hairstyle's file is missing): only the hairline here.
var _hair_external := false
## The hair's root on the skeleton: a BoneAttachment3D on Head.
var _hair_attachment: Node3D
var _hair_motion: RLHairMotion
var _expression: RLFaceExpression
var _rim_roughness := -1.0
## The visible band: 0 is the quality's first instanced level.
var _lod_band := 0
## In _lod_rigs (several levels and no portrait pose held).
var _lod_listed := false
## The actor's body material, which the head's body patch is drawn with.
var _body_material: Material = null
var _body_skin_color := Color(0, 0, 0, 0)
## A portrait (dialogue line, leaderboard card) is being taken: first level,
## neutral expression, eyes open, no blinking, no distance switching.
var _portrait_pose := false
var _counted := false
## Mesh node instance id -> the RLHeadIdentityBake key it holds (shown, or
## waiting for its bake while the source mesh draws the identity live).
var _bakes: Dictionary = {}
## The face is being edited control by control (`set_control`): every level
## stays live from then on.
var _live_identity := false
## The irises' look angle, where the values are material uniforms.
var _eye_look := Vector2.ZERO
## The lids' closure (RLFaceExpression), where the values are material uniforms.
var _lid_closure := Vector4.ZERO
## Only on the hair meshes, this slot describes the worn band in rest space.
var _band_seat := Vector4.ZERO
## Among the faces drawing live expressions (see MAX_EXPRESSIVE).
var _expressive := true
## draws_expressions() when the shown levels were last chosen (_bake_shown).
var _drawn_expressive := true
## _bake_shown switched the expression node's processing off (a still face).
var _expression_paused := false
## The skeleton's Head bone (-2 until looked up).
var _head_bone := -2
## The native head stays in place while modern hair uses its own lower LODs.
var _hair_only := false
## Part ("head", "beard", "hair") -> the global path of the RL file it draws
## from, held in RLHeadLibrary (hold_file) while drawn.
var _held_files: Dictionary = {}

## Mesh resource id -> {blend shape name: index}, shared by every actor.
static var _shape_indices: Dictionary = {}
## The rigs whose level follows the camera, checked in turn by _check_lods.
static var _lod_rigs: Array[RLHeadRig] = []
static var _lod_cursor := 0
static var _lod_ticking := false
## The frame the expressive faces were last ranked.
static var _ranked_at := -LOD_CHECK_FRAMES
## EXPRESSIVE_RANGE and MAX_EXPRESSIVE (their Compatibility values there),
## changed by tests.
static var expressive_range := COMPATIBILITY_EXPRESSIVE_RANGE if _compatibility() else EXPRESSIVE_RANGE
static var max_expressive := COMPATIBILITY_MAX_EXPRESSIVE if _compatibility() else MAX_EXPRESSIVE


## Builds an RL head on `skeleton` from `value` (a preset name, the dictionary
## form or an RLHeadAppearance). Null, with nothing left behind, when the
## value names no face or the head module for its sex is missing.
static func attach(skeleton: Skeleton3D, value: Variant,
		level: int = ActorRenderQuality.QUALITY_DEFAULT, margin: float = 0.0,
		layers: int = 1) -> RLHeadRig:
	return _attach(skeleton, value, level, margin, layers, false)


## Uses the same hair, grooming, dyes and LODs without loading a head mesh.
static func attach_hair_only(skeleton: Skeleton3D, value: Variant,
		level: int = ActorRenderQuality.QUALITY_DEFAULT, margin: float = 0.0,
		layers: int = 1) -> RLHeadRig:
	return _attach(skeleton, value, level, margin, layers, true)


static func _attach(skeleton: Skeleton3D, value: Variant, level: int,
		margin: float, layers: int, hair_only: bool) -> RLHeadRig:
	var face := RLHeadAppearance.from_value(value)
	if face == null or skeleton == null:
		if face == null:
			RLHeadLibrary.warn_once("face:" + str(value), "no RL head preset or face in " + str(value))
		return null
	if hair_only and (face.hair == RLHeadAppearance.NONE \
			or face.hair.begins_with(RLHeadLibrary.LEGACY_PREFIX)):
		return null
	var rig := RLHeadRig.new()
	rig._hair_only = hair_only
	rig.name = HAIR_ONLY_NODE_NAME if hair_only else NODE_NAME
	rig.quality = ActorRenderQuality.normalized_quality(level)
	rig.cull_margin = margin
	rig.mesh_layers = layers
	rig._skeleton = skeleton
	rig._counted = true
	RLHeadLibrary.acquire()
	skeleton.add_child(rig)
	# Ranked with the others within LOD_CHECK_FRAMES; until then a face out of
	# range starts still rather than baking expressions it will not draw.
	var distance := rig._camera_distance()
	rig._expressive = not hair_only and (distance < 0.0 or distance <= expressive_range)
	if not rig.apply_appearance(face):
		rig.teardown()
		return null
	return rig


## The rig on `skeleton`, or null.
static func find_on(skeleton: Skeleton3D) -> RLHeadRig:
	if skeleton == null:
		return null
	return skeleton.get_node_or_null(NODE_NAME) as RLHeadRig


## Drops the shared blend-shape index tables (RLHeadLibrary.release_unused).
static func clear_caches() -> void:
	_shape_indices.clear()


## Drops one mesh's blend-shape index table (a baked mesh leaving the cache).
static func forget_mesh(mesh: Mesh) -> void:
	if mesh != null:
		_shape_indices.erase(mesh.get_instance_id())


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for entry_key: Variant in _bakes.values():
			IDENTITY_BAKE.release(str(entry_key))
		_bakes.clear()
		for part: Variant in _held_files.keys():
			_hold_file(str(part), "")
		if _counted:
			_counted = false
			RLHeadLibrary.release()


## Applies a whole face. Only what differs is rebuilt: a new sex replaces the
## head, a new style its hair or beard; controls and colours are values.
func apply_appearance(face: RLHeadAppearance) -> bool:
	if face == null:
		return false
	var previous := appearance
	appearance = face.duplicate_appearance()
	if previous == null or previous.sex != appearance.sex or (not _hair_only and _head_lods.is_empty()):
		if not _hair_only and not _build_head():
			return false
		_hair_style = "\n"
		_beard_style = "\n"
	if appearance.hair != _hair_style:
		_build_hair()
	if not _hair_only and appearance.beard != _beard_style:
		_build_beard()
	if _hair_only and _hair_lods.is_empty():
		return false
	_apply_controls()
	_apply_hair_shapes()
	_apply_colours()
	_show_band(0 if _portrait_pose else mini(_lod_band, _band_count() - 1))
	_apply_portrait_pose()
	changed.emit()
	return true


## One identity control, in [-1, 1], on the head, the beard and the hair.
## Drawn live from then on (no bake per slider step).
func set_control(control_name: String, value: float) -> void:
	var uniforms_before := eye_style_paint()
	appearance.set_control(control_name, value)
	_go_live()
	var amount := appearance.control(control_name)
	for mesh_node: MeshInstance3D in identity_targets():
		_set_shape(mesh_node, "id_%s_p" % control_name, maxf(amount, 0.0))
		_set_shape(mesh_node, "id_%s_n" % control_name, maxf(-amount, 0.0))
	if eye_style_paint() != uniforms_before:
		_apply_colours()
	if _expression != null:
		_expression.set_identity(appearance.controls)
	changed.emit()


## The shader values the identity controls drive: for each control with
## `uniforms` ({"iris_scale": {"neutral": 1, "pos": 0.38, "neg": 0}}), the
## neutral value plus the control's amount times its side's offset, summed
## over controls. Values no control names keep CONTROL_UNIFORMS' values.
func control_uniforms() -> Dictionary:
	var result := CONTROL_UNIFORMS.duplicate()
	var touched := {}
	for control_value: Variant in _head_info.get("controls", []) as Array:
		if control_value is not Dictionary or (control_value as Dictionary).get("uniforms") is not Dictionary:
			continue
		var control := control_value as Dictionary
		var amount := appearance.control(str(control.get("name", ""))) if appearance != null else 0.0
		var uniforms := control["uniforms"] as Dictionary
		for uniform_name: Variant in uniforms:
			if not CONTROL_UNIFORMS.has(str(uniform_name)) or uniforms[uniform_name] is not Dictionary:
				continue
			var spec := uniforms[uniform_name] as Dictionary
			if not touched.has(uniform_name):
				touched[uniform_name] = true
				result[uniform_name] = float(spec.get("neutral", CONTROL_UNIFORMS[uniform_name]))
			var offset := maxf(amount, 0.0) * float(spec.get("pos", 0.0)) + maxf(-amount, 0.0) * float(spec.get("neg", 0.0))
			result[uniform_name] = float(result[uniform_name]) + offset
	return result


## control_uniforms packed as the head shaders read them: `eye_style_paint`.
func eye_style_paint() -> Vector2:
	var values := control_uniforms()
	return Vector2(float(values["iris_scale"]), float(values["eye_paint"]))


## Re-reads colours and amounts from `appearance` after it was edited in place.
func refresh_colours() -> void:
	_apply_colours()
	changed.emit()


## Picks the LOD meshes for a quality (ActorRenderQuality / LookProfile order).
## The game keeps the rig at HIGH; the lab's override previews the others.
func set_quality(level: int) -> void:
	level = ActorRenderQuality.normalized_quality(level)
	if level == quality:
		return
	quality = level
	if not _hair_only:
		_build_head()
	_hair_style = "\n"
	_beard_style = "\n"
	_build_hair()
	if not _hair_only:
		_build_beard()
	_apply_controls()
	_apply_hair_shapes()
	_apply_colours()
	_show_band(0 if _portrait_pose else mini(_lod_band, _band_count() - 1))
	_apply_portrait_pose()
	changed.emit()


func set_hair_motion_allowed(allowed: bool) -> void:
	hair_motion_allowed = allowed
	_refresh_hair_motion()


## Whether the actor draws this face's hair (a `legacy:` style, or the
## fallback for a missing RL hairstyle). Only the hairline changes here.
func set_hair_external(external: bool) -> void:
	if external == _hair_external:
		return
	_hair_external = external
	_apply_colours()


func hair_external() -> bool:
	return _hair_external


## True when this rig draws an RL hairstyle of its own (a module that loaded).
func draws_module_hair() -> bool:
	return not _hair_lods.is_empty()


## Holds the portrait pose (see `_portrait_pose`) while `held`.
func set_portrait_pose(held: bool) -> void:
	if held == _portrait_pose:
		return
	_portrait_pose = held
	if held:
		_show_band(0)
	_apply_portrait_pose()


func portrait_pose() -> bool:
	return _portrait_pose


func expression() -> RLFaceExpression:
	return _expression


func hair_motion() -> RLHairMotion:
	return _hair_motion


## RLHeadLibrary.head() for this head: controls, expressions, body cut, path.
func head_info() -> Dictionary:
	return _head_info


## The body meshes the head module replaces (`bodyCut.hideMeshes`).
func hide_meshes() -> PackedStringArray:
	var names := PackedStringArray()
	for name: Variant in (_head_info.get("body_cut", {}) as Dictionary).get("hideMeshes", []) as Array:
		names.append(str(name).to_lower())
	return names


## Every mesh an identity weight goes to: head, beard and hair, all levels.
func identity_targets() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for group: Array in [_head_lods, _beard_lods, _hair_lods]:
		for level: Array in group:
			for mesh_node: Variant in level:
				if is_instance_valid(mesh_node):
					result.append(mesh_node as MeshInstance3D)
	return result


## Every mesh an expression weight goes to: head and beard, all levels.
func expression_targets() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for group: Array in [_head_lods, _beard_lods]:
		for level: Array in group:
			for mesh_node: Variant in level:
				if is_instance_valid(mesh_node):
					result.append(mesh_node as MeshInstance3D)
	return result


## The head, beard and hair mesh nodes by part, for diagnostics and the lab.
func mesh_nodes() -> Dictionary:
	return {"head": _head_lods, "beard": _beard_lods, "hair": _hair_lods}


## Every mesh node this rig made, all parts and levels.
func all_meshes() -> Array[MeshInstance3D]:
	return identity_targets()


## Triangles drawn up close: the first level of each part, summed over surfaces.
func near_triangle_count() -> int:
	var total := 0
	for group: Array in [_head_lods, _beard_lods, _hair_lods]:
		if group.is_empty():
			continue
		for mesh_node: MeshInstance3D in group[0]:
			total += mesh_triangles(mesh_node.mesh)
	return total


static func mesh_triangles(mesh: Mesh) -> int:
	var total := 0
	if mesh == null:
		return 0
	for surface: int in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		total += ((indices as PackedInt32Array).size() if indices is PackedInt32Array
			else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return total


## The body face material's roughness, so the neck rim shades like the body.
func set_rim_shading(roughness: float, specular: float = 0.5) -> void:
	_rim_roughness = roughness
	if RLHeadLibrary.material_values():
		# Per-face copies are made from the shared material: it carries the
		# rim too, for the copies still to come.
		var shared := RLHeadLibrary.material("rl_skin", appearance.sex, "", quality)
		if shared != null:
			shared.set_shader_parameter("rim_roughness", roughness)
			shared.set_shader_parameter("rim_specular", specular)
	for level: Array in _head_lods:
		for mesh_node: MeshInstance3D in level:
			for surface: int in mesh_node.mesh.get_surface_count():
				var material := mesh_node.get_surface_override_material(surface) as ShaderMaterial
				if material != null and material.resource_name == "rl_skin":
					material.set_shader_parameter("rim_roughness", roughness)
					material.set_shader_parameter("rim_specular", specular)


## The material the actor's `body` mesh is drawn with (its face/skin shader
## with the actor's recolour), for the head's `rl_bodypatch` surface: the
## clipped bottom of the body triangles the cut removed, on the body's UVs.
func set_body_material(material: Material) -> void:
	_body_material = material
	for level: Array in _head_lods:
		for mesh_node: MeshInstance3D in level:
			_assign_body_patch(mesh_node)


## Keep the calibrated face pigment, while the neck transitions to the body's
## actual dye. RGB is packed in three unused colour alpha components so the
## shared shaders stay within Godot's sixteen instance-uniform slots.
func set_body_skin_color(colour: Color) -> void:
	if _body_skin_color == colour:
		return
	_body_skin_color = colour
	_apply_colours()


## The actor's culling envelope and render layers, on every mesh made here.
func set_mesh_presentation(margin: float, layers: int) -> void:
	cull_margin = margin
	mesh_layers = layers
	for mesh_node: MeshInstance3D in identity_targets():
		_present(mesh_node)


## Frees every node this rig made, the hair attachment on the skeleton too.
func teardown() -> void:
	_free_hair()
	if is_instance_valid(_skeleton) and get_parent() == _skeleton:
		_skeleton.remove_child(self)
	queue_free()


# ---------------------------------------------------------------- building

func _base_level(available: int) -> int:
	var wanted := 0
	match quality:
		ActorRenderQuality.Quality.MEDIUM:
			wanted = 1
		ActorRenderQuality.Quality.LOW:
			wanted = 2
	return clampi(wanted, 0, maxi(available - 1, 0))


func _build_head() -> bool:
	_free_levels(_head_lods)
	_head_lods = []
	_head_info = RLHeadLibrary.head(appearance.sex)
	_hold_file("head", str(_head_info.get("path", "")), _piece_meshes(_head_info.get("lods", []) as Array))
	if _head_info.is_empty():
		return false
	_head_lods = _instance_levels(_head_info["lods"] as Array, "RLHead", "")
	if _head_lods.is_empty():
		return false
	if _rim_roughness >= 0.0:
		set_rim_shading(_rim_roughness)
	if _expression == null:
		_expression = RLFaceExpression.new()
		_expression.name = "RLFaceExpression"
		add_child(_expression)
	_expression.configure(expression_targets(), _head_info.get("expressions", PackedStringArray()),
		_head_info.get("correctives", []) as Array)
	return true


## The lower face is behind a visor or wrap on these pieces. On open
## hoods just tuck the sideburns behind the fabric. Distance in the
## beard's rest space, zero leaves the entire beard visible.
const FACE_COVERS := [127, 141, 142, 143, 148, 168]
const BEARD_EDGES := {
	109: 0.055, 110: 0.056, 113: 0.092, 115: 0.076, 116: 0.094,
	117: 0.049, 120: 0.045, 122: 0.046, 130: 0.084, 131: 0.090,
	133: 0.071, 136: 0.045, 137: 0.067, 140: 0.045, 144: 0.086,
	153: 0.071, 157: 0.045, 159: 0.075, 166: 0.074,
}

func seat_band(visual_id: int) -> void:
	# Four measured values from the fitted piece, in the same frame as
	# RLHeadwearFit. Keep the crown, crest and rear of the cut free.
	var female := appearance.sex == "female"
	var fit := Vector4.ZERO
	if not _hair_style.begins_with("feathered_mohawk_"):
		match visual_id:
			111:
				fit = Vector4(.079, .117, 1.701, .023) if female else Vector4(.072, .107, 1.705, .023)
			112:
				fit = Vector4(.080, .117, 1.677, .021) if female else Vector4(.073, .108, 1.681, .021)
			119:
				fit = Vector4(.071, .104, 1.728, .018) if female else Vector4(.066, .096, 1.727, .018)
	if fit != _band_seat:
		_band_seat = fit
		_apply_colours()


func set_beard_headwear(visual_id: int) -> void:
	var covered := visual_id in FACE_COVERS
	var edge := float(BEARD_EDGES.get(visual_id, 0.0))
	if _beard_covered == covered and is_equal_approx(edge, _beard_edge):
		return
	_beard_edge = edge
	_beard_covered = covered
	if not _beard_lods.is_empty():
		_show_levels(_beard_lods, _lod_band)
		_apply_colours()


func _build_beard() -> void:
	_free_levels(_beard_lods)
	_beard_lods = []
	_beard_style = appearance.beard
	var held := ""
	if _beard_style != RLHeadAppearance.NONE:
		var lods := RLHeadLibrary.beard(_beard_style)
		if not lods.is_empty():
			held = RLHeadLibrary.beard_path(_beard_style)
			_hold_file("beard", held, _piece_meshes(lods))
			_beard_lods = _instance_levels(lods, "RLBeard", _beard_style)
			for level: Array in _beard_lods:
				for mesh_node: MeshInstance3D in level:
					mesh_node.cast_shadow = HAIR_SHADOWS
		elif _beard_style != RLHeadAppearance.STUBBLE:
			RLHeadLibrary.warn_once("beard:" + _beard_style,
				"facial hair %s missing, drawing the face clean-shaven" % _beard_style, true)
	if held.is_empty():
		_hold_file("beard", "")
	if _expression != null:
		_expression.set_targets(expression_targets())


func _build_hair() -> void:
	# The file held stays held until the new one is, so a rebuild of the same
	# hairstyle never lets it go in between.
	_free_hair(true)
	_hair_style = appearance.hair
	_hair_external = false
	if _hair_style == RLHeadAppearance.NONE or _skeleton.find_bone("Head") < 0:
		_hold_file("hair", "")
		return
	if _hair_style.begins_with(RLHeadLibrary.LEGACY_PREFIX):
		# The actor's own fitted hairstyle (ReplicatedActor3D._add_hair_variant).
		_hair_external = true
		_hold_file("hair", "")
		return
	var instance := RLHeadLibrary.instantiate_hair(_hair_style, appearance.sex)
	if instance == null:
		_hold_file("hair", "")
		return
	var attachment := BoneAttachment3D.new()
	attachment.name = HAIR_NODE_NAME
	attachment.bone_name = "Head"
	_skeleton.add_child(attachment)
	_hair_attachment = attachment
	# The hair is authored in the body's model space with hair_root on the
	# Head rest; undoing that rest under the Head attachment puts the whole
	# scene back where it was authored, riding the head once the clip plays.
	var frame := Node3D.new()
	frame.name = "RLHairFrame"
	frame.transform = _skeleton.get_bone_global_rest(_skeleton.find_bone("Head")).affine_inverse()
	_hair_attachment.add_child(frame)
	instance.name = "RLHair_" + _hair_style
	frame.add_child(instance)
	var by_level: Dictionary = {}
	for node_value: Node in instance.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node_value as MeshInstance3D
		var level := RLHeadLibrary.lod_level(str(mesh_node.name))
		# Renamed so nothing taking body meshes by name (`hair`) finds these.
		mesh_node.name = "RLHair_" + str(mesh_node.name)
		if not by_level.has(level):
			by_level[level] = []
		(by_level[level] as Array).append(mesh_node)
	var levels: Array = by_level.keys()
	levels.sort()
	var base := _base_level(levels.size())
	for index: int in levels.size():
		var nodes: Array = by_level[levels[index]]
		if index < base:
			for mesh_node: MeshInstance3D in nodes:
				mesh_node.queue_free()
			continue
		var kept: Array[MeshInstance3D] = []
		for mesh_node: MeshInstance3D in nodes:
			mesh_node.set_meta(SOURCE_MESH_META, mesh_node.mesh)
			mesh_node.set_meta(LOD_LEVEL_META, int(levels[index]))
			_assign_materials(mesh_node, _hair_style)
			mesh_node.cast_shadow = HAIR_SHADOWS
			_present(mesh_node)
			kept.append(mesh_node)
		_hair_lods.append(kept)
	var drawn: Array = []
	for level: Array in _hair_lods:
		for mesh_node: MeshInstance3D in level:
			drawn.append(mesh_node.mesh)
	_hold_file("hair", str(RLHeadLibrary.hair_info(_hair_style, appearance.sex).get("path", "")), drawn)
	_show_band(_lod_band)
	var skeleton: Skeleton3D = null
	for node_value: Node in instance.find_children("*", "Skeleton3D", true, false):
		skeleton = node_value as Skeleton3D
		break
	if skeleton != null:
		var info := RLHeadLibrary.hair_info(_hair_style, appearance.sex)
		_hair_motion = RLHairMotion.new()
		_hair_motion.name = "RLHairMotion"
		instance.add_child(_hair_motion)
		_hair_motion.configure(skeleton, info.get("extras", {}) as Dictionary)
		_hair_motion.configure_tail(frame, _hair_lods, _hair_style)
		_refresh_hair_motion()


func _free_hair(keep_file: bool = false) -> void:
	_release_bakes(_hair_lods)
	_hair_lods = []
	if not keep_file:
		_hold_file("hair", "")
	_hair_motion = null
	if is_instance_valid(_hair_attachment):
		if _hair_attachment.get_parent() != null:
			_hair_attachment.get_parent().remove_child(_hair_attachment)
		_hair_attachment.queue_free()
	_hair_attachment = null


func _refresh_hair_motion() -> void:
	if _hair_motion != null:
		_hair_motion.enabled = hair_motion_allowed and quality == ActorRenderQuality.Quality.HIGH


## Holds the RL file at `path` for `part` (RLHeadLibrary.hold_file, with the
## `meshes` drawn from it), letting go of the file the part held before; an
## empty path holds none.
func _hold_file(part: String, path: String, meshes: Array = []) -> void:
	var key := ProjectSettings.globalize_path(path) if not path.is_empty() else ""
	var previous := str(_held_files.get(part, ""))
	if key == previous:
		return
	if not key.is_empty():
		RLHeadLibrary.hold_file(key, meshes)
		_held_files[part] = key
	else:
		_held_files.erase(part)
	if not previous.is_empty():
		RLHeadLibrary.drop_file(previous)


## The meshes of a head's or beard's pieces (RLHeadLibrary._skinned_lods).
static func _piece_meshes(lods: Array) -> Array:
	var meshes: Array = []
	for level: Variant in lods:
		for piece: Variant in level as Array:
			meshes.append((piece as Dictionary).get("mesh"))
	return meshes


## Skinned pieces rebound onto the actor's skeleton, one Array per LOD level
## from the quality's first level on. Levels below it are never instanced.
func _instance_levels(lods: Array, prefix: String, style: String) -> Array:
	var result: Array = []
	var base := _base_level(lods.size())
	for level: int in range(base, lods.size()):
		var nodes: Array[MeshInstance3D] = []
		for piece: Dictionary in lods[level]:
			var skin := _rebind(piece["bones"] as PackedStringArray,
				piece["binds"] as Array[Transform3D])
			if skin == null:
				RLHeadLibrary.warn_once("rebind:" + prefix + str(piece["name"]),
					"%s %s has joints this skeleton lacks" % [prefix, piece["name"]])
				continue
			var mesh_node := MeshInstance3D.new()
			mesh_node.name = "%s_lod%d_%s" % [prefix, level, piece["name"]]
			mesh_node.mesh = piece["mesh"] as Mesh
			mesh_node.set_meta(SOURCE_MESH_META, piece["mesh"])
			mesh_node.set_meta(LOD_LEVEL_META, int(piece.get("level", level)))
			mesh_node.skin = skin
			add_child(mesh_node)
			mesh_node.skeleton = mesh_node.get_path_to(_skeleton)
			_assign_materials(mesh_node, style)
			_present(mesh_node)
			nodes.append(mesh_node)
		if not nodes.is_empty():
			result.append(nodes)
	_show_levels(result, _lod_band)
	return result


## The marks and presentation every mesh made here carries.
func _present(mesh_node: MeshInstance3D) -> void:
	mesh_node.set_meta(MESH_META, true)
	mesh_node.extra_cull_margin = maxf(mesh_node.extra_cull_margin, cull_margin)
	mesh_node.layers = mesh_layers


## glTF's inverse binds are in model space, which is the actor skeleton's
## space: named binds onto it reproduce the authored rest exactly.
func _rebind(bones: PackedStringArray, binds: Array[Transform3D]) -> Skin:
	if bones.is_empty() or bones.size() != binds.size():
		return null
	var skin := Skin.new()
	for index: int in bones.size():
		if _skeleton.find_bone(bones[index]) < 0:
			return null
		skin.add_named_bind(bones[index], binds[index])
	return REBOUND_SKIN_POOL.intern_finalized(skin)


## The band a camera at `distance` metres calls for, from `current`, with
## LOD_MARGIN of hysteresis around each hand-over.
func lod_band_for(distance: float, current: int = -1) -> int:
	var distances := lod_edges(quality)
	var band := 0
	for edge: Variant in distances:
		var threshold := float(edge)
		if current >= 0:
			threshold += LOD_MARGIN if band >= current else -LOD_MARGIN
		if distance > threshold:
			band += 1
	return mini(band, _band_count() - 1)


## The hand-over distances of `level`'s bands (LOD_DISTANCES; in the
## Compatibility renderer HIGH's first ends at COMPATIBILITY_FIRST_LEVEL_METRES).
static func lod_edges(level: int) -> Array:
	var distances: Array = (LOD_DISTANCES.get(level, []) as Array).duplicate()
	if level == ActorRenderQuality.Quality.HIGH and _compatibility() and not distances.is_empty():
		distances[0] = COMPATIBILITY_FIRST_LEVEL_METRES
	return distances


static func _compatibility() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Shows the levels of `band` (each part clamps to the levels it has). A held
## portrait pose keeps the first level whatever the distance.
func update_lod(distance: float) -> void:
	if _portrait_pose:
		return
	var band := lod_band_for(distance, _lod_band)
	if band != _lod_band:
		_show_band(band)


func lod_band() -> int:
	return _lod_band


func _band_count() -> int:
	return maxi(1, maxi(_head_lods.size(), maxi(_beard_lods.size(), _hair_lods.size())))


func _show_band(band: int) -> void:
	_lod_band = band
	for group: Array in [_head_lods, _beard_lods, _hair_lods]:
		_show_levels(group, band)
	_refresh_lod_listing()
	_bake_shown()


func _show_levels(levels: Array, band: int) -> void:
	var shown := mini(band, levels.size() - 1)
	if _beard_covered and is_same(levels, _beard_lods):
		shown = -1
	for index: int in levels.size():
		for mesh_node: Variant in levels[index]:
			if is_instance_valid(mesh_node):
				(mesh_node as MeshInstance3D).visible = index == shown


func _enter_tree() -> void:
	_refresh_lod_listing()


func _exit_tree() -> void:
	_refresh_lod_listing(false)


## Lists the rig for camera-distance checks while it has several levels, no
## portrait pose is held and it is in the tree.
func _refresh_lod_listing(in_tree: bool = true) -> void:
	var wanted := in_tree and is_inside_tree() and _band_count() > 1 and not _portrait_pose
	if wanted == _lod_listed:
		return
	_lod_listed = wanted
	if wanted:
		_lod_rigs.append(self)
		if not _lod_ticking:
			_lod_ticking = true
			(Engine.get_main_loop() as SceneTree).process_frame.connect(_check_lods)
	else:
		_lod_rigs.erase(self)
	if in_tree and is_inside_tree():
		_refresh_expressive_drawing()


## A sixth of the listed rigs each frame look at their camera. A rig whose
## processing is off (its actor paused by the animation gate) keeps its level.
## Every LOD_CHECK_FRAMES frames the expressive faces are ranked as well.
static func _check_lods() -> void:
	var count := _lod_rigs.size()
	if count == 0:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.process_frame.is_connected(_check_lods):
			tree.process_frame.disconnect(_check_lods)
		_lod_ticking = false
		return
	var frame := Engine.get_process_frames()
	if frame - _ranked_at >= LOD_CHECK_FRAMES:
		_ranked_at = frame
		_rank_expressive()
	for step: int in ceili(float(count) / LOD_CHECK_FRAMES):
		if _lod_rigs.is_empty():
			return
		_lod_cursor = _lod_cursor % _lod_rigs.size()
		var rig := _lod_rigs[_lod_cursor]
		_lod_cursor += 1
		if is_instance_valid(rig) and rig.can_process():
			rig._check_lod()


## The max_expressive listed faces nearest their camera within
## expressive_range draw live expressions, every other listed face still. A
## face already drawing them keeps them LOD_MARGIN further out and ranks as if
## LOD_MARGIN nearer, so a face on the line does not swap its meshes back and
## forth. A rig without a camera keeps them (nothing to rank by); one whose
## processing is off keeps what it has and takes no place.
static func _rank_expressive() -> void:
	var candidates: Array = []
	for rig: RLHeadRig in _lod_rigs:
		if not is_instance_valid(rig) or not rig.can_process() or rig._hair_only:
			continue
		var distance := rig._camera_distance()
		var margin := LOD_MARGIN if rig._expressive else 0.0
		if distance < 0.0:
			rig._set_expressive(true)
		elif distance <= expressive_range + margin:
			candidates.append([distance - margin, rig])
		else:
			rig._set_expressive(false)
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for index: int in candidates.size():
		(candidates[index][1] as RLHeadRig)._set_expressive(index < max_expressive)


## Metres from this viewport's camera to the head, or -1 without a camera.
func _camera_distance() -> float:
	var viewport := get_viewport() if is_inside_tree() else null
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera == null or not is_instance_valid(_skeleton):
		return -1.0
	if _head_bone == -2:
		_head_bone = _skeleton.find_bone("Head")
	var at := _skeleton.global_transform * (_skeleton.get_bone_global_rest(_head_bone).origin
		if _head_bone >= 0 else Vector3.ZERO)
	return camera.global_position.distance_to(at)


func _check_lod() -> void:
	var distance := _camera_distance()
	if distance >= 0.0:
		update_lod(distance)


## Whether this face is drawn with its live expressions (see MAX_EXPRESSIVE).
func draws_expressions() -> bool:
	if _hair_only:
		return false
	return _expressive or _portrait_pose or not _lod_listed


func _set_expressive(expressive: bool) -> void:
	_expressive = expressive
	_refresh_expressive_drawing()


## Draws the shown levels again when draws_expressions changed since they
## were last chosen (the ranking, a portrait pose taken or let go).
func _refresh_expressive_drawing() -> void:
	if draws_expressions() != _drawn_expressive:
		_bake_shown()


func _apply_portrait_pose() -> void:
	_refresh_lod_listing()
	if _expression != null:
		_expression.hold_neutral(_portrait_pose)


func _free_levels(levels: Array) -> void:
	_release_bakes(levels)
	for level: Array in levels:
		for mesh_node: Variant in level:
			if is_instance_valid(mesh_node):
				var node := mesh_node as Node
				if node.get_parent() != null:
					node.get_parent().remove_child(node)
				node.queue_free()


## Replaces each surface's imported material with the shared shader material
## for its name. A name outside the contract keeps its imported material.
func _assign_materials(mesh_node: MeshInstance3D, style: String) -> void:
	for surface: int in mesh_node.mesh.get_surface_count():
		var imported := mesh_node.mesh.surface_get_material(surface)
		var material_name := imported.resource_name if imported != null else ""
		if _is_body_patch(imported):
			continue
		var shared := RLHeadLibrary.material(material_name, appearance.sex, style, quality)
		if shared == null:
			RLHeadLibrary.warn_once("material:" + material_name,
				"material %s is outside the RL head contract; kept as imported" % material_name)
			continue
		mesh_node.set_surface_override_material(surface, shared)
	_assign_body_patch(mesh_node)


## The body patch takes the body's material, or flat skin until one is given.
func _assign_body_patch(mesh_node: MeshInstance3D) -> void:
	for surface: int in mesh_node.mesh.get_surface_count():
		var imported := mesh_node.mesh.surface_get_material(surface)
		if not _is_body_patch(imported):
			continue
		var material := _body_material
		if material == null:
			material = RLHeadLibrary.material("rl_skin", appearance.sex, "", quality)
		mesh_node.set_surface_override_material(surface, material)


static func _is_body_patch(material: Material) -> bool:
	if material == null:
		return false
	if material.resource_name == RLHeadLibrary.BODY_PATCH_MATERIAL:
		return true
	var extras: Variant = material.get_meta(&"extras", {})
	return extras is Dictionary and (extras as Dictionary).has("useBodyMaterial")


# ---------------------------------------------------------------- values

func _apply_controls() -> void:
	for mesh_node: MeshInstance3D in identity_targets():
		_apply_identity_weights(mesh_node)
	# The correctives follow the identity (RLFaceExpression); the shader values
	# it drives go with the colours (_apply_colours).
	if _expression != null:
		_expression.set_identity(appearance.controls)


## The identity controls this head declares, plus any the face sets beyond them.
func _control_names() -> PackedStringArray:
	var names := PackedStringArray(_head_info.get("control_names", PackedStringArray()))
	for control_name: Variant in appearance.controls:
		if not names.has(str(control_name)):
			names.append(str(control_name))
	return names


## Every identity weight of the face on one mesh node (live; a baked mesh has
## no `id_` shapes left and ignores them).
func _apply_identity_weights(mesh_node: MeshInstance3D) -> void:
	for control_name: String in _control_names():
		var amount := 0.0 if _hair_only else appearance.control(control_name)
		_set_shape(mesh_node, "id_%s_p" % control_name, maxf(amount, 0.0))
		_set_shape(mesh_node, "id_%s_n" % control_name, maxf(-amount, 0.0))


## Hair length and volume on an RL hairstyle that carries the hair-shape blend
## shapes; a hairstyle without them is left as authored. (Its fine detail is an
## instance uniform, set with the colours.)
func _apply_hair_shapes() -> void:
	var weights := _hair_shape_weights()
	for level: Array in _hair_lods:
		for node: Variant in level:
			if not is_instance_valid(node):
				continue
			for shape: String in weights:
				_set_shape(node as MeshInstance3D, shape, float(weights[shape]))


## The hair-shape weights of the face: length and volume as _p/_n pairs.
func _hair_shape_weights() -> Dictionary:
	var length := clampf(appearance.hair_length, -1.0, 1.0)
	var volume := clampf(appearance.hair_volume, -1.0, 1.0)
	var tie := clampf(appearance.hair_tie_height, -1.0, 1.0)
	var result := {HAIR_LENGTH_SHAPES[0]: maxf(length, 0.0), HAIR_LENGTH_SHAPES[1]: maxf(-length, 0.0),
		HAIR_VOLUME_SHAPES[0]: maxf(volume, 0.0), HAIR_VOLUME_SHAPES[1]: maxf(-volume, 0.0),
		NATIVE_HAIR_FIT_SHAPE: 1.0 if _hair_only else 0.0}
	var module := HAIR_MODULE_LOOKUP.find(appearance.hair, appearance.sex)
	if HAIR_MODULE_LOOKUP.supports_tie_height(module, appearance.sex):
		result["hl_tie_height_p"] = maxf(tie, 0.0)
		result["hl_tie_height_n"] = maxf(-tie, 0.0)
	return result


## The `hair_detail` instance uniform: the face's level as 0..1.
func hair_detail_uniform() -> float:
	return clampf(float(appearance.hair_detail) / 100.0, 0.0, 1.0)


func _is_hair_node(mesh_node: MeshInstance3D) -> bool:
	for level: Array in _hair_lods:
		if level.has(mesh_node):
			return true
	return false


# ---------------------------------------------------------------- identity bake

## What a mesh node's bake bakes in: every identity weight, and on a hair node
## the hair-shape weights.
func _baked_weights(mesh_node: MeshInstance3D) -> Dictionary:
	var weights := {}
	for control_name: String in _control_names():
		var amount := 0.0 if _hair_only else appearance.control(control_name)
		weights["id_%s_p" % control_name] = maxf(amount, 0.0)
		weights["id_%s_n" % control_name] = maxf(-amount, 0.0)
	if _is_hair_node(mesh_node):
		weights.merge(_hair_shape_weights(), true)
	return weights


## The shown level of every part draws its baked mesh (or waits for it, live);
## every other level goes back to its live source mesh and lets its bake go.
## Where RLHeadIdentityBake.still_enabled (every renderer by default) a shown
## level is baked still - no live shapes, no mouth - unless it is the first
## level of a face drawing its expressions (draws_expressions) and has
## expression shapes; such a level is baked with them where
## RLHeadIdentityBake.enabled (Compatibility) and drawn live elsewhere. The
## expression node runs only while the face draws its expressions.
func _bake_shown() -> void:
	var baking := not _live_identity and IDENTITY_BAKE.enabled()
	var still_allowed := not _live_identity and IDENTITY_BAKE.still_enabled()
	var expressive := draws_expressions()
	_drawn_expressive = expressive
	for group: Array in [_head_lods, _beard_lods, _hair_lods]:
		var shown := mini(_lod_band, group.size() - 1)
		for index: int in group.size():
			for node: Variant in group[index]:
				if not is_instance_valid(node):
					continue
				var still := still_allowed and (not expressive
					or int((node as Node).get_meta(LOD_LEVEL_META, 0)) >= 1
					or not IDENTITY_BAKE.keeps_live_shapes((node as Node).get_meta(SOURCE_MESH_META, null) as Mesh))
				if index == shown and (baking or still):
					_bake(node as MeshInstance3D, still)
				else:
					_unbake(node as MeshInstance3D, true)
	var pause := still_allowed and not expressive
	if _expression != null and pause != _expression_paused:
		_expression_paused = pause
		_expression.set_process(not pause)
		# A still face shows its lids open: no lash-line fade from a blink or
		# squint caught mid-way.
		_expression.set_drawn_still(pause)


func _bake(mesh_node: MeshInstance3D, still: bool = false) -> void:
	var source := mesh_node.get_meta(SOURCE_MESH_META, null) as ArrayMesh
	if source == null or not IDENTITY_BAKE.has_baked_shapes(source):
		return
	var weights := _baked_weights(mesh_node)
	var level := int(mesh_node.get_meta(LOD_LEVEL_META, 0))
	var entry_key := IDENTITY_BAKE.key(source, weights, still, level)
	var id := mesh_node.get_instance_id()
	if str(_bakes.get(id, "")) == entry_key:
		return
	_unbake(mesh_node, true)
	var baked := IDENTITY_BAKE.acquire(source, weights, _on_baked.bind(id, entry_key), still, level)
	if baked == null and not IDENTITY_BAKE.holds(entry_key):
		# No bake to be had now (budget spent): this node stays live.
		return
	_bakes[id] = entry_key
	if baked != null:
		_show_baked(mesh_node, baked)


func _on_baked(baked: ArrayMesh, id: int, entry_key: String) -> void:
	if str(_bakes.get(id, "")) != entry_key:
		return
	var mesh_node := instance_from_id(id) as MeshInstance3D
	if mesh_node != null:
		_show_baked(mesh_node, baked)


func _show_baked(mesh_node: MeshInstance3D, baked: ArrayMesh) -> void:
	if mesh_node.mesh == baked:
		return
	_swap_mesh(mesh_node, baked)


## Lets a node's bake go; with `restore`, it draws its source mesh live again.
func _unbake(mesh_node: MeshInstance3D, restore: bool) -> void:
	var id := mesh_node.get_instance_id()
	if _bakes.has(id):
		IDENTITY_BAKE.release(str(_bakes[id]))
		_bakes.erase(id)
	if not restore:
		return
	var source := mesh_node.get_meta(SOURCE_MESH_META, null) as Mesh
	if source != null and mesh_node.mesh != source:
		_swap_mesh(mesh_node, source)


## Shows `mesh` on a node. A mesh with another surface count (a still bake
## leaves surfaces out) takes its materials again, by surface name.
func _swap_mesh(mesh_node: MeshInstance3D, mesh: Mesh) -> void:
	var surfaces_before := mesh_node.mesh.get_surface_count() if mesh_node.mesh != null else -1
	mesh_node.mesh = mesh
	if mesh.get_surface_count() != surfaces_before:
		for surface: int in mesh_node.get_surface_override_material_count():
			mesh_node.set_surface_override_material(surface, null)
		_assign_materials(mesh_node, _style_of(mesh_node))
	_after_mesh_swap(mesh_node)


## The hairstyle or beard style a node's materials belong to ("" for the head).
func _style_of(mesh_node: MeshInstance3D) -> String:
	if _is_hair_node(mesh_node):
		return _hair_style
	for level: Array in _beard_lods:
		if level.has(mesh_node):
			return _beard_style
	return ""


## A node's mesh changed: MeshInstance3D keeps blend-shape weights by index
## across meshes, so every weight is cleared and written again (identity and
## hair shapes here, expressions by RLFaceExpression), with the colours.
func _after_mesh_swap(mesh_node: MeshInstance3D) -> void:
	for index: int in mesh_node.mesh.get_blend_shape_count():
		mesh_node.set_blend_shape_value(index, 0.0)
	_apply_identity_weights(mesh_node)
	if _is_hair_node(mesh_node):
		var weights := _hair_shape_weights()
		for shape: String in weights:
			_set_shape(mesh_node, shape, float(weights[shape]))
	_apply_colours()
	if _expression != null:
		_expression.set_targets(expression_targets())


func _release_bakes(levels: Array) -> void:
	for level: Array in levels:
		for node: Variant in level:
			if is_instance_valid(node):
				_unbake(node as MeshInstance3D, false)


## Every level draws its live source mesh from now on (interactive editing).
func _go_live() -> void:
	if _live_identity:
		return
	_live_identity = true
	for mesh_node: MeshInstance3D in identity_targets():
		_unbake(mesh_node, true)


## Whether a mesh node draws a baked identity now (diagnostics and tests).
func is_baked(mesh_node: MeshInstance3D) -> bool:
	return mesh_node != null and mesh_node.mesh != null \
		and mesh_node.mesh != mesh_node.get_meta(SOURCE_MESH_META, mesh_node.mesh)


## The unbaked mesh a node was built with (its identity shapes intact).
static func source_mesh(mesh_node: MeshInstance3D) -> Mesh:
	return mesh_node.get_meta(SOURCE_MESH_META, mesh_node.mesh) as Mesh if mesh_node != null else null


func _apply_colours() -> void:
	var haired := not _hair_lods.is_empty() or _hair_external
	var beard_colour := appearance.beard_color if appearance.beard_color_set else appearance.hair_color
	var body_colour := (_body_skin_color if _body_skin_color.a > 0.0 else appearance.skin).srgb_to_linear()
	var skin := appearance.skin
	var brow := appearance.brow_color
	var hair := appearance.hair_color
	var eyes := appearance.eyes
	skin.a = body_colour.r
	brow.a = body_colour.g
	hair.a = body_colour.b
	eyes.a = AGE.packed(appearance.skin_age, appearance.hair_grey)
	# All 16 instance slots are in use. Lip alpha has no opacity role.
	# Keep the unadorned value at 1 for older faces and shared materials.
	var lips := appearance.lip_tint
	lips.a = 1.0 + appearance.face_scar + 4 * appearance.face_paint
	var values := {
		"skin_color": skin, "lip_tint": lips,
		"brow_color": brow, "hair_color": hair,
		"freckles": appearance.freckles, "liner": appearance.liner,
		"stubble": appearance.stubble_amount(), "eye_color": eyes,
		"hairline": SCALP_OVERLAY.amount(HAIR_MODULE_LOOKUP.file_name(_hair_style, appearance.sex),
			haired, HAIRLINE_UNDER_HAIR),
		"brow_style": appearance.brow_style, "brow_thickness": appearance.brow_thickness,
		"liner_wing": appearance.liner_wing, "hair_detail": hair_detail_uniform(),
		"eye_style_paint": eye_style_paint(),
	}
	# Hair-only tiers draw on the original body. Blend a fade into that
	# skin without changing the head, beard or the player's saved dyes.
	var hair_values := values.merged({"lid_closure": _band_seat}, true)
	if _hair_only and _body_skin_color.a > 0.0:
		hair_values["skin_color"] = _body_skin_color
	var beard_values := {"hair_color": beard_colour, "eye_color": eyes,
		"hair_detail": RLHeadLibrary.beard_detail(_beard_style, _beard_edge)}
	if RLHeadLibrary.material_values():
		# Only the instance path drives a moving tail. Material copies must
		# never pick up the head's gaze or bend the beard as the eyes turn.
		hair_values = hair_values.merged({"eye_look": Vector2.ZERO}, true)
		beard_values["eye_look"] = Vector2.ZERO
		values["eye_look"] = _eye_look
		values["lid_closure"] = _lid_closure
		_apply_material_values([[_head_lods, "", values], [_beard_lods, _beard_style, beard_values],
			[_hair_lods, _hair_style, hair_values]])
		return
	for part: Array in [[_head_lods, INSTANCE_UNIFORMS, values], [_beard_lods, ["hair_color", "eye_color", "hair_detail"], beard_values],
			[_hair_lods, HAIR_INSTANCE_UNIFORMS, hair_values]]:
		for level: Array in part[0]:
			for node: Variant in level:
				if not is_instance_valid(node):
					continue
				for uniform_name: String in part[1]:
					(node as MeshInstance3D).set_instance_shader_parameter(uniform_name, (part[2] as Dictionary)[uniform_name])


## The values as material uniforms (RLHeadLibrary.material_values): every
## surface of each part, [levels, style, values], draws the per-face copy of
## its shared material. The body patch keeps the body's material.
func _apply_material_values(parts: Array) -> void:
	for part: Array in parts:
		for level: Array in part[0]:
			for node: Variant in level:
				if not is_instance_valid(node):
					continue
				var mesh_node := node as MeshInstance3D
				for surface: int in mesh_node.mesh.get_surface_count():
					var imported := mesh_node.mesh.surface_get_material(surface)
					if imported == null or _is_body_patch(imported):
						continue
					var shared := RLHeadLibrary.material(imported.resource_name, appearance.sex, str(part[1]), quality)
					if shared != null:
						mesh_node.set_surface_override_material(surface,
							RLHeadLibrary.face_material(shared, part[2] as Dictionary))


## Turns both irises by a look angle (RLFaceExpression.set_look) where the
## values are material uniforms; elsewhere the expression sets the instance
## uniform itself.
func set_eye_look(look: Vector2) -> void:
	if look == _eye_look:
		return
	_eye_look = look
	_apply_colours()


## RLFaceExpression's left blink, right blink, squint and mouth opening on
## renderers using material uniforms. The expression sets instance uniforms
## directly on other renderers.
func set_lid_closure(closure: Vector4) -> void:
	if closure == _lid_closure:
		return
	_lid_closure = closure
	_apply_colours()


## Sets a blend shape by name where the mesh has it. Identity and hair shapes
## only: an `ex_` shape is the expression node's, and is refused here.
static func _set_shape(mesh_node: MeshInstance3D, shape: String, value: float) -> void:
	if shape.begins_with("ex_"):
		return
	var index := shape_index(mesh_node, shape)
	if index >= 0:
		mesh_node.set_blend_shape_value(index, value)


## A blend shape's index on a mesh node, or -1; looked up once per mesh.
static func shape_index(mesh_node: MeshInstance3D, shape: String) -> int:
	var mesh := mesh_node.mesh
	if mesh == null:
		return -1
	var key := mesh.get_instance_id()
	var table: Dictionary = _shape_indices.get(key, {}) as Dictionary
	if table.is_empty():
		for index: int in mesh.get_blend_shape_count():
			table[str(mesh.get_blend_shape_name(index))] = index
		table[""] = -1
		_shape_indices[key] = table
	return int(table.get(shape, -1))
