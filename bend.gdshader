shader_type spatial;
render_mode world_vertex_coords;
// Bends the straight world sideways to follow the road's centreline.
// Matches the sum of sines described by CURVE_* in main.gd.

global uniform vec2 road_phase;
global uniform vec2 road_size;
global uniform vec2 road_length;

uniform vec3 albedo : source_color;
uniform float glow = 0.0;
uniform float metallic = 0.0;
uniform float roughness = 1.0;

void vertex() {
	vec2 ahead = -VERTEX.z / road_length;
	vec2 bend = road_size * (sin(road_phase + ahead) - sin(road_phase) - cos(road_phase) * ahead);
	VERTEX.x += bend.x + bend.y;
}

void fragment() {
	ALBEDO = albedo;
	EMISSION = albedo * glow;
	METALLIC = metallic;
	ROUGHNESS = roughness;
}
