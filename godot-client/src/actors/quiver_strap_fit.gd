extends RefCounted
## Fit a leather band around the worn layers. Build one pressure profile per
## source and outfit. Never backfeed a previous fit into the next change.

const RIDER := preload("res://src/actors/riding_quiver.gd")
const CACHE_LIMIT := 48
const SOURCE_META := &"quiver_authored_mesh"
const LOD_READER := preload("res://src/actors/wardrobe_shirt_fit.gd")
const YOKE := preload("res://src/actors/quiver_yoke.gd")
static var _meshes: Dictionary = {}
static var _envelopes: Dictionary = {}


static func apply(instance: MeshInstance3D, layers: Array,
		skeleton: Skeleton3D, outfit_key: String, armor_layers: int = 0) -> void:
	if instance.mesh == null or skeleton == null:
		return
	if not instance.has_meta(SOURCE_META):
		instance.set_meta(SOURCE_META, instance.mesh)
	var source: Mesh = instance.get_meta(SOURCE_META) as Mesh
	var armor := instance.find_blend_shape_by_name(&"Armor_Clearance")
	if layers.is_empty():
		instance.mesh = source
		if armor >= 0:
			instance.set_blend_shape_value(armor, 0.0)
		return
	var key := "%s|%s" % [source.get_instance_id(), outfit_key]
	if not _meshes.has(key):
		if not _envelopes.has(outfit_key):
			if _envelopes.size() >= CACHE_LIMIT:
				_envelopes.clear()
			_envelopes[outfit_key] = envelope(layers, skeleton, armor_layers)
		if _meshes.size() >= CACHE_LIMIT:
			_meshes.clear()
		var field: Dictionary = _envelopes[outfit_key]
		var weight := 0.0
		if armor >= 0 and armor_layers > 0:
			var depth := float(field.back) / float(field.stature)
			var cap := layers.size() > armor_layers
			weight = clampf((depth - .171) / .105 + (.072 if cap else 0.0), .40 if cap else .345, .885)
		var binding := {}
		if not field.yoke.is_empty() and instance.get_parent() == skeleton:
			binding = CharacterProportions.body_binding(instance.skin, skeleton, instance.transform)
		_meshes[key] = [fit(source, field, armor, weight, layers.size() > armor_layers, instance.skin, binding), weight]
	instance.mesh = _meshes[key][0] as Mesh
	if armor >= 0:
		instance.set_blend_shape_value(armor, float(_meshes[key][1]))


## Measure the final rebound skin in skeleton rest space. Canonical armor is
## stretched by its binds on shorter/wider bodies; reading its raw vertices
## would measure a different wearer and miss both the waist and shoulders.
static func envelope(layers: Array, skeleton: Skeleton3D, armor_layers: int) -> Dictionary:
	var pelvis := skeleton.get_bone_global_rest(skeleton.find_bone("pelvis")).origin.y
	var shoulder := skeleton.get_bone_global_rest(skeleton.find_bone("upperarm_r")).origin.y
	var stature := skeleton.get_bone_global_rest(skeleton.find_bone("Head")).origin.y / 1.568490028858185
	var step := 0.010 * stature
	var low := pelvis - 0.08 * stature
	var high := shoulder + 0.34 * stature
	var half := 0.4 * stature
	var width := int(ceil(2.0 * half / step)) + 1
	var height := int(ceil((high - low) / step)) + 1
	var grid := PackedFloat32Array()
	var pivot := shoulder - .120 * stature
	grid.resize(width * height)
	grid.fill(-INF)
	var back := 0.0
	var riding := false
	var yoke := PackedVector3Array()
	var frame := {}
	for layer: int in layers.size():
		var node := layers[layer] as MeshInstance3D
		if node == null or node.mesh == null or node.skin == null or not node.visible:
			continue
		if layer >= armor_layers and node.has_meta("cape_approved_profile"):
			riding = true
		var tailored := armor_layers > 0 and layer >= armor_layers and node.mesh.has_meta(&"cape_outfit")
		if tailored:
			var sex := str(node.mesh.get_meta(&"cape_outfit")).get_slice("-", 0)
			frame = CharacterProportions.body_frame(skeleton, sex)
		var skin := node.skin
		var matrices: Array[Transform3D] = []
		for bind: int in range(skin.get_bind_count()):
			var bone := skeleton.find_bone(skin.get_bind_name(bind))
			if bone < 0:
				bone = skin.get_bind_bone(bind)
			matrices.append(skeleton.get_bone_global_rest(bone) * skin.get_bind_pose(bind))
		for surface: int in range(node.mesh.get_surface_count()):
			var arrays := node.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if tailored:
				YOKE.sample(vertices, yoke)
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var stride := bones.size() / maxi(vertices.size(), 1)
			if stride == 0:
				continue
			var rest := PackedVector3Array()
			rest.resize(vertices.size())
			for vertex: int in range(vertices.size()):
				var point := Vector3.ZERO
				for slot: int in range(stride):
					var at := vertex * stride + slot
					if weights[at] > 0.0:
						point += (matrices[bones[at]] * vertices[vertex]) * weights[at]
				point = node.transform * point
				if layer < armor_layers and absf(point.x) < .132 * stature and absf(point.y - pivot) < .13 * stature:
					back = maxf(back, -point.z)
				rest[vertex] = _strip(point, pivot, stature)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for corner: int in range(0, indices.size(), 3):
				var a := rest[indices[corner]]
				var b := rest[indices[corner + 1]]
				var c := rest[indices[corner + 2]]
				if minf(a.z, minf(b.z, c.z)) <= 0.0:
					continue
				var determinant := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
				if absf(determinant) < 0.00000001:
					continue
				var left := maxi(0, int(floor((minf(a.x, minf(b.x, c.x)) + half) / step)))
				var right := mini(width - 1, int(ceil((maxf(a.x, maxf(b.x, c.x)) + half) / step)))
				var bottom := maxi(0, int(floor((minf(a.y, minf(b.y, c.y)) - low) / step)))
				var top := mini(height - 1, int(ceil((maxf(a.y, maxf(b.y, c.y)) - low) / step)))
				for row: int in range(bottom, top + 1):
					var y := low + row * step
					for column: int in range(left, right + 1):
						var x := -half + column * step
						var u := ((b.y - c.y) * (x - c.x) + (c.x - b.x) * (y - c.y)) / determinant
						var v := ((c.y - a.y) * (x - c.x) + (a.x - c.x) * (y - c.y)) / determinant
						if u >= 0.0 and v >= 0.0 and u + v <= 1.0:
							var at := row * width + column
							grid[at] = maxf(grid[at], u * a.z + v * b.z + (1.0 - u - v) * c.z)
	return {"grid": grid, "step": step, "low": low, "half": half,
		"width": width, "height": height, "stature": stature,
		"pivot": pivot, "shoulder": shoulder, "back": back, "armor": armor_layers > 0,
		"yoke": yoke, "frame": frame, "riding": riding}


## Unroll the front of the garment into a common strip. Rays go forward at
## the chest, up over the shoulder, and sideways where the belt wraps back.
## Width, travel along the strip and distance from the axis are in meters.
static func _strip(point: Vector3, pivot: float, scale: float) -> Vector3:
	var height := point.y - pivot
	var forward := point.z + .035 * scale
	if height > 0.0:
		if forward < -.12 * scale:
			return Vector3.ZERO
		var distance := atan2(height, forward) * .155 * scale
		return Vector3(point.x, pivot + distance, Vector2(height, forward).length())
	if forward <= 0.0:
		return Vector3.ZERO
	var wrap := 1.0 - smoothstep(-.189 * scale, -.086 * scale, height)
	return Vector3(lerpf(point.x, .16 * scale * atan2(point.x, forward), wrap),
		point.y, lerpf(forward, Vector2(point.x, forward).length(), wrap))


static func _direction(point: Vector3, pivot: float, scale: float) -> Vector3:
	var height := point.y - pivot
	var forward := point.z + .035 * scale
	if height > 0.0:
		return Vector3(0.0, height, forward).normalized()
	var wrap := 1.0 - smoothstep(-.245 * scale, -.105 * scale, height)
	return Vector3.BACK.lerp(Vector3(point.x, 0.0, forward).normalized(), wrap).normalized()


static func _share(point: Vector3, shoulder: float, scale: float) -> float:
	# Leave the case and the lower return to its rear fastener alone.
	var front := smoothstep(0.0, .022 * scale, point.z)
	var roof := smoothstep(-.065 * scale, -.026 * scale, point.y - shoulder)
	roof *= 1.0 - smoothstep(.098 * scale, .12 * scale, point.y - shoulder)
	roof *= smoothstep(-.10 * scale, -.059 * scale, point.z)
	return maxf(front, roof)


static func reach(field: Dictionary, x: float, y: float) -> float:
	var column := int(floor((x + float(field.half)) / float(field.step)))
	var row := int(floor((y - float(field.low)) / float(field.step)))
	var width := int(field.width)
	var height := int(field.height)
	var result := -INF
	var grid: PackedFloat32Array = field.grid
	for dy: int in [0, 1]:
		for dx: int in [0, 1]:
			if column + dx >= 0 and column + dx < width and row + dy >= 0 and row + dy < height:
				result = maxf(result, grid[(row + dy) * width + column + dx])
	return result


static func _posed(source: Mesh, surface: int, armor: int, weight: float, cape: bool) -> PackedVector3Array:
	var base: PackedVector3Array = source.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var points := base.duplicate()
	var relative := source is ArrayMesh and (source as ArrayMesh).blend_shape_mode == Mesh.BLEND_SHAPE_MODE_RELATIVE
	var shapes := source.surface_get_blend_shape_arrays(surface)
	for shape: int in shapes.size():
		var w := weight if shape == armor else 0.0
		if cape and source.get_blend_shape_name(shape) == &"Cape_Clearance":
			w = 1.0
		if w <= 0.0:
			continue
		var deltas: PackedVector3Array = shapes[shape][Mesh.ARRAY_VERTEX]
		for i: int in points.size():
			points[i] += w * (deltas[i] if relative else deltas[i] - base[i])
	return points


## Heavy armor moves with the upper torso farther down the ribs than
## a shirt. Use that weight distribution on the front of the sling, easing
## back to the imported skin at the shoulder and both case attachments.
static func _follow_armor(arrays: Array, skin: Skin, stature: float) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	if skin == null or weights.size() != 4 * vertices.size():
		return
	var targets: Array[StringName] = [&"pelvis", &"spine_02", &"spine_03"]
	var indices := PackedInt32Array([-1, -1, -1])
	for i: int in skin.get_bind_count():
		var want := targets.find(skin.get_bind_name(i))
		if want != -1:
			indices[want] = i
	if -1 in indices:
		return
	for i: int in vertices.size():
		var p := vertices[i] / stature
		var share := smoothstep(-.090, .025, p.z) * (1.0 - smoothstep(1.309, 1.392, p.y))
		if share <= .0001:
			continue
		var base := i * 4
		var old := Vector3.ZERO
		var other := 0.0
		var slot := 0
		for j: int in range(base, base + 4):
			var index := indices.find(bones[j])
			if index >= 0:
				old[index] += weights[j]
			elif weights[j] > other:
				slot = bones[j]
				other = weights[j]
		var mass := 1.0 - other
		var pelvis := .60 * (1.0 - smoothstep(1.001,1.147,p.y))
		var high := .49 * smoothstep(1.005,1.164,p.y) + .48 * smoothstep(1.205,1.346,p.y)
		var profile := Vector3(pelvis, 1.0 - pelvis - high, high)
		var result := old.lerp(profile, share * .925)
		result *= mass / maxf(.0001, result.x + result.y + result.z)
		for j: int in 3:
			bones[base + j] = indices[j]
			weights[base + j] = result[j]
		bones[base + 3] = slot
		weights[base + 3] = other
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights


static func fit(source: Mesh, field: Dictionary, armor: int, weight: float, cape: bool,
		skin: Skin, binding := {}) -> Mesh:
	var step := float(field.step)
	var low := float(field.low)
	var stature := float(field.stature)
	var pivot := float(field.pivot)
	var shoulder := float(field.shoulder)
	var pushes := PackedFloat32Array()
	pushes.resize(int(field.height))
	pushes.fill(0.0)
	# Move a whole cross-section together. Projecting each vertex onto the
	# armor surface separately would flatten the buckle and turn seams inside out.
	var shapes_by_surface: Array[PackedVector3Array] = []
	for surface: int in range(source.get_surface_count()):
		var vertices: PackedVector3Array = source.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		var worn := _posed(source, surface, armor, weight, cape)
		shapes_by_surface.append(worn)
		for vertex: int in vertices.size():
			var point := worn[vertex]
			if _share(vertices[vertex], shoulder, stature) <= .05:
				continue
			var strip := _strip(point, pivot, stature)
			var row := int(round((strip.y - low) / step))
			if row < 0 or row >= pushes.size():
				continue
			var depth := reach(field, strip.x, strip.y)
			if is_finite(depth):
				var chest := smoothstep(-.196, -.108, (strip.y - pivot) / stature)
				chest *= 1.0 - smoothstep(-.058, .09, (strip.y - pivot) / stature)
				var margin := (.011 + .011 * smoothstep(.02, .16, (strip.y - pivot) / stature)) * stature
				if field.armor:
					margin += (.003 * chest - .006 * smoothstep(.06, .20, (strip.y - pivot) / stature)) * stature
				pushes[row] = maxf(pushes[row], minf(depth + margin - strip.z, .112 * stature))
	# Spread the required clearance gently along the band. Buckles keep their
	# relief and the strap bends smoothly around a breastplate or a thick collar.
	for row: int in range(1, pushes.size()):
		pushes[row] = maxf(pushes[row], pushes[row - 1] - step * 0.505)
	for row: int in range(pushes.size() - 2, -1, -1):
		pushes[row] = maxf(pushes[row], pushes[row + 1] - step * 0.505)
	# Round off small ridges in the measured surface.
	for pass_index: int in range(3):
		var previous := pushes.duplicate()
		for row: int in range(1, pushes.size() - 1):
			pushes[row] = (previous[row - 1] + 2.0 * previous[row] + previous[row + 1]) * .25
	var moved := false
	var result := ArrayMesh.new()
	result.resource_name = source.resource_name + " Chest Strap Fit"
	for shape: int in range(source.get_blend_shape_count()):
		result.add_blend_shape(source.get_blend_shape_name(shape))
	if source is ArrayMesh:
		result.blend_shape_mode = (source as ArrayMesh).blend_shape_mode
	var wrap := -1
	if weight > 0.0 and cape and not binding.is_empty() and not field.frame.is_empty() \
			and armor >= 0 and result.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
		for index: int in result.get_blend_shape_count():
			if result.get_blend_shape_name(index) == &"Cape_Clearance":
				wrap = index
	if wrap >= 0:
		result.add_blend_shape(YOKE.RELAX)
	var riding := -1
	if cape and armor >= 0 and field.get("riding", false) \
			and result.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
		for shape: int in source.get_blend_shape_count():
			if source.get_blend_shape_name(shape) == &"Cape_Clearance":
				riding = shape
				result.add_blend_shape(RIDER.SHAPE)
				break
	for surface: int in range(source.get_surface_count()):
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if weight > 0.0:
			_follow_armor(arrays, skin, stature)
			moved = true
		var offsets := PackedVector3Array()
		offsets.resize(vertices.size())
		offsets.fill(Vector3.ZERO)
		for vertex: int in range(vertices.size()):
			var point := shapes_by_surface[surface][vertex]
			var share := _share(vertices[vertex], shoulder, stature)
			if share <= 0.0:
				continue
			var strip := _strip(point, pivot, stature)
			var at := clampf((strip.y - low) / step, 0.0, float(pushes.size() - 1))
			var from := int(floor(at))
			var push := lerpf(pushes[from], pushes[mini(from + 1, pushes.size() - 1)], at - from)
			var side := smoothstep(.036, .162, point.x / stature)
			side *= 1.0 - smoothstep(-.08, .026, (point.y - pivot) / stature)
			var extra := 0.0
			if field.armor:
				extra = side * stature * (.010 + .004 * smoothstep(.04, .113, point.z / stature))
			if (push + extra) * share > 0.00001:
				offsets[vertex] = _direction(point, pivot, stature) * (push + extra) * share
				vertices[vertex] += offsets[vertex]
				moved = true
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var shapes := source.surface_get_blend_shape_arrays(surface)
		if result.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
			# Normalized shapes carry complete positions. Apply the same cloth
			# offset to them or selecting the cape shape would undo the armor fit.
			for shape_arrays: Array in shapes:
				var points: PackedVector3Array = shape_arrays[Mesh.ARRAY_VERTEX]
				for vertex: int in range(points.size()):
					points[vertex] += offsets[vertex]
				shape_arrays[Mesh.ARRAY_VERTEX] = points
		if wrap >= 0:
			var rest := []
			rest.resize(Mesh.ARRAY_MAX)
			for attribute: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT]:
				if arrays[attribute] != null:
					rest[attribute] = arrays[attribute].duplicate()
			YOKE.fit(field, binding, arrays, shapes[wrap], shapes[armor], weight, rest)
			shapes.append(rest)
		if riding >= 0:
			shapes.append(RIDER.fit(arrays, shapes[riding], shapes[armor], weight, stature))
			moved = true
		result.add_surface_from_arrays(source.surface_get_primitive_type(surface), arrays,
			shapes, LOD_READER._surface_lods(source, surface),
			source.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		result.surface_set_material(surface, source.surface_get_material(surface))
		result.surface_set_name(surface, source.surface_get_name(surface))
	return result if moved else source
