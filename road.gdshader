shader_type spatial;
render_mode world_vertex_coords;
// Worn asphalt: tyre ruts, standing water that mirrors the scene, painted lines.

#include "world.gdshaderinc"

uniform sampler2D mirror : filter_linear, repeat_disable, hint_default_black; // from reflection.gd
uniform mat4 mirror_matrix;

const float RUT_WIDTH = 0.3;
const float RUT_DEPTH = 0.022;

varying vec2 straight; // x and z before bending
varying vec4 mirror_pos;

void vertex() {
	float x = VERTEX.x;
	float z = VERTEX.z;
	// A varying of along(z) makes Compatibility's depth prepass round differently: white specks.
	straight = vec2(x, z);
	NORMAL = normalize(vec3(
		road_height(x - 0.5, z) - road_height(x + 0.5, z), 1.0,
		road_height(x, z - 0.5) - road_height(x, z + 0.5)));
	VERTEX = to_road(VERTEX);
	// Projecting the banked surface itself keeps reflections joined to the wheels.
	mirror_pos = mirror_matrix * vec4(VERTEX, 1.0);
}

// `cells` is noise cells per metre; cells.y must divide ROAD_PERIOD into whole cells.
float road_noise(vec2 p, vec2 cells) {
	return value_noise(p * cells, int(round(ROAD_PERIOD * cells.y)));
}

// Height of the stones in metres.
float stones(vec2 p) {
	return road_noise(p, vec2(70.0, 50.0)) * 0.0025 + road_noise(p, vec2(24.0, 16.0)) * 0.004;
}

// How much of a pixel `size` wide is within half_width of a line at distance d.
float stripe(float d, float half_width, float size) {
	return clamp((half_width - d) / size + 0.5, 0.0, 1.0) * min(2.0 * half_width / size, 1.0);
}

void fragment() {
	vec2 road = vec2(straight.x, along(straight.y));
	vec2 pixel = max(fwidth(road), vec2(1e-4));
	float close = 1.0 - smoothstep(0.02, 0.09, pixel.y); // stones would shimmer beyond this

	float patches = road_noise(road, vec2(0.5, 0.1)) * 0.6 + road_noise(road, vec2(2.5, 0.5)) * 0.4;
	float puddles = road_noise(road, vec2(0.27, 0.05)) * 0.75 + road_noise(road, vec2(3.0, 0.75)) * 0.25;
	float streaks = road_noise(road, vec2(14.0, 0.25)) * (1.0 - smoothstep(0.03, 0.1, pixel.x));

	// Two ruts per lane. from_rut is signed so that the slope comes out of the same bell curve.
	float in_lane = mod(road.x + LANES_HALF, LANE_WIDTH) - LANE_WIDTH / 2.0;
	float from_rut = (abs(in_lane) - 0.8) / RUT_WIDTH;
	float rut = exp(-from_rut * from_rut) * step(abs(road.x), LANES_HALF);
	float slope_x = 2.0 * RUT_DEPTH / RUT_WIDTH * from_rut * rut * sign(in_lane);

	float fill = puddles + rut * 0.32;
	float water = smoothstep(0.88, 0.93, fill);
	float damp = smoothstep(0.72, 0.9, fill);

	vec2 slope = vec2(slope_x, 0.0);
	float stone = 0.5;
	if (close > 0.0) {
		float h = stones(road);
		stone = mix(0.5, h / 0.0065, close);
		vec2 e = max(pixel, vec2(0.006));
		slope += (vec2(stones(road + vec2(e.x, 0.0)), stones(road + vec2(0.0, e.y))) - h) / e * close * (1.0 - 0.5 * rut);
	}
	slope *= 1.0 - water;
	slope += (vec2(patches, streaks) - 0.5) * 0.004 * water;
	vec3 tilt = mat3(VIEW_MATRIX) * vec3(-slope.x, 0.0, slope.y);
	NORMAL = normalize(NORMAL + tilt);

	vec3 color = mix(vec3(0.05, 0.05, 0.053), vec3(0.125, 0.12, 0.112), patches);
	color *= mix(0.55, 1.45, stone) * (0.9 + 0.2 * streaks);
	color *= 1.0 - 0.45 * rut;
	color *= 1.0 - 0.5 * damp;
	float rough = mix(0.92, 0.68, rut);

	// Lane lines every LANE_WIDTH: solid at the edges, dashed 4 m in 12 between.
	float line = round(road.x / LANE_WIDTH);
	float dash = stripe(abs(mod(road.y, 12.0) - 6.0), 2.0, pixel.y);
	dash = mix(dash, 1.0 / 3.0, smoothstep(4.0, 12.0, pixel.y));
	float paint = stripe(abs(road.x - line * LANE_WIDTH), 0.075, pixel.x);
	paint *= abs(line) < 1.5 ? dash : step(abs(line), 2.5);
	paint *= 1.0 - 0.7 * smoothstep(0.5, 0.8, road_noise(road, vec2(18.0, 6.0)) * 0.6 + patches * 0.4);
	color = mix(color, vec3(0.62, 0.6, 0.55) * mix(0.8, 1.1, stone), paint);
	rough = mix(rough, 0.6, paint);

	ALBEDO = color;
	SPECULAR = mix(0.5, 1.0, damp); // twice real water, or puddles read as black holes
	ROUGHNESS = mix(mix(rough, 0.35, damp), 0.04, water);

	// RADIANCE replaces the sky's reflection before the engine applies Fresnel.
	vec2 uv = mirror_pos.xy / mirror_pos.w * vec2(0.5, -0.5) + 0.5 + tilt.xy * 0.25;
	float blur = 0.012 * (1.0 - water);
	vec3 seen = texture(mirror, uv).rgb * 0.4;
	for (int i = -1; i <= 1; i += 2) {
		seen += texture(mirror, uv + vec2(0.3, 1.0) * blur * float(i)).rgb * 0.15;
		seen += texture(mirror, uv + vec2(-0.6, 2.0) * blur * float(i)).rgb * 0.15;
	}
	RADIANCE = vec4(seen, max(damp, 0.35 * rut));
}
