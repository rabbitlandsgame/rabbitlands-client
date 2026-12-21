class_name GroundBag3D
extends StaticBody3D

## Preview terrain occupies layer 16. A bag must never catch a seam
## grounding ray, and neighbouring terrain must never win a bag pick.
const PICK_LAYER := 64
const PICK_OFFSET := 0.123
## Layer 2 is visible to the world camera and excluded by both map cameras.
const WORLD_VISUAL_LAYER := 2

const IsleArt := preload("res://src/world/isle_art.gd")

var bag_id: int = -1
var server_tile: Vector2i = Vector2i.ZERO
var grounded := false

func configure(dto: Dictionary, adapter: CoordinateAdapter) -> void:
	bag_id = int(dto.get("bag_id", -1))
	server_tile = Vector2i(int(dto.get("x", 0)), int(dto.get("y", 0)))
	name = "GroundBag_%d" % bag_id
	collision_layer = PICK_LAYER
	collision_mask = 0
	# Configure before the node enters the scene tree; its parent WorldRoot uses
	# the same authored coordinate space, so a local transform is correct here.
	# Centered on the tile like the actor who dropped it, who stands at the
	# tile's center - a bag at the corner sat half a tile away from its owner.
	position = adapter.tile_center(server_tile.x, server_tile.y)
	_build_visual()

func set_surface_height(height: float) -> void:
	# Preserve the pick capsule's anchor. The sack itself has a ground pivot.
	global_position.y = height + PICK_OFFSET
	grounded = true

func _build_visual() -> void:
	if get_child_count() > 0:
		return
	var sack := IsleArt.prop("T01")
	sack.name = "LootSack"
	sack.layers = WORLD_VISUAL_LAYER
	sack.position.y = -PICK_OFFSET
	add_child(sack)

	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 0.62
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.name = "BagPickShape"
	collision.shape = shape
	add_child(collision)
