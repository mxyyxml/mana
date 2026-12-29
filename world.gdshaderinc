// Shape of the world, shared by every shader. Meshes are placed on a straight,
// flat road (x across, -z ahead, y = 0 at the surface); to_road() bends, banks and
// bumps them. The constants here are mirrored in main.gd.

global uniform vec2 road_phase; // where the player is in each curve wave
global uniform vec2 road_size;
global uniform vec2 road_length;
global uniform float road_s; // metres driven, wrapped to ROAD_PERIOD

const float ROAD_PERIOD = 1200.0; // everything procedural repeats after this many metres
const float ROAD_HALF = 10.2;
const float LANE_WIDTH = 3.6;
const float LANES_HALF = 7.2;
const float BANK = 25.0;
const vec3 BUMP_SIZE = vec3(0.05, 0.03, 0.015);
const vec3 BUMP_WAVES = vec3(37.0, 71.0, 113.0); // whole waves per ROAD_PERIOD

// Distance along the road of a point at world z. Always positive.
float along(float z) {
	return road_s - z + ROAD_PERIOD;
}

// Sideways offset of the centreline at world z, relative to the player's heading.
float road_bend(float z) {
	vec2 ahead = -z / road_length;
	vec2 bend = road_size * (sin(road_phase + ahead) - sin(road_phase) - cos(road_phase) * ahead);
	return bend.x + bend.y;
}

// Height of the banked, bumpy surface at pre-bend x and world z. Fades out past the barriers.
float road_height(float x, float z) {
	vec2 c = road_size * sin(road_phase - z / road_length) / (road_length * road_length);
	float bank = (c.x + c.y) * BANK * clamp(x, -ROAD_HALF, ROAD_HALF);
	float bump = dot(BUMP_SIZE, sin(along(z) * 6.2831853 / ROAD_PERIOD * BUMP_WAVES));
	return (bank + bump) * (1.0 - smoothstep(ROAD_HALF, 40.0, abs(x)));
}

// World-space vertex on the straight road -> where it really is.
vec3 to_road(vec3 v) {
	return v + vec3(road_bend(v.z), road_height(v.x, v.z), 0.0);
}

float cell_hash(ivec2 c) {
	uint h = uint(c.x) * 374761393u + uint(c.y) * 668265263u;
	h = (h ^ (h >> 13u)) * 1274126177u;
	return float((h ^ (h >> 16u)) & 65535u) / 65535.0;
}

// Smooth value noise, 0 to 1. p.y must be positive; it repeats every `period` cells,
// so for noise along the road use p.y = along(z) / size with period = ROAD_PERIOD / size.
float value_noise(vec2 p, int period) {
	ivec2 i = ivec2(floor(p));
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	int y0 = i.y % period;
	int y1 = (i.y + 1) % period;
	return mix(
		mix(cell_hash(ivec2(i.x, y0)), cell_hash(ivec2(i.x + 1, y0)), f.x),
		mix(cell_hash(ivec2(i.x, y1)), cell_hash(ivec2(i.x + 1, y1)), f.x), f.y);
}

// Terrain height outside the barriers at pre-bend x and along-road s.
float ground_height(float x, float s) {
	float out_by = max(abs(x) - 13.0, 0.0);
	float low = value_noise(vec2(x, s) / 40.0, 30) * 9.0 + value_noise(vec2(x, s) / 12.0, 100) * 1.5;
	float ridge = value_noise(vec2(x, s) / 200.0, 6) * 45.0;
	return -0.2 + low * smoothstep(0.0, 60.0, out_by) + ridge * smoothstep(60.0, 400.0, out_by);
}
