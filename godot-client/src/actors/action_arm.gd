extends RefCounted
## Arm pose in fractions of reach from the shoulder, with +X pointing
## outwards on either side. The elbow pole sets the bend plane.
## Use arm lengths so short and tall rigs keep their reach.
static func solve(parent: Quaternion, wrist: Vector3, side: float, palm: float,
		elbow := Vector3(0.69, -0.88, -0.60)) -> Array[Quaternion]:
	var aim := Vector3(wrist.x * side, wrist.y, wrist.z)
	var reach := clampf(aim.length(), 0.40, 0.996)
	aim = aim.normalized()
	var pole := Vector3(elbow.x * side, elbow.y, elbow.z)
	var hinge := pole.cross(aim).normalized()
	# Upper and lower segments are 0.297 and 0.280 in the shared rest pose.
	const UPPER := 0.5146
	const LOWER := 1.0 - UPPER
	var lift := acos(clampf((reach * reach + UPPER * UPPER - LOWER * LOWER) / (2.0 * reach * UPPER), -1.0, 1.0))
	var bend := acos(clampf((reach * reach - UPPER * UPPER - LOWER * LOWER) / (2.0 * UPPER * LOWER), -1.0, 1.0))
	var axis := aim.rotated(hinge, -lift)
	var plane := Basis(hinge, axis, hinge.cross(axis)).orthonormalized()
	var roll := Quaternion(Vector3.UP, 0.305 * side)
	var flex := roll * Vector3.RIGHT
	return [(parent.inverse() * plane.get_rotation_quaternion() * roll.inverse()).normalized(),
		Quaternion(flex, bend), Quaternion(flex, deg_to_rad(palm)) * Quaternion(Vector3.UP, -side * 0.18)]
