shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "res://addons/godot_flora/growth.gdshaderinc"
uniform sampler2D weather : filter_nearest, repeat_disable;
uniform sampler2D scan_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D veins : filter_linear_mipmap;
uniform sampler2D atlas : filter_nearest, repeat_disable;
uniform sampler2D picked : filter_nearest, repeat_disable;
uniform int picked_count=0;
uniform int part=0; // wood, leaves, flowers, cut, impostor
uniform int style=0;
uniform bool scanned=false;
uniform bool veined=false;
uniform bool deciduous=false;
uniform bool flowering=false;
uniform bool instanced=false;
uniform bool lying=false;
uniform bool undergrowth=false;
uniform vec4 individual=vec4(0.);
uniform vec3 wood : source_color;
uniform vec3 leaf : source_color;
uniform vec3 autumn : source_color;
uniform vec3 bloom : source_color;
uniform vec3 fruit : source_color;
uniform vec3 transmission : source_color;
uniform vec4 response;
uniform vec4 shading;
uniform vec2 bark_width;
uniform float height=6.;
uniform float atlas_span;
uniform float atlas_y;
varying vec3 world;
varying flat vec4 status;
varying flat vec4 season;
varying flat vec3 mood;
varying flat float phase;
varying flat float tint;
varying float local_height;
varying flat float wind_power;
varying flat vec4 see;
varying flat vec4 view_settings;

vec4 climate(int i){return texelFetch(weather,ivec2(i,0),0);}
float hash(float v){return fract(sin(v)*43758.5453);}

void vertex(){
	status=instanced ? INSTANCE_CUSTOM : individual;
	vec3 base=MODEL_MATRIX[3].xyz;
	tint=hash(dot(base.xz,vec2(18.748,35.758)));
	season=climate(0);
	mood=climate(1).xyz;
	see=climate(4);
	view_settings=climate(5);
	phase=CUSTOM0.w;
	if(growing) VERTEX=grown(CUSTOM1,CUSTOM2,CUSTOM3,UV2.x);
	if(part==4){
		vec3 dir=normalize(CAMERA_POSITION_WORLD-base);
		vec3 right=normalize(vec3(dir.z,0.,-dir.x)+vec3(.00001,0.,0.));
		vec3 up=cross(dir,right);
		vec3 eye=transpose(mat3(MODEL_MATRIX))*dir;
		float angle=atan(eye.x,eye.z);
		float frame=mod(floor(angle*1.27323954+.5),8.);
		UV=vec2((frame+UV.x)/8.,UV.y*.5);
		VERTEX=vec3(0.,atlas_y,0.)+inverse(mat3(MODEL_MATRIX))*(right*VERTEX.x+up*VERTEX.y)*atlas_span*length(MODEL_MATRIX[1].xyz);
		NORMAL=normalize(transpose(mat3(MODEL_MATRIX))*dir);
	}
	local_height=VERTEX.y;
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec4 wind=climate(2);
	float time=wind.w;
	vec2 direction=wind.xy;
	vec4 gust=climate(3);
	float front=1.-smoothstep(0.,max(gust.z,.01),abs(dot(base.xz-gust.xy,direction)));
	wind_power=wind.z+front*gust.w;
	float h=clamp(local_height/max(.1,height),0.,1.25);
	float wave=sin(dot(base.xz,vec2(.33,.14))+time*response.z*1.85)+.42*sin(base.x*.56-time*2.8);
	vec2 motion=direction*(.52+.49*wave)*wind_power*response.x;
	motion+=vec2(sin(time*19.),cos(time*15.))*max(0.,status.w);
	vec3 delta=vec3(motion.x,0.,motion.y)*height*.096*h*h;
	if(part==1||part==2) delta+=CUSTOM0.xyz*sin(phase+time*response.w*8.)*.55*response.y*wind_power;
	if(!lying && part!=4 && (undergrowth || part==1 || part==2)){
		for(int i=0;i<int(mood.z);i++){
			vec4 body=climate(6+i);
			vec2 rel=world.xz-body.xz;
			float power=(1.-smoothstep(.0,body.w,length(rel)))*(1.-smoothstep(.75,1.4,abs(world.y-body.y)));
			delta.xz+=normalize(rel+vec2(.001))*body.w*power*smoothstep(.0,.38,local_height);
			delta.y-=.22*power;
		}
	}
	if(!lying){
		VERTEX+=inverse(mat3(MODEL_MATRIX))*delta;
		world+=delta;
	}
}

void fragment(){
 if(status.w<0.) {
  bool incoming=status.w<=-3.;
  float blend=-status.w-(incoming?3.:1.);
  float threshold=fract(52.982*fract(dot(floor(FRAGCOORD.xy),vec2(.06711056,.00583715))));
  if((threshold<blend)!=incoming) discard;
 }
	float look=floor(status.x+.00001);
	float sick=fract(status.x)*2.;
	float fire=floor(status.z*.5);
	float charred=clamp(status.z-2.*fire,0.,1.);
	float turn=clamp(season.x+(tint-.5)*.24,0.,1.);
	float loss=deciduous ? clamp(season.y+(tint-.5)*season.y*(1.-season.y)*.65,0.,1.) : 0.;
	loss=max(loss,max(sick*.88,smoothstep(.09,.87,charred)));
	bool card=part==1 || part==2;
	bool flower=part==2 || (card && COLOR.a<.125);
	bool edible=part==1 && COLOR.a>.125 && COLOR.a<.5;
	float moment=fract(phase*7.31+.137);
	float amount=1.;
	float shade=1.;
	if(part==4){
		vec4 tree=texture(atlas,UV);
		vec4 leaves=texture(atlas,UV+vec2(0.,.5));
		card=leaves.a>.5 && leaves.b>=loss && loss<1.;
		flower=flowering && leaves.b<season.w;
		card=card||flower;
		vec4 data=card ? leaves : tree;
		if(data.a<.5) discard;
		amount=data.r*2.04;
		shade=.55+.6*data.g;
	}else if(card){
		if(flower){
			if(moment>=season.w || sick>.85 || charred>.55) discard;
		}else if(edible){
			if(season.w>0. || season.y>moment*.67 || charred>.6) discard;
			for(int i=0;i<picked_count;i++) if(texelFetch(picked,ivec2(i%256,i/256),0).r==phase)discard;
		}else if(moment<loss)discard;
	}
	vec3 pigment=card ? (deciduous ? mix(leaf,autumn,turn) : leaf) : wood;
	if(look==1.)pigment=mix(pigment,vec3(.72,.87,1.07)*dot(pigment,vec3(.28,.54,.18)),.42);
	if(look==2.)pigment*=vec3(1.22,1.04,.82);
	if(look==3.)pigment*=vec3(.74,.92,.72);
	pigment*=mix(vec3(.89,.94,1.04),vec3(1.12,1.05,.87),tint);
	vec3 albedo=pigment*amount*shade;
	float rough=.87;
	if(card){
		if(part!=4){
			albedo*=COLOR.rgb*4.;
			if(flower) albedo=bloom*COLOR.rgb*4.;
			else if(edible) albedo=fruit*(.63+.37*max(0.,NORMAL.y));
			else if(scanned)albedo*=clamp(.42+texture(scan_color,UV).rgb*2.65,vec3(.56),vec3(1.65));
			else if(veined)albedo*=1.+texture(veins,UV).r*shading.w*.75;
			albedo*=mix(.56,1.,UV2.y)*mix(1.+shading.z,1.,UV2.x);
		}else if(flower)albedo=bloom;
		albedo=mix(albedo,vec3(.23,.095,.028),sick*.45);
		rough=shading.y;
		if(!edible)BACKLIGHT=transmission*albedo*shading.x*.74;
	}else if(part==3){
		float rings=length(UV-.5);
		albedo=vec3(.58,.31,.124)*(.85+.1*sin(rings*128.+sin(UV.y*7.)));
	}else if(part==0){
		float thick=smoothstep(bark_width.x,max(bark_width.x+.001,bark_width.y),UV2.x);
		if(scanned)albedo*=mix(vec3(1.),.36+texture(scan_color,UV).rgb*3.4,thick);
		float ground=1.-smoothstep(.0,1.3,local_height);
		float moss=thick*ground*(.5+.35*sin(world.z*6.+world.x*2.));
		albedo=mix(albedo,vec3(.064,.093,.026),moss*(look==3.?1.:.46));
		albedo*=1.-.52*ground;
	}
	if(scanned && !edible && !flower && part<2){
		vec3 axis=normalize(cross(NORMAL,abs(NORMAL.y)<.92 ? vec3(0.,1.,0.) : vec3(1.,0.,0.)));
		vec2 detail=texture(scan_normal,UV).rg*2.-1.;
		NORMAL=normalize(NORMAL+.33*(axis*detail.x+cross(NORMAL,axis)*detail.y));
	}
	if(see.w>0.){
		vec3 line=see.xyz-CAMERA_POSITION_WORLD;
		float t=dot(world-CAMERA_POSITION_WORLD,line)/max(.001,dot(line,line));
		float radius=length(world-CAMERA_POSITION_WORLD-line*t);
		if(t>0. && t<1.+view_settings.z/max(.1,length(line)) && radius<see.w){
			float keep=mix(view_settings.x,1.,smoothstep(view_settings.y,1.,radius/see.w));
			if(hash(dot(floor(FRAGCOORD.xy),vec2(71.3,18.4)))>keep)discard;
		}
	}
	albedo*=mix(1.,card?.89:.58,mood.x);
	float snow=smoothstep(.09,.72,(INV_VIEW_MATRIX*vec4(NORMAL,0.)).y+max(status.y,season.z)*.32-.19)*max(status.y,season.z);
	albedo=mix(albedo,vec3(.76,.84,.93),snow);
	ALBEDO=mix(albedo,vec3(.014,.01,.009),charred);
	if(fire>0.)EMISSION=vec3(3.4,.65,.06)*(fire/127.)*(.6+.38*sin(TIME*11.+world.y*4.));
	ROUGHNESS=mix(rough,.31,mood.x);
	SPECULAR=.25;
	if(style==2 && dot(NORMAL,VIEW)<.17)ALBEDO*=.26;
}
void light(){
	float d=dot(NORMAL,LIGHT);
	float intensity=style==2 ? (d>.58?1.:(d>.05?.58:.19)) : max(.0,d);
	DIFFUSE_LIGHT+=ALBEDO*LIGHT_COLOR*ATTENUATION*intensity/PI;
	if(style!=2 && d>0.)SPECULAR_LIGHT+=LIGHT_COLOR*ATTENUATION*pow(max(0.,dot(normalize(LIGHT+VIEW),NORMAL)),mix(50.,9.,ROUGHNESS))*(1.-ROUGHNESS)*.036;
}
