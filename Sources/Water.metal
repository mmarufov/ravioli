#include <metal_stdlib>
using namespace metal;
typedef texture2d<float> Map;
constexpr sampler field(filter::linear,address::clamp_to_edge);
constexpr sampler wrap(filter::linear,mip_filter::linear,address::repeat);
constexpr sampler atlas(filter::linear,mip_filter::linear,address::clamp_to_edge);
constant float2 size = float2(1.8,1);
struct Screen {float4 pos [[position]]; float2 uv;};
vertex Screen vertexScreen(uint v [[vertex_id]]) {
    float2 uv = float2((v<<1)&2,v&2);
    return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};
}
float hash(float2 p) {
    float3 x=fract(p.xyx*float3(.1031,.1030,.0973));
    x+=dot(x,x.yzx+33.33);
    return fract((x.x+x.y)*x.z);
}
float noise(float2 p){
    float2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+float2(1,0)),f.x),mix(hash(i+float2(0,1)),hash(i+1),f.x),f.y);
}
float2 rotate(float2 v,float a) {
    return float2(v.x*cos(a)-v.y*sin(a),v.x*sin(a)+v.y*cos(a));
}
float sq(float f){return f*f;}
float bell(float2 v){return exp(-dot(v,v));}
fragment float4 normals(Screen in [[stage_in]],constant float4 *u [[buffer(0)]],Map h [[texture(0)]]) {
    float2 st=in.uv;
    float2 p=(st-.5)*size;
    float t=u[1].x;
    float2 g=float2(h.sample(field,st,int2(1,0)).r-h.sample(field,st,int2(-1,0)).r,
                    h.sample(field,st,int2(0,1)).r-h.sample(field,st,int2(0,-1)).r);
    // Several wavelengths ride on the resolved impulse field. Phase distortion
    // makes wave packets oblique, avoiding a fixed grid of standing peaks.
    float2 d=p+.022*float2(sin(17*p.y+.43*t)+cos(9*p.x+.34*t),sin(11*p.x+.31*t));
    float2 wind=float2(.027,.014)*sin(dot(d,float2(44,21))-1.57*t)
        +float2(-.012,.024)*sin(dot(d,float2(-27,59))+.94*t)
        +float2(.016,-.006)*cos(dot(d,float2(103,-43))+.73*t)
        +float2(.006,.009)*sin(dot(d,float2(77,132))-1.65*t)
        +float2(.003,-.005)*cos(dot(d,float2(117,-189))+.95*t);
    float2 grad=g*rsqrt(1+dot(g,g)*4)*.77+wind*(.18+.39*noise(4*p+.04*t)+.024*u[1].y);
    return float4(grad,h.sample(field,st).r,length(g));
}

struct Ray {float4 pos [[position]]; float2 old; float2 hit;};
vertex Ray ray(uint v [[vertex_id]],constant float4 *u [[buffer(0)]], Map n [[texture(0)]]) {
    uint stride=uint(u[2].x)+1;
    float2 uv=float2(v%stride,v/stride)/u[2].xy;
    float2 p=(uv-.5)*size;
    float3 normal=normalize(float3(n.sample(field,uv,level(0)).xy,1));
    float3 sun=normalize(float3(.52,.48,-1));
    float3 dir=refract(sun,normal,.75);
    float3 rest=refract(sun,float3(0,0,1),.75);
    float2 hit=p+.72*(dir.xy/-dir.z-rest.xy/-rest.z);
    return {float4(hit/size*float2(2,-2),0,1),p,hit};
}
float area(float2 p) {
    float2 x=dfdx(p),y=dfdy(p);
    return abs(x.x*y.y-y.x*x.y);
}
fragment float flux(Ray v [[stage_in]]) {
    return min(5.,area(v.old)/max(1e-9,area(v.hit)));
}

fragment float4 water(Screen in [[stage_in]],constant float4 *u [[buffer(0)]],
    Map slopes [[texture(0)]], Map light [[texture(1)]], Map koi [[texture(2)]],
    Map gravel [[texture(3)]],Map holes [[texture(4)]],Map stone [[texture(5)]],
    Map stonesN [[texture(6)]], Map sky [[texture(7)]], Map mirror [[texture(9)]],depth2d<float> objects [[texture(10)]]) {
    float2 p=(in.uv-.5)*u[0].xy+u[0].zw;
    float2 st=p/size+.5;
    float t=u[1].x,rain=u[1].y,night=u[1].z;
    float4 surf=slopes.sample(field,st);
    if (abs(p.y)>.5 || abs(p.x)>.9) {
        float2 rest=float2(.009,-.006)*sin(p.x*78.+t*1.36);
        surf=mix(surf,float4(rest,0,0),smoothstep(.5,.552,max(abs(p.y),abs(p.x)-.4)));
    }
    float2 g=surf.xy;
    float3 N=normalize(float3(g,1));
    float3 view=normalize(float3(-p*.38+float2(.02,.21),1));
    float cosI=dot(N,view);
    float3 under=refract(-view,N,.75);
    float3 flat=refract(-view,float3(0,0,1),.75);
    float2 bend=under.xy/(-under.z)-flat.xy/(-flat.z);
    float2 bottom=p+.18*bend;
    float pocket = noise(bottom*2.4)+.38*noise(bottom*6.1)+.19*noise(14*bottom);
    float2 bank=bottom*float2(.96,1.56);
    float shoal=smoothstep(.37,1.05,length(bank)+.6*(pocket-.76));
    float2 a=.61*bottom+.32,b=.43*bottom+.67;
    float3 low=holes.sample(wrap,a).xyz;
    float3 high=stonesN.sample(wrap,b).xyz;
    float k=smoothstep(.44,.71,.5*pocket+.34*shoal+.35*(high.z-low.z));
    float3 relief=mix(low,high,k);
    float depth=1.12-.76*shoal-.26*relief.b+.08*rain;
    float3 rock=mix(gravel.sample(wrap,a).xyz,stone.sample(wrap,b).xyz*1.6,k);
    float3 normal=normalize(float3((relief.xy-.5)*float2(2,-2),.82));
    float diffuse=clamp(dot(normal,normalize(float3(-.6,-.64,.54))),.03,1.);
    float2 loc=bottom/size+.5;
    loc.y=1.-abs(1.-abs(loc.y));
    float caustics=0;
    float2 radius=.54/u[2].xy;
    for(int j=-1;j<=1;j++) for(int i=-1;i<=1;i++)
        caustics+=light.sample(field,loc+float2(i,j)*radius).r*(i==0?2.:1.)*(j==0?2.:1.)/16.;

    float sun=1.-rain*.72;
    float dapple=.28+.72*smoothstep(.25,.73,noise((bottom+.01*sin(.45*t))*4.3)+.24*noise(bottom*15.3+.018*t));
    float caustic=clamp(caustics-.84,-.79,2.7);
    float lighting=.39+(.28+.75*diffuse)*dapple*sun*(1.+.74*caustic);
    float3 bed=rock*lighting*float3(1.13,1.08,.87);
    float3 absorption=exp(-depth*float3(3.08,1.96,1.95));
    float3 fog=mix(float3(.026,.25,.229),float3(.009,.071,.094),smoothstep(.4,1.27,depth));
    float3 col=mix(fog,bed,absorption);
    col+=float3(.059,.082,.055)*caustic*sun*dapple;
    float2 fishUV=in.uv+(bend*.065+surf.z*.0009)/u[0].xy;
    float2 shadowUV=fishUV-float2(.024,.031)/u[0].xy;
    float shadow=0;
    for(int i=0;i<8;i++){
        float theta=float(i)*2.4;
        shadow+=koi.sample(field,shadowUV+float2(cos(theta),sin(theta))*(.004+.0016*float(i))/u[0].xy).a;
    }
    col*=1-.058*shadow;
    float4 fish=koi.sample(field,fishUV);
    col=col*(1-fish.a)+fish.rgb*float3(1.,1.002,.956)*(.94+.1*caustic*sun+.086*dapple);
    col*=mix(float3(1),float3(.43,.61,.82),night);
    // Project the reflected ray into the upper canopy, in equirectangular coordinates.
    float3 R=reflect(-view,N);
    float2 env=float2(.654+.16*atan2(R.x,.66+R.y),.246+.29*R.y+.022*R.x);
    float3 wood=sky.sample(wrap,env,bias(.22)).rgb;
    float skyMask=smoothstep(.11,.92,wood.b);
    float3 reflected=mix(wood*float3(.32,.56,.45),float3(.72,.92,1)*wood,skyMask);
    reflected=mix(reflected,wood*float3(.115,.29,.55),night);
    float fresnel=.02037+.97963*pow(saturate(1.-cosI),5.);
    float edge=length(p*float2(.91,1.32));
    float reflection=(.066+.18*smoothstep(.19,.91,edge)+.075*rain+fresnel*1.6);
    col+=reflected*reflection*(1.-.53*fish.a);
    float2 glarePos=R.xy-float2(.19,-.402);
    float shine=bell(glarePos*21)+.2*bell(glarePos*5);
    col+=shine*float3(1.1,.94,.63)*sun*(1-night)*.93;
    col+=night*float3(.07,.66,.79)*smoothstep(.025,.56,surf.w);
    for(int j=0;j<int(u[3].x);j++){
        float4 lamp=u[4+j];
        float2 delta=p-lamp.xy;
        float2 ripple=delta+.4*bend;
        float flicker=.91+.052*sin(t*9.45+lamp.z)+.038*sin(t*17.2);
        float glow=bell(ripple*7.8)+.21*bell(delta*4.3);
        float glitter=bell((delta-float2(.012,.089)+g*.88)*float2(23,8));
        col+=float3(1.,.396,.066)*flicker*(.28+.58*night)*(.71*glow+.49*glitter);
    }
    if (u[3].z>0.) {
        // Project the same shadow map as the 3D pass onto the water.
        constexpr sampler sh(filter::linear,address::clamp_to_edge,compare_func::less_equal);
        float2 suv=p/float2(2.18,1.64)+.5;
        float visibility=0;
        for(int i=0;i<12;i++){
            float theta=2.4*float(i);
            float2 offset=float2(cos(theta),sin(theta))*(.00056+.00048*float(i));
            visibility+=objects.sample_compare(sh,suv+offset,.879)/12.;
        }
        col*=mix(.57,1.,visibility);
        float shimmer=sin(784.*p.y+38.*p.x+t*2.2+2.8*sin(p.x*77.-t));
        float2 m=in.uv+(g*.27+surf.z*.004+float2(.002,.0007)*shimmer)/u[0].xy;
        float4 reflectedToy=mirror.sample(field,m)*.28;
        for(int i=0;i<6;i++){
            float theta=2.4*float(i);
            float2 offset=float2(cos(theta),sin(theta))*(.0007+.0008*i)/u[0].xy;
            reflectedToy+=.12*mirror.sample(field,m+offset);
        }
        float amount=.156+min(.19,u[3].y*.22)+.025*shimmer;
        col=col*(1.-reflectedToy.a*amount)+reflectedToy.rgb*amount;
    }
    if(u[3].z>0.) {
        float bank=max(abs(p.y)-.49,abs(p.x)-.87);
        float tree=smoothstep(.06,.29,bank+.046*(noise(p*21.)-.45));
        col=mix(col,float3(.036,.078,.065)+wood*.10,tree);
    }
    col*=1.-.29*smoothstep(.38,1.14,edge);
    col+=.006*(hash(floor(in.pos.xy))-.5);
    return float4(saturate(col),1);
}
struct Sprite {float4 pos [[position]];float2 q;float4 body [[flat]];float4 info [[flat]];};
vertex Sprite quadSprite(uint v [[vertex_id]], uint i [[instance_id]],
    constant float4 *u [[buffer(0)]],constant float4 *b [[buffer(1)]]) {
    float4 m=b[i*2],n=b[i*2+1];
    float2 q=float2(v&1,v>>1)*2-1;
    float2 p=m.xy+q*m.z;
    return {float4((p-u[0].zw)/u[0].xy*float2(2,-2),0,1),q,m,n};
}
float4 layer(Map tex,float2 v,float tile,float blurry=0){
    float2 st=float2(fmod(tile,4.),floor(tile*.25));
    float edge=max(abs(v.x),abs(v.y));
    return tex.sample(atlas,(st+clamp(v*.5+.5,.012,.988))/float2(4,2),bias(blurry))*(1.-smoothstep(.973,.993,edge));
}
fragment float4 plant(Sprite s [[stage_in]],constant float4 *u [[buffer(0)]],Map slopes [[texture(0)]], Map tex [[texture(8)]]) {
    float4 b=s.body,n=s.info;
    float t=u[1].x,night=u[1].z,lift=n.y;
    float2 wind=slopes.sample(field,b.xy/size+.5).xy;
    float2 p=s.q*2.65;
    if(n.w==5){
        // A cedar raft, open paper shade, crossed ribs and a flickering wick.
        float2 uv=rotate(p,-b.w);
        float2 off=rotate(float2(.04,-.17+.024*sin(t*2.6+b.x*9)),-b.w);
        float2 st=uv-off;
        float2 wood=abs(uv);
        float2 paper=abs(st);
        float d=max(wood.x,wood.y),edge=max(paper.x,paper.y);
        float px=clamp(fwidth(d),.006,.11);
        float shade=1.-smoothstep(.92,1.4,max(abs(uv.x-.12-.58*lift),abs(uv.y-.14-.65*lift)));
        float a=1.-smoothstep(.99-px,1.+px,d);
        float grain=.5+.45*sin(46.*uv.x+noise(uv*19.)*4);
        float3 cedar=float3(.255,.123,.06)*(.76+.54*grain);
        cedar+=float3(.36,.194,.059)*bell(uv*.96);
        cedar*=1.-.53*smoothstep(.9,.95,d);
        float3 rgb=cedar*a;
        float flicker=.91+.043*sin(t*9.45+n.z)+.024*sin(t*17.2+n.z);
        float wall=1.-smoothstep(.768-px,.768+px,edge);
        float ribs=smoothstep(.018,.06,abs(fract(edge*2+.24)-.5));
        float3 glow=mix(float3(1.29,.89,.38),float3(1,.38,.076),edge)*flicker;
        glow*=.87+.13*ribs+.035*hash(floor(uv*68.));
        float2 wick=.126*float2(sin(t*7.+n.z),cos(n.z*13.));
        glow+=float3(.57,.48,.28)*bell((st-wick)*4.1);
        glow*=1.-.18*exp(-sq((abs(st.x)-.59)*51.))-.09*exp(-sq((abs(st.y)-.56)*55.));
        glow.g*=.99+.082*sin(n.z*4.2);
        glow=mix(glow,float3(.39,.17,.067),smoothstep(.688,.72,edge));
        glow+=float3(.58,.28,.048)*bell(st*1.65);
        rgb=mix(rgb,glow,wall);
        rgb+=float3(.21,.064,.008)*bell(st*.78);
        return float4(rgb,max(a,.64*shade));
    }
    float2 v=rotate(p/(1.+.15*lift),-b.w);
    float2 shade=rotate(p-float2(.115,.17)-float2(.53,.79)*lift,-b.w);
    float shadow=layer(tex,shade,n.x,2.45+2.45*lift).a*(.6-.32*lift);
    float a=layer(tex,v,n.x,1.6).a;
    float4 c=layer(tex,v,n.x);
    float3 rgb=c.rgb*c.a;
    float r=length(v);
    float3 tone=mix(float3(1.04,.98,.91),float3(.45,.59,.84),night);
    for(int j=0;j<int(u[3].x);j++){
        float2 delta=b.xy+s.q*b.z-u[4+j].xy;
        tone+=float3(.94,.38,.085)*bell(delta*6.6);
    }
    if(n.w==0){
        float drop=0;
        for(int i=0;i<7;i++){
            float2 seed=float2(n.z+2.94,i+.72);
            float2 point=rotate(float2(.24+.47*hash(seed),0),.34+5.6*hash(seed+2));
            float2 d=rotate(v-point,b.w)/(.012+.048*sq(hash(seed-8)));
            float l=length(d);
            drop+=bell((d+float2(.32,.4))*4)*1.7 + bell((d-float2(.18,.41))*2)*.36
                  -.27*(1.-smoothstep(.75,1.1,l))-.15*bell((d-.54)*1.25);
        }
        rgb*=.89-.21*p.y+.08*dot(wind,float2(1,1));
        rgb+=drop*c.a;
        rgb+=.105*bell((p+.46+wind)*2.45)*c.a;
    } else if(n.w==2) {
        rgb+=c.a*.17*bell((p+float2(.14,.29))*float2(2.6,7));
        rgb*=float3(1.,.96+.075*sin(n.z*5.),.99);
    } else if(n.w==3) {
        rgb*=float3(1.,.98+.10*sin(n.z*4.),.99+.08*sin(n.z*6.));
    } else if(n.w==4) {
        rgb*=1.4-r*.55-.46*p.y;
        rgb+=bell((p+.3)*5)*.45*c.a;
    } else {
        rgb*=1.06-.17*p.y+.03*sin(t+n.z);
    }
    float3 contact=float3(.38,.58,.53)*saturate(a-c.a)*(1-lift);
    float alpha=max(shadow,a*.67*(1.-lift));
    float3 back=float3(.005,.016,.019)*alpha + contact*.45;
    return float4((rgb*(1.+lift*.12)+back*(1-c.a))*tone,c.a+alpha*(1-c.a));
}
fragment float4 spark(Sprite s [[stage_in]]) {
    float r=dot(s.q,s.q);
    float glow=exp(-6*r)*.41+exp(-97*r)*1.6;
    float4 f=s.info;
    if(s.body.w==5){
        float arc=.41+.59*smoothstep(-.48,-.1,cos(18.*atan2(s.q.y,s.q.x)));
        float band=exp(-sq((r-.58)*25.))*arc;
        return float4(f.rgb*f.a*(band+.23*exp(-sq((r-.58)*6.))),.21*band);
    }
    if(s.body.w==4){
        float d=max(abs(s.q.x),abs(s.q.y*1.8));
        float a=(1-smoothstep(.55,.93,d))*f.a;
        return float4(f.rgb*a,a);
    }
    if(s.body.w==3){
        float a=exp(-r*3.9)*f.a*(1.-smoothstep(.7,1.,r));
        return float4(f.rgb*a,a);
    }
    if(s.body.w==2){
        float rim=exp(-sq((r-.57)*10.));
        float glint=pow(saturate(abs(dot(s.q,float2(.86,1.02)))),3.);
        return float4(f.rgb*f.a*(rim*(.18+glint)+1.15*exp(-r*36.)),0.);
    }
    if(s.body.w==1){
        float a=1-smoothstep(.43,.74,r);
        return float4(f.rgb*(1-.4*s.q.y)*a,a);
    }
    return float4(f.rgb*f.a*glow,0);
}
