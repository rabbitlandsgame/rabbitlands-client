extends RefCounted
## Crossfade an articulated skeleton in model space. Keep each joint at
## its local distance from the parent. Fold the knee when a foot would
## pass below the path between the incoming and outgoing support poses.
var _tips := {}
var _palms := PackedInt32Array()
var _props := PackedInt32Array()
var _feet := PackedInt32Array()
var _positions := PackedVector3Array()
var _rig: Skeleton3D
var _source: Array[Transform3D] = []
var _incoming: Array[Transform3D] = []
var _pose: Array[Transform3D] = []
var _local := PackedVector3Array()
var _from: Array[Quaternion] = []
var _last: Array[Quaternion] = []
var _elastic := false
var _bones := PackedInt32Array()
var _parents := PackedInt32Array()

func _capture() -> void:
	var count := _rig.get_bone_count()
	_source.resize(count)
	_from.resize(count)
	_last.resize(count)
	_incoming.resize(count)
	_pose.resize(count)
	_local.resize(count)
	_positions.resize(count)
	for i in _bones:
		if _elastic:
			_source[i] = _rig.get_bone_pose(i)
			continue
		_source[i] = _rig.get_bone_global_pose(i)
		_from[i] = _source[i].basis.get_rotation_quaternion()
		_last[i] = _from[i]
		_local[i] = _rig.get_bone_pose_position(i)

func _blend_rig(t: float, lift: float) -> void:
	for i in _bones:
		_incoming[i] = _rig.get_bone_global_pose(i)
		# A fast gait can carry the next pose through 180 degrees
		# mid-fade. Stay on the same arc as the previous frame.
		var to := _incoming[i].basis.get_rotation_quaternion()
		if to.dot(_last[i]) < 0:
			to = -to
		_last[i] = to
		var rotation := _from[i].slerpni(to, t) if _from[i].dot(to) < 0 else _from[i].slerp(to, t)
		var scale := _source[i].basis.get_scale().lerp(_incoming[i].basis.get_scale(), t)
		var orientation := Basis(rotation).scaled_local(scale)
		var parent := _parents[i]
		var pos := _local[i].lerp(_rig.get_bone_pose_position(i), t)
		_positions[i] = pos
		var origin := _pose[parent] * pos if parent >= 0 else pos + Vector3.UP * lift
		_pose[i] = Transform3D(orientation, origin)
	for joint in _props:
		var end: Vector3 = _pose[joint].basis * _tips[joint]
		var drop := -_pose[joint].origin.y
		var radius := end.length()
		if end.y < drop and drop < 0 and radius > .0001:
			var axis := end.cross(Vector3.UP).normalized()
			if not axis.is_zero_approx():
				var angle := acos(clampf(-drop / radius, .0, 1.0)) - acos(clampf(-end.y / radius, .0, 1.0))
				_pose[joint].basis = Basis(axis, angle) * _pose[joint].basis
	for foot in _feet:
		_reach(foot, t)
	for i in _bones:
		var parent := _parents[i]
		if parent < 0:
			_rig.set_bone_pose(i, _pose[i])
		else:
			var basis := _pose[parent].basis.inverse() * _pose[i].basis
			_rig.set_bone_pose(i, Transform3D(basis, _positions[i]))

# Target the point midway between the two authored foot paths. Keep
# the reach of each link, even when the two poses are a stride apart.
func _reach(end: int, weight: float) -> void:
	var mid := _parents[end]
	var hip := _parents[mid]
	var start := _pose[hip].origin
	var joint := _pose[mid].origin
	var foot := _pose[end].origin
	var target := _source[end].origin.lerp(_incoming[end].origin, weight)
	# Leave the airborne pose alone. Ease only feet that would otherwise
	# cut below the path between the two support poses.
	var rise := .0 if _palms.has(end) else target.y - foot.y
	if _tips.has(end):
		var tip: Vector3 = _tips[end]
		var point := _pose[end] * tip
		var path := (_source[end] * tip).lerp(_incoming[end] * tip, weight)
		rise = maxf(rise, minf(.001, path.y) - point.y)
	target.y = foot.y + rise
	if rise <= .0005:
		return
	var first := joint - start
	var last := foot - joint
	var a := first.length()
	var b := last.length()
	var weight_xz := .17 * smoothstep(.0, .045 * (a + b), rise)
	target.x = lerpf(foot.x, target.x, weight_xz)
	target.z = lerpf(foot.z, target.z, weight_xz)
	var toward := target - start
	var length := toward.length()
	if minf(a, b) < .0001 or length < .0001:
		return
	var x := toward / length
	var old := (foot - start).normalized()
	if old.is_zero_approx():
		return
	var y := first - old * first.dot(old)
	y = Quaternion(old, x) * y
	if y.length_squared() < .00000001:
		return
	var reach := clampf(length, absf(a - b) + .00001, a + b - .00001)
	var along := (a * a - b * b + reach * reach) / (2.0 * reach)
	var high := sqrt(maxf(0, a * a - along * along))
	var upper := x * along + y.normalized() * high
	var lower := x * reach - upper
	var top := Quaternion(first / a, upper.normalized())
	var bottom := Quaternion(last / b, lower.normalized())
	_pose[hip].basis = Basis(top) * _pose[hip].basis
	_pose[mid].basis = Basis(bottom) * _pose[mid].basis
