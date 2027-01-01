// Weathered surface from the fork. All colours are linear.
void weather_surface(inout vec3 base, inout float rough, inout float metal, float wetness,float puddle,float snow) {
 float phi=clamp((rough-.5)/.4,0.,1.)*(1.-metal);
 float wet=clamp(max(wetness,puddle),0.,1.4);
 float soaked=min(wet,1.);
 float drenched=clamp((wet-1.)/.4,0.,1.);
 vec3 filmed=(1.-.0659)*(1.-.472)*base/(1.-.472*base);
 base=mix(mix(base,filmed,soaked*phi),base*.3,drenched*phi);
 float porous=rough*(1.-.4*soaked*phi);
 rough=mix(porous,min(.1,porous),(1.-phi)*soaked+phi*drenched);
 rough=mix(rough,.02,puddle);
 base=mix(base,vec3(.56,.63,.73),snow);
 rough=mix(rough,.9,snow);
 metal*=1.-snow;
}
