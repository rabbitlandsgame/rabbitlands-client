extends "res://tests/test_appearance_workspace.gd"
## Exercise the same controls a player uses. Test account state is local.
## Use -- --no-map-cache --version=3 --body=0 --capture-dir=<folder>.
const Recipes := preload("res://src/ui/appearance_designs.gd")
var body := 0
var version := 3


func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--version="):
			version = int(arg.get_slice("=", 1))
		if arg.begins_with("--body="):
			body = int(arg.get_slice("=", 1))
	root.content_scale_size = Vector2i(1280, 800)
	root.size = root.content_scale_size
	var state := root.get_node("AppState")
	network = root.get_node("Network")
	var old_state: String = state.get("connection_state")
	var old_version: int = network.call("appearance_protocol_version")
	state.set("connection_state", "connected")
	network.call("_set_appearance_protocol", version)
	main = (load("res://src/app/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await settle()
	main.set("map_registry", {})
	flow = main.get("creation_base_flow")
	_scene_viewport_budget = main.find_children("*", "SubViewport", true, false).size()
	main.call("_on_new_character_pressed")
	await settle()
	await choose("human_03" if body == 0 else "human_08")
	workspace = main.get("creation_workspace")
	stage = main.get("creation_stage")
	folder = "user://portrait_creator_check_%d" % OS.get_process_id()
	workspace.history._folder = folder
	await _cards()
	await _details()
	await _slots()
	workspace.history.forget(body, 0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))
	main.queue_free()
	await settle()
	state.set("connection_state", old_state)
	network.call("_set_appearance_protocol", old_version)
	RLHeadLibrary.cancel_warm()
	while RLHeadLibrary.warming():
		await process_frame
	RLHeadIdentityBake.flush()
	ReplicatedActor3D.clear_static_caches()
	ReplicatedActor3D.clear_wardrobe_texture_cache()
	NativeAnimationImporter.clear()
	RLHeadLibrary.clear()
	GlbSceneCache.clear()
	await settle()
	print("PORTRAIT_CREATOR PC/", version, " body ", body, " checks ", checks, " errors ", failures.size())
	quit.call_deferred(0 if failures.is_empty() else 1)


func _cards() -> void:
	check(workspace._version == version and workspace._body == body, "Correct protocol and body")
	await click(workspace._tabs.Saved)
	var expected_labels: Array[String] = []
	for label: String in Recipes.PORTRAITS:
		if Recipes.PORTRAITS[label].body == body:
			expected_labels.append(label)
	check(expected_labels.size() >= 3 and workspace._gallery._buttons.size() == expected_labels.size(),
		"Every compatible complete look")
	if stage.gear.button_pressed:
		await click(stage.gear)
	if not stage.inspect.button_pressed:
		await click(stage.inspect)
	var before := form_state()
	for button: Button in workspace._gallery._buttons:
		var id := button.accessibility_name
		check(id in expected_labels, "Unseen compatible preset " + id)
		expected_labels.erase(id)
		workspace._scroll.ensure_control_visible(button)
		var expected := Recipes.portrait(id, version)
		check(Recipes.PORTRAITS[id].body == body, id + " body")
		check((button.get_meta("portrait") as TextureRect).texture != null, id + " static card")
		await click(button)
		await settle()
		var saved := HISTORY.snapshot(body, expected)
		var actual := HISTORY.snapshot(body, appearance())
		if actual != saved:
			for k: String in expected:
				if appearance().get(k) != expected[k]:
					print("FIELD ", id, " ", k, " expected ", expected[k], " actual ", appearance().get(k))
		check(actual == saved and not saved.is_empty(), id + " form matches preset")
		check(HISTORY.snapshot(body, stage._actor._appearance) == saved, id + " live preview matches")
		check(button.button_pressed and (button.get_meta("marker") as Control).visible, id + " has check mark")
		check(form_state().calling == before.calling, id + " keeps class")
		check_preview_budget("try " + id)
		await capture(id)
		await click(workspace._undo)
		check(form_state() == before, id + " one undo restores everything")
		await click(workspace._redo)
		check(HISTORY.snapshot(body, appearance()) == saved, id + " redo")
		before = form_state()
	var first: Button = workspace._gallery._buttons[0]
	workspace._scroll.ensure_control_visible(first)
	if body == 0:
		await click(first)
	await compare_look()
	await capture("saved")
	root.content_scale_size = Vector2i(800, 600)
	root.size = root.content_scale_size
	await settle()
	await capture("small")
	for button: Button in workspace._gallery._buttons:
		workspace._scroll.ensure_control_visible(button)
		await process_frame
		check(workspace._scroll.get_global_rect().encloses(button.get_global_rect()), "Cards fit at 800x600")
	root.content_scale_size = Vector2i(1280, 800)
	root.size = root.content_scale_size
	await settle()


func _details() -> void:
	await click(workspace._tabs.Face)
	await click(workspace._pages.Details)
	var values := {"FaceScar": 2, "FacePaint": 1, "Earrings": 4}
	var look := form_state()
	var step := workspace.history._index
	var bytes := PC.encode(appearance(), version)
	for key: String in values:
		var option := workspace._gallery.find_child("Try" + key, true, false) as OptionButton
		check(is_instance_valid(option), "Selection " + key)
		if not is_instance_valid(option):
			continue
		workspace._scroll.ensure_control_visible(option)
		option.select(values[key])
		option.item_selected.emit(option.selected)
		await settle()
		check(form_state() == look and workspace.history._index == step, key + " only changes preview")
		check(PC.encode(appearance(), version) == bytes, key + " has no saved bytes")
		_verify_trial(values, key)
	await capture("trials")
	await compare_look()
	_verify_trial(values, "Earrings")
	await click(workspace._pages.Shape)
	check(stage._trials.is_empty() and stage._actor._portrait_trials.is_empty(), "Leaving Details clears overlay")
	check(stage._actor.get_skeleton().get_node_or_null("PortraitJewelry") == null, "Leaving removes earrings")
	await capture("shape")


func _verify_trial(values: Dictionary, to_key: String) -> void:
	var rig := stage._actor.rl_head()
	for name: String in values:
		var key := name.to_snake_case()
		check(stage._actor._portrait_trials.get(key) == values[name], key + " applied")
		if rig != null:
			check(rig.appearance.get(key) == values[name], key + " appears on High head")
		if name == to_key:
			break


func _slots() -> void:
	var desired := HISTORY.snapshot(body, appearance())
	await click(workspace._tabs.Saved)
	var rows := workspace._slots._rows
	workspace._scroll.ensure_control_visible(rows.get_node("Look1/Save"))
	await settle()
	await click(rows.get_node("Look1/Save"))
	check(HISTORY.new(folder).recall(body, 0) == desired, "Fresh book loads the exact look")
	await click(workspace._restore)
	await settle()
	workspace._scroll.ensure_control_visible(rows.get_node("Look1/Try"))
	await settle()
	await click(rows.get_node("Look1/Try"))
	check(HISTORY.snapshot(body, appearance()) == desired, "Restoring slot from creator")
	check(stage._actor._portrait_trials.is_empty(), "No preview marks after slot load")
