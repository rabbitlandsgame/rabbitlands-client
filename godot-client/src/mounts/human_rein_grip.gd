extends RefCounted
## The rein comes up between the forefinger and thumb. Leave room for
## one leather strap while keeping the other fingers together.
const FRAMES := preload("res://src/actors/human_hand_frames.gd")

static func pose_for(male: bool) -> Dictionary:
	var hand := FRAMES.MALE_BRACED if male else FRAMES.FEMALE_BRACED
	var thumb := FRAMES.MALE_RIDING if male else FRAMES.FEMALE_RIDING
	var hold := hand.slice(0, 12) + thumb
	return FRAMES.pose(hold, hold, 0.0)
