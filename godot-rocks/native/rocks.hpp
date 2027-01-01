#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <vector>

namespace rocks {
using std::vector;
using std::clamp;
using std::min;
using std::max;
using U = uint32_t;
using Face = std::array<U,3>;
constexpr float tau = 6.283185307179586f;

// All seed arithmetic wraps at 32 bits. Keep the original 24-bit fraction.
inline U hash(U n) {
 n=(n^(n>>16))*0x7feb352du;
 n=(n^(n>>15))*0x846ca68bu;
 return n^(n>>16);
}
inline float random(U n){return (hash(n)>>8)/16777216.f;}
struct Draw { U seed; float operator()(U offset)const{return random(seed+offset);} };
inline float mix(float a,float b,float t){return a*(1-t)+b*t;}
inline float smooth_step(float a,float b,float p){float t=clamp((p-a)/(b-a),0.f,1.f);return t*t*(3-2*t);}

// The source evaluates vectors as f32. In particular, normalization multiplies
// by the reciprocal, while averaging divides each component by the count.
struct V2 {
 float x=0,y=0;
 V2 operator*(float s)const{return {x*s,y*s};}
 V2 operator+(V2 b)const{return {x+b.x,y+b.y};}
 float dot(V2 b)const{return x*b.x+y*b.y;}
 static V2 angle(float a){return {cosf(a),sinf(a)};}
};
struct V {
 float x=0,y=0,z=0;
 V operator-()const{return {-x,-y,-z};}
 V operator+(V b)const{return {x+b.x,y+b.y,z+b.z};}
 V operator-(V b)const{return {x-b.x,y-b.y,z-b.z};}
 V operator*(float f)const{return {x*f,y*f,z*f};}
 V operator/(float f)const{return {x/f,y/f,z/f};}
 V operator*(V b)const{return {x*b.x,y*b.y,z*b.z};}
 V operator/(V b)const{return {x/b.x,y/b.y,z/b.z};}
 V& operator+=(V b){return *this=*this+b;}
 V& operator*=(float s){return *this=*this*s;}
 float dot(V b)const{return x*b.x+y*b.y+z*b.z;}
 V cross(V b)const{return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
 V2 xz()const{return {x,z};}
 float length()const{return sqrtf(dot(*this));}
 V normalize()const{float n=length();return n>0?*this*(1.f/n):V{};}
 V lerp(V b,float t)const{return *this*(1-t)+b*t;}
 V clipped(float lo,float hi)const{return {clamp(x,lo,hi),clamp(y,lo,hi),clamp(z,lo,hi)};}
};
constexpr V up{0,1,0},one{1,1,1};
inline V radial(float a){return {cosf(a),0,sinf(a)};}
struct Rotation {
 V b; float w;
 static Rotation yxz(float yaw,V2 tilt={}){
 float si=sinf(yaw*.5f),ci=cosf(yaw*.5f),sj=sinf(tilt.x*.5f),cj=cosf(tilt.x*.5f),sh=sinf(tilt.y*.5f),ch=cosf(tilt.y*.5f);
 return {{cj*(si*sh)+sj*(ci*ch),cj*(si*ch)-sj*(ci*sh),cj*(ci*sh)-sj*(si*ch)},cj*(ci*ch)+sj*(si*sh)};
 }
 V operator*(V v)const{return v*(w*w-b.dot(b))+b*(v.dot(b)*2)+b.cross(v)*(w*2);}
};
enum Profile { AlpineSpur,Mesa,TidalShelf,Slab,Boulder,Deposit,Pebble,Crystal };
enum Style { Chiseled,Weathered,WaterWorn,Cobble };
enum Detail {Visual,Solid,WithTalus};
struct Surface {
 vector<V> points;
 vector<Face> faces;
 vector<float> cavities,wear;
 U vertex(V p,float cavity,float edge){
 points.push_back(p); cavities.push_back(cavity); wear.push_back(edge); return points.size()-1;
 }
 void append(const Surface &part){
 U first=points.size();
 points.insert(points.end(),part.points.begin(),part.points.end());
 cavities.insert(cavities.end(),part.cavities.begin(),part.cavities.end());
 wear.insert(wear.end(),part.wear.begin(),part.wear.end());
 for(auto [a,b,c]:part.faces)faces.push_back({first+a,first+b,first+c});
 }
 void summit_last();
};
struct Sphere {
 vector<V> dirs;vector<Face> faces;vector<vector<U>> adj;
};
const Sphere& sphere(int divisions);
vector<V> normals(const Surface&);
void weather(Surface&,const Sphere&,int passes,float rate,bool smooth,U seed);
float gnoise(V);
float gfbm(V,int);
inline float fbm01(V p,int octaves){return clamp(gfbm(p,octaves)*.5f+.5f,0.f,1.f);}
float ridged_g(V,int);
float warped_fbm(V,float,int);
struct Cell {float edge; U id;};
Cell voronoi3(V);
Surface sculpt_mass(Profile,Style,U,int);
Surface cleft_pair(U,V,float,float);
Surface deposit(U id,vector<vector<V>>&walls);
Surface outcrop(Profile,U,Detail);
struct Mesh {
 vector<V> points,normals,colors;
 vector<V2> uv;
 vector<U> indices;
};
struct Formation {
 Mesh near_mesh,far_mesh;
 vector<vector<V>> walls;
};
Formation generate(Profile,U,Detail);
}
