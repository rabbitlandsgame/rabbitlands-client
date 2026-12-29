extends Node3D
## A short-lived effect in the normal combat budget. No new actor resources.
const Draw := preload("res://src/world/combat_effect_mesh.gd")
const Crests := preload("res://src/world/companion_crests.gd")
const GOLD := Color("ffce70")
const AQUA := Color("5ff4cf")
const ICE := Color("8dceff")
const COLORS := {
	"splash":Color("55ddff"), "hamstring":Color("ffa25b"), "decoy":Color("d8abff"),
	"rend":Color("ffb655"), "dazzle":Color("49e5ff"), "shell":ICE, "rally":GOLD,
	"rush":Color("ff9842"), "pounce":Color("ffcd74"), "kindle":Color("83fa8a"),
	"deep_rend":Color("ffc987"), "prism":Color("d581ff"), "wing":Color("ffe483"),
	"howl":Color("c4eaff"), "frost":ICE, "stand":Color("c4f88c"), "venom":Color("ce71ff"),
	"wall":GOLD, "web":Color("b49dff"), "flame":Color("62ff95"), "guard":ICE,
	"flare":GOLD, "sunleaf":Color("88f799"), "spores":Color("c4e368"), "swap":Color("ff793a"),
	"lockjaw":Color("99b958"), "riposte":ICE, "brace":Color("b7cb79"), "hook":Color("70d6bd"),
	"winter":ICE, "undertow":AQUA, "carapace":ICE, "fault":Color("f6a248"), "note":Color("e08cff"),
	"gaze":Color("abff56"), "chest":GOLD, "linebreak":Color("ffb45a"), "crosscut":ICE,
	"ambush":GOLD, "challenge":Color("7fe9ce"), "geode":Color("ce85fa"), "scissors":Color("aaf250"),
	"flank":Color("ab8cf6"), "moonwell":Color("eed8ff"), "quills":Color("ff8b6b"),
	"last_watch":AQUA, "pincer":Color("da87f9"), "threefold":Color("ffa167"),
	"blood":Color("ff405a"), "storm":ICE, "oath":Color("808eff"),
}
var _kind: String
var _mesh := ImmediateMesh.new()
var _material := Draw.material()
var _source: WeakRef
var _target: WeakRef
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _high := 1.0
var _size := 0.55
var _elapsed := 0.0
var _length := 1.2
var _gold := false
var _crest := ""

static func _rim(angle: float, radius: float) -> Vector3:
	return Vector3(cos(angle), 0, sin(angle)) * radius

static func _gem(mesh: ImmediateMesh, center: Vector3, angle: float, size: float, tint: Color) -> void:
	var a := center + _rim(angle, size)
	for i in range(1, 5):
		var b := center + _rim(angle + PI * 0.5 * i, size if i % 2 == 0 else size * 0.56)
		Draw.line(mesh, a, b, size * 0.23, tint)
		a = b

static func _node(parent: Node3D, model: ImmediateMesh) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.mesh = model
	parent.add_child(visual)
	return visual

## Keep wide bodies inside their markings even at steep camera angles.
## A single-tile companion still gets a close-fitting ring.
static func _radius(actor: ReplicatedActor3D) -> float:
	var radius := clampf(actor.head_height() * 0.47, 0.31, 0.9)
	if actor.footprint == Vector2i.ONE:
		return radius
	var size := actor.footprint_size_metres()
	return maxf(radius, minf(3.0, 0.47 * maxf(size.x, size.y)))

## A broken circle below the player's own companions remains at rest. The
## crest for Legendary floats above it, clear of the ground and the banner.
static func mark(actor: ReplicatedActor3D, info: Dictionary) -> void:
	var crest: String = info.get("crest", "")
	Crests.wear(actor, crest)
	var marker := actor.get_node_or_null("CompanionSeal")
	if info.is_empty():
		if marker:
			actor.remove_child(marker)
			marker.queue_free()
		return
	var legend := int(info.get("rank", 0)) == 5
	var friendly: bool = info.get("ally", true)
	var r := _radius(actor)
	if marker and marker.get_meta("legend") == legend and marker.get_meta("crest") == crest and marker.get_meta("friendly") == friendly and is_equal_approx(marker.get_meta("radius"), r):
		return
	if marker:
		actor.remove_child(marker)
		marker.queue_free()
	var mesh := ImmediateMesh.new()
	marker = _node(actor, mesh)
	marker.name = "CompanionSeal"
	marker.set_meta("legend", legend)
	marker.set_meta("radius", r)
	marker.set_meta("crest", crest)
	marker.set_meta("friendly", friendly)
	var floor_point := Vector3.UP * maxf(0.045, 0.04 * r)
	var line := clampf(0.026 * r, 0.028, 0.054)
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, Draw.material())
	var hue := GOLD if legend else (AQUA if friendly else Color("91a1b2"))
	for i in 4:
		var a := TAU * i / 4
		Draw.arc(mesh, floor_point, r, line, Color(hue, 0.76), a + 0.20, PI * 0.5 - 0.40)
		_gem(mesh, floor_point + _rim(a, r), a, line * 2.7, Color(hue, 0.9))
	if Crests.TONES.has(crest):
		var crest_hue: Color = Crests.TONES[crest]
		for i in 6:
			var angle := i * TAU / 6.0
			var start := floor_point + _rim(angle, r * 1.13)
			Draw.line(mesh, start, floor_point + _rim(angle + 0.12, r * 1.29), line * 0.7, crest_hue)
			Draw.line(mesh, start, floor_point + _rim(angle - 0.12, r * 1.29), line * 0.7, crest_hue)
	if legend:
		for i in 8:
			var a := TAU * i / 8
			var origin := _rim(a, r * 0.86) + Vector3.UP * (r * 0.75)
			Draw.glint(mesh, origin, 0.105 if i % 2 == 0 else 0.06, 0.018, GOLD)
		Draw.arc(mesh, floor_point, r * 1.15, line * 0.55, Color(GOLD, 0.75))
	mesh.surface_end()

func configure(data: Dictionary, source: ReplicatedActor3D, target: Node3D) -> void:
	_kind = data.effect
	_gold = data.legendary
	_crest = str(data.get("crest", ""))
	_source = weakref(source)
	if is_instance_valid(target): _target = weakref(target)
	_high = clampf(source.head_height(), 0.45, 2.4)
	_size = maxf(clampf(_high * 0.72, 0.52, 1.4), _radius(source) * 1.12)
	global_position = source.global_position
	_from = Vector3.UP * 0.05
	_to = _from if not _target else target.global_position - global_position + Vector3.UP * 0.06
	if _kind in ["arrive", "depart"]: _length = 1.8
	elif _kind in ["guard", "recall"]: _length = 0.78
	add_to_group("technique_visual_effects")
	_node(self, _mesh)
	_process(0)

func _process(dt: float) -> void:
	_elapsed += dt
	var t := _elapsed / _length
	if t >= 1.0:
		queue_free()
		return
	var source: Node3D = _source.get_ref()
	var target: Node3D = _target.get_ref() if _target else null
	if is_instance_valid(source) and source.is_inside_tree() and _kind != "depart":
		_from = source.global_position - global_position + Vector3.UP * 0.05
	if is_instance_valid(target) and target.is_inside_tree():
		_to = target.global_position - global_position + Vector3.UP * 0.06
	var alpha := smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(0.54, 1.0, t))
	var hue := Color(COLORS.get(_kind, GOLD if _gold else AQUA), alpha)
	if _kind in ["arrive", "depart"] and Crests.TONES.has(_crest):
		hue = Color(Crests.TONES[_crest], alpha)
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	match _kind:
		"arrive", "depart": _summoning(t, hue, alpha)
		"rally", "howl", "wing", "prism", "wall", "winter", "fault", "moonwell", "threefold", "swap", "ambush": _pulse(t, hue)
		"splash", "guard", "shell", "dazzle", "stand", "kindle", "decoy", "recall", "oath", "last_watch", "carapace", "note", "geode", "brace", "undertow", "sunleaf", "blood": _ward(t, hue)
		_: _strike(t, hue)
	_mesh.surface_end()

func _summoning(t: float, hue: Color, alpha: float) -> void:
	var p := 1.0 - t if _kind == "depart" else t
	var r := _size * (0.35 + 0.65 * smoothstep(0.0, 0.34, p))
	var gold := Color(GOLD, alpha)
	var line := clampf(0.027 * _size, 0.032, 0.066)
	Draw.arc(_mesh, _from, r, line, hue)
	Draw.arc(_mesh, _from, r * 0.69, line * 0.5, gold)
	for i in 8:
		var angle := i * TAU / 8 + p * 0.86
		_gem(_mesh, _from + _rim(angle, r * 0.84), angle, r * 0.115, gold if i % 2 else hue)
		var tip := _from + _rim(angle + p * 1.2, r * 0.82) + Vector3.UP * _high * p * (0.76 + i % 3 * 0.23)
		Draw.glint(_mesh, tip, r * 0.16, 0.026, gold if i % 2 else hue)
		if i % 2 == 0:
			Draw.orbit(_mesh, _from + Vector3.UP * p * _high * 0.72, r * 0.98, 0.038, hue, angle + p * 4.0, 1.5)
	if Crests.TONES.has(_crest):
		for i in 6:
			var angle := i * TAU / 6.0 + p
			var foot := _from + _rim(angle, r * 1.09)
			var top := foot + Vector3.UP * (0.1 + p * _high * 1.35)
			if _crest == "storm":
				var fork := foot.lerp(top, 0.45) + _rim(angle + PI / 2, r * 0.22)
				Draw.line(_mesh, foot, fork, line, hue)
				Draw.line(_mesh, fork, top, line, hue)
			elif _crest in ["geode", "iron"]:
				_gem(_mesh, foot.lerp(top, 0.5), angle, r * (0.17 if _crest == "geode" else 0.11), hue)
			else:
				Draw.orbit(_mesh, _from + Vector3.UP * p * _high, r, line * 0.8, hue, angle, 0.72)
				Draw.glint(_mesh, top, 0.14, 0.035, hue)
	if _gold:
		for i in 12:
			Draw.spark(_mesh, _from + _rim(i * TAU / 12, r * 1.2) + Vector3.UP * (0.1 + p * 0.47), 0.07, gold)

func _pulse(t: float, hue: Color) -> void:
	var count := 3 if _kind in ["howl", "rally"] else 2
	for i in count:
		var p := clampf((t - i * 0.12) * 1.4, 0.0, 1.0)
		var radius := 0.2 + p * 2.1
		Draw.arc(_mesh, _from + Vector3.UP * (0.1 + i * 0.08), radius, 0.048, Color(hue, hue.a * (1.0 - p)))
		for j in 6:
			var angle := TAU * j / 6 + i * 0.3
			var point := _from + _rim(angle, radius) + Vector3.UP * (0.05 + sin(PI * p) * 0.63)
			if _kind in ["wall", "prism"]:
				Draw.line(_mesh, point, point + Vector3.UP * 0.63, 0.08, hue, _rim(angle, 1.0))
			else:
				Draw.spark(_mesh, point, 0.056, hue)

func _ward(t: float, hue: Color) -> void:
	var origin := _from + Vector3.UP * _high * 0.58
	var dest := _to + Vector3.UP * 0.72
	var progress := smoothstep(0.0, 0.42, t)
	for i in 5:
		var tip := origin.lerp(dest, progress) + _rim(i * TAU / 5 + t * 4.0, progress * 0.4)
		tip.y += sin(PI * progress) * 0.52
		if _kind == "kindle": tip.y += t * 0.7
		Draw.glint(_mesh, tip, 0.17, 0.03, hue)
		if _kind == "splash": Draw.spark(_mesh, tip + Vector3.UP * sin(PI * t) * 0.37, 0.09, hue)
	if _kind == "recall":
		Draw.orbit(_mesh, _from, 0.66 * (1.0 - t), 0.052, hue, t * TAU, TAU)
	else:
		for i in 3:
			var axis := Basis(Vector3.UP, i * PI / 3 + t) * Basis(Vector3.RIGHT, 1.23)
			Draw.orbit(_mesh, dest, progress * 0.69, 0.035, hue, t * TAU + i, 4.0, axis)

func _strike(t: float, hue: Color) -> void:
	var origin := _from + Vector3.UP * _high * 0.64
	var tip := _to + Vector3.UP * 0.46
	var fire := _kind in ["flame", "venom", "frost", "web", "flare", "spores", "quills", "storm", "gaze", "hook"]
	var p := smoothstep(0.0, 0.40, t)
	var head := origin.lerp(tip, p)
	for i in 5 if fire else 3:
		var a := TAU * float(i) / 5 + t
		var offset := _rim(a, 0.14) + Vector3.UP * 0.09 * i
		if fire:
			Draw.line(_mesh, origin.lerp(tip, smoothstep(0.2, 0.72, t)), head + offset, 0.044, hue)
			Draw.spark(_mesh, head + offset, 0.11, hue)
		else:
			Draw.line(_mesh, head + offset + Vector3(-0.19, 0.24, 0), head + offset + Vector3(0.17, -0.2, 0), 0.049, hue, Vector3.BACK)
	if _kind in ["web", "pincer", "lockjaw", "chest"]:
		for i in 8: Draw.line(_mesh, _to, _to + _rim(i * TAU / 8, 0.68 * p), 0.019, hue)
		Draw.arc(_mesh, _to, p * 0.6, 0.022, hue)
