extends "res://src/ui/appearance_dye_map.gd"
## Common light, crop and grooming isolate the shape of each face.
const HAIR := preload("res://src/ui/appearance_hairstyles.gd")
const ATLAS := "res://assets/ui/appearance_faces.png"
const DYES := "res://assets/ui/appearance_face_dyes.png"
const NEUTRAL := Vector3i(2, 2, 2)
const PROBES := Vector3i(6, 5, 5)
const COLUMNS := 7
const ROWS := 6
const FOUNDERS := ["native_luminous_female", "native_luminous_male",
	"study_mira", "study_rowan", "study_tavi"]


# All face thumbnails share a single material. Selecting features or
# changing blend strength never requires new materials or new portraits.
func _init(actor_type: int, look: Dictionary) -> void:
	var sex := "female" if actor_type == 0 else "male"
	var hair := cut(actor_type)
	if hair.is_empty():
		return
	var face := MAP.face(HAIR.apply(look, hair), sex)
	prepare(DYES, pigment(actor_type, NEUTRAL), face, face.eyes)


func tint(material: ShaderMaterial = null) -> ShaderMaterial:
	return paint(_dye, material)


static func cut(actor_type: int) -> Dictionary:
	var style := 10 if actor_type == 0 else 14
	for card: Dictionary in HAIR.choices(actor_type, PortraitCustomization.LATEST):
		if card.id == style:
			return card
	return {}


static func rect(id: String) -> Rect2i:
	# Wire archetype numbers keep their positions if the menu is reordered.
	var index := FOUNDERS.find(id)
	if index == -1:
		var number := int(id.trim_prefix("human_"))
		if number < 1 or number > 36 or id != "human_%02d" % number:
			return Rect2i()
		index = FOUNDERS.size() + number - 1
	return cell_rect(index, COLUMNS)


static func texture(id: String) -> Texture2D:
	return portrait(ATLAS, rect(id))


static func pigment(actor_type: int, indices: Vector3i) -> Array[Color]:
	var sex := "female" if actor_type == 0 else "male"
	return [MAP.hair_color(indices.x, sex), MAP.skin_color(indices.y, sex), MAP.eye_color(indices.z, sex)]
