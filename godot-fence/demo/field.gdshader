shader_type spatial;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 base = floor(p);
	vec2 t = smoothstep(vec2(0.), vec2(1.), fract(p));
	return mix(mix(hash(base), hash(base+vec2(1,0)),t.x),
			mix(hash(base+vec2(0,1)),hash(base+vec2(1)),t.x),t.y);
}

varying vec2 ground;
void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}
void fragment() {
	float n = noise(ground*.6)*.6 + noise(ground*3.)*.22 + noise(ground*12.)*.18;
	vec3 grass = mix(vec3(.102,.157,.094),vec3(.39,.40,.16),n);
	float path = abs(fract((ground.y+1.75)/3.5)-.5)*3.5;
	float wear = smoothstep(.25,.75,path+n*.72);
	ALBEDO = mix(vec3(.31,.21,.125),grass,wear) * (.85+.3*noise(ground*110.));
	ROUGHNESS = .96;
}
