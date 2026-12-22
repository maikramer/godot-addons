shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 anchor;
uniform sampler2D simulation : filter_nearest;
uniform int active_count=-1;
uniform vec3 travel;
uniform vec2 wind;
uniform float seconds;
uniform float snow;
uniform float dust;
uniform float light;
uniform float scale_factor=1.;
uniform vec4 blockers[12];
uniform int blocker_count;
varying float opacity;
varying float variant;

float rand(float x) {return fract(sin(x*19.459)*4523.192);}
void vertex(){
 float i=float(INSTANCE_ID)+1.;
 vec3 seed=vec3(rand(i),rand(i+981.),rand(i+7891.));
 variant=rand(i+6.);
 float flake=max(snow,dust);
 vec3 span=vec3(27.,19.,27.)*scale_factor;
 vec3 p=seed*span+travel*(.7+.6*variant);
 p.xz+=vec2(sin(seconds*1.82+i),cos(seconds*1.2+i))*.34*flake;
 p=mod(p-anchor+span*.5,span)-span*.5;
 opacity=1.-smoothstep(.32,.5,length(p.xz)/span.x);
 vec3 center=p+anchor;
 for(int j=0;j<blocker_count;j++){
  vec4 b=blockers[j];
  if(center.y<b.y && distance(center.xz,b.xz)<b.w)opacity=0.;
 }
 vec3 velocity=vec3(wind.x*.42,-9.,wind.y*.42);
 if(active_count>=0){
  ivec2 texel=ivec2((INSTANCE_ID*2)%128,INSTANCE_ID/64);
  center=texelFetch(simulation,texel,0).xyz;
  velocity=texelFetch(simulation,texel+ivec2(1,0),0).xyz;
  opacity=1.-smoothstep(10.,16.,length(center-anchor));
 }
 vec3 view=(VIEW_MATRIX*vec4(center,1.)).xyz;
 vec2 fall=(mat3(VIEW_MATRIX)*velocity).xy;
 vec2 axis=normalize(fall+vec2(.0001));
 float size=(.5+variant)*scale_factor;
 view.xy+=mix(axis*VERTEX.y*.46+vec2(-axis.y,axis.x)*VERTEX.x*.015,VERTEX.xy*(.06+dust*.19),flake)*size;
 POSITION=PROJECTION_MATRIX*vec4(view,1.);
 opacity*=smoothstep(.34,1.5,-view.z);
}
void fragment(){
 float mask=1.-smoothstep(.12,.5,length(UV-.5));
 ALBEDO=mix(mix(vec3(.49,.66,.87),vec3(.9,.94,1.),snow),vec3(.78,.46,.2),dust)*light;
 ALPHA=mask*opacity*mix(.53,.94,snow)*(1.-.72*dust);
}
