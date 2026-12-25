extends RefCounted
## Small disconnected pieces such as a beard tip, hanging lantern or vine
## end can inherit a passing leg's weights. Pin the entire loose component
## to the weights at its actual socket, across all actions and UV seams.
## The positions are in millimetres in the source mesh. Use positions and
## vertex counts so a differently ordered mesh can still be matched, while
## alternate LODs or a replacement model pass through unchanged.
const Fit := preload("res://src/actors/creature_skin_fit.gd")
# Vertex count, then [point on loose piece, point at socket, piece size].
const PIECES := {
	"autumn_bark_treant": [5561,
		[Vector3i(-109, 834, 155), Vector3i(-83, 958, 142), 15],
	],
	"brambleback_boar": [4604,
		[Vector3i(-209, 699, -1155), Vector3i(-130, 1108, -702), 27],
		[Vector3i(-81, 881, -1095), Vector3i(-130, 1108, -702), 23],
	],
	"elderwood_dryad_queen": [4272,
		[Vector3i(-565, 1008, -30), Vector3i(-572, 1153, -33), 73],
		[Vector3i(-193, 565, 375), Vector3i(3, 763, 305), 22],
	],
	"glacier_troll": [4207,
		[Vector3i(-194, 908, 274), Vector3i(-184, 1067, 269), 46],
		[Vector3i(204, 907, 274), Vector3i(154, 1062, 278), 39],
	],
	"lantern_stag": [4685,
		[Vector3i(365, 1248, 428), Vector3i(327, 1160, 428), 32],
	],
	"mire_kelpie": [3917,
		[Vector3i(-396, 207, 83), Vector3i(-441, 351, 124), 13],
		[Vector3i(510, 351, 233), Vector3i(425, 447, 250), 34],
	],
	"moss_bearded_giant": [4967,
		[Vector3i(465, 1395, -398), Vector3i(402, 1468, -360), 9],
	],
	"moss_stone_troll": [3974,
		[Vector3i(-167, 972, 237), Vector3i(-201, 1231, 272), 19],
		[Vector3i(110, 492, -440), Vector3i(4, 712, -471), 36],
	],
	"mossbound_hound": [5233,
		[Vector3i(-251, 531, -581), Vector3i(-194, 610, -561), 9],
		[Vector3i(14, 536, -542), Vector3i(31, 607, -484), 9],
	],
	"sporefolk": [3812,
		[Vector3i(-30, 1524, 355), Vector3i(22, 1507, 329), 36],
	],
	"thornbark_wolf": [4380,
		[Vector3i(44, 490, 720), Vector3i(35, 637, 1070), 23],
	],
	"thornhide_wolf": [5362,
		[Vector3i(-379, 699, -1075), Vector3i(-276, 712, -1082), 16],
		[Vector3i(-288, 1257, -1010), Vector3i(-350, 1314, -984), 17],
		[Vector3i(-309, 1509, -1108), Vector3i(-258, 1432, -1066), 19],
		[Vector3i(502, 980, -1257), Vector3i(533, 840, -1030), 28],
		[Vector3i(380, 695, -1077), Vector3i(283, 704, -1077), 15],
		[Vector3i(306, 1290, -1006), Vector3i(295, 1319, -1061), 20],
		[Vector3i(376, 954, -963), Vector3i(533, 840, -1030), 17],
	],
	"two_headed_giant": [3855,
		[Vector3i(131, 476, 102), Vector3i(97, 493, 103), 37],
	],
	"verdant_treant": [4579,
		[Vector3i(196, 505, -217), Vector3i(156, 735, -237), 38],
	],
}
static var _cache: Dictionary = {}

static func apply(model: Node3D, id: String) -> void:
	if not PIECES.has(id):
		return
	var marks: Array = PIECES[id]
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if mesh == null or part.skin == null or mesh.get_surface_count() != 1 \
				or mesh.surface_get_array_len(0) != marks[0]:
			continue
		var old: Dictionary = _cache.get(id, {})
		if old.get("source", 0) == mesh.get_instance_id():
			var shared := old.result.get_ref() as ArrayMesh
			if shared != null:
				part.mesh = shared
				return
		var data: Array = mesh.get("_surfaces").duplicate(true)
		var arrays := mesh.surface_get_arrays(0)
		if not _attach(data[0], arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], marks):
			continue
		var result := Fit.fitted(mesh, data)
		_cache[id] = {"source": mesh.get_instance_id(), "result": weakref(result)}
		part.mesh = result
		return

static func _attach(surface: Dictionary, points: PackedVector3Array, triangles: PackedInt32Array,
		marks: Array) -> bool:
	var skin: PackedByteArray = surface.get("skin_data", PackedByteArray())
	var boxes: Array = surface.get("bone_aabbs", [])
	@warning_ignore("integer_division")
	var stride := skin.size() / points.size()
	if stride not in [16, 32] or skin.size() != stride * points.size() or triangles.is_empty():
		return false
	var found := {}
	for i in range(1, marks.size()):
		found[marks[i][0]] = -1
		found[marks[i][1]] = -1
	for i in points.size():
		var key := Vector3i((points[i] * 1000.0).round())
		if found.has(key):
			found[key] = i
	if found.values().has(-1):
		return false
	var groups := Fit.components(points, triangles)
	var anchors := {}
	for i in range(1, marks.size()):
		var mark: Array = marks[i]
		var group := groups[found[mark[0]]]
		var anchor: int = found[mark[1]]
		if groups.count(group) != mark[2] or groups[anchor] == group:
			return false
		anchors[group] = anchor
	var weights := stride >> 1
	for i in points.size():
		if not anchors.has(groups[i]):
			continue
		var start: int = anchors[groups[i]] * stride
		for off in range(0, weights, 2):
			var slot := skin.decode_u16(start + off)
			var weight := skin.decode_u16(start + weights + off)
			if weight > 0:
				if slot >= boxes.size():
					return false
				boxes[slot] = (boxes[slot] as AABB).expand(points[i])
			skin.encode_u16(i * stride + off, slot)
			skin.encode_u16(i * stride + weights + off, weight)
	surface.skin_data = skin
	surface.bone_aabbs = boxes
	return true
