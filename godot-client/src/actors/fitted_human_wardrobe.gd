extends RefCounted
## The fitted shirt files also carry the trousers, boots, belt and a skin
## with articulated hands on the same binds. Keep the belt
## separate so swapping either lower slot never opens the waist.
const FEMALE := "res://assets/actors/native/races/luminous_female.glb"
const MALE := "res://assets/actors/native/races/luminous_male.glb"
const FITTED := {
	FEMALE: "res://assets/actors/native/races/luminous_female_shirt.glb",
	MALE: "res://assets/actors/native/races/luminous_male_shirt.glb",
}
const APPLIED := &"female_shirt_neckline"
const DYE_READY := &"wardrobe_dye_ready"
const BOOT_CUTS := &"fitted_boot_cuts"
const HEM_CUTS := &"fitted_hem_cuts"
const KNEE_LENGTH := .30
const PARTS := ["wardrobe_shirt", "wardrobe_pants", "wardrobe_boots", "wardrobe_belt", "wardrobe_tuck"]
const ALTERNATES := ["wardrobe_shoes", "wardrobe_long_tuck", "fitted_skin"]
static var _meshes: Dictionary = {}
static var _lighting: Dictionary = {}
const FINISH := "res://assets/actors/wardrobe_finish/"

## Two shared UV layouts per body. Keep the player's albedo tint and the
## original buckle mask. Mip-mapped threads disappear into the cloth at range.
static func finish(material: StandardMaterial3D, part: StringName, sex: String) -> void:
	if sex not in ["male", "female"] or part not in PARTS:
		return
	var top := part in [&"wardrobe_shirt", &"wardrobe_tuck"]
	var atlas := sex + ("_shirt_n" if top else "_leather_n")
	if not _lighting.has(atlas):
		_lighting[atlas] = load(FINISH + atlas + ".png")
	material.normal_texture = _lighting[atlas]
	material.normal_enabled = true
	material.normal_scale = .56 if top or part == &"wardrobe_pants" else .44
	if top:
		var thread := sex + "_thread"
		if not _lighting.has(thread):
			_lighting[thread] = load(FINISH + thread + ".png")
		material.detail_albedo = _lighting[thread]
		material.detail_mask = _thread_mask()
		material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		material.detail_enabled = true
		material.metallic_specular = .19
		material.roughness = .82

static func _thread_mask() -> Texture2D:
	if not _lighting.has("thread_mask"):
		# Front and back collar, narrow placket, then cuffs. Both shirt
		# atlases reserve these UV islands for embroidery. Nearby shoulder
		# darts share the same atlas and must take the base cloth dye.
		var mask := Image.create(128, 128, false, Image.FORMAT_L8)
		mask.fill(Color.BLACK)
		for rect: Rect2i in [Rect2i(19, 2, 26, 15), Rect2i(24, 17, 16, 16),
				Rect2i(83, 2, 26, 15), Rect2i(104, 62, 16, 66)]:
			mask.fill_rect(rect, Color.WHITE)
		mask.generate_mipmaps()
		_lighting.thread_mask = ImageTexture.create_from_image(mask)
	return _lighting.thread_mask

static func fit_trousers(node: MeshInstance3D, footwear: int) -> void:
	# Tall plate curves toward the shin well above the toe. Narrow
	# leather cuffs need a smaller correction, centered on the calf.
	var plate := footwear in [109, 201, 202] or (footwear >= 240 and footwear <= 247)
	var cuff := footwear in [110, 112, 225, 230, 232, 233, 236, 237, 238] or (footwear >= 192 and footwear <= 223)
	node.set_blend_shape_value(0, 1.0 if cuff and not plate else 0.0)
	node.set_blend_shape_value(1, 1.0 if plate else 0.0)

## Only on a fresh rebound of the leg lining. Keep its waist inside the
## belt, including in a bent pose. The garment and actor keep their
## authored binds and all instances can share the finished Skin.
static func fit_lining(lining: Skin, legwear: int) -> void:
	var waist := Transform3D(Basis.from_scale(Vector3(.88, 1.0, .80)), Vector3.ZERO)
	for index: int in lining.get_bind_count():
		var bone := lining.get_bind_name(index)
		if bone in [&"pelvis", &"spine_01", &"spine_02", &"spine_03"]:
			lining.set_bind_pose(index, lining.get_bind_pose(index) * waist)
		elif legwear == 200 and bone in [&"thigh_l", &"thigh_r"]:
			# Amethyst's sculpted inseams sit inside the generic backing.
			# Inset the backing around each thigh in garment space, keeping
			# the waist, knee and both fitted boot cuts independent.
			var axis := Vector3(.099 if bone == &"thigh_l" else -.099, 0, .003)
			var inset := Basis.from_scale(Vector3(.40, 1.0, .45))
			var tuck := Transform3D(inset, axis - inset * axis)
			lining.set_bind_pose(index, lining.get_bind_pose(index) * tuck)

static func clear() -> void:
	_meshes.clear()
	_lighting.clear()

static func cover_skin(model: Node3D, active: bool) -> void:
	var body := model.find_child("body", true, false) as MeshInstance3D
	if body != null and body.mesh != null:
		var material := body.get_active_material(0) as ShaderMaterial
		if material != null:
			material.set_shader_parameter("smooth_shirt_neckline", active and bool(model.get_meta(APPLIED, false)))

static func apply(model: Node3D, path: String) -> Mesh:
	if not path.begins_with("res://"):
		# With a packed project, globalize_path can return a bare assets/
		# path and localize_path leaves it unchanged. FITTED uses res:// keys.
		path = path.replace("\\", "/")
		path = "res://" + path if path.begins_with("assets/") else ProjectSettings.localize_path(path)
	if not FITTED.has(path):
		return null
	if not _meshes.has(path):
		var candidate := GlbSceneCache.instantiate(FITTED[path])
		if candidate == null:
			push_error("Missing fitted wardrobe for " + path)
			return null
		var pieces := {}
		for part: String in PARTS + ALTERNATES:
			var garment := candidate.find_child(part, true, false) as MeshInstance3D
			if garment != null and garment.mesh != null:
				pieces[part] = garment.mesh
		candidate.free()
		if pieces.size() != PARTS.size() + ALTERNATES.size():
			push_error("Incomplete fitted wardrobe for " + path)
			return null
		_meshes[path] = pieces
	var boots := model.find_child("wardrobe_boots", true, false) as MeshInstance3D
	if boots == null:
		return null
	for part: String in PARTS:
		var node := model.find_child(part, true, false) as MeshInstance3D
		if node == null and part in ["wardrobe_belt", "wardrobe_tuck"]:
			node = MeshInstance3D.new()
			node.name = part
			node.visible = part != "wardrobe_tuck"
			node.skin = boots.skin
			node.skeleton = boots.skeleton
			node.transform = boots.transform
			boots.get_parent().add_child(node)
		if node != null:
			node.mesh = _meshes[path][part]
			node.set_meta(DYE_READY, true)
			if part == "wardrobe_tuck":
				node.set_meta(HEM_CUTS, [node.mesh, _meshes[path].wardrobe_long_tuck])
	boots.set_meta(BOOT_CUTS, [_meshes[path].wardrobe_boots, _meshes[path].wardrobe_shoes])
	if path == FEMALE:
		model.set_meta(APPLIED, true)
	return _meshes[path].fitted_skin
