shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

uniform bool use_albedo_tex = true;
uniform bool use_roughness_tex = false;
uniform bool use_normal_tex = false;

uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float roughness_val : hint_range(0.0, 1.0) = 0.78;
uniform float metallic_val : hint_range(0.0, 1.0) = 0.0;

uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform float lit_probability : hint_range(0.0, 1.0) = 0.24;
uniform float emission_strength : hint_range(0.0, 8.0) = 2.6;
uniform bool is_balcony_glass = false;
uniform bool is_office = false;

varying vec3 v_world_pos;

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p.zxy, p.yxz + 19.19);
	return fract(p.x * p.y * p.z);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base_col = albedo_color.rgb;
	if (use_albedo_tex) {
		base_col *= texture(albedo_tex, UV).rgb;
	}
	ALBEDO = base_col;

	float rough = roughness_val;
	if (use_roughness_tex) {
		rough *= texture(roughness_tex, UV).r;
	}

	if (use_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = 0.75;
	}

	// Detect dark/bluish window glass pixels on facade textures (or full pane for balcony glass)
	float window_mask = 1.0;
	if (!is_balcony_glass) {
		float luma = dot(base_col, vec3(0.299, 0.587, 0.114));
		float blue_bias = base_col.b - max(base_col.r, base_col.g);
		float dark_glass = smoothstep(0.36, 0.15, luma);
		float blue_glass = smoothstep(0.03, 0.14, blue_bias) * smoothstep(0.56, 0.22, luma);
		window_mask = clamp(max(dark_glass, blue_glass), 0.0, 1.0);
	}

	// Glass is glossier in daylight so it catches sky/sun reflections
	ROUGHNESS = mix(rough, 0.12, window_mask);
	METALLIC = is_balcony_glass ? max(metallic_val, 0.15) : metallic_val;

	// World-space per-apartment 3D hash (Godot Y-up: 3.05 m per floor, 3.6 m per apartment bay)
	vec3 apt_cell = floor(v_world_pos / vec3(3.6, 3.05, 3.6));
	float h_lit = hash31(apt_cell + vec3(1.7, 3.1, 7.3));
	float h_temp = hash31(apt_cell + vec3(11.3, 5.9, 2.7));
	float h_bright = hash31(apt_cell + vec3(23.1, 17.7, 13.3));

	float is_lit = step(1.0 - lit_probability, h_lit);

	// Varied interior lighting temperatures: warm 2700-3200K, neutral 4000K, cool LED/TV 6800K
	vec3 warm_col = vec3(1.0, 0.74, 0.38);
	vec3 neutral_col = vec3(1.0, 0.90, 0.74);
	vec3 cool_col = vec3(0.74, 0.87, 1.0);

	vec3 glow_col;
	if (is_office) {
		glow_col = h_temp < 0.55 ? cool_col : neutral_col;
	} else {
		if (h_temp < 0.52) {
			glow_col = warm_col;
		} else if (h_temp < 0.76) {
			glow_col = neutral_col;
		} else {
			glow_col = cool_col;
		}
	}

	float brightness = 0.55 + 0.65 * h_bright;
	EMISSION = glow_col * is_lit * window_mask * night_factor * emission_strength * brightness;
}
