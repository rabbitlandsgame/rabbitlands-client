extends "res://src/ui/combat_feedback.gd"
## Record the final HUD drawing commands after camera projection and clipping.
var marks := []

func _marker(point: Vector2, shape: PackedVector2Array, color: Color) -> void:
	marks.append([point, shape.size(), color])
