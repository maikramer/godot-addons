shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;

uniform sampler2D palette : filter_nearest, repeat_disable;
uniform sampler2D tracks : filter_linear, repeat_disable;
uniform vec2 tracks_origin;
uniform float radius = 70.0;
uniform vec3 tint = vec3(1.);
uniform float snow = 0.;
// Optional surface maps supplied by the terrain. Their coordinates are
// independent of the bend grid because snow remembers tracks for longer.
uniform sampler2D snow_tracks : filter_linear, repeat_disable, hint_default_black;
uniform vec3 snow_center;
uniform vec3 pressure_center;
uniform sampler2D pressure : repeat_enable, filter_linear, hint_default_black;
uniform vec2 wind = vec2(0.3,0.1);
uniform vec4 gust_front;
uniform float wind_phase;
uniform float gust_pulse = 0.;
uniform float wind_scale = 1.;
uniform bool ortho = false;
varying vec3 pigment;
varying vec3 sheen;
varying vec4 blossom;
varying vec3 pollen;
varying vec2 detail;

float thinning(float d) {
	float t = d / radius;
	float mid = 1. - .5 * clamp((d - .1 * radius + 2.) / 4., 0., 1.);
	float outer = 1. - .5 * clamp((t-.2)/.3,0.,1.) - .35 * clamp((t-.5)/.4,0.,1.);
	return mid * outer * clamp((1.-t)*10.,0.,1.);
}

float local_cover(vec2 p, float amount) {
	if (amount <= 0.) return 0.;
	float track = 0.;
	if (snow_center.z > .5) {
		vec2 rel = (p-snow_center.xy)/32.;
		if (max(abs(rel.x),abs(rel.y)) < .495) {
			track = textureLod(snow_tracks,rel+.5,0.).r;
		}
	}
	if (pressure_center.z > .5) {
		vec2 delta = abs(p-pressure_center.xy);
		float weight = 1.-smoothstep(1.9,2.48,max(delta.x,delta.y));
		if (weight > 0.) {
			float relief = textureLod(pressure,p/5.12,0.).x;
			track = mix(track,clamp(-relief*17.,0.,1.),weight);
		}
	}
	float drift = .84+.16*sin(p.x*2.1+sin(p.y*3.1))*sin(p.y*.75);
	return smoothstep(.04,.9,amount*drift)*(1.-.8*track);
}

void vertex() {
	// Input is the unscaled template. Compose in world space once.
	vec3 root = MODEL_MATRIX[3].xyz;
	float width = length(MODEL_MATRIX[0].xyz);
	float h = MODEL_MATRIX[1].y;
	vec2 axis = MODEL_MATRIX[0].xz / width;
	float x=VERTEX.x;
	float y=VERTEX.y;
	float kind=VERTEX.z;
	bool fan = kind>.5 && kind<1.5;
	bool far_tip = kind>1.5;
	float t = fan ? 1. : clamp(y,0.,1.);
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz-root;
	float dist = length(eye);
	float keep = ortho ? 1. : thinning(dist);
	// Same compression, thinning and wind damping as snow_overrides.
	float cover = local_cover(root.xz,snow);
	h *= 1. - .78 * cover;
	keep *= 1. - .65 * cover;
	float fade = smoothstep(0.,min(.045,keep*.45+.0001),keep-INSTANCE_CUSTOM.w);
	float widen = min(2.5,inversesqrt(max(.16,keep)));
	int row=int(INSTANCE_CUSTOM.x+.5);
	vec4 base = texelFetch(palette,ivec2(0,row),0);
	vec4 tip = texelFetch(palette,ivec2(1,row),0);
	vec4 dry = texelFetch(palette,ivec2(2,row),0);
	vec4 ground = texelFetch(palette,ivec2(3,row),0);
	vec4 shape = texelFetch(palette,ivec2(4,row),0);
	vec4 motion = texelFetch(palette,ivec2(5,row),0);
	vec4 head = texelFetch(palette,ivec2(6,row),0);
	vec4 flower = texelFetch(palette,ivec2(7,row),0);
	vec4 heart = texelFetch(palette,ivec2(8,row),0);
	vec4 variation = texelFetch(palette,ivec2(9,row),0);
	float bands = texelFetch(palette,ivec2(10,row),0).x;
	// Reserve two rows for the head, even on a short spike.
	if (!fan && !far_tip && head.x>0. && head.z==0.) {
		float start = 1. - (kind<=-5. ? 3. : 2.) / (-kind);
		t = mix(t/start*(1.-head.x),1.-head.x+(t-start)/(1.-start)*head.x,step(start,t));
	}
	float seed = INSTANCE_CUSTOM.z;
	float patch_tone = INSTANCE_CUSTOM.y;
	vec2 forward = MODEL_MATRIX[2].xz;
	vec2 uv = (root.xz-tracks_origin)/32.;
	vec2 push = vec2(0.);
	if (all(greaterThan(uv,vec2(0.))) && all(lessThan(uv,vec2(1.)))) {
		push = (textureLod(tracks,uv,0.).rg * 255.-128.)/127.;
	}
	float force = min(length(push),1.);
	float power = clamp(length(wind),0.,1.);
	vec2 dir = wind/max(.001,length(wind));
	float wave = (dot(root.xz,dir)/(26.-16.*power)-wind_phase)*TAU;
	float gust = clamp(.5+(.34*sin(wave)+.16*sin(.64*wave+root.x*.4))*(1.12+.82*power+.45*gust_pulse),0.,1.);
	float front=1.-smoothstep(0.,max(.01,gust_front.z),abs(dot(root.xz-gust_front.xy,dir)));
	gust+=front*gust_front.w;
	float flutter = sin(TIME*6.1+seed*TAU+root.z*1.8);
	vec2 bend = forward*shape.x + wind*wind_scale*(1.-.90*cover)*motion.y*(.14+.52*gust+.055*flutter)*(1.-motion.x);
	bend = mix(bend,push*1.15,force) + forward*shape.y*.54;
	vec2 curve = bend * t*t;
	float lift = t*(1.-.93*force*force) - min(.55,.28*dot(bend,bend)+.3*shape.y)*t*t*t*(1.-force);
	vec3 v = vec3(curve.x,lift,curve.y)*h;
	vec2 face = normalize(vec2(eye.z,-eye.x)+vec2(.00001));
	if (dot(face,axis)<0.) face=-face;
	float twist=shape.z*t*(seed*2.-1.)*TAU;
	vec2 side = normalize(mix(axis,face,.4));
	side = side*cos(twist)+vec2(-side.y,side.x)*sin(twist);
	float blade = mix(1.-pow(t,2.4),sin(PI*t)*.92+.08,motion.z);
	float pixel = ortho ? 0. : dist*2./max(1.,VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1].y));
	float span = max(width*widen,pixel)*max(.035,blade);
	float ear = (t-1.+head.x+.00001)/max(.0001,head.x);
	bool spike = head.x>0. && head.z==0.;
	if (spike && ear>=0.) {
		float bulge = mix(1.-ear,sin(PI*ear)*.87,head.w);
		if (variation.y>0.) bulge*=.77+.23*cos(ear*TAU*variation.y);
		span = max(width*.34,head.y*widen*max(.06,bulge));
	}
	vec3 n = normalize(vec3(forward.x,.95+t,forward.y)+vec3(side.x,0.,side.y)*x*shape.w);
	blossom=vec4(0.);
	pollen=heart.rgb;
	detail=vec2(0.);
	float clump = fract(dot(floor(root.xz),vec2(.75487766,.56984029)));
	vec3 c = mix(base.rgb,tip.rgb,pow(t,.7)) * mix(.82,1.12,clump)*(.94+.12*seed);
	vec3 straw = dot(c,vec3(.3,.59,.11))*vec3(1.25,1.1,.6);
	c = mix(c,straw,.36*smoothstep(.74,.95,fract(clump*5.3)));
	c *= mix(vec3(.95,1.01,1.04),vec3(1.06,1.,.91),clump);
	c = mix(c,dry.rgb,dry.a*smoothstep(.28,.72,patch_tone)*.4);
	c = mix(c,straw,min(1.,variation.z*smoothstep(.45,1.,t)*(.4+1.2*seed)));
	if(fan){
		float angle = TAU*x;
		float petals = max(4.,heart.w);
		float edge = .83+.17*cos(angle*petals);
		vec2 radial = vec2(cos(angle),sin(angle))*y;
		float r = max(.0001,head.y*.5*widen);
		vec2 delta = (axis*radial.x+forward*radial.y)*r*edge;
		v.xz += delta;
		v.y += r*y*variation.x - dot(delta,bend)*.6;
		n=normalize(vec3(-delta.x/r*variation.x+bend.x*.5,1.,-delta.y/r*variation.x+bend.y*.5));
		blossom = vec4(radial,flower.a,petals);
		c=flower.rgb*(.89+.21*seed);
	} else {
		if (far_tip && head.x>0. && t>.5) {
			c=flower.rgb;
			span=max(span,head.y*.65*widen);
		} else if(spike && ear>=0.){
			c=mix(tip.rgb,flower.rgb,smoothstep(0.,.32,ear))*(.78+.23*seed);
			detail=vec2(ear+.001,variation.y);
		}
		v.xz += side*x*span*.5;
	}
	if(seed<variation.w) c=dot(c,vec3(.3,.59,.11))*vec3(1.06,.94,.51);
	c=mix(c,ground.rgb,ground.a*(1.-smoothstep(0.,.35,t)));
	c*=mix(1.-base.a,1.,smoothstep(0.,.6,t));
	VERTEX=(VIEW_MATRIX*vec4(root+v*fade,1.)).xyz;
	NORMAL=mat3(VIEW_MATRIX)*n;
	vec3 mantle = vec3(.80,.83,.88)*max(tint,vec3(dot(tint,vec3(1./3.))));
	vec3 light_tint = mix(tint,mantle,cover);
	pigment = c * light_tint;
	pollen *= light_tint;
	sheen=vec3(tip.a*t,motion.w*smoothstep(.4,.8,t),bands);
	UV=vec2(x,t);
}

void fragment(){
	vec3 c=pigment;
	if(blossom.w>0.){
		float r=length(blossom.xy);
		float theta=atan(blossom.y,blossom.x+.00001);
		float crease=cos(theta*blossom.w);
		c*=.94+.06*crease+.08*r;
		float core=1.-smoothstep(blossom.z-.04,blossom.z+.04,r);
		c*=1.-.20*exp(-120.*(r-blossom.z)*(r-blossom.z));
		c=mix(c,pollen*(1.1-.26*r+.09*sin(theta*16.+r*57.)),core);
	} else if(detail.x>0.){
		float ridges=detail.y>0.?cos(detail.x*detail.y*TAU):sin(detail.x*52.+abs(UV.x)*3.);
		c*=.81+.13*ridges+.18*detail.x+.08*(1.-abs(UV.x));
	}
	ALBEDO=c;
	ROUGHNESS=.91;
	SPECULAR=sheen.y;
}

void light(){
	float diffuse=max(0.,dot(NORMAL,LIGHT))*.78+.22;
	if(sheen.z>1.) diffuse=floor(diffuse*sheen.z+.5)/sheen.z;
	float back=pow(max(0.,dot(-VIEW,LIGHT)),4.)*sheen.x;
	DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*(diffuse+back)/PI;
	SPECULAR_LIGHT+=LIGHT_COLOR*ATTENUATION*sheen.y*.09*pow(max(0.,dot(NORMAL,normalize(LIGHT+VIEW))),12.);
}
