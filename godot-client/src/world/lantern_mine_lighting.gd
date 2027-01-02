extends RefCounted
## Lantern Mine and the Old Warren, independent of campaign progress.
## Landfall Underground contains many disjoint interiors; only these named
## levels receive the lantern-lit environment. Published map lights are reused.
const RendererFamily := preload("res://src/runtime/renderer_family.gd")
const SECTION := "lantern_mine"
const WARREN := "old_warren"
const SECTIONS := ["lantern_upper_galleries", SECTION, "old_seam", WARREN]
const MAP := "landfall_insides"
# Keep unlit actors and connecting paths readable between the warm lantern
# pools. This cool fill also reaches surfaces facing away from a lamp.
const AMBIENT_ENERGY := 0.30
# Thirteen of the Warren's 29 chamber centres are beyond every light's
# reach. Lift the cool fill there without widening the warm pools.
const WARREN_AMBIENT_ENERGY := 1.10
const LANTERN_ENERGY := 2.4
const LANTERN_RANGE := 16.0
# The Warren's openings are nine metres overhead. A shorter reach than
# the default cave fill makes a pool of daylight under each opening.
const WARREN_DAYLIGHT_ENERGY := 10.0
const WARREN_DAYLIGHT_RANGE := 10.8
# The renderers that light a mesh with at most this many omni lights (Mobile
# and Compatibility; RendererFamily.per_mesh_light_limit) keep this many lamps
# lit when no LightMarkerBudget manages the markers (limit_lamps).
const COMPATIBILITY_LIGHT_LIMIT := RendererFamily.PER_MESH_LIGHT_LIMIT
# Marks the lamps and daylight whose energy this sets (LightMarkerBinder).
const LEASE := "lantern_mine"
# Lighting is re-asserted every frame, so lamps are chosen again only once the
# focus has moved this far (metres) from where they were last chosen.
const LIMIT_STEP := 1.0
var lamps: Array[OmniLight3D] = []
var _limited_focus := Vector3.INF
var _owner: WeakRef
var _original: Environment
var _dark: Environment
var _directionals: Dictionary = {}
var _markers: Dictionary = {}
var _marker_root: WeakRef
var _marker_section := ""
var _cinematic_manifest: WorldManifest
var _cinematic_focus := Vector3.ZERO
var _cinematic_markers: WeakRef

func set_cinematic_region(manifest: WorldManifest, focus: Vector3, markers: Node3D = null) -> bool:
	# A remote cutaway may stand in the published mine while the real player
	# remains outdoors. Its actual stage focus, not the player, selects lighting.
	if manifest == null or not _supported(manifest, section_at(manifest, focus)):
		clear_cinematic_region()
		return false
	_cinematic_manifest = manifest
	_cinematic_focus = focus
	_cinematic_markers = weakref(markers) if is_instance_valid(markers) else null
	return true

func clear_cinematic_region() -> void:
	_cinematic_manifest = null
	_cinematic_markers = null

func has_cinematic_region() -> bool:
	return _cinematic_manifest != null

static func section_at(manifest: WorldManifest, point: Vector3) -> String:
	if manifest == null or not point.is_finite(): return ""
	for entry: Dictionary in manifest.data.get("sections", []):
		var bounds: Dictionary = entry.get("bounds", {})
		var lo: Array = bounds.get("min", [])
		var hi: Array = bounds.get("max", [])
		if lo.size() < 2 or hi.size() < 2: continue
		if point.x >= float(lo[0]) and point.x <= float(hi[0]) and point.z >= float(lo[1]) and point.z <= float(hi[1]):
			return str(entry.get("id", ""))
	return ""

func wants_mine(manifest: WorldManifest, section: String) -> bool:
	if _cinematic_manifest != null:
		manifest = _cinematic_manifest
		section = section_at(manifest, _cinematic_focus)
	return _supported(manifest, section)

static func _supported(manifest: WorldManifest, section: String) -> bool:
	return manifest != null and ((manifest.asset_id() == MAP and section in SECTIONS and section != WARREN)
		or (manifest.asset_id() == "warrenmead_insides" and section == WARREN))

func before_regrade(manifest: WorldManifest, section: String) -> void:
	# Restore the ordinary resource before its normal clock/grade is evaluated.
	if not wants_mine(manifest, section): _restore()

func apply(manifest: WorldManifest, section: String, owner: WorldEnvironment,
		sun: DirectionalLight3D = null, moon: DirectionalLight3D = null,
		markers: Node3D = null, focus := Vector3.INF) -> void:
	if not wants_mine(manifest, section) or not is_instance_valid(owner):
		_restore()
		return
	if _cinematic_manifest != null:
		focus = _cinematic_focus
		section = section_at(_cinematic_manifest, focus)
		markers = _cinematic_markers.get_ref() as Node3D if _cinematic_markers != null else null
	var previous := _owner.get_ref() as WorldEnvironment if _owner != null else null
	if previous != owner: _restore()
	_owner = weakref(owner)
	if owner.environment != _dark or _dark == null:
		_original = owner.environment
		_dark = _original.duplicate(true) if _original != null else Environment.new()
	if owner.environment != _dark: owner.environment = _dark
	# Runs every frame in the mine, and the clock's regrading may have written
	# any of these since: setters notify the renderer even when unchanged.
	_write(_dark, &"background_mode", Environment.BG_COLOR)
	_write(_dark, &"background_color", Color("080a13"))
	_write(_dark, &"ambient_light_source", Environment.AMBIENT_SOURCE_COLOR)
	_write(_dark, &"ambient_light_color", Color("59616f"))
	_write(_dark, &"ambient_light_energy", WARREN_AMBIENT_ENERGY if section == WARREN else AMBIENT_ENERGY)
	_write(_dark, &"ambient_light_sky_contribution", 0.0)
	_write(_dark, &"reflected_light_source", Environment.REFLECTION_SOURCE_DISABLED)
	_write(_dark, &"sdfgi_enabled", false)
	_write(_dark, &"ssil_enabled", false)
	_write(_dark, &"fog_enabled", false)
	for light: DirectionalLight3D in [sun, moon]:
		if not is_instance_valid(light): continue
		var key := light.get_instance_id()
		if not _directionals.has(key) or not is_zero_approx(light.light_energy):
			_directionals[key] = {"node":weakref(light), "energy":light.light_energy}
		if light.light_energy != 0.0: light.light_energy = 0.0
	_apply_markers(markers, section)
	if RendererFamily.per_mesh_light_limit() > 0 and focus.is_finite() \
			and _limited_focus.distance_squared_to(focus) >= LIMIT_STEP * LIMIT_STEP:
		limit_lamps(focus)

static func _write(target: Object, property: StringName, value: Variant) -> void:
	var current: Variant = target.get(property)
	if typeof(value) == TYPE_FLOAT:
		if is_equal_approx(float(current), float(value)): return
	elif current == value:
		return
	target.set(property, value)

func _apply_markers(root: Node3D, section: String) -> void:
	var previous := _marker_root.get_ref() as Node3D if _marker_root != null else null
	if previous != root or _marker_section != section: _restore_markers()
	if not is_instance_valid(root): return
	# The section's lamps were found and lit when it was entered. Nothing else
	# writes their energy, range, colour or mask, so the next frame keeps them.
	if previous == root and _marker_section == section: return
	_marker_root = weakref(root)
	_limited_focus = Vector3.INF
	_marker_section = section
	lamps.clear()
	for node: Node in root.find_children("*", "OmniLight3D", true, false):
		if not node is OmniLight3D: continue
		var light := node as OmniLight3D
		var lamp := str(light.name).begins_with(section + "-lamp-")
		var daylight := str(light.name) == section + "-daylight" \
			or (section == WARREN and str(light.name).begins_with(WARREN + "-daylight-"))
		if not lamp and not daylight: continue
		var key := light.get_instance_id()
		if not _markers.has(key):
			# A LightMarkerBudget may be fading it: keep its own energy, not
			# the fade's.
			_markers[key] = {"node":weakref(light), "energy":LightMarkerBinder.resting_energy(light),
				"range":light.omni_range, "color":light.light_color, "mask":light.light_cull_mask}
		# Do not write visibility: SecretSections owns whether a room is shown.
		# The lease keeps a LightMarkerBudget from fading the energy set here.
		light.set_meta(LightMarkerBinder.LEASE_META, LEASE)
		if daylight and section != WARREN:
			# Lantern Mine's entry stays dark.
			light.light_energy = 0.0
			light.light_cull_mask = 0
			continue
		if lamp:
			light.light_energy = LANTERN_ENERGY
			light.omni_range = LANTERN_RANGE
			light.light_color = Color(1.0, 0.7, 0.4)
		else:
			light.light_energy = WARREN_DAYLIGHT_ENERGY
			light.omni_range = WARREN_DAYLIGHT_RANGE
			light.light_color = Color(0.83, 0.92, 1.0)
		lamps.append(light)

func limit_lamps(focus: Vector3) -> void:
	# Mobile and Compatibility allow eight lights per mesh. A level's floor is
	# one mesh, so distant lamps otherwise consume its entire budget and black
	# out the room being played. A separate parent gate preserves
	# SecretSections' own light visibility; mask=0 alone still consumes a
	# per-mesh light slot. A LightMarkerBudget on the markers already keeps
	# the nearest lamps lit, through the same gates, so it is left to it.
	_limited_focus = focus
	var root := _marker_root.get_ref() as Node3D if _marker_root != null else null
	if LightMarkerBinder.budgeted(root):
		return
	var nearest := lamps.filter(func(light: Variant) -> bool: return is_instance_valid(light))
	nearest.sort_custom(func(a: OmniLight3D, b: OmniLight3D) -> bool:
		return a.global_position.distance_squared_to(focus) < b.global_position.distance_squared_to(focus))
	for index in nearest.size():
		var light: OmniLight3D = nearest[index]
		var row: Dictionary = _markers[light.get_instance_id()]
		if not row.has("gate"):
			# Only a gate made here is taken out again on leaving.
			var made := LightMarkerBinder.gate_of(light) == null
			if LightMarkerBinder.gate_for(light) == null: continue
			row["gate"] = made
		var gate := LightMarkerBinder.gate_of(light)
		if gate != null: gate.visible = index < COMPATIBILITY_LIGHT_LIMIT

func is_active() -> bool:
	var owner := _owner.get_ref() as WorldEnvironment if _owner != null else null
	return is_instance_valid(owner) and _dark != null and owner.environment == _dark

func _restore_markers() -> void:
	for row: Dictionary in _markers.values():
		var light := (row.node as WeakRef).get_ref() as OmniLight3D
		if is_instance_valid(light):
			if row.has("gate"):
				var gate := LightMarkerBinder.gate_of(light)
				if bool(row.gate): LightMarkerBinder.ungate(light)
				elif gate != null: gate.visible = true
			light.remove_meta(LightMarkerBinder.LEASE_META)
			light.light_energy = float(row.energy)
			light.omni_range = float(row.range)
			light.light_color = row.color
			light.light_cull_mask = int(row.mask)
	_markers.clear(); lamps.clear(); _marker_root = null; _marker_section = ""; _limited_focus = Vector3.INF

func _restore() -> void:
	var owner := _owner.get_ref() as WorldEnvironment if _owner != null else null
	if is_instance_valid(owner) and owner.environment == _dark: owner.environment = _original
	for row: Dictionary in _directionals.values():
		var light := (row.node as WeakRef).get_ref() as DirectionalLight3D
		if is_instance_valid(light): light.light_energy = float(row.energy)
	_directionals.clear(); _owner = null; _original = null; _dark = null
	_restore_markers()

func clear() -> void:
	_restore()
	clear_cinematic_region()
