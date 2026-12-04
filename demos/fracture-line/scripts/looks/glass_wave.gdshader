// Glowing hard-light glass for the forged guns: a lit span and a travelling wave of light.
// t runs 0..1 across the part: in "radial" mode from its centre out to its corners (the Breacher's
// lens flashing outward), in "along" mode from its rear to its front (the Longwatch's spine).
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque;

uniform vec4 albedo : source_color = vec4(0.25, 0.75, 1.0, 0.85);
uniform vec3 glow : source_color = vec3(0.22, 0.86, 1.0);
uniform float energy = 3.0;       // glow inside the lit span
uniform float idle = 0.12;        // glow outside it, as a fraction of energy
uniform vec3 centre = vec3(0.0);  // the part's box, in mesh space
uniform vec3 half_size = vec3(1.0);
uniform int mode = 0;             // 0 radial, 1 along (rear to front, toward -Z)
uniform float lit_lo = -0.1;
uniform float lit_hi = 1.1;
uniform float wave = -1.0;        // where the wave is, in t
uniform float wave_width = 0.12;
uniform float wave_energy = 0.0;

varying vec3 p;

void vertex() {
	p = (VERTEX - centre) / max(half_size, vec3(1e-4));
}

void fragment() {
	float t = mode == 0 ? length(p.yz) / 1.41421 : 0.5 - p.z * 0.5;
	float lit = smoothstep(lit_lo - 0.03, lit_lo + 0.03, t) * (1.0 - smoothstep(lit_hi - 0.03, lit_hi + 0.03, t));
	float w = wave_energy * exp(-pow((t - wave) / wave_width, 2.0));
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
	ROUGHNESS = 0.08;
	EMISSION = glow * (mix(idle, 1.0, lit) * energy + w);
}
