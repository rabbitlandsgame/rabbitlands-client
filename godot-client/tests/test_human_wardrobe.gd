extends SceneTree
## The base outfit, boots and trousers can all change independently in game.

const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Fitted := preload("res://src/actors/fitted_human_wardrobe.gd")

var checks := 0
var failures := 0

func _init() -> void:
	_run.call_deferred()

func _expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	for preset: String in ["Mira", "Rowan"]:
		var sex := "female" if preset == "Mira" else "male"
		var look := HumanPortraitPresets.appearance(preset)
		look.merge(HumanPortraitPresets.detail(preset), true)
		var actor := Stage.spawn(stage, sex, look)
		await process_frame
		await _check_outfit(actor, sex)
		actor.free()
	stage.free()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	RLHeadLibrary.clear()
	GlbSceneCache.clear()
	print("Human wardrobe: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func _check_outfit(actor: ReplicatedActor3D, sex: String) -> void:
	var body := actor.get_node("NativeModel").find_child("body", true, false) as MeshInstance3D
	var sleeve_faces := 0
	var neck_faces := 0
	for surface: int in body.mesh.get_surface_count():
		var arrays := body.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i: int in range(0, indices.size(), 3):
			var p := (points[indices[i]] + points[indices[i + 1]] + points[indices[i + 2]]) / 3.0
			if p.y > 1.34 and p.y < 1.53:
				if absf(p.x) < .10:
					neck_faces += 1
				elif absf(p.x) > .14 and absf(p.x) < .23:
					sleeve_faces += 1
	_expect(sleeve_faces == 0 and neck_faces > 80, sex + " covers the old sleeve caps and retains the neck")
	var parts := {}
	var originals := {}
	for part: String in Fitted.PARTS:
		var nodes := actor.find_children(part, "MeshInstance3D", true, false)
		_expect(nodes.size() == 1, sex + " has one " + part)
		if nodes.size() != 1:
			return
		var item := nodes[0] as MeshInstance3D
		parts[part] = item
		originals[part] = item.mesh
		_expect(item.has_meta(Fitted.DYE_READY) and item.skin != null and item.skin.get_bind_count() == 77,
			sex + " uses the fitted and dyeable " + part)
	var boots := parts.wardrobe_boots as MeshInstance3D
	var belt := parts.wardrobe_belt as MeshInstance3D
	var hem := parts.wardrobe_tuck as MeshInstance3D
	var shirt := parts.wardrobe_shirt as MeshInstance3D
	var legwear := parts.wardrobe_pants as MeshInstance3D
	var trim := shirt.get_active_material(0) as StandardMaterial3D
	_expect(trim.detail_enabled and trim.detail_mask != null and trim.detail_albedo != null,
		sex + " confines the shirt embroidery to the trim")
	if trim.detail_mask != null:
		var mask := trim.detail_mask.get_image()
		_expect(mask != null and mask.has_mipmaps(), sex + " filters the trim at distance")
		if mask != null:
			for xy: Vector2i in [Vector2i(32, 7), Vector2i(32, 20), Vector2i(96, 6), Vector2i(111, 94)]:
				_expect(mask.get_pixelv(xy).r > .99, sex + " keeps collar, placket and cuff " + str(xy))
			for xy: Vector2i in [Vector2i(43, 21), Vector2i(84, 23), Vector2i(108, 23)]:
				_expect(mask.get_pixelv(xy).r < .01, sex + " keeps shoulder cloth plain " + str(xy))
	var boot_dye := (boots.get_active_material(0) as StandardMaterial3D).albedo_color
	for leather: MeshInstance3D in [boots, belt]:
		var material := leather.get_active_material(0) as StandardMaterial3D
		_expect(material.detail_enabled and material.detail_albedo == material.albedo_texture and
			material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED,
			sex + " preserves the brass finish and opaque leather on " + str(leather.name))
	# A single swap reuses the cached wardrobe.
	actor.apply_equipment_visuals({4: 195})
	actor.apply_equipment_visuals({})
	for part: String in originals:
		_expect(parts[part].mesh == originals[part], sex + " immediately reuses " + part)
	actor.play_action(&"run", true)
	for outfit: Dictionary in [{}, {6: 247}, {6: 205}, {6: 249}, {4: 220, 6: 249}, {4: 220}, {5: 209, 4: 220},
			{5: 209}, {5: 209, 6: 249}, {4: 230, 6: 224}, {4: 230}, {6: 224},
			{4: 195}, {4: 195, 6: 224}, {4: 195, 6: 247}, {4: 196}, {4: 197}, {4: 198},
			{4: 198, 5: 209}, {4: 199}, {4: 200}, {4: 201}, {4: 202}, {4: 220, 6: 224}, {}]:
		actor.apply_equipment_visuals(outfit)
		actor.animation_player.advance(.04)
		await process_frame
		var label := "%s %s " % [sex, outfit]
		_expect(shirt.visible == not outfit.has(5), label + "shirt")
		_expect(boots.visible == not outfit.has(6), label + "boots")
		var knee_length := int(outfit.get(4, 0)) in range(195, 203)
		var bare_calf := knee_length and outfit.has(6)
		_expect(legwear.visible == (not outfit.has(4) or bare_calf), label + "trousers")
		_expect(belt.visible == ((knee_length or not outfit.has(4)) and not outfit.has(5)), label + "independent belt")
		_expect(hem.visible == (outfit.has(4) and not outfit.has(5)), label + "tucked hem")
		if legwear.visible:
			var footwear := int(outfit.get(6, 0))
			var fit := Vector2(legwear.get_blend_shape_value(0), legwear.get_blend_shape_value(1))
			var wanted := Vector2.RIGHT if footwear == 205 else (Vector2.DOWN if footwear == 247 else Vector2.ZERO)
			_expect(fit == wanted, label + "boot fit survives the animation mixer")
			# TorsoBodyCover cuts indices and keeps the original bounds.
			var arrays := legwear.mesh.surface_get_arrays(0)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var top := -INF
			var bottom := INF
			for vertex: int in arrays[Mesh.ARRAY_INDEX]:
				top = maxf(top, points[vertex].y)
				bottom = minf(bottom, points[vertex].y)
			if outfit.has(6):
				_expect(bottom < .10, label + "calf reaches the shoe")
			else:
				_expect(absf(bottom - .316) < .002, label + "cuff tucked into the tall boot, bottom %f" % bottom)
			if bare_calf:
				_expect(top >= .32 and top < .37, label + "only the cuff extends beneath the legguard, top %f" % top)
		if belt.visible:
			var span := belt.mesh.get_aabb()
			var rise := .017 if sex == "male" else .009
			_expect(span.position.y > 1.04 and span.end.y > 1.10 and absf(span.size.y - .054 - rise) < .003,
				label + "boot swap leaves the waist covered")
			_expect((belt.get_active_material(0) as StandardMaterial3D).albedo_color == boot_dye,
				label + "leather retains its dye")
		if hem.visible:
			# Body refinement can produce a different Mesh for the same cut.
			var long_hem := hem.mesh.get_aabb().position.y < .935
			_expect(long_hem == knee_length, label + "hem follows the belt height")
			_expect((hem.get_active_material(0) as StandardMaterial3D).albedo_color ==
				(shirt.get_active_material(0) as StandardMaterial3D).albedo_color, label + "hem matches shirt")
		if boots.visible:
			var height := boots.mesh.get_aabb().end.y
			var ankle := outfit.has(4) and not knee_length
			_expect(absf(height - .219) < .002 if ankle else height > .36, label + "ankle cut")
			_expect((boots.get_active_material(0) as StandardMaterial3D).albedo_color == boot_dye,
				label + "ankle cut retains boot dye")
		if outfit.has(4):
			var linings := 0
			for piece: Node in actor._equipment_nodes[4]:
				if piece.has_meta("leg_backing_with_boots") and (piece as MeshInstance3D).visible:
					linings += 1
					_expect(bool(piece.get_meta("leg_backing_with_boots")), label + "lining clears the ankle")
			_expect(linings == 1, label + "exactly one leg lining")
	for part: String in originals:
		# A full tour exceeds the shared refinement cache. Even on a miss,
		# every packed stream, morph, index buffer and material must agree.
		var before := originals[part] as ArrayMesh
		var after := parts[part].mesh as ArrayMesh
		_expect(before.get("_surfaces") == after.get("_surfaces"), sex + " restores the original " + part)
