// Local rainfall and snow accumulation. Tracks are packed into a small ring around the player.
uniform vec4 elements_cover; // wetness, snow, rain, dust
uniform vec4 elements_sky; // offset, cloud cover, shadow strength
uniform sampler3D elements_field : repeat_enable, filter_linear;
uniform sampler2D elements_trail : repeat_disable, filter_linear;
uniform vec2 trail_center;
uniform vec3 pressure_center;
uniform sampler2D pressure : repeat_enable, filter_linear;
void elements_surface(vec3 p,vec3 n,inout vec3 albedo,inout float rough) {
 float cloud=0.;
 if(elements_sky.w>.0){
  float nimbus=textureLod(elements_field,vec3(p.x/5600.+elements_sky.x,.263,p.z/5600.+elements_sky.y),0.).r;
  float threshold=mix(.84,.255,elements_sky.z);
  cloud=smoothstep(threshold,threshold+.2,nimbus)*elements_sky.w;
 }
 if(elements_cover.x+elements_cover.y+elements_cover.z+elements_cover.w>0.){
  float up=smoothstep(.34,.96,n.y);
  vec2 rel=(p.xz-trail_center)/32.;
  float trail=0.;
  float lip=0.;
  if(max(abs(rel.x),abs(rel.y))<.495){
   trail=texture(elements_trail,rel+.5).r;
   // A small ridge on one edge of the print catches the light.
   if(elements_cover.y>.06)lip=texture(elements_trail,rel+.5+vec2(.0014,-.0014)).r-trail;
  }
  if(pressure_center.z>.5){
   vec2 delta=abs(p.xz-pressure_center.xy);
   float press_weight=1.-smoothstep(1.9,2.48,max(delta.x,delta.y));
   float relief=texture(pressure,p.xz/5.12).x;
   trail=max(trail,clamp(-relief*17.,0.,1.)*press_weight);
  }
  float patchiness=.84+.16*sin(p.x*2.1+sin(p.z*3.1))*sin(p.z*.75);
  float frost=smoothstep(.04,.9,elements_cover.y*up*patchiness);
  float wet=max(elements_cover.x,elements_cover.z*.58);
  float pool=wet*smoothstep(.91,1.,n.y)*smoothstep(.77,.97,patchiness);
  albedo=mix(albedo,vec3(.44,.278,.104),elements_cover.w*up*.36);
  albedo*=1.-.36*wet-.23*trail;
  vec3 snow=mix(vec3(.50,.58,.70),vec3(.14,.22,.34),trail)+.16*lip;
  albedo=mix(albedo,max(snow,vec3(.04))*patchiness,frost);
  rough=mix(mix(rough,.27,wet),.11,pool);
  rough=mix(rough,.86,frost);
 }
 albedo*=1.-cloud;
}
