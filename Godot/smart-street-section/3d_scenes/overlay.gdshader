shader_type spatial;
render_mode blend_mix, cull_front, unshaded, depth_draw_never;

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float size : hint_range(1.0, 1.5, 0.01) = 1.04;
uniform float distance_scale : hint_range(0.0, 1.0, 0.01) = 0.25;
uniform float depth_bias : hint_range(0.0, 0.1, 0.001) = 0.01;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;

void vertex() {
	// Distance from camera to this vertex in view space
	float dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float dist_factor = mix(1.0, max(dist, 0.05), distance_scale);

	// Expand outward along vertex normals without over-inflating right at the camera
	float expand = (size - 1.0) * dist_factor;
	VERTEX += NORMAL * expand;
}

void fragment() {
	vec2 screen_uv = SCREEN_UV;
	float scene_depth = texture(depth_texture, screen_uv).r;

	// Current fragment view-space depth
	vec4 ndc = vec4(screen_uv * 2.0 - 1.0, FRAGCOORD.z, 1.0);
	vec4 view_pos = INV_PROJECTION_MATRIX * ndc;
	view_pos.xyz /= view_pos.w;
	float frag_view_z = -view_pos.z;

	// Sampled opaque scene view-space depth
	vec4 scene_ndc = vec4(screen_uv * 2.0 - 1.0, scene_depth, 1.0);
	vec4 scene_view_pos = INV_PROJECTION_MATRIX * scene_ndc;
	scene_view_pos.xyz /= scene_view_pos.w;
	float scene_view_z = -scene_view_pos.z;

	// Scale bias slightly with distance so close-up depth precision does not clip the outline
	float effective_bias = depth_bias * max(frag_view_z * 0.25, 0.25);

	// Discard only when clearly behind another opaque object
	if (frag_view_z > scene_view_z + effective_bias) {
		discard;
	}

	ALBEDO = color.rgb;
	ALPHA = color.a;
}