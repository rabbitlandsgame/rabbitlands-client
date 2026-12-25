extends RefCounted
## Extra room a seated rider needs to bring the weapon to the near edge of
## an occupied tile. Distances are in visual metres, independent of server
## range. The same fit applies to guard, both swings and their recovery.
const RIMS := [141, 180, 191]
const FANS := [140, 176, 184]
const SHORT_EDGES := RIMS + FANS
const CLOSE_WEAPONS := SHORT_EDGES + [119, 120, 131, 142]
const FRONT_STEP := .58
const SET_BACK := ["moor_pony", "jadefeather_raptor", "crystalback_tortoise"]

# Clearance past the near edge of a wide target. The second column is
# for a shield. Negative steps make room for the animal's head or claws.
const EDGE := {
	"moor_pony": Vector2(.025, .25),
	"crystalback_tortoise": Vector2(.023, .20),
	"jadefeather_raptor": Vector2(.112, -.31),
	"lantern_stag": Vector2(-.089, .084),
	"giant_rat": Vector2(-.302, -.162),
	"golden_plains_horse": Vector2(-.066, .076),
	"rabbit": Vector2(-.231, -.12),
	"cheetah": Vector2(-.164, -.056)
}

var right := false
var left := false
var shortfall := .0
var set_back := false
var _mount := ""
var _main := 0
var _shield := false
var _paired := false
var _rim := false
var _fan := false
var _edge := false

func configure(mount: String, main: int, off: int, shield: bool, paired: bool, depth_scale: float) -> void:
	_mount = mount
	_main = main
	_shield = shield
	_paired = paired
	_rim = main in RIMS or off in RIMS
	_fan = main in FANS or off in FANS
	_edge = _rim or _fan
	right = main in CLOSE_WEAPONS
	left = off in CLOSE_WEAPONS
	set_back = mount in SET_BACK
	# Use the rider's actual arm scale, stable across gait samples.
	shortfall = snappedf(clampf(1.05 - depth_scale, .0, .11), .01)

func flank_adjustment(yaw: float) -> float:
	# A short rider cutting on the far side of a deep seat can reach
	# further by presenting more flank before lifting the blade.
	if yaw > .05 and _main in SHORT_EDGES and not _shield and set_back:
		return deg_to_rad(99.0 * shortfall)
	return .0

func close_guard(step: float, height: float, offset: Vector2, diagonal: bool) -> float:
	step = _short_step(step, height, offset.x)
	var limit := .67
	var reserve := .0
	if offset.y > .55 and is_zero_approx(offset.x):
		# A broad opponent across a corner has already been accounted
		# for in the aim. Only add the space inside a tucked guard.
		limit = _corner_limit(height)
		reserve = _inside_guard(offset.y)
		if _mount == "giant_rat" and _shield and _edge:
			step += .079
	elif absf(offset.x) > .05:
		step = _edge_step(step, height, offset.x)
		if set_back and not _shield:
			limit = .748
	return minf(limit, step + minf(FRONT_STEP, offset.y) + (.36 if diagonal else .0)) + reserve

func _inside_guard(distance: float) -> float:
	if _mount == "jadefeather_raptor" and (_shield or _main == 0):
		return .0
	var extra := maxf(.0, distance - FRONT_STEP) * (.50 + 4.5 * shortfall)
	if _mount in ["moor_pony", "jadefeather_raptor"]:
		extra *= 1.60
	if _mount == "jadefeather_raptor" and _main in SHORT_EDGES:
		extra *= 1.40
	return extra

func _short_step(step: float, height: float, yaw: float) -> float:
	var broad := smoothstep(.0, .32, absf(yaw))
	if _mount == "crystalback_tortoise" and height < 1.34:
		step += .413
	elif _mount == "jadefeather_raptor":
		if not _shield:
			step += (.147 if _paired else .0) * smoothstep(1.34, 1.78, height) + .137 * broad
	elif _mount != "rabbit":
		step += .165 if _paired else (.183 if _shield else .084)
		if _mount == "moor_pony":
			step += .063 * broad
		if _mount in ["moor_pony", "crystalback_tortoise", "golden_plains_horse", "giant_rat"]:
			step += .066 * broad
	if _mount not in ["rabbit", "lantern_stag", "cave_salamander"]:
		step += .70 * shortfall
	if _rim:
		if _mount != "lantern_stag":
			step += .194
	elif _fan:
		step += .089
	if _mount == "giant_rat":
		step = minf(step, -.036 if _shield else -.038 + .16 * smoothstep(1.25, 1.7, height))
	elif _mount == "crystalback_tortoise":
		step = minf(step, .305 + .2 * smoothstep(1.26, 1.58, height))
	step += .143 * smoothstep(2.04, 2.46, height)
	return step

func _edge_step(step: float, height: float, yaw: float) -> float:
	var across := _shield or _main == 0
	var high := smoothstep(2.14, 2.46, height)
	var clearance: Vector2 = EDGE.get(_mount, Vector2.ZERO)
	var room := clearance.y if _shield else clearance.x
	if _mount == "cave_salamander":
		room = (-.172 if yaw < .0 else -.037) + .149 * high
	elif _mount == "jadefeather_raptor" and _main == 0 and not _shield:
		room = -.456
	if yaw > .0 and not across:
		room += .10
	if _edge and not (_mount == "jadefeather_raptor" and across):
		if _mount == "giant_rat":
			room += .09 if _shield else .04
		elif _mount != "cheetah":
			room += .058 + .091 * high
	var reach := minf(step, room)
	if _mount == "golden_plains_horse" and _main == 131:
		reach -= .041 * high
	if yaw > .0:
		if _shield and not set_back:
			reach += shortfall * .85 * high
			if _edge and (_mount != "golden_plains_horse" or high > .0):
				reach += shortfall * .63
		elif not across and set_back:
			reach += shortfall * 1.17
			if _edge:
				reach += .104
	return reach

func _corner_limit(height: float) -> float:
	match _mount:
		"jadefeather_raptor":
			if _shield:
				return lerpf(.534, .465, smoothstep(2.14, 2.46, height))
			if _main == 0:
				return lerpf(.36, .30, smoothstep(2.14, 2.46, height))
			return .945
		"moor_pony", "crystalback_tortoise":
			if not _edge:
				return .834
			return .929 if _shield else .961
		"cheetah":
			return .581 if _shield else .67
		"cave_salamander":
			if not _edge:
				return .60
			return .746 if _shield else .67
		"rabbit":
			if not _shield:
				return .494
		"giant_rat":
			if not _shield:
				return .601
	return .835 if _shield and _edge else .67

func saddle_setback() -> float:
	if _paired or _shield:
		match _mount:
			"jadefeather_raptor": return .16
			"moor_pony", "crystalback_tortoise": return .065
		return 0.0
	if _main in [119, 120]:
		match _mount:
			"jadefeather_raptor": return .34
			"moor_pony": return .26
			"crystalback_tortoise": return .21
	if _mount == "jadefeather_raptor" and _main in [132, 159, 161, 179, 181, 192]:
		return .27
	return 0.0
