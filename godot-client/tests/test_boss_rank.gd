extends SceneTree
const LABELS := preload("res://src/ui/world_label_style.gd")
const TIERS := preload("res://src/state/item_instance_tiers.gd")
var failures := 0

class MarkerHost extends Control:
	var actor_nodes := {}

class NativeRouteActor extends ReplicatedActor3D:
	var native_updates := 0
	func _apply_server_state_native(_dto: Dictionary, _adapter: CoordinateAdapter, _teleport := false) -> void:
		native_updates += 1

func _init() -> void: run.call_deferred()
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func packet(rank: int, title := "Rabbit") -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(17)
	bytes.encode_u16(0, 7)
	bytes[10] = 18
	bytes.encode_u16(12, 50)
	bytes.encode_u16(14, 50)
	bytes[16] = 5
	bytes.append_array(title.to_ascii_buffer())
	bytes.append(0)
	if rank >= 0:
		bytes.append_array(PackedByteArray([0, 128, 82, 75, 1, rank]))
	return bytes
func check_markers() -> void:
	root.size = Vector2i(1280, 720)
	var app := root.get_node("AppState")
	var host := MarkerHost.new()
	root.add_child(host)
	host.size = Vector2(640, 360)
	var probe: Control = load("res://tests/fixtures/combat_marker_probe.gd").new()
	host.add_child(probe)
	var camera := Camera3D.new()
	host.add_child(camera)
	camera.position.z = 10
	var rabbit := ReplicatedActor3D.new()
	host.add_child(rabbit)
	host.actor_nodes[7] = rabbit
	var messages := EloriaProtocol.ServerMessage
	app._on_packet(messages.ADD_NEW_ACTOR, packet(1, "Miniboss Rabbit"))
	rabbit.configure(app.actors[7], CoordinateAdapter.new({}), {}, {})
	rabbit.position = Vector3.ZERO
	probe.setup(host)
	var pixels := MapObject3D.screen_pixels_per_unit(camera)
	check(probe.is_processing(), "Blue marker is active even outside combat")
	probe._draw_actor_markers(7, camera, pixels, host, root.size)
	check(probe.marks.size() == 1 and probe.marks[0][1] == 8 and probe.marks[0][2] == TIERS.color("magic"),
		"Blue creature has a four-point sparkle")
	probe.marks.clear()
	app._on_packet(messages.ADD_NEW_ACTOR, packet(1, "Rare Rabbit"))
	app.creature_attackers[7] = true
	probe._draw_actor_markers(7, camera, pixels, host, root.size)
	var panel := rabbit.overhead_target_rect(camera, pixels)
	var scale := host.size.x / root.size.x
	check(probe.marks.size() == 2 and probe.marks[0][0].x < panel.position.x * scale
		and probe.marks[1][0].x > panel.end.x * scale and probe.marks[1][1] == 10
		and probe.marks[1][2] == TIERS.color("rare"), "Attacker diamond left and rare star right")
	probe.marks.clear()
	app.actors[7].health = 0
	probe._draw_actor_markers(7, camera, pixels, host, root.size)
	check(probe.marks.is_empty(), "Defeated creatures have neither marker")
	app._on_packet(messages.ADD_NEW_ACTOR, packet(0))
	check(app.ranked_creatures.is_empty(), "An ordinary respawn clears the rank")
	app._on_packet(messages.ADD_NEW_ACTOR, packet(1))
	app._on_packet(messages.REMOVE_ACTOR, PackedByteArray([7, 0]))
	check(not probe._has_markers(), "Removing the actor clears both markers")
	app._on_packet(messages.ADD_NEW_ACTOR, packet(1))
	app._on_packet(messages.KILL_ALL_ACTORS, PackedByteArray())
	check(not probe._has_markers(), "Clearing the map also clears rank markers")
	host.free()

func check_health(actor: ReplicatedActor3D, banner: OverheadBanner, expected: Color, message: String) -> void:
	var fill := actor.get_node("HealthBarFill").mesh as QuadMesh
	var numbers := actor.get_node("HealthNumbers") as Label3D
	var model_numbers := banner.part(&"HealthNumbers")
	check((fill.material as StandardMaterial3D).albedo_color.is_equal_approx(expected)
		and numbers.modulate.is_equal_approx(expected)
		and banner.part(&"HealthBarFill").colour.is_equal_approx(expected)
		and model_numbers.colour.is_equal_approx(expected)
		and numbers.outline_size == model_numbers.outline_size * LABELS.RASTER_SCALE, message)

func check_insight() -> void:
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	var banner := OverheadBanner.new()
	var adapter := CoordinateAdapter.new({})
	var dto := EloriaProtocol.decode_actor(packet(0, "Moonshadow Lynx"), false)
	dto.name_colour = ReplicatedActor3D.INVASION_NAME_COLOUR
	dto.combat_rating = 225
	actor.configure(dto, adapter, {}, {}, {}, false)
	banner.set_name_info(LABELS.name_info(dto))
	actor.set_health_visible(true)
	banner.set_health_visible(true)
	actor.apply_vitals(25, 50)
	banner.set_vitals(25, 50)
	var red := EloriaProtocol.el_text_colour(14)
	var plate := actor.get_node("Nameplate") as Label3D
	var backing := actor.get_node("OverheadBackground").mesh as QuadMesh
	var width := backing.size.x
	check(plate.modulate == red and plate.outline_size == LABELS.RASTER_SCALE
		and plate.offset.x == 0 and not actor.has_node("StrengthBadge")
		and banner.part(&"StrengthBadge").is_empty(), "red without Insight reserves no badge space")
	check_health(actor, banner, Color("ff921a"), "encounters show strength by default without Insight")
	actor.set_health_by_strength(false)
	banner.set_health_by_strength(false)
	check_health(actor, banner, Color(1, 0.8, 0), "damage mode uses remaining health on encounters")
	actor.set_insight_active(true)
	banner.set_insight_active(true)
	check_health(actor, banner, Color(1, 0.8, 0), "Insight leaves the chosen damage colours in place")
	actor.set_health_by_strength(true)
	banner.set_health_by_strength(true)
	check_health(actor, banner, Color("ff921a"), "switching modes repaints both paths without an HP update")
	var badge := actor.get_node("StrengthBadge") as MeshInstance3D
	var quad := badge.mesh as QuadMesh
	var mat := quad.material as StandardMaterial3D
	check(badge.visible and backing.size.x > width and plate.offset.x > 0
		and quad.center_offset.x < 0, "Insight fits a left-hand shield inside the backing")
	var colours := ["30ff91", "1eefff", "fffc12", "ff921a", "ff4d59"]
	var seen := []
	for i in 5:
		dto.combat_rating = [44, 45, 90, 150, 240][i]
		actor.apply_server_state(dto, adapter)
		banner.set_name_info(LABELS.name_info(dto))
		banner.build_now()
		var part := banner.part(&"StrengthBadge")
		check(plate.modulate == red and banner.part(&"Nameplate").colour == red
			and part.visible and part.texture == mat.albedo_texture
			and mat.albedo_texture == LABELS.Strength.badge(i) and not seen.has(part.texture)
			and &"StrengthBadge" in banner.op_sources(&"Block")
			and is_equal_approx(part.offset.x, quad.center_offset.x / actor.OVERHEAD_PIXEL),
			"both renderers keep encounter names red for tier %d" % i)
		check_health(actor, banner, Color(colours[i]), "Insight health tier %d" % i)
		seen.append(part.texture)
	actor.set_overhead_fade(0.5)
	banner.set_fade(0.5)
	check_health(actor, banner, Color(Color("ff4d59"), 0.5), "tier colours respect distance fade")
	check(mat.albedo_color.a == 0.5, "badge follows distance fade")
	actor.set_overhead_crowded(true)
	check(not badge.visible, "crowding hides the badge")
	actor.set_overhead_crowded(false)
	actor.set_banner_parts({"names": false})
	check(not badge.visible, "names toggle hides the badge")
	actor.set_banner_parts({})
	actor.apply_vitals(0, 50)
	check(not badge.visible, "death hides the badge")
	actor.apply_vitals(50, 50)
	banner.set_vitals(50, 50)
	check(badge.visible, "revival restores the badge")
	actor.set_drawn(false)
	actor.set_insight_active(false)
	actor.set_drawn(true)
	banner.set_insight_active(false)
	check_health(actor, banner, Color(Color("ff4d59"), 0.5), "Insight expiry preserves the tier colour and fade")
	check(not actor.has_node("StrengthBadge") and banner.part(&"StrengthBadge").is_empty()
		and backing.size.x == width and plate.offset.x == 0, "expiry out of range restores the unbadged layout")
	actor.set_overhead_fade(1.0)
	banner.set_fade(1.0)
	dto.name_colour = 0
	for i in 5:
		dto.combat_rating = [6, 45, 90, 150, 240][i]
		actor.apply_server_state(dto, adapter)
		banner.set_name_info(LABELS.name_info(dto))
		check(plate.modulate == Color.YELLOW and banner.part(&"Nameplate").colour == Color.YELLOW
			and LABELS.strength_badge(dto, true) == null, "native names remain yellow for tier %d" % i)
		check_health(actor, banner, Color(colours[i]), "native health tier %d without Insight" % i)
	actor.apply_vitals(5, 50)
	banner.set_vitals(5, 50)
	check_health(actor, banner, Color("ff4d59"), "damage leaves the wild strength tint unchanged")
	actor.set_health_by_strength(false)
	banner.set_health_by_strength(false)
	check_health(actor, banner, Color(1, 0.16, 0), "damage mode applies to wild creatures too")
	dto.name_colour = 14
	actor.apply_server_state(dto, adapter)
	banner.set_name_info(LABELS.name_info(dto))
	check_health(actor, banner, Color(1, 0.16, 0), "event marker preserves damage mode")
	actor.set_health_by_strength(true)
	banner.set_health_by_strength(true)
	check_health(actor, banner, Color("ff4d59"), "encounter strength is visible without Insight")
	actor.set_insight_active(true)
	dto.erase("combat_rating")
	actor.apply_server_state(dto, adapter)
	banner.set_name_info(LABELS.name_info(dto))
	check_health(actor, banner, Color(1, 0.16, 0), "missing rating falls back to remaining HP")
	check(not actor.has_node("StrengthBadge"), "no guessed tier for an unrated encounter")
	actor.free()

func run() -> void:
	check_insight()
	check_markers()
	for rank: int in [0, 1, 2, 3]:
		var dto := EloriaProtocol.decode_actor(packet(rank), false)
		check(dto.boss_rank == (rank if rank in [1, 2] else 0), "only supported explicit ranks are recognized")
		check(dto.scale == 1.0 and dto.name == "Rabbit", "rank preserves legacy actor fields")
	check(EloriaProtocol.decode_actor(packet(-1), false).boss_rank == 0, "legacy packet is ordinary")
	var truncated := packet(2)
	truncated.resize(truncated.size() - 1)
	check(EloriaProtocol.decode_actor(truncated, false).boss_rank == 0, "partial trailer is ignored")
	var actor := ReplicatedActor3D.new()
	root.add_child(actor)
	actor.configure(EloriaProtocol.decode_actor(packet(2), false), CoordinateAdapter.new({}), {}, {})
	check(not actor.has_node("BossRank"), "boss has no overhead badge")
	actor.set_overhead_crowded(true)
	actor.set_boss_rank(1)
	check(actor._boss_rank == 1 and not actor.has_node("BossRank"), "miniboss updates rank without a badge")
	# The wire rank stays at one between consecutive miniboss and rare lives.
	var dto := EloriaProtocol.decode_actor(packet(1), false)
	dto.actor_type = 685
	dto.name = "Rare Rabbit"
	for fields: Dictionary in [{"kind": 2}, {"kind": 0}, {"boss_rank": 0}, {"boss_rank": 2}]:
		var other := dto.merged(fields, true)
		check(not LABELS.is_rare_spawn(other) and LABELS.nameplate_text(other) == dto.name,
			"only rank-one creatures carry a reserved prefix")
	actor.apply_server_state(dto, CoordinateAdapter.new({}))
	check(actor._rare_spawn and not actor.has_node("BossRank"),
		"rare sighting has no text badge when crowded")
	check(actor._nameplate.text == "Rabbit" and dto.name == "Rare Rabbit" and
		LABELS.rank_colour(actor._boss_rank, actor._rare_spawn) == TIERS.color("rare"),
		"rare wildlife keeps the species name and gold colour")
	dto.name = "Miniboss Rabbit"
	actor.apply_server_state(dto, CoordinateAdapter.new({}))
	check(actor._nameplate.text == "Rabbit" and not actor._rare_spawn and not actor.has_node("BossRank"),
		"same-rank swap clears the rare state without adding a badge")
	dto.actor_type = 889
	dto.name = "Rare Briar Archer"
	actor.apply_server_state(dto, CoordinateAdapter.new({}))
	check(actor._nameplate.text == "Briar Archer" and dto.name == "Rare Briar Archer",
		"the nameplate omits the rank without changing the wire name")
	check(actor._rare_spawn and not actor.has_node("BossRank"), "Frontier rare has no text badge")
	dto.combat_rating = 190
	actor.apply_server_state(dto, CoordinateAdapter.new({}))
	check(actor._nameplate.text == "Briar Archer" and actor._nameplate.modulate == Color.YELLOW and
		OverheadBanner.name_colour(OverheadBanner.name_info(dto)) == actor._nameplate.modulate and
		OverheadBanner.name_info(dto).name == actor._nameplate.text and not actor.has_node("BossRank"),
		"both nameplate paths keep the plain yellow name without a rare badge")
	for rating: int in [6, 45, 90, 150, 240]:
		dto.combat_rating = rating
		actor.apply_server_state(dto, CoordinateAdapter.new({}))
		var tint: Color = LABELS.Strength.COLOURS[LABELS.Strength.tier(rating)]
		check(actor._health_label.modulate == tint and actor._nameplate.modulate == Color.YELLOW
			and actor._nameplate.text == "Briar Archer",
			"changing only strength refreshes the HP tint for rating %d" % rating)
	dto.erase("combat_rating")
	dto.name = "Elite Briar Archer"
	actor.apply_server_state(dto, CoordinateAdapter.new({}))
	check(actor._nameplate.text == "Briar Archer" and not actor.has_node("BossRank"),
		"elite prefix stays off the nameplate without a miniboss badge")
	actor.set_boss_rank(1, true)
	actor.set_boss_rank(2)
	actor.set_overhead_crowded(false)
	check(not actor.has_node("BossRank"), "visibility refresh keeps the boss badge-free")
	actor.set_boss_rank(0)
	check(not actor.has_node("BossRank"), "rank removal leaves no badge")
	actor.free()
	# A native presentation owner returns before the ordinary DTO sink. Rank
	# must update at the shared boundary, without requiring a native DLL.
	var previous_remote := RemotePresentation._current
	var remote := RemotePresentation.new()
	remote._ready_native = true
	RemotePresentation._current = weakref(remote)
	var native_actor := NativeRouteActor.new()
	root.add_child(native_actor)
	native_actor.actor_id = 7
	native_actor._remote_enrollment_ready = true
	for rank: int in [2, 1, 0]:
		native_actor.apply_server_state(EloriaProtocol.decode_actor(packet(rank), false), CoordinateAdapter.new({}))
		check(native_actor._boss_rank == rank, "native DTO early-return preserves rank update")
	check(native_actor.native_updates == 3, "rank bridge retains native-owned DTO routing")
	RemotePresentation._current = previous_remote
	native_actor.free()
	remote.free()
	await process_frame
	print("boss rank failures=", failures)
	quit(failures)
