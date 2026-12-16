extends RefCounted
## Finish the existing two-sided harbour cloth and the glass panes in each
## lantern atlas. Both the local coordinates and the texture must agree.
## Colours belong to the island, even in a neighbouring stream preview.

const MIRROR_BASIN := preload("res://src/world/look/mirror_basin.gdshader")
const BANNER := preload("res://src/world/look/harbour_banner.gdshader")
const LANTERN := preload("res://src/world/look/lantern_panes.gdshader")
const CLOTH := {
	"landfall": "2454ad", "brambleshaw": "973857", "boarsend": "ab4930",
	"greenlight": "14725a", "ravenhead": "a52f42", "reedfall": "0a757b",
	"stagheath": "9c4b26", "saltsound": "733993", "coilmere": "196454",
	"suncoil": "087669", "hornmere": "3749a1", "ringholm": "973c39",
	"whitepeak": "216390",
}
# Centre and half-extents in mesh space, pane colour and the channel
# that separates the glass from its metalwork. The staves stay solid.
const GLASS := {
	"kit-lantern-post-1": [Vector3(-.55, 1.4, 0.), Vector3(.34, .48, .33), "cf73ff", 0],
	"kit-amber-lantern-post-1": [Vector3(-.56, 1.65, 0.), Vector3(.33, .36, .33), "ffae4d", 1],
	"kit-trail-lantern-post-1": [Vector3(.34, 1.54, 0.), Vector3(.19, .26, .19), "ffbe62", 1],
	"kit-mirrorhold-plaza-lamp-1": [Vector3(0., 2.99, 0.), Vector3(.49, .46, .32), "6defff", 2],
	"kit-jade-lantern-pole-1": [Vector3(-.52, 1.78, 0.), Vector3(.37, .46, .38), "62f5b5", 3],
}


static func style(label: String, region: String) -> String:
	# The glTF importer appends numbers to repeated node names, including
	# to the kit's own variant number. Match the complete authored stem.
	if label.begins_with("Prop_Banner_Harbour_") and label.rstrip("0123456789").ends_with("__canvas_awning"):
		return "harbour"
	if not label.begins_with("kit-"):
		return ""
	var stem := label.rstrip("0123456789") + "1"
	if not label.begins_with(stem):
		return ""
	if region == "hornmere" and stem == "kit-mirror-basin-1":
		return stem
	return stem if GLASS.has(stem) else ""


static func finish(label: String, region: String, source: BaseMaterial3D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	if label.begins_with("kit-mirror-basin-1"):
		material.shader = MIRROR_BASIN
	elif label == "harbour":
		material.shader = BANNER
		material.set_shader_parameter(&"dye_colour", Color(CLOTH.get(region, "265997")))
	else:
		var spec: Array = GLASS[label]
		material.shader = LANTERN
		material.set_shader_parameter(&"pane_centre", spec[0])
		material.set_shader_parameter(&"pane_radius", spec[1])
		material.set_shader_parameter(&"flame", Color(spec[2]))
		material.set_shader_parameter(&"pane", spec[3])
	LookFade.copy_standard_surface(source, material)
	material.set_meta(LookProfile.SOURCE_META, source)
	material.set_meta(LookFade.FADED_SHADER_META, material.shader)
	return material
