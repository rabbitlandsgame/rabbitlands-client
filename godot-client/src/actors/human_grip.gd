extends RefCounted
## Human equipment grip in local bone rotations. Keep each shaft centered
## in the palm as the fingers wrap around a narrow handle or a thick haft.
const LEFT_PALM := Vector3(.032, .081, 0.0)
const NOCK := Vector3(-.046, .098, .030)
const FRAMES := preload("res://src/actors/human_hand_frames.gd")

## Roll about the handle axis, in degrees. Discs and hanging chains
## must open away from the left forearm. On the right, the wide quillons
## of the greatsword and the curved bow limbs need extra sleeve clearance.
const MAIN_ROLL := {
	146: -28.0, # Flamberge Zweihander
	183: -54.0, # Folding Crescent Bow
	188: 6.0, # Living Vine Bow
}
const OFFHAND_ROLL := {
	177: 175.0, # Chain Morningstar
	187: 180.0, # Engraved War Chakram
	221: 149.0, # Chain Sickle
	224: -15.0, # Serpent Coil Whip
	226: 180.0, # Circular Ringblade
	237: 180.0, # Radiant Sun Disc Chakram
}

static func roll_degrees(part: int, visual: int) -> float:
	if part == 1:
		return OFFHAND_ROLL.get(visual, 0.0)
	return MAIN_ROLL.get(visual, 0.0) if part == 0 else 0.0

## Effective opening in millimeters per finger, index through pinky.
## Guard flares and tapers need a different curl at each pad. Shared
## offhand variants use the same handles as their main-hand counterparts.
## The fallback leaves 1 mm of room around the padded shield grip.
const RADII := [
	Vector4(17.2, 17.2, 16.2, 16.2), # 114
	Vector4(13.6, 13.6, 13.6, 13.6), # 115
	Vector4(17.1, 15.3, 15.5, 15.3), # 116
	Vector4(13.7, 14.3, 14.3, 14.1), # 117
	Vector4(16.6, 17.0, 17.2, 17.2), # 118
	Vector4(15.8, 15.4, 14.6, 14.4), # 119
	Vector4(15.8, 14.6, 14.4, 14.6), # 120
	Vector4(16.3, 16.9, 17.1, 17.1), # 121
	Vector4(14.8, 15.8, 15.8, 15.0), # 122
	Vector4(16.2, 16.2, 16.0, 14.4), # 123
	Vector4(15.9, 15.9, 16.1, 16.9), # 124
	Vector4(17.2, 15.6, 17.2, 17.2), # 125
	Vector4(16.4, 16.8, 17.0, 17.2), # 126
	Vector4(17.2, 14.6, 15.2, 15.2), # 127
	Vector4(14.2, 14.2, 16.6, 17.2), # 128
	Vector4(17.2, 17.2, 17.0, 17.0), # 129
	Vector4(13.8, 13.4, 16.2, 16.2), # 130
	Vector4(17.0, 17.2, 17.2, 17.2), # 131
	Vector4(17.2, 16.6, 16.6, 16.4), # 132
	Vector4(16.4, 16.8, 15.8, 17.2), # 133
	Vector4(16.8, 17.2, 17.2, 17.2), # 134
	Vector4(16.1, 16.1, 16.1, 16.1), # 135
	Vector4(17.0, 17.2, 17.2, 17.2), # 136
	Vector4(17.2, 17.0, 17.2, 17.2), # 137
	Vector4(15.8, 15.0, 17.2, 17.2), # 138
	Vector4(15.0, 15.2, 17.2, 17.2), # 139
	Vector4(15.8, 15.8, 15.8, 15.6), # 140
	Vector4(14.3, 14.9, 14.1, 16.1), # 141
	Vector4(15.8, 15.8, 15.8, 15.8), # 142
	Vector4(17.1, 14.9, 14.9, 15.9), # 143
	Vector4(13.9, 13.3, 12.9, 13.3), # 144
	Vector4(15.8, 15.8, 15.6, 15.0), # 145
	Vector4(13.2, 13.2, 13.6, 13.6), # 146
	Vector4(16.1, 15.9, 15.1, 15.3), # 147
	Vector4(13.6, 13.6, 13.6, 13.6), # 148
	Vector4(13.6, 13.6, 13.6, 13.6), # 149
	Vector4(12.2, 13.4, 13.6, 13.4), # 150
	Vector4(14.5, 14.7, 14.9, 14.9), # 151
	Vector4(16.1, 15.9, 16.1, 15.1), # 152
	Vector4(13.7, 14.1, 12.1, 12.1), # 153
	Vector4(13.4, 13.4, 13.6, 13.6), # 154
	Vector4(17.0, 17.2, 17.2, 17.2), # 155
	Vector4(13.6, 13.6, 13.6, 13.6), # 156
	Vector4(14.6, 14.8, 14.8, 14.8), # 157
	Vector4(17.2, 17.2, 16.8, 16.8), # 158
	Vector4(17.2, 17.2, 17.2, 17.2), # 159
	Vector4(17.2, 17.2, 17.2, 17.2), # 160
	Vector4(17.2, 17.2, 17.2, 17.2), # 161
	Vector4(17.1, 17.1, 17.1, 17.1), # 162
	Vector4(17.2, 17.2, 17.2, 17.2), # 163
	Vector4(13.5, 13.5, 13.5, 13.5), # 164
	Vector4(17.0, 17.0, 17.0, 17.0), # 165
	Vector4(14.8, 15.0, 13.8, 15.4), # 166
	Vector4(13.0, 13.8, 13.0, 15.2), # 167
	Vector4(15.4, 14.4, 14.6, 15.8), # 168
	Vector4(16.8, 16.2, 15.6, 14.6), # 169
	Vector4(13.4, 13.6, 13.6, 13.4), # 170
	Vector4(14.5, 17.4, 14.6, 13.6), # 171
	Vector4(13.6, 13.6, 13.6, 13.6), # 172
	Vector4(13.6, 13.2, 13.6, 13.6), # 173
	Vector4(15.8, 15.8, 15.6, 15.8), # 174
	Vector4(17.2, 17.2, 17.2, 17.0), # 175
	Vector4(14.4, 15.4, 15.8, 15.2), # 176
	Vector4(13.6, 13.6, 13.6, 13.6), # 177
	Vector4(15.0, 15.4, 16.2, 16.6), # 178
	Vector4(15.8, 16.2, 16.4, 16.4), # 179
	Vector4(14.8, 14.8, 15.8, 15.8), # 180
	Vector4(16.8, 17.2, 17.2, 17.2), # 181
	Vector4(15.6, 15.6, 14.8, 14.4), # 182
	Vector4(15.2, 15.6, 15.8, 15.8), # 183
	Vector4(15.2, 15.0, 16.4, 17.2), # 184
	Vector4(15.4, 15.0, 16.6, 17.2), # 185
	Vector4(16.3, 16.7, 16.9, 16.9), # 186
	Vector4(16.0, 16.6, 17.2, 17.2), # 187
	Vector4(15.8, 15.6, 15.2, 15.8), # 188
	Vector4(12.3, 12.7, 13.7, 13.7), # 189
	Vector4(12.6, 12.6, 13.6, 13.6), # 190
	Vector4(12.8, 15.8, 15.4, 13.8), # 191
	Vector4(16.6, 17.2, 17.2, 17.2), # 192
	Vector4(16.6, 16.6, 16.6, 16.4), # 193
]

static func pose_for(male: bool, side: String, visual: int) -> Dictionary:
	var radii := Vector4.ONE * 15.0
	if visual >= 114 and visual < 114 + RADII.size():
		radii = RADII[visual - 114]
	return pose_for_opening(male, side, radii)


static func pose_for_opening(male: bool, side: String, radii: Vector4) -> Dictionary:
	var slim := FRAMES.MALE_SLIM if male else FRAMES.FEMALE_SLIM
	var braced := FRAMES.MALE_BRACED if male else FRAMES.FEMALE_BRACED
	return FRAMES.finger_pose(slim, braced, (radii - Vector4.ONE * 11.5) / 6.5, side)
