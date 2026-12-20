extends SceneTree

const Entrances := preload("res://src/ui/entrance_map_overlay.gd")

func _init() -> void:
	var doors := {"authoredObjects": {"59208": {"entrance": true, "building": true,
		"exteriorTile": [86, 275], "label": "The watch house", "height": 3.0}}}
	var door := MapObject3D.new()
	door.configure({"object_id":59208, "kind":EloriaProtocol.MAP_OBJECT_INTERACTIVE,
		"x":86, "y":275, "label":"Portal"}, CoordinateAdapter.new({}), doors, false, {}, "landfall")
	var mark := {"objectId":59208, "kind":"building", "label":"The watch house"}
	Entrances.mark_contracts(mark)
	var ready: bool = door.has_node("ContractsSign") and "Batu Ensh" in door.get_node("EntranceLabel").text \
		and mark.get("contracts", false) and "Daily contracts" in mark.label
	door.free()
	if not ready: push_error("Watch house needs a sign and a map label")
	quit(0 if ready else 1)
