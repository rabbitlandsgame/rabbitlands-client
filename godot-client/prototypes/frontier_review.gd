extends SceneTree
## Isolated animation review with the production creature loader and animation map.

const ACTIONS := ["idle", "combat_idle", "walk", "run", "attack_primary", "pain", "death"]
const LABELS := ["Idle", "Combat idle", "Walk", "Jog", "Attack", "Hit", "Death"]
const GOLD := Color("efce91")
const MUTED := Color("a3bfbe")
const INK := Color("152329")

class Keys extends Node:
	var callback: Callable
	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed:
			callback.call(event)

var registry: Dictionary
var roster: Array
var results: Array[int] = []
var panel: ItemList
var search: LineEdit
var title: Label
var counter: Label
var encounter_info: Label
const BY_LEVEL := 14
const NAMED_ONLY := 15
const IN_WILD := 16
const NORTH_ISLAND := 17
const UNDERGROUND := 18
var timing: Label
var track: HSlider
var pause: Button
var cycle: CheckButton
var buttons: Array[Button] = []
var stage: Node3D
var camera: Camera3D
var actor: ReplicatedActor3D
var player: AnimationPlayer
var current := 0
var action := 1
var elapsed := 0.0
var speed := 1.0
var running := true
var yaw := 2.52
var pitch := .24
var zoom := .81
var focus: Vector3
var radius: float
var pan := Vector3.ZERO
var clip: StringName
var notes: LineEdit
var save: Button
var review: Dictionary = {}
const JOURNAL := "user://frontier-review-motion.json"
const ORIGINAL := "res://.godot/frontier-pass2/"
const FIRST_DESIGN := "res://.godot/frontier-design-v1/"
const PREVIOUS_CHEST := "res://.godot/frontier-chest/"
const PREVIOUS_ANATOMY := "res://.godot/frontier-anatomy/"
const PREVIOUS_FIT := "res://.godot/frontier-fitting/"
const PREVIOUS_CREST := "res://.godot/frontier-crest/"
const PREVIOUS_KIN := "res://.godot/frontier-kin/"
const PREVIOUS_FAE := "res://.godot/frontier-fae/"
const PREVIOUS_EYES := "res://.godot/frontier-eyes/"
const PREVIOUS_FACES := "res://.godot/frontier-faces/"
const PAINTED := "res://.godot/frontier-paint/"
# Sample the different builds first, then show the remaining members of each family together.
const CHEST_FIT := [
	872, 899, 812, 873, 998, 942, 944, 947, 912, 904, 914, 880,
	882, 883, 886, 949, 970, 893, 861, 856, 860, 824, 819, 881,
	811, 972, 907, 908, 915, 874, 948, 950, 951, 862, 809, 821,
	827, 828, 997, 999, 802, 902, 903, 854, 801, 803, 875, 876,
	988, 989, 990, 992, 917, 918, 920, 921, 909, 913, 919, 922,
	966, 952, 957,
]
const NEW_HEADS := [
	904, 880, 857, 812, 910, 948, 801, 853, 816, 879, 922, 872,
	916, 952, 964, 802, 807, 809, 881, 882, 883, 811, 884, 885,
	886, 968, 969, 970, 971, 972, 905, 906, 907, 908, 909, 911,
	912, 913, 914, 915, 917, 918, 919, 920, 921, 942, 944, 947,
	873, 874, 923, 924, 925, 926, 949, 950, 951, 870, 871, 965,
	966, 967, 861, 862, 856, 858, 859, 860, 819, 821, 824, 827,
	828, 897, 898, 899, 997, 998, 999, 902, 903, 854, 855, 804,
	893, 817, 900, 901, 813, 803, 875, 876, 988, 989, 990, 991,
	992, 956, 957, 805, 961,
]
# Keep related families adjacent so Next pairs similar faces for comparison.
const HELD_GEAR := [
	889, 888, 948, 892, 904, 816, 807, 870, 884, 972, 987, 893,
	997, 896, 853, 912, 905, 916, 801, 803, 811, 812, 813, 814,
	817, 818, 856, 857, 858, 859, 860, 861, 862, 863, 869, 871,
	872, 873, 875, 876, 880, 881, 882, 883, 885, 886, 895, 897,
	898, 899, 900, 901, 906, 907, 908, 909, 910, 911, 913, 914,
	915, 917, 918, 919, 920, 921, 922, 923, 924, 925, 926, 927,
	929, 933, 936, 938, 942, 943, 944, 945, 946, 947, 949, 950,
	951, 964, 965, 966, 967, 968, 969, 970, 971, 973, 974, 975,
	976, 977, 978, 979, 980, 981, 983, 984, 985, 986, 988, 989,
	990, 991, 992, 998, 999,
]
const LEG_MOTION := [
	851, 852, 815, 887, 986, 987, 853, 854, 855, 869, 846, 847,
	848, 849, 850, 864, 865, 866, 867, 868, 905, 916, 983, 896,
	897, 898, 902, 910, 911, 922, 923, 924, 929, 933, 982, 984,
	985, 801, 888, 818, 811, 880, 881, 882, 883, 884, 885, 886,
	800, 806, 829, 830, 831, 832, 833, 834, 835, 836, 837, 838,
	839, 840, 841, 842, 843, 844, 845, 870, 871, 903, 949, 956,
	957, 958, 968, 971, 972,
]
const RESTORED_EDGES := [
	880, 812, 910, 948, 816, 922, 916, 964, 802, 882, 883, 884,
	885, 886, 968, 969, 970, 971, 972, 906, 907, 908, 909, 912,
	913, 914, 915, 917, 918, 919, 920, 921, 942, 944, 947, 873,
	874, 923, 924, 925, 926, 949, 950, 951, 871, 965, 966, 967,
	828, 897, 898, 899, 997, 998, 999, 902, 903, 804, 817, 900,
	901, 813, 803, 875, 876, 988, 989, 990, 991, 992,
]
const PAIRED_GRIPS := [
	803, 816, 892, 904, 908, 912, 915, 919, 920, 925, 975, 979,
	986, 997,
]
const SPECIAL_WEAPONS := [
	889, 987, 951, 981, 948,
]
const MECHANICAL := [
	957, 848, 958,
]
const FUR_AND_SCALES := [
	811, 880, 881, 882, 883, 884, 885, 886, 968, 969, 970, 971,
	972, 807, 861, 862, 856, 857, 858, 859, 860, 872, 873, 874,
	821, 824, 827, 828, 904, 905, 906, 907, 908, 909, 910, 911,
	912, 913, 914, 915, 916, 917, 918, 919, 920, 921, 922, 923,
	924, 925, 926, 948, 949, 950, 951, 870, 871, 964, 965, 966,
	967, 802, 902, 903, 879,
]
const FAE := [889, 887, 888, 815, 818, 814, 894, 895, 896, 810, 890, 891, 892, 863]
const SAMPLES := [
	889, 887, 888, 815, 818, 964, 870, 879, 821, 968, 922, 950, 811, 884, 904, 910, 916,
	804, 853, 802, 856, 861, 872, 810, 809, 814, 812,
	897, 956,
]
var references: Array[String] = []
var reference := ""
var head_rig: Skeleton3D
var head_index := -1
var head_offset := Vector3.ZERO
var detail_zoom := .42
var detail := false
var shoulders := false
var chest := false
var strike_view := false
var chest_pitch := 0.
var head_target := Vector3.ZERO
var compare: Button
var baseline := false
var old_roster: Array = []
var scope: OptionButton
var grid: ShaderMaterial
var stride := 0.0
var feet := false
var proportions := false
var body_height := 1.0

func _initialize() -> void:
	start.call_deferred()

func read_json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func add(parent: Node, child: Control, expand := false) -> void:
	if expand:
		child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(child)

func box(parent: Node, vertical := false, expand := false) -> BoxContainer:
	var b: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	b.add_theme_constant_override("separation", 9)
	add(parent, b, expand)
	return b

func label(parent: Node, value: String, size := 15, color := MUTED, expand := false) -> Label:
	var l := Label.new()
	l.text = value
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	add(parent, l, expand)
	return l

func style(bg: Color, padding := 9) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(6)
	s.content_margin_left = padding
	s.content_margin_right = padding
	s.content_margin_top = 7
	s.content_margin_bottom = 7
	return s

func button(parent: Node, caption: String, callback: Callable, expand := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(callback)
	b.add_theme_stylebox_override("normal", style(Color("263b43")))
	b.add_theme_stylebox_override("hover", style(Color("38545b")))
	b.add_theme_stylebox_override("pressed", style(GOLD))
	b.add_theme_stylebox_override("hover_pressed", style(GOLD))
	b.add_theme_color_override("font_pressed_color", INK)
	b.add_theme_color_override("font_hover_pressed_color", INK)
	add(parent, b, expand)
	return b

func start() -> void:
	# The standalone viewer has no Main scene to release the last animation source.
	root.tree_exiting.connect(NativeAnimationImporter.clear)
	root.title = "Rabbit Lands  |  Frontier form and motion review"
	root.min_size = Vector2i(1080, 620)
	Engine.max_fps = 60
	registry = read_json("res://data/actors/models.json").models
	roster = read_json("res://data/actors/frontier.json").creatures
	for directory in [PREVIOUS_CHEST, PREVIOUS_ANATOMY, PREVIOUS_FIT, PREVIOUS_CREST, PREVIOUS_KIN, PREVIOUS_FAE, PREVIOUS_EYES, PREVIOUS_FACES, PAINTED, FIRST_DESIGN, ORIGINAL]:
		if FileAccess.file_exists(directory + "frontier.json"):
			references.append(directory)
	if not references.is_empty():
		reference = references[0]
		old_roster = read_json(reference + "frontier.json").creatures
	if FileAccess.file_exists(JOURNAL):
		review = read_json(JOURNAL)
	var keys := Keys.new()
	keys.callback = keyboard
	root.add_child(keys)
	var bg := ColorRect.new()
	bg.color = Color("101b21")
	root.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var columns := box(bg)
	columns.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	columns.add_theme_constant_override("separation", 18)
	var side := box(columns, true)
	side.custom_minimum_size.x = 270
	label(side, "FRONTIER    /    MOTION", 15, GOLD)
	scope = OptionButton.new()
	scope.focus_mode = Control.FOCUS_NONE
	scope.add_item("Redesigned")
	scope.add_item("Renamed")
	scope.add_item("All creatures")
	scope.add_item("Family sampler")
	scope.add_item("Fae and riders")
	scope.add_item("Fur and scales")
	scope.add_item("Faces and shoulders")
	scope.add_item("Chest and neck joins")
	scope.add_item("Weapons")
	scope.add_item("Legs and cloth")
	scope.add_item("Restored edges")
	scope.add_item("Two held items")
	scope.add_item("Bows, crossbows and flail")
	scope.add_item("Mechanical strikes")
	scope.add_item("Landfall by level")
	scope.add_item("Named bosses")
	scope.add_item("Wild creatures")
	scope.add_item("North island")
	scope.add_item("Underground")
	scope.select(6)
	scope.item_selected.connect(review_scope)
	add(side, scope)
	if references.size() > 1:
		var picker := OptionButton.new()
		picker.focus_mode = Control.FOCUS_NONE
		for directory in references:
			match directory:
				PREVIOUS_CHEST: picker.add_item("Compare with previous pass")
				PREVIOUS_ANATOMY: picker.add_item("Compare with previous necks")
				PREVIOUS_FIT: picker.add_item("Compare with previous heads")
				PREVIOUS_CREST: picker.add_item("Compare with earlier fit")
				PREVIOUS_KIN: picker.add_item("Compare with earlier heads")
				PREVIOUS_FAE: picker.add_item("Compare with earlier faces")
				PREVIOUS_EYES: picker.add_item("Compare with masks")
				PREVIOUS_FACES: picker.add_item("Compare with first faces")
				PAINTED: picker.add_item("Compare with material pass")
				FIRST_DESIGN: picker.add_item("Compare with first redesign")
				ORIGINAL: picker.add_item("Compare with original")
		picker.item_selected.connect(change_reference)
		add(side, picker)
	search = LineEdit.new()
	search.placeholder_text = "Name, location or actor ID"
	search.clear_button_enabled = true
	add(side, search)
	search.text_changed.connect(filter)
	search.text_submitted.connect(func(_q):
		search.release_focus()
		if results.size(): show_row(0))
	panel = ItemList.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", style(INK))
	panel.add_theme_stylebox_override("selected", style(Color("37575a"), 3))
	panel.add_theme_stylebox_override("selected_focus", style(Color("37575a"), 3))
	panel.add_theme_constant_override("v_separation", 7)
	panel.add_theme_font_size_override("font_size", 15)
	add(side, panel)
	panel.item_selected.connect(show_row)
	var nav := box(side)
	button(nav, "Previous", navigate.bind(-1), true)
	button(nav, "Next", navigate.bind(1), true)
	var main := box(columns, true, true)
	var heading := box(main)
	title = label(heading, "", 25, Color("f8ecd5"), true)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	counter = label(heading, "")
	compare = button(heading, "Before", swap_pass)
	compare.visible = old_roster.size() == roster.size()
	button(heading, "Proportions", proportion_view)
	button(heading, "Chest", chest_view)
	button(heading, "Shoulders", detail_view.bind(true))
	button(heading, "Face", detail_view)
	button(heading, "Feet", feet_view)
	button(heading, "Reset", reset_view)
	encounter_info = label(main, "", 15, GOLD)
	encounter_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var viewport_box := SubViewportContainer.new()
	viewport_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport_box.stretch = true
	add(main, viewport_box)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport_box.add_child(viewport)
	viewport_box.gui_input.connect(orbit)
	build_stage(viewport)
	label(main, "W weapons   ·   L legs   ·   H heads   ·   U shoulders   ·   S profiles   ·   B compare   ·   Space pause   ·   , . step", 14)
	var actions := box(main)
	for i in ACTIONS.size():
		var b := button(actions, LABELS[i], play.bind(i), true)
		b.toggle_mode = true
		buttons.append(b)
	var transport := box(main)
	pause = button(transport, "Pause", toggle)
	pause.custom_minimum_size.x = 82
	button(transport, "Replay", func(): play(action))
	track = HSlider.new()
	track.step = .000001
	track.custom_minimum_size.x = 100
	track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add(transport, track, true)
	track.value_changed.connect(scrub)
	timing = label(transport, "", 15)
	timing.custom_minimum_size.x = 118
	var rate := OptionButton.new()
	for x in ["0.25×","0.5×","1×","1.5×","2×"]: rate.add_item(x)
	rate.select(2)
	rate.item_selected.connect(func(i): speed = [.25,.5,1.,1.5,2.][i])
	add(transport, rate)
	cycle = CheckButton.new()
	cycle.text = "Cycle actions"
	cycle.button_pressed = false
	cycle.focus_mode = Control.FOCUS_NONE
	add(transport, cycle)
	var footer := box(main)
	notes = LineEdit.new()
	notes.placeholder_text = "Optional review note for this creature and action"
	add(footer, notes, true)
	save = button(footer, "Save note", save_note)
	# Keep the viewport the same size when the comparison disables the note controls.
	save.add_theme_stylebox_override("disabled", style(Color("1b2a31")))
	footer.custom_minimum_size.y = footer.get_combined_minimum_size().y
	notes.focus_entered.connect(func():
		if running: toggle())
	notes.text_changed.connect(func(_value): save.text = "Save note")
	notes.text_submitted.connect(func(_value): save_note())
	filter("")
	show_row(0)
	detail_view(true)
	if "--bosses" in OS.get_cmdline_user_args():
		review_scope(NAMED_ONLY)
		show_row(0)
	elif "--landfall" in OS.get_cmdline_user_args():
		review_scope(BY_LEVEL)
		show_row(0)
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--actor="):
			show_actor(option.trim_prefix("--actor=").to_int())
	if "--smoke" in OS.get_cmdline_user_args():
		if not shoulders or results.size() != NEW_HEADS.size():
			quit(1)
			return
		for group in [8, 9, 10, 11, 12, 13]:
			review_scope(group)
			var expected: Array = [
				HELD_GEAR, LEG_MOTION, RESTORED_EDGES, PAIRED_GRIPS, SPECIAL_WEAPONS, MECHANICAL
			][group - 8]
			if results.size() != expected.size() or not current in results:
				quit(1)
				return
			if group in [8, 11, 12, 13]:
				if not strike_view or action != 4:
					quit(1)
					return
				scrub(.233)
				if compare.visible:
					var frame := camera.global_transform
					swap_pass()
					if not strike_view or not baseline or not camera.global_transform.is_equal_approx(frame):
						quit(1)
						return
					swap_pass()
			if group == 9 and (not proportions or action != 3):
				quit(1)
				return
		review_scope(7)
		show_row(0)
		if results.size() != CHEST_FIT.size() or int(roster[current].actorType) != CHEST_FIT[0]:
			quit(1)
			return
		for row in results.size():
			show_row(row)
			if not chest or not detail or head_index < 0 or pan.y >= 0. or not camera.position.is_finite():
				quit(1)
				return
			if compare.visible:
				scrub(.24)
				var chest_pose := camera.global_transform
				swap_pass()
				if not chest or not baseline or not camera.global_transform.is_equal_approx(chest_pose):
					quit(1)
					return
				swap_pass()
		scope.select(6)
		change_scope(6)
		show_row(0)
		if results.size() != NEW_HEADS.size() or int(roster[current].actorType) != NEW_HEADS[0]:
			quit(1)
			return
		profile_view()
		for row in results.size():
			show_row(row)
			if not shoulders or head_index < 0 or not camera.position.is_finite() or not is_equal_approx(yaw, PI / 2.):
				quit(1)
				return
		profile_view()
		if not is_equal_approx(yaw, -PI / 2.):
			quit(1)
			return
		scope.select(4)
		change_scope(4)
		detail_view(true)
		for row in results.size():
			show_row(row)
			if not detail or not shoulders or head_index < 0 or pan.y >= 0.:
				quit(1)
				return
		show_row(0)
		proportion_view()
		if current != 89 or results.size() != FAE.size() or not proportions:
			quit(1)
			return
		for row in results.size():
			show_row(row)
			if camera.projection != Camera3D.PROJECTION_ORTHOGONAL or camera.size <= 0.:
				quit(1)
				return
		if compare.visible:
			await process_frame
			await process_frame
			var viewport_size := viewport.size
			var saved_size := camera.size
			var saved_transform := camera.global_transform
			swap_pass()
			await process_frame
			await process_frame
			if viewport.size != viewport_size or not is_equal_approx(camera.size, saved_size) \
					or not camera.global_transform.is_equal_approx(saved_transform):
				quit(1)
				return
			swap_pass()
		reset_view()
		if camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
			quit(1)
			return
		detail_view()
		for row in results.size():
			show_row(row)
			if head_index < 0 or not camera.position.is_finite():
				quit(1)
				return
		scope.select(5)
		change_scope(5)
		if results.size() != FUR_AND_SCALES.size():
			quit(1)
			return
		detail_view(true)
		for row in results.size():
			show_row(row)
			if not shoulders or head_index < 0 or not camera.position.is_finite():
				quit(1)
				return
		scope.select(3)
		change_scope(3)
		if results.size() != SAMPLES.size():
			quit(1)
			return
		detail_view()
		for row in results.size():
			show_row(row)
			if head_index < 0 or not camera.position.is_finite():
				quit(1)
				return
		scope.select(0)
		change_scope(0)
		if results.size() != 123:
			quit(1)
			return
		if compare.visible:
			detail_view()
			scrub(.25)
			swap_pass()
			if not baseline or not is_equal_approx(track.value, .25):
				quit(1)
				return
			swap_pass()
		if references.size() > 1:
			change_reference(1)
			swap_pass()
			change_reference(0)
			swap_pass()
		reset_view()
		scope.select(1)
		change_scope(1)
		if results.size() != 17:
			quit(1)
			return
		review_scope(NAMED_ONLY)
		if results.size() != 18 or int(roster[results[-1]].level) != 250:
			quit(1)
			return
		filter("Cinderpeak Dragon")
		if results.size() != 1 or not roster[results[0]].boss:
			quit(1)
			return
		review_scope(IN_WILD)
		if results.size() != 182:
			quit(1)
			return
		for category in [NORTH_ISLAND, UNDERGROUND]:
			review_scope(category)
			if results.is_empty():
				quit(1)
				return
		review_scope(BY_LEVEL)
		if results.size() != 200 or int(roster[results[0]].level) != 50:
			quit(1)
			return
		show_actor(889)
		if roster[current].type != "briar_archer" or not actor:
			quit(1)
			return
		scope.select(2)
		change_scope(2)
		await process_frame
		for row in [0, 6, 9, 67, 89, 126, 187, 199]:
			show_row(row)
			for i in ACTIONS.size():
				play(i)
				scrub(track.max_value * .5)
				if player == null or not player.has_animation(clip):
					quit(1)
					return
		feet_view()
		swap_pass()
		swap_pass()
		reset_view()
		filter("hydra")
		show_row(0)
		navigate(1)
		print("Frontier viewer controls verified: ", title.text)
		quit(0)
		return
	var capture := OS.get_environment("RL_FRONTIER_CAPTURE")
	if not capture.is_empty():
		await create_timer(.55).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(capture)

func build_stage(viewport: SubViewport) -> void:
	stage = Node3D.new()
	viewport.add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("263942")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e0eaf9")
	env.ambient_light_energy = .72
	var world := WorldEnvironment.new()
	world.environment = env
	stage.add_child(world)
	for i in 2:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-48, 143, 0) if i == 0 else Vector3(-24, -35, 0)
		light.light_color = Color("fff1db") if i == 0 else Color("abcffd")
		light.light_energy = 1.1 if i == 0 else .85
		light.shadow_enabled = i == 0
		light.directional_shadow_max_distance = 22.
		stage.add_child(light)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120,120)
	grid = ShaderMaterial.new()
	grid.shader = Shader.new()
	grid.shader.code = """
	shader_type spatial;
	uniform float spacing = 0.25;
	uniform float offset = 0.0;
	varying vec2 ground;
	void vertex() { ground = VERTEX.xz; }
	void fragment() {
		vec2 uv = (ground - vec2(0.0, offset)) / spacing;
		vec2 slope = max(fwidth(uv), vec2(0.00001));
		vec2 line = abs(fract(uv + 0.5) - 0.5) / slope;
		float ink = (1.0 - smoothstep(0.0, 1.15, min(line.x,line.y)))
			* (1.0 - smoothstep(3.0, 14.0, length(ground) / spacing));
		ALBEDO = mix(vec3(0.035,0.067,0.082), vec3(0.115,0.186,0.20), ink);
		ROUGHNESS = 1.0;
	}"""
	plane.material = grid
	floor_mesh.mesh = plane
	stage.add_child(floor_mesh)
	camera = Camera3D.new()
	camera.cull_mask = 1
	camera.fov = 36
	camera.near = .02
	stage.add_child(camera)
	camera.current = true
	viewport.size_changed.connect(update_camera)

# Shortcuts and menu choices start the same review. Keep the current creature if it is in the new list.
func review_scope(index: int) -> void:
	scope.select(index)
	change_scope(index)
	match index:
		6, 10:
			detail_view(true)
			play(1)
		7:
			chest_view()
			play(1)
		8, 11, 12, 13:
			frame_strike()
			play(4)
		9:
			proportion_view()
			yaw = 2.49
			update_camera()
			play(3)
		2, BY_LEVEL, NAMED_ONLY, IN_WILD, NORTH_ISLAND, UNDERGROUND:
			reset_view()

func change_scope(_index: int) -> void:
	search.clear()
	filter("")
	if not results.is_empty():
		show_row(maxi(results.find(current), 0))

func filter(query: String) -> void:
	panel.clear()
	results.clear()
	var order := range(roster.size())
	if scope.selected >= BY_LEVEL:
		order.sort_custom(func(a, b): return roster[a].level < roster[b].level)
	elif scope.selected >= 3:
		order.clear()
		var selection: Array = [
			SAMPLES, FAE, FUR_AND_SCALES, NEW_HEADS, CHEST_FIT, HELD_GEAR,
			LEG_MOTION, RESTORED_EDGES, PAIRED_GRIPS, SPECIAL_WEAPONS, MECHANICAL
		][scope.selected - 3]
		for id in selection:
			var idx := roster.find_custom(func(entry): return int(entry.actorType) == id)
			if idx >= 0: order.append(idx)
	for i in order:
		var row: Dictionary = roster[i]
		if scope.selected == 0 and not row.get("redesigned", false): continue
		if scope.selected == 1 and not row.get("renamed", false): continue
		var region: Dictionary = row.landfall
		if scope.selected == NAMED_ONLY and not row.boss: continue
		if scope.selected == IN_WILD and row.boss: continue
		if scope.selected == NORTH_ISLAND and not region.get("north", false): continue
		if scope.selected == UNDERGROUND and not region.get("underground", false): continue
		var number := int(row.level) if scope.selected >= BY_LEVEL else int(row.actorType)
		var caption := "%3d   %s" % [number, row.name]
		var keywords := "%s %d %s %s %s %s" % [caption, int(row.actorType), row.get("formName", ""),
			" ".join(region.homes), " ".join(region.gauntlets), " ".join(region.events)]
		if i < old_roster.size(): keywords += " " + str(old_roster[i].name)
		if not query.strip_edges().is_empty() and keywords.findn(query.strip_edges()) < 0:
			continue
		results.append(i)
		var slot := panel.add_item(caption)
		if row.boss: panel.set_item_custom_fg_color(slot, GOLD)
		panel.set_item_tooltip(slot, encounter_text(row) + "\n" + " · ".join(region.events))
	if current in results:
		panel.select(results.find(current))
		panel.ensure_current_is_visible()
	if results.is_empty():
		panel.add_item("No matches")
		panel.set_item_disabled(0, true)

func encounter_text(entry: Dictionary) -> String:
	var region: Dictionary = entry.landfall
	var role := "Named boss" if entry.boss else "Wild"
	var places: Array = region.homes + region.gauntlets
	return "Lv %d    ·    %s    ·    %d HP    ·    %d ATK    ·    %d DEF    ·    %s" % [
		int(entry.level), role, int(entry.health), int(entry.attack), int(entry.defense), " / ".join(places)]

## Open a stable actor ID even when the list is ordered by level.
func show_actor(type_id: int) -> void:
	for slot in results.size():
		if int(roster[results[slot]].actorType) == type_id:
			show_row(slot)
			return

func show_row(n: int) -> void:
	if n < 0 or n >= results.size(): return
	current = results[n]
	panel.select(n)
	panel.ensure_current_is_visible()
	if actor:
		player = null
		actor.free()
		NativeAnimationImporter.clear()
		GlbSceneCache.clear()
	var entry: Dictionary = roster[current]
	var model: Dictionary = registry[entry.type].duplicate(true)
	if baseline:
		model.scene = reference + str(entry.type) + ".glb"
		model.animationLibrary = model.scene
	title.text = old_roster[current].name if baseline else entry.name
	title.add_theme_font_size_override("font_size", 21 if title.text.length() > 21 else 25)
	title.tooltip_text = "%s   ·   #%d" % [entry.name, int(entry.actorType)]
	encounter_info.text = encounter_text(entry)
	encounter_info.tooltip_text = encounter_info.text + "\n" + "\n".join(entry.landfall.events)
	counter.text = "%s   ·   %d / %d" % ["Before" if baseline else "After", n + 1, results.size()]
	actor = ReplicatedActor3D.new()
	stage.add_child(actor)
	var errors := actor.configure({"actor_id": 1, "actor_type": int(entry.actorType),
		"kind": ReplicatedActor3D.CREATURE_ACTOR_KIND, "name":"", "x":0, "y":0,
		"rotation":0, "health":100, "max_health":100, "appearance":{}, "equipment_visuals":{}},
		CoordinateAdapter.new({"metresPerTile":1.0}), model, read_json(model.animationMap))
	if not errors.is_empty():
		push_error(str(errors))
		counter.text = "Model load failed"
		return
	actor.position = Vector3.ZERO
	actor.rotation = Vector3.ZERO
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.set_nameplate_visible(false)
	actor.set_health_visible(false)
	player = actor.animation_player
	if player.animation_finished.is_connected(actor._on_animation_finished):
		player.animation_finished.disconnect(actor._on_animation_finished)
	for node in actor.find_children("*","AnimationPlayer",true,false):
		(node as AnimationPlayer).callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var native := actor.get_node("NativeModel") as Node3D
	var bounds := native.global_transform * actor._native_body_bounds
	focus = bounds.get_center()
	body_height = maxf(bounds.size.y, bounds.size.x * .61)
	radius = maxf(bounds.size.length() * .5, .15)
	pan = Vector3.ZERO
	head_target = focus + Vector3.UP * bounds.size.y * .32
	head_index = -1
	detail_zoom = .42
	head_offset = Vector3.ZERO
	var rigs := native.find_children("*", "Skeleton3D", true, false)
	if not rigs.is_empty():
		var rig := rigs[0] as Skeleton3D
		var bone := rig.find_bone(str(model.attachments.head))
		if bone >= 0:
			head_index = bone
			head_rig = rig
			head_target = rig.global_transform * rig.get_bone_global_rest(bone).origin
			if entry.get("redesigned", false):
				frame_face(native)
	if detail:
		# Keep the viewing angle for the next creature while refitting the zoom.
		var previous_yaw := yaw
		var previous_pitch := pitch
		var auto_pitch := chest and is_equal_approx(pitch, chest_pitch)
		if chest: chest_view()
		else: detail_view(shoulders)
		yaw = previous_yaw
		if not auto_pitch: pitch = previous_pitch
		update_camera()
	elif strike_view: frame_strike()
	elif feet: feet_view()
	elif proportions:
		var angle := yaw
		proportion_view()
		yaw = angle
		update_camera()
	else: update_camera()
	play(action, false)
	print("Frontier review: ", entry.name, " / ", clip)

func navigate(step: int) -> void:
	if results.is_empty(): return
	var pos := results.find(current)
	show_row(posmod(pos + step, results.size()) if pos >= 0 else 0)

func play(i: int, manual := true) -> void:
	if not player: return
	if manual: cycle.button_pressed = false
	action = i
	clip = actor.resolver.clip_for_action(ACTIONS[i])
	for j in buttons.size(): buttons[j].set_pressed_no_signal(j == i)
	player.play("RESET", 0.)
	player.seek(0., true)
	player.play(clip, 0.)
	player.seek(0., true)
	track.set_value_no_signal(0.)
	track.max_value = player.get_animation(clip).length
	stride = actor.resolver.stride_speed_for_action(ACTIONS[i], actor._small_creature_scale * actor.server_scale)
	grid.set_shader_parameter("spacing", stride * track.max_value / 4. if stride > 0. else radius * .25)
	elapsed = 0.
	running = true
	pause.text = "Pause"
	notes.text = review.get(note_key(), {}).get("text", "")
	save.text = "Save note"
	refresh()

func refresh() -> void:
	track.set_value_no_signal(minf(elapsed,track.max_value))
	grid.set_shader_parameter("offset", stride * track.value)
	timing.text = "%.2f / %.2f s" % [track.value,track.max_value]

func scrub(value: float) -> void:
	if not player: return
	running = false
	pause.text = "Play"
	elapsed = value
	player.seek(value, true)
	if detail: update_camera()
	refresh()

func toggle() -> void:
	running = not running
	pause.text = "Pause" if running else "Play"

func _process(delta: float) -> bool:
	if player and running:
		elapsed += delta * speed
		var length := track.max_value
		var loops := action < 4
		var end := length * ceilf(2.4 / length) if loops and cycle.button_pressed else length
		if not loops: end += .48
		if elapsed >= end:
			if cycle.button_pressed:
				play((action + 1) % ACTIONS.size(), false)
				return false
			else:
				elapsed = fmod(elapsed, end)
		var pose := fmod(elapsed, length) if loops else minf(elapsed, length)
		player.seek(pose, true)
		if detail: update_camera()
		grid.set_shader_parameter("offset", stride * pose)
		track.set_value_no_signal(pose)
		timing.text = "%.2f / %.2f s" % [pose,length]
	return false

func note_key() -> String:
	return str(roster[current].type) + "/" + str(clip)

func save_note() -> void:
	if not player or save.disabled: return
	review[note_key()] = {"text":notes.text, "seconds":track.value, "sha256":roster[current].sha256}
	var file := FileAccess.open(JOURNAL, FileAccess.WRITE)
	if not file:
		save.text = "Write failed"
		return
	file.store_string(JSON.stringify(review, "  "))
	file.close()
	notes.release_focus()
	save.text = "Saved"

func change_reference(index: int) -> void:
	var was_before := baseline
	if was_before: swap_pass()
	reference = references[index]
	old_roster = read_json(reference + "frontier.json").creatures
	filter(search.text)
	if was_before: swap_pass()

func swap_pass() -> void:
	if not compare.visible or current not in results: return
	var from_time := track.value
	var matched_frame := camera.global_transform
	var resume := running
	var old_pan := pan
	var old_offset := head_offset
	var old_focus := focus
	var old_radius := radius
	var old_view := Vector3(yaw, pitch, zoom)
	var draft := notes.text
	baseline = not baseline
	compare.text = "After" if baseline else "Before"
	show_row(results.find(current))
	pan = old_pan
	head_offset = old_offset
	focus = old_focus
	radius = old_radius
	yaw = old_view.x
	pitch = old_view.y
	zoom = old_view.z
	update_camera()
	scrub(from_time)
	# A corrected stance may move the head between passes. Preserve the exact comparison frame.
	if detail:
		pan += matched_frame.origin - camera.global_transform.origin
	camera.global_transform = matched_frame
	if resume: toggle()
	notes.text = draft
	save.disabled = baseline
	notes.editable = not baseline

# Use the rigid head vertices so a wide wingspan does not shrink the face.
func frame_face(native: Node3D) -> void:
	var rest := head_rig.get_bone_global_rest(head_index)
	for node in native.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if not instance.mesh or not instance.skin: continue
		var skin := instance.skin
		var joint := -1
		for k in skin.get_bind_count():
			if skin.get_bind_bone(k) == head_index or skin.get_bind_name(k) == head_rig.get_bone_name(head_index):
				joint = k
				break
		if joint < 0: continue
		var box := AABB()
		var count := 0
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			if arrays[Mesh.ARRAY_BONES] == null: continue
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var influences := 8 if bones.size() == points.size() * 8 else 4
			for j in points.size():
				if bones[j * influences] != joint or weights[j * influences] < .99: continue
				if count == 0: box.position = points[j]
				else: box = box.expand(points[j])
				count += 1
		if count < 24: continue
		var bind := skin.get_bind_pose(joint)
		head_offset = bind * box.get_center()
		var bounds := head_rig.global_transform * rest * bind * box
		var height := maxf(bounds.size.y, bounds.size.x * .7) + bounds.size.z * .19
		detail_zoom = clampf(height * .68 / radius, .16, .69)
		return

# A straight-on orthographic view removes foreshortening for head-to-body comparisons.
func proportion_view() -> void:
	proportions = true
	detail = false
	chest = false
	strike_view = false
	feet = false
	yaw = PI
	pitch = 0.
	# Flying poses lift the whole mesh above its rest bounds.
	var flying := int(roster[current].actorType) in [810, 890, 891, 892]
	zoom = body_height * (.70 if flying else .64) / radius
	pan = Vector3.UP * body_height * (.094 if flying else .041)
	update_camera()

# Keep the lower jaw and upper chest in frame as the head moves.
func chest_view() -> void:
	detail_view(true)
	chest = true
	var long_neck := int(roster[current].actorType) in [809, 819]
	pan = Vector3.DOWN * body_height * (.176 if long_neck else .15)
	if long_neck: pan += Vector3.BACK * body_height * .16
	zoom = body_height * (.359 if long_neck else .223) / radius
	chest_pitch = -.247 if long_neck else -.035
	pitch = chest_pitch
	update_camera()

func detail_view(include_shoulders := false) -> void:
	chest = false
	strike_view = false
	shoulders = include_shoulders
	proportions = false
	detail = true
	feet = false
	yaw = PI if shoulders else 2.86
	pitch = .035 if shoulders else .09
	zoom = maxf(body_height * .204 / radius, detail_zoom * 1.12) if shoulders else detail_zoom
	pan = Vector3.DOWN * body_height * .073 if shoulders else Vector3.ZERO
	update_camera()

func profile_view() -> void:
	# Switch sides when a shield or a weapon obscures the near side.
	var opposite := shoulders and detail and is_equal_approx(yaw, PI / 2.)
	detail_view(true)
	yaw = -PI / 2. if opposite else PI / 2.
	update_camera()

# Show the strike from the weapon side. For archers, show the string and draw hand.
func frame_strike() -> void:
	reset_view()
	strike_view = true
	var id := int(roster[current].actorType)
	var other_side := id in [875, 908, 915, 987, 989, 991, 992]
	var angle := 1.15 if id in [889, 987] else .93
	yaw = PI + (angle if other_side else -angle)
	pitch = .14
	pan = Vector3.FORWARD * body_height * .14
	# Tall overhead swings need clearance at the apex.
	var span := .82 if id in [860, 862, 913, 924, 967, 969, 998] else .75
	if id == 966: span = .91
	zoom = maxf(.71, body_height * span / radius)
	update_camera()

func feet_view() -> void:
	proportions = false
	detail = false
	chest = false
	strike_view = false
	feet = true
	pan = Vector3(0, radius * .17 - focus.y, 0)
	yaw = PI / 2.
	pitch = .065
	zoom = .57
	update_camera()

func reset_view() -> void:
	proportions = false
	detail = false
	chest = false
	strike_view = false
	feet = false
	yaw = 2.79
	pitch = .18
	zoom = .90
	pan = Vector3.ZERO
	update_camera()

func update_camera() -> void:
	if not camera or radius <= 0.: return
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL if proportions else Camera3D.PROJECTION_PERSPECTIVE
	if proportions: camera.size = 2. * radius * zoom
	var target := focus + pan
	if detail:
		if head_index >= 0 and is_instance_valid(head_rig):
			head_target = head_rig.global_transform * (head_rig.get_bone_global_pose(head_index) * head_offset)
		target = head_target + pan
	var offset := Vector3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch))
	camera.look_at_from_position(target + offset * radius * 3.5 * (1. if proportions else zoom), target)

func orbit(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP: zoom = maxf(.1, zoom*.9)
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN: zoom = minf(4., zoom/.9)
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			search.release_focus()
			notes.release_focus()
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			yaw -= event.relative.x*.008
			pitch = clampf(pitch+event.relative.y*.006,-.65 if chest else .02,1.5)
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			pan += camera.basis * Vector3(-event.relative.x,event.relative.y,0) * radius * zoom * .004
	update_camera()

func keyboard(event: InputEventKey) -> void:
	if search.has_focus() or notes.has_focus():
		if event.keycode == KEY_ESCAPE:
			search.release_focus()
			notes.release_focus()
		return
	if event.keycode == KEY_LEFT: navigate(-1)
	elif event.keycode == KEY_RIGHT: navigate(1)
	elif event.keycode == KEY_SPACE: toggle()
	elif event.keycode == KEY_R: reset_view()
	elif event.keycode == KEY_P: proportion_view()
	elif event.keycode == KEY_F: feet_view()
	elif event.keycode == KEY_W: review_scope(8)
	elif event.keycode == KEY_L: review_scope(9)
	elif event.keycode == KEY_H: review_scope(6)
	elif event.keycode == KEY_A: review_scope(2)
	elif event.keycode == KEY_C: chest_view()
	elif event.keycode == KEY_U: detail_view(true)
	elif event.keycode == KEY_S: profile_view()
	elif event.keycode == KEY_D: detail_view()
	elif event.keycode == KEY_B: swap_pass()
	elif event.keycode == KEY_COMMA: scrub(maxf(0.,track.value - 1./30.))
	elif event.keycode == KEY_PERIOD: scrub(minf(track.max_value,track.value + 1./30.))
	elif event.keycode >= KEY_1 and event.keycode <= KEY_7: play(event.keycode-KEY_1)
	else: return
	root.set_input_as_handled()
