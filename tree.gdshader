shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

#include "world.gdshaderinc"

const float GLOW_DEPTH = 2.0; // metres of needles the sun shines through

varying float tint;
varying float height;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	tint = INSTANCE_CUSTOM.x;
	height = UV2.x;
	VERTEX.y += ground_height(root.x, along(root.z)) - 0.15;
	float gust = sin(TIME * 0.9 + tint * 6.0) + 0.4 * sin(TIME * 2.3 + tint * 40.0);
	VERTEX.xz += vec2(0.25, 0.12) * gust * height * height;
	VERTEX = to_road(VERTEX);
	// Only the sun's shadow camera is orthographic. Push the crown away from the sun there:
	// its shadow lands in the same place, but its own outer needles stay lit and glow.
	if (PROJECTION_MATRIX[3][3] == 1.0 && UV.y >= 0.0) {
		VERTEX -= INV_VIEW_MATRIX[2].xyz * GLOW_DEPTH;
	}
}

void fragment() {
	// cull_disabled flips normals on back faces; keep the crown's soft outward ones.
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
	if (UV.y < 0.0) {
		ALBEDO = vec3(0.09, 0.055, 0.035);
	} else {
		float near = 1.0 - smoothstep(30.0, 110.0, -VERTEX.z);
		vec2 needles = vec2(UV.x * 90.0, UV.y * 9.0 + tint * 50.0 + height * 40.0 + 1.0);
		float n = value_noise(needles, 4096);
		// Frayed branch ends.
		if (UV.y + (n - 0.35) * 0.55 * near > 1.0) {
			discard;
		}
		vec3 color = mix(vec3(0.03, 0.07, 0.035), vec3(0.1, 0.115, 0.03), tint * tint);
		color *= mix(1.0, 0.45 + 1.1 * n, near);
		float open = smoothstep(-0.1, 1.0, UV.y) * mix(0.45, 1.0, height); // baked occlusion
		ALBEDO = color * open;
		AO = open;
		BACKLIGHT = vec3(3.5, 2.8, 0.8) * open * open;
		SSS_STRENGTH = 0.4;
	}
}
