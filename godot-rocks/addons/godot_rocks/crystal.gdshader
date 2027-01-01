shader_type spatial;

// Opaque prisms share their material across the deposit. The larger crystal
// keeps its original growth transform and the small grains emerge with damage.
instance uniform vec3 pigment : instance_index(3) = vec3(0.04, 0.55, 0.63);
instance uniform float exposure : instance_index(4) = 0.0;
instance uniform vec4 strike : instance_index(5) = vec4(0.0);
uniform bool iron = false;
varying vec3 local;

void vertex() {
	local = VERTEX;
	VERTEX.y *= 1.0 + 0.52 * exposure;
	if (strike.w > 0.0) {
		// The pick chips away the grains it touches, uncovering their neighbours.
		float gap = distance(strike.xyz, INSTANCE_CUSTOM.xyz);
		VERTEX *= smoothstep(0.024 + 0.045 * exposure, 0.125, gap);
	}
}

void fragment() {
	float height = smoothstep(-0.045, 0.31, local.y);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float band = local.y + local.x * 0.33 - local.z * 0.47;
	float planes = sin(39.0 * band + 1.7 * sin(28.0 * local.x + COLOR.r * 6.0) + COLOR.r * 8.0);
	vec3 body = pigment * COLOR.rgb * (0.27 + 0.75 * height + 0.11 * planes);
	if (iron) {
		float oxide = smoothstep(0.44, 0.88, COLOR.r + 0.27 * planes);
		ALBEDO = mix(vec3(0.11, 0.095, 0.085), body, oxide);
		METALLIC = 0.69 - 0.43 * oxide;
		ROUGHNESS = 0.34 + 0.29 * oxide;
	} else {
		float glint = 0.14 * smoothstep(0.94, 1.0, planes) + 0.48 * rim;
		vec3 tip = mix(pigment, vec3(1.0), 0.78);
		ALBEDO = mix(body, tip, height * (glint + 0.42 * smoothstep(0.26, 0.42, local.y)));
		EMISSION = pigment * (0.035 + height * (0.12 + 0.34 * rim));
		ROUGHNESS = 0.19;
		SPECULAR = 0.72;
	}
}
