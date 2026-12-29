shader_type spatial;
render_mode world_vertex_coords;
// PBR material for barriers and posts.

#include "world.gdshaderinc"

uniform vec3 albedo : source_color;
uniform sampler2D picture : source_color, hint_default_white, filter_linear_mipmap;
uniform float glow = 0.0;
uniform float metallic = 0.0;
uniform float roughness = 0.8;

void vertex() {
	VERTEX = to_road(VERTEX);
}

void fragment() {
	vec3 color = albedo * texture(picture, UV).rgb;
	ALBEDO = color;
	EMISSION = color * glow;
	METALLIC = metallic;
	ROUGHNESS = roughness;
}
