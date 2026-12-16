shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "res://src/world/look/ground_brush.gdshaderinc"

// Paint the existing warm oak boxes and cut spokes in the wheel caps.
// Local metres keep both sides of the waiting cart in register.
uniform vec4 timber : source_color;
uniform bool wheel;
uniform bool gate;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	vec2 p = local.xy;
	float iron = 0.;
	float fastener = 0.;
	float wear = 1.;
	if (wheel) {
		p = local.xz;
		float radius = length(p);
		float spoke = abs(sin(atan(p.y, p.x + .0001) * 5.)) * radius;
		float aa = min(.04, .5 * length(fwidth(p)));
		iron = max(smoothstep(.59 - aa, .59 + aa, radius), 1. - smoothstep(.13, .16, radius));
		fastener = 1. - smoothstep(.055, .08, radius);
		if (radius > .17 && radius < .50 && spoke > .13) {
			discard;
		}
		wear = mix(1.16, .59, smoothstep(.075, .13, spoke) * (1. - smoothstep(.47, .53, radius)));
	} else if (gate) {
		p = local.yx;
		iron = smoothstep(1.24, 1.3, abs(p.x));
		wear = clamp(1. + .08 * p.x - .88 * abs(p.y), .45, 1.15);
	} else {
		float plank = abs(fract((p.y + .75) / .375) - .5);
		float strap = min(abs(abs(p.x) - 1.82), abs(abs(p.x) - .77));
		iron = max(1. - smoothstep(.055, .086, strap), smoothstep(.65, .70, abs(p.y)));
		fastener = 1. - smoothstep(.025, .050, length(vec2(strap, abs(p.y) - .56)));
		wear = (1.1 - .59 * smoothstep(.38, .50, plank)) * clamp(.95 + .28 * p.y, .61, 1.19);
	}
	float figure = brush(p * vec2(2., 8.));
	float grain = brush(p * vec2(3., 36.) + figure * .86);
	vec3 wood = timber.rgb * (.60 + grain * .54 + .28 * figure) * wear;
	vec3 band = vec3(.057, .051, .059) * (.65 + grain);
	ALBEDO = mix(mix(wood, band, iron), vec3(.51, .31, .10), fastener);
	METALLIC = iron * .42;
	ROUGHNESS = .81 - .34 * iron;
	SPECULAR = .25;
}
