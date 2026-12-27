class_name RangerBow3D
extends Node3D
## Shared native prop meshes; string and nocked arrow follow both posed hands.
const DRAW := .756
const ARROW_PATH := "res://assets/actors/native/equipment/quiver_arrow.glb"
const DEFAULT_BOW := "res://assets/actors/native/equipment/amberwood_longbow.glb"
const CURRENT_BOWS := [
	DEFAULT_BOW,
	"res://assets/actors/native/equipment/sunmane_recurve_bow.glb",
	"res://assets/actors/native/equipment/amberwood_branch_bowblade.glb",
	"res://assets/actors/native/equipment/folding_crescent_bow.glb",
	"res://assets/actors/native/equipment/living_vine_bow.glb",
]
static var _arrow_material: StandardMaterial3D
# Upper string notch in the grip frame (Y, Z), at rest and at each of
# fit_ranger_bows.py's three draw shapes. The lower notch mirrors Y.
const AMBERWOOD_NOTCHES: Array[Vector2] = [Vector2(.58, .0973), Vector2(.554359, .149454),
	Vector2(.485215, .232248), Vector2(.345791, .304351)]
const SUNMANE_NOTCHES: Array[Vector2] = [Vector2(.58, .0895), Vector2(.551366, .140011),
	Vector2(.476676, .219576), Vector2(.318993, .285600)]
const BRANCH_NOTCHES: Array[Vector2] = [Vector2(.58, .108), Vector2(.5564316, .1563422),
	Vector2(.4894348, .2387869), Vector2(.3563404, .3123741)]
const CRESCENT_NOTCHES: Array[Vector2] = [Vector2(.58, .124), Vector2(.557451, .1598489),
	Vector2(.4861596, .233695), Vector2(.3362065, .2973847)]
const VINE_NOTCHES: Array[Vector2] = [Vector2(.58, .121), Vector2(.5566859, .1572094),
	Vector2(.4840767, .2305164), Vector2(.3289126, .2922799)]
const NOTCHES := [AMBERWOOD_NOTCHES, SUNMANE_NOTCHES, BRANCH_NOTCHES, CRESCENT_NOTCHES, VINE_NOTCHES]
const HANDLE_X := [-.0203, -.0315, 0.0, 0.0, 0.0]
# The same bore through the closed left fingers as the off-hand sword (1:160).
# In the native rest frame +X runs along the forearm, +Z across the palm.
const CARRY_SOCKET_OFFSET := Vector3(0.0757, -0.05, 0.0)
const CARRY_SOCKET_BASIS := Basis(Vector3.RIGHT, deg_to_rad(80.0))
# The string is on local +Z. Turn the wood around the bore of the fist
# so the string trails the grip and faces the body throughout the stride.
const HUMAN_CARRY_SOCKET := Basis(Vector3.RIGHT, PI / 2.0) * Basis(Vector3.UP, deg_to_rad(-57.0))
# Actor-space reference: upper limb forward/up, lower limb behind/down,
# wooden belly in front of the string. Each body's native fist is calibrated
# to this frame without changing its animated wrist or sleeve fit.
const IDLE_CARRY_BASIS := Basis(Vector3.RIGHT, deg_to_rad(-45.0))
static func relaxed_basis(actor: Node3D) -> Basis:
	var up := actor.global_basis.y.normalized()
	var out := -actor.global_basis.x.normalized()
	return Basis(up.cross(out).normalized(), up, out)

static func supports_asset(path: String) -> bool:
	return path in CURRENT_BOWS
# The ranged bow replaces the registry hand prop, so its own root needs the
# small presentation fit that places the handle through the relaxed palm.
# This transform is toggled only when entering or leaving idle; draw/release
# geometry stays in the authored aiming basis.
const IDLE_PALM_OFFSET := Vector3(0.003, 0.0, 0.0)
const IDLE_CANT_RADIANS := deg_to_rad(-12.0)
const IDLE_FIT_TRANSFORM := Transform3D(
	Basis(Vector3.BACK, IDLE_CANT_RADIANS), IDLE_PALM_OFFSET)
var bow: Node3D
var arrow: Node3D
var _string: ImmediateMesh
var _string_material: StandardMaterial3D
var _string_node: MeshInstance3D
var _idle_fit_enabled := false
var _tip_y := 0.68
var _tip_z := 0.18
var _path := ""
var _aim_back := Vector3.ZERO
var _pull_depth := 0.0
var _limbs: MeshInstance3D
var _notches: Array[Vector2]
var _local_geometry_valid := false
var _last_draw_point := Vector3.ZERO
var _asset_fit := Transform3D.IDENTITY
## The nocked arrow's place as last set (`_brace`): a transform set to the
## same value still moves the arrow's instances in the renderer.
var _arrow_placed := false
var _arrow_point := Vector3.ZERO
var _arrow_scale := Vector3.ONE

func _init() -> void:
	name = "RangerBow"
	_string = ImmediateMesh.new()
	_string_material = CombatEffectMesh.material()
	_string_material.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	_string_node = MeshInstance3D.new()
	_string_node.name = "LiveBowstring"
	_string_node.mesh = _string
	_string_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_string_node)
	arrow = instantiate_arrow()
	if arrow != null:
		arrow.name = "NockedArrow"
		add_child(arrow)
	set_asset(DEFAULT_BOW)

## The loose GLB loader keeps the imported per-corner paint in COLOR_0
## but leaves vertex albedo off. The nocked and flying instances share
## one small override, leaving the cached source untouched.
static func instantiate_arrow() -> Node3D:
	var result := GlbSceneCache.instantiate(ARROW_PATH)
	if result != null:
		var shaft := result.find_child("FletchedArrow", true, false) as MeshInstance3D
		if shaft != null:
			if _arrow_material == null:
				_arrow_material = shaft.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
				_arrow_material.vertex_color_use_as_albedo = true
			shaft.material_override = _arrow_material
	return result

func set_asset(path: String) -> void:
	if path == _path:
		return
	var instance := GlbSceneCache.instantiate(path)
	if instance == null:
		return
	if is_instance_valid(bow):
		remove_child(bow)
		bow.queue_free()
	bow = instance
	_path = path
	# Current imported bows stand on Y and curve in X; the live string curves
	# in Z. Center the wood at Y=0, excluding the string behind it.
	var index := CURRENT_BOWS.find(path)
	var current := index >= 0
	var grip_x: float = HANDLE_X[index] if current else 0.0
	_asset_fit = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(0, 0, -grip_x)) if current else Transform3D.IDENTITY
	_notches = NOTCHES[index] if current else AMBERWOOD_NOTCHES
	_tip_y = _notches[0].x if current else 0.68
	_tip_z = _notches[0].y if current else 0.18
	if current:
		preload("res://src/actors/equipment_finish.gd").apply(bow, path)
	add_child(bow)
	bow.transform = (IDLE_FIT_TRANSFORM if _idle_fit_enabled else Transform3D.IDENTITY) * _asset_fit
	var rest_string := bow.find_child("RestString", true, false) as Node3D
	if rest_string != null:
		rest_string.hide()
	_limbs = null
	for child: Node in bow.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if current and mesh.get_blend_shape_count() == 3 and mesh.find_blend_shape_by_name(&"Draw_1") == 0:
			_limbs = mesh
			break
	_local_geometry_valid = false
	_arrow_placed = false

func set_idle_fit(enabled: bool) -> void:
	if enabled == _idle_fit_enabled:
		return
	_idle_fit_enabled = enabled
	var fit := IDLE_FIT_TRANSFORM if enabled else Transform3D.IDENTITY
	if bow != null:
		bow.transform = fit * _asset_fit
	if _string_node != null:
		_string_node.transform = fit

func pose(grip: Vector3, draw_hand: Vector3, up: Vector3, forward: Vector3,
		is_drawing: bool, release_time: float, size: float, arrow_size := 1.0,
		follow_through := false) -> void:
	global_position = grip
	var back := (draw_hand - grip).normalized() if is_drawing else -forward.normalized()
	if is_drawing:
		_aim_back = back
	elif release_time >= 0.0 and follow_through:
		# A release can be the first pose received from the server.
		# Keep the shot frame tied to the actor if they turn or re-equip.
		back = -shot_line(forward.normalized(), up, size / arrow_size)
	elif release_time >= 0.0 and _aim_back.length_squared() > 0.01:
		back = _aim_back
	if absf(back.dot(up)) > 0.95:
		back = -forward.normalized()
	var right := up.cross(back).normalized()
	var pose_basis := Basis(right, back.cross(right).normalized(), back)
	if follow_through and release_time >= 0.0:
		# Let the bow turn in the hand as the string passes the sleeve.
		var roll := smoothstep(.014, .042, release_time) * deg_to_rad(31.0)
		pose_basis *= Basis(Vector3.UP, roll)
	if not is_drawing and release_time < 0.0 and is_inside_tree():
		pose_basis = global_basis.orthonormalized().slerp(pose_basis, 0.2)
	global_basis = pose_basis.scaled(Vector3.ONE * size)
	var draw_point := to_local(draw_hand) if is_drawing else Vector3(0, 0, _tip_z)
	draw_point.x = 0.0
	# Damped string recoil immediately after release, then a quiet braced string.
	if is_drawing:
		_pull_depth = draw_point.z
	elif follow_through and release_time >= 0.0:
		var recoil := release_time - .045
		if recoil < 0.0:
			var draw := _pull_depth if _pull_depth > 0.0 else DRAW * arrow_size / size
			draw_point.z = lerpf(maxf(draw, _tip_z), _tip_z, smoothstep(0.0, .045, release_time))
		else:
			draw_point.z -= sin(recoil * 105.0) * exp(-recoil * 30.0) * .020
	elif release_time >= 0.0:
		draw_point.z += sin(release_time * 95.0) * exp(-release_time * 24.0) * 0.055
	_brace(draw_point, is_drawing, size, arrow_size)

## The bow carried at ease in a closed fist whose frame is `grip`: braced,
## with no arrow nocked. What `pose` does when not drawing or releasing, less
## the aiming frame the carry replaces.
func carry(grip: Transform3D, size: float, arrow_size := 1.0) -> void:
	_aim_back = Vector3.ZERO
	_pull_depth = 0.0
	global_transform = Transform3D(grip.basis.orthonormalized().scaled(Vector3.ONE * size),
		grip.origin)
	_brace(Vector3(0, 0, _tip_z), false, size, arrow_size)

func brace_height() -> float:
	return _tip_z

## Rest on the shelf above the fingers, on the drawing side of the
## handle. The Sunmane recurve has a much broader metal guard.
func arrow_rest() -> Vector3:
	return Vector3(.033, .081, 0) if _path == CURRENT_BOWS[1] else Vector3(.026, .084, 0)

## The grip rests below and to one side of the shaft. Tilt the bow
## enough to keep the nock, the shelf and the target on one line.
func shot_line(forward: Vector3, up: Vector3, fit: float) -> Vector3:
	var shelf := arrow_rest() * fit
	var pitch := atan2(shelf.y, DRAW)
	var yaw := atan2(shelf.x, Vector2(DRAW, shelf.y).length())
	# An animated rig can pitch relative to world up. Build the shelf
	# offset in the plane normal to the shot so it cannot stretch the
	# draw or leave a non-unit axis for the wrist solver.
	var side := up.cross(forward).normalized()
	var vertical := forward.cross(side)
	return ((forward * cos(yaw) + side * sin(yaw)) * cos(pitch) - vertical * sin(pitch)).normalized()

## Intersect the moving notch with a circle about the draw hand. This keeps
## each half-string at its braced length even between the authored shapes.
func _bend(depth: float) -> Vector2:
	if _limbs == null:
		return Vector2(_tip_y, _tip_z)
	var index := 0 if depth <= .32 else (1 if depth <= .55 else 2)
	var start := _notches[index]
	var step := _notches[index + 1] - start
	var to_hand := Vector2(0.0, clampf(depth, _tip_z, .77)) - start
	var along := step.dot(to_hand)
	var excess := to_hand.length_squared() - _tip_y * _tip_y
	var root := sqrt(maxf(0.0, along * along - step.length_squared() * excess))
	var fraction := clampf(excess / (along + root), 0.0, 1.0)
	for i: int in 3:
		var weight := fraction if i == index else (1.0 - fraction if i == index - 1 else 0.0)
		_limbs.set_blend_shape_value(i, weight)
	return start + step * fraction

## Bends the limbs and strings the bow to `draw_point`, and nocks the arrow
## there while drawing.
func _brace(draw_point: Vector3, is_drawing: bool, size: float, arrow_size: float) -> void:
	if not _local_geometry_valid or draw_point != _last_draw_point:
		var tip := _bend(draw_point.z)
		var upper_tip := Vector3(0, tip.x, tip.y)
		var lower_tip := Vector3(0, -tip.x, tip.y)
		_string.clear_surfaces()
		_string.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _string_material)
		CombatEffectMesh.line(_string, upper_tip, draw_point,
			0.0035, Color(0.82, 0.77, 0.58), Vector3.RIGHT)
		CombatEffectMesh.line(_string, draw_point, lower_tip,
			0.0035, Color(0.82, 0.77, 0.58), Vector3.RIGHT)
		_string.surface_end()
		_last_draw_point = draw_point
		_local_geometry_valid = true
	if arrow != null:
		arrow.visible = is_drawing
		if not is_drawing:
			return
		# Shared animation positions preserve draw length across race proportions.
		# Fit the bow to stature, and the arrow to the animated skeleton's units.
		var arrow_scale := Vector3.ONE * arrow_size / maxf(size, 0.01)
		if not _arrow_placed or arrow_scale != _arrow_scale or draw_point != _arrow_point:
			var direction := (arrow_rest() - draw_point).normalized()
			arrow.transform = Transform3D(Basis.looking_at(direction, Vector3.UP).scaled(arrow_scale), draw_point)
			_arrow_placed = true
			_arrow_scale = arrow_scale
			_arrow_point = draw_point

func nock_position() -> Vector3:
	return global_transform * _last_draw_point
