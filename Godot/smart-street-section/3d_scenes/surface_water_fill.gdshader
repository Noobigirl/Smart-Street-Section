shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D normal1tex : hint_normal;
uniform sampler2D normal2tex : hint_normal;

uniform vec2 speed1 = vec2(0.01, 0.0);
uniform vec2 speed2 = vec2(0.0, 0.01);

uniform float strength = 0.1;
uniform float distortion = 0.0;

uniform vec3 shallow_color : source_color = vec3(0.431, 0.424, 0.306);
uniform vec3 deep_color : source_color = vec3(0.278, 0.243, 0.149);
uniform vec3 rim_color : source_color = vec3(0.431, 0.424, 0.306);

uniform float color_mix : hint_range(0.0, 1.0, 0.01) = 0.88;
uniform float water_alpha : hint_range(0.0, 1.0, 0.01) = 0.9;
uniform float rim_thickness : hint_range(0.001, 0.2, 0.001) = 0.025;
uniform float ripple_highlight : hint_range(0.0, 1.0, 0.01) = 0.0;

// Normalized fill level (0.0 = empty, 1.0 = full) and local Y bounds
uniform float fill : hint_range(0.0, 1.0, 0.001) = 0.0;
uniform float min_y = -0.3;
uniform float max_y = 0.3;
uniform float wave_amp = 0.00;
uniform float wave_freq = 4.0;

varying vec2 uv1;
varying vec2 uv2;
varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
	uv1 = UV + speed1 * TIME;
	uv2 = UV + speed2 * TIME;
}

void fragment() {
	if (fill <= 0.0001) {
		discard;
	}

	// Calculate wavy waterline in fragment so the bottom of the mesh stays locked
	float active_fill = smoothstep(0.001, 0.05, fill) * (1.0 - smoothstep(0.95, 1.0, fill));
	float wave = (sin(local_pos.x * wave_freq + TIME * 1.5) + cos(local_pos.z * wave_freq + TIME * 1.2)) * 0.5 * wave_amp * active_fill;

	float water_height = mix(min_y, max_y, clamp(fill, 0.0, 1.0)) + wave;

	if (local_pos.y > water_height) {
		discard;
	}

	// Depth factor: 0.0 at the top waterline, 1.0 near the bottom of the water volume
	float span = max(water_height - min_y, 0.0001);
	float depth_t = clamp((water_height - local_pos.y) / span, 0.0, 1.0);

	vec3 normal1 = texture(normal1tex, uv1).rgb;
	vec3 normal2 = texture(normal2tex, uv2).rgb;
	vec2 combined_n = (normal1.xy + normal2.xy) - 1.0;

	// Subtle wave crest highlight from normal variation
	float crest = clamp((combined_n.x + combined_n.y) * 0.5, 0.0, 1.0) * ripple_highlight;

	// Line along the top edge of the water
	float rim = 1.0 - smoothstep(0.0, rim_thickness, water_height - local_pos.y);

	vec2 distortion_uv = SCREEN_UV + (combined_n * distortion * strength * 10.0);
	vec3 screen_color = texture(screen_texture, distortion_uv).rgb;

	vec3 volume_tint = mix(shallow_color, deep_color, pow(depth_t, 0.7));
	volume_tint = mix(volume_tint, rim_color, clamp(rim * 0.7 + crest, 0.0, 1.0));

	ALBEDO = mix(screen_color, volume_tint, color_mix);
	ALPHA = clamp(water_alpha + rim * 0.1, 0.0, 1.0);
}