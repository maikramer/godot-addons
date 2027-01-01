shader_type spatial;
render_mode cull_disabled, skip_vertex_transform;

uniform sampler2D palette : filter_nearest, repeat_disable;
uniform sampler2D tracks : filter_linear, repeat_disable;
uniform vec2 tracks_origin;
uniform float radius = 70.0;
uniform vec3 tint = vec3(1.);
uniform vec2 snow_height_range = vec2(-501., -500.);
uniform float snow = 0.;
// Optional surface maps supplied by the terrain. Their coordinates are
// independent of the bend grid because snow remembers tracks for longer.
uniform sampler2D snow_tracks : filter_linear, repeat_disable, hint_default_black;
uniform vec3 snow_center;
uniform vec3 pressure_center;
uniform sampler2D pressure : repeat_enable, filter_linear, hint_default_black;
uniform vec2 wind = vec2(0.3,0.1);
uniform vec4 gust_front;
uniform vec2 wind_offset;
uniform float wetness = 0.;
uniform int ripple_count = 0;
uniform vec4 ripples[4]; // XZ centre, current radius, amplitude.
uniform float gust_pulse = 0.;
uniform float wind_scale = 1.;
uniform bool ortho = false;
varying vec3 pigment;
varying vec3 sheen;
varying vec4 blossom;
varying vec3 pollen;
varying vec3 detail;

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

// Reserve the top rows for the ear, including a curved stem below it.
float stalk(float y, float rows, float ear_length) {
	float split = 1. - (rows >= 5. ? 3. : 2.) / rows;
	return y < split ? y/split*(1.-ear_length)
		: 1.-ear_length+(y-split)/(1.-split)*ear_length;
}

// The crest pushes out, followed by a smaller elastic return.
vec2 impulse(vec2 root) {
	vec2 delta = vec2(0.);
	for (int i = 0; i < ripple_count; i++) {
		vec4 front = ripples[i];
		vec2 offset = root-front.xy;
		float d = length(offset);
		float behind = front.z-d;
		float crest = 1.-smoothstep(0.,.76,abs(behind));
		float recoil = 1.-smoothstep(0.,.68,abs(behind-.87));
		delta += offset/max(.18,d)*front.w*(.89*crest-.28*recoil);
	}
	return delta;
}

void vertex() {
	// Input is the unscaled template. Compose in world space once.
	vec3 root = MODEL_MATRIX[3].xyz;
	float width = length(MODEL_MATRIX[0].xz);
	float h = MODEL_MATRIX[1].y;
	float short_grass = 1.-smoothstep(.08,.25,h);
	vec2 axis = MODEL_MATRIX[0].xz / width;
	float x=VERTEX.x;
	float y=VERTEX.y;
	float kind=VERTEX.z;
	bool fan = kind>.5 && kind<1.5;
	bool far_tip = kind>1.5 && kind<2.5;
	bool leaf = kind>2.5;
	float t = fan ? 1. : clamp(y,0.,1.);
	vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz-root;
	float dist = length(eye);
	float keep = ortho ? 1. : thinning(dist);
	// Same compression, thinning and wind damping as snow_overrides.
	float cover = local_cover(root.xz,snow * smoothstep(snow_height_range.x, snow_height_range.y, root.y));
	width = min(width, h*.21);
	h *= 1. - .78 * cover;
	keep *= 1. - .65 * cover;
	float fade = smoothstep(0.,min(.045,keep*.45+.0001),keep-INSTANCE_CUSTOM.w);
	// Collapse culled instances before sampling the palette or the wind.
	// Secondary leaves taper away before the block switches to medium LOD.
	float near_mix = smoothstep(.045*radius, .08*radius, dist);
	if (leaf) fade *= 1. - near_mix;
	if (fade <= 0.) {
		VERTEX = (VIEW_MATRIX * vec4(root, 1.)).xyz;
		NORMAL = vec3(0., 1., 0.);
	} else {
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
		// Close rows converge on the same three rows as the next mesh.
		// The last transition finishes before the nearest corner of a
		// 12 m tile can switch, allowing one metre between selections.
		float far_end = radius*.5-9.5;
		float far_mix = ortho ? 0. : smoothstep(far_end-radius*.12,far_end,dist);
		bool spike = !leaf && head.x>0. && head.z==0.;
		if (kind < 0.) {
			float mid = floor(y*3.+.5)/3.;
			if (spike) {
				t = stalk(y,-kind,head.x);
				mid = stalk(mid,3.,head.x);
			}
			t = mix(t,mid,near_mix);
			t = mix(t,step(.5,y),far_mix);
		}
		float seed = INSTANCE_CUSTOM.z;
		float patch_tone = INSTANCE_CUSTOM.y;
		vec2 forward = MODEL_MATRIX[2].xz;
		vec2 uv = (root.xz-tracks_origin)/32.;
		vec2 push = vec2(0.);
		float force = 0.;
		if (all(greaterThan(uv,vec2(0.))) && all(lessThan(uv,vec2(1.)))) {
			vec3 track = textureLod(tracks,uv,0.).rgb;
			push = (track.rg*255.-128.)/127.;
			force = track.b;
		}
		// Integer wave vectors make each axis periodic over 64 metres.
		vec2 p = (root.xz-wind_offset)*(TAU/64.);
		float wave = sin(dot(p,vec2(3.,1.)));
		float ripple = sin(dot(p,vec2(-2.,5.)) + 1.4*wave);
		float eddy = sin(dot(p,vec2(7.,-6.)) + ripple);
		float power = min(length(wind),1.);
		vec2 dir = wind/max(.001,length(wind));
		float gust = clamp(.48 + (.28*wave+.16*ripple+.09*eddy)*(1.+power+.5*gust_pulse),0.,1.);
		float front = 1.-smoothstep(0.,max(.01,gust_front.z),abs(dot(root.xz-gust_front.xy,dir)));
		gust += front*gust_front.w;
		float flutter = sin(TIME*6.1+seed*TAU+root.z*1.8);
		float wet = wetness*(1.-cover);
		vec2 air = wind + vec2(-wind.y,wind.x)*(.19*ripple+.09*flutter);
		vec2 sway = air*wind_scale*(1.-.90*cover)*motion.y*(.13+.54*gust+.05*flutter)*(1.-motion.x);
		float droop = shape.y + wet*.13;
		vec2 lean = forward*(shape.x*(.76+.48*seed)+droop*.54);
		if (leaf) {
			// Spread the short pair to opposite sides, away from the main stem.
			float sign_x = kind < 3.5 ? 1. : -1.;
			float size = fract(seed*7.37 + sign_x*.23);
			h *= .55 + .31*size;
			width = min(max(width, .029)*(.91+.32*size),h*.22);
			forward = normalize(axis*sign_x - forward*(.32+.78*size));
			axis = vec2(forward.y,-forward.x);
			lean = forward*(.42+.28*size);
			droop *= .58;
			sway *= .72;
		}
		if (ripple_count > 0) {
			sway += impulse(root.xz)*(1.-.8*cover)*(1.-.38*motion.x);
		}
		vec2 bend = (lean+sway)*(1.-force) + push*.96;
		// Limit extreme storms without shortening the root or stretching the tip.
		bend *= inversesqrt(max(1.,dot(bend,bend)));
		vec2 curve = bend*t*mix(leaf ? .42+.58*t : t,1.,force);
		float lift = t*(1.-.91*force) - min(.55,.38*dot(bend,bend)+.32*droop)*t*t*t*(1.-force);
		vec3 v = vec3(curve.x,lift,curve.y)*h;
		vec2 face = normalize(vec2(eye.z,-eye.x)+vec2(.00001));
		// Bias the plane towards the eye continuously. Flipping the face
		// at 90 degrees makes a line of blades flicker as the camera orbits.
		float twist=shape.z*t*(seed*2.-1.)*TAU;
		vec2 side = normalize(axis + face*dot(axis,face)*1.65);
		side = side*cos(twist)+vec2(-side.y,side.x)*sin(twist);
		float blade = mix(1.-pow(t,2.4),sin(PI*t)*.92+.08,motion.z);
		float pixel = ortho ? 0. : dist*2./max(1.,VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1].y));
		float span = max(width*widen,pixel)*max(.035,blade);
		float shaft_span = span;
		if (leaf) span *= 1.25;
		float ear = (t-1.+head.x+.00001)/max(.0001,head.x);
		if (spike && ear>=0.) {
			float bulge = mix(1.-ear,sin(PI*ear)*.87,head.w);
			if (variation.y>0.) bulge*=.77+.23*cos(ear*TAU*variation.y);
			span = max(width*.34,head.y*widen*max(.06,bulge));
		}
		vec3 n = normalize(vec3(forward.x,1.18+t+short_grass,forward.y)
			+ vec3(side.x,0.,side.y)*x*shape.w
			- vec3(bend.x,0.,bend.y)*t*.7);
		blossom=vec4(0.);
		pollen=heart.rgb;
		detail=vec3(0.);
		// Use the continuous colour noise from the scatterer instead of metre
		// squares. The smaller, off-axis swaths break up uniform ground cover.
		float swath = sin(dot(root.xz,vec2(1.73,.81)) + 6.*patch_tone);
		float clump = clamp(.16 + .68*patch_tone + .19*swath,0.,1.);
		vec3 c = mix(base.rgb,tip.rgb,pow(t,.8)) * (.81+.32*clump)*(.86+.26*seed);
		c *= mix(vec3(.81,1.04,.95),vec3(1.12,1.,.78),clump);
		c = mix(c,dry.rgb,dry.a*smoothstep(.36,.83,clump)*.37);
		vec3 straw = dot(c,vec3(.3,.59,.11))*vec3(1.35,1.08,.48);
		c = mix(c,straw,min(1.,variation.z*smoothstep(.52,1.,t)*(.35+1.2*seed)));
		// Rain weighs down the tips. A travelling highlight follows the gust.
		c *= 1. + t*(.18*gust-.05)*power*min(1.,wind_scale*motion.y)*(1.-cover);
		if (leaf) c = mix(c,tip.rgb,.14+.15*t)*vec3(.94,1.01,.94);
		if(fan){
			// Each group of three outer vertices meets at one octagon
			// vertex. The cup tilts with the stalk and opens petal by petal.
			float angle = TAU*mix(x,floor(x*8.+.5)/8.,near_mix);
			float petals = max(4.,heart.w);
			float lobe = cos(angle*petals);
			float edge = .83+.17*lobe*(1.-near_mix);
			vec2 radial = vec2(cos(angle),sin(angle))*y;
			float r = head.y*.5*widen*(1.-far_mix);
			vec2 petal = axis*radial.x+forward*radial.y;
			vec2 tilt = bend*.68 + forward*(seed-.5)*.47;
			float cup = variation.x + (.105*lobe+.09*radial.y)*(1.-near_mix);
			v.xz += petal*r*edge;
			v.y += r*(y*cup-dot(petal,tilt)*edge);
			vec2 slope = tilt-petal*cup;
			n=normalize(vec3(slope.x,1.,slope.y));
			blossom = vec4(radial,flower.a,petals);
			c=flower.rgb*(.89+.21*seed);
		} else {
			if (spike && ear>=0. && !far_tip) {
				c=mix(tip.rgb,flower.rgb,smoothstep(0.,.32,ear))*(.78+.23*seed);
				detail=vec3(ear+.001,variation.y,1.-far_mix);
			}
			// Transfer the flower or ear colour to a narrow distant tip.
			// A broad tip spreading over the entire stem looks like a flare.
			if (!leaf && head.x>0. && t>.5) {
				float blend = far_tip ? 1. : far_mix;
				c=mix(c,mix(tip.rgb,flower.rgb,.76),blend);
				span=mix(span,max(shaft_span,head.y*.36*widen),blend);
			}
			v.xz += side*x*span*.5;
		}
		if(seed<variation.w) c=dot(c,vec3(.3,.59,.11))*vec3(1.06,.94,.51);
		c=mix(c,ground.rgb,ground.a*(1.-smoothstep(0.,.35,t)));
		c*=mix(1.-base.a*(1.-.62*short_grass),1.,smoothstep(0.,.55,t));
		VERTEX=(VIEW_MATRIX*vec4(root+v*fade,1.)).xyz;
		NORMAL=mat3(VIEW_MATRIX)*n;
		vec3 mantle = vec3(.80,.83,.88)*max(tint,vec3(dot(tint,vec3(1./3.))));
		vec3 light_tint = mix(tint,mantle,cover);
		pigment = c * light_tint;
		pollen *= light_tint;
		sheen=vec3(tip.a*t,motion.w*smoothstep(.2,.85,t)*(1.+2.2*wet),bands);
		UV=vec2(x,t);
	}
}

void fragment(){
	vec3 c=pigment;
	if(blossom.w>0.){
		float r=length(blossom.xy);
		float theta=atan(blossom.y,blossom.x+.00001);
		float crease=cos(theta*blossom.w);
		float vein=pow(max(0.,-crease),4.)*smoothstep(.2,.85,r);
		c*=(.71+.13*crease+.37*r)*(1.-.19*vein);
		float core=1.-smoothstep(blossom.z-.04,blossom.z+.04,r);
		c*=1.-.20*exp(-120.*(r-blossom.z)*(r-blossom.z));
		c=mix(c,pollen*(1.1-.26*r+.09*sin(theta*16.+r*57.)),core);
	} else if(detail.x>0.){
		float rows = detail.y>0. ? detail.y : 8.;
		float grain = (detail.x*rows-.46*abs(UV.x)+.25*step(0.,UV.x))*TAU;
		float ridges = cos(grain)*(1.-smoothstep(1.,4.,fwidth(grain)));
		float keel = 1.-smoothstep(0.,.13+fwidth(UV.x),abs(UV.x));
		vec3 husk = vec3(1.,.93,.78)*(.81+.21*ridges+.16*detail.x+.16*keel);
		c *= mix(vec3(1.),husk,detail.z);
	} else {
		float across = abs(UV.x);
		float footprint = fwidth(UV.x);
		float midrib = 1.-smoothstep(0.,.105+footprint,across);
		float rim = smoothstep(.78,1.,across);
		float fine = 1.-smoothstep(.16,.85,footprint);
		c *= 1.+fine*(.15*midrib+.11*rim-.05+.065*UV.x);
	}
	ALBEDO=c;
	ROUGHNESS=mix(.91,.48,wetness);
	SPECULAR=sheen.y;
}

void light(){
	float diffuse=max(0.,dot(NORMAL,LIGHT))*.73+.27;
	if(sheen.z>1.) diffuse=floor(diffuse*sheen.z+.5)/sheen.z;
	float back=pow(max(0.,dot(-VIEW,LIGHT)),4.)*sheen.x;
	DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*(diffuse+back)/PI;
	SPECULAR_LIGHT+=LIGHT_COLOR*ATTENUATION*sheen.y*.085*pow(max(0.,dot(NORMAL,normalize(LIGHT+VIEW))),12.+20.*wetness);
}
