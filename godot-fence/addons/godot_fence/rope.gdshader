shader_type spatial;
uniform sampler2D fibers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D offsets : filter_linear, repeat_disable;
uniform float near_weight = 0.0;
uniform vec2 wind = vec2(2.0, 0.3);
uniform vec3 actor = vec3(0.0, -10000.0, 0.0);

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 away = world.xz - actor.xz;
	float radius = length(away);
	float contact = (1.0 - smoothstep(0.2, 0.68, radius)) * (1.0 - smoothstep(0.8, 1.25, abs(world.y - actor.y - 0.8)));
	float phase = dot(world, vec3(0.43, 1.9, 0.54));
	vec2 motion = wind * (0.005 + 0.004 * sin(TIME * 3.4 + phase) + 0.002 * sin(TIME * 5.5 - phase));
	motion += contact * away / max(radius, 0.05) * 0.17;
	vec3 sway = (inverse(mat3(MODEL_MATRIX)) * vec3(motion.x, 0.0, motion.y)) * COLOR.a;
	if (near_weight > 0.0 && COLOR.a > 0.0) {
		vec2 size = vec2(textureSize(offsets, 0));
		vec2 uv = (vec2(UV2.x * (size.x-1.0), UV2.y) + 0.5) / size;
		sway = mix(sway, textureLod(offsets, uv, 0.0).xyz, near_weight);
	}
	VERTEX += sway;
}

void fragment() {
	ALBEDO = texture(fibers, UV).rgb * COLOR.rgb;
	NORMAL_MAP = texture(grain, UV).rgb;
	ROUGHNESS = 0.91;
}
