extends RefCounted
## Shared framing for the live Tab map. Backdrop meshes are not map extents.

const RESOLUTION := 2048
const MARGIN := 1.04
## Metres of the neighbours shown around a continent exterior on the Tab map,
## where their pictures stand and a click walks across the seam.
const NEIGHBOUR_BUFFER_METRES := 96.0

static func bounds_for(manifest: WorldManifest, section_id: String = "") -> AABB:
	var asset: Dictionary = manifest.data.get("asset", {})
	if SecretSections.applies(manifest) and not section_id.is_empty():
		for section: Dictionary in manifest.data.get("sections", []):
			if str(section.get("id", "")) != section_id:
				continue
			var section_bounds: Dictionary = section.get("bounds", {})
			var low: Array = section_bounds.get("min", [])
			var high: Array = section_bounds.get("max", [])
			if low.size() == 2 and high.size() == 2:
				var world_bounds := _bounds(asset.get("bounds", {}))
				return AABB(Vector3(float(low[0]), world_bounds.position.y, float(low[1])),
					Vector3(float(high[0]) - float(low[0]), world_bounds.size.y,
						float(high[1]) - float(low[1])))
	for key: String in ["mapBounds", "playableBounds"]:
		var bounds := _bounds(asset.get(key, {}))
		if bounds.size.x > 0.0 and bounds.size.z > 0.0:
			return bounds
	var bounds := _bounds(asset.get("bounds", {}))
	# Some older packages declare the server's addressable X/Z rectangle
	# instead of playableBounds (notably Sunmane).
	var transform: Dictionary = manifest.data.get("coordinateTransform", {})
	var addressable: Dictionary = transform.get("addressableWorldBounds", {})
	var low: Array = addressable.get("min", [])
	var high: Array = addressable.get("max", [])
	if low.size() == 2 and high.size() == 2:
		return AABB(Vector3(float(low[0]), bounds.position.y, float(low[1])),
			Vector3(float(high[0]) - float(low[0]), bounds.size.y,
				float(high[1]) - float(low[1])))
	return bounds

static func configure(camera: Camera3D, viewport: SubViewport, bounds: AABB, buffer := 0.0) -> void:
	if bounds.size.x <= 0.0 or bounds.size.z <= 0.0:
		return
	if buffer > 0.0:
		bounds = AABB(bounds.position - Vector3(buffer, 0.0, buffer), bounds.size + Vector3(2.0 * buffer, 0.0, 2.0 * buffer))
	# A rectangular interior should fill a rectangular image, without stretching
	# its terrain or wasting half of a square texture on inaccessible space.
	var aspect := bounds.size.x / bounds.size.z
	viewport.size = (Vector2i(RESOLUTION, maxi(1, roundi(RESOLUTION / aspect)))
		if aspect >= 1.0 else Vector2i(maxi(1, roundi(RESOLUTION * aspect)), RESOLUTION))
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.global_position = Vector3(bounds.get_center().x,
		maxf(bounds.end.y + 100.0, 300.0), bounds.get_center().z)
	camera.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	# Account for texture rounding so neither edge gets clipped.
	camera.size = maxf(bounds.size.z,
		bounds.size.x * float(viewport.size.y) / float(viewport.size.x)) * MARGIN
	camera.far = maxf(2500.0, camera.global_position.y - bounds.position.y + 100.0)

static func _bounds(value: Variant) -> AABB:
	if not value is Dictionary:
		return AABB()
	var low: Array = value.get("min", [])
	var high: Array = value.get("max", [])
	if low.size() != 3 or high.size() != 3:
		return AABB()
	var minimum := Vector3(float(low[0]), float(low[1]), float(low[2]))
	var maximum := Vector3(float(high[0]), float(high[1]), float(high[2]))
	return AABB(minimum, maximum - minimum)


## Use the same X/Z bounds for the regional zoom stop and the sidebar picture.
static func section_envelope(manifest: WorldManifest) -> Rect2:
	var region := Rect2()
	for section: Dictionary in manifest.data.get("sections", []):
		var lo: Array = section.bounds.min
		var hi: Array = section.bounds.max
		var rect := Rect2(float(lo[0]), float(lo[1]), float(hi[0])-float(lo[0]), float(hi[1])-float(lo[1]))
		region = region.merge(rect) if region.has_area() else rect
	return region


static func outline(rect: Rect2) -> PackedVector3Array:
	return PackedVector3Array([Vector3(rect.position.x, 0, rect.position.y),
		Vector3(rect.end.x, 0, rect.position.y), Vector3(rect.end.x, 0, rect.end.y),
		Vector3(rect.position.x, 0, rect.end.y)])


static func thumbnail(pictures: Array[Dictionary]) -> Texture2D:
	if pictures.is_empty():
		return null
	if pictures.size() == 1:
		return pictures[0].texture
	var region: Rect2 = pictures[0].extent
	for picture: Dictionary in pictures:
		region = region.merge(picture.extent)
	var scale := 384.0 / maxf(region.size.x, region.size.y)
	var size := Vector2i((region.size * scale).ceil())
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.055, 0.05, 0.04))
	for picture: Dictionary in pictures:
		var rect: Rect2 = picture.extent
		var part := (picture.texture as Texture2D).get_image()
		if part == null or part.is_empty():
			continue
		part.clear_mipmaps()
		part.convert(Image.FORMAT_RGBA8)
		var target := Vector2i((rect.size * scale).round()).max(Vector2i.ONE)
		part.resize(target.x, target.y, Image.INTERPOLATE_LANCZOS)
		image.blit_rect(part, Rect2i(Vector2i.ZERO, target), Vector2i(((rect.position - region.position) * scale).round()))
	return ImageTexture.create_from_image(image)
