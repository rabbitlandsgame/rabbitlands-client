extends RefCounted
## A door can open before the destination scene exists. Keep just the named
## areas so the arrival tile and the live map can use the same lookup.

var names: Dictionary = {}
var _areas: Array[Rect2] = []
var _ids := PackedStringArray()

func _init(data: Dictionary) -> void:
	var margin := SecretSections.MARGIN if data.get("secret", false) or data.get("sectioned", false) else 0.0
	var sections: Variant = data.get("sections", [])
	if not sections is Array:
		return
	for section: Variant in sections:
		if not section is Dictionary:
			continue
		var id := str(section.get("id", ""))
		var title := str(section.get("name", "")).strip_edges()
		if id.is_empty() or title.is_empty():
			continue
		names[id] = title
		var bounds: Dictionary = section.get("bounds", {})
		var low: Array = bounds.get("min", [])
		var high: Array = bounds.get("max", [])
		if low.size() == 2 and high.size() == 2:
			var start := Vector2(low[0], low[1])
			_areas.append(Rect2(start, Vector2(high[0], high[1]) - start).grow(margin))
			_ids.append(id)
			continue
		# Older shared interiors describe their rooms individually.
		var spaces: Dictionary = data.get("spaces", {})
		for key: String in section.get("spaces", []):
			var room: Dictionary = spaces.get(key, {})
			if room.has_all(["x0", "x1", "z0", "z1"]):
				_areas.append(Rect2(room.x0, room.z0, room.x1 - room.x0, room.z1 - room.z0))
				_ids.append(id)

func at_position(position: Vector3) -> String:
	# Like SecretSections, prefer the first matching section, including edges.
	for i: int in _areas.size():
		var area := _areas[i]
		if position.x >= area.position.x and position.x <= area.end.x \
				and position.z >= area.position.y and position.z <= area.end.y:
			return names[_ids[i]]
	return ""
