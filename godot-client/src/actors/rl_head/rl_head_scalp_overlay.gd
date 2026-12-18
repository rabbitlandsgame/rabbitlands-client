extends RefCounted
## Close cuts with a fitted scalp already taper toward the skin. The
## broader painted underlay would leave a second edge at the neck and ears.
## A mohawk leaves both sides completely bare, including the classic fit.
const NO_UNDERLAY := [
	"short_coils_male", "high_top_fade_male", "buzz_cut_female", "buzz_cut_male",
	"feathered_mohawk_female", "feathered_mohawk_male", "legacy:mohawk",
]


static func amount(resolved_style: String, haired: bool, under_hair: float) -> float:
	if not haired or resolved_style in NO_UNDERLAY:
		return 0.0
	return under_hair
