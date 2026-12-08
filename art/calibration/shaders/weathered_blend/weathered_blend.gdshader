// Weathered blend (TC-SHD-000001, PROPOSED). Decision B: tile materials carry intrinsic ageing
// only; wear that follows a mesh comes from a mask baked per mesh (UV2). This shader mixes a
// material's clean and weathered maps by that mask:
//   wear = clamp(dot(mask.rgb, wear_weights), 0, 1) * wear_amount
// mask R = edge wear, G = cavity, B = ground grime (art/calibration/kit/recipe.json).
// Same maps and conventions as ORMMaterial3D: albedo sRGB, ORM (R AO, G roughness, B metallic),
// OpenGL normal maps; UV1 is physical (metres), scaled by uv_scale = 1 / tile size.
// Grime: dust settles in cavities (G) and near the ground (B). It tints toward the dry soil
// material's mean albedo and roughness (TC-MAT-000005), passed as uniforms, so it costs no
// texture reads: grime = clamp(dot(mask.gb, grime_weights), 0, 1) * grime_strength * wear_amount.
// Cost over ORMMaterial3D: three extra texture reads (the weathered set) and one for the mask.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D clean_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D clean_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D clean_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathered_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathered_orm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathered_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_mask : hint_default_black, filter_linear_mipmap, repeat_disable;

uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform vec3 wear_weights = vec3(1.0, 0.8, 0.8);   // edge, cavity, ground
uniform float wear_amount : hint_range(0.0, 1.0) = 1.0;
uniform vec3 grime_color : source_color = vec3(0.45, 0.40, 0.34);   // dry soil mean (sRGB)
uniform float grime_roughness : hint_range(0.0, 1.0) = 0.9;
uniform vec2 grime_weights = vec2(0.5, 0.8);       // cavity, ground
uniform float grime_strength : hint_range(0.0, 1.0) = 0.35;
uniform bool use_ao = false;                       // the material derives a cavity AO in ORM red
uniform float anisotropy_ratio : hint_range(-1.0, 1.0) = 0.0;   // brushed metal: -0.6 (across the grain)

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 mask = texture(wear_mask, UV2).rgb;
	float wear = clamp(dot(mask, wear_weights), 0.0, 1.0) * wear_amount;
	float grime = clamp(dot(mask.gb, grime_weights), 0.0, 1.0) * grime_strength * wear_amount;
	vec3 albedo = mix(texture(clean_albedo, uv).rgb, texture(weathered_albedo, uv).rgb, wear);
	ALBEDO = mix(albedo, grime_color, grime);
	vec3 orm = mix(texture(clean_orm, uv).rgb, texture(weathered_orm, uv).rgb, wear);
	ROUGHNESS = mix(orm.g, grime_roughness, grime);
	orm.b *= 1.0 - grime;
	METALLIC = orm.b;
	SPECULAR = 0.5;
	if (use_ao) {
		AO = orm.r;
		AO_LIGHT_AFFECT = 0.0;
	}
	NORMAL_MAP = mix(texture(clean_normal, uv).rgb, texture(weathered_normal, uv).rgb, wear);
	NORMAL_MAP_DEPTH = 1.0;
	if (anisotropy_ratio != 0.0) {
		ANISOTROPY = anisotropy_ratio;
		ANISOTROPY_FLOW = vec2(1.0, 0.0);
	}
}
