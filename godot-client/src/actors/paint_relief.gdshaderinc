// Project a height field into the moving tangent plane. Texture derivatives
// follow folds and existing UV seams, including a sleeve rotating at the elbow.
vec3 worn_normal(vec3 normal, vec3 vertex, float height) {
	vec3 dx = dFdx(vertex);
	vec3 dy = dFdy(vertex);
	vec3 x = cross(dy, normal);
	vec3 y = cross(normal, dx);
	float det = dot(dx, x);
	vec3 slope = (dFdx(height) * x + dFdy(height) * y) * sign(det) / max(abs(det), 0.00000001);
	return normalize(normal - slope / max(1.0, length(slope) * 2.65));
}
