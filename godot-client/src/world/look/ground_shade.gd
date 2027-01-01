extends RefCounted
## Contact and seabed fields shared by the painted chunks of a territory.
## The library is in local metres, the terrain vertices in continent metres.
## The package records the latter frame so a crossing or a camera move does
## not slide the shade away from the objects that cast it.

const META := &"look_ground_shade"
const SEA_META := &"look_sea_bed"
const MAX_SIZE := 4096
static var _fields: Dictionary = {}
static var _mutex := Mutex.new()


static func install(root: Node, manifest: WorldManifest) -> void:
	if not root.has_meta(META):
		var shade := _field(manifest, "groundShade", "ground-shade.bin")
		if not shade.is_empty():
			root.set_meta(META, shade)
	sea_bed(root, manifest)


## Original terrain uses this field too, for winter thaw along riverbanks.
static func sea_bed(root: Node, manifest: WorldManifest) -> Dictionary:
	if root.has_meta(SEA_META):
		return root.get_meta(SEA_META)
	if manifest.data.has("seaBed"):
		var bed := _field(manifest, "seaBed", "sea-bed.bin")
		if not bed.is_empty():
			root.set_meta(SEA_META, bed)
			return bed
	return {}


static func _field(manifest: WorldManifest, key: String, filename: String) -> Dictionary:
	var field: Variant = manifest.data.get(key)
	if field is not Dictionary or manifest.source_path.is_empty():
		return {}
	var folder := manifest.source_path.get_base_dir()
	if manifest.asset_id().contains("__chunk_"):
		folder = folder.get_base_dir().get_base_dir()
	return read_field(folder.path_join(filename), field)


static func _valid_size(field: Dictionary) -> Vector2i:
	var channels: Variant = field.get("channels", 1)
	if channels != 1 and channels != 2 and channels != 4:
		return Vector2i.ZERO
	var pair: Variant = field.get("size")
	if pair is not Array or pair.size() != 2 or str(field.get("sha256", "")).length() != 64:
		return Vector2i.ZERO
	for side: Variant in pair:
		if not (side is int or side is float) or not is_finite(float(side)) \
				or side <= 0 or side > MAX_SIZE or side != int(side):
			return Vector2i.ZERO
	return Vector2i(int(pair[0]), int(pair[1]))


## One byte per channel, no mip chain. The streamer reserves the fields once
## per visible territory, even at a landlocked arrival or before a live look
## change. They have no texture sidecars or per-geometry multipliers.
static func resident_costs(manifest: WorldManifest) -> Dictionary:
	var result := {}
	for key: String in ["groundShade", "seaBed"]:
		var field: Variant = manifest.data.get(key)
		if field is Dictionary:
			var size := _valid_size(field)
			if size != Vector2i.ZERO:
				result["island:" + str(field.sha256)] = size.x * size.y * int(field.get("channels", 1))
	return result


static func read_field(path: String, field: Dictionary, mipmaps := false) -> Dictionary:
	for key: String in ["origin", "extent"]:
		var pair: Variant = field.get(key)
		if pair is not Array or pair.size() != 2:
			return {}
		for number: Variant in pair:
			if not (number is int or number is float) or not is_finite(float(number)):
				return {}
	var size := _valid_size(field)
	if size == Vector2i.ZERO or field.extent[0] <= 0 or field.extent[1] <= 0:
		return {}
	var digest := str(field.sha256)
	var channels := int(field.get("channels", 1))
	var identity := "%s/%dx%dx%d/%s" % [digest, size.x, size.y, channels, mipmaps]
	# The first chunk loads and uploads the field. Neither the last chunk
	# leaving nor a revisit should leave an entire island pinned in VRAM.
	_mutex.lock()
	var weak: WeakRef = _fields.get(identity)
	var texture: Texture2D = weak.get_ref() if weak != null else null
	_mutex.unlock()
	if texture == null:
		# Never wait for the disk or rendering thread while holding a lock
		# that a main-thread arrival can also need. A concurrent first
		# arrival may finish its private candidate before this one.
		var candidate := _texture(path, size, digest, channels, mipmaps)
		_mutex.lock()
		weak = _fields.get(identity)
		texture = weak.get_ref() if weak != null else null
		if texture == null and candidate != null:
			texture = candidate
			_fields[identity] = weakref(texture)
		_mutex.unlock()
	if texture == null or texture.get_size() != Vector2(size):
		return {}
	return {"texture": texture, "channels": channels, "bounds": Vector4(field.origin[0], field.origin[1],
		1.0 / field.extent[0], 1.0 / field.extent[1])}


static func _texture(path: String, size: Vector2i, digest: String, channels: int, mipmaps: bool) -> Texture2D:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > size.x * size.y * channels + 65536 or file.get_length() == 0:
		return null
	var bytes := file.get_buffer(file.get_length())
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	if hash.finish().hex_encode() != digest:
		return null
	var samples := bytes.decompress(size.x * size.y * channels, FileAccess.COMPRESSION_DEFLATE)
	if samples.size() != size.x * size.y * channels:
		return null
	var format := Image.FORMAT_RG8 if channels == 2 else Image.FORMAT_R8
	if channels == 4:
		format = Image.FORMAT_RGBA8
	var image := Image.create_from_data(size.x, size.y, false, format, samples)
	if mipmaps:
		image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func bind_material(root: Node, material: ShaderMaterial) -> void:
	if root.has_meta(META):
		var field: Dictionary = root.get_meta(META)
		material.set_shader_parameter(&"look_shade_bounds", field.bounds)
		material.set_shader_parameter(&"look_ground_shade", field.texture)
	if root.has_meta(SEA_META):
		var bed: Dictionary = root.get_meta(SEA_META)
		if bed.channels == 2:
			material.set_shader_parameter(&"look_tide_bounds", bed.bounds)
			material.set_shader_parameter(&"look_tide_map", bed.texture)
