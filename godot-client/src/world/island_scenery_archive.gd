extends RefCounted
## Worker-only reader for bake_island_scenery.py. A short directory, one
## cell's placements and only its missing models. No rendering resources,
## GLTF import or references to live nodes cross the thread boundary.

const SOURCE := "res://../eloria-assets/maps/continent-v2/_continent_v2/island-scenery.bin"
const MAX_FILE := 32 * 1024 * 1024
const MAX_HEADER := 256 * 1024
const MAX_BLOCK := 1024 * 1024
const MAX_CELL := 5 * 1024 * 1024
const POSE_BYTES := 48
const MAX_INSTANCES := 256

var _checked := false
var _directory := {}
var _start := 0
var _lock := Mutex.new()


func _open(file: FileAccess) -> bool:
	if file.get_length() < 8 or file.get_length() > MAX_FILE or file.get_buffer(4) != "RLS1".to_ascii_buffer():
		return false
	var size := file.get_32()
	if size <= 0 or size > MAX_HEADER or 8 + size > file.get_length():
		return false
	var json := JSON.new()
	if json.parse(file.get_buffer(size).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return false
	var header: Dictionary = json.data
	if not header.get("models") is Array or not header.get("cells") is Dictionary \
			or header.models.size() > 512 or header.cells.size() > 4096:
		return false
	_directory = header
	_start = 8 + size
	return true


static func _entry(row: Variant, fields: int, limit: int, length: int) -> bool:
	if not row is Array or row.size() != fields or not row[0] is String or row[0].length() != 64:
		return false
	for i in range(1, fields):
		var value: Variant = row[i]
		if not (value is int or value is float) or value < 0 or value > MAX_FILE or int(value) != value:
			return false
	return row[2] > 0 and row[2] <= limit and row[1] + row[2] <= length


static func _model(data: PackedByteArray) -> Dictionary:
	if data.size() < 16:
		return {}
	var n := data.decode_u32(0)
	var m := data.decode_u32(4)
	var w := data.decode_u32(8)
	var h := data.decode_u32(12)
	if n < 3 or n > 12288 or m < 3 or m > 49152 or m % 3 != 0 \
			or w < 1 or h < 1 or w > 256 or h > 256:
		return {}
	var end := 16 + n * 32 + m * 4
	var pixels := 0
	var width := w
	var height := h
	while true:
		pixels += 3 * width * height
		if width == 1 and height == 1:
			break
		width = maxi(1, width >> 1)
		height = maxi(1, height >> 1)
	if end + pixels != data.size():
		return {}
	var points := data.slice(16, 16 + n * 12).to_vector3_array()
	var normals := data.slice(16 + n * 12, 16 + n * 24).to_vector3_array()
	var uv := data.slice(16 + n * 24, 16 + n * 32).to_vector2_array()
	for i in n:
		if not points[i].is_finite() or not normals[i].is_finite() or not uv[i].is_finite():
			return {}
	var indices := data.slice(16 + n * 32, end).to_int32_array()
	for index in indices:
		if index < 0 or index >= n:
			return {}
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	return {"arrays": arrays, "width": w, "height": h, "rgb": data.slice(end),
		"bytes": 8192 + n * 64 + m * 4 + pixels * 2, "triangles": m / 3}


func read(path: String, suffix: String, cached: Array) -> Array:
	if not FileAccess.file_exists(SOURCE):
		return []
	var file := FileAccess.open(SOURCE, FileAccess.READ)
	if file == null:
		return []
	# A stream can retire and resume before the previous task completes.
	# Only the directory is shared between reads. File cursors are private.
	_lock.lock()
	if not _checked:
		_open(file)
		_checked = true
	_lock.unlock()
	if _directory.is_empty():
		return []
	var cell: Variant = _directory.cells.get(suffix)
	var length := file.get_length() - _start
	if not _entry(cell, 3, 64 * MAX_INSTANCES, length) or FileAccess.get_sha256(path) != cell[0]:
		return []
	file.seek(_start + int(cell[1]))
	var records := file.get_buffer(int(cell[2]))
	var models: Array = _directory.models
	var groups := []
	var total := 0
	var allocated := 0
	var at := 0
	while at < records.size():
		if at + 8 > records.size():
			return []
		var index := records.decode_u32(at)
		var count := records.decode_u32(at + 4)
		total += count
		at += 8
		var end := at + count * POSE_BYTES
		if index >= models.size() or count == 0 or total > MAX_INSTANCES or end > records.size():
			return []
		var model: Variant = models[index]
		if not _entry(model, 4, MAX_BLOCK, length) or model[3] > MAX_BLOCK or model[3] < 16:
			return []
		var poses := records.slice(at, end).to_vector3_array()
		for i in range(0, poses.size(), 4):
			var basis := Basis(poses[i], poses[i + 1], poses[i + 2])
			if not basis.is_finite() or basis.determinant() <= 0.0 or not poses[i + 3].is_finite():
				return []
		at = end
		var item := {"key": model[0], "poses": poses}
		if not cached.has(model[0]):
			allocated += int(model[3])
			if allocated > MAX_CELL:
				return []
			file.seek(_start + int(model[1]))
			var compressed := file.get_buffer(int(model[2]))
			var raw := compressed.decompress(int(model[3]), FileAccess.COMPRESSION_DEFLATE)
			var decoded := _model(raw)
			if decoded.is_empty():
				return []
			item.merge(decoded)
		groups.append(item)
	return groups
