extends SceneTree
## Exercise a real terrain collider on both an island and a streamed neighbour.
var failures := 0


func _init() -> void:
	call_deferred("_run")


func _expect(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)


func _run() -> void:
	var rig := IsometricCameraController.new()
	var camera := Camera3D.new()
	camera.name = "Camera"
	rig.add_child(camera)
	camera.owner = rig
	camera.unique_name_in_owner = true
	root.add_child(rig)
	var slope := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12, 7, 2)
	shape.shape = box
	slope.add_child(shape)
	root.add_child(slope)
	slope.position = Vector3(0, 3, 10)
	slope.collision_layer = 8
	var space := root.world_3d.direct_space_state
	var step := 1.0 / 60.0
	for layer: int in [8, 16]:
		slope.collision_layer = layer
		slope.name = "Walk_bridge_WalkSurfaceCollision"
		await physics_frame
		await physics_frame
		rig.yaw_degrees = 0
		rig.pitch_degrees = -20
		rig.distance = 17
		rig.set_focus(Vector3.ZERO)
		var chosen := camera.transform
		rig.clear_terrain(space, 24, step)
		_expect(camera.transform == chosen, "Bridges keep their normal framing")
		slope.name = ("Terrain_island" if layer == 8 else "StreamView_preview__Terrain_adjacent") + "_WalkSurfaceCollision"
		rig.clear_terrain(space, 24, step)
		var raised := camera.position.y
		_expect(raised > 9.0, "Rise above terrain on layer " + str(layer))
		_expect(is_equal_approx(camera.position.length(), 17.0), "Keep the orbit distance")
		_expect(rig.pitch_degrees == -20.0 and rig.yaw_degrees == 0.0 and rig.distance == 17,
			"Keep the player's pitch, heading and zoom")
		var line := PhysicsRayQueryParameters3D.create(Vector3.UP * 1.2, camera.position, 24)
		_expect(space.intersect_ray(line).is_empty(), "Clear line to the actor")
		# A bridge nearer than the crest must not mask the hillside.
		var deck := slope.duplicate() as StaticBody3D
		deck.name = "Walk_viaduct_WalkSurfaceCollision"
		root.add_child(deck)
		deck.position.z = 4.0
		await physics_frame
		await physics_frame
		rig.reset_follow_offset()
		rig.set_focus(Vector3.ZERO)
		rig.clear_terrain(space, 24, step)
		_expect(is_equal_approx(camera.position.y, raised), "Clear terrain beyond a bridge")
		deck.free()
		rig.yaw_degrees = 90
		rig.set_focus(Vector3.ZERO)
		rig.clear_terrain(space, 24, step)
		_expect(camera.position.y < raised and camera.position.y > chosen.origin.y,
			"Ease down when turning away from the ridge")
		for frame: int in 60:
			rig.set_focus(Vector3.ZERO)
			rig.clear_terrain(space, 24, step)
		_expect(is_equal_approx(camera.position.y, chosen.origin.y), "Return to requested pitch")
		rig.yaw_degrees = 0
		rig.set_focus(Vector3.ZERO)
		rig.clear_terrain(space, 24, step)
		rig.set_focus(Vector3(30.0, 0.0, 0.0))
		rig.clear_terrain(space, 24, step)
		_expect(camera.transform.is_equal_approx(chosen), "No camera lift after a teleport")
		rig.follow_offset = Vector3.RIGHT
		rig.set_focus(Vector3.LEFT)
		rig.clear_terrain(space, 24, step)
		_expect(camera.transform.is_equal_approx(chosen), "Keep a cinematic handoff")
		rig.reset_follow_offset()
	# A bank just outside the centre ray can still cut one side of the
	# view. Approach laterally at mounted speed, then stop beside it.
	slope.name = "Walk_Terrain_ridge_WalkSurfaceCollision"
	slope.position = Vector3(6.35, 3, 10)
	rig.set_focus(Vector3(-1.1, 0, 0))
	await physics_frame
	await physics_frame
	rig.clear_terrain(space, 24, step)
	var resting := camera.position.y
	rig.set_focus(Vector3(-1.0, 0, 0))
	rig.clear_terrain(space, 24, step)
	var raised_degrees := rad_to_deg(asin(camera.position.y / rig.distance))
	var base_degrees := rad_to_deg(asin(resting / rig.distance))
	_expect(raised_degrees > base_degrees and raised_degrees <= base_degrees + 0.501,
		"mounted approach starts early and limits the predicted lift to half a degree at 60 fps")
	rig.set_focus(Vector3.ZERO)
	rig.clear_terrain(space, 24, step)
	_expect(camera.position.y > 9.0, "the near-plane edge clears a bank missed by the centre ray")
	slope.free()
	rig.free()
	print("Terrain orbit failures ", failures)
	quit(int(failures != 0))
