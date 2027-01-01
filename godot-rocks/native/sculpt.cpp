#include "rocks.hpp"
#include <unordered_map>

namespace rocks {
static Sphere subdivide(int levels){
 Sphere s;
 const float t=(1+sqrtf(5))*.5f;
 s.dirs={{-1,t,0},{1,t,0},{-1,-t,0},{1,-t,0},{0,-1,t},{0,1,t},{0,-1,-t},{0,1,-t},{t,0,-1},{t,0,1},{-t,0,-1},{-t,0,1}};
 for(auto &p:s.dirs)p=p.normalize();
 s.faces={{0,11,5},{0,5,1},{0,1,7},{0,7,10},{0,10,11},{1,5,9},{5,11,4},{11,10,2},{10,7,6},{7,1,8},{3,9,4},{3,4,2},{3,2,6},{3,6,8},{3,8,9},{4,9,5},{2,4,11},{6,2,10},{8,6,7},{9,8,1}};
 for(int level=0;level<levels;++level){
 std::unordered_map<uint64_t,U> mids;
 auto mid=[&](U a,U b){
 auto [it,create]=mids.emplace((uint64_t(min(a,b))<<32)|max(a,b),s.dirs.size());
 if(create)s.dirs.push_back((s.dirs[a]+s.dirs[b]).normalize());
 return it->second;
 };
 vector<Face> next;
 for(auto [a,b,c]:s.faces){
 U ab=mid(a,b),bc=mid(b,c),ca=mid(c,a);
 next.insert(next.end(),{{a,ab,ca},{ab,b,bc},{ca,bc,c},{ab,bc,ca}});
 }
 s.faces.swap(next);
 }
 // Adjacency order is observable in the erosion sums.
 s.adj.resize(s.dirs.size());
 auto link=[&](U a,U b){auto &v=s.adj[a];if(std::find(v.begin(),v.end(),b)==v.end())v.push_back(b);};
 for(auto f:s.faces)for(int k=0;k<3;k++){
 auto i=f[k],j=f[(k+1)%3];link(i,j);link(j,i);}
 return s;
}
const Sphere& sphere(int divisions){
 static const Sphere templates[]={subdivide(2),subdivide(3),subdivide(4)};
 return templates[divisions-2];
}
static U hash3(U x,U y,U z){
 U h=x*374761393u ^ y*668265263u ^ z*2147483647u;
 h=(h^(h>>13))*1274126177u;return h^(h>>16);
}
static float gradient(U h,float x,float y,float z){
 switch(h&15){
 case 0:case 12:return x+y; case 1:case 13:return -x+y;case 2:return x-y;case 3:return -x-y;
 case 4:return x+z;case 5:return -x+z;case 6:return x-z;case 7:return -x-z;
 case 8:return y+z;case 9:case 14:return -y+z;case 10:return y-z;default:return -y-z;}
}
float gnoise(V p){
 V base{floorf(p.x),floorf(p.y),floorf(p.z)},f=p-base;
 V w=f*f*f*(f*(f*6-one*15)+one*10);
 auto g=[&](int x,int y,int z){return gradient(hash3(int(base.x)+x,int(base.y)+y,int(base.z)+z),f.x-x,f.y-y,f.z-z);};
 auto slice=[&](int z){return mix(mix(g(0,0,z),g(1,0,z),w.x),mix(g(0,1,z),g(1,1,z),w.x),w.y);};
 return clamp(mix(slice(0),slice(1),w.z)*1.15f,-1.f,1.f);
}
float gfbm(V p,int octaves){
 float sum=0,amp=.5f,norm=0;
 for(int i=0;i<octaves;i++){
 sum+=amp*gnoise(p); norm+=amp;p=p*2.04f+V{13.7f,29.3f,7.1f};amp*=.5f;
 }return sum/norm;
}
float warped_fbm(V p,float warp,int octaves){
 V q{gnoise(p+V{5.2f,1.3f,8.7f}),gnoise(p+V{19.4f,7.1f,2.8f}),gnoise(p+V{3.9f,14.6f,23.1f})};
 return gfbm(p+q*warp,octaves);
}
float ridged_g(V p,int octaves){
 float sum=0,amp=.55f,norm=0,weight=1;
 for(int i=0;i<octaves;i++){
 float r=1-fabsf(gnoise(p));r=clamp(r*r*weight,0.f,1.f);weight=clamp(r*1.8f,.25f,1.f);
 sum+=r*amp;norm+=amp;p=p*2.07f+V{17.3f,31.1f,9.7f};amp*=.5f;
 }return clamp(sum/norm,0.f,1.f);
}
Cell voronoi3(V p){
 V base{floorf(p.x),floorf(p.y),floorf(p.z)},local=p-base;
 float d1=1e30f,d2=d1;U id=0;
 for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
 U h=hash3(int(base.x)+x,int(base.y)+y,int(base.z)+z);
 auto axis=[&](int off,int bits){return off+.12f+.76f*float((h>>bits)&1023)/1024;};
 V delta=V{axis(x,0),axis(y,10),axis(z,20)}-local;
 float d=delta.dot(delta);
 if(d<d1){d2=d1;d1=d;id=h;}else if(d<d2)d2=d;
 }
 return {max(sqrtf(d2)-sqrtf(d1),0.f),id};
}
vector<V> normals(const Surface&s){
 vector<V> result(s.points.size());
 auto angle=[](V a,V b){return acosf(clamp(a.normalize().dot(b.normalize()),-1.f,1.f));};
 for(auto [i,j,k]:s.faces){
 V a=s.points[i],b=s.points[j],c=s.points[k],ab=b-a,ac=c-a,bc=c-b;
 V n=ab.cross(ac);float len=n.length();if(len<=1e-10f)continue;n=n/len;
 result[i]+=n*angle(ab,ac); result[j]+=n*angle(-ab,bc);result[k]+=n*angle(-ac,-bc);
 }
 for(auto &n:result)n=n.length()>0?n.normalize():up;
 return result;
}
void weather(Surface&s,const Sphere&tpl,int passes,float rate,bool smooth,U seed){
 auto n=normals(s);
 auto &p=s.points;
 for(int pass=0;pass<passes+(smooth?2:0);pass++){
 auto old=p;
 for(U i=0;i<p.size();i++){
 if(old[i].y<.03f)continue;
 V sum;for(U j:tpl.adj[i])sum+=old[j];
 V lap=sum/float(tpl.adj[i].size())-old[i];
 if(pass>=passes){p[i]+=lap*(pass==passes?.46f:-.49f);continue;}
 float len=lap.length();if(len<=1e-6f)continue;
 float convex=clamp(-lap.dot(n[i])/len,0.f,1.f);
 if(convex<=.08f)continue;
 float jitter=.78f+.44f*random(seed+37*i);
 p[i]+=lap*min(convex*convex*rate*jitter,.65f);
 }
 }
}
}
