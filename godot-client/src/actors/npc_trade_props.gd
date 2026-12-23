extends RefCounted
## Accessories on named NPCs use the character's existing animated skeleton.
## The wire equipment dictionary and the inventory never contain these IDs.
const Art := preload("res://src/world/isle_art.gd")
const Portraits := preload("res://src/actors/npc_portraits.gd")
const PEOPLE := {"npcs": {
	"hanne ashby": {"actorType": 301, "items": ["E01"]},
	"maud fennick": {"actorType": 304, "items": ["E02"]},
	"ylva stane": {"actorType": 363, "items": ["E04", "E05", "E06"]},
	"marta quell": {"actorType": 342, "items": ["E05"]},
	"bryony larch": {"actorType": 371, "items": ["E08"]},
	"nella fenwick": {"actorType": 305, "items": ["E09"]},
	"liesl penrose": {"actorType": 302, "items": ["E10", "E12"]},
	"tessa": {"actorType": 305, "items": ["E11"]},
	"gate warden ilyon": {"actorType": 308, "items": ["E13", "E14"]},
	"edda tine": {"actorType": 323, "items": ["E15"]},
	"tavi unhar": {"actorType": 338, "items": ["E16", "E18"]},
	"edwy coyle": {"actorType": 349, "items": ["E17"]},
	"hild ashlar": {"actorType": 363, "items": ["E19"]},
	"rowan hale": {"actorType": 302, "items": ["E20"]},
}}
const APRON := "E19"
const HELMETS := ["E04", "E13"]
const BACK := ["E06", "E10", "E14", "E16", "E17"]
## Rigid fittings: bone, centre in the clothed bind pose (metres, +Z forward),
## yaw in degrees, optional scale. The smith's apron has its own skin.
const FITS := {
	"E01": ["pelvis", Vector3(0.136, 0.993, 0.106), 37],
	"E02": ["pelvis", Vector3(-0.116, 1.005, 0.124), -30],
	"E04": ["Head", Vector3(0, 1.744, -0.004), 0, Vector3(0.83, 0.80, 0.85)],
	"E05": ["pelvis", Vector3(0.139, 0.967, 0.106), 37],
	"E06": ["spine_03", Vector3(0, 1.238, -0.130), 180],
	"E08": ["pelvis", Vector3(-0.14, 0.962, 0.116), -40],
	"E09": ["pelvis", Vector3(0, 1.009, 0.0), 0],
	"E10": ["spine_03", Vector3(0, 1.27, -0.165), 180],
	"E11": ["pelvis", Vector3(-0.164, 0.965, 0.119), -55],
	"E12": ["Head", Vector3(0, 1.633, 0.027), 0],
	"E13": ["Head", Vector3(0, 1.67, -0.005), 0, Vector3(0.79, 0.87, 0.81)],
	"E14": ["spine_03", Vector3(0, 1.217, -0.208), 180],
	"E15": ["spine_03", Vector3(0.093, 1.35, 0.107), 18],
	"E16": ["spine_03", Vector3(0, 1.36, -0.225), 180],
	"E17": ["spine_03", Vector3(0, 1.238, -0.156), 180],
	"E18": ["pelvis", Vector3(0, 0.971, 0.114), 0],
	"E20": ["pelvis", Vector3(0, 1.017, 0.001), 0],
}

static func items(dto: Dictionary) -> Array:
	# Campaign copies of a tradesperson carry the same tools.
	return NpcCharacterLooks.find(Portraits.find(dto).get("reference", dto), PEOPLE).get("items", [])

static func attach(id: String, skeleton: Skeleton3D) -> BoneAttachment3D:
	var fit: Array = FITS[id]
	var index := skeleton.find_bone(fit[0])
	if index < 0:
		return null
	var mesh := Art.mesh(id)
	if mesh == null:
		return null
	var holder := BoneAttachment3D.new()
	holder.name = "NpcAccessory_" + id
	holder.bone_name = fit[0]
	skeleton.add_child(holder)
	var prop := MeshInstance3D.new()
	prop.mesh = mesh
	var scale: Vector3 = fit[3] if fit.size() > 3 else Vector3.ONE
	var basis := Basis(Vector3.UP, deg_to_rad(fit[2])) * Basis.from_scale(scale)
	prop.transform = skeleton.get_bone_global_rest(index).affine_inverse() * Transform3D(basis, fit[1])
	holder.add_child(prop)
	return holder

## Check actual equipment at every outfit change, including server updates.
static func refresh(nodes: Dictionary, visuals: Dictionary) -> void:
	for id: String in nodes:
		var node := nodes[id] as Node3D
		if id in HELMETS or id == "E12":
			node.visible = int(visuals.get(3, 0)) <= 0
		elif id in BACK:
			node.visible = int(visuals.get(2, 0)) <= 0 and int(visuals.get(8, 0)) <= 0 \
				and (id != "E14" or int(visuals.get(1, 0)) <= 0)
		elif id == APRON:
			node.visible = int(visuals.get(5, 0)) <= 0
