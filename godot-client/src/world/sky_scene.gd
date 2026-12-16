extends Node3D
## The observatory's geometry and lamps mirror the server's private state.
const Practice := preload("res://src/world/look/look_practice.gd")
const ROOT := "res://../eloria-assets/maps/stillglass/"
var layout: Dictionary = {}
var gates: Dictionary = {}
var lights: Array[OmniLight3D] = []
var arcs: Array[MeshInstance3D] = []

func configure(imported: Node3D, manifest: WorldManifest) -> void:
	layout = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "layout.json"))
	Practice.prepare_shell(imported)
	for gate: Dictionary in layout.gates:
		var leaf := Practice.gate_leaf(gate, manifest)
		add_child(leaf)
		gates[str(gate.id)] = leaf
	for i in range(3):
		var arc := MeshInstance3D.new()
		var ring := TorusMesh.new()
		ring.inner_radius = 2.5 + i * .4
		ring.outer_radius = 2.56 + i * .4
		arc.mesh = ring
		arc.position = Vector3(60, 4.3 + i * .4, -73)
		arc.rotation = Vector3(.25 * i, 0, .35 * i)
		var glow := StandardMaterial3D.new()
		glow.albedo_color = Color("d4c599")
		glow.emission_enabled = true
		glow.emission = Color("94bcd5")
		glow.emission_energy_multiplier = 1.4
		arc.material_override = glow
		add_child(arc)
		arcs.append(arc)
	for point: Vector3 in [Vector3(60, 4, -73), Vector3(60, 3, -100), Vector3(106, 3, -60), Vector3(60, 3, -21)]:
		var light := OmniLight3D.new()
		light.position = point
		light.light_color = Color("c8d3f2")
		light.light_energy = 1.8
		light.omni_range = 16
		add_child(light)
		lights.append(light)

func apply_state(state: Dictionary) -> void:
	var flags: Dictionary = state.get("flags", {})
	for key: String in gates:
		gates[key].visible = not bool(flags.get(key, false))
	for i in range(arcs.size()):
		arcs[i].visible = int(state.get("count", 0)) > i or bool(flags.get("rung", false))
