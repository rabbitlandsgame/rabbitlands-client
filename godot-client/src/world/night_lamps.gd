class_name NightLamps
extends Node3D
## Lights the lamps the streamed maps already place, at dusk and through the
## night.
##
## Pooled kit placements keep the model's name in streamed cells. Use the
## same flame point for the coloured glass and the patch of light on the
## road, including on neighbouring islands and after a rebase.
##
## Each lamp gets a halo: a soft additive billboard at the flame, drawn per
## cell as one MultiMesh, so a cell's lamps cost one draw however many it
## holds. The halo rides on the cell, so it streams and rebases with it. Real
## light is a small pool of omni lights (LIGHTS_BY_QUALITY), handed each tick
## to the lamps nearest the camera's focus and faded out towards the edge of
## their reach, so a light changing hands is never seen: a hundred lit lamps
## would be a hundred lights in the clustered pass for the ones in view. No
## light casts a shadow.
##
## How lit they are follows the server's clock (DayNightBinder.daylight) and,
## a little, the weather: lamps are lit in a dark storm too.
##
## Mobile and Compatibility light one mesh instance with at most 8 omni lights
## (RendererFamily.per_mesh_light_limit) and drop the rest in cull order. A
## chunk's ground is one mesh, so there the pool keeps at most LIMITED_LIGHTS
## and Weather3D's fires LIMITED_FIRE_LIGHTS: 8 together.

const RendererFamily := preload("res://src/runtime/renderer_family.gd")

## Per kit model: where its flame is in the model's own frame (metres), the
## colour it burns, the light it throws (energy, range) and its halo's size.
## The anchors were measured on the published prototypes.
const LAMPS := {
	"kit-lantern-post-1": {"anchor": Vector3(-0.565, 1.62, 0.0),
		"colour": Color(1.0, 0.74, 0.56), "energy": 2.5, "range": 9.0, "halo": 1.16},
	"kit-amber-lantern-post-1": {"anchor": Vector3(-0.56, 1.65, 0.0),
		"colour": Color(1.0, 0.71, 0.37), "energy": 3.7, "range": 8.0, "halo": 1.14},
	"kit-trail-lantern-post-1": {"anchor": Vector3(0.34, 1.54, 0.0),
		"colour": Color(1.0, 0.79, 0.49), "energy": 2.8, "range": 7.0, "halo": 0.82},
	"kit-mirrorhold-plaza-lamp-1": {"anchor": Vector3(0.0, 2.99, 0.0),
		"colour": Color(0.39, 0.85, 1.0), "energy": 7.6, "range": 10.0, "halo": 1.55},
	"kit-jade-lantern-pole-1": {"anchor": Vector3(-0.52, 1.78, 0.0),
		"colour": Color(0.46, 1.0, 0.74), "energy": 3.4, "range": 7.5, "halo": 1.28},
	"kit-lamp-buoy-1": {"anchor": Vector3(0.0, 0.56, 0.0),
		"colour": Color(1.0, 0.74, 0.40), "energy": 1.2, "range": 7.0, "halo": 0.9},
	"kit-sw-lighthouse-red": {"anchor": Vector3(0.0, 18.2, 0.0),
		"colour": Color(1.0, 0.36, 0.26), "energy": 3.0, "range": 16.0, "halo": 4.5},
	"kit-sw-lighthouse-green": {"anchor": Vector3(0.0, 16.6, 0.0),
		"colour": Color(0.42, 1.0, 0.52), "energy": 3.0, "range": 16.0, "halo": 4.5},
}
## Real lights by LookProfile.Quality (LOW, MEDIUM, HIGH). The halos are drawn
## at every quality.
const LIGHTS_BY_QUALITY: Array[int] = [4, 8, 12]
## The most real lights on a renderer with a per-mesh light limit.
const LIMITED_LIGHTS := 6
## How far from the camera's focus a lamp may hold a real light; the light
## fades out over the last third of it.
const LIGHT_REACH := 64.0
## How often the lights are handed out again, in seconds.
const REFRESH_SECONDS := 0.2
## The lamps are lit below this much daylight and fully lit below NIGHT_FULL.
const DUSK_LIGHT := 0.55
const NIGHT_FULL := 0.18
## How lit a full storm alone makes them, in daylight.
const STORM_LAMPS := 0.4

var _material: ShaderMaterial
var _quad: QuadMesh
## Authored placements, never a radius around the player. The twin posts
## flank the gate road. The signal hangs beside Ilyon on the bramble bend.
## A normal lamp follows the sun. For a tended lamp the unused part of
## colour alpha keeps a small flame behind the glass even at noon.
const WATCH_POSTS := {
	"Authored_sw_isle_kit_lantern_post_1_wg_top_a": "T05",
	"Authored_sw_isle_kit_lantern_post_1_wg_top_b": "T05",
	"Authored_landfall_bramble_turn_lantern_post_1_44": "T07",
}
const TORCH := {"colour": Color(1.0, 0.65, 0.28, 0.48), "energy": 4.2, "range": 10.5, "halo": 1.68}
const SIGNAL := {"colour": Color(1.0, 0.92, 0.69, 0.28), "energy": 4.8, "range": 11.0, "halo": 2.04}
var _watch: Dictionary = {}
var _active := true

## Lamps by cell key: [{node, kind, job}].
var _lamps: Dictionary = {}
## The halo MultiMesh nodes by cell key.
var _halos: Dictionary = {}
var _streams: Array[ContinentChunkStream] = []
var _lights: Array[OmniLight3D] = []
var _strength := -1.0
var _refresh_at := 0.0

## Only the character who did the work sees it. An empty page, logout
## or an older server restores the unmodified lamps. The same lookup is
## used when streaming the current cell back in after a crossing.
func apply_watch_work(page: Dictionary) -> void:
	var finished: Dictionary = page.get("finished", {})
	var offer: Dictionary = page.get("skills", {}).get("manufacturing", {})
	var state := {}
	if finished.has("T05"):
		state.T05 = TORCH
	elif offer.get("id") == "T05" and (offer.has("contact") or offer.get("active", false)):
		state.T05 = {} # knocked over until the two torches arrive
	if finished.has("T07"):
		state.T07 = SIGNAL
	if state == _watch:
		return
	_watch = state
	_refresh_at = 0.0
	for key: String in _lamps:
		if not is_instance_valid(_halos.get(key)):
			continue
		for lamp: Dictionary in _lamps[key]:
			if not str(lamp.job).is_empty():
				_fill_halos(_halos[key], _lamps[key])
				break


func _profile(lamp: Dictionary) -> Dictionary:
	return _watch.get(lamp.job, LAMPS[lamp.kind])


func _show_halos(halo: MultiMeshInstance3D) -> void:
	halo.visible = _active and (_strength > 0.001 or halo.has_meta("day_flame"))


func _ready() -> void:
	name = "NightLamps"

## How lit the lamps are at `minute` under `gloom` (Weather3D.gloom: how
## much the weather darkens the day).
static func strength_at(minute: float, gloom: float) -> float:
	var light := DayNightBinder.daylight(minute)
	var night := 1.0 - smoothstep(NIGHT_FULL, DUSK_LIGHT, light)
	return clampf(maxf(night, gloom * STORM_LAMPS), 0.0, 1.0)

## The kind of lamp a node is (a LAMPS key), or "".
static func kind_of(node_name: String) -> String:
	# A glTF import keeps names unique across the whole file by appending a
	# number (GLTFDocument._gen_unique_name), so the second post in a cell is
	# `kit-lantern-post-12`: the model's name followed by digits only.
	if not node_name.begins_with("kit-"):
		return ""
	for kind: String in LAMPS:
		if node_name.begins_with(kind) \
				and node_name.substr(kind.length()).lstrip("0123456789").is_empty():
			return kind
	return ""

## Where a lamp's flame is, in the world: its model's anchor through the
## placement's transform.
static func flame_of(lamp: Node3D, kind: String) -> Vector3:
	return lamp.global_transform * (LAMPS[kind].anchor as Vector3)

## Follows a streamed territory's cells: the active map's and each resident
## neighbour's, so a lamp across a border is lit too.
func watch(stream: ContinentChunkStream) -> void:
	if stream == null or _streams.has(stream):
		return
	_streams.append(stream)
	stream.cell_ready.connect(_on_cell_ready.bind(stream))
	stream.cell_retiring.connect(_on_cell_retiring.bind(stream))
	for identity: String in stream.cells:
		_on_cell_ready(identity, stream.cells[identity].root as Node3D, stream)

## How many lamps the resident cells hold, and how many have a light now.
func lamp_count() -> int:
	var total := 0
	for lamps: Array in _lamps.values():
		total += lamps.size()
	return total

func lit_count() -> int:
	var lit := 0
	for light: OmniLight3D in _lights:
		if light.visible:
			lit += 1
	return lit

## Every frame: lights the halos for the hour and, every REFRESH_SECONDS,
## hands the lights to the lamps nearest `focus`. `active` false (a map whose
## hour does not drive its light) puts every lamp out.
func update(focus: Vector3, minute: float, gloom: float, active := true) -> void:
	var strength := strength_at(minute, gloom) if active else 0.0
	if not is_equal_approx(strength, _strength) or _active != active:
		_strength = strength
		_active = active
		_material_for_halos().set_shader_parameter(&"strength", strength)
		for halo: Variant in _halos.values():
			if is_instance_valid(halo):
				_show_halos(halo)
	var now := Time.get_ticks_msec() / 1000.0
	if now < _refresh_at:
		return
	_refresh_at = now + REFRESH_SECONDS
	_prune()
	_hand_out_lights(focus, strength)

## How many real lights the pool hands out: LIGHTS_BY_QUALITY at `quality`
## (-1 for the one in use), at most LIMITED_LIGHTS on a renderer with a
## per-mesh light limit (`rendering_method`, "" for the one in use).
static func light_limit(quality := -1, rendering_method := "") -> int:
	var level: int = LookProfile.quality() if quality < 0 else quality
	var wanted: int = LIGHTS_BY_QUALITY[clampi(level, 0, LIGHTS_BY_QUALITY.size() - 1)]
	if RendererFamily.per_mesh_light_limit(rendering_method) > 0:
		return mini(wanted, LIMITED_LIGHTS)
	return wanted

func _hand_out_lights(focus: Vector3, strength: float) -> void:
	var wanted: int = light_limit()
	var nearest: Array = []
	if strength > 0.001:
		for lamps: Array in _lamps.values():
			for lamp: Dictionary in lamps:
				var node: Variant = lamp.node
				# Not `is_visible_in_tree`: a pooled prop is drawn by the batch
				# that replaced its node, which is left hidden. A cell going out
				# of residency says so (cell_retiring).
				if not is_instance_valid(node) or not (node as Node3D).is_inside_tree():
					continue
				var at := flame_of(node as Node3D, str(lamp.kind))
				var distance := at.distance_to(focus)
				if distance < LIGHT_REACH:
					var profile := _profile(lamp)
					if not profile.is_empty():
						nearest.append([distance, at, profile])
		nearest.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	while _lights.size() < mini(wanted, nearest.size()):
		var light := OmniLight3D.new()
		light.name = "LampLight%d" % _lights.size()
		light.shadow_enabled = false
		light.light_specular = 0.3
		add_child(light)
		_lights.append(light)
	for index: int in _lights.size():
		var light := _lights[index]
		if index >= wanted or index >= nearest.size():
			light.visible = false
			continue
		var entry: Array = nearest[index]
		var lamp: Dictionary = entry[2]
		var fade := 1.0 - smoothstep(LIGHT_REACH * 0.66, LIGHT_REACH, float(entry[0]))
		light.global_position = entry[1]
		light.light_color = Color(lamp.colour, 1.0)
		light.omni_range = lamp.range
		light.light_energy = float(lamp.energy) * strength * fade
		light.visible = light.light_energy > 0.01

func _on_cell_ready(identity: String, imported: Node3D, stream: ContinentChunkStream) -> void:
	var key := _key(stream, identity)
	_drop(key)
	if not is_instance_valid(imported):
		return
	var found: Array = []
	var stack: Array[Node] = [imported]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Node3D:
			var kind := kind_of(String(node.name))
			if not kind.is_empty():
				var job: String = WATCH_POSTS.get(str(node.get_parent().name), "")
				found.append({"node": node, "kind": kind, "job": job})
				continue
		stack.append_array(node.get_children())
	if found.is_empty():
		return
	_lamps[key] = found
	_halos[key] = _build_halos(imported, found)

func _on_cell_retiring(identity: String, _imported: Node3D, stream: ContinentChunkStream) -> void:
	_drop(_key(stream, identity))

## Lets go of territories that have been freed (a map left, a neighbour
## evicted); their cells, and the halos on them, went with them. A territory
## adopted across a border is the same node and is kept.
func _prune() -> void:
	var alive: Array[ContinentChunkStream] = []
	for stream: Variant in _streams:
		if is_instance_valid(stream):
			alive.append(stream as ContinentChunkStream)
	_streams = alive
	for key: String in _lamps.keys():
		var valid := false
		for lamp: Dictionary in _lamps[key]:
			if is_instance_valid(lamp.node):
				valid = true
				break
		if not valid:
			_drop(key)

func _drop(key: String) -> void:
	_lamps.erase(key)
	var halo: Variant = _halos.get(key)
	if is_instance_valid(halo):
		# Out of the cell at once, so a cell read again gets its halos back
		# under the same name.
		if (halo as Node).get_parent() != null:
			(halo as Node).get_parent().remove_child(halo as Node)
		(halo as Node).queue_free()
	_halos.erase(key)

static func _key(stream: ContinentChunkStream, identity: String) -> String:
	return "%d:%s" % [stream.get_instance_id(), identity]

## One MultiMesh of halos under the cell's root, in its frame, so it streams
## out and rebases with the cell.
func _build_halos(cell: Node3D, lamps: Array) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _halo_quad()
	multimesh.instance_count = lamps.size()
	var halos := MultiMeshInstance3D.new()
	halos.name = "LampHalos"
	halos.multimesh = multimesh
	halos.material_override = _material_for_halos()
	halos.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cell.add_child(halos)
	_fill_halos(halos, lamps)
	return halos


func _fill_halos(halos: MultiMeshInstance3D, lamps: Array) -> void:
	var multimesh := halos.multimesh
	var into_cell := halos.global_transform.affine_inverse()
	halos.remove_meta("day_flame")
	for index: int in lamps.size():
		var lamp: Dictionary = lamps[index]
		var profile := _profile(lamp)
		if profile.is_empty() or not is_instance_valid(lamp.node):
			multimesh.set_instance_color(index, Color.BLACK)
			continue
		var at: Vector3 = into_cell * flame_of(lamp.node as Node3D, str(lamp.kind))
		multimesh.set_instance_transform(index, Transform3D(Basis.from_scale(
			Vector3.ONE * float(profile.halo)), at))
		multimesh.set_instance_color(index, profile.colour)
		if profile.colour.a < 1.0:
			halos.set_meta("day_flame", true)
	_show_halos(halos)

func _material_for_halos() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = preload("res://src/world/night_lamp_glow.gdshader")
		_material.set_shader_parameter(&"strength", maxf(_strength, 0.0))
	return _material

func _halo_quad() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
		# The shader turns the quad to the camera, so its box is a cube, or a
		# halo seen edge-on at the frame's border would be culled.
		_quad.custom_aabb = AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	return _quad
