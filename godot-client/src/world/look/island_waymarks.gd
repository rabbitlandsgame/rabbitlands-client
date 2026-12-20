extends RefCounted
## Finish the existing two-sided harbour cloth and the glass panes in each
## lantern atlas. Both the local coordinates and the texture must agree.
## Colours belong to the island, even in a neighbouring stream preview.

const MIRROR_BASIN := preload("res://src/world/look/mirror_basin.gdshader")
const BANNER := preload("res://src/world/look/harbour_banner.gdshader")
const LANTERN := preload("res://src/world/look/lantern_panes.gdshader")
const EMBLEMS := preload("res://assets/world/heraldry/emblems.svg")
# Device in the embroidery atlas, ground and border. The inland marks on
# the pennants match those on the standards at the far end of the trip.
const CLOTH := {
	"landfall": [0, "284da9", "152b69"], # Crown
	"warrenmead": [1, "638139", "2b5323"], # Haresfoot
	"brambleshaw": [2, "923254", "582047"], # Vine
	"pinebrow": [3, "175d54", "103838"], # Fir
	"twinbrook": [4, "197d9c", "114580"], # Fork
	"boarsend": [5, "ae4327", "6c271c"], # Tusks
	"hearthcroft": [6, "ad5325", "73302b"], # Sheaf
	"ravenhead": [7, "99243e", "451b38"], # Raven
	"reedfall": [8, "077882", "0e4663"], # Reeds
	"stagheath": [9, "9d4e2c", "633222"], # Antlers
	"greenlight": [10, "0b7653", "104537"], # Beacon
	"saltsound": [11, "763998", "422163"], # Salt
	"coilmere": [12, "1b7057", "123b49"], # Coil
	"suncoil": [13, "137d6d", "134456"], # Sun
	"hornmere": [14, "424cb1", "20206d"], # Crescent
	"ringholm": [15, "9e3434", "612232"], # Links
	"whitepeak": [16, "246996", "153661"], # Glacier
}
const TRADES := {
	"inn": [24, "b84029", "742722", "Inn"],
	"wares": [25, "157765", "113f3d", "Provisions"],
	"flower": [26, "9d365f", "56224f", "Florist"],
	"magic": [27, "663caa", "392062", "Magic"],
	"forge": [28, "994030", "592125", "Forge"],
	"capes": [29, "5f4a96", "422553", "Capes"],
	"books": [30, "245ba7", "222f6c", "Books"],
	"potion": [31, "0a7869", "0e404f", "Potions"],
	"tools": [17, "995322", "592824", "Tools"],
	"contracts": [18, "274999", "12204f", "Daily contracts"],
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


## Refine the existing canvas triangles. The imported faces have
## corners only. Intermediate vertices let a ripple cross the cloth while
## retaining the kit's seams, normals, texture coordinates and rest shape.
static func refine_cloth(source: Mesh) -> Mesh:
	const CUTS := 12
	# The kit has a single textured cuboid with four vertices per side.
	# A second pass, or a different cut of cloth, needs no work.
	if source is not ArrayMesh or source.get_surface_count() != 1 \
			or source.surface_get_array_len(0) != 24 or source.surface_get_array_index_len(0) != 36:
		return source
	var arrays := source.surface_get_arrays(0)
	if arrays[Mesh.ARRAY_NORMAL] == null or arrays[Mesh.ARRAY_TEX_UV] == null:
		return source
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var texels: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var refined := PackedVector3Array()
	var shading := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for face in range(0, order.size(), 3):
		var a := order[face]
		var b := order[face + 1]
		var c := order[face + 2]
		for i in CUTS + 1:
			var u := float(i) / CUTS
			var row := CUTS + 1 - i
			for j in row:
				var v := float(j) / CUTS
				var w := 1. - u - v
				var k := refined.size()
				refined.append(positions[a] * w + positions[b] * u + positions[c] * v)
				shading.append((normals[a] * w + normals[b] * u + normals[c] * v).normalized())
				uv.append(texels[a] * w + texels[b] * u + texels[c] * v)
				if j + 1 < row:
					indices.append_array(PackedInt32Array([k, k + row, k + 1]))
				if j + 2 < row:
					indices.append_array(PackedInt32Array([k + row, k + row + 1, k + 1]))
	var cloth := ArrayMesh.new()
	var output := []
	output.resize(Mesh.ARRAY_MAX)
	output[Mesh.ARRAY_VERTEX] = refined
	output[Mesh.ARRAY_NORMAL] = shading
	output[Mesh.ARRAY_TEX_UV] = uv
	output[Mesh.ARRAY_INDEX] = indices
	cloth.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, output)
	# LookSwitch can take off the embroidery without losing the canvas.
	cloth.surface_set_material(0, source.surface_get_material(0))
	return cloth


static func embroider(material: ShaderMaterial, region: String, trade := "", pennant := false) -> void:
	var home: Array = CLOTH.get(region, CLOTH.landfall)
	var silk: Array = TRADES.get(trade, home)
	material.shader = BANNER
	material.set_shader_parameter(&"dye_colour", Color(silk[1]))
	material.set_shader_parameter(&"lining", Color(silk[2]))
	material.set_shader_parameter(&"emblems", EMBLEMS)
	material.set_shader_parameter(&"device", float(home[0]))
	material.set_shader_parameter(&"pennant", pennant)
	material.set_shader_parameter(&"common_colours", region == "rabbit_lands")
	material.set_shader_parameter(&"trade", float(silk[0]) if TRADES.has(trade) else -1.)


static func finish(label: String, region: String, source: BaseMaterial3D) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	if label.begins_with("kit-mirror-basin-1"):
		material.shader = MIRROR_BASIN
	elif label == "harbour":
		embroider(material, region)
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
