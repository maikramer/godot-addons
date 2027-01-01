uniform sampler2D grain : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile = 1.5;
uniform float bumps = 0.55;
instance uniform vec3 land : instance_index(6) = vec3(1.0); // The tone of the region. The outline and snow overlays use the first slots.

varying vec3 local;
varying vec3 local_normal;
varying vec3 world;
varying float up;

void vertex() {
	local = VERTEX;
	local_normal = NORMAL;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
}

void fragment() {
	vec3 blend = pow(abs(normalize(local_normal)), vec3(4.0));
	blend /= blend.x + blend.y + blend.z;
	vec3 p = local * tile;
	vec3 rock = texture(grain, p.zy).rgb * blend.x + texture(grain, p.xz).rgb * blend.y + texture(grain, p.xy).rgb * blend.z;
	vec3 bump = (texture(relief, p.zy).xyz * blend.x + texture(relief, p.xz).xyz * blend.y + texture(relief, p.xy).xyz * blend.z) * 2.0 - 1.0;
	// The texture averages 0.17 in linear light. Its contrast stays and the stone's own tone rules.
	float value = mix(1.0, dot(rock, vec3(0.3, 0.6, 0.1)) / 0.17, 0.55);
	vec3 color = COLOR.rgb * COLOR.rgb * land * 0.3 * mix(vec3(value), rock / 0.17, 0.2);
	float rain = quarry_climate.x;
	float patchy = value * 0.5 + 0.5 * sin(world.x * 1.7 + world.z * 2.3);
	float moss = smoothstep(0.62, 0.9, up) * smoothstep(0.55, 0.95, quarry_climate.y * 0.8 + 0.25 * patchy) * 0.7;
	color = mix(color, vec3(0.055, 0.085, 0.022) * (0.6 + 0.5 * value), moss);
	color *= pow(1.0 - 0.22 * rain, 2.2);
	float snow = smoothstep(0.42, 0.66, up + (value - 1.0) * 0.12) * quarry_climate.z * smoothstep(snow_line.x, snow_line.y, world.y);
	ALBEDO = mix(color, vec3(0.54, 0.62, 0.72), snow);
	ROUGHNESS = mix(mix(0.9, 0.96, moss) - 0.4 * rain * (1.0 - moss), 0.95, snow);
	SPECULAR = 0.3;
	vec3 side = normalize(cross(NORMAL, vec3(0.31, 0.83, 0.46)));
	NORMAL = normalize(NORMAL + (side * bump.x + cross(NORMAL, side) * bump.y) * bumps * (1.0 - 0.8 * snow));
}
