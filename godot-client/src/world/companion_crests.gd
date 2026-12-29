extends RefCounted
## Mesh instances own their overlay. Never edit the shared GLB material.
const ENAMEL := preload("res://src/world/companion_crest.gdshader")
const TONES := {"iron":Color("c2d5e7"), "storm":Color("5baaff"), "spectral":Color("4af6ed"),
	"solar":Color("ffb82d"), "geode":Color("b67aff"), "barrow":Color("b2ed72")}
const MOTIFS := ["iron", "storm", "spectral", "solar", "geode", "barrow"]

static func wear(actor: ReplicatedActor3D, style: String) -> void:
	var body := actor.get_node_or_null("NativeModel")
	if not is_instance_valid(body) or body.get_meta("pact_crest", "") == style: return
	var enamel: ShaderMaterial
	if TONES.has(style):
		enamel = ShaderMaterial.new()
		enamel.shader = ENAMEL
		enamel.set_shader_parameter("motif", MOTIFS.find(style))
		enamel.set_shader_parameter("tint", TONES[style])
	var worn := false
	for piece: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if piece.material_overlay and (not piece.material_overlay is ShaderMaterial or piece.material_overlay.shader != ENAMEL):
			continue
		if not piece.mesh: continue
		piece.material_overlay = enamel
		worn = true
	if worn: body.set_meta("pact_crest", style)
