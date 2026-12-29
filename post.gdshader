// Motion blur and film grade over the finished 3D picture. The blur works out how the
// road, and tree walls beside it, slide past the camera, so it needs no depth texture.
shader_type canvas_item;

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform vec3 eye;
uniform mat3 view;
uniform vec2 view_size; // half extents of the picture one metre from the camera
uniform float travel; // metres driven while the shutter is open
uniform vec4 car; // screen rectangle around the player: left, top, right, bottom

const float WALL = 12.0;
const float FAR = 300.0;
const int TAPS = 8;

float outside_car(vec2 at) {
	vec2 gap = max(car.xy - at, at - car.zw);
	return step(0.0, max(gap.x, gap.y));
}

vec2 screen_velocity(vec2 at) {
	vec3 ray = view * vec3((at * 2.0 - 1.0) * vec2(1.0, -1.0) * view_size, -1.0);
	float reach = min(FAR, (WALL - eye.x * sign(ray.x)) / max(abs(ray.x), 0.0001));
	if (ray.y < 0.0) {
		reach = min(reach, eye.y / -ray.y);
	}
	// Trees and sky are there to be seen; the road carries the speed.
	float moved = travel * mix(1.0, 0.4, smoothstep(0.0, 0.12, ray.y));
	// Looking back in time moves points away from the camera, so taps never leave the screen.
	vec3 before = (ray * reach - vec3(0.0, 0.0, moved)) * view;
	return vec2(before.x, -before.y) / (-before.z * view_size) * 0.5 + 0.5 - at;
}

vec3 grade(vec3 c, vec2 at) {
	c = mix(c, c * c * (3.0 - 2.0 * c), 0.25);
	float light = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float bright = smoothstep(0.08, 0.65, light);
	c = mix(vec3(light), c, mix(0.8, 1.12, bright));
	c *= mix(vec3(0.84, 1.04, 1.02), vec3(1.06, 1.0, 0.91), bright);
	c += vec3(0.008, 0.024, 0.027) * (1.0 - light); // lifted blacks
	return c * (1.0 - 0.3 * smoothstep(0.55, 1.45, length(at * 2.0 - 1.0)));
}

void fragment() {
	float noise = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	vec2 velocity = screen_velocity(SCREEN_UV) * outside_car(SCREEN_UV);
	vec4 sum = vec4(textureLod(screen, SCREEN_UV, 0.0).rgb, 1.0);
	for (int i = 0; i < TAPS; i++) {
		vec2 at = SCREEN_UV + velocity * (float(i) + noise) / float(TAPS);
		sum += vec4(textureLod(screen, at, 0.0).rgb, 1.0) * outside_car(at);
	}
	// The noise also hides banding in the sky.
	COLOR = vec4(grade(sum.rgb / sum.a, SCREEN_UV) + (noise - 0.5) / 255.0, 1.0);
}
