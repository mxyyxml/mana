shader_type spatial;
render_mode world_vertex_coords;
// PBR material for cars, barriers and posts.

#include "world.gdshaderinc"

uniform vec3 albedo : source_color;
uniform float glow = 0.0;
uniform float metallic = 0.0;
uniform float roughness = 0.8;
uniform float clearcoat = 0.0;

void vertex() {
	VERTEX = to_road(VERTEX);
}

void fragment() {
	ALBEDO = albedo;
	EMISSION = albedo * glow;
	METALLIC = metallic;
	ROUGHNESS = roughness;
	CLEARCOAT = clearcoat;
	CLEARCOAT_ROUGHNESS = 0.05;
}
