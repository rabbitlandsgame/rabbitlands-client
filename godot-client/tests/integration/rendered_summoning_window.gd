extends SceneTree
## Actual client book at 1280×720, including the unnamed legacy inventory case.

const SCREEN_SIZE := Vector2i(1280, 720)
const ExitDrain := preload("res://src/runtime/exit_drain.gd")

var _artifacts := ""
var _failures := 0
var _main: Control
var _app_state: Node
var _window: Control

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	create_timer(120).timeout.connect(func() -> void: ExitDrain.quit(self, 99, "summoning_timeout"))
	root.get_node("Network").block_for_hud_preview()
	_artifacts = OS.get_environment("ELORIA_ARTIFACT_DIR")
	if _artifacts.is_empty():
		_artifacts = ProjectSettings.globalize_path("res://test-artifacts/summoning")
	_expect(DirAccess.make_dir_recursive_absolute(_artifacts) == OK,
		"artifact directory is writable")
	root.size = SCREEN_SIZE
	await _open_client()

	_stats({"summoning": 0, "animal_nexus": 0, "food": 40, "ether": 5})
	_stock([0])
	_main.call("_on_summoning_button_pressed")
	await _settle()
	var listed: Array[int] = _window.summon_recipes()
	var rows: Dictionary = _window._rows
	_expect(_window.is_open() and rows.size() == 20, "the scrollable roster opens")
	_expect(not _window.call_button.disabled, "first call has the ingredients")
	_expect(_window.panel.get_global_rect().end.x <= 1184 and _window.panel.get_global_rect().end.y <= 632, "HUD rails remain accessible")
	await _capture("summoning-window.png", "An Otter with novice supplies")
	var stag := -1
	for i in listed.size():
		if _window.catalog.recipe(listed[i]).output == "Crown Stag": stag = i
	_expect(stag >= 0, "native stag is in the book")
	_stats({"summoning": 30, "animal_nexus": 2, "food": 40, "ether": 60})
	_stock([0, stag])
	rows[listed[stag]].pressed.emit()
	await _settle()
	_expect(not _window.call_button.disabled, "named materials enable the Stag")
	await _capture("summoning-window-stocked.png", "A stocked Crown Stag")
	(_app_state.get("inventory_names") as Dictionary).clear()
	_window.sync()
	await _settle()
	_expect(_window.call_button.disabled and str(_window.blocking_reasons(listed[stag])).contains("shares legacy artwork"), "unnamed hides cannot be spent")
	await _capture("summoning-window-unnamed.png", "An ambiguous legacy hide")

	_app_state.set("authenticated", false)
	print("rendered summoning window: ",
		"PASS" if _failures == 0 else "FAIL (%d)" % _failures)
	# The preview can finish while the login screen is still preparing actors.
	# Use the client's normal close so worker threads can finish between frames.
	if _failures == 0:
		await _main._close_client()
	else:
		ExitDrain.quit(self, _failures, "summoning_failed")

func _open_client() -> void:
	_main = (load("res://src/app/main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)
	await process_frame
	(_main.get_node("GameView") as Control).show()
	(_main.get_node("LoginPanel") as Control).hide()
	_app_state = root.get_node("/root/AppState")
	_app_state.set("authenticated", true)
	_window = _main.get("summoning_window") as Control
	_expect(_window != null, "the summoning window is built")
	await _settle()

## The server's last word about the player, as the window reads it.
func _stats(values: Dictionary) -> void:
	var stats: Dictionary = _app_state.get("stats") as Dictionary
	stats.clear()
	stats.merge(values)

## Inventory as AppState holds it, stocked for the summons named by their
## position in the window's own list: every reagent those recipes ask for, one
## to a slot, at the image id the catalog carries.
func _stock(rows: Array[int]) -> void:
	var inventory: Dictionary = _app_state.get("inventory") as Dictionary
	inventory.clear()
	var names: Dictionary = _app_state.get("inventory_names") as Dictionary
	names.clear()
	var listed: Array[int] = _window.call("summon_recipes") as Array[int]
	var catalog: ManufacturingCatalog = _window.get("catalog") as ManufacturingCatalog
	var seen: Dictionary = {}
	for row: int in rows:
		for ingredient_value: Variant in catalog.recipe(
				listed[row]).get("ingredients", []) as Array:
			var ingredient: Dictionary = ingredient_value as Dictionary
			var item: String = str(ingredient.get("name", ""))
			if seen.has(item):
				continue
			seen[item] = true
			var slot: int = inventory.size()
			inventory[slot] = {
				"image_id": int(ingredient.get("imageId", -1)), "quantity": 20}
			# The server names every slot it sends; that is what lets two items
			# sharing one picture be told apart.
			names[slot] = item

func _settle() -> void:
	for _frame: int in range(4):
		await process_frame

func _capture(name: String, description: String) -> void:
	await process_frame
	var image: Image = root.get_texture().get_image()
	_expect(image != null and image.get_size() == SCREEN_SIZE,
		"%s is a full %dx%d frame" % [name, SCREEN_SIZE.x, SCREEN_SIZE.y])
	if image == null:
		return
	_expect(_has_colour_variation(image),
		"%s contains rendered colour variation rather than a dummy frame" % name)
	_expect(image.save_png(_artifacts.path_join(name)) == OK,
		"%s is written" % name)
	print("capture ", name, ": ", description)

func _has_colour_variation(image: Image) -> bool:
	var lowest := 2.0
	var highest := -1.0
	for y: int in range(0, image.get_height(), 8):
		for x: int in range(0, image.get_width(), 8):
			var luminance: float = image.get_pixel(x, y).get_luminance()
			lowest = minf(lowest, luminance)
			highest = maxf(highest, luminance)
	return highest - lowest > 0.02

func _expect(value: bool, label: String) -> bool:
	if not value:
		_failures += 1
		push_error("FAIL: " + label)
	return value
