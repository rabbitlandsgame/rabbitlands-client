class_name IsometricCameraController
extends Node3D

@export_range(-80.0, -15.0) var pitch_degrees := -60.0
@export var yaw_degrees := 0.0
@export_range(3.0, 100.0) var distance := 26.0
@export var zoom_step := 2.5
@export var rotation_sensitivity := 0.25
const KEYBOARD_SPEED_MIN := 15.0
const KEYBOARD_SPEED_MAX := 180.0
const KEYBOARD_SPEED_DEFAULT := 90.0
## Degrees per second for both keyboard orbit axes, independent of mouse sensitivity.
@export var keyboard_speed := KEYBOARD_SPEED_DEFAULT:
	set(value):
		keyboard_speed = clampf(value, KEYBOARD_SPEED_MIN, KEYBOARD_SPEED_MAX) \
			if is_finite(value) else KEYBOARD_SPEED_DEFAULT
# The camera's near plane follows the zoom: a quarter of the orbit distance,
# never wider than the 1 m the scene is authored for, never narrower than
# 0.2 m. The width matters because the client renders through GL
# Compatibility, whose depth buffer is fixed-point: the resolvable depth step
# at distance z is about z^2 / (near * 2^24) metres, so at the engine default
# near of 0.05 every authored 5 mm clearance in the map kits shimmers from
# 100 m away. At 1 m the step is 0.6 mm; even at this floor of 0.2 m it is
# 3 mm, still inside those clearances - and the plane is only ever that
# narrow while the camera sits closer than a metre from its focus, when the
# frame is a portrait and the far vista is mostly out of it.
const NEAR_PLANE_RATIO := 0.25
const NEAR_PLANE_MAX := 1.0
const NEAR_PLANE_MIN := 0.2
# The floor keeps the focused actor outside the (shrinking) near plane: at
# 1.5 m the plane sits 0.375 m out and the actor's surface no closer than
# about a metre. Interiors keep their own tighter limits through their
# manifests' camera blocks, which override these.
@export var min_distance := 1.5
@export var max_distance := 90.0
## The far plane: fitted to the orbit distance on LOW with fog at the cut
## (view_reach.gd), just before each draw; MEDIUM and HIGH keep the scene's.
const ViewReach := preload("res://src/world/view_reach.gd")

@onready var camera: Camera3D = %Camera

const LOOK_HEIGHT := 1.2
var focus := Vector3.ZERO
var _portrait_height := 0.0
var _look_target := Vector3.ZERO
## World-space framing retained when a cinematic hands its view to normal play.
var follow_offset := Vector3.ZERO
var _last_follow_position := Vector3.ZERO
var _follow_arrival := Vector3.INF
var _follow_arrival_until := 0.0
const FOLLOW_ARRIVAL_SECONDS := 6.0
var _rotating := false
var _view_reach: ViewReach
var _sightline := PhysicsRayQueryParameters3D.new()
var _clear_angle := 0.0
var _clear_focus := Vector3.INF

func _ready() -> void:
	_update_camera()
	_view_reach = ViewReach.new(camera)
	_watch_view_reach()

func _enter_tree() -> void:
	if _view_reach != null:
		_watch_view_reach()

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_fit_view_reach):
		RenderingServer.frame_pre_draw.disconnect(_fit_view_reach)
	if _view_reach != null:
		_view_reach.release()

func _watch_view_reach() -> void:
	if not RenderingServer.frame_pre_draw.is_connected(_fit_view_reach):
		RenderingServer.frame_pre_draw.connect(_fit_view_reach)

## Runs just before every draw, after the frame's scripts have moved the rig
## and rewritten the fog, so the far plane and its fog fit the frame drawn.
## The rig reads the graphics quality itself; nothing needs to tell it.
func _fit_view_reach() -> void:
	if _view_reach != null:
		_view_reach.fit(distance, LookProfile.quality())

## The rig's far-plane fit (view_reach.gd), for diagnostics and tests.
func view_reach() -> ViewReach:
	return _view_reach

func set_focus(value: Vector3, portrait_height := 0.0) -> void:
	_portrait_height = portrait_height
	_last_follow_position = value
	if _follow_arrival.is_finite():
		if value.distance_to(_follow_arrival) <= 0.25:
			_follow_arrival = Vector3.INF
		elif Time.get_ticks_msec() / 1000.0 < _follow_arrival_until:
			# The acknowledged native run may still be reaching the staged combat
			# post. Keep its intended framing while orbit and zoom remain usable.
			_update_camera()
			return
		else:
			# A blocked or interrupted run must not cause a delayed camera jump.
			follow_offset = focus - value
			_follow_arrival = Vector3.INF
	focus = value + follow_offset
	_update_camera()

## Adopt an authored look-at view as an ordinary, controllable orbit camera.
## arrival is a visual destination only; this never moves the followed actor.
## A `far` the view names other than the scene's or one the rig fitted is
## kept: the rig fits the far plane again only once it is given back
## (view_reach.gd).
func adopt_world_view(view: Dictionary, followed_position: Vector3,
		arrival := Vector3.INF) -> bool:
	var pose: Transform3D = view.get("transform", Transform3D.IDENTITY)
	var target: Vector3 = view.get("target", Vector3.INF)
	if not is_instance_valid(camera) or not pose.is_finite() or not target.is_finite() \
			or not followed_position.is_finite(): return false
	var orbit_focus := target - Vector3.UP * LOOK_HEIGHT
	var offset := global_basis.inverse() * (pose.origin - orbit_focus)
	var next_distance := offset.length()
	if next_distance < min_distance or next_distance > max_distance: return false
	var next_pitch := -rad_to_deg(asin(clampf(offset.y / next_distance, -1.0, 1.0)))
	if next_pitch < -80.0 or next_pitch > -15.0: return false
	var reference: Vector3 = arrival if arrival.is_finite() else followed_position
	_clear_angle = 0.0
	_portrait_height = 0.0
	focus = orbit_focus
	follow_offset = orbit_focus - reference
	_last_follow_position = followed_position
	_follow_arrival = reference if reference.distance_to(followed_position) > 0.25 else Vector3.INF
	_follow_arrival_until = Time.get_ticks_msec() / 1000.0 + FOLLOW_ARRIVAL_SECONDS
	distance = next_distance
	pitch_degrees = next_pitch
	yaw_degrees = rad_to_deg(atan2(offset.x, offset.z))
	_rotating = false
	_update_camera()
	camera.fov = float(view.get("fov", camera.fov))
	camera.near = float(view.get("near", camera.near))
	camera.far = float(view.get("far", camera.far))
	return true

func capture_follow_state() -> Dictionary:
	return {"offset":follow_offset, "last_position":_last_follow_position, "portrait_height":_portrait_height,
		"arrival":_follow_arrival, "remaining":maxf(0.0,
			_follow_arrival_until - Time.get_ticks_msec() / 1000.0)}

func restore_follow_state(state: Dictionary) -> void:
	_portrait_height = state.get("portrait_height", 0.0)
	follow_offset = state.get("offset", Vector3.ZERO)
	_last_follow_position = state.get("last_position", focus - follow_offset)
	_follow_arrival = state.get("arrival", Vector3.INF)
	_follow_arrival_until = Time.get_ticks_msec() / 1000.0 + float(state.get("remaining", 0.0))

## Explicit reset/session boundaries return the pivot to the followed actor.
func reset_follow_offset() -> void:
	_clear_angle = 0.0
	_clear_focus = Vector3.INF
	focus -= follow_offset
	if _follow_arrival.is_finite(): focus = _last_follow_position
	follow_offset = Vector3.ZERO
	_follow_arrival = Vector3.INF
	_update_camera()

func rebase_world(frame: Transform3D) -> void:
	focus = frame * focus
	if _clear_focus.is_finite(): _clear_focus = frame * _clear_focus
	_last_follow_position = frame * _last_follow_position
	follow_offset = frame.basis * follow_offset
	if _follow_arrival.is_finite(): _follow_arrival = frame * _follow_arrival
	yaw_degrees += rad_to_deg(frame.basis.get_euler().y)
	_update_camera()

func handle_mouse_button(event: InputEventMouseButton) -> bool:
	if event.button_index == MOUSE_BUTTON_MIDDLE:
		_rotating = event.pressed
		return true
	if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		distance = clampf(distance - zoom_step, min_distance, max_distance)
		_update_camera()
		return true
	if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		distance = clampf(distance + zoom_step, min_distance, max_distance)
		_update_camera()
		return true
	return false

func handle_mouse_motion(event: InputEventMouseMotion) -> bool:
	if _rotating:
		yaw_degrees -= event.relative.x * rotation_sensitivity
		pitch_degrees = clampf(pitch_degrees - event.relative.y * rotation_sensitivity, -80.0, -15.0)
		_update_camera()
		return true
	return false

func cancel_rotation() -> void:
	_rotating = false

## Left/right orbit the player; up/down raise/lower the viewing angle.
func handle_keyboard(axes: Vector2, delta: float) -> void:
	if axes == Vector2.ZERO:
		return
	yaw_degrees -= axes.x * keyboard_speed * delta
	pitch_degrees = clampf(pitch_degrees - axes.y * keyboard_speed * delta, -80.0, -15.0)
	_update_camera()

func screen_to_ground(screen_position: Vector2, ground_height: float) -> Variant:
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	if absf(direction.y) < 0.0001:
		return null
	var distance_to_plane := (ground_height - origin.y) / direction.y
	if distance_to_plane < 0.0:
		return null
	return origin + direction * distance_to_plane

func ray_origin(screen_position: Vector2) -> Vector3:
	return camera.project_ray_origin(screen_position)

func ray_direction(screen_position: Vector2) -> Vector3:
	return camera.project_ray_normal(screen_position)

func camera_diagnostics() -> Dictionary:
	return {
		"focus": focus,
		"follow_offset": follow_offset,
		"rig_transform": global_transform,
		"camera_transform": camera.global_transform if is_instance_valid(camera) else Transform3D.IDENTITY,
		"yaw_degrees": yaw_degrees,
		"pitch_degrees": pitch_degrees,
		"distance": distance,
		"far": camera.far if is_instance_valid(camera) else 0.0,
		"view_reach": _view_reach.state() if _view_reach != null else {},
	}

func _update_camera() -> void:
	if not is_instance_valid(camera):
		return
	var yaw := deg_to_rad(yaw_degrees)
	var offset := _orbit_offset(Vector3(sin(yaw), 0, cos(yaw)), -pitch_degrees)
	# Raise the orbit pivot along with the aim over the last zoom step.
	# At full zoom the camera stays one orbit radius from the face at any pitch.
	var closeup := 0.0
	if _portrait_height > 0.0 and follow_offset.is_zero_approx() and not _follow_arrival.is_finite():
		closeup = 1.0 - smoothstep(min_distance, min_distance + zoom_step, distance)
	global_position = focus + Vector3.UP * (_portrait_height * closeup)
	_look_target = global_position + Vector3.UP * (LOOK_HEIGHT * (1.0 - closeup))
	camera.position = offset
	camera.near = clampf(distance * NEAR_PLANE_RATIO,
		NEAR_PLANE_MIN, NEAR_PLANE_MAX)
	camera.look_at(_look_target, Vector3.UP)


## Keep the requested pitch and zoom. Only adjust this frame's rendered
## orbit when a ridge stands between the camera and the player. The actor
## must stay in view going uphill. Ease back down after cresting the ridge.
func clear_terrain(space: PhysicsDirectSpaceState3D, mask: int, delta: float) -> void:
	if space == null or not follow_offset.is_zero_approx() or _follow_arrival.is_finite():
		_clear_angle = 0.0
		_clear_focus = Vector3.INF
		return
	var yaw := deg_to_rad(yaw_degrees)
	var direction := Vector3(sin(yaw), 0, cos(yaw))
	var requested := -pitch_degrees
	_sightline.collision_mask = mask
	_sightline.from = focus + Vector3.UP * 0.24
	var viewport := camera.get_viewport().get_visible_rect().size
	var aspect := viewport.x / maxf(1.0, viewport.y) if camera.keep_aspect == Camera3D.KEEP_HEIGHT else 1.0
	var half_width := camera.near * tan(deg_to_rad(camera.fov * 0.5)) * aspect
	var edge := global_basis * Vector3(direction.z, 0.0, -direction.x) * half_width
	var angle := _safe_angle(space, direction, requested, edge)
	var travel := focus - _clear_focus
	if travel.length_squared() < 16.0:
		var previous := maxf(requested, _clear_angle)
		# Lead the moving near plane by a fraction of a second. Keep the
		# real clearance as a hard floor even on a sudden turn or a hitch.
		if delta > 0.0 and travel.length_squared() > 0.000001:
			var lead := (travel * (0.30 / delta)).limit_length(3.0)
			# Split the lead between the rider and the near plane. Using the
			# full extrapolated height at the rider can put the ray underground
			# as the pitch of a slope changes.
			_sightline.from += lead * 0.5
			var ahead := _safe_angle(space, direction, angle, edge, lead)
			if ahead > previous:
				var lift := minf(30.0, 5.0 * (ahead - previous) + 1.0)
				angle = maxf(angle, minf(ahead, previous + lift * delta))
			else:
				angle = ahead
		if previous > angle:
			var release := minf(55.0, 6.0 * (previous - angle) + 2.0)
			angle = move_toward(previous, angle, release * delta)
	_clear_focus = focus
	_clear_angle = angle if angle > requested else 0.0
	if _clear_angle > 0.0:
		camera.position = _orbit_offset(direction, angle)
		camera.look_at(_look_target, Vector3.UP)


func _orbit_offset(direction: Vector3, angle: float) -> Vector3:
	var elevation := deg_to_rad(angle)
	return (direction * cos(elevation) + Vector3.UP * sin(elevation)) * distance


func _safe_angle(space: PhysicsDirectSpaceState3D, direction: Vector3,
		requested: float, edge: Vector3, lead := Vector3.ZERO) -> float:
	if not _hits_terrain(space, direction, requested, edge, lead):
		return requested
	var low := requested
	var high := 80.0
	for step: int in 8:
		var mid := (low + high) * 0.5
		if _hits_terrain(space, direction, mid, edge, lead):
			low = mid
		else:
			high = mid
	return minf(high + 0.32, 80.0)


func _hits_terrain(space: PhysicsDirectSpaceState3D, direction: Vector3, angle: float,
		edge: Vector3, lead: Vector3) -> bool:
	var offset := global_basis * _orbit_offset(direction, angle)
	var clearance := minf(2.10 * camera.near, offset.y * 0.6)
	var bottom := global_position + offset + lead - Vector3.UP * clearance
	return _blocked(space, bottom) or _blocked(space, bottom + edge) or _blocked(space, bottom - edge)


func _blocked(space: PhysicsDirectSpaceState3D, end: Vector3) -> bool:
	_sightline.to = end
	var hit := space.intersect_ray(_sightline)
	if hit.is_empty():
		return false
	if _is_terrain(hit):
		return true
	# A bridge has its own cutaway. A ridge beyond it still needs the
	# camera to lift. Bound the extra queries even on stacked walkways.
	var blocked := false
	var skipped: Array[RID] = []
	for walk: int in 3:
		skipped.append(hit.rid)
		_sightline.exclude = skipped
		hit = space.intersect_ray(_sightline)
		if hit.is_empty():
			break
		blocked = _is_terrain(hit)
		if blocked:
			break
	_sightline.exclude = []
	return blocked


func _is_terrain(hit: Dictionary) -> bool:
	var body := hit.get("collider") as StaticBody3D
	if body == null:
		return false
	var label := String(body.name)
	if label.begins_with("StreamView_"):
		label = label.get_slice("__", 1)
	return label.begins_with("Terrain_") or label.begins_with("Walk_Terrain")
