shader_type spatial;
render_mode world_vertex_coords;
// Paints glass, lights, gaps and trim onto the meshes from cars.gd.

#include "world.gdshaderinc"

uniform vec3 paint : source_color;
uniform int kind; // as in cars.gd
uniform float brake = 0.0;
uniform int blinker = 0; // -1 left, 1 right, 2 both
uniform float spin = 0.0; // wheel angle
uniform float rolling = 1.0; // 0 when parked, 1 when the spokes blur together

const int SHELL = 0;
const int CABIN = 1;
const int NOSE = 2;
const int TAIL = 3;
const int WHEEL = 4;
const int TRIM = 5;
const int CARGO = 7;
const int BMW = 0;
const int SUV = 2;
const int VAN = 3;
const int TRUCK = 4;

const vec3 BLACK = vec3(0.012);

void vertex() {
	VERTEX = to_road(VERTEX);
}

// 1 inside, antialiased.
float inside(float d) {
	float soft = max(fwidth(d), 1e-4);
	return clamp(0.5 - d / soft, 0.0, 1.0);
}

float box(vec2 p, vec2 middle, vec2 half_size, float corner) {
	vec2 q = abs(p - middle) - half_size + corner;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
}

float segment(vec2 p, vec2 a, vec2 b, float thick) {
	vec2 along_it = b - a;
	return length(p - a - along_it * clamp(dot(p - a, along_it) / dot(along_it, along_it), 0.0, 1.0)) - thick;
}

float badge(vec2 p) {
	float d = segment(p, vec2(0.0), vec2(0.0, 0.05), 0.006);
	d = min(d, segment(p, vec2(0.0, 0.05), vec2(0.022, 0.018), 0.006));
	d = min(d, segment(p, vec2(0.022, 0.018), vec2(0.044, 0.05), 0.006));
	d = min(d, segment(p, vec2(0.044, 0.05), vec2(0.044, 0.0), 0.006));
	d = min(d, segment(p, vec2(0.066, 0.05), vec2(0.096, 0.05), 0.006));
	d = min(d, segment(p, vec2(0.096, 0.05), vec2(0.078, 0.028), 0.006));
	d = min(d, segment(p, vec2(0.078, 0.028), vec2(0.097, 0.014), 0.006));
	return min(d, segment(p, vec2(0.097, 0.014), vec2(0.066, 0.0), 0.006));
}

void fragment() {
	int part = int(UV2.y + 0.5);
	vec3 color = paint;
	vec3 light = vec3(0.0);
	float metal = 0.35;
	float rough = 0.32;
	float coat = 1.0;
	float shiny = 0.5;

	float trim = 0.0; // black plastic
	float glass = 0.0;
	float gap = 0.0; // panel gaps

	if (part == SHELL) {
		float x = abs(UV.x);
		float y = UV.y;
		float z = UV2.x;
		float side = step(0.5, abs((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).x));
		float sill = kind == BMW ? 0.27 : (kind == SUV ? 0.45 : 0.3);
		trim = inside(y - sill);
		if (kind == BMW) {
			// Front door, rear door, bonnet and boot shuts.
			gap = side * max(max(inside(abs(z + 0.72 - y * 0.08) - 0.005), inside(abs(z - 0.32) - 0.005)), inside(abs(z - 1.02 + (y - 0.6) * 0.5) - 0.005) * step(0.62, y));
			gap = max(gap, (1.0 - side) * inside(abs(z - 1.83) - 0.006));
		} else {
			gap = side * max(inside(abs(z + 0.6) - 0.006), inside(abs(z - 0.5) - 0.006));
		}
	} else if (part == CABIN) {
		// UV runs -1 to 1 across and along the outline; the screens are at its ends.
		float x = abs(UV.x);
		float z = UV.y;
		float y = UV2.x;
		float base = kind == BMW ? 0.95 : (kind == SUV ? 1.13 : (kind == VAN ? 1.2 : (kind == TRUCK ? 1.35 : 0.98)));
		float top = kind == BMW ? 1.33 : (kind == SUV ? 1.6 : (kind == VAN ? 1.75 : (kind == TRUCK ? 2.1 : 1.36)));
		float up = (y - base) / (top - base);
		float band = max(-up, up - 1.0) * (top - base);
		float back_end = kind == VAN ? -0.35 : (kind == SUV ? 0.93 : 0.8);
		float side_glass = max(band, max(-0.86 - z, z - back_end) * 1.1);
		float screen = max(band - 0.02, (x - 0.86) * 0.7);
		float on_side = step(abs(z), 0.965) * step(0.9, x);
		float frame = mix(screen, side_glass, on_side);
		trim = inside(frame - 0.018);
		glass = inside(frame);
		// Pillar between the doors.
		glass *= 1.0 - on_side * inside(abs(z - 0.02) - 0.03);
		if (z > 0.9 && kind != TRUCK) {
			light = vec3(1.0, 0.02, 0.01) * inside(box(vec2(UV.x, y), vec2(0.0, top + 0.015), vec2(0.2, 0.008), 0.004)) * (0.2 + 3.0 * brake);
		}
	} else if (part == TAIL) {
		vec2 p = vec2(abs(UV.x), UV.y);
		float lens;
		float led;
		vec2 plate = vec2(0.0, 0.58);
		if (kind == BMW) {
			lens = box(p, vec2(0.63, 0.815), vec2(0.25, 0.055), 0.03);
			led = min(box(p, vec2(0.6, 0.785), vec2(0.2, 0.011), 0.01), box(p, vec2(0.79, 0.82), vec2(0.014, 0.045), 0.01));
			led = min(led, box(p, vec2(0.54, 0.835), vec2(0.13, 0.006), 0.005));
			gap = inside(abs(p.y - 0.715) - 0.005);
			// Diffuser with fins and four pipes.
			float under = min(box(p, vec2(0.0, 0.27), vec2(0.66, 0.11), 0.05), p.y - 0.23);
			trim = inside(under);
			color = mix(color, vec3(0.45), inside(badge(UV - vec2(0.42, 0.93))));
			for (int i = 0; i < 2; i++) {
				float pipe = length(p - vec2(0.41 + 0.135 * float(i), 0.29));
				if (pipe < 0.062) {
					color = mix(vec3(0.004), vec3(0.6), inside(0.046 - pipe));
					trim = 0.0;
					metal = 0.9;
					rough = 0.2;
				}
			}
			trim = max(trim, inside(box(p, vec2(0.74, 0.44), vec2(0.035, 0.09), 0.03))); // side vents
			if (p.y < 0.36 && abs(fract(p.x * 8.0) - 0.5) < 0.06 && p.x < 0.3) {
				color = vec3(0.05);
				trim = 0.0;
			}
		} else if (kind == SUV) {
			lens = box(p, vec2(0.76, 0.92), vec2(0.1, 0.13), 0.04);
			led = box(p, vec2(0.8, 0.92), vec2(0.018, 0.11), 0.015);
			led = min(led, box(p, vec2(0.0, 0.93), vec2(0.7, 0.008), 0.005));
			trim = inside(p.y - 0.52);
			plate.y = 0.74;
		} else if (kind == VAN) {
			lens = box(p, vec2(0.87, 0.85), vec2(0.06, 0.17), 0.03);
			led = box(p, vec2(0.87, 0.9), vec2(0.04, 0.05), 0.02);
			trim = inside(p.y - 0.45);
			gap = inside(p.x - 0.006);
			plate = vec2(0.0, 0.62);
		} else {
			lens = box(p, vec2(0.62, 0.8), vec2(0.21, 0.075), 0.03);
			led = box(p, vec2(0.66, 0.8), vec2(0.13, 0.04), 0.03);
			gap = inside(abs(p.y - 0.68) - 0.005);
			trim = inside(p.y - 0.36);
		}
		float number = inside(box(UV, plate, vec2(0.26, 0.06), 0.015));
		color = mix(color, vec3(0.6, 0.6, 0.56), number);
		// Dark lettering, too small to read.
		color = mix(color, vec3(0.05), number * step(abs(UV.y - plate.y), 0.032) * step(abs(UV.x), 0.21) * step(0.35, fract(UV.x * 17.0)));
		trim = max(trim, inside(box(UV, plate, vec2(0.275, 0.075), 0.02))) * (1.0 - number);
		float lit = inside(lens);
		color = mix(color, vec3(0.13, 0.004, 0.006), lit);
		trim *= 1.0 - lit;
		light = vec3(1.0, 0.03, 0.015) * inside(led) * (1.3 + 5.0 * brake);
		light += vec3(1.0, 0.02, 0.01) * lit * (0.04 + 0.8 * brake);
		if (blinker == 2 || blinker != 0 && UV.x * float(blinker) > 0.0) {
			float flash = step(0.45, fract(TIME * 1.5)) * lit * smoothstep(0.55, 0.6, p.x);
			light = mix(light, vec3(1.0, 0.3, 0.0) * 2.0, flash);
		}
	} else if (part == NOSE) {
		vec2 p = vec2(abs(UV.x), UV.y);
		trim = inside(kind == BMW ? min(box(p, vec2(0.14, 0.45), vec2(0.11, 0.18), 0.05), p.y - 0.27) : box(p, vec2(0.0, 0.45), vec2(0.5, 0.1), 0.04));
		light = vec3(1.0, 0.95, 0.85) * inside(box(p, vec2(0.6, 0.56), vec2(0.13, 0.03), 0.02)) * 3.0;
	} else if (part == WHEEL) {
		float r = length(UV);
		metal = 0.0;
		coat = 0.0;
		rough = 0.85;
		color = vec3(0.018);
		if (r < 1.02) {
			float turn = atan(UV.y, UV.x) + spin;
			float spokes = kind == BMW ? 10.0 : 5.0;
			float spoke = smoothstep(0.5, 0.62, abs(fract(turn * spokes / TAU) - 0.5) * 2.0 + 0.12 * (1.0 - r));
			spoke = mix(spoke, 0.45, rolling);
			spoke = max(spoke, max(smoothstep(0.88, 0.92, r), 1.0 - smoothstep(0.16, 0.2, r)));
			color = mix(vec3(0.01), kind == BMW ? vec3(0.22, 0.22, 0.23) : vec3(0.42), spoke);
			metal = 0.8 * spoke;
			rough = 0.35;
		}
	} else if (part == TRIM) {
		trim = 1.0;
	} else if (part == CARGO) {
		vec2 p = vec2(abs(UV.x), UV.y);
		color = vec3(0.62, 0.61, 0.58);
		metal = 0.0;
		rough = 0.55;
		coat = 0.0;
		if (UV2.x > 4.19) { // rear doors
			gap = max(inside(p.x - 0.008), inside(abs(p.x - 0.45) - 0.012) * step(1.0, p.y));
			gap = max(gap, inside(0.05 - min(1.2 - p.x, 3.295 - p.y)) * 0.5);
			color = mix(color, vec3(0.5, 0.03, 0.02), step(p.y, 1.06) * step(0.5, fract(UV.x * 2.5)));
			light = vec3(1.0, 0.03, 0.015) * inside(box(p, vec2(0.95, 0.94), vec2(0.16, 0.04), 0.02)) * 2.0;
			light += vec3(1.0, 0.03, 0.015) * inside(length(p - vec2(1.05, 3.2)) - 0.035) * 1.5;
		} else {
			color *= 0.93 + 0.07 * step(0.03, fract(UV2.x * 1.2));
		}
	}

	color = mix(color, BLACK, max(trim, gap * 0.9));
	metal *= 1.0 - trim;
	rough = mix(rough, 0.45, trim);
	coat *= 1.0 - max(trim, gap);
	// Tinted glass: nearly black itself, so what shows is the sky in it.
	color = mix(color, vec3(0.1, 0.11, 0.12), glass);
	metal = mix(metal, 0.75, glass);
	rough = mix(rough, 0.04, glass);

	ALBEDO = color;
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = shiny;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = 0.04;
	EMISSION = light;
}
