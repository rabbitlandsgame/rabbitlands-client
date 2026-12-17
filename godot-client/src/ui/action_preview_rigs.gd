extends RefCounted
## Only one book tab is visible at a time. Let the active stage own this
## pair, including their imported poses and assembled equipment.
var source: ReplicatedActor3D
var target: ReplicatedActor3D
var _contact := -1.0

## The two previews share their actors. Clear any opponent's weapon and
## pending reaction when a new selection takes over, even during a swing.
func reset_target(armed := false) -> void:
	_contact = -1.0
	target.apply_equipment_visuals({0: 114} if armed else {})
	target.play_action(&"combat_idle", true)

func queue_reaction(at: float) -> void:
	_contact = at

## Use the preview clock, so pause, replay and a tab change cannot leave
## a timer behind. Only this isolated recipient plays a simulated hit.
func advance_reaction(clock: float) -> void:
	if _contact >= 0.0 and clock >= _contact:
		_contact = -1.0
		if target.visible:
			target.play_action(&"pain", true)

func attach(stage: Node3D) -> void:
	if is_instance_valid(source) and is_instance_valid(target):
		if source.get_parent() != stage:
			source.end_charge_leap()
			source.reparent(stage, false)
			target.reparent(stage, false)
		return
	var models: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/models.json"))
	var animations: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/animations/luminous.json"))
	var equipment: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/actors/equipment.json"))
	for index: int in 2:
		var actor := ReplicatedActor3D.new()
		stage.add_child(actor)
		# Give the preview actors opposing quarter turns in the same units
		# as live actors. Landing wakes the position and facing controller.
		var facing := 16384 if index == 0 else -16384
		var errors := actor.configure({"actor_id": 900001 + index, "x": 0, "y": 0, "rotation": facing,
			"appearance": {"hair": 1}, "equipment_visuals": {}},
			CoordinateAdapter.new({"walkingHeight": 0.0}), models.models["greyhaven_male" if index == 0 else "glasswarden_male"], animations, equipment)
		if not errors.is_empty(): push_error("Action preview: " + str(errors))
		# configure() builds the rig. Only a server snapshot would latch
		# combat state, and these actors never receive a snapshot.
		actor._in_combat = true
		actor.set_physics_process(false)
		if index == 0: source = actor
		else: target = actor
