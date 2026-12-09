// SPDX-License-Identifier: MIT
// TC-SHD-000002 foliage_wind (PROPOSED): one shader for all foliage, parameters per species
// (RESPONSE-002 shader table). Geometry foliage with vertex colour: RGB albedo (linear),
// A wind weight (0 anchored root .. 1 free tip).
//  - wind: sway along wind_direction at wind_hz, phase per instance from its world position,
//    tip excursion in metres, scaled by the vertex's weight; a faster, smaller flutter on top
//  - backlight: species transmission times albedo (stock BACKLIGHT), two-sided lighting
//  - distance fade: ordered dither between fade_start and fade_end (opaque pipeline, no blending)
// Low tier: set sway to 0 (static) and a shorter fade_end.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform float transmission : hint_range(0.0, 1.0) = 0.2;
uniform float sway = 1.0;                       // 0 still, 1 full (species' wind class)
uniform vec2 wind_direction = vec2(0.8, 0.35);
uniform float wind_hz = 0.5;
uniform float tip_excursion_m = 0.035;           // 2-5 cm at the freest tip
uniform float flutter = 0.35;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.82;
uniform float specular_value : hint_range(0.0, 1.0) = 0.3;
uniform float fade_start = 26.0;
uniform float fade_end = 34.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	float w = COLOR.a * sway;
	if (w > 0.0) {
		vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float phase = dot(origin.xz, vec2(0.71, 0.53)) * 1.7 + hash12(origin.xz) * 6.2831853;
		float t = TIME * 6.2831853 * wind_hz;
		float s = sin(t + phase) * 0.75 + sin(t * 2.7 + phase * 1.31 + VERTEX.y * 9.0) * 0.25 * flutter;
		vec2 d = normalize(wind_direction);
		vec3 disp = vec3(d.x, 0.0, d.y) * s * tip_excursion_m * w;
		disp.y = -abs(s) * tip_excursion_m * 0.2 * w;            // a bent stem dips a little
		mat3 m = mat3(MODEL_MATRIX);
		VERTEX += transpose(m) * disp / max(dot(m[0], m[0]), 1e-6);  // world -> object (rotation, uniform scale)
	}
}

void fragment() {
	float dist = length(VERTEX);
	float keep = 1.0 - smoothstep(fade_start, fade_end, dist);
	if (keep < 1.0 && hash12(floor(FRAGCOORD.xy)) > keep) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	BACKLIGHT = COLOR.rgb * transmission;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
