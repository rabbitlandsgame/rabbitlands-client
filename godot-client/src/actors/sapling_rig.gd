extends RefCounted
## The sprite's old humanoid rig had its hands in the branches, its hips
## just below the eyes and most of each claw attached to a thigh. Give
## the actual bark, crown and limbs their own joints. Keep the original
## mesh, skin and animation library available for any other use.
const Articulation := preload("res://src/actors/creature_articulation.gd")
const HEIGHT := .508
const JOINTS := [
	"stem", "trunk", "chest", "neck", "head", "crown",
	"arm_r", "elbow_r", "hand_r", "arm_l", "elbow_l", "hand_l",
	"thigh_r", "knee_r", "foot_r", "thigh_l", "knee_l", "foot_l",
]
const PARENT := [-1, 0, 1, 2, 3, 4, 2, 6, 7, 2, 9, 10, 0, 12, 13, 0, 15, 16]
# Bind-space pivots measured on the source, including its asymmetric
# wrists. The last digit curls inward on the right hand.
const P := [
	Vector3(0, -.208, .0), Vector3(0, -.196, .009), Vector3(0, -.115, .033),
	Vector3(0, -.034, .052), Vector3(0, .020, .067), Vector3(0, .225, .015),
	Vector3(-.088, -.075, .028), Vector3(-.205, -.173, .048), Vector3(-.286, -.234, .124),
	Vector3(.092, -.075, .028), Vector3(.184, -.179, .048), Vector3(.322, -.243, .095),
	Vector3(-.066, -.217, -.027), Vector3(-.115, -.315, .047), Vector3(-.126, -.432, -.029),
	Vector3(.066, -.217, -.027), Vector3(.117, -.317, .047), Vector3(.119, -.429, -.061),
]
const DATA := "res://data/actors/sapling_skin.json"
const TAG := "RL_Sapling_"

static func prepare(model: Node3D, rig: Skeleton3D) -> bool:
	return rig != null and rig.find_bone("head_leaf") >= 0 \
		and Articulation.prepare(model, rig, TAG, JOINTS, PARENT, P, HEIGHT, DATA, 9000)
