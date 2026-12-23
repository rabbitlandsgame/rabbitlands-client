extends RefCounted
## Shape adjustments for NEW selections in the two Human galleries. The
## source paintings and approved modules set the landmarks. These are ordinary
## editable slider values. There is no identity lookup when a player returns.
## A blank entry leaves the source value in place, including its hair, palette,
## body, clothing and any age settings. Do not apply to a saved appearance.
const PC := preload("res://src/actors/portrait_customization.gd")
const FITS := {
	# Amara. Full rounded cheek, low wide bridge, broad upper lip.
	"human_01": {"jaw": 46, "face_length": 27, "chin_width": 56, "cheek_fullness": 74,
		"eye_size": 64, "eye_spacing": 52, "eye_tilt": 57, "eyelid": 55, "nose_width": 70,
		"nose_bridge": 31, "nose_tip": 51, "lip_fullness": 81, "mouth_width": 67, "brow_thickness": 70},
	# Stellan
	"human_02": {"jaw": 79, "face_length": 62, "chin_width": 81, "chin_projection": 67,
		"nose_width": 67, "nose_bridge": 57, "eye_tilt": 54, "eyelid": 51, "cheekbones": 72},
	# Selene
	"human_03": {"jaw": 21, "face_length": 53, "chin_projection": 62, "cheekbones": 86,
		"cheek_fullness": 36, "nose_width": 18, "nose_length": 62, "eye_tilt": 63,
		"eye_depth": 65, "eyelid": 36, "brow_style": 6, "lip_fullness": 58, "freckles": 39},
	# Valen
	"human_04": {"jaw": 61, "chin_width": 29, "cheekbones": 89, "cheek_fullness": 32,
		"nose_length": 72, "nose_tip": 27, "nose_bridge": 69, "eye_tilt": 73, "eye_depth": 69,
		"brow_depth": 94, "brow_thickness": 88, "mouth_width": 47},
	# Orla
	"human_05": {"jaw": 63, "face_length": 37, "chin_width": 72, "cheekbones": 66,
		"cheek_fullness": 63, "eye_tilt": 42, "eye_depth": 65, "eye_size": 55,
		"nose_tip": 38, "nose_width": 52, "lip_fullness": 49, "mouth_width": 62},
	# Oren
	"human_06": {"jaw": 72, "face_length": 49, "chin_width": 64, "cheek_fullness": 73,
		"eye_depth": 77, "eyelid": 33, "eye_spacing": 51, "brow_depth": 91, "nose_bridge": 40,
		"nose_width": 79, "lip_fullness": 61, "mouth_width": 65},
	# Fenna
	"human_07": {"jaw": 17, "chin_width": 28, "cheekbones": 85, "face_length": 29,
		"eye_tilt": 76, "nose_width": 19, "nose_length": 31, "nose_tip": 78, "cupid_bow": 73},
	# Corin. Receding hair and beard leave the bridge and brow exposed.
	"human_08": {"jaw": 76, "chin_projection": 73, "chin_width": 64, "cheekbones": 82,
		"eye_size": 32, "eye_depth": 76, "eyelid": 32, "brow_height": 39, "brow_thickness": 85,
		"nose": 77, "nose_length": 74, "nose_bridge": 73, "nose_tip": 32, "skin_age": 41},
	# Sabine
	"human_09": {"jaw": 25, "face_length": 53, "cheekbones": 95, "cheek_fullness": 24,
		"eye_size": 53, "eye_depth": 76, "nose_length": 71, "nose_width": 56, "mouth_width": 54},
	# Kieran
	"human_10": {"jaw": 49, "face_length": 63, "chin_width": 22, "cheekbones": 87,
		"eye_size": 57, "eye_style": 68, "eyelid": 52, "eye_tilt": 54, "nose_width": 17, "mouth_width": 45},
	# Imani
	"human_11": {"jaw": 57, "chin_projection": 60, "chin_width": 79, "face_length": 33,
		"eye_size": 73, "eye_style": 66, "eye_spacing": 53, "nose_width": 68, "nose_bridge": 29, "lip_fullness": 76},
	# Renwick
	"human_12": {"jaw": 55, "face_length": 89, "chin_width": 36, "cheek_fullness": 26,
		"eye_tilt": 36, "eyelid": 31, "nose_width": 29, "nose_length": 69, "nose_bridge": 71, "lip_fullness": 24},
	# Ferris
	"human_13": {"jaw": 67, "face_length": 49, "chin_width": 75, "cheek_fullness": 79,
		"eye_size": 51, "eye_style": 62, "nose": 33, "nose_length": 36, "nose_tip": 68, "mouth_width": 72},
	# Nessa. Emphasise the arch and almond eyes above a short, fine chin.
	"human_14": {"jaw": 13, "face_length": 24, "chin_width": 25, "chin_projection": 51,
		"cheekbones": 80, "cheek_fullness": 62, "nose_width": 17, "nose_length": 35, "nose_tip": 66,
		"eye_size": 78, "eye_style": 71, "eye_spacing": 49, "eye_tilt": 78, "eyelid": 53,
		"brow_height": 59, "brow_style": 4, "freckles": 74, "mouth_width": 43, "lip_fullness": 61},
	# Maelis
	"human_15": {"jaw": 38, "face_length": 47, "chin_projection": 66, "cheekbones": 88,
		"cheek_fullness": 29, "eye_depth": 74, "eyelid": 39, "nose_width": 58, "nose": 54, "lip_fullness": 50},
	# Kethan
	"human_16": {"jaw": 83, "chin_width": 80, "face_length": 62, "eye_tilt": 79, "eye_depth": 45,
		"nose_bridge": 23, "nose_width": 56, "lip_fullness": 49, "mouth_width": 62},
	# Rhea
	"human_17": {"jaw": 18, "face_length": 58, "chin_width": 36, "cheekbones": 77,
		"eye_tilt": 39, "brow_height": 66, "nose": 63, "nose_width": 21, "nose_bridge": 74, "nose_tip": 24},
	# Osric
	"human_18": {"jaw": 59, "face_length": 51, "cheekbones": 70, "cheek_fullness": 81,
		"eye_size": 49, "eyelid": 58, "nose_length": 32, "nose_tip": 58, "nose_width": 55, "lip_fullness": 39},
	# Cerys
	"human_19": {"jaw": 16, "face_length": 54, "chin_width": 42, "cheek_fullness": 48, "eye_tilt": 40,
		"eye_spacing": 39, "nose_tip": 57, "nose_width": 41, "lip_fullness": 57, "cupid_bow": 72},
	# Darian
	"human_20": {"jaw": 84, "face_length": 61, "chin_width": 84, "chin_projection": 66,
		"cheek_fullness": 65, "eye_size": 46, "eye_style": 60, "eye_spacing": 55, "eye_tilt": 52,
		"nose_width": 78, "nose_bridge": 31, "lip_fullness": 68, "mouth_width": 71, "brow_thickness": 75},
	# Zadie
	"human_21": {"jaw": 35, "face_length": 24, "chin_width": 44, "cheek_fullness": 85, "eye_tilt": 77,
		"eye_size": 71, "nose": 22, "nose_tip": 65, "nose_length": 38, "lip_fullness": 75, "mouth_width": 60},
	# Lucan
	"human_22": {"jaw": 45, "chin_width": 24, "chin_projection": 63, "cheekbones": 87, "eye_tilt": 66,
		"eye_size": 43, "nose_bridge": 63, "nose_width": 61, "lip_fullness": 44, "mouth_width": 66},
	# Isolde
	"human_23": {"jaw": 26, "face_length": 57, "chin_projection": 65, "cheekbones": 91, "cheek_fullness": 26,
		"eye_depth": 66, "eyelid": 30, "nose_length": 74, "nose_tip": 22, "nose": 65, "mouth_width": 57},
	# Garron
	"human_24": {"jaw": 71, "chin_projection": 74, "chin_width": 49, "face_length": 89,
		"cheekbones": 94, "cheek_fullness": 28, "eye_depth": 75, "brow_height": 40, "nose_width": 67, "lip_fullness": 51},
	# Edda
	"human_25": {"jaw": 58, "chin_width": 76, "face_length": 32, "cheek_fullness": 54, "eye_size": 78,
		"eye_style": 65, "eyelid": 57, "eye_tilt": 56, "nose_width": 16, "nose_bridge": 68, "mouth_width": 51},
	# Soren
	"human_26": {"jaw": 78, "chin_width": 64, "face_length": 53, "cheek_fullness": 70, "eye_tilt": 42,
		"brow_height": 45, "nose_width": 76, "nose_bridge": 25, "lip_fullness": 58, "mouth_width": 75},
	# Elowen
	"human_27": {"jaw": 34, "face_length": 51, "cheekbones": 94, "cheek_fullness": 32, "eye_depth": 73,
		"eye_size": 56, "eyelid": 28, "brow_height": 54, "brow_style": 11, "nose": 57, "nose_bridge": 76,
		"nose_tip": 29, "lip_fullness": 43, "mouth_width": 61, "skin_age": 76, "hair_grey": 50},
	# Cael
	"human_28": {"jaw": 61, "chin_width": 48, "chin_projection": 72, "cheekbones": 94,
		"cheek_fullness": 33, "eye_depth": 79, "brow_depth": 97, "nose_bridge": 61, "nose_width": 45, "nose_tip": 49},
	# Adira
	"human_29": {"jaw": 16, "face_length": 32, "chin_width": 35, "cheekbones": 90, "cheek_fullness": 52,
		"eye_tilt": 75, "eye_spacing": 55, "nose_length": 36, "nose_width": 54, "lip_fullness": 83, "cupid_bow": 66},
	# Emeric
	"human_30": {"jaw": 70, "face_length": 87, "chin_width": 69, "cheek_fullness": 32,
		"eye_tilt": 38, "eyelid": 38, "nose": 74, "nose_length": 75, "nose_tip": 27, "mouth_width": 62},
	# Bastien
	"human_31": {"jaw": 80, "chin_width": 71, "chin_projection": 68, "cheekbones": 84, "eye_depth": 71,
		"eyelid": 33, "brow_thickness": 86, "nose_width": 72, "nose_bridge": 40, "lip_fullness": 55, "mouth_width": 64},
	# Veda
	"human_32": {"jaw": 32, "face_length": 23, "chin_width": 46, "cheek_fullness": 74,
		"eye_tilt": 73, "eye_size": 70, "nose_width": 49, "nose_length": 39, "nose_tip": 66,
		"lip_fullness": 71, "freckles": 51, "cupid_bow": 75},
	# Thalia
	"human_33": {"jaw": 61, "face_length": 34, "chin_width": 67, "cheek_fullness": 58,
		"eye_tilt": 57, "eye_style": 63, "nose_width": 75, "nose_bridge": 23, "mouth_width": 68, "lip_fullness": 73},
	# Bram
	"human_34": {"jaw": 55, "face_length": 82, "chin_width": 40, "cheekbones": 93, "cheek_fullness": 28,
		"eye_depth": 77, "eye_tilt": 37, "eyelid": 31, "nose": 71, "nose_length": 78,
		"nose_bridge": 64, "lip_fullness": 29, "skin_age": 84, "hair_grey": 74},
	# Lenora
	"human_35": {"jaw": 29, "face_length": 55, "chin_width": 53, "chin_projection": 76, "eye_depth": 74,
		"eyelid": 46, "nose_width": 13, "nose_bridge": 63, "mouth_width": 52, "lip_fullness": 53},
	# Ewan
	"human_36": {"jaw": 52, "face_length": 67, "chin_width": 34, "cheekbones": 92, "cheek_fullness": 57,
		"eye_tilt": 64, "eye_size": 48, "nose_width": 73, "nose_length": 46, "lip_fullness": 52, "mouth_width": 71},
}


static func starting_look(source: Dictionary, id: String, version: int) -> Dictionary:
	var result := source.duplicate(true)
	if version >= 3 and FITS.has(id):
		for field: String in FITS[id]:
			if PC.field_version(field) <= version:
				result[field] = FITS[id][field]
	return result
