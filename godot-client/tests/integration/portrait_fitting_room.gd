extends SceneTree
## Open the actual dressing room without a server or an account.
## Use -- --pc4 for the next-version client fixture. See docs/character-fidelity.md.

const Editor := preload("res://src/ui/appearance_editor.gd")
const Design := preload("res://src/ui/appearance_designs.gd")
const Style := preload("res://src/ui/appearance_style.gd")
const Stage := preload("res://prototypes/rl_heads/rl_head_stage.gd")
const Calling := preload("res://src/ui/creation_archetypes.gd")
const Bases := preload("res://src/ui/creation_base_library.gd")
const Preview := preload("res://src/ui/appearance_preview.gd")
const Layers := preload("res://src/ui/appearance_layers.gd")

## Equipment visual IDs from Mara Vell's shop. The first two choices are
## local commands, outside the ID range. No item is granted or saved.
const KIT_CAPE := 1000
const NO_CAPE := 1001
const BACKS := {
	KIT_CAPE: "Kit cape", NO_CAPE: "No cape", 151: "Small pack", 152: "Large pack",
	140: "Gatherer", 141: "Artificer", 142: "Renewal", 143: "Endurance", 144: "Mirror",
	145: "Piercer", 146: "Conjurer", 147: "Bloodbound", 148: "Eagle Eye",
	149: "Standard", 150: "Essence",
}

var version := 3
var editor: Editor
var looks: Array[Dictionary] = []
var face: OptionButton
var kit: OptionButton
var back_piece: OptionButton
var quality: OptionButton
var closing := false


func _init() -> void:
	version = 4 if "--pc4" in OS.get_cmdline_user_args() else 3
	_open.call_deferred()


func _open() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The fitting room needs a window.")
		quit(1)
		return
	root.title = "Rabbit Lands  ·  Offline fitting room  ·  PC/%d" % version
	root.content_scale_size = Vector2i(1184, 854)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.size = root.content_scale_size
	root.min_size = Vector2i(740, 534)
	auto_accept_quit = false
	root.close_requested.connect(_finish)
	RenderingServer.set_default_clear_color(Style.FIELD)
	editor = Editor.new()
	root.add_child(editor)
	editor._workspace.history._folder = "user://fitting-room/pc%d" % version
	# Replace the two account actions with local controls. There is no
	# network client or command callback attached to this preview.
	var actions := editor._panel.get_child(-1) as HBoxContainer
	for button: Button in actions.get_children():
		button.hide()
		button.disabled = true
	editor._workspace._heading.text = "Fitting room"
	face = _selector(actions, "Starting look", "Start from another character. Save any edits first.", 134)
	kit = _selector(actions, "Starting outfit", "Wear a different outfit with the current face.", 105)
	back_piece = _selector(actions, "Cape or pack", "Try a cape or pack. Kit cape restores the outfit’s own cape.", 125)
	quality = _selector(actions, "Quality", "Change detail without changing your appearance.", 91)
	for id: String in Design.PORTRAITS:
		var body: int = Design.PORTRAITS[id].body
		_add(id, body, Design.portrait(id, version))
	for row: Dictionary in Bases.rows(Stage.data("models"), version):
		_add(row.label, row.look.actor_type, row.look.appearance)
	for index in Calling.count():
		kit.add_item(Calling.at(index).label)
	for id: int in BACKS:
		back_piece.add_item(BACKS[id], id)
	for label: String in ["Low", "Medium", "High"]:
		quality.add_item(label)
	quality.select(2)
	editor.set_preview_quality(quality.selected)
	quality.item_selected.connect(editor.set_preview_quality)
	face.item_selected.connect(_start)
	kit.item_selected.connect(_change_outfit)
	back_piece.item_selected.connect(_change_back)
	Style.button(actions, "Exit", "Close the offline fitting room").pressed.connect(_finish)
	_start(0)
	if "--check-room" in OS.get_cmdline_user_args():
		await _check_room()


func _selector(bar: HBoxContainer, title: String, hint: String, width: int) -> OptionButton:
	var picker := OptionButton.new()
	picker.accessibility_name = title
	picker.tooltip_text = hint
	picker.fit_to_longest_item = false
	picker.custom_minimum_size = Vector2(width, 36)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(picker)
	return picker


func _add(label: String, body: int, appearance: Dictionary) -> void:
	face.add_item("Base · " + label)
	looks.append({"body": body, "appearance": appearance})


func _loadout(index: int) -> Dictionary:
	var result := Calling.loadout_at(index)
	var visual := back_piece.get_selected_id()
	if visual == NO_CAPE:
		result.erase(2)
	elif visual != KIT_CAPE:
		result[2] = visual
	return result


func _start(index: int) -> void:
	var row := looks[index]
	var model_id := "luminous_female" if row.body == 0 else "luminous_male"
	var dto := {"actor_id": 1, "actor_type": row.body, "kind": 1, "name": "",
		"x": 0, "y": 0, "rotation": 0, "appearance": row.appearance,
		"equipment_visuals": _loadout(kit.selected)}
	editor.open_for(dto, Stage.data("models").models[model_id], Stage.data("animation"),
		Stage.data("equipment"), Callable(), func() -> int: return version)
	editor._workspace.choose("Saved")
	editor._preview_controls.inspect.button_pressed = true
	editor._status.text = "Offline  ·  PC/%d     Save edits locally before changing the starting look." % version


func _change_outfit(index: int) -> void:
	editor._dto.equipment_visuals = _loadout(index)
	if editor._preview_controls.gear.button_pressed:
		editor._refresh()
	else:
		editor._preview_controls.gear.button_pressed = true


func _change_back(_index: int) -> void:
	var view := editor._preview_controls
	_change_outfit(kit.selected)
	if back_piece.get_selected_id() != NO_CAPE and not editor._actor._equipment_visuals.has(2):
		# Restore just this slot if it was hidden in the layers menu.
		view.layers._choose(Layers.BACK)
	view._select_view(Preview.View.CAPE)


func _check_room() -> void:
	for frame in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var ready := is_instance_valid(editor._actor) and editor._actor.get_skeleton() != null \
		and editor._workspace.section == "Saved" and not editor._send.is_valid() \
		and face.item_count == looks.size() and kit.item_count == Calling.count() \
		and back_piece.item_count == BACKS.size() and _loadout(0) == Calling.loadout_at(0) \
		and editor.protocol_version() == version
	print("FITTING_ROOM PC/", version, " looks=", looks.size(), " ready=", ready)
	_finish(0 if ready else 1)


func _finish(code: int = 0) -> void:
	if closing:
		return
	closing = true
	editor.hide()
	editor.queue_free()
	await process_frame
	RLHeadLibrary.cancel_warm()
	while RLHeadLibrary.warming():
		await process_frame
	RLHeadIdentityBake.flush()
	ReplicatedActor3D.clear_static_caches()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	RLHeadLibrary.clear()
	GlbSceneCache.clear()
	await process_frame
	quit(code)
