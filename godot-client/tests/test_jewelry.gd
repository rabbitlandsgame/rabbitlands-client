extends SceneTree
## Check the live catalogs, GLBs and the server-gated second death choice.
const PanelScript := preload("res://src/ui/death_panel.gd")
const AtlasScript := preload("res://src/ui/item_atlas.gd")
var failures := 0

class Fallen extends Node:
	func death_animation_finished() -> bool:
		return true

func _init() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _catalog(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/" + path + ".json"))

func _model(path: String) -> void:
	var model := GlbSceneCache.instantiate(path)
	_check(is_instance_valid(model), path)
	if is_instance_valid(model):
		_check(not model.find_children("*", "MeshInstance3D", true, false).is_empty(), "mesh " + path)
		model.free()

func _run() -> void:
	var main: GDScript = load("res://src/app/main.gd")
	_check(main != null and main.can_instantiate(), "client entry point")
	var selection: Control = load("res://src/ui/magic_selection.gd").new()
	var sent := []
	selection.request_sender = func(data: Dictionary) -> int:
		sent.append(data)
		return OK
	root.add_child(selection)
	selection.begin_passage()
	selection._process(0.0)
	selection.confirm_location(Vector2i(13, 17))
	_check(sent.size() == 1 and sent[0].op == "passage" and sent[0].x == 13 and sent[0].y == 17, "stone aiming")
	selection.free()
	var atlas := AtlasScript.new()
	atlas.configure(_catalog("items/atlases"))
	var paths := {}
	for id in range(700, 759):
		var icon := atlas.icon_for(id)
		_check(is_instance_valid(icon) and icon.get_width() == 50, "icon %d" % id)
		if is_instance_valid(icon):
			paths[icon.resource_path] = true
	_check(paths.size() == 59, "distinct icons")
	var equipment := _catalog("actors/equipment")
	for visual in range(20, 39):
		var entry: Dictionary = equipment.models["7:%d" % visual]
		_check(entry.socket.bone == "spine_03", entry.name)
		_model(entry.scene)
	var harvest: Dictionary = _catalog("world/objects").harvestables
	for gem: String in ["Ruby", "Sapphire", "Emerald", "Amethyst", "Diamond", "Amber"]:
		var deposit: Dictionary = harvest.models[harvest.resources["Uncut " + gem]]
		_model(deposit.scene)
	GlbSceneCache.clear()
	var actor := Fallen.new()
	root.add_child(actor)
	var panel := PanelScript.new()
	panel.actor_for_player = func(): return actor
	root.add_child(panel)
	var state := root.get_node("AppState")
	state.authenticated = true
	state.death = {"dead": true, "ready": true}
	panel._process(0)
	_check(panel.respawn.visible and not panel.here.visible, "normal death")
	state.death.phoenix = true
	panel._process(0)
	_check(panel.respawn.visible and panel.here.visible, "Phoenix death")
	state.death.ready = false
	panel._process(0)
	_check(not panel.respawn.visible and not panel.here.visible, "server wait")
	panel.free()
	actor.free()
	print("Jewelry client checks: %d failures" % failures)
	quit(1 if failures else 0)
