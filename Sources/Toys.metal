#include <metal_stdlib>
using namespace metal;
struct MeshPoint { float3 pos, norm, paint; float coat; };
struct Pose { float4 origin, turn, anim; };
struct Camera { float4 view, sun; };
struct Silhouette {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float3 color;
    float4 detail;
    float3 local;
};
constant float2 shadowRange=float2(2.18,1.64);
constant float2 slope=float2(.52,.61);

float3 spin(float3 v,float3 turn) {
    float3 c=cos(turn),s=sin(turn);
    v.yz=float2(v.y*c.z-v.z*s.z, v.y*s.z+v.z*c.z);
    v.xz=float2(v.x*c.y-v.z*s.y, v.x*s.y+v.z*c.y);
    v.xy=float2(v.x*c.x-v.y*s.x,v.x*s.x+v.y*c.x);
    return v;
}
float2 shadowUV(float3 p) {return (p.xy+p.z*slope)/shadowRange+.5;}
float3 transform(float3 v,Pose pose) {
    float3 pivot=float3(0,0,pose.turn.w==2 ? .54:0.);
    return pose.origin.xyz+pose.origin.w*(pivot+spin(v-pivot,pose.turn.xyz));
}
vertex float4 occluder(uint v [[vertex_id]],uint i [[instance_id]], device const MeshPoint *model [[buffer(0)]],constant Pose *poses [[buffer(1)]]) {
    Pose pose=poses[i];
    float3 world=transform(model[v].pos,pose);
    return float4((shadowUV(world)-.5)*float2(2,-2),.88-world.z,1);
}
vertex Silhouette objectVertex(uint v [[vertex_id]],uint i [[instance_id]], device const MeshPoint *model [[buffer(0)]],
    constant Pose *poses [[buffer(1)]], constant Camera &c [[buffer(2)]],constant float &side [[buffer(3)]]) {
    Pose pose=poses[i];
    MeshPoint vert=model[v];
    float3 world=transform(vert.pos,pose);
    if(pose.turn.w==6 && vert.coat==0.) {
        world.x+=world.z*world.z*1.43*sin(1.8*c.sun.w+10.*world.x);
    }
    float z=world.z*side;
    float2 projected=world.xy-float2(0,z*tan(c.sun.x));
    float d=.56-.37*(world.y*sin(c.sun.x)+z*cos(c.sun.x));
    float4 p=float4((projected-c.view.zw)/c.view.xy*float2(2,-2),d,1);
    float3 paint=vert.paint;
    if (pose.turn.w==3 && pose.anim.w>0 && vert.coat < 1.5 && paint.r>paint.g*1.55 && paint.b<.5) {
        float phase=pose.anim.w;
        paint=mix(paint, .5+.5*cos(6.283*(phase+float3(.00,.66,.33))),.86);
    }
    return {p,world,spin(vert.norm,pose.turn.xyz),paint,float4(vert.coat,pose.anim.xy,pose.turn.w),vert.pos};
}
float objectShadow(depth2d<float> map,float3 p) {
    constexpr sampler compare(coord::normalized,filter::linear,address::clamp_to_edge,compare_func::less_equal);
    float2 uv=shadowUV(p);
    float z=.88-p.z-.0024;
    float visible=0.;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++)
        visible+=map.sample_compare(compare,uv+float2(i,j)*.00069,z);
    return visible/9.;
}
fragment float4 objectColor(Silhouette s [[stage_in]], constant Camera &c [[buffer(2)]],
                            depth2d<float> map [[texture(10)]],texture2d<float> water [[texture(0)]],
                            constant float &side [[buffer(3)]]) {
    float3 p=s.world;
    constexpr sampler linear(filter::linear,address::clamp_to_edge);
    float waterZ=water.sample(linear,p.xy/float2(1.8,1)+.5).z*.0033;
    if (p.z < waterZ-.0012) discard_fragment();
    float3 V=normalize(float3(0,side*sin(c.sun.x),cos(c.sun.x)*side));
    if(side<0) V.y=-V.y;
    float3 N=normalize(s.normal);
    if(dot(N,V)<0) N=-N;
    float3 L=normalize(float3(-slope,1));
    float3 H=normalize(L+V);
    float rain=c.sun.y,night=c.sun.z,t=c.sun.w;
    float coat=s.detail.x;
    bool metallic=coat>1.5 && coat<2.5, glow=coat>2.5;
    float visibility=objectShadow(map,p);
    float smooth=saturate(coat);
    float lambert=saturate(dot(N,L)*.85+.15);
    float rim=pow(1-saturate(dot(N,V)),3.);
    float hot=pow(saturate(dot(N,H)),metallic?38.:mix(16.,86.,smooth));
    float3 sheen=mix(float3(1,.93,.79),s.color,metallic?.7:0.);
    float3 ambient=mix(float3(.53,.57,.58),float3(.79,.84,.9),N.z*.5+.5);
    float3 lit=ambient*.72+float3(.70,.62,.51)*lambert*(.16+visibility*.84)*(1-.42*rain);
    lit+=float3(.08,.16,.16)*saturate(-N.z);
    float3 rgb=s.color*lit;
    float3 R=reflect(-V,N);
    float stripe=smoothstep(.22,.35,R.z)*(1.-smoothstep(.41,.6,R.z));
    rgb+=sheen*(.15+.85*visibility)*(hot*(.1+.53*smooth)+stripe*(.05+.13*float(metallic)))*smooth;
    rgb+=rim*.13*float3(.81,.95,1.)*(.4+.6*smooth);
    float wet=1.-smoothstep(.0,.009,p.z-waterZ);
    rgb*=1.-.18*wet;
    rgb+=wet*float3(.062,.095,.105)*visibility;
    float3 blue=mix(float3(.64,.71,.89),float3(.42,.55,.79),saturate(N.y+.3));
    rgb*=mix(float3(1.),blue,night);
    if(s.detail.w==6 && coat>0.){
        float2 uv = (p.xy+.63*p.z)*720.;
        float grain=fract(sin(dot(floor(uv),float2(53.7,71.5)))*1631.57);
        float mottled=sin(uv.x*.16+sin(uv.y*.4))*sin(uv.y*.11+cos(uv.x*.043));
        rgb*=.89+grain*.19+.14*mottled;
        rgb+=.034*float3(.83,1.,.74)*smoothstep(.15,.75,mottled);
    }
    if(glow) rgb+=s.color*(.58+.49*night)*(.91+.09*sin(t*3.5));
    if(s.detail.w==4) rgb+=float3(.39,.25,.028)*(.5+.5*lambert);
    rgb+=float3(.32,.27,.15)*(s.detail.y*(.26+rim)+s.detail.z);
    return float4(saturate(rgb),1);
}
