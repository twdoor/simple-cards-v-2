uniform vec4 edge_color : source_color = vec4(0.92, 0.90, 0.86, 1.0);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.45;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.5;
uniform bool solid_faces = true;
uniform bool unpremultiply_alpha = true;

// xy = UV origin in atlas, zw = UV size in atlas
uniform vec4 front_uv_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 back_uv_rect = vec4(0.0, 0.0, 1.0, 1.0);

varying flat float v_face_id;

void vertex() {
	// COLOR.r encodes face: 0.0 = front, 0.5 = back, 1.0 = edge rim
	v_face_id = COLOR.r;
}

void fragment() {
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;

	if (v_face_id > 0.75) {
		ALBEDO = edge_color.rgb;
		ALPHA = 1.0;
	} else {
		bool is_front = v_face_id < 0.25;
		vec4 rect = is_front ? front_uv_rect : back_uv_rect;
		vec2 atlas_uv = rect.xy + UV * rect.zw;
		vec4 tex = is_front
			? texture(front_atlas_texture, atlas_uv)
			: texture(back_atlas_texture, atlas_uv);
		if (unpremultiply_alpha && tex.a > 0.001) {
			tex.rgb = clamp(tex.rgb / tex.a, vec3(0.0), vec3(1.0));
		}
		if (solid_faces) {
			ALBEDO = mix(edge_color.rgb, tex.rgb, tex.a);
			ALPHA = 1.0;
		} else {
			ALBEDO = tex.rgb;
			ALPHA = tex.a;
			ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
		}
	}
}
