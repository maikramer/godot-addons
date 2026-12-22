shader_type spatial;
#include "res://addons/godot_elements/weather.gdshaderinc"
uniform sampler2D bed:filter_linear,repeat_disable;
uniform sampler2D liquid:filter_linear,repeat_disable;
uniform sampler2D packed_cover:filter_linear,repeat_disable;
uniform sampler2D flow:filter_linear,repeat_disable;
uniform sampler2D road:filter_linear,repeat_disable;
uniform sampler2D tracks:filter_linear,repeat_enable;
uniform sampler2D normals:filter_linear,repeat_enable;
uniform sampler2DArray wake:filter_linear,repeat_enable;
uniform sampler2D cloud:filter_linear,repeat_disable;
uniform vec2 shadow_origin;
uniform vec2 focus;
uniform bool shadows;
uniform vec2 corner;
uniform float length_m;
uniform float step_m;
uniform bool river;
uniform vec2 wind;
varying vec2 at;
varying vec2 uv;
varying vec3 slope;
varying float foam;
float mark(vec2 p){
 float d=max(abs(p.x-focus.x),abs(p.y-focus.y));
 return textureLod(tracks,p/5.12,0.).x*(1.-smoothstep(2.,2.52,d));
}
float crests(vec2 p){
 float h=0.;
 for(int i=0;i<3;i++){
  vec2 q=(p-focus)/(15.36*pow(4.,float(i)));
  float inside=1.-smoothstep(.4,.49,max(abs(q.x),abs(q.y)));
  h+=textureLod(wake,vec3(p/(15.36*pow(4.,float(i))),float(i)),0.).x*inside;
 }
 return h;
}
float surface(vec2 p){
 vec2 st=(p-corner)/length_m;
 float h=textureLod(bed,st,0.).r;
 if(river){
  float depth=textureLod(liquid,st,0.).r;
  if(depth<.001){
   // Extend the wet surface one vertex into the bank so the terrain clips it.
   float level=0.;
   float count=0.;
   for(int x=-1;x<=1;x++){
    for(int z=-1;z<=1;z++){
     vec2 q=st+vec2(float(x),float(z))*step_m/length_m;
     float d=textureLod(liquid,q,0.).r;
     if(d>.001){
      level+=textureLod(bed,q,0.).r+d;
      count+=1.;
     }
    }
   }
   return count>0.?level/count:h;
  }
  return h+depth+crests(p)+.015;
 }
 vec4 route=textureLod(road,st,0.);
 float rut=exp(-.5*pow(abs(abs(route.b)-.6)/.10,2.))*fract(route.g)*.5;
 float snow=textureLod(packed_cover,st,0.).x;
 return h+snow+mark(p)-rut*(1.-smoothstep(-.2,.2,route.r));
}
void vertex(){
 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
 uv=(at-corner)/length_m;
 VERTEX.y=surface(at);
 vec2 dx=vec2(step_m,0.);
 float gx=river?0.:surface(at+dx)-surface(at-dx);
 float gz=river?0.:surface(at+dx.yx)-surface(at-dx.yx);
 slope=normalize(vec3(-gx,step_m*2.,-gz));
 NORMAL=slope;
 foam=0.;
}
void fragment(){
 vec4 cover=texture(packed_cover,uv);
 vec4 route=texture(road,uv);
 float depth=texture(liquid,uv).x;
 float sun=shadows?mix(.58,1.,texture(cloud,(at-shadow_origin)/4096.).x):1.;
 vec2 st=at*.27;
 vec3 n=normalize(slope);
 float rough=.85;
 float metal=0.;
 vec3 base;
 if(river){
  if(depth<.024)discard;
  vec3 f=texture(flow,uv).xyz;
  vec2 drift=(wind*.006+f.xy*.075)*TIME;
  vec2 a=texture(normals,at*.065-drift).xy-.5;
  vec2 b=texture(normals,at*.17+drift*.37).yx-.5;
  float froth=0.;
  for(int i=0;i<3;i++){
   float span=15.36*pow(4.,float(i));
   vec2 q=(at-focus)/span;
   vec4 w=texture(wake,vec3(at/span,float(i)));
   float mask=1.-smoothstep(.4,.49,max(abs(q.x),abs(q.y)));
   froth+=mask*w.a;
   a-=mask*w.yz*.5;
  }
  n=normalize(n+vec3(a.x+b.x,0.,a.y+b.y)*.6);
  base=mix(vec3(.059,.32,.31),vec3(.018,.099,.14),1.-exp(-depth*.96));
  base=mix(base,vec3(.29,.17,.068),smoothstep(.002,.2,f.z));
  froth=clamp(froth+smoothstep(.75,3.,length(f.xy))*.6,0.,1.);
  base=mix(base,vec3(.76,.9,.95),froth);
  metal=.29;
  rough=.14+.52*froth;
 }else{
  vec2 grain=texture(normals,at*.091).xy-.5;
  float moss=.5+.26*sin(st.x+sin(st.y*1.7))+.17*sin(st.y*.79+st.x*.64)+grain.x*.25;
  base=mix(vec3(.046,.095,.028),vec3(.29,.365,.11),moss);
  base=mix(base,vec3(.51,.342,.146),smoothstep(.25,.7,texture(bed,uv).y));
  base=mix(base,vec3(.204,.175,.146),1.-smoothstep(.53,.91,n.y));
  float kind=floor(route.g);
  vec3 gravel=kind<.5?vec3(.31,.149,.064):vec3(.454,.394,.31);
  if(kind>1.5)gravel=kind<2.5?vec3(.29,.31,.326):vec3(.66,.699,.71);
  float weight=1.-smoothstep(-.28,.28,route.x);
  base=mix(base,gravel*(.65+.6*route.a),weight);
  float snow=smoothstep(.002,.066,cover.x+mark(at))*(1.-.48*weight);
  float puddle=smoothstep(.002,.02,depth);
  weather_surface(base,rough,metal,cover.y,puddle,snow);
  base*=clamp(1.+min(0.,mark(at))*3.,.32,1.);
  n=normalize(n+vec3(grain.x,0.,grain.y)*.27);
 }
 NORMAL=normalize(mat3(VIEW_MATRIX)*n);
 ALBEDO=base*sun;
 METALLIC=metal;
 ROUGHNESS=rough;
}
