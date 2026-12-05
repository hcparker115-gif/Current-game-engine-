// A faint face pressed out of memory-glass, on a squashed sphere looking along +Z: brow, closed
// eyes, nose, lips and chin raised from the surface, cracked through with violet light.
shader_type spatial;

varying vec3 lp;
varying float relief;

float bump2(vec2 p, vec2 c, vec2 r) {
	vec2 d = (p - c) / r;
	return exp(-dot(d, d));
}

// relief at (u, v): u across the face, v up it, both about -1..1 over the front
float face_h(vec2 p) {
	float h = 0.0;
	h += 0.35 * bump2(p, vec2(0.0, 0.42), vec2(0.62, 0.12));            // brow
	h -= 0.28 * bump2(vec2(abs(p.x), p.y), vec2(0.3, 0.22), vec2(0.17, 0.1));   // eye hollows
	h += 0.1 * bump2(vec2(abs(p.x), p.y), vec2(0.3, 0.2), vec2(0.13, 0.05));    // closed lids
	h += 0.55 * bump2(p, vec2(0.0, 0.02), vec2(0.07, 0.3));               // nose bridge
	h += 0.3 * bump2(p, vec2(0.0, -0.17), vec2(0.13, 0.08));              // nose tip
	h += 0.16 * bump2(vec2(abs(p.x), p.y), vec2(0.36, -0.12), vec2(0.2, 0.18)); // cheeks
	h += 0.2 * bump2(p, vec2(0.0, -0.4), vec2(0.2, 0.05));                // lips
	h -= 0.1 * bump2(p, vec2(0.0, -0.44), vec2(0.18, 0.012));             // the parting
	h += 0.22 * bump2(p, vec2(0.0, -0.68), vec2(0.2, 0.12));              // chin
	return h;
}

void vertex() {
	vec3 n = normalize(VERTEX);
	float front = smoothstep(0.1, 0.6, n.z);
	vec2 p = n.xy * 1.15;
	float h = face_h(p) * front;
	float e = 0.02;
	float hx = (face_h(p + vec2(e, 0.0)) - face_h(p - vec2(e, 0.0))) / (2.0 * e) * front;
	float hy = (face_h(p + vec2(0.0, e)) - face_h(p - vec2(0.0, e))) / (2.0 * e) * front;
	// push out along +Z, enough to survive the squash of the node's Z scale
	VERTEX.z += h * 0.75;
	NORMAL = normalize(NORMAL - vec3(hx, hy, 0.0) * 1.6 * front);
	lp = VERTEX;
	relief = h;
}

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
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return s;
}

void fragment() {
	float n = fbm(lp.xy * 6.0 + lp.z * 2.0);
	// stone-pale ridges, dark hollows: the face reads from its shading
	vec3 base = mix(vec3(0.12, 0.1, 0.15), vec3(0.3, 0.27, 0.34), n);
	ALBEDO = base * mix(0.35, 1.25, smoothstep(-0.2, 0.35, relief));
	ROUGHNESS = 0.2;
	METALLIC = 0.3;
	float c = smoothstep(0.025, 0.0, abs(fbm(lp.xy * 3.0 + 2.0) - 0.5));
	EMISSION = vec3(0.7, 0.35, 1.0) * c * 1.8 + vec3(0.25, 0.1, 0.4) * 0.12;
}
