class_name MapObject3D
extends StaticBody3D
const Heraldry := preload("res://src/world/look/region_heraldry.gd")
const WORLD_LABEL_STYLE := preload("res://src/ui/world_label_style.gd")
const TextColors := preload("res://src/ui/text_colors.gd")
const STORAGE_GLOW_SHADER := preload("res://src/world/storage_glow.gdshader")
const EntranceLight := preload("res://src/world/look/entrance_light.gd")
const DOOR_ARCH_SHADER := preload("res://src/world/door_arch.gdshader")
const SPELL_MATERIALS := preload("res://src/world/spell_visual_material.gd")
const HARVEST_GLINT := preload("res://src/world/harvest_glint.gd")
## A clickable world object: a harvest node or an interactive.
##
## The world package renders the surrounding scenery as ordinary map geometry,
## and the client has no way to tell which mesh is a resource - the legacy
## client tried to match object basenames against a lowercase harvestable list
## and matched nothing, because the packs wrote relative paths. So the server
## states which object ids exist and where they are, and this places the object
## at each one rather than guessing from the scene.
##
## What stands on the tile is the thing itself: the reed bed, the ore seam, the
## notice board, the well. Both were a plain unshaded ring before, green for a
## harvest node and blue for an interactive, which said "this is clickable" and
## nothing else - a plaza of service points and a hillside of ore read as the
## same row of circles. The models are authored per resource and per role in
## `data/world/objects.json`; the ring survives only as the fallback for an
## object the registry does not describe, and as the mark on a node the player
## is currently harvesting.
##
## The map cameras keep their coloured discs for interactives. A whole map at
## once is too small a scale for a prop to read at, and the legend names the
## colours. Harvest nodes have no map marker at all (owner 2026-11-14, with the
## harvest coverage pass): as in Eternal Lands, harvestables are found by looking
## at the world, not by reading the map.
##
## A continent-v2 package may present its harvest nodes (the harvest
## presentation, owner-approved 2026-10-14; `presentation`): a node is then a
## whole natural unit - a crop-row segment at the row's exact yaw, picked over
## its footprint, one of its label's model variants - or promoted scenery, a
## kit tree already standing in its chunk whose mesh is bound as its pick
## (`bind_placement`).

const PICK_LAYER := 32
## The disc's radius in metres. The full map frames 1600 metres at once, so
## a disc sized for the world is a pixel there; this is sized for the map.
const MAP_MARKER_RADIUS := 7.0
## Harvest nodes and interactives are told apart on the map by colour rather
## than by a label the player has to read before every click. The legend in the
## full map's sidebar names both.
const HARVEST_COLOUR := Color(0.42, 0.86, 0.44)
const INTERACTIVE_COLOUR := Color(0.95, 0.62, 0.24)
const ACTIVE_COLOUR := Color(1.0, 0.86, 0.36)
## A waygate and a way off the map, the two the legend has always named and
## neither map drew: the cyan P and the red X, in the legend's own colours.
## Both are drawn as glyphs by the map overlays rather than as discs, so
## they read as what they are at any zoom.
const PORTAL_COLOUR := Color("58e1ff")
const EXIT_COLOUR := Color("ff4747")
const PORTAL_GLYPH := "P"
const ASCEND_GLYPH := "↑"
const DESCEND_GLYPH := "↓"
const EXIT_GLYPH := "X"
const STORAGE_COLOUR := Color("d6bb7a")
## The camera can orbit 90 m from the player; nearby storage still draws there.
const STORAGE_WORLD_RANGE := 120.0
## Draw after transparent paving, whose distance sort changes as we approach.
const STORAGE_EFFECT_PRIORITY := 2
## Decorative plaza paving sits above the navigation mesh (6.5 cm in Landfall).
## Leave room for it while preserving the halo's normal scene occlusion.
const STORAGE_GLOW_CLEARANCE := 0.12
const GAMEPLAY_LAYER := 2
## The waygate texts the continent tool writes name where the gate leads in
## these words, and a boat's text where it sails; the label beside the P on the
## full map is that name (the rest of its sentence).
const PORTAL_DESTINATION_PHRASE := "Beyond it lies "
const BOAT_DESTINATION_PHRASE := "Bound for "
## An underground passage's end names the section it leads into in these words
## (underground.py): "A way leads on into <section>. <danger>."
const PASSAGE_DESTINATION_PHRASE := "A way leads on into "
## The ring drawn under a node while the player is harvesting it, and under any
## object the registry could not place a model for.
const RING_INNER_RADIUS := 0.62
const RING_OUTER_RADIUS := 0.78
const RING_MARGIN := 0.10
const RING_SEGMENT_METRES := 0.16
## Door names appear only on hover, including in a crowded street.
## A building door's label never draws beyond this distance from the camera,
## even when its pick surface is visible from across the town.
const BUILDING_LABEL_RANGE := 45.0
## An interior's way out names itself at its door - the record's `exitOffset`,
## where the door stands in the wall - at the door's lintel
## (EXIT_LABEL_HEIGHT), under the pointer. A camera-side label once sat under
## the bottom HUD bar (review 2026-10-27, market-a-game); lifted 1.4 m above a
## 3 m wall over the exit tile it looked ~3.7 m farther off than its door at
## the town's -50 degree pitch and floated over the room (magic_shop, smithy,
## clerk_house, weaver_house). A label that would still fall under the HUD
## bar is lifted in screen space only (`keep_label_above`, Main), so it never
## leaves its door in the world.
## A building door whose facade faces away from the default camera (north) is
## never seen from the street side of the play view: the camera looks over the
## house's faded roof at the back of the door wall (buildings review
## 2026-11-27, Mara's Capes, Calloway's Books, the temple). Such a door draws
## a door-shaped outline at the painted door, through the house, out to
## BUILDING_LABEL_RANGE. A signed shop lights this outline only on hover.
const DOOR_ARCH_SIZE := Vector2(1.6, 2.5)
const EXIT_LABEL_HEIGHT := 2.3
## The gap a label lifted clear of the bottom HUD bar keeps above it, in the
## 3D viewport's pixels.
const LABEL_HUD_MARGIN := 6.0

var object_id: int = -1
var kind: int = 0
var server_tile: Vector2i = Vector2i.ZERO
var label: String = ""
var detail: String = ""
var model_id: String = ""
## Set by map presentation when a server-owned departure is available.
var departure_available := false
## The ring as built, before any ground was laid under it. Kept so an object
## re-draped after a map's walk surface arrives is shaped by the ground it
## stands on rather than by whatever it was draped over before.
var _ring_flat: Mesh = null
var _storage_glow: MeshInstance3D
var _storage_glow_flat: Mesh
var _storage_sparks: GPUParticles3D
## True when the registry hands this object's art to the map package rather
## than standing a model on it; see `interactives.mapAuthored`.
var _map_authored: bool = false
## How the map's own package presents this object, scoped to that map by the
## caller (object ids repeat across maps): the harvest presentation of a
## continent-v2 package's `harvestables` entry (eloria-assets/.../
## harvest_presentation.py: `variant`, `yaw` in degrees, `footprint` [length,
## width] metres, `grouping`, `bind` {node, chunk, height}), and a lantern
## map's authored pick (`pick` {height, radius}). Empty for every package
## published before the harvest presentation, which keeps the random yaw and
## scale, one model per label, the 0.9 m pick and one map mark per node.
##
## A wall node (the underground's veins, pass 2: `placement` "wall") stands its
## label's loose mineral (objects.json `harvestables.wallVariants[label]`,
## picked by `variant`) set into the rock face: `yaw` turns its +Z out of the
## rock and `inset` (metres) moves it from the tile's centre back along that
## facing to the face (tools/prepare_underground_scenery.py writes both from
## build_underground.vein_faces). Its pick and name go with it.
var presentation: Dictionary = {}
## The harvest grouping this node belongs to, or "".
var grouping: String = ""
## True when the maps mark this node's grouping instead of the node: it then
## has no map marker of its own.
var grouped := false
## Promoted scenery: the name of the placed kit node in the map's own chunk
## whose mesh is this node's art (`presentation.bind.node`), or "". Nothing is
## stood on the tile; `bind_pick_model` makes the placed mesh clickable once
## its chunk is resident.
var bound_node_name: String = ""
var scenery: Dictionary = {}
## The yaw the model stands at (the package's, or the seeded random one), so
## a footprint's pick box turns with it.
var _model_yaw := 0.0
## Where the model stands relative to the tile's centre: zero, except for a wall
## node, whose model is set back into the rock face (`presentation.inset`).
var _model_offset := Vector3.ZERO
var _bound_body: WeakRef = null
## The building's street door on its exterior tile. Hover to see the name.
var building_door := false
## The same door object on the interior's exit tile (one object id serves both
## ends): named by the record's `exitLabel` under the same rule.
var building_exit := false
## An authored cave mouth on its exterior tile uses the same approach as a door.
var cave_entrance := false
var _entrance_light: MeshInstance3D
## The name a building door or exit gives itself (the record's `label` or
## `exitLabel`), without the "Click to enter" line.
var door_label := ""
## Where the door's own label stands relative to the tile's centre: the
## painted door on the facade (`modelOffset`), or the tile.
var _door_point := Vector3.ZERO
## A way on inside an interior map: a passage end (objects.json
## `passage: true`), and its record's label: the end's own for the town's
## stairs ("Upstairs: the guest rooms"), the section it leads into for a cave
## passage (retarget_underground.py). Empty for every other object.
var _passage_end := false
var _passage_label := ""
## A stair end's drawn stair relative to the tile's centre (its record's
## `modelOffset`): the pick reaches from the tile to the stair, as a door's
## does to its painted door.
var _stair_point := Vector3.ZERO
## A lore object inside an interior (objects.json `pickOnly`, ids
## 59251-59299): the prop it describes already stands in the room's scenery,
## so the record is only a click target centred on that prop (`modelOffset`)
## with no ring, no model and no map mark, named under the pointer.
var pick_only := false
var object_label := ""
## Where a building door's, an exit's or a lore object's own label stands,
## relative to the tile's centre.
var _label_point := Vector3.ZERO
var _hover_title: Label3D
var sailing: Dictionary
var trade := ""
var shop_host := &""
var _shop_arch: MeshInstance3D
var _sign_fade := 0.
var _sign_finishes: Dictionary = {}
var _boat_flag: Node3D
# The tutorial boat owns its mast and can depart without this object.
var _rescue_flag: Node3D

## The smallest side a footprint pick box is given, so a thin hedge or a kelp
## strand is still a target a player can hit.
const FOOTPRINT_PICK_MINIMUM := 0.6

## Seating (map polish, owner-approved 2026-11-16). A node stands on its tile's
## centre, at the walk surface's height there; its model used to stand level at
## that height, so on a slope the downhill rim of a low mat or cap hung in the
## air (210 of the 17 Landfall maps' 779 Mushroom and Lotus nodes by more than
## the model is tall) and the uphill rim sank. `_seat_model` samples the walk
## surface under the model's footprint (its centre and SEAT_RIM_SAMPLES points
## on an ellipse at SEAT_RIM_SHARE of its bounds) and seats the model on it:
## a low model (up to SEAT_LOW_MODEL_HEIGHT tall: a cap, a pad, a mat, a strand,
## a pan) is tilted to the plane fitted through the samples (at most
## SEAT_MAX_TILT_DEGREES) and lowered until no sample floats; a taller one
## (a bush, a reed clump, a boulder) stays upright and is lowered onto the
## lowest sample, rooted in the uphill side. The drop is clamped
## (SEAT_LOW_MAX_DROP; SEAT_UPRIGHT_DROP_SHARE of a taller model's height, at
## most SEAT_UPRIGHT_MAX_DROP) and a sample more than SEAT_OUTLIER_METRES from
## the samples' median (a ledge's foot, a deck) is ignored. Only the model
## moves: the node, its served tile and its pick stay where the server put
## them (the pick box follows the model down by the same few centimetres).
const SEAT_RIM_SAMPLES := 8
const SEAT_RIM_SHARE := 0.85
## How far the model's base is let into the lowest sample, so no hairline of
## light shows under it.
const SEAT_EMBED := 0.01
const SEAT_LOW_MODEL_HEIGHT := 0.55
const SEAT_MAX_TILT_DEGREES := 25.0
## A grade below this is level: the model keeps its rest basis exactly.
const SEAT_LEVEL_GRADE := 0.02
const SEAT_LOW_MAX_DROP := 0.15
## A low model sinks into the ground under it at most this share of its height
## (and at least SEAT_LOW_MIN_SINK may always sink).
const SEAT_LOW_SINK_SHARE := 0.4
const SEAT_LOW_MIN_SINK := 0.05
const SEAT_UPRIGHT_MAX_DROP := 0.35
const SEAT_UPRIGHT_DROP_SHARE := 0.35
## A node in a dip is lifted at most this far.
const SEAT_MAX_RAISE := 0.08
const SEAT_OUTLIER_METRES := 0.8
## The seat's rays run this far above and below the node's own height.
const SEAT_RAY_METRES := 1.5
## A seat ray that missed is moved this far and asked again (GroundDrape's
## heightfield-seam nudge).
const SEAT_SEAM_NUDGE := 0.0001
## The last seat: {offset, slope, tilt_degrees, floating, sunk, samples, low}
## (see `seat_for`), or {} before the model was seated.
var seat: Dictionary = {}
## The model's transform as built (yaw, scale, a wall node's inset), which a
## seat starts from, and its bounds in its own space.
var _model_rest := Transform3D.IDENTITY
var _model_bounds := AABB()
var _has_model_rest := false
var _pick_rest_y := NAN
## The node height the current seat was worked out at, NAN when it must be
## worked out again (never seated, or a sample found no ground).
var _seated_at := NAN

## `catalog` is `data/world/objects.json`, whole. It has no default: this took
## a release standing every node in the world on a bare ring because the one
## caller left the argument off and an empty registry is a legal one.
## `map_presentation` is this object's entry in its map's presentation (see
## `presentation`); empty when the map's package states none.
func configure(dto: Dictionary, adapter: CoordinateAdapter,
		catalog: Dictionary, authored_presentation: bool = false,
		map_presentation: Dictionary = {}, region: String = "") -> void:
	object_id = int(dto.get("object_id", -1))
	kind = int(dto.get("kind", 0))
	server_tile = Vector2i(int(dto.get("x", 0)), int(dto.get("y", 0)))
	label = str(dto.get("label", ""))
	detail = str(dto.get("detail", ""))
	name = "MapObject_%d" % object_id
	collision_layer = PICK_LAYER
	collision_mask = 0
	position = adapter.tile_center(server_tile.x, server_tile.y)
	_map_authored = authored_presentation
	presentation = map_presentation.duplicate(true)
	if dto.has("scenery"):
		refresh_scenery(dto)
		presentation["bind"] = {"chunk": scenery.chunk, "node": scenery.node,
			"height": 1.9 if scenery.action == "cut" else 1.2}
	grouping = str(presentation.get("grouping", ""))
	grouped = bool(presentation.get("grouped", false)) and not grouping.is_empty()
	_build_visual(catalog, region)
	_dress_frontage(region)

func refresh_scenery(dto: Dictionary) -> void:
	scenery = dto.scenery
	detail = str(dto.detail)
	if is_instance_valid(_hover_title):
		_hover_title.text = detail

func is_boarding_point() -> bool:
	return not sailing.is_empty() or departure_available

func _passage_title(text: String) -> void:
	var title := Label3D.new()
	title.name = "PassageLabel"
	title.text = text
	title.position.y = 2.7
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.fixed_size = true
	WORLD_LABEL_STYLE.apply(title, 15, .0012953, 5)
	TextColors.bind_property(title, "world_entrance", "modulate")
	title.no_depth_test = true
	title.layers = WORLD_LABEL_STYLE.RENDER_LAYER
	title.visibility_range_end = 100.
	_add_hover_title(title)

func _dress_frontage(region: String) -> void:
	if region.is_empty() or is_harvestable() or not is_portal():
		return
	if building_door:
		if region == "landfall" and object_id == Heraldry.WATCH_HOUSE_DOOR and _hover_title != null:
			door_label += " · " + Heraldry.CONTRACTS_LABEL
			_hover_title.text = door_label + "\nSpeak to Batu Ensh inside"
			var sign := Label3D.new()
			sign.name = "ContractsSign"
			sign.text = "!  " + Heraldry.CONTRACTS_LABEL
			sign.position = _hover_title.position
			sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			sign.fixed_size = true
			WORLD_LABEL_STYLE.apply(sign, 15, .0012953, 5)
			sign.modulate = Color("ffda76")
			sign.layers = WORLD_LABEL_STYLE.RENDER_LAYER
			sign.visibility_range_end = 30.0
			add_child(sign)
			_hover_title.visibility_changed.connect(func() -> void: sign.visible = not _hover_title.visible)
		var shop := Heraldry.shop(region, object_id, _door_point)
		if not shop.is_empty():
			trade = shop.trade
			shop_host = shop.host
			# A rear outline through a faded building can cover the avatar or
			# float in the road. Show it only to identify a targeted shop.
			_shop_arch = get_node_or_null("DoorArch") as MeshInstance3D
			if _shop_arch != null:
				# Fit the shader's 1.24 x 2.17 m arch to the opening. The
				# bracket angles out from the wall and has its own yaw.
				var opening: Vector2 = Heraldry.REAR_OPENINGS.get(object_id, Vector2(0., 2.17))
				_shop_arch.rotation_degrees.y = shop.facade_yaw
				_shop_arch.scale = Vector3(1.10, (opening.y - opening.x) / 2.17, 1.)
				_shop_arch.position = _door_point + Vector3.UP * (opening.x + DOOR_ARCH_SIZE.y * _shop_arch.scale.y * .5)
				_shop_arch.hide()
			var bracket := Heraldry.signboard(region, trade)
			bracket.position = shop.at
			bracket.rotation_degrees.y = shop.yaw
			add_child(bracket)
			# Only the hanging cloth extends the pick. The open space under
			# it remains available to walkers on the pavement.
			var pick := CollisionShape3D.new()
			pick.name = "SignPick"
			var box := BoxShape3D.new()
			box.size = Vector3(.39, 1.95, 1.5) * bracket.scale
			pick.shape = box
			pick.transform = bracket.transform.translated_local(Vector3(.078, -1.12, 1.17)).orthonormalized()
			add_child(pick)
			return
	sailing = Heraldry.sailing(region, object_id, server_tile)
	if sailing.is_empty():
		return
	bound_node_name = sailing.node
	presentation["bind"] = {"chunk": sailing.chunk, "node": bound_node_name}
	_passage_title("Boat to %s\nClick to board" % sailing.destination)

## A projecting sign belongs to the shop even when the camera obscures it.
## The door stays usable. Only the cloth's own pick shape disappears.
func set_sign_fade(amount: float) -> void:
	if amount == _sign_fade or trade.is_empty():
		return
	_sign_fade = amount
	var board := get_node("TradeSign") as Node3D
	board.visible = amount < 1.
	(get_node("SignPick") as CollisionShape3D).disabled = amount >= .5
	if _sign_finishes.is_empty():
		# The fittings and embroidered materials are shared between shops.
		# Keep private copies for the duration of this door's life.
		for piece: MeshInstance3D in board.get_children():
			var faded := LookFade.dither_copy(piece.material_override)
			if faded != null:
				faded.set_shader_parameter(LookFade.WHOLE_PARAMETER, 1.)
				_sign_finishes[piece] = [piece.material_override, faded]
	for piece: MeshInstance3D in _sign_finishes:
		var finishes: Array = _sign_finishes[piece]
		piece.material_override = finishes[0] if amount == 0. else finishes[1]
		if amount > 0.:
			LookFade.write(finishes[1], 1. - amount, amount)


## The private rescue ferry has a state-dependent return point and a
## confirmation dialogue. Keep its invitation tied to the departure step.
func set_rescue_departure(ready_to_leave: bool, flag: Node3D = null) -> void:
	_rescue_flag = flag if ready_to_leave else null
	if departure_available == ready_to_leave:
		return
	departure_available = ready_to_leave
	if ready_to_leave and _hover_title == null:
		_passage_title("The boat you saved\nClick to board")
	if not ready_to_leave and _hover_title != null:
		_hover_title.hide()

func is_harvestable() -> bool:
	return kind == EloriaProtocol.MAP_OBJECT_HARVEST

## A harvest node set into a rock face (`presentation.placement` "wall").
func is_wall_placed() -> bool:
	return is_harvestable() and str(presentation.get("placement", "")) == "wall"

## A walk-on exit. The server changes maps on reaching the marked tile.
func is_exit() -> bool:
	return kind == EloriaProtocol.MAP_OBJECT_EXIT

## A waygate: the clickable object standing at a march.
func is_portal() -> bool:
	return not is_exit() and (label == "Portal" or model_id == "portal")

func is_storage() -> bool:
	return not is_harvestable() and not is_exit() and (label == "Storage" or model_id == "storage")

func offers_map_change() -> bool:
	return is_portal() or is_boarding_point()

## Bind authored scenery to this object's normal server action. Exact mesh
## shapes include thin sails without making the empty space around a boat
## clickable. Parenting to the model keeps the target on moving scenery.
func bind_pick_model(model: Node3D) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "MapObjectPickProxy"
	body.collision_layer = 0
	body.collision_mask = 0
	body.set_meta("map_object_target", weakref(self))
	model.add_child(body)
	if scenery.get("action", "") in ["cut", "pick"]:
		# Only the trunk should take clicks on tall trees. Give thin leaves a
		# small continuous target so a click between fronds works as well.
		var tree: bool = scenery.action == "cut"
		var target := CylinderShape3D.new()
		target.radius = .65 if tree else .55
		target.height = 2.6 if tree else .85
		var pick := CollisionShape3D.new()
		pick.shape = target
		body.add_child(pick)
		pick.position.y = target.height * .5
		tree_exiting.connect(body.queue_free)
		return body
	var meshes: Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for node: Node in meshes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null or not _drawn(mesh_instance):
			continue
		if Heraldry.fit_pennant_pick(body, mesh_instance):
			continue
		var shape := mesh_instance.mesh.create_trimesh_shape()
		if shape == null:
			continue
		shape.backface_collision = true
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		collision.global_transform = mesh_instance.global_transform
	# A refreshed server object must not leave an orphaned pick body behind.
	tree_exiting.connect(body.queue_free)
	return body

## A mesh the world draws: visible in the tree, or a member the loader's
## static batching hid because its MultiMesh draws it (WorldLoader.BATCH_META)
## - a grove of one kit olive tree is batched, and its trees are still there.
static func _drawn(mesh_instance: MeshInstance3D) -> bool:
	if mesh_instance.is_visible_in_tree():
		return true
	if not mesh_instance.has_meta(WorldLoader.BATCH_META):
		return false
	var parent := mesh_instance.get_parent() as Node3D
	return parent == null or parent.is_visible_in_tree()

## Promoted scenery: binds this node's pick to `model`, the placed kit node its
## package names (`bound_node_name`), and makes it clickable. Returns false
## when there is nothing to bind. Called again whenever the model's chunk
## comes back after being streamed out.
func bind_placement(model: Node3D) -> bool:
	if model == null or bound_node_name.is_empty():
		return false
	release_placement()
	if not sailing.is_empty():
		_boat_flag = Heraldry.flag(sailing)
		model.add_child(_boat_flag)
		tree_exiting.connect(_boat_flag.queue_free)
	var body := bind_pick_model(model)
	body.collision_layer = PICK_LAYER
	_bound_body = weakref(body)
	return body.get_child_count() > 0

## True while the placed kit node this node presents is bound and clickable.
func placement_bound() -> bool:
	if _bound_body == null:
		return false
	var body := _bound_body.get_ref() as StaticBody3D
	return is_instance_valid(body) and not body.is_queued_for_deletion()

## Lets go of the placed kit node, as its chunk streams out.
func release_placement() -> void:
	if is_instance_valid(_boat_flag):
		_boat_flag.hide()
		_boat_flag.queue_free()
	_boat_flag = null
	if not placement_bound():
		_bound_body = null
		return
	var body := _bound_body.get_ref() as StaticBody3D
	body.collision_layer = 0
	body.queue_free()
	_bound_body = null

static func from_pick_collider(collider: Variant) -> MapObject3D:
	if collider is MapObject3D:
		return collider as MapObject3D
	if collider is StaticBody3D:
		var target: Variant = collider.get_meta("map_object_target", null)
		if target is WeakRef:
			var object := target.get_ref() as MapObject3D
			if is_instance_valid(object) and not object.is_queued_for_deletion():
				return object
	return null

## Where this leads, as far as the server said: an exit is named for its
## destination, and a waygate's, a boat's or a cave passage's text names it in
## a fixed phrase; a building door and a town stair end are named by their
## objects.json records. Empty when none of these applies.
func destination() -> String:
	if not sailing.is_empty():
		return sailing.destination
	if is_exit():
		return label
	if is_portal():
		if not _descent_glyph().is_empty():
			return detail
		for phrase: String in [PORTAL_DESTINATION_PHRASE, BOAT_DESTINATION_PHRASE, PASSAGE_DESTINATION_PHRASE]:
			if detail.contains(phrase):
				return detail.get_slice(phrase, 1).get_slice(". ", 0).trim_suffix(".").strip_edges()
		# A building's door says what it is ("The Unlit Boat. Open to all."),
		# not where it leads in the gates' phrase: its record names it.
		if (building_door or building_exit) and not door_label.is_empty():
			return door_label
		# A town stair end's text is its own label ("Upstairs: the guest
		# rooms."), not the caves' phrase: its passage record names it, else
		# the text's first sentence. A cave passage end's text always holds
		# the phrase, so it is answered above, as it always was.
		if _passage_end and not detail.strip_edges().is_empty():
			if not _passage_label.is_empty():
				return _passage_label
			return detail.get_slice(". ", 0).trim_suffix(".").strip_edges()
	return ""

## A way on inside an interior: a passage end (a town stair or a cave
## passage).
func is_passage_end() -> bool:
	return _passage_end

## A passage end drawn as a stair beside its tile (its record's `modelOffset`:
## the town's stairs). Main walks the player to it first when it is out of
## reach, as to a building's door; a cave passage end is clicked as before.
func is_stair_end() -> bool:
	return _passage_end and _stair_point != Vector3.ZERO

## Only the interactive that won the action cursor pick can display a name.
## A title is hidden before it enters the tree, including after a map change.
func _add_hover_title(title: Label3D) -> void:
	title.visible = false
	_hover_title = title
	add_child(title)

func wants_label_focus() -> bool:
	if _hover_title == null:
		return false
	return _hover_title.name != &"PassageLabel" or offers_map_change()

func update_label_focus(hovered: bool, camera: Camera3D = null, hud: Array[Rect2] = []) -> void:
	if _hover_title == null:
		return
	_hover_title.visible = hovered and wants_label_focus()
	if _shop_arch != null:
		_shop_arch.visible = _hover_title.visible
	if not _hover_title.visible:
		return
	var cloth: MeshInstance3D
	var pennant := _rescue_flag if departure_available else _boat_flag
	if is_instance_valid(pennant) and pennant.is_inside_tree() and is_inside_tree():
		cloth = pennant.get_node("canvas_awning") as MeshInstance3D
		_hover_title.global_position = cloth.to_global(cloth.get_aabb().get_center()) + Vector3.UP * 1.5
	elif is_boarding_point():
		_hover_title.position = Vector3.UP * 2.7
		_hover_title.offset = Vector2.ZERO
	elif not trade.is_empty():
		if _sign_fade < .5:
			cloth = get_node("TradeSign/canvas_awning") as MeshInstance3D
		else:
			_hover_title.offset = Vector2.ZERO
	if cloth != null and camera != null and camera.is_inside_tree() and cloth.is_inside_tree():
		_clear_emblem(camera, cloth, hud)
	elif not scenery.is_empty() and camera != null and camera.is_inside_tree() and is_inside_tree():
		# Leave the harvest point itself visible when standing next to the plant.
		var point := camera.unproject_position(global_position + Vector3.UP * .6)
		_clear_hover_area(camera, Rect2(point, Vector2.ZERO).grow(10), hud)

## At street height the projecting sign can sit right in front of the door
## label. Keep its picture legible from either side of the street, and keep
## the destination above (or alongside) a ship's flag even at high zoom.
func _clear_emblem(camera: Camera3D, cloth: MeshInstance3D, hud: Array[Rect2]) -> void:
	var title := _hover_title
	var panel := cloth.get_aabb()
	var field := Rect2()
	for i in 8:
		var corner := cloth.to_global(panel.get_endpoint(i))
		if camera.is_position_behind(corner):
			title.offset = Vector2.ZERO
			return
		var point := camera.unproject_position(corner)
		field = Rect2(point, Vector2.ZERO) if i == 0 else field.expand(point)
	_clear_hover_area(camera, field, hud)

func _clear_hover_area(camera: Camera3D, field: Rect2, hud: Array[Rect2]) -> void:
	var title := _hover_title
	var factor := screen_pixels_per_unit(camera)
	if factor <= 0. or camera.is_position_behind(title.global_position):
		return
	var anchor := camera.unproject_position(title.global_position)
	var half := Vector2(label_half_width(title), label_half_height(title)) * factor
	var view := camera.get_viewport().get_visible_rect().size
	var margin := half + Vector2.ONE * LABEL_HUD_MARGIN
	var low := margin.min(view * .5)
	var high := view - low
	var centre := anchor.clamp(low, high)
	var avoid := field.grow_individual(margin.x, margin.y, margin.x, margin.y)
	if avoid.has_point(centre):
		var left := avoid.position.x
		var right := avoid.end.x
		# Centre a gathering label above its own placement. Beside it can
		# be the next rock in a row, which may not be harvestable.
		if (is_boarding_point() or not scenery.is_empty()) and avoid.position.y >= low.y:
			centre.y = avoid.position.y
		elif left >= low.x and (right > high.x or centre.x < field.get_center().x):
			centre.x = left
		elif right <= high.x:
			centre.x = right
		elif avoid.position.y >= low.y:
			centre.y = avoid.position.y
		else:
			centre.y = minf(avoid.end.y, high.y)
	if _over_hud(centre, margin, hud):
		centre = _free_side(centre, avoid, margin, low, high, hud)
	if is_boarding_point():
		# A tall mast can put the original anchor outside the camera's
		# frustum while the boat is still under the pointer. Label3D's
		# pixel offset alone cannot prevent that anchor from being culled.
		title.global_position = camera.project_position(centre, -camera.to_local(title.global_position).z)
		title.offset = Vector2.ZERO
	else:
		title.offset = (centre - anchor) * Vector2(1., -1.) / (factor * title.pixel_size)

static func _over_hud(point: Vector2, margin: Vector2, hud: Array[Rect2]) -> bool:
	var bounds := Rect2(point - margin, margin * 2.)
	for rect: Rect2 in hud:
		if rect.intersects(bounds):
			return true
	return false

## Try the four sides of the cloth and the edges of any overlapping
## panels. Keep the nearest clear spot, or the original placement if a
## crowded HUD leaves no room near the flag.
static func _free_side(centre: Vector2, avoid: Rect2, margin: Vector2,
		low: Vector2, high: Vector2, hud: Array[Rect2]) -> Vector2:
	var best := centre
	var distance := INF
	var obstacles: Array[Rect2] = [avoid]
	var bounds := Rect2(centre - margin, margin * 2.)
	for rect: Rect2 in hud:
		if rect.intersects(bounds):
			obstacles.append(rect.grow_individual(margin.x, margin.y, margin.x, margin.y))
	for edge: Rect2 in obstacles:
		for point: Vector2 in [Vector2(edge.position.x - 1., centre.y), Vector2(edge.end.x + 1., centre.y),
				Vector2(centre.x, edge.position.y - 1.), Vector2(centre.x, edge.end.y + 1.)]:
			if point != point.clamp(low, high) or avoid.has_point(point) or _over_hud(point, margin, hud):
				continue
			var d := avoid.get_center().distance_squared_to(point)
			if d < distance:
				best = point
				distance = d
	return best

## Keeps a named door clear of the player's banner. For interior exits, also
## keep the label clear of the bottom HUD. When the label would
## reach below `floor_y` (the top of the bottom HUD under the label's width,
## Main._label_floor_y of its `label_span`, in `camera`'s viewport pixels),
## it is lifted on screen just far enough (Label3D.offset, which a fixed-size
## billboard draws in screen space); its anchor stays at the door. Returns the
## lift in viewport pixels (0 for none).
func keep_label_above(camera: Camera3D, floor_y: float, banner := Rect2()) -> float:
	var title := get_node_or_null("EntranceLabel") as Label3D
	if title == null or not (building_exit or building_door):
		return 0.0
	var lift := 0.0
	var per_unit := 0.0
	if title.visible and camera != null and camera.is_inside_tree() and title.is_inside_tree() \
			and not camera.is_position_behind(title.global_position):
		per_unit = screen_pixels_per_unit(camera)
		var anchor := camera.unproject_position(title.global_position)
		var half := label_half_height(title) * per_unit
		var bottom := float(camera.get_viewport().get_visible_rect().size.y)
		if building_exit:
			lift = label_lift(anchor.y, half, floor_y, bottom)
		# Measure the unshifted anchor every time, so moving the label clear
		# of the banner cannot make it oscillate at the next refresh.
		if banner.has_area() and absf(anchor.y - lift - banner.get_center().y) < half + banner.size.y * 0.5:
			var width := label_half_width(title) * per_unit
			if anchor.x + width > banner.position.x and anchor.x - width < banner.end.x:
				var above := banner.position.y - LABEL_HUD_MARGIN - half
				if above >= half:
					lift = anchor.y - above
	var offset_y := lift / (per_unit * title.pixel_size) if lift > 0.0 and per_unit > 0.0 else 0.0
	if not is_equal_approx(title.offset.y, offset_y):
		title.offset.y = offset_y
	return lift

## The exit label's extent across `camera`'s screen, in its viewport's pixels:
## (left, right), its anchor plus and minus half its widest line. The widest
## possible span, (-INF, INF), while it is not drawn there.
func label_span(camera: Camera3D) -> Vector2:
	var title := get_node_or_null("EntranceLabel") as Label3D
	if title == null or not title.visible or camera == null or not camera.is_inside_tree() \
			or not title.is_inside_tree() or camera.is_position_behind(title.global_position):
		return Vector2(-INF, INF)
	var anchor := camera.unproject_position(title.global_position)
	var half := label_half_width(title) * screen_pixels_per_unit(camera)
	return Vector2(anchor.x - half, anchor.x + half)

## The visible door text is also a click target. Its billboard can extend
## beyond the doorway's physical pick, especially after a HUD clearance lift.
func door_label_rect(camera: Camera3D) -> Rect2:
	var title := get_node_or_null("EntranceLabel") as Label3D
	if not (building_door or building_exit) or title == null or not title.is_visible_in_tree() \
			or camera == null or not camera.is_inside_tree() or not title.is_inside_tree() \
			or camera.is_position_behind(title.global_position):
		return Rect2()
	var per_unit := screen_pixels_per_unit(camera)
	var center := camera.unproject_position(title.global_position) \
		+ Vector2(title.offset.x, -title.offset.y) * title.pixel_size * per_unit
	var half := Vector2(label_half_width(title), label_half_height(title)) * per_unit
	return Rect2(center - half, half * 2.0)

## The floor a label spanning `left`..`right` (viewport pixels) keeps above:
## the top of the highest rectangle of `hud` (the bottom HUD's, in the same
## pixels: Main._bottom_hud_rects) reaching under that span, else
## `screen_bottom`.
static func label_floor(hud: Array, left: float, right: float, screen_bottom: float) -> float:
	var floor_y := screen_bottom
	for value: Variant in hud:
		if value is not Rect2:
			continue
		var rect: Rect2 = value
		if rect.position.x < right and rect.end.x > left:
			floor_y = minf(floor_y, rect.position.y)
	return floor_y

## Half the width of a label's widest line, outline included, in mesh units
## (the block is centred on the anchor; as `label_half_height`).
static func label_half_width(title: Label3D) -> float:
	var font: Font = title.font if title.font != null else ThemeDB.fallback_font
	var widest := 0.0
	for line: String in title.text.split("\n"):
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, title.font_size).x)
	return (widest + float(title.outline_size)) * 0.5 * title.pixel_size

## Half the height of a label's text block, outline included, in mesh units
## (its lines at the font's height; the block is centred on the anchor). Not
## the label's AABB: a billboard's is a cube around every turn it may take.
static func label_half_height(title: Label3D) -> float:
	var font: Font = title.font if title.font != null else ThemeDB.fallback_font
	var lines := title.text.count("\n") + 1
	var height := float(lines) * (font.get_height(title.font_size) + title.line_spacing) \
		- title.line_spacing + float(title.outline_size)
	return maxf(0.0, height) * 0.5 * title.pixel_size

## How many viewport pixels one unit of a fixed-size billboard's mesh spans
## on `camera`'s screen: the fixed-size shader scales the mesh by its view
## depth (perspective) or by the frustum's height (orthogonal), so the answer
## is the same everywhere on screen.
static func screen_pixels_per_unit(camera: Camera3D) -> float:
	var height := float(camera.get_viewport().get_visible_rect().size.y)
	var projection := camera.get_camera_projection()
	return height * 0.5 * (projection.y.y if camera.projection != Camera3D.PROJECTION_ORTHOGONAL else 1.0)

## The lift (pixels) a label centred at screen height `anchor_y`, reaching
## `half_height` below it, needs to keep LABEL_HUD_MARGIN above `floor_y`.
## A door just off the bottom of the screen (`screen_bottom`) - the player
## near 6 m from a camera-side door - is still named over the bar; one more
## than the bar's height below it is not: a label pinned to the bar would
## point at nothing near.
static func label_lift(anchor_y: float, half_height: float, floor_y: float, screen_bottom: float) -> float:
	if anchor_y > screen_bottom + maxf(0.0, screen_bottom - floor_y):
		return 0.0
	return maxf(0.0, anchor_y + half_height + LABEL_HUD_MARGIN - floor_y)

## These are the three stair labels from descent_runs._register_objects.
## Check the explicit directions so a town stair or an ordinary gate keeps
## its own wayfinding. The server still controls discovery of each object.
func _descent_glyph() -> String:
	if detail == "Up to the temple" or (detail.begins_with("Up to floor ") and detail.trim_prefix("Up to floor ").is_valid_int()):
		return ASCEND_GLYPH
	if detail.begins_with("Down to floor ") and detail.trim_prefix("Down to floor ").is_valid_int():
		return DESCEND_GLYPH
	return ""

## The glyph the maps draw for this object, or "" for one drawn as a disc.
func map_glyph() -> String:
	if is_exit():
		return EXIT_GLYPH
	if is_portal():
		var stair := _descent_glyph()
		return PORTAL_GLYPH if stair.is_empty() else stair
	return ""

func set_surface_height(height: float) -> void:
	global_position.y = height + 0.05
	_seat_model()
	_drape_ring()
	if is_instance_valid(_storage_glow):
		var draped := GroundDrape.drape(_storage_glow, _storage_glow_flat,
			STORAGE_GLOW_CLEARANCE)
		_storage_glow.mesh = _storage_glow_flat if draped == null else draped

## Turns the cave glint (harvest_glint.gd) on or off. Main asks for it on a
## dark interior map only (HARVEST_GLINT.wanted_for); anything but a harvest
## node ignores it. The glint stands under the model, so it takes the model's
## yaw, scale and seat; a node with no model of its own (a bare ring, promoted
## scenery) glints over its tile.
func set_cave_glint(enabled: bool) -> void:
	var holder := get_node_or_null("Model") as Node3D
	var existing := (holder.get_node_or_null(HARVEST_GLINT.NODE_NAME) if holder != null
		else get_node_or_null(HARVEST_GLINT.NODE_NAME)) as MeshInstance3D
	if existing != null:
		existing.visible = enabled
		return
	if not enabled or not is_harvestable():
		return
	var glint: MeshInstance3D
	if holder != null and _has_model_rest:
		glint = HARVEST_GLINT.build(_model_bounds, is_wall_placed())
	else:
		holder = self
		glint = HARVEST_GLINT.build(AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 0.6, 1.0)))
	holder.add_child(glint)

## The cave glint drawn on this node, or null.
func cave_glint() -> MeshInstance3D:
	var holder := get_node_or_null("Model")
	var glint := (holder.get_node_or_null(HARVEST_GLINT.NODE_NAME) if holder != null
		else get_node_or_null(HARVEST_GLINT.NODE_NAME)) as MeshInstance3D
	return glint

## Seats the model on the walk surface under its footprint (SEAT_* above).
## Worked out again only when the node's height changed or a sample found no
## ground the last time, so the surface refreshes that place every node again
## as chunks arrive cost one height comparison per seated node.
func _seat_model() -> void:
	if not is_harvestable() or is_wall_placed() or not _has_model_rest or not is_inside_tree():
		return
	var model := get_node_or_null("Model") as Node3D
	if model == null or is_equal_approx(_seated_at, global_position.y):
		return
	var world := get_world_3d()
	if world == null:
		return
	var space := world.direct_space_state
	var origin := global_position
	var ground := PackedVector3Array()
	var complete := true
	for index: int in range(SEAT_RIM_SAMPLES + 1):
		var local := _seat_sample_point(index)
		var height: Variant = _seat_ray(space, origin.x + local.x, origin.z + local.z, origin.y)
		if height == null:
			complete = false
			continue
		ground.append(Vector3(local.x, float(height) - origin.y, local.z))
	var worked := seat_for(ground, _model_bounds.size.y * _model_rest.basis.get_scale().y)
	if worked.is_empty():
		return
	seat = worked
	var slope: Vector2 = seat.slope
	var tilt := Basis.IDENTITY
	if not slope.is_zero_approx():
		var normal := Vector3(-slope.x, 1.0, -slope.y).normalized()
		tilt = Basis(Vector3.UP.cross(normal).normalized(), Vector3.UP.angle_to(normal))
	# The seat places the model's base; a model whose geometry starts above its
	# origin is lowered by that much more (one that reaches below it is meant
	# to be let into the ground, and keeps that).
	var above := maxf(0.0, _model_bounds.position.y * _model_rest.basis.get_scale().y)
	model.transform = Transform3D(tilt * _model_rest.basis,
		_model_rest.origin + Vector3.UP * (float(seat.offset) - above))
	var pick := get_node_or_null("PickShape") as CollisionShape3D
	if pick != null:
		if is_nan(_pick_rest_y):
			_pick_rest_y = pick.position.y
		pick.position.y = _pick_rest_y + minf(float(seat.offset), 0.0)
	_seated_at = origin.y if complete else NAN

## Where seat sample `index` stands, relative to the node, flat: 0 is the
## footprint's centre, the rest an ellipse round it (SEAT_RIM_SHARE of the
## model's bounds), turned and scaled with the model as built.
func _seat_sample_point(index: int) -> Vector3:
	var centre := _model_bounds.get_center()
	var point := Vector3(centre.x, _model_bounds.position.y, centre.z)
	if index > 0:
		var angle := TAU * float(index - 1) / float(SEAT_RIM_SAMPLES)
		var half := _model_bounds.size * 0.5 * SEAT_RIM_SHARE
		point += Vector3(cos(angle) * half.x, 0.0, sin(angle) * half.z)
	var placed := _model_rest * point
	return Vector3(placed.x, 0.0, placed.z)

## The walk surface's height under `x, z` within SEAT_RAY_METRES of `around`,
## or null where there is none.
static func _seat_ray(space: PhysicsDirectSpaceState3D, x: float, z: float,
		around: float) -> Variant:
	for nudge: float in [0.0, SEAT_SEAM_NUDGE]:
		var query := PhysicsRayQueryParameters3D.create(
			Vector3(x + nudge, around + SEAT_RAY_METRES, z + nudge),
			Vector3(x + nudge, around - SEAT_RAY_METRES, z + nudge),
			WorldLoader.NAVIGATION_SURFACE_LAYER)
		var hit: Dictionary = space.intersect_ray(query)
		var position_value: Variant = hit.get("position")
		if position_value is Vector3:
			return (position_value as Vector3).y
	return null

## The seat for a model `model_height` metres tall over `ground`: points (x,
## ground height, z) relative to the node origin. Returns {} for fewer than
## three usable samples, else {offset: the model's drop (negative) or lift
## from its rest height, slope: Vector2(dy/dx, dy/dz) its base is tilted to
## (zero for an upright model or level ground), tilt_degrees, floating and
## sunk: the most any sample's ground lies below or above the seated base,
## samples: how many were used, low: whether the model is tilted}.
static func seat_for(ground: PackedVector3Array, model_height: float) -> Dictionary:
	if ground.size() < 3:
		return {}
	var heights: Array[float] = []
	for point: Vector3 in ground:
		heights.append(point.y)
	heights.sort()
	var median: float = heights[heights.size() >> 1]
	var kept := PackedVector3Array()
	for point: Vector3 in ground:
		if absf(point.y - median) <= SEAT_OUTLIER_METRES:
			kept.append(point)
	if kept.size() < 3:
		return {}
	var low := model_height <= SEAT_LOW_MODEL_HEIGHT
	var slope := Vector2.ZERO
	if low:
		slope = plane_slope(kept)
		var limit := tan(deg_to_rad(SEAT_MAX_TILT_DEGREES))
		if slope.length() < SEAT_LEVEL_GRADE:
			slope = Vector2.ZERO
		elif slope.length() > limit:
			slope = slope.normalized() * limit
	var lowest := INF
	var highest := -INF
	for point: Vector3 in kept:
		var residual := point.y - slope.x * point.x - slope.y * point.z
		lowest = minf(lowest, residual)
		highest = maxf(highest, residual)
	var base := lowest - SEAT_EMBED
	# A low model in a hollow the plane cannot follow would vanish into its
	# rim: it sinks at most SEAT_LOW_SINK_SHARE of its height, and floats over
	# the hollow's floor instead.
	if low:
		base = maxf(base, highest - maxf(SEAT_LOW_MIN_SINK, SEAT_LOW_SINK_SHARE * model_height))
	var max_drop := SEAT_LOW_MAX_DROP if low else minf(SEAT_UPRIGHT_MAX_DROP,
		maxf(SEAT_LOW_MAX_DROP, SEAT_UPRIGHT_DROP_SHARE * model_height))
	var offset := clampf(base, -max_drop, SEAT_MAX_RAISE)
	var floating := 0.0
	var sunk := 0.0
	for point: Vector3 in kept:
		var gap := offset + slope.x * point.x + slope.y * point.z - point.y
		floating = maxf(floating, gap)
		sunk = maxf(sunk, -gap)
	return {"offset": offset, "slope": slope, "tilt_degrees": rad_to_deg(atan(slope.length())),
		"floating": floating, "sunk": sunk, "samples": kept.size(), "low": low}

## The least-squares plane through `points` (x, height, z) as its gradient
## Vector2(dy/dx, dy/dz); zero when the points do not span a plane.
static func plane_slope(points: PackedVector3Array) -> Vector2:
	var mean := Vector3.ZERO
	for point: Vector3 in points:
		mean += point
	mean /= float(points.size())
	var sxx := 0.0
	var sxz := 0.0
	var szz := 0.0
	var sxy := 0.0
	var szy := 0.0
	for point: Vector3 in points:
		var d := point - mean
		sxx += d.x * d.x
		sxz += d.x * d.z
		szz += d.z * d.z
		sxy += d.x * d.y
		szy += d.z * d.y
	var determinant := sxx * szz - sxz * sxz
	if absf(determinant) < 1e-9:
		return Vector2.ZERO
	return Vector2((sxy * szz - szy * sxz) / determinant, (szy * sxx - sxy * sxz) / determinant)

## The bounds of every mesh under `model`, in the model's own space (its own
## transform left out), or an empty AABB for none.
static func model_space_bounds(model: Node3D) -> AABB:
	var bounds := AABB()
	var found := false
	var meshes: Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
	for node: Node in meshes:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null or mesh_instance.name == HARVEST_GLINT.NODE_NAME:
			continue
		var to_model := Transform3D.IDENTITY
		var walker: Node = mesh_instance
		while walker != null and walker != model:
			if walker is Node3D:
				to_model = (walker as Node3D).transform * to_model
			walker = walker.get_parent()
		var box := to_model * mesh_instance.mesh.get_aabb()
		bounds = box if not found else bounds.merge(box)
		found = true
	return bounds

func set_particles_enabled(enabled: bool) -> void:
	if is_instance_valid(_storage_sparks):
		_storage_sparks.visible = enabled
		_storage_sparks.emitting = enabled

## Marks the node the player is currently harvesting. The ring is hidden while
## an object is merely standing there, so this is the only thing that draws it
## on an object whose model loaded.
func set_active(active: bool) -> void:
	# Campaign guidance owns its work circles, including cinematic suppression.
	# A later HUD/harvest refresh must not reveal or recolour them for a frame.
	if has_meta("campaign_work_available"):
		return
	var ring: MeshInstance3D = get_node_or_null("Ring") as MeshInstance3D
	if not is_instance_valid(ring):
		return
	ring.visible = active or model_id.is_empty()
	var material: StandardMaterial3D = ring.material_override as StandardMaterial3D
	if material == null:
		return
	material.albedo_color = ACTIVE_COLOUR if active else _marker_colour()
	material.albedo_color.a = 0.75
	_drape_ring()

## Lay the ring over the ground it is drawn on.
##
## Fit only visible markers, then keep the undraped shape for later terrain
## refreshes. Otherwise a slope can swallow one end of a long row's oval.
func _drape_ring() -> void:
	var ring: MeshInstance3D = get_node_or_null("Ring") as MeshInstance3D
	if not is_instance_valid(ring) or not ring.visible:
		return
	if _ring_flat == null:
		_ring_flat = _harvest_ring(ring) if is_harvestable() else ring.mesh
	var draped: ArrayMesh = GroundDrape.drape(ring, _ring_flat)
	ring.mesh = _ring_flat if draped == null else draped

## Follow the patch's pick box, allowing for foliage that extends beyond it.
## Standalone plants have only a generic pick cylinder, so use their actual
## model dimensions before terrain tilt. Keep wall markers on the walk tile.
func _harvest_ring(ring: MeshInstance3D) -> Mesh:
	var span := Vector2.ZERO
	var yaw := _model_yaw
	var pick := get_node_or_null("PickShape") as CollisionShape3D
	if pick != null and pick.shape is BoxShape3D:
		var box := pick.shape as BoxShape3D
		span = Vector2(box.size.x, box.size.z)
		yaw = pick.rotation.y
	if _has_model_rest and not is_wall_placed():
		var size := _model_bounds.size * _model_rest.basis.get_scale()
		span = span.max(Vector2(size.x, size.z))
	var inner := (span * 0.5 + Vector2.ONE * RING_MARGIN).max(Vector2.ONE * RING_INNER_RADIUS)
	var longest := maxf(inner.x, inner.y)
	if is_equal_approx(longest, RING_INNER_RADIUS):
		return ring.mesh
	var band_width := RING_OUTER_RADIUS - RING_INNER_RADIUS
	var torus := ring.mesh as TorusMesh
	# Include both axes and add terrain samples as the ring grows.
	var circumference := TAU * (longest + band_width)
	torus.rings = 4 * ceili(circumference / (4.0 * RING_SEGMENT_METRES))
	# Slightly irregular clumps still read as round.
	if minf(inner.x, inner.y) >= longest * 0.9:
		torus.outer_radius = longest + band_width
		torus.inner_radius = longest
		return torus
	ring.rotation.y = yaw
	# Sweep the band along the normals of an inset ellipse. This rounds out
	# the ends around the corners of the planting bed and keeps the gold
	# line the same width at the tips as along the sides.
	var inset := minf(inner.x, inner.y) * 0.45
	var radii := inner - Vector2.ONE * inset
	var arrays := torus.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in vertices.size():
		var point := Vector2(vertices[i].x, vertices[i].z)
		var direction := point.normalized()
		var normal := (direction / radii).normalized()
		var offset := point.length() - RING_INNER_RADIUS + inset
		var moved := direction * radii + normal * offset
		vertices[i] = Vector3(moved.x, vertices[i].y, moved.y)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var oval := ArrayMesh.new()
	oval.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return oval

func _marker_colour() -> Color:
	if is_exit():
		return EXIT_COLOUR
	if is_portal():
		return PORTAL_COLOUR
	if is_storage():
		return STORAGE_COLOUR
	return HARVEST_COLOUR if is_harvestable() else INTERACTIVE_COLOUR

## The colour this object is marked in on either map. Both maps draw their own
## marks in 2D and ask for the colour here (the MapMarker disc below carries it
## too), so both mark an ore seam in one green rather than two.
func map_dot_colour() -> Color:
	if is_portal():
		match _descent_glyph():
			ASCEND_GLYPH: return Color("87e8fa")
			DESCEND_GLYPH: return Color("ffca66")
	return _marker_colour()

## The registry entry for this object, or an empty dictionary.
##
## A harvest node is named by its resource label and an interactive by the label
## the server derives from its role, because that is all either of them carries
## on the wire. The registry holds both maps, written by the same generator that
## writes the models, so a resource whose id is not its slugified name - Slate
## and Deep Coal both keep their bootstrap model names - resolves without the
## client guessing at a filename.
##
## A harvest label may also name several models (`harvestables.variants`, a
## list per label, generated with the registry): a field of one crop-row
## segment reads as a stamped lattice. The package's `variant` picks one
## (modulo the list), else the object id does (`variant_index`), so every
## client stands the same model on the same node without it being sent.
func _catalog_entry(catalog: Dictionary, region := "") -> Dictionary:
	if kind == EloriaProtocol.MAP_OBJECT_INTERACTIVE and is_watch_site():
		return WATCH_SITES[object_id]
	var section: Dictionary = catalog.get(
		"harvestables" if is_harvestable() else "interactives", {}) as Dictionary
	var keys: Dictionary = section.get(
		"resources" if is_harvestable() else "roles", {}) as Dictionary
	var id: String = str(keys.get(label, ""))
	var models: Dictionary = section.get("models", {}) as Dictionary
	if label == "Cache" and not is_harvestable():
		# Numbered instances of a gauntlet use the same reward theme.
		var theme := region.trim_suffix("_2").trim_suffix("_3")
		id = str(section.get("cacheThemes", {}).get(theme, id))
	if is_harvestable():
		var listed: Variant = (section.get("variants", {}) as Dictionary).get(label)
		# A wall node chooses among its label's wall models instead. A label
		# with none keeps its own art (and its usual variants) on the wall tile.
		if is_wall_placed():
			var walls: Variant = (section.get("wallVariants", {}) as Dictionary).get(label)
			if walls is Array and not (walls as Array).is_empty():
				listed = walls
		# A free-standing plant can vary anywhere. Rows, banks and pans still
		# require the layout's footprint or variant to supply their orientation.
		var field := bool(models.get(id, {}).get("varyInField", false)) \
			and listed is Array and (listed as Array).has(id)
		if listed is Array and not (listed as Array).is_empty() \
				and (field or presentation.has("footprint") or presentation.has("variant")):
			var choices: Array = listed as Array
			var chosen := str(choices[variant_index(object_id, choices.size(),
				presentation.get("variant"))])
			# A variant the registry lists but does not describe falls back to
			# the label's own model rather than to nothing.
			if models.has(chosen):
				id = chosen
	if id.is_empty():
		return {}
	var entry: Dictionary = models.get(id, {}) as Dictionary
	# The approved ironbound storage chest also represents a reward strongbox.
	# Its geometry is grounded at the origin; the old cache prop is retired.
	if label == "Cache" and bool(entry.get("retired", false)):
		var strongbox: Dictionary = models.get("storage", {})
		if bool(strongbox.get("imported", false)) and not bool(strongbox.get("retired", false)):
			entry = strongbox
	# A node no package lays out, of a label whose own model is retired,
	# stands one of the label's variants that reads right at its seeded yaw
	# and scale: `standsAlone`, a whole clump or mat (imported_world_objects.py
	# ImportedHarvestable.stands_alone). A row, hedge, seam, bank, drift or pan
	# needs the footprint and yaw its package states, so a label with none of
	# those keeps the retired model's bare ring and name until it is laid out.
	if is_harvestable() and bool(entry.get("retired", false)):
		var choices: Array = []
		for candidate: Variant in (section.get("variants", {}) as Dictionary).get(label, []):
			var variant: Dictionary = models.get(str(candidate), {})
			if bool(variant.get("imported", false)) and not bool(variant.get("retired", false)) \
					and bool(variant.get("standsAlone", false)):
				choices.append(str(candidate))
		if not choices.is_empty():
			id = choices[variant_index(object_id, choices.size())]
			entry = models[id]
	if entry.is_empty():
		return {}
	var described: Dictionary = entry.duplicate(true)
	described["id"] = id
	return described

## Which of `count` model variants node `object_id` stands: `stated` (the
## package's `variant`) modulo `count` when it is a number, else the third draw
## of the generator the object id seeds, after the two that vary its yaw and
## scale (so stating no variant leaves both where they always were).
static func variant_index(identity: int, count: int, stated: Variant = null) -> int:
	if count <= 1:
		return 0
	if stated is int or stated is float:
		return posmod(int(stated), count)
	var rng := RandomNumberGenerator.new()
	rng.seed = identity
	rng.randf()
	rng.randf()
	return rng.randi_range(0, count - 1)

func _build_visual(catalog: Dictionary, region := "") -> void:
	if get_child_count() > 0:
		return
	if is_exit():
		# Nothing to stand on the tile and nothing to click: the march or the
		# doorway is already there in the world art. The maps draw the X from
		# this node's position; see `Main._collect_map_waypoints`.
		return
	_map_authored = _map_authored or (catalog.get("interactives", {}) as Dictionary).get(
		"mapAuthored", {}).has(label)
	var entry: Dictionary = _catalog_entry(catalog, region)
	# The map's own authored pick (a lantern map's layout) wins over the
	# registry's, which is keyed by object id alone and so applies on every map.
	var authored: Dictionary = presentation.get("pick", {}) as Dictionary
	if authored.is_empty():
		authored = catalog.get("authoredObjects", {}).get(str(object_id), {})
	var bind: Dictionary = presentation.get("bind", {}) as Dictionary
	bound_node_name = str(bind.get("node", "")) if is_harvestable() else ""
	var height: float
	if not authored.is_empty():
		height = float(authored.get("height", 1.2))
	elif not bound_node_name.is_empty():
		# Promoted scenery: the placed kit model is the art. Nothing stands on
		# the tile; the pick binds to the placed mesh when its chunk arrives.
		height = float(bind.get("height", 1.2))
		model_id = "bound_" + bound_node_name
	else:
		height = 0.0 if _map_authored else _add_model(entry)
	if not authored.is_empty():
		model_id = "map_authored_" + str(object_id)
		# Harvest seams retain their active ring (and, like every harvest
		# node, no map marker).
		_map_authored = _map_authored or not is_harvestable()
	# A passage end inside an interior map: its record names where it leads
	# (`destination()`, the maps' hover name for its P), and may point at the
	# stair it is drawn as (`modelOffset`).
	_passage_end = bool(authored.get("passage", false)) and is_portal()
	_passage_label = str(authored.get("label", "")) if _passage_end else ""
	if _passage_end:
		_stair_point = _flat_offset(authored.get("modelOffset"))
	# The server calls both ends "Portal". Scope the exterior replacement by
	# its authored tile so the same object id does not add a second doorway
	# inside the underground map.
	var exterior_tile: Array = authored.get("exteriorTile", [])
	var entrance := bool(authored.get("entrance", false)) and (
		(exterior_tile.size() == 2 and server_tile == Vector2i(exterior_tile[0], exterior_tile[1]))
		or (exterior_tile.is_empty() and not is_portal()))
	# A building's door (Landfall Town) has no model of its own: the door is
	# painted on the townhouse's facade, and the record says where
	# (`modelOffset`, world metres from the tile's centre). The same object id
	# stands on the interior's exit tile, where `exitLabel` names the way out.
	var building := bool(authored.get("building", false)) and is_portal()
	cave_entrance = entrance and not building
	building_door = entrance and building
	building_exit = building and not entrance and bool(authored.get("entrance", false))
	if building_door or building_exit:
		door_label = str(authored.get("label" if building_door else "exitLabel", ""))
		if door_label.is_empty():
			door_label = "The way out" if building_exit else "A door"
		var offset: Variant = authored.get("modelOffset" if building_door else "exitOffset")
		if offset is Array and (offset as Array).size() == 3:
			_door_point = Vector3(float(offset[0]), 0.0, float(offset[2]))
	if entrance:
		_map_authored = false
		model_id = ""
		_add_entrance_visual(authored)
	pick_only = bool(authored.get("pickOnly", false)) and not is_harvestable() and not is_portal() \
		and not entrance and not is_storage()
	if pick_only:
		# Keep the certified map text intact and translate its hover label.
		object_label = tr(str(authored["label"])) if authored.has("label") else label
		_model_offset = _flat_offset(authored.get("modelOffset"))
	# A role the region package authors is already standing in the world art:
	# a secret's door is a `Secret_*` node in the region mesh, on the tile the
	# server states. A ring under one duplicates the door and advertises it.
	# A building's door is the painted door itself: picked, hovered and named,
	# with no ring on the street.
	if not _map_authored and not building_door:
		_add_ring()
	# A waygate is drawn on the maps as its glyph, not as a disc under it, and
	# a harvest node is not drawn on the maps at all.
	if map_glyph().is_empty() and not is_harvestable():
		_add_map_marker()
	if building_door or building_exit:
		# One pick from the tile to the painted door, so a click on the door
		# itself or on the step in front of it both enter.
		_model_offset = _door_point * 0.5
	elif _passage_end and _stair_point != Vector3.ZERO:
		# Likewise from a stair end's tile to the stair drawn beside it.
		_model_offset = _stair_point * 0.5
	# Field sites only have the streamed placement's pick. A fallback
	# cylinder would intercept clicks on empty ground after chunk unload.
	if scenery.is_empty():
		_add_pick_shape(height)
		if not authored.is_empty() and $PickShape.shape is CylinderShape3D:
			($PickShape.shape as CylinderShape3D).radius = float(authored.get("radius", .9))
			var reach := _door_point if building_door or building_exit else _stair_point if _passage_end else Vector3.ZERO
			if reach != Vector3.ZERO:
				($PickShape.shape as CylinderShape3D).radius = maxf(float(authored.get("radius", .9)),
					reach.length() * 0.5 + 0.6)
	if is_storage():
		_add_storage_visual(height)
	elif entrance or building_exit:
		var title := Label3D.new()
		title.name = "EntranceLabel"
		if building_door or building_exit:
			title.text = door_label + ("\nClick to enter" if building_door else "\nClick to leave")
			var standing := float(authored.get("visualHeight", authored.get("height", 0.0)))
			_label_point = _door_point
			if building_door:
				title.position = _label_point + Vector3.UP * maxf(1.8, standing + .35)
			else:
				# At the lintel of the door in the wall.
				title.position = _label_point + Vector3.UP * EXIT_LABEL_HEIGHT
		else:
			title.text = str(authored.get("label", "Underground entrance")) + "\nClick to enter"
			title.position.y = maxf(1.8, float(authored.get("visualHeight", 0.0)) + .35)
		title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		title.fixed_size = true
		WORLD_LABEL_STYLE.apply(title, 15, .0012953, 5)
		TextColors.bind_property(title, "world_entrance", "modulate")
		title.no_depth_test = true
		title.layers = WORLD_LABEL_STYLE.RENDER_LAYER
		title.visibility_range_end = BUILDING_LABEL_RANGE if building_door or building_exit else 80.0
		_add_hover_title(title)
		if building_door and faces_away_from_play_camera(_door_point):
			_add_door_arch()
	elif not scenery.is_empty() or (pick_only and not object_label.is_empty()) or is_watch_site():
		# Named under the pointer only: a room of lore objects is not a wall of
		# labels (main keeps it in step: update_label_focus).
		var title := Label3D.new()
		title.name = "ObjectLabel"
		title.text = label if is_watch_site() else detail if not scenery.is_empty() else object_label
		_label_point = _model_offset
		title.position = _label_point + Vector3.UP * (maxf(height, 0.8) + .35)
		title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		title.fixed_size = true
		WORLD_LABEL_STYLE.apply(title, 15, .0012953, 5)
		TextColors.bind_property(title, "world_entrance", "modulate")
		title.no_depth_test = true
		title.layers = WORLD_LABEL_STYLE.RENDER_LAYER
		title.visibility_range_end = BUILDING_LABEL_RANGE
		_add_hover_title(title)
	elif label == "Cache":
		var title := Label3D.new()
		title.name = "CacheLabel"
		title.text = "Reward cache"
		title.position.y = maxf(height, .8) + .5
		title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		title.fixed_size = true
		WORLD_LABEL_STYLE.apply(title, 16, .0012953, 5)
		TextColors.bind_property(title, "world_storage", "modulate")
		title.no_depth_test = true
		title.layers = WORLD_LABEL_STYLE.RENDER_LAYER
		title.visibility_range_end = 80
		_add_hover_title(title)
	elif is_harvestable() and (model_id.is_empty() or entry.has("resourcePalette") \
			or entry.get("mineralSample", false)):
		# Name both unmodelled resources and reused mineral forms explicitly;
		# the resource material and the server label must agree.
		var title := Label3D.new()
		title.name = "ResourceLabel"
		title.text = label
		title.position = Vector3(_model_offset.x, maxf(.9,height+.15), _model_offset.z)
		title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		title.fixed_size = true
		WORLD_LABEL_STYLE.apply(title,14,.0012953,5)
		TextColors.bind_property(title, "world_resource", "modulate")
		title.layers = WORLD_LABEL_STYLE.RENDER_LAYER
		title.visibility_range_end = 35
		add_child(title)

## Keep the service readable above the lid, with a soft animated ground halo.
## Layer 2 belongs to the gameplay camera; the maps keep their storage dot.
func _add_entrance_visual(authored: Dictionary) -> void:
	var scene := str(authored.get("scene", ""))
	if scene.is_empty():
		return
	var model := GlbSceneCache.instantiate(scene)
	if model == null:
		return
	model.name = "EntranceModel"
	model.rotation.y = deg_to_rad(float(authored.get("yaw", 0.0)))
	# The art stands behind the portal tile, its opening on it: the served grid
	# closes the rock (export_collision.entrance_art), and the portal needs its
	# four neighbours open.
	var offset: Variant = authored.get("modelOffset")
	if offset is Array and (offset as Array).size() == 3:
		model.position = Vector3(float(offset[0]), float(offset[1]), float(offset[2]))
	add_child(model)
	model_id = "underground_entrance_" + str(object_id)
	_entrance_light = EntranceLight.fit(scene, model, GAMEPLAY_LAYER)
	if _entrance_light != null:
		add_child(_entrance_light)


func sync_entrance_light() -> void:
	if is_instance_valid(_entrance_light):
		_entrance_light.visible = LookProfile.enabled()


## Whether a door standing `door_point` from its street tile shows the default
## camera (which looks north, along -Z) only its back: the facade faces from
## the door to the tile, so it faces north when the door is south of its tile.
static func faces_away_from_play_camera(door_point: Vector3) -> bool:
	var flat := Vector2(door_point.x, door_point.z)
	return flat.length() > 0.01 and flat.normalized().y > 0.5

func _add_door_arch() -> void:
	var material := ShaderMaterial.new()
	material.shader = DOOR_ARCH_SHADER
	material.render_priority = STORAGE_EFFECT_PRIORITY
	material.set_shader_parameter("quad_size", DOOR_ARCH_SIZE)
	var quad := QuadMesh.new()
	quad.size = DOOR_ARCH_SIZE
	var arch := MeshInstance3D.new()
	arch.name = "DoorArch"
	arch.mesh = quad
	arch.material_override = material
	arch.layers = GAMEPLAY_LAYER
	arch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arch.visibility_range_end = BUILDING_LABEL_RANGE
	# Draw only the back. The portal tile can be off-centre, so use north
	# as the fallback until _dress_frontage supplies the actual wall angle.
	arch.position = _door_point + Vector3.UP * (DOOR_ARCH_SIZE.y * 0.5)
	arch.rotation.y = PI
	add_child(arch)

func _add_storage_visual(height: float) -> void:
	var title := Label3D.new()
	title.name = "StorageLabel"
	title.text = "Storage"
	title.position.y = maxf(height, 0.75) + 0.85
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.fixed_size = true
	WORLD_LABEL_STYLE.apply(title, 16, 0.0012953, 5)
	TextColors.bind_property(title, "world_storage", "modulate")
	title.no_depth_test = true
	title.layers = WORLD_LABEL_STYLE.RENDER_LAYER
	title.visibility_range_end = STORAGE_WORLD_RANGE
	_add_hover_title(title)

	var material := ShaderMaterial.new()
	material.shader = STORAGE_GLOW_SHADER
	material.render_priority = STORAGE_EFFECT_PRIORITY
	material.set_shader_parameter("glow_colour", STORAGE_COLOUR)
	material.set_shader_parameter("phase", float(posmod(object_id, 17)) * 0.37)
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.8, 2.8)
	plane.subdivide_width = 12
	plane.subdivide_depth = 12
	_storage_glow_flat = plane
	_storage_glow = MeshInstance3D.new()
	_storage_glow.name = "StorageGlow"
	_storage_glow.mesh = _storage_glow_flat
	_storage_glow.material_override = material
	_storage_glow.layers = GAMEPLAY_LAYER
	_storage_glow.visibility_range_end = STORAGE_WORLD_RANGE
	_storage_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_storage_glow)
	_add_storage_particles()

## A continuous, low ring of gold motes; approaching never restarts the stream.
func _add_storage_particles() -> void:
	var material := SPELL_MATERIALS.particle(Color("ffc764"), 5)
	material.render_priority = STORAGE_EFFECT_PRIORITY + 1
	material.next_pass.render_priority = STORAGE_EFFECT_PRIORITY + 2
	var quad := QuadMesh.new()
	quad.size = Vector2(0.24, 0.28)
	quad.material = material
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = Vector3.UP
	process.emission_ring_radius = 1.12
	process.emission_ring_inner_radius = 0.98
	process.emission_ring_height = 0.08
	process.direction = Vector3.UP
	process.spread = 10.0
	process.gravity = Vector3.ZERO
	process.initial_velocity_min = 0.18
	process.initial_velocity_max = 0.32
	process.tangential_accel_min = 0.06
	process.tangential_accel_max = 0.14
	process.scale_min = 0.65
	process.scale_max = 1.1
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE,
		Color(1, 1, 1, 0.7), Color(1, 1, 1, 0)])
	fade.offsets = PackedFloat32Array([0.0, 0.15, 0.55, 1.0])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	_storage_sparks = GPUParticles3D.new()
	_storage_sparks.name = "StorageSparks"
	_storage_sparks.amount = 24
	_storage_sparks.lifetime = 2.2
	_storage_sparks.preprocess = 2.2
	_storage_sparks.randomness = 0.25
	_storage_sparks.fixed_fps = 60
	_storage_sparks.interpolate = true
	_storage_sparks.local_coords = true
	_storage_sparks.position.y = STORAGE_GLOW_CLEARANCE + 0.1
	_storage_sparks.process_material = process
	_storage_sparks.draw_pass_1 = quad
	_storage_sparks.layers = GAMEPLAY_LAYER
	_storage_sparks.visibility_range_end = STORAGE_WORLD_RANGE
	_storage_sparks.visibility_aabb = AABB(Vector3(-1.7, -0.3, -1.7), Vector3(3.4, 1.8, 3.4))
	_storage_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_storage_sparks)

## Personal gate props use the same shipped models as the isles. Their picks
## are live only when the server sends both the matching id and role.
const WATCH_SITES := {
	55860: {"id":"watch_satchel", "label":"Nell's satchel", "height":0.26, "scale":2.1, "scene":"res://assets/world/isles/e08-herbalist-field-satchel.glb"},
	55861: {"id":"watch_axle", "label":"Stranded herb cart", "height":1.27, "scale":0.8, "scene":"res://assets/world/isles/d27-lantern-mine-broken-cart.glb"},
	55862: {"id":"watch_lamp", "label":"Watch lamp", "height":2.6, "scale":0.82, "scene":"res://assets/world/underground/iron_lantern.glb"},
	55863: {"id":"watch_chest", "label":"Patrol chest", "height":0.64, "scene":"res://assets/world/isles/d01-descent-common-chest.glb"},
	55864: {"id":"watch_gate", "label":"Cart to the beacon", "height":2.72, "scale":0.54, "scene":"res://assets/world/isles/t06-bellwatch-boarding-cart.glb"},
	55865: {"id":"watch_beacon", "label":"Cart to the gate", "height":2.72, "scale":0.54, "scene":"res://assets/world/isles/t06-bellwatch-boarding-cart.glb"},
	55866: {"id":"watch_cart", "label":"Relief cart", "height":1.27, "scale":0.8, "scene":"res://assets/world/isles/d27-lantern-mine-broken-cart.glb"},
	55867: {"id":"watch_flare", "label":"Road lantern", "height":2.6, "scale":0.82, "scene":"res://assets/world/underground/iron_lantern.glb"}
}

func is_watch_site() -> bool:
	return kind == EloriaProtocol.MAP_OBJECT_INTERACTIVE and WATCH_SITES.has(object_id) and label == WATCH_SITES[object_id].label

## Returns the height of the model that was placed, or 0.0 for none.
func _add_model(entry: Dictionary) -> float:
	if entry.is_empty():
		return 0.0
	if bool(entry.get("retired", false)):
		# Keep the service's existing interaction ring visible when its former
		# prop was retired. A nonempty model id would hide that ring as well.
		return 0.0
	var model: Node3D = GlbSceneCache.instantiate(
		str(entry.get("scene", "")))
	if model == null:
		push_warning("map object %d: model %s failed to load" % [
			object_id, entry.get("scene", "")])
		return 0.0
	model.name = "Model"
	add_child(model)
	if entry.has("resourcePalette"):
		preload("res://src/world/mineral_appearance.gd").apply(model,entry.resourcePalette)
	# A reused prop may be tinted for its role (a descent's finer chests).
	if entry.get("tint") is String:
		_tint_model(model, Color.from_string(str(entry.tint), Color.WHITE))
	model_id = str(entry.get("id", ""))
	# The same node id stands on every map that declares it, so an unvaried
	# model reads as a stamped copy wherever two are in view of each other.
	# The object id is the server's own stable name for this one, which is what
	# makes the variation the same on every client without being sent.
	var rng := RandomNumberGenerator.new()
	rng.seed = object_id
	var random_yaw := rng.randf() * TAU
	var random_scale := rng.randf_range(0.92, 1.08)
	# A package's yaw is exact: a crop-row segment follows its row. A stated
	# footprint is the patch's size, so its model stands at scale 1, where
	# butted row segments meet end to end.
	_model_yaw = deg_to_rad(float(presentation.yaw)) if _stated_number("yaw") else random_yaw
	model.rotation.y = _model_yaw
	# A registry `scale` sizes a reused prop for its role (the descent's chest
	# tiers, its reward dais); the seeded variation still applies around it.
	var stated: Variant = entry.get("scale", 1.0)
	var role_scale: float = float(stated) if (stated is float or stated is int) and float(stated) > 0.0 else 1.0
	# Reuse each loose mineral on floors and at rock faces. Let wall samples
	# stand slightly prouder at the authored inset, without enlarging tall crystals.
	if is_wall_placed() and entry.get("mineralSample", false):
		role_scale *= clampf(1.08 / float(entry.height), 1.0, 1.33)
	model.scale = Vector3.ONE * (1.0 if not _footprint().is_empty() else random_scale) * role_scale
	if model_id == "watch_satchel":
		# The belt attachment's origin is at the buckle, halfway up the bag.
		model.position.y = 0.13 * model.scale.y
	elif model_id == "watch_lamp":
		var glow := OmniLight3D.new()
		glow.light_color = Color("ffb768")
		glow.light_energy = 1.35
		glow.omni_range = 4.5
		glow.position.y = 1.8 * model.scale.y
		glow.distance_fade_enabled = true
		glow.distance_fade_begin = 26.0
		glow.distance_fade_length = 6.0
		add_child(glow)
	# A wall node's model stands in the rock face, `inset` metres back from the
	# tile's centre against its facing (the yaw's +Z points out of the rock).
	if is_wall_placed() and _stated_number("inset"):
		_model_offset = -Vector3(sin(_model_yaw), 0.0, cos(_model_yaw)) * float(presentation.inset)
		model.position = _model_offset
	_model_rest = model.transform
	_model_bounds = model_space_bounds(model)
	_has_model_rest = true
	return float(entry.get("height", 1.0)) * model.scale.y

## Multiplies every surface's albedo by `colour`, on copies of the shared
## materials so other instances of the same GLB keep their own colour.
static func _tint_model(model: Node3D, colour: Color) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null:
			continue
		for surface: int in range(mesh.mesh.get_surface_count()):
			var original := mesh.get_active_material(surface) as BaseMaterial3D
			if original == null:
				continue
			var tinted := original.duplicate() as BaseMaterial3D
			tinted.albedo_color = original.albedo_color * colour
			mesh.set_surface_override_material(surface, tinted)

## A record's `modelOffset` [dx, dy, dz] (metres from the tile's centre) laid
## flat, or zero for none.
static func _flat_offset(value: Variant) -> Vector3:
	if value is Array and (value as Array).size() == 3:
		return Vector3(float(value[0]), 0.0, float(value[2]))
	return Vector3.ZERO

func _stated_number(key: String) -> bool:
	var value: Variant = presentation.get(key)
	return value is float or value is int

## The package's footprint as [length, width] metres, or [] for none.
func _footprint() -> Array:
	var value: Variant = presentation.get("footprint")
	if value is not Array or (value as Array).size() != 2:
		return []
	var sides: Array = value as Array
	for side: Variant in sides:
		if (side is not float and side is not int) or float(side) <= 0.0:
			return []
	return [float(sides[0]), float(sides[1])]

func _add_ring() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = _marker_colour()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color.a = 0.75
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = RING_INNER_RADIUS
	ring_mesh.outer_radius = RING_OUTER_RADIUS
	ring_mesh.rings = 24
	ring_mesh.ring_segments = 8
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	ring.mesh = ring_mesh
	ring.material_override = material
	ring.visible = model_id.is_empty()
	add_child(ring)

func _add_map_marker() -> void:
	# An entrance the map package draws is found by looking, not by reading
	# the map: it gets its pick shape and nothing on either map.
	if _map_authored:
		return
	# Sized for the map cameras, not the world: 0.6 metres was a third of a
	# pixel on the full map.
	var map_marker: MeshInstance3D = MapMarkerDisc.build(
		"MapMarker", MAP_MARKER_RADIUS, _marker_colour())
	map_marker.position.y = 4.0
	add_child(map_marker)

## The click target. A pick shape cut to the ring rather than to the object was
## fine while every object was a ring; a notice board is two metres of board a
## player aims at, and an ore seam is knee high, so the shape follows the model
## the registry measured.
##
## A patch node states its footprint, and is picked over the patch rather than
## a 0.9 m cylinder at its centre: a box of that length and width, turned with
## the model, so a 3 m row segment is clickable end to end and the row beside
## it is not.
func _add_pick_shape(height: float) -> void:
	var standing: float = maxf(height, 1.2)
	var collision := CollisionShape3D.new()
	collision.name = "PickShape"
	var footprint := _footprint()
	if footprint.is_empty():
		var shape := CylinderShape3D.new()
		shape.radius = 0.9
		shape.height = standing
		collision.shape = shape
	else:
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(float(footprint[0]), FOOTPRINT_PICK_MINIMUM), standing,
			maxf(float(footprint[1]), FOOTPRINT_PICK_MINIMUM))
		collision.shape = box
		collision.rotation.y = deg_to_rad(float(presentation.yaw)) if _stated_number("yaw") \
			else _model_yaw
	collision.position = Vector3(_model_offset.x, standing * 0.5, _model_offset.z)
	add_child(collision)
