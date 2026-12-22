shader_type spatial;
render_mode cull_back, depth_draw_always;
uniform vec3 deep : source_color = vec3(.026,.175,.205);
uniform vec3 shallow : source_color = vec3(.055,.38,.41);
uniform float opacity : hint_range(0.,1.) = .91;
uniform float foam_strength : hint_range(0.,2.) = 1.;
uniform float fade_distance = 95.;
varying vec3 pos;
varying vec3 norm;
float hash_cell(vec2 p) {
	vec3 q = fract(p.xyx*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float noise_field(vec2 p) {
	vec2 i=floor(p);
	vec2 t=smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(hash_cell(i),hash_cell(i+vec2(1,0)),t.x),
		mix(hash_cell(i+vec2(0,1)),hash_cell(i+vec2(1,1)),t.x),t.y);
}
void vertex(){
	pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	norm=MODEL_NORMAL_MATRIX*NORMAL;
}
void fragment(){
	vec3 n=normalize(norm);
	vec2 uv=pos.xz+pos.y*vec2(.32,.7);
	float t=TIME;
	float a=sin(dot(uv,vec2(2.6,.52))+t*1.8+sin(uv.y*.71+t));
	float b=sin(dot(uv,vec2(-.6,3.3))+t*1.1+cos(uv.x*1.3-t*.8));
	float c=sin(dot(uv,vec2(5.7,2.5))+t*2.7+a+b);
	float d=1.-smoothstep(8.,fade_distance,length(VERTEX));
	float turbulence=noise_field(pos.xz*4.+pos.y*.8+vec2(TIME,.2*TIME));
	vec3 ripple=vec3(a+c*.4,turbulence,b+c*.3)*.061*d;
	NORMAL=normalize((VIEW_MATRIX*vec4(normalize(n+ripple),0.)).xyz);
	float fresnel=pow(1.-clamp(abs(dot(NORMAL,VIEW)),0.,1.),3.);
	vec2 stream=vec2(pos.x*.85+pos.z*.65,pos.y+TIME*4.);
	float streaks=noise_field(stream*vec2(4.,.85)+vec2(.18*a,.12*b));
	float spray=noise_field(stream*vec2(13.,6.)+vec2(1.7*streaks,.6*a));
	float foam=foam_strength*smoothstep(.24,.95,COLOR.r)*(.30+.65*streaks+.42*spray);
	vec3 water=mix(deep,shallow,.55+.18*a*d+.16*b*d);
	water=mix(water,vec3(.38,.65,.71),fresnel*.65);
	ALBEDO=mix(water,vec3(.76,.9,.93),clamp(foam,0.,1.));
	ROUGHNESS=.30+foam*.28;
	SPECULAR=.48;
	ALPHA=opacity*clamp(.96+.12*fresnel+.15*foam,0.,1.)*COLOR.a;
}
