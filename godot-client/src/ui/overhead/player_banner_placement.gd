extends RefCounted
## Resolve the two screen-space obstacles together. Moving the rider clear
## of a close target should never put the resource bars over CombatHud.

const GAP := 12.0

static func place(anchor: Vector2, size: Vector2, start: Vector2, end: Vector2,
		target: Rect2, combat: Rect2) -> Vector2:
	var preferred := anchor.clamp(start, end)
	var banner := Rect2(preferred, size)
	if not _blocked(banner, target) and not _blocked(banner, combat):
		return preferred
	# A nearest free corner lies on an obstacle edge or the original axis.
	# Try both edges even if only the other obstacle overlaps initially.
	var xs: Array[float] = [preferred.x]
	var ys: Array[float] = [preferred.y]
	for box: Rect2 in [target, combat]:
		if box.has_area():
			xs.append(clampf(box.position.x - size.x - GAP, start.x, end.x))
			xs.append(clampf(box.end.x + GAP, start.x, end.x))
			ys.append(clampf(box.position.y - size.y - GAP, start.y, end.y))
			ys.append(clampf(box.end.y + GAP, start.y, end.y))
	var best := preferred
	var least_overlap := INF
	var least_travel := INF
	for y in ys:
		for x in xs:
			var candidate := Rect2(Vector2(x, y), size)
			# On very small windows there may be no free corner. Minimise
			# the area covered before considering travel from the head.
			var area := _overlap(candidate, target) + _overlap(candidate, combat)
			var travel := preferred.distance_to(candidate.position)
			if y > preferred.y and absf(x - preferred.x) < size.x * .75:
				travel += size.y * 2.0  # avoid putting the bars over the face
			if area < least_overlap or (area == least_overlap and roundf(travel) < least_travel):
				least_overlap = area
				least_travel = roundf(travel)
				best = candidate.position
	return best

static func _blocked(banner: Rect2, box: Rect2) -> bool:
	return box.has_area() and banner.grow(8.0).intersects(box)

static func _overlap(banner: Rect2, box: Rect2) -> float:
	return banner.grow(8.0).intersection(box).get_area() if box.has_area() else 0.0
