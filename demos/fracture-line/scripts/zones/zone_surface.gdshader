// Procedural surfaces for the zone kits, projected in world space on a 1 m grid so modular
// pieces line up at their seams. One shader, picked by `kind`:
//   0 aged oak planks   1 fieldstone    2 slate tiles     3 canvas        4 hay
//   5 wet yard ground   6 forged iron   7 leather         8 sooted brick  9 basalt flags
//  10 hot slag         11 river water  12 memory-glass   13 black dust   14 asphalt
//  15 plaster          16 mud/shingle  17 bank grass     18 iron grate   19 wasteland terrain
//  20 dressed stone blocks (quay, bridge)
// `veins` (0..1) lays restrained violet Hive fissures over any surface, glowing.
// Relief comes from a height value turned into a bump with screen-space derivatives.
shader_type spatial;

uniform int kind = 0;
uniform vec3 tint : source_color = vec3(1.0);
uniform bool across = false;      // planks run horizontally instead of up the wall
uniform float plank = 0.24;       // plank width, metres
uniform float bump = 1.0;
uniform float veins = 0.0;
uniform vec3 vein_color : source_color = vec3(0.7, 0.35, 1.0);
uniform float vein_glow = 2.4;
uniform float heat = 1.0;         // slag brightness; the forge pulses it

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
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

// thin branching cracks: 1 on the crack, 0 away from it
float cracks(vec2 p) {
	float n = abs(fbm(p) - 0.5);
	float n2 = abs(fbm(p * 2.1 + 5.3) - 0.5);
	return smoothstep(0.035, 0.0, n) + 0.6 * smoothstep(0.02, 0.0, n2);
}

// distance to the nearest and second nearest cell point, and the nearest cell's id
vec3 voronoi(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(h21(i + g), h21(i + g + 17.3)) * 0.8 + 0.1;
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				id = h21(i + g + 3.1);
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec3(d1, d2, id);
}

void fragment() {
	vec3 n = abs(wnrm);
	vec2 uv;
	bool floor_face = n.y > n.x && n.y > n.z;
	if (floor_face) {
		uv = wpos.xz;
	} else if (n.x > n.z) {
		uv = vec2(wpos.z, wpos.y);
	} else {
		uv = vec2(wpos.x, wpos.y);
	}
	vec3 col = vec3(0.5);
	float rough = 0.85;
	float metal = 0.0;
	float h = 0.0;
	vec3 emit = vec3(0.0);
	if (kind == 0) {
		// aged oak: boards with gaps, grain streaks, weathered grey toward the edges
		vec2 q = across || floor_face ? uv.yx : uv;
		float b = q.x / plank;
		float id = floor(b);
		float fx = fract(b);
		float seg = floor(q.y / 2.4 + h21(vec2(id, 1.0)));
		float r = h21(vec2(id, seg));
		float grain = fbm(vec2(q.x * 40.0, q.y * 1.6 + r * 9.0));
		float streak = sin(q.x * 160.0 + grain * 6.0) * 0.5 + 0.5;
		col = mix(vec3(0.2, 0.15, 0.11), vec3(0.36, 0.28, 0.2), r * 0.6 + grain * 0.4);
		col *= 0.8 + 0.2 * streak;
		col = mix(col, vec3(0.32, 0.3, 0.28), smoothstep(0.55, 0.9, fbm(q * 1.3 + 4.0)) * 0.5);
		float gap = smoothstep(0.0, 0.05, fx) * smoothstep(1.0, 0.95, fx);
		float joint = smoothstep(0.0, 0.02, fract(q.y / 2.4 + h21(vec2(id, 1.0))));
		col *= mix(0.25, 1.0, gap * joint);
		h = gap * joint * (0.6 + 0.4 * grain);
		rough = 0.8;
	} else if (kind == 1) {
		// fieldstone: rounded stones in dark mortar, each its own grey-brown
		vec3 v = voronoi(uv * vec2(4.2, 5.4));
		float edge = v.y - v.x;
		float stone = smoothstep(0.02, 0.09, edge);
		float tone = v.z;
		col = mix(vec3(0.3, 0.29, 0.27), vec3(0.47, 0.43, 0.37), tone);
		col = mix(col, vec3(0.36, 0.38, 0.33), step(0.8, tone) * 0.5);   // some mossy
		col *= 0.75 + 0.35 * fbm(uv * 9.0);
		col = mix(vec3(0.07, 0.065, 0.06), col, stone);
		h = stone * (0.7 + 0.3 * sqrt(clamp(edge * 3.0, 0.0, 1.0)));
		rough = mix(0.98, 0.82, stone);
	} else if (kind == 2) {
		// slate: staggered rows of tiles with chipped lower edges
		float row = floor(uv.y / 0.28);
		float x = uv.x / 0.3 + row * 0.5;
		float id = floor(x);
		float r = h21(vec2(id, row));
		float fy = fract(uv.y / 0.28);
		float fx = fract(x);
		col = mix(vec3(0.16, 0.18, 0.21), vec3(0.27, 0.3, 0.34), r);
		col *= 0.85 + 0.25 * fbm(uv * 14.0);
		float lip = smoothstep(0.0, 0.12, fy);
		float side = smoothstep(0.0, 0.04, fx) * smoothstep(1.0, 0.96, fx);
		col *= mix(0.35, 1.0, lip * side);
		h = fy * side;
		rough = 0.5 + 0.2 * r;
	} else if (kind == 3) {
		// canvas: coarse weave, stained
		float w = sin(uv.x * 420.0) * sin(uv.y * 420.0);
		col = vec3(0.55, 0.48, 0.35) * (0.8 + 0.25 * fbm(uv * 3.0)) * (0.95 + 0.05 * w);
		col = mix(col, vec3(0.3, 0.25, 0.18), smoothstep(0.6, 0.85, fbm(uv * 2.0 + 7.0)) * 0.5);
		h = 0.5 + 0.5 * w;
		rough = 0.95;
	} else if (kind == 4) {
		// hay: straw streaks
		float s = fbm(vec2(uv.x * 60.0, uv.y * 6.0));
		col = mix(vec3(0.42, 0.33, 0.13), vec3(0.75, 0.62, 0.3), s);
		h = s;
		rough = 0.9;
	} else if (kind == 5) {
		// the yard: mud and worn cobbles, wet, with standing puddles that catch the light
		vec3 v = voronoi(uv * 3.6);
		float cob = smoothstep(0.03, 0.12, v.y - v.x);
		float patch = smoothstep(0.42, 0.62, fbm(uv * 0.18 + 3.0));
		col = mix(vec3(0.12, 0.1, 0.08), vec3(0.2, 0.19, 0.17) * (0.7 + 0.5 * v.z), cob * patch);
		col *= 0.8 + 0.3 * fbm(uv * 2.5);
		float puddle = smoothstep(0.68, 0.72, fbm(uv * 0.35 + 11.0));
		col = mix(col, vec3(0.035, 0.04, 0.05), puddle * 0.85);
		rough = mix(mix(0.85, 0.62, cob * patch), 0.06, puddle);
		h = mix(cob * patch * 0.8 + fbm(uv * 6.0) * 0.2, 0.0, puddle);
	} else if (kind == 6) {
		col = vec3(0.13, 0.13, 0.14) * (0.8 + 0.3 * fbm(uv * 10.0));
		col = mix(col, vec3(0.25, 0.13, 0.07), smoothstep(0.55, 0.8, fbm(uv * 4.0)) * 0.6);   // rust
		metal = 0.7;
		rough = 0.55;
		h = fbm(uv * 30.0) * 0.3;
	} else if (kind == 7) {
		col = vec3(0.3, 0.17, 0.1) * (0.8 + 0.3 * fbm(uv * 12.0));
		rough = 0.7;
		h = fbm(uv * 20.0) * 0.3;
	} else if (kind == 8) {
		// sooted brick: running bond, each brick its own red, soot climbing from below and seeping from above
		vec2 q = uv / vec2(0.3, 0.1);
		q.x += floor(q.y) * 0.5;
		vec2 id = floor(q);
		vec2 f = fract(q);
		float r = h21(id);
		float mortar = smoothstep(0.0, 0.06, f.x) * smoothstep(1.0, 0.94, f.x) * smoothstep(0.0, 0.14, f.y) * smoothstep(1.0, 0.86, f.y);
		col = mix(vec3(0.34, 0.13, 0.08), vec3(0.52, 0.24, 0.14), r);
		col = mix(col, vec3(0.2, 0.17, 0.15), step(0.86, r) * 0.7);
		col *= 0.8 + 0.3 * fbm(uv * 11.0);
		float soot = smoothstep(0.35, 0.8, fbm(uv * vec2(0.6, 0.25) + 2.0));
		col = mix(col, vec3(0.05, 0.04, 0.035), soot * 0.75);
		col = mix(vec3(0.09, 0.085, 0.08), col, mortar);
		h = mortar * (0.8 + 0.2 * r);
		rough = mix(0.95, 0.8, mortar);
	} else if (kind == 9) {
		// basalt flags: dark irregular slabs, worn and wet, pooled water in the joints
		vec3 v = voronoi(uv * vec2(1.25, 1.6));
		float slab = smoothstep(0.02, 0.07, v.y - v.x);
		col = mix(vec3(0.09, 0.09, 0.1), vec3(0.2, 0.2, 0.21), v.z) * (0.75 + 0.4 * fbm(uv * 5.0));
		col = mix(vec3(0.025, 0.025, 0.03), col, slab);
		float wet = smoothstep(0.45, 0.75, fbm(uv * 0.5 + 3.0));
		col *= mix(1.0, 0.65, wet);
		rough = mix(0.75, 0.18, max(wet, 1.0 - slab));
		h = slab * (0.7 + 0.3 * fbm(uv * 9.0));
	} else if (kind == 10) {
		// hot slag: a cooling crust broken by bright molten seams, creeping
		vec2 q = uv * 0.9 + vec2(0.0, -TIME * 0.12);
		float crust = fbm(q * 2.0 + fbm(q * 4.0 + TIME * 0.05) * 1.5);
		float molten = smoothstep(0.62, 0.38, crust);
		col = mix(vec3(0.05, 0.03, 0.025), vec3(0.6, 0.18, 0.03), molten);
		emit = mix(vec3(0.0), mix(vec3(1.0, 0.25, 0.02), vec3(1.0, 0.75, 0.3), molten * molten), molten) * 4.0 * heat;
		rough = mix(0.9, 0.4, molten);
		h = 1.0 - molten;
	} else if (kind == 11) {
		// cold grey river water: slow ripples, a dull sheen
		vec2 q = uv * 0.6;
		float w = fbm(q + vec2(TIME * 0.05, TIME * 0.02)) + 0.5 * fbm(q * 3.1 - vec2(TIME * 0.09, 0.0));
		col = mix(vec3(0.02, 0.03, 0.035), vec3(0.06, 0.075, 0.085), fbm(uv * 0.08 + 2.0));
		rough = 0.04;
		h = w * 0.6;
	} else if (kind == 12) {
		// memory-glass: obsidian, faceted sheen, violet fissures held under the surface
		float band = fbm(vec2(dot(wpos, vec3(0.6, 0.25, 0.4)) * 0.35, wpos.y * 0.08));
		col = mix(vec3(0.03, 0.022, 0.045), vec3(0.11, 0.08, 0.16), band);
		col = mix(col, vec3(0.2, 0.14, 0.28), smoothstep(0.62, 0.9, fbm(uv * 0.7 + 9.0)) * 0.6);
		float c = smoothstep(0.018, 0.0, abs(fbm(uv * 0.8 + 1.7) - 0.5)) + 0.5 * smoothstep(0.012, 0.0, abs(fbm(uv * 1.9 + 4.1) - 0.5));
		emit = vein_color * c * 1.4 + vec3(0.18, 0.06, 0.32) * smoothstep(0.6, 0.9, band) * 0.35;
		rough = 0.07 + 0.1 * fbm(uv * 6.0);
		metal = 0.3;
		h = band * 0.4 - c * 0.3;
	} else if (kind == 13) {
		// black dust: ash flats with grit and pebbles
		vec3 v = voronoi(uv * 6.0);
		float peb = smoothstep(0.32, 0.18, v.x) * step(0.7, v.z);
		col = mix(vec3(0.07, 0.068, 0.072), vec3(0.17, 0.165, 0.17), fbm(uv * 1.3)) * (0.8 + 0.35 * fbm(uv * 30.0));
		col = mix(col, vec3(0.22, 0.21, 0.22) * (0.6 + 0.6 * v.z), peb);
		rough = 0.95;
		h = fbm(uv * 3.0) * 0.4 + peb * 0.6;
	} else if (kind == 14) {
		// asphalt: worn grey-black with crazed cracks
		col = vec3(0.1, 0.1, 0.105) * (0.75 + 0.45 * fbm(uv * 4.0)) * (0.85 + 0.25 * h21(floor(uv * 40.0)));
		float c = cracks(uv * 0.8 + 4.0);
		col *= 1.0 - 0.6 * c;
		rough = 0.85;
		h = 0.6 - c * 0.6 + fbm(uv * 25.0) * 0.2;
	} else if (kind == 15) {
		// lime plaster infill, stained and flaking
		col = vec3(0.62, 0.58, 0.5) * (0.8 + 0.25 * fbm(uv * 3.0));
		col = mix(col, vec3(0.3, 0.28, 0.24), smoothstep(0.5, 0.85, fbm(uv * vec2(1.5, 0.5) + 1.0)) * 0.6);
		float flake = smoothstep(0.7, 0.74, fbm(uv * 2.5 + 6.0));
		col = mix(col, vec3(0.32, 0.27, 0.22), flake);
		rough = 0.95;
		h = 1.0 - flake;
	} else if (kind == 16) {
		// mud and shingle at the waterline
		vec3 v = voronoi(uv * 7.0);
		float stone = smoothstep(0.05, 0.12, v.y - v.x) * step(0.45, fbm(uv * 1.5 + 2.0));
		col = mix(vec3(0.08, 0.07, 0.055), vec3(0.24, 0.23, 0.21) * (0.6 + 0.6 * v.z), stone);
		rough = mix(0.35, 0.6, stone);
		h = stone;
	} else if (kind == 17) {
		// rough bank grass over mud, olive and dead straw
		float g = fbm(vec2(uv.x * 30.0, uv.y * 30.0));
		float tuft = smoothstep(0.35, 0.65, fbm(uv * 1.2 + 4.0));
		col = mix(vec3(0.09, 0.075, 0.055), mix(vec3(0.12, 0.15, 0.07), vec3(0.3, 0.27, 0.15), g), tuft);
		rough = 0.95;
		h = g * tuft;
	} else if (kind == 18) {
		// iron grate: flat bars over a dark void
		vec2 f = fract(uv / vec2(0.12, 0.6));
		float bar = step(f.x, 0.4) + step(f.y, 0.12);
		bar = clamp(bar, 0.0, 1.0);
		col = mix(vec3(0.01), vec3(0.14, 0.13, 0.13) * (0.8 + 0.3 * fbm(uv * 8.0)), bar);
		col = mix(col, vec3(0.25, 0.12, 0.06) * bar, smoothstep(0.55, 0.85, fbm(uv * 2.0)) * 0.5);
		metal = 0.7 * bar;
		rough = 0.5;
		h = bar;
	} else if (kind == 19) {
		// wasteland terrain: black dust on the flats, layered basalt on the slopes
		float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
		float rock = smoothstep(0.32, 0.55, slope + (fbm(uv * 0.7) - 0.5) * 0.3);
		float strata = fract(wpos.y * 1.35 + fbm(vec2(wpos.x + wpos.z, wpos.y) * 0.4) * 0.8);
		float layer = smoothstep(0.0, 0.1, strata) * smoothstep(1.0, 0.85, strata);
		vec3 rockc = mix(vec3(0.05, 0.05, 0.055), vec3(0.17, 0.16, 0.16), layer * (0.6 + 0.4 * fbm(uv * 3.0)));
		rockc = mix(rockc, vec3(0.22, 0.14, 0.08), smoothstep(0.65, 0.85, fbm(uv * 2.0 + 3.0)) * 0.35);
		vec2 tuv = wpos.xz;
		vec3 v = voronoi(tuv * 5.0);
		float peb = smoothstep(0.3, 0.15, v.x) * step(0.75, v.z);
		vec3 dust = mix(vec3(0.08, 0.077, 0.082), vec3(0.19, 0.185, 0.19), fbm(tuv * 0.9)) * (0.8 + 0.3 * fbm(tuv * 25.0));
		dust = mix(dust, vec3(0.24, 0.23, 0.24) * (0.6 + 0.5 * v.z), peb);
		col = mix(dust, rockc, rock);
		rough = mix(0.95, 0.7, rock);
		h = mix(fbm(tuv * 3.0) * 0.4 + peb * 0.5, layer, rock);
	} else if (kind == 20) {
		// dressed stone blocks, mossy at the foot, wet
		vec2 q = uv / vec2(0.9, 0.45);
		q.x += floor(q.y) * 0.5;
		vec2 id = floor(q);
		vec2 f = fract(q);
		float r = h21(id);
		float joint = smoothstep(0.0, 0.04, f.x) * smoothstep(1.0, 0.96, f.x) * smoothstep(0.0, 0.08, f.y) * smoothstep(1.0, 0.92, f.y);
		col = mix(vec3(0.2, 0.2, 0.2), vec3(0.36, 0.35, 0.33), r) * (0.75 + 0.35 * fbm(uv * 6.0));
		float moss = smoothstep(0.5, 0.85, fbm(uv * 1.5 + 2.0)) * (floor_face ? 0.3 : smoothstep(0.6, -1.4, wpos.y) + 0.15);
		col = mix(col, vec3(0.12, 0.15, 0.08), clamp(moss, 0.0, 1.0) * 0.6);
		col = mix(vec3(0.05, 0.05, 0.05), col, joint);
		rough = mix(0.6, 0.85, r);
		h = joint * (0.8 + 0.2 * fbm(uv * 12.0));
	} else {
		col = vec3(1.0, 0.0, 1.0);
	}
	if (veins > 0.0) {
		float c = cracks(uv * 0.22 + 3.3) * smoothstep(1.0 - veins * 0.6, 1.08 - veins * 0.6, fbm(uv * 0.09 + 8.0));
		col = mix(col, vec3(0.05, 0.02, 0.07), c * 0.7);
		emit += vein_color * c * vein_glow;
		h -= c * 0.5;
	}
	ALBEDO = col * tint;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
	// bump from the height's screen-space derivatives (Mikkelsen's surface gradient)
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhx = dFdx(h) * 0.012 * bump;
	float dhy = dFdy(h) * 0.012 * bump;
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad);
}
