extends SceneTree
## Exercise combined generated armor through the real attachment path.
## Optional user argument: directory containing candidate leg/boot/head GLBs.

var failures := 0
var checks := 0

const FACE_DEFAULT := 0
const FACE_RETAIN := 1
const FACE_REMOVE := -1

func _init() -> void:
	call_deferred("run")

func expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func verify_body(actor: ReplicatedActor3D, active: Dictionary, outfit: String) -> void:
	var label := outfit
	var regions: Array = []
	var human := actor.rig_name() in ["luminous_male", "luminous_female"]
	var trouser_regions: Array = []
	var backing_parts: Array = []
	var open_throat := 0.0
	for part: int in active:
		for piece: Node in actor._equipment_nodes.get(part, []):
			if piece.has_meta("replaces_torso_body") and not piece.has_meta("generated_body_cover"):
				regions.append(Vector3(.95, 1.535, .665))
				trouser_regions.append(regions.back())
				backing_parts.append(part)
			if piece.has_meta("generated_body_cover"):
				var region: Vector3 = piece.get_meta("generated_body_cover")
				regions.append(region)
				if part != 6:
					if part == 4 and region.x >= .30:
						region = Vector3(region.x + .024, 1.2, region.z)
					trouser_regions.append(region)
				backing_parts.append(part)
			if piece.has_meta("generated_open_throat"):
				open_throat = float(piece.get_meta("generated_open_throat"))
	for part: int in [4, 5, 6]:
		expect(backing_parts.has(part) == active.has(part), label + " backing metadata for slot " + str(part))
	var visible_boot_backings := 0
	for piece: Node in actor._equipment_nodes.get(6, []):
		if piece.has_meta("boot_backing_with_legs"):
			var expected_visible := bool(piece.get_meta("boot_backing_with_legs")) == (human or active.has(4))
			expect((piece as MeshInstance3D).visible == expected_visible, label + " chooses the matching cuff lining")
			visible_boot_backings += int((piece as MeshInstance3D).visible)
	if active.has(6):
		expect(visible_boot_backings == 1, label + " has exactly one boot lining")
	var visible_leg_backings := 0
	for piece: Node in actor._equipment_nodes.get(4, []):
		if piece.has_meta("leg_backing_with_boots"):
			var expected_visible := bool(piece.get_meta("leg_backing_with_boots")) == (human or active.has(6))
			expect((piece as MeshInstance3D).visible == expected_visible, label + " chooses the matching trouser hem")
			visible_leg_backings += int((piece as MeshInstance3D).visible)
	if active.has(4):
		expect(visible_leg_backings == 1, label + " has exactly one trouser lining")
	var changed := 0
	var removed := 0
	var retained := 0
	var collar_cover := false
	for region: Vector3 in regions:
		collar_cover = collar_cover or (TorsoBodyCover.NECK_ENVELOPE_MIN_Y > region.x
			and TorsoBodyCover.NECK_ENVELOPE_MIN_Y < region.y and region.z > 0.0)
	for node: Node in actor.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.name.to_lower() in ["hair", "eyes"]:
			expect(not instance.has_meta("uncovered_body_mesh"), "hair and eyes stay intact")
		if not instance.has_meta("uncovered_body_mesh"):
			continue
		var original := instance.get_meta("uncovered_body_mesh") as Mesh
		var name := instance.name.to_lower()
		var fitted := instance.get_meta(CharacterProportions.BODY_SOURCE_META, instance.mesh) as Mesh
		# The head cuts and fits the result of the clothing pass. Check the
		# exact underlying resources before those independent operations.
		if instance.has_meta(RLHeadBodyCut.SOURCE_META):
			fitted = instance.get_meta(RLHeadBodyCut.SOURCE_META) as Mesh
		var area := regions.duplicate()
		if human and name == "wardrobe_pants":
			area = trouser_regions.duplicate()
			if not active.has(4) and not active.has(6):
				area.append(Vector3(0.0, .316, .20))
		if human and name == "body":
			area.append(Vector3(1.0, 1.19, .20))
			area.append(Vector4(1.34, 1.53, .23, .14))
			if actor.rig_name() == "luminous_male":
				area.append(Vector3(.35, .38, .16))
		label = outfit + " / " + name
		if area.is_empty():
			expect(fitted == original, label + " exact resource restored")
			continue
		changed += int(fitted != original)
		var transform := actor._native_skeleton.global_transform.affine_inverse() * instance.global_transform
		var fragments: Array[Dictionary] = []
		if name == "body" and open_throat > 0.0 and collar_cover:
			var passes: Array[Dictionary] = []
			for surface: int in original.get_surface_count():
				var rows := original.surface_get_arrays(surface)
				passes.append({"vertices": rows[Mesh.ARRAY_VERTEX], "source": rows[Mesh.ARRAY_INDEX]})
			fragments = TorsoBodyCover.chest_fragments(original, transform, actor.rig_fit_scale(), passes)
		for surface: int in range(original.get_surface_count()):
			var detached := fragments[surface] if not fragments.is_empty() else {}
			var before := original.surface_get_arrays(surface)
			var after := fitted.surface_get_arrays(surface)
			var material := original.surface_get_material(surface)
			var bridge_surface := (material != null
				and material.resource_name == "Shared neck bridge")
			# A race's "Shared neck bridge" surfaces are cut like the rest of the
			# body: no position moves and no face goes beyond the per-face rule.
			for field: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
				expect(before[field] == after[field], label + " preserves vertex data " + str(field))
			# ArrayMesh repacks octahedral normals when rebuilding an index buffer.
			# Allow its quantization, but no change in surface direction.
			var before_normals: PackedVector3Array = before[Mesh.ARRAY_NORMAL]
			var after_normals: PackedVector3Array = after[Mesh.ARRAY_NORMAL]
			var normal_error := 0.0
			for i: int in range(before_normals.size()):
				normal_error = maxf(normal_error, before_normals[i].distance_to(after_normals[i]))
			expect(normal_error < .0002, label + " normal quantization " + str(normal_error))
			var vertices: PackedVector3Array = before[Mesh.ARRAY_VERTEX]
			var expected := PackedInt32Array()
			var indices: PackedInt32Array = before[Mesh.ARRAY_INDEX]
			for i: int in range(0, indices.size(), 3):
				var center := transform * ((vertices[indices[i]] + vertices[indices[i + 1]] + vertices[indices[i + 2]]) / 3.0)
				center /= actor.rig_fit_scale()
				var covered := false
				for region: Variant in area:
					covered = covered or (center.y > region.x and center.y < region.y and absf(center.x) < region.z
						and (region is Vector3 or absf(center.x) > region.w))
				# A torso replaces the complete default collar, including its
				# few tips above the chest band's upper bound.
				if active.has(5) and instance.name.to_lower() == "wardrobe_shirt":
					covered = covered or (center.y > 1.40 and center.y < 1.65 and absf(center.x) < .20)
				var disposition := protected_face_disposition(instance, before, indices, i,
					transform, actor.rig_fit_scale(), collar_cover, bridge_surface, covered, open_throat)
				if disposition == FACE_RETAIN:
					covered = false
				elif disposition == FACE_REMOVE:
					covered = true
				if actor.rig_name().begins_with("ssarathi_") and TorsoBodyCover.is_tail(center):
					covered = false
				# Independent anatomical sentinel: the posterior tail core must
				# survive every outfit/removal order, regardless of band metadata.
				if actor.rig_name().begins_with("ssarathi_") and center.z < -.35 and center.y < .90:
					expect(not covered, label + " preserves the posterior tail core")
				if instance.name.to_lower() == "body" and not collar_cover \
						and center.y > TorsoBodyCover.NECK_ENVELOPE_MIN_Y \
						and absf(center.x) < TorsoBodyCover.NECK_ENVELOPE_HALF_WIDTH:
					# The Human sleeve cap band starts 14 cm from center.
					if human and absf(center.x) > .14 and center.y < 1.53:
						expect(covered or disposition == FACE_RETAIN, label + " clears the old sleeve end cap")
					else:
						expect(not covered, label + " leaves the neck intact without torso coverage")
				if detached.has(indices[i]) or detached.has(indices[i + 1]) or detached.has(indices[i + 2]):
					covered = true
				if covered:
					removed += 1
				else:
					retained += 1
					expected.append_array(indices.slice(i, i + 3))
			if expected.is_empty():
				expected = PackedInt32Array([0, 0, 0])
			expect(after[Mesh.ARRAY_INDEX] == expected, label + " retains exactly the uncovered triangles")
	if not regions.is_empty():
		expect(changed > 0 and removed > 20 and retained > 20, label + " has active, bounded clothing replacement")

## Whether this run draws the RL head for a Human at High (the renderer
## supports it and RL_HEADS is not classic). Otherwise develop's expectations
## hold unchanged, whatever the actor built.
static func rl_heads_on() -> bool:
	return ReplicatedActor3D.rl_heads_renderer_supported() and not ReplicatedActor3D.rl_heads_classic()

func run() -> void:
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))["models"]
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	var candidate_args := OS.get_cmdline_user_args()
	if not candidate_args.is_empty():
		for key: String in equipment["models"]:
			if int(key.get_slice(":", 0)) not in [3, 4, 6]:
				continue
			var entry: Dictionary = equipment["models"][key]
			var path := candidate_args[0].path_join(str(entry.get("scene", "")).get_file())
			if FileAccess.file_exists(path):
				entry["scene"] = path
	var sets: Array = [
		["legendary_hero_cuirass_01", "legendary_leg_armor_01", "legendary_sabatons_01", "legendary_eloria_helm_01"],
		["amberwood_woodland_cuirass_04", "amberwood_woodland_legguards_04", "amberwood_woodland_boots_04", "amberwood_forest_helm_04"],
		["eloria_arcane_armor_03", "arcane_leg_armor_03", "arcane_fantasy_boots_03", "arcane_ethereal_circlet_03"]]
	var outfits: Array = []
	for slugs: Array in sets:
		var outfit: Dictionary = {}
		for key: String in equipment["models"]:
			var scene: String = equipment["models"][key].get("scene", "")
			if scene.get_file().get_basename() in slugs:
				outfit[int(key.get_slice(":", 0))] = int(key.get_slice(":", 1))
		expect(outfit.size() == 4, "complete outfit resolves in catalog")
		outfits.append(outfit)
	var races := 0
	var transitions := 0
	for path: String in DirAccess.get_files_at("res://assets/actors/native/races"):
		if not path.ends_with(".glb") or not models.has(path.get_basename()):
			continue
		var race := path.get_basename()
		var actor := ReplicatedActor3D.new()
		root.add_child(actor)
		var config: Dictionary = models[race]
		var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(config["animationMap"]))
		var errors := actor.configure({"actor_id": 992, "x": 0, "y": 0, "rotation": 0,
			"kind": 1, "name": race, "appearance": {}, "equipment_visuals": {}},
			CoordinateAdapter.new({"walkingHeight": 0.0}), config, animations, equipment)
		expect(errors.is_empty(), race + " configures: " + str(errors))
		var initial_hair: Dictionary = {}
		for node: Node in actor.find_children("*", "MeshInstance3D", true, false):
			if node.name.to_lower() in ["hair", "scalp"]:
				initial_hair[node.get_instance_id()] = (node as MeshInstance3D).visible
		for outfit: Dictionary in outfits:
			# Every single slot, then two different removal orders from a full set.
			var states: Array = [{4: outfit[4]}, {6: outfit[6]}, {3: outfit[3]}, outfit,
				{3: outfit[3], 5: outfit[5], 6: outfit[6]}, {3: outfit[3], 6: outfit[6]}, {},
				outfit, {3: outfit[3], 4: outfit[4], 5: outfit[5]}, {4: outfit[4]}, {}]
			for active: Dictionary in states:
				actor.apply_equipment_visuals(active)
				verify_body(actor, active, race + " " + str(active.keys()))
				var covered_hair := active.has(3) and int(active[3]) != int(outfits[2][3])
				# A show policy keeps the scalp with the visible features,
				# including on a body with no separate race_feature_head.
				var covered_scalp := covered_hair
				if covered_hair:
					var helmet: Dictionary = equipment["models"]["3:%d" % int(active[3])]
					covered_scalp = helmet.get("raceFeatures") != "show" and helmet.get("scalp") != "show"
				for node: Node in actor.find_children("*", "MeshInstance3D", true, false):
					var mesh := node as MeshInstance3D
					if mesh.name.to_lower() in ["hair", "scalp"]:
						var covered := covered_scalp if mesh.name.to_lower() == "scalp" else covered_hair
						expect(mesh.visible == (bool(initial_hair[mesh.get_instance_id()]) and not covered), race + " restores sculpted hair visibility")
					if mesh.name.to_lower() == "eyes":
						# Under the RL head (a Human at High) the head draws its own eyes.
						var rl_head: RLHeadRig = actor.rl_head() if rl_heads_on() else null
						expect(mesh.visible != (rl_head != null), race + " preserves eyes")
						if rl_head != null:
							var head: Array = rl_head.mesh_nodes()["head"]
							expect(not head.is_empty() and (head[0][0] as MeshInstance3D).is_visible_in_tree(),
								race + " keeps the RL head's eyes")
				for node: Node in actor._native_skeleton.get_children():
					if node.name.begins_with("AppearanceHair_"):
						expect((node as Node3D).visible != covered_hair, race + " restores chosen hairstyle for circlets and unequip")
				transitions += 1
		actor.free()
		races += 1
		print("ARMOR COVER: %s complete, %d failures" % [race, failures])
	expect(races == 16, "all sixteen rigs exercised")
	RLHeadLibrary.cancel_warm()
	while RLHeadLibrary.warming():
		await process_frame
	await process_frame
	ReplicatedActor3D.clear_static_caches()
	NativeAnimationImporter.clear()
	GlbSceneCache.clear()
	RLHeadLibrary.clear()
	await process_frame
	await process_frame
	expect(Node.get_orphan_node_ids().is_empty(), "no orphan nodes after removing the final outfit")
	print("ARMOR COVER: %d races, %d transitions, %d checks, %d failures" % [races, transitions, checks, failures])
	quit.call_deferred(1 if failures else 0)

func protected_face_disposition(instance: MeshInstance3D, arrays: Array,
		ids: PackedInt32Array, start: int, transform: Transform3D, fit: float,
		collar_cover: bool, bridge_surface: bool, covered: bool, open_throat: float = 0.0) -> int:
	if instance.name.to_lower() not in ["body", "char1", "mesh_node"] or instance.skin == null:
		return FACE_DEFAULT
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var stride: int = bones.size()/vertices.size()
	var all_corners_protected := true
	var lowest_corner_weight := 1.0
	for corner: int in range(3):
		var corner_weight := 0.0
		for slot: int in range(stride):
			var offset := ids[start+corner]*stride+slot
			var bone_name := instance.skin.get_bind_name(bones[offset])
			if bone_name.is_empty():
				var skeleton := instance.get_node(instance.skeleton) as Skeleton3D
				bone_name = skeleton.get_bone_name(instance.skin.get_bind_bone(bones[offset]))
			if bone_name in [&"Head", &"neck_01"]:
				corner_weight += weights[offset]
		all_corners_protected = all_corners_protected and corner_weight > .5
		lowest_corner_weight = minf(lowest_corner_weight, corner_weight)
	var center := (vertices[ids[start]] + vertices[ids[start+1]]
		+ vertices[ids[start+2]]) / 3.0
	center = (transform * center) / fit
	var neck_envelope := (collar_cover
		and covered
		and center.y > TorsoBodyCover.NECK_ENVELOPE_MIN_Y
		and absf(center.x) < TorsoBodyCover.NECK_ENVELOPE_HALF_WIDTH)
	# Inside the collar every face, a race's "Shared neck bridge" included,
	# stays only while every corner keeps over half its Head/neck_01 weight,
	# except the bridge's throat: in front of the canonical neck_01
	# (0, 1.452, -.051) -> Head (0, 1.568, .011) axis a quarter of that weight
	# keeps a bridge face.
	# A torso naming its lining's open neckline (bodyCover's fourth value)
	# keeps the throat in front of that axis within 13 cm of the midline, from
	# 1 cm below the neckline, which rises 1.5 per metre beyond 8 cm.
	if (neck_envelope and open_throat > 0.0 and absf(center.x) < .13
			and center.z >= lerpf(-.051, .011, (center.y - 1.452) / (1.568 - 1.452))
			and center.y > open_throat + 1.5 * maxf(0.0, absf(center.x) - .08) - .01):
		return FACE_RETAIN
	if (neck_envelope and bridge_surface
			and center.z >= lerpf(-.051, .011, (center.y - 1.452) / (1.568 - 1.452))):
		return FACE_RETAIN if lowest_corner_weight > .25 else FACE_REMOVE
	var protected_face := all_corners_protected
	if neck_envelope:
		return FACE_RETAIN if protected_face else FACE_REMOVE
	return FACE_RETAIN if protected_face else FACE_DEFAULT
