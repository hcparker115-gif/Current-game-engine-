// An overcast sky for the zones: a gradient from horizon to zenith, rolling cloud cover lit from
// the sun's side, and a pale glow where the sun pushes through.
shader_type sky;

uniform vec3 top : source_color = vec3(0.12, 0.12, 0.16);
uniform vec3 horizon : source_color = vec3(0.35, 0.33, 0.38);
uniform vec3 clouds : source_color = vec3(0.3, 0.3, 0.34);
uniform vec3 ground : source_color = vec3(0.04, 0.04, 0.05);
uniform vec3 sun_dir = vec3(0.0, 0.3, -1.0);
uniform vec3 sun_col : source_color = vec3(1.0, 0.95, 0.9);
uniform float cover = 0.6;

float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		s += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return s;
}

void sky() {
	vec3 d = EYEDIR;
	float up = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(horizon, top, pow(up, 0.55));
	vec2 p = d.xz / (d.y + 0.12) * 0.9;
	float c = fbm(p + vec2(TIME * 0.004, 0.0));
	float lit = fbm(p * 1.7 + 4.0);
	float amount = smoothstep(1.0 - cover - 0.2, 1.0 - cover + 0.35, c) * smoothstep(-0.02, 0.15, d.y);
	float s = max(dot(d, normalize(sun_dir)), 0.0);
	vec3 cl = clouds * (0.55 + 0.7 * lit) + sun_col * pow(s, 6.0) * 0.35 * lit;
	col = mix(col, cl, amount);
	col += sun_col * (pow(s, 12.0) * 0.45 + pow(s, 400.0) * 1.5) * (1.0 - amount * 0.75);
	col = mix(col, ground, smoothstep(0.0, -0.1, d.y));
	COLOR = col;
}
