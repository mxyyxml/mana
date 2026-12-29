shader_type spatial;
render_mode world_vertex_coords;
// Forest floor, with a gravel verge along the barriers.

#include "world.gdshaderinc"

const float MESH_ROW = 1400.0 / 181.0; // row spacing of the mesh built in main.gd
const float ROW = 8.0; // divides ROAD_PERIOD

varying vec2 at; // across, along

vec3 place(float x, float z) {
	// Tucked under the road, which is finer than this mesh.
	float tuck = 0.3 * (1.0 - smoothstep(8.0, ROAD_HALF, abs(x)));
	return to_road(vec3(x, ground_height(x, along(z)) - tuck, z));
}

void vertex() {
	// Rows ride with the terrain so the hills do not ripple, and columns bunch up near the road.
	float z = VERTEX.z * ROW / MESH_ROW + mod(road_s, ROW);
	float x = VERTEX.x * mix(0.25, 1.0, abs(VERTEX.x) / 700.0);
	at = vec2(x, along(z));
	VERTEX = place(x, z);
	NORMAL = normalize(cross(place(x, z + 1.0) - VERTEX, place(x + 1.0, z) - VERTEX));
}

// Noise with cells this many metres in size, fading to its mean before it gets finer than pixels.
float detail(vec2 size, float pixel) {
	float n = value_noise(at / size, int(round(ROAD_PERIOD / size.y)));
	return mix(n, 0.5, smoothstep(0.25, 0.9, pixel / min(size.x, size.y)));
}

void fragment() {
	float pixel = max(length(dFdx(at)), length(dFdy(at)));
	float patches = detail(vec2(8.0), pixel);
	float clumps = detail(vec2(0.8), pixel);
	float grain = detail(vec2(0.1), pixel);
	float needles = detail(vec2(0.1, 0.3), pixel);

	float grass = smoothstep(0.35, 0.65, patches * 0.6 + clumps * 0.4);
	float gravel = 1.0 - smoothstep(12.2, 13.6, abs(at.x) + (clumps - 0.5) * 2.0);
	vec3 soil = mix(vec3(0.06, 0.042, 0.028), vec3(0.17, 0.105, 0.055), needles);
	vec3 turf = mix(vec3(0.03, 0.055, 0.018), vec3(0.12, 0.14, 0.05), needles * 0.5 + clumps * 0.5);
	vec3 stone = vec3(0.24, 0.22, 0.2) * (0.4 + 1.2 * grain);
	ALBEDO = mix(mix(soil, turf, grass), stone, gravel) * (0.6 + 0.8 * clumps);
	ROUGHNESS = mix(0.95, 0.8, gravel);
	SPECULAR = 0.3;
	BACKLIGHT = vec3(0.3, 0.3, 0.08) * grass * (1.0 - gravel);

	// Bump mapping from screen derivatives of the detail height.
	float bump = clumps * 0.12 + grain * 0.03 * gravel;
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 rx = cross(dy, NORMAL);
	vec3 ry = cross(NORMAL, dx);
	float det = dot(dx, rx);
	NORMAL = normalize(abs(det) * NORMAL - sign(det) * (dFdx(bump) * rx + dFdy(bump) * ry));
}
