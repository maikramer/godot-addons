// Same 5 RGBA records per node and 2 per trunk ring as GrowthState::encode.
uniform sampler2D growth_table : filter_nearest, repeat_disable;
uniform bool growing = false;
vec4 record_at(int i) {
	return texelFetch(growth_table, ivec2(i % 256, i / 256), 0);
}

vec3 grown(vec4 tag, vec4 axis, vec4 off, inout float radius, inout float leaf_scale) {
	int kind = int(tag.y);
	if (kind >= 7) {
		vec4 header = record_at(0);
		int index = 1 + 5 * int(header.x) + 2 * int(axis.w + .5);
		vec4 a = record_at(index);
		vec4 b = record_at(index + 1);
		radius = a.w + off.w * b.x;
		int flags = int(header.z);
		if (kind == 9 && (flags & 2) != 0) {
			radius = 0.;
			return a.xyz + vec3(0., header.w, 0.) + off.xyz;
		}
		if (kind == 8 && (flags & 1) == 0) return a.xyz;
		vec3 v = kind == 9 ? axis.xyz : off.xyz;
		float s = sin(b.y), c = cos(b.y);
		return a.xyz + radius * vec3(v.x*c+v.z*s,v.y,-v.x*s+v.z*c);
	}
	int i = 1 + 5 * int(tag.x);
	vec4 a = record_at(i), b = record_at(i+1), c = record_at(i+2);
	vec4 d = record_at(i+3), e = record_at(i+4);
	vec3 anchor = a.xyz + a.w*axis.xyz;
	int flags = int(e.w);
	int required = 1;
	radius = mix(b.x,b.y,axis.w);
	if (kind == 1) {
		float flush = b.w<0. ? 1. : smoothstep(0.,1.,b.w-tag.z);
		leaf_scale=b.z*flush;
		return anchor + off.xyz*leaf_scale;
	} else if (kind == 2) {
		anchor=mix(c.xyz,d.xyz,axis.w);
		radius=mix(c.w,d.w,smoothstep(0.,1.,axis.w));
		required=2;
	} else if (kind >= 3) {
		bool collar = kind==4 || kind==6;
		anchor=kind>=5 ? e.xyz : (collar ? c.xyz : a.xyz);
		radius=collar ? c.w : b.x;
		required=collar ? 8 : 4;
	}
	return (flags & required) != 0 ? anchor + radius*off.xyz : a.xyz;
}
