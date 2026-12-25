extends RefCounted
## Grip paths in rider space. The origin is the midpoint of the shoulders.
## +Z points over the neck, -X out to the rider's right. Each key specifies
## phase, front palm (metres), shaft yaw/elevation and elbow swivels (degrees),
## then torso flexion, turn and lateral bend. A left cut mirrors the whole arc.
## The contact key has phase 0. Recovery always finishes back in guard.
const GUARD := [Vector3(-0.334, -0.197, 0.355), Vector4(-21.4, 60.9, 38.3, 0), Vector3(4.1, -6, 1.9)]
const BLADE := [
	[-1.0, GUARD],
	[-0.67, [Vector3(-0.407, -0.049, 0.265), Vector4(-52.2, 72.5, 51.8, 0), Vector3(2, -17.1, 5.9)]],
	[-0.36, [Vector3(-0.457, 0.169, 0.206), Vector4(-105.2, 65.3, 64.3, 0), Vector3(-3, -27.4, 9.7)]],
	[-0.15, [Vector3(-0.407, -0.137, 0.425), Vector4(-57.2, 3.5, 40, 0), Vector3(7.1, -10.6, 12.2)]],
	[0.0, [Vector3(-0.321, -0.38, 0.455), Vector4(-43.9, -20.9, 51.5, 0), Vector3(14.5, 15.5, 16.7)]],
	[0.17, [Vector3(-0.313, -0.376, 0.385), Vector4(-37, -14, 60.1, 0), Vector3(18.1, 25.1, 15.9)]],
	[0.32, [Vector3(-0.323, -0.397, 0.349), Vector4(-40.3, -17, 53.4, 0), Vector3(18.8, 22.9, 14.3)]],
	[0.64, [Vector3(-0.439, -0.312, 0.362), Vector4(-55.3, 13.4, 47.3, 0), Vector3(9.1, 1.2, 5.6)]],
	[1.0, GUARD],
]
const RETURN_CUT := [
	[-1.0, GUARD],
	[-0.62, [Vector3(-0.308, -0.304, 0.364), Vector4(-6.4, 27.7, 64.7, 0), Vector3(8.8, 12.3, 9.4)]],
	[-0.33, [Vector3(-0.317, -0.368, 0.327), Vector4(-16.5, -3.9, 89.8, 0), Vector3(16.5, 27.4, 16.2)]],
	[0.0, [Vector3(-0.314, -0.394, 0.427), Vector4(-39.5, -19.1, 64.8, 0), Vector3(14.7, 12.7, 13.8)]],
	[0.18, [Vector3(-0.493, -0.203, 0.334), Vector4(-62.6, 3.3, 51.2, 0), Vector3(8, -16.2, 13)]],
	[0.32, [Vector3(-0.573, -0.005, 0.167), Vector4(-89.8, 36.9, 62.4, 0), Vector3(2.2, -30.1, 11.5)]],
	[0.65, [Vector3(-0.467, -0.093, 0.217), Vector4(-69.6, 64.3, 55.7, 0), Vector3(2, -19.1, 7)]],
	[1.0, GUARD],
]
const POINT := [
	[-1.0, GUARD],
	[-0.41, [Vector3(-0.4, -0.166, 0.16), Vector4(-43.3, 27.9, 65.3, 0), Vector3(0.1, -23, 8.7)]],
	[-0.18, [Vector3(-0.348, -0.262, 0.274), Vector4(-34.1, -1.1, 62.2, 0), Vector3(6.6, -10, 13.2)]],
	[0.0, [Vector3(-0.338, -0.382, 0.485), Vector4(-48.6, -20.7, 49.3, 0), Vector3(19.7, 23.3, 20.1)]],
	[0.12, [Vector3(-0.341, -0.324, 0.504), Vector4(-48.4, -13.4, 46.6, 0), Vector3(21.3, 24, 17.9)]],
	[0.5, [Vector3(-0.388, -0.234, 0.271), Vector4(-43.2, 18.8, 51.9, 0), Vector3(11.5, -7.9, 9.4)]],
	[1.0, GUARD],
]
const HIGH := [Vector3(-0.038, -0.004, 0.431), Vector4(-34.8, 32.8, 38.6, 93.6), Vector3(3.5, -14.1, 4.6)]
const HEAVY := [
	[-1.0, HIGH],
	[-0.67, [Vector3(-0.09, 0.059, 0.354), Vector4(-62.9, 50.8, 51.3, 100), Vector3(0.3, -19.5, 6.2)]],
	[-0.36, [Vector3(-0.17, 0.133, 0.318), Vector4(-85.8, 58.2, 47.6, 89.1), Vector3(-5.4, -27.4, 9.3)]],
	[-0.19, [Vector3(-0.185, -0.108, 0.431), Vector4(-43.4, 30.2, 55.8, 110.7), Vector3(3.4, -21.1, 20.2)]],
	[0.0, [Vector3(-0.166, -0.328, 0.429), Vector4(-31.7, -13.6, 51.6, 128.7), Vector3(14, -19.6, 24.6)]],
	[0.18, [Vector3(-0.178, -0.253, 0.432), Vector4(-32.4, 5.8, 54, 118.3), Vector3(11.6, -13.2, 22.1)]],
	[0.32, [Vector3(-0.196, -0.221, 0.42), Vector4(-23, 8.7, 62.3, 113), Vector3(11.2, -3, 18.5)]],
	[0.66, [Vector3(-0.198, -0.069, 0.474), Vector4(-29.2, 17.3, 53.4, 99.3), Vector3(5, -12.5, 12.3)]],
	[1.0, HIGH],
]
const COUCHED := [Vector3(0.039, -0.093, 0.441), Vector4(-56.3, 32.9, 44.1, 108.2), Vector3(6.2, -13.6, 4.9)]
const SPEAR := [
	[-1.0, COUCHED],
	[-0.49, [Vector3(-0.029, -0.055, 0.381), Vector4(-52.9, 27.4, 37.5, 128.7), Vector3(2.5, -23.9, 12.4)]],
	[-0.26, [Vector3(-0.066, -0.088, 0.471), Vector4(-46.7, 13.7, 31.8, 135.5), Vector3(8.4, -17.8, 15.4)]],
	[0.0, [Vector3(-0.069, -0.254, 0.464), Vector4(-45.1, -16.4, 29.3, 150.1), Vector3(22.1, -13, 24)]],
	[0.12, [Vector3(-0.057, -0.186, 0.467), Vector4(-41.8, -5, 34.1, 145.2), Vector3(20, -4.6, 21.8)]],
	[0.47, [Vector3(-0.013, -0.106, 0.411), Vector4(-46.5, 18.9, 43.4, 134.7), Vector3(11, -9.8, 13.8)]],
	[1.0, COUCHED],
]
const CENTRED := [Vector3(0.021, -0.075, 0.447), Vector4(-40.7, 21.2, 45, 116.9), Vector3(6.4, -14.3, 4.7)]
const STAFF := [
	[-1.0, CENTRED],
	[-0.49, [Vector3(-0.04, -0.05, 0.4), Vector4(-47.4, 25.3, 41.4, 126.6), Vector3(1.3, -23, 12.1)]],
	[-0.26, [Vector3(-0.052, -0.099, 0.468), Vector4(-45.1, 11.1, 38.9, 134.4), Vector3(1.8, -16.5, 11.6)]],
	[0.0, [Vector3(-0.073, -0.269, 0.46), Vector4(-47, -17.4, 30.7, 152.1), Vector3(13, -8.8, 15.2)]],
	[0.12, [Vector3(-0.036, -0.192, 0.474), Vector4(-42.3, -5.8, 33.1, 146.2), Vector3(7.3, -5, 14.7)]],
	[0.47, [Vector3(-0.02, -0.086, 0.431), Vector4(-40.5, 14.2, 47.1, 132.6), Vector3(5.3, -13.6, 14.3)]],
	[1.0, CENTRED],
]
const FIST := [Vector3(-0.189, -0.061, 0.36), Vector4(-15.4, 77.7, 34.4, 0), Vector3(8, -6.5, 1.5)]
const JAB := [
	[-1.0, FIST],
	[-0.4, [Vector3(-0.279, -0.005, 0.257), Vector4(-40.6, 76.5, 49.4, 0), Vector3(3.3, -17.3, 9.6)]],
	[0.0, [Vector3(-0.259, -0.3, 0.545), Vector4(23.8, 63.7, 50.9, 0), Vector3(25, 21.7, 20.6)]],
	[0.16, [Vector3(-0.239, -0.313, 0.525), Vector4(21.1, 61.7, 43, 0), Vector3(23.5, 23.8, 20.2)]],
	[0.53, [Vector3(-0.29, -0.123, 0.366), Vector4(-14.4, 76.5, 34.2, 0), Vector3(15.1, 2.6, 11.6)]],
	[1.0, FIST],
]

## The wider guard keeps long handles and counterweights clear of antlers,
## a raised crest, fins and long ears. The same beats land farther out.
const WIDE_GUARD := [Vector3(-0.347, -0.186, 0.295), Vector4(-27.4, 69.3, 31.9, 0), Vector3(1.4, -6.1, 2.1)]
const WIDE_BLADE := [
	[-1.0, WIDE_GUARD],
	[-0.67, [Vector3(-0.408, -0.05, 0.267), Vector4(-51.9, 72.6, 51.4, 0), Vector3(2.3, -17, 5.9)]],
	[-0.36, [Vector3(-0.456, 0.17, 0.203), Vector4(-106.3, 65.1, 63.9, 0), Vector3(-3.1, -27.5, 9.5)]],
	[-0.15, [Vector3(-0.48, -0.115, 0.394), Vector4(-78.4, 0.4, 29.5, 0), Vector3(5.2, -10.6, 14.6)]],
	[0.0, [Vector3(-0.466, -0.39, 0.349), Vector4(-70.3, -20.6, 40.8, 0), Vector3(5.8, 11.8, 19)]],
	[0.17, [Vector3(-0.395, -0.414, 0.276), Vector4(-43.2, -16.9, 72.3, 0), Vector3(13, 25, 17.4)]],
	[0.32, [Vector3(-0.388, -0.447, 0.232), Vector4(-38.2, -19.1, 68.2, 0), Vector3(14.7, 23.7, 15.6)]],
	[0.64, [Vector3(-0.49, -0.308, 0.278), Vector4(-60.9, 25, 43.9, 0), Vector3(5.2, 1, 6.5)]],
	[1.0, WIDE_GUARD],
]
const WIDE_RETURN_CUT := [
	[-1.0, WIDE_GUARD],
	[-0.62, [Vector3(-0.425, -0.255, 0.264), Vector4(-57.6, 32.9, 58.5, 0), Vector3(4.3, 12.7, 12)]],
	[-0.33, [Vector3(-0.394, -0.412, 0.212), Vector4(-41.3, -13.9, 78.2, 0), Vector3(11.1, 27.2, 17.4)]],
	[0.0, [Vector3(-0.434, -0.406, 0.313), Vector4(-52.7, -17.7, 67.3, 0), Vector3(6.7, 10.6, 16.1)]],
	[0.18, [Vector3(-0.544, -0.222, 0.289), Vector4(-72.7, 3.3, 51.6, 0), Vector3(5.8, -16.9, 14.1)]],
	[0.32, [Vector3(-0.579, -0.006, 0.162), Vector4(-91.2, 37.2, 62.3, 0), Vector3(2.1, -30.1, 11.5)]],
	[0.65, [Vector3(-0.467, -0.095, 0.218), Vector4(-69.2, 64.2, 55.6, 0), Vector3(2.2, -19, 7)]],
	[1.0, WIDE_GUARD],
]
const WIDE_POINT := [
	[-1.0, WIDE_GUARD],
	[-0.41, [Vector3(-0.423, -0.161, 0.16), Vector4(-53.6, 30.7, 62.2, 0), Vector3(0.5, -22.9, 9.2)]],
	[-0.18, [Vector3(-0.445, -0.303, 0.23), Vector4(-57.5, -0.8, 56.8, 0), Vector3(3.9, -11.1, 15.5)]],
	[0.0, [Vector3(-0.478, -0.391, 0.392), Vector4(-72, -22.5, 39.8, 0), Vector3(10.9, 20.4, 21.3)]],
	[0.12, [Vector3(-0.478, -0.37, 0.367), Vector4(-78.6, -15.9, 35.9, 0), Vector3(12.2, 21.6, 19.3)]],
	[0.5, [Vector3(-0.41, -0.199, 0.245), Vector4(-63.4, 23.9, 41.1, 0), Vector3(10.2, -8.3, 10.6)]],
	[1.0, WIDE_GUARD],
]
const WIDE_HIGH := [Vector3(-0.015, -0.05, 0.346), Vector4(-51.9, 40.7, 43.9, 105.8), Vector3(0.4, -14.1, 3.5)]
const WIDE_HEAVY := [
	[-1.0, WIDE_HIGH],
	[-0.67, [Vector3(-0.071, 0.061, 0.353), Vector4(-66.2, 46.6, 49.4, 100.5), Vector3(-0.6, -20.2, 5)]],
	[-0.36, [Vector3(-0.175, 0.176, 0.311), Vector4(-103.1, 50.5, 41.4, 93.6), Vector3(-4.9, -28.9, 6.4)]],
	[-0.19, [Vector3(-0.19, -0.029, 0.354), Vector4(-78.1, 17.6, 31.9, 119.2), Vector3(4, -24.4, 10)]],
	[0.0, [Vector3(-0.212, -0.208, 0.324), Vector4(-73.9, -18.9, 3.8, 134.2), Vector3(11.8, -21.2, 19.4)]],
	[0.18, [Vector3(-0.17, -0.097, 0.315), Vector4(-74.3, 5, 26.3, 126.4), Vector3(12.5, -7.8, 16.1)]],
	[0.32, [Vector3(-0.135, -0.069, 0.337), Vector4(-65.9, 11.6, 35.8, 122.5), Vector3(12.5, -0.4, 15.4)]],
	[0.66, [Vector3(-0.11, -0.081, 0.346), Vector4(-66.8, 15.9, 40.6, 121.7), Vector3(5, -12.5, 9.6)]],
	[1.0, WIDE_HIGH],
]
const WIDE_COUCHED := [Vector3(0.086, -0.085, 0.414), Vector4(-77.5, 36.2, 43.2, 83.2), Vector3(3.1, -13.6, 5.8)]
const WIDE_SPEAR := [
	[-1.0, WIDE_COUCHED],
	[-0.49, [Vector3(0.004, -0.087, 0.384), Vector4(-92.7, 18.5, 37.4, 64.1), Vector3(2.8, -24.7, 12.8)]],
	[-0.26, [Vector3(-0.077, -0.089, 0.42), Vector4(-90.6, -10.1, 25.6, 57), Vector3(6.2, -17.1, 16.3)]],
	[0.0, [Vector3(-0.223, -0.246, 0.376), Vector4(-89.3, -35.2, 8.6, 67.5), Vector3(14.6, 2.8, 21.7)]],
	[0.12, [Vector3(-0.191, -0.204, 0.372), Vector4(-90, -30.1, 16.5, 62), Vector3(14.5, 6.8, 19.6)]],
	[0.47, [Vector3(0.002, -0.096, 0.386), Vector4(-90.5, 10.4, 43.3, 59.2), Vector3(10.1, -10.5, 16.3)]],
	[1.0, WIDE_COUCHED],
]
const WIDE_CENTRED := [Vector3(0.084, -0.072, 0.446), Vector4(-75.3, 22.8, 42.5, 107.3), Vector3(3.8, -14.2, 4.9)]
const WIDE_STAFF := [
	[-1.0, WIDE_CENTRED],
	[-0.49, [Vector3(0.018, -0.083, 0.38), Vector4(-91.3, 21.7, 37.7, 73.3), Vector3(1.7, -25, 12.8)]],
	[-0.26, [Vector3(-0.079, -0.088, 0.425), Vector4(-94.1, -7.8, 27.3, 60.9), Vector3(5.4, -17.3, 17)]],
	[0.0, [Vector3(-0.216, -0.245, 0.407), Vector4(-84.7, -35.7, 8.7, 63.9), Vector3(17.3, 2.6, 21.6)]],
	[0.12, [Vector3(-0.183, -0.189, 0.407), Vector4(-81.6, -30.3, 16.4, 53.6), Vector3(15.1, 7.6, 19.8)]],
	[0.47, [Vector3(0.015, -0.081, 0.397), Vector4(-93.5, 9.7, 42.9, 71.6), Vector3(9.4, -10.5, 15.4)]],
	[1.0, WIDE_CENTRED],
]
const WIDE_FIST := [Vector3(-0.19, -0.061, 0.356), Vector4(-15.4, 77.7, 34.3, 0), Vector3(7.7, -6.6, 1.5)]
const WIDE_JAB := [
	[-1.0, WIDE_FIST],
	[-0.4, [Vector3(-0.277, -0.007, 0.263), Vector4(-40.5, 76.6, 49.4, 0), Vector3(3.7, -17.1, 9.6)]],
	[0.0, [Vector3(-0.308, -0.293, 0.47), Vector4(23.5, 63.7, 51.3, 0), Vector3(20.5, 19.6, 21.1)]],
	[0.16, [Vector3(-0.254, -0.301, 0.468), Vector4(21.2, 62.1, 43.4, 0), Vector3(20.6, 22.8, 19.9)]],
	[0.53, [Vector3(-0.289, -0.124, 0.372), Vector4(-14.4, 76.5, 34.1, 0), Vector3(15.5, 2.7, 11.6)]],
	[1.0, WIDE_FIST],
]

# For the left-hand cut turn the point up and over the neck. The last two
# vectors move the opposite hand back to clear the passing blade. Both
# tracks are sampled together before mirroring onto the rider's left side.
const CROSS_READY := [Vector3(-0.334, -0.197, 0.355), Vector4(-21.4, 60.9, 38.3, 0), Vector3(4.1, 0, 0),
		Vector3(0.334, -0.197, 0.355), Vector3(21.4, 60.9, 38.3)]
const CROSS := [
	[-1.0, CROSS_READY],
	[-0.72, [Vector3(-0.342, 0.046, 0.378), Vector4(-41.4, 101.2, 38, 0), Vector3(1.6, 3.6, -1.6),
		Vector3(0.482, -0.181, 0.269), Vector3(48, 61.9, 43.9)]],
	[-0.43, [Vector3(-0.205, 0.18, 0.481), Vector4(-70, 153.1, 35.9, 0), Vector3(6.7, 20, -8.4),
		Vector3(0.556, -0.206, 0.094), Vector3(80, 55.4, 47.7)]],
	[-0.21, [Vector3(-0.031, 0.036, 0.549), Vector4(-98.4, 198, 42.9, 0), Vector3(18.2, 32.7, -15.9),
		Vector3(0.536, -0.254, -0.045), Vector3(97.9, 48.9, 46.5)]],
	[0.0, [Vector3(0.142, -0.089, 0.566), Vector4(-116, 213.1, 45.9, 0), Vector3(25.4, 42.2, -21.5),
		Vector3(0.496, -0.278, -0.106), Vector3(108.9, 46.2, 43.2)]],
	[0.22, [Vector3(0.104, -0.079, 0.531), Vector4(-95.2, 202.5, 48.8, 0), Vector3(19.7, 40.1, -19.9),
		Vector3(0.497, -0.268, -0.089), Vector3(110.4, 46.8, 43.1)]],
	[0.52, [Vector3(-0.12, 0.074, 0.466), Vector4(-64.5, 148.8, 38.4, 0), Vector3(7.8, 21.3, -11.9),
		Vector3(0.534, -0.227, 0.067), Vector3(83.5, 55.5, 44.2)]],
	[0.74, [Vector3(-0.287, 0.025, 0.393), Vector4(-48.9, 104.5, 35.3, 0), Vector3(4.8, 5, -4.8),
		Vector3(0.485, -0.195, 0.232), Vector3(50.4, 61.2, 43)]],
	[1.0, CROSS_READY],
]
const WIDE_CROSS_READY := [Vector3(-0.347, -0.186, 0.295), Vector4(-27.4, 69.3, 31.9, 0), Vector3(1.4, 0, 0),
		Vector3(0.347, -0.186, 0.295), Vector3(27.4, 69.3, 31.9)]
const WIDE_CROSS := [
	[-1.0, WIDE_CROSS_READY],
	[-0.72, [Vector3(-0.346, 0.042, 0.368), Vector4(-42.7, 103.3, 35.1, 0), Vector3(1, 3.5, -1.9),
		Vector3(0.485, -0.182, 0.245), Vector3(49.9, 64.5, 41.4)]],
	[-0.43, [Vector3(-0.196, 0.176, 0.481), Vector4(-67.7, 151.5, 35.5, 0), Vector3(2.4, 18.5, -10),
		Vector3(0.556, -0.207, 0.092), Vector3(80.8, 56.3, 46.9)]],
	[-0.21, [Vector3(0.025, 0.024, 0.53), Vector4(-87.5, 196.9, 43, 0), Vector3(7, 29.3, -19.5),
		Vector3(0.536, -0.257, -0.043), Vector3(98.6, 49.2, 46.8)]],
	[0.0, [Vector3(0.246, -0.11, 0.501), Vector4(-97.6, 212.9, 46.5, 0), Vector3(13.1, 38.6, -23.5),
		Vector3(0.498, -0.279, -0.102), Vector3(109.6, 46.2, 43)]],
	[0.22, [Vector3(0.158, -0.095, 0.492), Vector4(-84.8, 200.6, 50, 0), Vector3(8.6, 36.2, -21.4),
		Vector3(0.499, -0.269, -0.086), Vector3(111.5, 46.4, 42.7)]],
	[0.52, [Vector3(-0.117, 0.067, 0.464), Vector4(-64.8, 147.5, 37.9, 0), Vector3(5, 20, -12.5),
		Vector3(0.535, -0.228, 0.06), Vector3(86.2, 55.5, 42.7)]],
	[0.74, [Vector3(-0.293, 0.021, 0.381), Vector4(-50.9, 107, 32.5, 0), Vector3(4.2, 4.9, -5),
		Vector3(0.486, -0.196, 0.205), Vector3(54, 63.7, 40.2)]],
	[1.0, WIDE_CROSS_READY],
]

var cover := Vector3.ZERO
var cover_angles := Vector3.ZERO
var palm := Vector3.ZERO
var angles := Vector4.ZERO
var torso := Vector3.ZERO

func sample(keys: Array, phase: float) -> void:
	var i := 0
	while i < keys.size() - 2 and phase > keys[i + 1][0]:
		i += 1
	var a: Array = keys[i]
	var b: Array = keys[i + 1]
	var span: float = b[0] - a[0]
	var t := clampf((phase - a[0]) / span, 0.0, 1.0)
	var h := t * t * (3.0 - 2.0 * t)
	palm = (a[1][0] as Vector3).lerp(b[1][0], h)
	angles = (a[1][1] as Vector4).lerp(b[1][1], h)
	torso = (a[1][2] as Vector3).lerp(b[1][2], h)
	var paired: bool = a[1].size() > 3
	if paired:
		cover = (a[1][3] as Vector3).lerp(b[1][3], h)
		cover_angles = (a[1][4] as Vector3).lerp(b[1][4], h)
	# Cubic Hermite tangents keep velocity through impact and come to rest
	# at the ends, so a repeated strike can start on either side.
	for k: int in range(i, i + 2):
		if k == 0 or k + 1 == keys.size():
			continue
		var before: Array = keys[k - 1]
		var after: Array = keys[k + 1]
		var scale: float = span * t * (1.0 - t) * ((1.0 - t) if k == i else -t) / (after[0] - before[0])
		palm += (after[1][0] - before[1][0]) * scale
		angles += (after[1][1] - before[1][1]) * scale
		torso += (after[1][2] - before[1][2]) * scale
		if paired:
			cover += (after[1][3] - before[1][3]) * scale
			cover_angles += (after[1][4] - before[1][4]) * scale
