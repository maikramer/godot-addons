shader_type sky;
render_mode use_half_res_pass, disable_fog;

uniform sampler2D stars_tex : filter_linear, repeat_enable;
uniform sampler2D lunar : filter_linear_mipmap, repeat_enable;
uniform sampler3D vapour : filter_linear, repeat_enable;
uniform mat3 j2000;
uniform vec3 sun = vec3(0.4,0.7,0.5);
uniform vec3 moon = vec3(-0.2,0.4,-0.8);
uniform vec3 pole = vec3(0.,1.,0.);
uniform float moon_radius = 0.0045;
uniform vec4 light_state; // daylight, night, warmth, twilight
uniform vec4 air; // cloud, dust, mist, lightning
uniform vec2 drift;
uniform vec3 moonlight;
uniform int samples = 12;
uniform float rain;
uniform samplerCube cloud_probe : filter_linear;
uniform float probe_gain=0.;
uniform float moon_halo;
// Light that the ground gives back to what stands on it. Only the ambient capture sees it.
uniform vec3 ground_bounce = vec3(.031,.046,.052);

vec3 sky_gradient(vec3 d) {
 float day=light_state.x;
 float lit=pow(max(dot(d,sun),0.),5.);
 float y=max(d.y,0.);
 float dusk=light_state.w;
 vec3 top=mix(vec3(.0013,.003,.009),vec3(.058,.24,.57),day);
 vec3 rim=mix(vec3(.012,.021,.047),vec3(.64,.81,1.08),day);
 top+=vec3(.028,.034,.105)*dusk;
 rim=mix(rim,mix(vec3(.53,.24,.22),vec3(2.45,.74,.18),lit),dusk);
 float h=pow(1.-min(y,1.),3.7);
 vec3 bg=mix(top,rim,h);
 bg+=vec3(1.25,.99,.66)*pow(lit,3.)*(.18+.5*dusk)*(1.-light_state.y);
 bg+=vec3(.095,.15,.29)*pow(max(dot(moon,d),0.),100.)*light_state.y*moon_halo;
 bg=mix(bg,vec3(.59,.373,.184)*(.043+day),air.y*(.46+.54*h));
 return bg;
}

vec3 bodies(vec3 d,vec3 bg) {
 float night=light_state.y;
 if(night>.001 && d.y>0.){
  vec3 v=j2000*d;
  vec2 uv=vec2(atan(v.y,v.x)/TAU,.5-asin(clamp(v.z,-1.,1.))/PI);
  vec3 star=textureLod(stars_tex,uv,0.).rgb;
  bg+=pow(star,vec3(1.6))*night*smoothstep(.0,.28,d.y)*2.15;
 }
 float r=length(d-sun);
 float vis=smoothstep(-.018,.01,sun.y);
 bg+=mix(vec3(1.,.34,.08),vec3(1.,.93,.8),smoothstep(.0,.38,sun.y))*
     (18.*(1.-smoothstep(.0041,.0054,r))+.055/(.004+r*r*8.))*vis;
 float a=length(d-moon)/moon_radius;
 if(a<1.07 && moon.y>-.012){
  vec3 right=normalize(cross(moon,pole));
  vec3 up=cross(right,moon);
  vec2 xy=vec2(dot(right,d),dot(up,d))/moon_radius;
  float z=sqrt(max(0.,1.-dot(xy,xy)));
  vec3 n=right*xy.x+up*xy.y-moon*z;
  vec2 uv=vec2(.5+atan(xy.x,max(z,.00001))/TAU,.5-asin(clamp(xy.y,-1.,1.))/PI);
  float albedo=textureLod(lunar,uv,1.6).r*2.;
  float incidence=max(0.,dot(sun,n));
  float lommel=2.*incidence/max(.001,z+incidence);
  vec3 disc=albedo*(lommel*2.65+.019)*vec3(.83,.91,1.0);
  bg=mix(bg,bg*.65+disc,1.-smoothstep(.92,1.06,a));
 }
 return bg;
}

float density(vec3 p,float height){
 float n=textureLod(vapour,p,0.).r;
 n+=.28*(textureLod(vapour,p*3.7,0.).r-.5);
 float profile=smoothstep(.0,.24,height)*(1.-smoothstep(.48,1.,height));
 float threshold=mix(.84,.255,air.x);
 n+=.14*(textureLod(vapour,p*10.2,0.).r-.5);
 return smoothstep(threshold,threshold+.23,n-.24*(1.-profile))*profile;
}
// Integrate front to back through an advected layer 1.05–1.85 km above the viewer.
vec4 clouds(vec3 d) {
 if(d.y<.016 || air.x<.06)return vec4(0.);
 float day=light_state.x;
 float dusk=light_state.w;
 float y=max(.055,d.y);
 vec3 step_dir=d*(.8/5.6/y);
 vec3 p=vec3(drift.x,0.,drift.y)+d*(1.05/5.6/y);
 float trans=1.;
 vec3 rgb=vec3(0.);
 float facing=max(dot(sun,d),0.);
 vec3 shadow=mix(vec3(.004,.008,.018),vec3(.265,.345,.49),day);
 shadow+=moonlight*.36+vec3(.12,.058,.087)*dusk;
 vec3 direct=mix(vec3(.76,.91,1.),vec3(2.28,.6,.19),dusk)*(.96+.55*pow(facing,8.))*(day+.41*dusk);
 direct+=moonlight*2.;
 vec3 origin=p;
 for(int i=0;i<samples;i++){
  float h=(float(i)+.5)/float(samples);
  p=origin+step_dir*h;
  float rho=density(p,h);
  if(rho>.004){
   float light_depth=density(p+sun*.064,h+sun.y*.45);
   float brightness=mix(.15,1.,h)*exp(-light_depth*2.95);
   float alpha=1.-exp(-rho*11./(float(samples)*y));
   vec3 col=shadow+direct*brightness;
   col*=1.-.48*rain;
   col+=vec3(.72,.78,1.)*air.w*(1.+brightness);
   rgb+=trans*alpha*col;
   trans*=1.-alpha;
   if(trans<.018)break;
  }
 }
 float horizon=smoothstep(.015,.16,d.y);
 return vec4(rgb,1.-trans)*horizon;
}

void sky(){
 vec3 d=normalize(EYEDIR);
 if(AT_HALF_RES_PASS){
  vec4 layer;
  if(probe_gain>0.){
   vec4 captured=textureLod(cloud_probe,vec3(d.xy,-d.z),0.);
   layer=vec4(captured.rgb*probe_gain,1.-captured.a);
  }else{layer=clouds(d);}
  COLOR=layer.rgb;
  ALPHA=layer.a;
 }else{
  vec3 bg=sky_gradient(d);
  if(!AT_CUBEMAP_PASS && d.y>-.008)bg=bodies(d,bg);
  vec4 layer=HALF_RES_COLOR;
  bg=bg*(1.-layer.a)+layer.rgb;
  if(rain>.0 && sun.y>.035){
   float angle=acos(clamp(-dot(sun,d),-1.,1.));
   vec3 bow=exp(-pow(abs(vec3(angle)-vec3(.735,.722,.709))*90.,vec3(2.)));
   bg+=.22*bow*rain*light_state.x*smoothstep(.0,.14,d.y);
  }
  bg=mix(bg,vec3(.49,.57,.68)*(.033+light_state.x),air.z*(.6+.4*pow(1.-abs(d.y),2.)));
  bg+=vec3(.37,.45,.61)*air.w;
  vec3 below=AT_CUBEMAP_PASS ? ground_bounce : vec3(.031,.046,.052);
  COLOR=mix(below*(.12+light_state.x),bg,smoothstep(-.20,-.015,d.y));
 }
}
