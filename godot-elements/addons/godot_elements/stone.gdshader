shader_type spatial;
#include "res://addons/godot_elements/weather.gdshaderinc"
uniform sampler2D packed_cover:filter_linear, repeat_disable;
uniform vec2 corner;
uniform float length_m;
uniform float rain;
varying vec3 pos;
varying float up;
void vertex(){
 pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 up=(MODEL_NORMAL_MATRIX*NORMAL).y;
}
void fragment(){
 vec2 cover=texture(packed_cover,(pos.xz-corner)/length_m).xy;
 float snow=smoothstep(0.,.085,cover.x);
 float low=.85-.6*snow;
 float streak=rain*max(0.,1.-up*up)*smoothstep(.55,.98,sin(122.*(pos.x+pos.z)+.1*sin(pos.y*7.)))*smoothstep(-.8,1.,sin(6.*pos.y+TIME*4.));
 float rough=.86;
 float metal=0.;
 vec3 base=COLOR.rgb*vec3(.18,.156,.139);
 weather_surface(base,rough,metal,cover.y+streak*.4,0.,snow*smoothstep(low,low+.2,up));
 ALBEDO=base;
 ROUGHNESS=rough;
}
