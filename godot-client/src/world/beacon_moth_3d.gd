extends Node3D
## A character's own moth from The Smallest Signature. The server supplies
## the anchor and name. This has no collision or input, and completes no work.
## Flight is in world space, including the short hop from beacon to register.

const Protocol := preload("res://src/network/protocol.gd")
const PALETTES := {
	"Glimmer": ["ffcd65", "ffe798", "fff7e1"],
	"Moth": ["946240", "ffcf60", "fff1b7"],
	"Pip": ["a34d26", "ffae37", "fff2a3"],
	"Dot": ["813468", "fc76a1", "ffedd5"],
	"Pollen": ["246957", "82dc8a", "fff48c"],
	"Wick": ["414396", "52cffa", "d6fff8"],
}
const OUTLINE := Color("2c182d")
const INK := Color("543353")
const SPARKS := 9
const REPLY_TIME := 2.8

var _body: Node3D
var _wings: Array[MeshInstance3D] = []
var _halo: MeshInstance3D
var _dust: MultiMeshInstance3D
var _dots: Array[Vector3] = []
var _stamp := ""
var _name := ""
var _home := false
var _nearby := false
var _unit := 1.0
var _anchor := Vector3.ZERO
var _from := Vector3.ZERO
var _launch := Vector3.ZERO
var _arrival := 0.0
var _answering := false
var _unfolding := false
var _travel := 0.0
var _lifetime := 0.0
var _beat := 0.0
var _greeting := 0.0
var _last_mote := 0.0
var _lit := false


func _init() -> void:
	name = "BeaconMoth"
	hide()


func clear() -> void:
	hide()
	_stamp = ""
	_nearby = false
	_home = false
	_answering = false
	_lit = false
	_travel = 0.0
	_greeting = 0.0
	_dots.clear()


func apply(marker: Dictionary, adapter: CoordinateAdapter, here: String, surface: Callable) -> void:
	if marker.is_empty() or marker.get("map_id") != "landfall" or Protocol.map_id_from_reference(here) != "landfall":
		clear()
		return
	var label := str(marker.label)
	var who := label.trim_suffix(" at home")
	if who not in PALETTES or (who in ["Moth", "Glimmer"] and who != label):
		clear()
		return
	var base := adapter.tile_center(int(marker.x), int(marker.y))
	var stamp := "%s:%s" % [label, base]
	if _stamp == stamp and _lit:
		return
	var ground: float = surface.call(base)
	_lit = is_finite(ground)
	if _lit:
		base.y = ground
	if not _body:
		_build()
	if _name != who:
		_tint(who)
	_unit = maxf(0.01, adapter.metres_per_tile)
	var moved := not _stamp.is_empty() and not base.is_equal_approx(_anchor)
	# The player enters a clue's radius before reaching its centre. Give
	# the glint time to unfold and the visitor time to sign the register
	# beside the player before flying to the next server-supplied place.
	_unfolding = _name == "Glimmer" and who == "Moth"
	_answering = moved and not _home and label == who and who != "Glimmer" \
		and (_unfolding or _name == who) and _stamp != stamp
	_launch = _anchor
	_arrival = 2.5 if _answering and who == "Moth" else 0.0
	_name = who
	_home = label != who
	_stamp = stamp
	_anchor = base
	if moved and visible and position.distance_to(base) < 78.0 * _unit:
		_from = position
		var toward := base + Vector3.UP * 2.9 * _unit
		_travel = clampf(_from.distance_to(toward) / (11.0 * _unit), 0.5, 4.0)
		_lifetime = 0.0
	else:
		_answering = false
		_travel = 0.0
		_lifetime = 0.0
		position = base + Vector3.UP * 2.9 * _unit
	_nearby = false
	_greeting = REPLY_TIME if _answering else 0.0
	_dots.clear()


func follow(delta: float, viewer: Vector3, reduced: bool) -> void:
	if _stamp.is_empty():
		return
	var offset := viewer - _anchor
	offset.y = 0.0
	var dist := offset.length() / _unit
	if dist > 40.0 and (_lifetime >= _travel or viewer.distance_to(position) > 40.0 * _unit):
		hide()
		_nearby = false
		_answering = false
		_greeting = 0.0
		_dots.clear()
		_travel = 0.0
		return
	show()
	if not _nearby and dist <= 8.0:
		_nearby = true
		if _home:
			_greeting = REPLY_TIME
	elif dist > 14.0:
		_nearby = false
	# The server can bank a visit several tiles ahead of the rendered
	# runner. Wait briefly for the camera to catch up, then play once.
	if _answering and _arrival > 0.0 and not reduced:
		var approach := viewer - _launch
		approach.y = 0.0
		_arrival = maxf(0.0, _arrival - delta) if approach.length() > 4.5 * _unit else 0.0
	if not _answering or _arrival <= 0.0 or reduced:
		_greeting = 0.0 if reduced else maxf(0.0, _greeting - delta)
	_answering = _answering and _greeting > 0.0
	if not _answering:
		_lifetime += delta
	_beat = fmod(_beat + delta * (24.0 + 4.0 * sin(_lifetime * 2.3)), TAU)
	var t := _lifetime
	var spot := _anchor + Vector3(1.45, 2.9, 0.45) * _unit
	var flap := 0.28
	var wave := 0.0
	var light := 1.0
	if not reduced:
		var sweep := t * 1.45 + 0.28 * sin(t * 2.0)
		var hover := Vector3(cos(sweep) * 2.1, 2.9 + 0.26 * sin(3.1 * t), sin(2.0 * sweep) * 1.15)
		spot = _anchor + hover * _unit
		if t < _travel:
			var f := smoothstep(0.0, _travel, t)
			spot = _from.lerp(spot, f) + Vector3.UP * sin(f * PI) * 2.3 * _unit
		flap = 0.29 + 0.74 * sin(_beat)
		if _greeting > 0.0:
			# Repeat the lesson on later visits. The body and each wing
			# move independently, with a longer pause for the little wave.
			var phase := 1.0 - _greeting / REPLY_TIME
			var part := sin(phase * PI)
			var greeting := Vector3(3.6, 2.8, 0.2)
			match _name:
				"Moth":
					if _unfolding:
						greeting.z += 1.6 * sin(phase * TAU)
						light += 0.7 * part
						flap = lerpf(1.4, flap, smoothstep(0.0, 0.45, phase))
					else:
						# Six steps across the page. Keep clear of the
						# name and vitals over the reader's head.
						var steps := phase * 6.0
						greeting.x = lerpf(1.7, 5.5, phase)
						greeting.z = 1.25 + 0.20 * sin(steps * PI)
						greeting.y = 0.92 + 0.16 * absf(sin(steps * PI))
						flap = lerpf(flap, 0.37, part)
				"Pip":
					wave = part * (0.9 + 0.56 * sin(phase * TAU * 3.0))
					flap = lerpf(flap, 0.05, part)
					greeting.y += wave * 0.65
				"Dot":
					greeting += Vector3(cos(phase * TAU * 2.0), 0.35, sin(phase * TAU * 2.0)) * 1.65
				"Pollen":
					greeting.y -= part * 1.95
				"Wick":
					greeting.y += part
					light += part * 0.95
			var perch := _from if _answering else _anchor + Vector3.UP * 2.9 * _unit
			var beside := viewer + greeting * _unit
			spot = spot.lerp(perch + (beside - perch).limit_length(8.0 * _unit), part)
	else:
		_travel = 0.0
	var heading := spot - position
	if reduced:
		rotation.y = 0.25
	elif heading.length_squared() > 0.000001:
		rotation.y = lerp_angle(rotation.y, atan2(-heading.x, -heading.z), minf(1.0, 6.0 * delta))
	position = spot
	_body.scale = Vector3.ONE * _unit * 0.60
	_body.rotation.x = 0.0 if reduced else 0.16 * sin(t * 3.8)
	_wings[0].rotation.z = flap + wave
	_wings[1].rotation.z = -flap
	_halo.scale = Vector3.ONE * _unit * light * (1.0 if reduced else 1.0 + 0.07 * sin(3.8 * t))
	_dust.visible = not reduced
	if not reduced:
		_trail(delta)


func _build() -> void:
	_body = Node3D.new()
	add_child(_body)
	for side in [1.0, -1.0]:
		var wing := MeshInstance3D.new()
		wing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wing.scale.x = side
		_body.add_child(wing)
		_wings.append(wing)
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color("fff4bf")
	var thorax := MeshInstance3D.new()
	thorax.mesh = _pearl(lit)
	thorax.scale = Vector3(0.34, 0.35, 1.0)
	thorax.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(thorax)
	_halo = MeshInstance3D.new()
	var disc := QuadMesh.new()
	disc.size = Vector2(3.4, 3.4)
	_halo.mesh = disc
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var texture := GradientTexture2D.new()
	texture.width = 64
	texture.height = 64
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.gradient = Gradient.new()
	texture.gradient.offsets = PackedFloat32Array([0, 0.18, 0.48, 1.0])
	texture.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0.38),
		Color(1,1,1,0.11), Color(1,1,1,0.0)])
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow.billboard_keep_scale = true
	glow.albedo_texture = texture
	_halo.material_override = glow
	add_child(_halo)
	_dust = MultiMeshInstance3D.new()
	_dust.multimesh = MultiMesh.new()
	_dust.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_dust.multimesh.mesh = _pearl(lit)
	_dust.multimesh.instance_count = SPARKS
	_dust.multimesh.visible_instance_count = 0
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dust)


static func _pearl(material: Material) -> SphereMesh:
	var bead := SphereMesh.new()
	bead.radial_segments = 10
	bead.rings = 4
	bead.material = material
	return bead


func _trail(delta: float) -> void:
	_last_mote += delta
	if _last_mote >= 0.064:
		_last_mote = 0.0
		_dots.push_front(position)
		if _dots.size() > SPARKS:
			_dots.pop_back()
	var inv := basis.inverse()
	for i in _dots.size():
		var age := float(i) / SPARKS
		var base := _dots[i] + _unit * Vector3(0.2 * sin(2.0 * i) * age, -age, 0.15 * cos(3.1 * i) * age)
		var scaled := Basis.IDENTITY.scaled(Vector3.ONE * _unit * (0.16 - 0.13 * age))
		_dust.multimesh.set_instance_transform(i, Transform3D(scaled, inv * (base - position)))
	_dust.multimesh.visible_instance_count = _dots.size()


func _tint(who: String) -> void:
	var tones: Array = PALETTES[who]
	var bright := Color(tones[1])
	(_halo.material_override as StandardMaterial3D).albedo_color = bright
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.vertex_color_use_as_albedo = true
	skin.vertex_color_is_srgb = true
	skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	var wing := _wing(Color(tones[0]), bright, Color(tones[2]))
	for panel: MeshInstance3D in _wings:
		panel.visible = who != "Glimmer"
		panel.material_override = skin
		panel.mesh = wing


## Raised ribs, a dark rim and a little ivory eye on each forewing.
## Build one folded wing and mirror it across the thorax.
static func _wing(base: Color, bright: Color, cream: Color) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var fore := PackedVector3Array([Vector3(0,0,0.10),Vector3(0.08,0,-0.31),
		Vector3(0.56,0.08,-0.84),Vector3(1.31,0.11,-1.05),Vector3(1.47,0.03,-0.65),
		Vector3(1.36,0.02,-0.23),Vector3(1.15,0.07,0.04),Vector3(0.58,0.07,0.27)])
	var aft := PackedVector3Array([Vector3(0.03,0,-0.02),Vector3(1.09,0.01,-0.05),
		Vector3(1.15,-0.07,0.37),Vector3(0.96,-0.06,0.65),Vector3(0.81,-0.06,0.68),
		Vector3(0.65,-0.09,1.18),Vector3(0.53,-0.06,0.79),Vector3(0.20,0,0.60)])
	_fan(tool, aft, Vector3(0.61,0.07,0.37), base, bright, cream)
	_fan(tool, fore, Vector3(0.91,0.18,-0.40), bright, cream, base)
	for angle in 8:
		var center := Vector3(0.91,0.21,-0.40)
		var p := Vector3(cos(angle * PI / 4.0),0,sin(angle * PI / 4.0))
		var q := Vector3(cos((angle + 1) * PI / 4.0),0,sin((angle + 1) * PI / 4.0))
		_face(tool, center, center + 0.24*p, center + 0.24*q, INK)
		_face(tool, center + Vector3.UP * 0.01, center + 0.13*p + Vector3.UP * 0.01,
			center + 0.13*q + Vector3.UP * 0.01, cream)
	_face(tool, Vector3(0,0,-0.32), Vector3(0.05,0.01,-0.33), Vector3(0.32,0.16,-0.82), cream)
	return tool.commit()


static func _fan(tool: SurfaceTool, rim: PackedVector3Array, center: Vector3,
		main: Color, edge: Color, vein: Color) -> void:
	for i in rim.size():
		var a := rim[i]
		var b := rim[(i + 1) % rim.size()]
		var inner_a := a.lerp(center, 0.16)
		var inner_b := b.lerp(center, 0.16)
		_face(tool, a, b, inner_a, OUTLINE)
		_face(tool, b, inner_b, inner_a, OUTLINE)
		var seam := inner_a.lerp(inner_b, 0.12)
		_face(tool, inner_a, seam, center, vein)
		_face(tool, seam, inner_b, center, edge if i % 3 == 0 else main)


static func _face(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tone: Color) -> void:
	tool.set_color(tone)
	tool.add_vertex(a)
	tool.add_vertex(b)
	tool.add_vertex(c)
