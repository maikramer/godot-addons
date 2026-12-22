shader_type spatial;
float h(vec2 p){return fract(sin(dot(p,vec2(12.11,63.41)))*43758.5);}
float noise_at(vec2 p){
 vec2 a=floor(p);
 vec2 t=smoothstep(vec2(0.),vec2(1.),fract(p));
 return mix(mix(h(a),h(a+vec2(1,0)),t.x),mix(h(a+vec2(0,1)),h(a+vec2(1)),t.x),t.y);
}
uniform float snow=0.;
void fragment(){
 vec2 p=UV*500.;
 float moss=noise_at(p*.31)*.6+noise_at(p*1.9)*.23+noise_at(p*42.)*.17;
 vec3 turf=mix(vec3(.035,.059,.022),vec3(.245,.254,.079),moss);
 float trail=abs(p.x-253.-sin(p.y*.21)*4.)+noise_at(p*2.)*.48;
 ALBEDO=mix(mix(vec3(.216,.138,.065)*(.65+moss),turf,smoothstep(1.32,2.1,trail)),vec3(.76,.84,.94),snow);
 ROUGHNESS=.94;
}
