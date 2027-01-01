#ifdef PROCEDURAL_STONE
uniform vec3 tint : source_color = vec3(0.48, 0.46, 0.43);
#else
uniform sampler2D mineral : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D moss : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
#endif
uniform float habitat = 1.0;
uniform float dry_roughness = 0.96;

// The outline overlay owns slots 0..2. Each lode crosses the whole mesh in local
// space, even across UV islands, so the grain follows the recoil of the pick.
instance uniform vec4 bedding : instance_index(3) = vec4(0.22, 0.94, -0.26, 0.0);
instance uniform vec4 lode : instance_index(4) = vec4(0.0); // linear colour, fraction broken
instance uniform vec4 strike : instance_index(5) = vec4(0.0); // local hit, valid flag
varying vec3 point;
varying float up;
varying float altitude;
varying float phase;

void vertex() {
	point = VERTEX;
	altitude = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	up = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
	phase = fract(dot(MODEL_MATRIX[3].xz, vec2(0.137, 0.319)));
}

// Eight corners of a 3D cell. Keep the folds continuous across sharp edges.
vec4 corners(vec4 n) {
	vec4 h = fract(n * 0.1031);
	h *= h + 33.33;
	return fract(h * (h + h));
}

float grain(vec3 p) {
	vec3 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	vec4 cell = dot(floor(p), vec3(1.0, 57.0, 113.0)) + vec4(0.0, 1.0, 57.0, 58.0);
	vec4 h = mix(corners(cell), corners(cell + 113.0), t.z);
	vec2 row = mix(h.xy, h.zw, t.y);
	return mix(row.x, row.y, t.x) - 0.5;
}

void fragment() {
#ifdef PROCEDURAL_STONE
	vec3 sample_point = point + vec3(phase * 13.0);
	float wash = grain(sample_point * 2.7);
	float grit = grain(sample_point * 26.0);
	vec4 base = vec4(tint * (1.0 + 0.44 * wash + 0.24 * grit), 0.60 + wash * 0.78 + grit * 0.21);
	vec4 growth = vec4(vec3(0.065, 0.105, 0.032) * (1.0 + grit), 0.94);
	vec3 bump = vec3(0.5 + grit * 0.2, 0.5, 1.0);
#else
	vec4 base = texture(mineral, UV);
	vec4 growth = texture(moss, UV);
	vec3 bump = texture(relief, UV).rgb;
#endif
	float rain = quarry_climate.x;
	vec3 stone = base.rgb * COLOR.rgb * 2.4;
	float ore = 0.0;
	float detail = 1.0 - smoothstep(12.0, 34.0, length(VERTEX));
	float fleck = 0.0;
	float fresh = 0.0;
	float fault = 0.0;
	float lip = 0.0;
	float bed = dot(point, bedding.xyz) - bedding.w;
	float aa = max(0.002, fwidth(bed) * 0.75);
	float footprint = length(fwidth(point));
	vec3 face = cross(dFdx(VERTEX), dFdy(VERTEX));
	face *= sign(dot(face, NORMAL)) * inversesqrt(max(dot(face, face), 1e-20));
	if (detail > 0.0) {
		vec3 p = point + vec3(phase * 13.0);
		float fold = grain(p * 3.6);
		float chip = grain(p * 17.0) * (1.0 - smoothstep(0.03, 0.09, footprint));
		fleck = grain(p.yzx * 59.0) * (1.0 - smoothstep(0.009, 0.034, footprint));
		float warped = bed + 0.115 * fold + 0.036 * chip + 0.009 * fleck;
		float layer = sin(warped * 42.0 + 3.0 * fold);
		// Planar breaks catch the light while the original smooth normals keep worn edges.
		NORMAL = normalize(mix(NORMAL, face, 0.40 * detail));
		float beds = smoothstep(-0.10, 0.12, layer + chip * 0.7) - 0.5;
		float tone = 0.46 * fold + 0.27 * chip + 0.27 * fleck + 0.22 * beds;
		float ridge = (1.0 - smoothstep(0.0, 0.17, abs(layer + chip * 0.7))) * max(fold + 0.21, 0.0);
		tone += ridge * 0.42;
		stone *= 1.0 + detail * (tone + 0.16 * (phase - 0.5));
		// Thin splits run along the bedding. A secondary vein forks out of the main seam.
		float split = abs(fract(warped * 4.2 + 0.5) - 0.5);
		float crack = (1.0 - smoothstep(0.008, 0.042 + 0.022 * lode.a, split)) * smoothstep(-0.16, 0.22, chip - fold);
		stone *= 1.0 - (0.53 + 0.36 * lode.a) * crack * detail;
		if (strike.w > 0.0) {
			// A metre-scaled fracture field centred on the last blow. The split
			// follows the bedding, then forks across it as the pick cuts deeper.
			vec3 q = mat3(MODEL_MATRIX) * (point - strike.xyz);
			float radius = length(q);
			float reach = 0.21 + 0.47 * lode.a;
			float broken = (1.0 - smoothstep(reach * 0.40, reach, radius + chip * 0.1)) * detail;
			fresh = (1.0 - smoothstep(0.03, reach * 0.55, radius + chip * 0.11)) * detail;
			float jag = (0.12 * chip + 0.024 * fleck) * smoothstep(0.0, 0.17, radius);
			vec3 across = normalize(mat3(MODEL_MATRIX) * vec3(bedding.z, 0.0, -bedding.x));
			float rise = dot(q, normalize(MODEL_NORMAL_MATRIX * bedding.xyz));
			float cut = dot(q, across);
			float fork = min(abs(rise + jag), abs(cut + 0.37 * rise - jag));
			fork = min(fork, abs(cut - 1.32 * rise + jag) * 1.25);
			float span = mix(0.002, 0.010, broken * lode.a);
			fault = broken * (1.0 - smoothstep(span * 0.3, span + aa, fork));
			lip = broken * (1.0 - smoothstep(span, span + aa + 0.008, fork)) - fault;
		}
		if (lode.r > 0.0) {
			float branch = warped - 0.22 * dot(point, vec3(bedding.z, 0.0, -bedding.x)) + 0.09 * chip;
			float seam = min(abs(warped), abs(branch) * (2.65 - 0.96 * lode.a));
			float width = (0.022 + 0.013 * lode.a + 0.028 * fresh) * clamp(0.84 + 1.65 * chip + fold, 0.14, 1.65);
			float edge = seam - width;
			float halo = 1.0 - smoothstep(-aa, 0.026 + aa, edge);
			ore = detail * (1.0 - smoothstep(-aa, aa, edge));
			stone *= 1.0 - detail * halo * (0.50 + 0.25 * lode.a);
			float grain_light = smoothstep(-0.24, 0.20, chip + fleck + bump.x - 0.5);
			vec3 facets = mix(lode.rgb * 0.25, lode.rgb, grain_light);
			facets = mix(facets, vec3(0.84, 0.82, 0.70), 0.48 * smoothstep(0.21, 0.44, fleck - chip));
			stone = mix(stone, facets * (0.84 + 0.42 * lode.a), ore);
		}
		// Darker, soil-stained foot where the rock emerges from the ground.
		float foot = 1.0 - smoothstep(0.02, 0.24, point.y + 0.09 * fold + 0.04 * chip);
		stone *= mix(vec3(1.0), vec3(0.60, 0.51, 0.42), foot * detail);
	}
	float threshold = base.a + 0.075 * fleck * detail + 0.08 * (0.4 - up);
	float edge = (quarry_climate.y * habitat - threshold) * 12.0;
	float cover = smoothstep(-0.5, 0.5, edge) * (1.0 - ore) * (1.0 - fresh);
	float rim = max(0.0, 1.0 - abs(edge + 0.68) * 2.3) * 0.18 * (1.0 - ore);
	stone = mix(stone, vec3(0.31, 0.33, 0.19), rim);
	vec3 velvet = growth.rgb * COLOR.rgb * (2.65 + 1.2 * fleck * detail);
	vec3 colour = mix(stone, velvet, cover) * (1.0 - rain * (0.42 - 0.24 * ore));
	colour = mix(colour, vec3(0.57, 0.51, 0.41), (0.23 * fresh + 0.36 * lip) * (1.0 - ore));
	colour *= 1.0 - 0.89 * fault;
	float rough = mix(growth.a * dry_roughness, 0.96, cover) - rain * (0.24 + 0.17 * max(up, 0.0));
	float snow = smoothstep(0.44, 0.62, up + (threshold - 0.5) * 0.19) * quarry_climate.z * smoothstep(snow_line.x, snow_line.y, altitude);
	snow *= 1.0 - fresh;
	ALBEDO = mix(colour, vec3(0.54, 0.62, 0.72), snow);
	ROUGHNESS = mix(mix(rough, 0.29 - 0.12 * rain, ore), 0.95, snow);
#ifndef PROCEDURAL_STONE
	NORMAL_MAP = bump;
	NORMAL_MAP_DEPTH = (1.14 - 0.50 * cover) * (1.0 - 0.8 * snow);
#endif
}
