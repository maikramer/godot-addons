shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;
uniform float power=1.;
void vertex(){
 vec3 center=MODEL_MATRIX[3].xyz;
 VERTEX=inverse(mat3(MODEL_MATRIX))*(INV_VIEW_MATRIX[0].xyz*VERTEX.x+vec3(0.,1.,0.)*VERTEX.y);
}
void fragment(){
 float w=smoothstep(.01,.4,UV.y)*(1.-smoothstep(.83,1.,UV.y));
 w*=1.-smoothstep(.02,.47,abs(UV.x-.5));
 vec2 bend=vec2(sin(UV.y*37.+TIME*11.+UV.x*8.),cos(UV.x*17.+TIME*8.));
 ALBEDO=textureLod(screen,SCREEN_UV+bend*w*power*.0018,0.).rgb;
 ALPHA=w;
}
