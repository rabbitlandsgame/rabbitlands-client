extends RefCounted
## Waist fit for a Human wearing the leather quiver sling over a cape.
## Skin the fitted section to the upper spine that carries the case. Taper
## into the free cloth on both sides of the band, preserving its animation.

const COLUMNS := 37
const ROWS := 63
const PANELS := COLUMNS * ROWS
const SPINE := 12
const BINDINGS := 8


static func fit(name: String, positions: PackedVector3Array, normals: PackedVector3Array) -> void:
	# One station controls both sides of the fabric and every copy at a UV seam.
	if positions.size() < PANELS:
		return
	var depth := .155 if name.begins_with("female-") else .186
	var armored := not name.ends_with("-0")
	if armored:
		depth += .037
	for i: int in PANELS:
		var p := positions[i]
		var pressure := _pressure(p.y)
		if p.y <= .70 or p.y >= 1.316:
			continue
		var gather := smoothstep(.70, 1.015, p.y) * (1.0 - smoothstep(1.066, 1.316, p.y))
		# Gather more of the waist on the return side of the diagonal band.
		# The smooth change across the center keeps the braid and folds apart.
		p.x *= 1.0 - gather * (.336 + .095 * tanh(p.x / .091))
		# Preserve the fitted ridges over the shoulder blades. The waist
		# itself follows the gentler curve at the base of the case.
		var center := -depth + clampf((p.y - 1.10) * .32, -.022, .036)
		var back := lerpf(lerpf(center, p.z, .17), p.z, smoothstep(1.094, 1.208, p.y))
		back -= .013 * smoothstep(1.058, 1.17, p.y)
		p.z = lerpf(p.z, back, pressure)
		if armored:
			# Pulling the edge inward moves the trim over the raised ribs
			# of a breastplate, just above the anchored section of the belt.
			var ribs := smoothstep(1.146, 1.227, p.y) * (1.0 - smoothstep(1.257, 1.316, p.y))
			p.z -= .0045 * ribs * smoothstep(.106, .168, absf(p.x))
		positions[i] = p
	# Recompute the offset direction for the lining along the gathered folds.
	for i: int in range(COLUMNS, PANELS - COLUMNS):
		if positions[i].y < .66 or positions[i].y > 1.33:
			continue
		var column := i % COLUMNS
		var left := i if column == 0 else i - 1
		var right := i if column + 1 == COLUMNS else i + 1
		var along := positions[i + COLUMNS] - positions[i - COLUMNS]
		var across := positions[right] - positions[left]
		var n := along.cross(across).normalized()
		if n.dot(normals[i]) > 0.0:
			normals[i] = n


static func anchor_skin(positions: PackedVector3Array, stations: PackedInt32Array,
		bones: PackedInt32Array, weights: PackedFloat32Array) -> void:
	for i: int in stations.size():
		var point := stations[i] if stations[i] >= 0 else -1 - stations[i]
		var strength := .917 * _pressure(positions[point].y)
		if strength <= 0.0:
			continue
		var start := i * BINDINGS
		var anchor := start
		for j: int in range(start, start + BINDINGS):
			if bones[j] == SPINE:
				anchor = j
				break
			if weights[j] < weights[anchor]:
				anchor = j
		# The complete eight-slot palette occasionally needs to share its
		# lightest influence (at most 3 / 8192) with the sling.
		for j: int in range(start, start + BINDINGS):
			weights[j] *= 1.0 - strength
		bones[anchor] = SPINE
		weights[anchor] += strength


static func _pressure(y: float) -> float:
	return smoothstep(.71, .973, y) * (1.0 - smoothstep(1.127, 1.265, y))
