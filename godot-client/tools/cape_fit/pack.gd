extends SceneTree

const Data := preload("res://src/actors/cape_approved_data.gd")
const Fit := preload("res://src/actors/human_cape_fit.gd")

func _init() -> void:
	var place := OS.get_environment("RL_CAPE_STAGE")
	if place.is_empty() or not place.is_absolute_path():
		fail("Set RL_CAPE_STAGE to the absolute path of the staged fits.")
		return
	var archive := PackedByteArray()
	var index := {}
	for key: String in ["shirt", "armor", "rider-shirt", "rider-armor"]:
		var source := FileAccess.open(place.path_join(key + ".compact"), FileAccess.READ)
		if source == null:
			fail("Missing " + key + ".compact")
			return
		var size := source.get_32()
		if size != (2 if key.ends_with("shirt") else 128):
			fail("Unexpected outfit count in " + key)
			return
		var shared := source.get_32()
		var count := source.get_32()
		var top := PackedInt32Array()
		var layout: Array = [vectors(source, shared), vectors(source, shared)]
		for surface: int in 3:
			var length := source.get_32()
			var indices := source.get_32()
			var common := source.get_32()
			top.append(length - common)
			var rows := [source.get_buffer(length * 4).to_int32_array(),
				Data._vectors2(source.get_buffer(length * 8).to_float32_array()),
				source.get_buffer(indices * 4).to_int32_array(),
				source.get_buffer(length * 32).to_int32_array(),
				source.get_buffer(common * 32).to_float32_array()]
			layout.append(rows)
		record(index, archive, key, layout)
		for which: int in size:
			var id := source.get_pascal_string()
			var parts := [vectors(source, count), vectors(source, count)]
			for surface: int in 3:
				parts.append(source.get_buffer(top[surface] * 32).to_float32_array())
			var corrections := Fit.RIDING if key.begins_with("rider-") else Fit.CORRECTIONS
			for _shape: StringName in corrections:
				parts.append(vectors(source, count)) # Position deltas
				parts.append(vectors(source, count)) # Normal deltas
			record(index, archive, id, parts)
		if source.get_position() != source.get_length() or source.get_error() != OK:
			fail("Incomplete or oversized " + key + ".compact")
			return
		source.close()
	if index.size() != 264 or archive.is_empty():
		fail("Missing or duplicate cape fits")
		return
	var dest := FileAccess.open(place.path_join("human-fit.bin"), FileAccess.WRITE)
	if dest == null:
		fail("Cannot open staged output")
		return
	dest.store_buffer(Fit.MAGIC.to_ascii_buffer())
	dest.store_var(index)
	dest.store_buffer(archive)
	print("archive ", dest.get_position(), " bytes, ", index.size(), " records")
	dest.flush()
	if dest.get_error() != OK:
		fail("Could not write staged output")
		return
	dest.close()
	quit()

func fail(reason: String) -> void:
	push_error(reason)
	quit(1)

func record(index: Dictionary, archive: PackedByteArray, key: String, data: Array) -> void:
	var raw := var_to_bytes(data)
	var encoded := raw.compress(FileAccess.COMPRESSION_ZSTD)
	if raw.size() > Fit.MAX_RECORD or encoded.is_empty() or encoded.size() > Fit.MAX_RECORD:
		push_error("Invalid record size for " + key)
		return
	index[key] = Vector3i(archive.size(), encoded.size(), raw.size())
	archive.append_array(encoded)

func vectors(source: FileAccess, n: int) -> PackedVector3Array:
	return Data._vectors3(source.get_buffer(n * 12).to_float32_array())
