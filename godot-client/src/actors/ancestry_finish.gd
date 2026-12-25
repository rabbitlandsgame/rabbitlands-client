extends RefCounted
## Bind-space landmarks on the seven imported ancestry pairs. A single eye
## can cover several disconnected atlas islands, including both the body and
## the separate eye patch. Keep their highlights in the same original frame.
##
## In millimetres, measured on the undyed meshes with the eye masks enabled:
## two iris centres (negative then positive X), iris radius in W, outward angle
## in degrees, mouth Y/Z and half width, then the pupil's two radii as fractions
## of the iris. The last value sets how much of the source iris to replace.
const PROFILES := {
	"greyhaven_female": [Vector4(-37, 1613.3, 70, 8.6), Vector4(36.4, 1613.1, 70, 8.6),
		Vector4(10, 1546, 88, 24), Vector3(.43, .45, .84)],
	"greyhaven_male": [Vector4(-33.1, 1624.6, 83.5, 7.5), Vector4(32.7, 1624.5, 84, 7.5),
		Vector4(12, 1571, 101, 27), Vector3(.41, .45, .88)],
	"orun_female": [Vector4(-38.8, 1629.4, 86, 10), Vector4(38.2, 1629.4, 86, 10),
		Vector4(18, 1553, 100, 27), Vector3(.48, .57, .79)],
	"orun_male": [Vector4(-38.1, 1635.2, 85, 7.7), Vector4(37.1, 1635.2, 85, 7.7),
		Vector4(27, 1564, 101, 29), Vector3(.40, .51, .88)],
	"votary_female": [Vector4(-35.7, 1612.5, 83, 8.1), Vector4(34.2, 1612.5, 83, 8.1),
		Vector4(7, 1547, 95.5, 23), Vector3(.42, .46, .91)],
	"votary_male": [Vector4(-28.4, 1613, 83, 8.3), Vector4(28.5, 1613, 83, 8.3),
		Vector4(2, 1556, 96, 25), Vector3(.39, .44, .90)],
	"stoneborn_female": [Vector4(-35.4, 1624, 68, 7.0), Vector4(35.4, 1624, 68, 7.0),
		Vector4(5, 1563, 93, 28), Vector3(.38, .43, .77)],
	"stoneborn_male": [Vector4(-31.4, 1628.3, 75, 7.6), Vector4(31, 1628.3, 75, 7.6),
		Vector4(14, 1560, 98, 31), Vector3(.38, .43, .79)],
	"glasswarden_female": [Vector4(-36.9, 1644, 121, 6.7), Vector4(37.2, 1644, 121, 6.7),
		Vector4(8, 1573, 137, 28), Vector3(.31, .46, .97)],
	"glasswarden_male": [Vector4(-35.8, 1655.4, 102, 8.1), Vector4(35.5, 1655.1, 102, 8.1),
		Vector4(13, 1587, 129, 28), Vector3(.31, .46, .97)],
	"mycelari_female": [Vector4(-40.2, 1628.4, 79, 12.7), Vector4(41, 1628.4, 79, 12.7),
		Vector4(8, 1557, 99, 24), Vector3(.64, .62, .60)],
	"mycelari_male": [Vector4(-37.6, 1637.7, 95, 11.1), Vector4(39.8, 1637.7, 94, 11.1),
		Vector4(14, 1563, 122, 29), Vector3(.63, .62, .66)],
	"ssarathi_female": [Vector4(-49.8, 1684.9, 85.4, 11), Vector4(49.9, 1684.9, 85.5, 11),
		Vector4(57, 0, 0, 0), Vector3(.24, .61, .71)],
	"ssarathi_male": [Vector4(-51.8, 1661.4, 116, 10.2), Vector4(51.8, 1661.5, 116, 10.2),
		Vector4(53, 0, 0, 0), Vector3(.23, .63, .74)]
}

static func key(config: Dictionary) -> String:
	return str(config.get("culture", "")) + "_" + str(config.get("gender", ""))

static func bind_face(material: ShaderMaterial, config: Dictionary) -> void:
	var profile: Array = PROFILES.get(key(config), [])
	if profile.is_empty():
		return
	material.set_shader_parameter("orbit_negative", profile[0])
	material.set_shader_parameter("orbit_positive", profile[1])
	var mouth: Vector4 = profile[2]
	material.set_shader_parameter("orbit_sine", sin(deg_to_rad(mouth.x)))
	material.set_shader_parameter("ancestry_mouth", Vector3(mouth.y, mouth.z, mouth.w))
	material.set_shader_parameter("pupil_shape", profile[3])
	material.set_shader_parameter("crystal_eye", config.get("culture") == "glasswarden")
