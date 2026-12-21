extends RefCounted
## Single-surface, metre-scale props. File paths come from the shipped catalog,
## never a server model name. Geometry is shared while any placement is alive.

const PreparedContent := preload("res://src/world/prepared_content.gd")
const MeshPool := preload("res://src/world/external_mesh_pool.gd")
const CATALOG := "res://data/world/isle-art.json"
static var _paths: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))

static func path(id: String) -> String:
	return PreparedContent._runtime_absolute(_paths[id])

static func mesh(id: String) -> Mesh:
	if not _paths.has(id):
		return null
	return MeshPool.acquire("isle/" + id, path(id), "", true)

static func prop(id: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "Isle_" + id
	node.mesh = mesh(id)
	return node
