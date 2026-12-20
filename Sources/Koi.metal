#include <metal_stdlib>
using namespace metal;

struct KoiVertex {
    float4 position [[position]];
    float4 uv;
    float3 normal;
    float3 detail;
    float3 id;
};

// Horizontal section from mouth to peduncle. The head rounds rapidly,
// the long concave back eases into the two lobes of the caudal fin.
float breadth(float s) {
    float u = saturate(s / 0.162);
    float crown = sqrt(u * (2-u));
    return (0.014 + 0.072 * crown + 0.014 * smoothstep(0.06,0.255,s))
        * (1 - 0.834 * smoothstep(0.278,0.758,s));
}

vertex KoiVertex koiVertex(uint index [[vertex_id]], uint instance [[instance_id]],
                       const device float4 *mesh [[buffer(0)]],
                       constant float4 *fish [[buffer(1)]],
                       constant float4 &camera [[buffer(2)]]) {
    float4 u = mesh[index];
    constant float4 *data = fish + 35*instance;
    float size = data[0].x, phase = data[0].y, depth = data[0].z, style = data[0].w;
    float bite = sin(data[1].x*M_PI_F), bend = data[1].y;
    float side = u.w, a = u.x, b = u.y;
    int part = int(u.z);
    float s = 0, y = 0, z = 0;
    float3 normal(0,0,1);
    float3 detail(0);
    float roll = clamp(0.205*bend + sin(phase*0.94)*0.045,-0.52,0.52);
    if (part == 0) {
        s = a*(0.52 + 0.242*a);
        float theta = (2*b-1)*M_PI_F;
        float w = breadth(s);
        float h = w*1.09 + 0.017 * smoothstep(0.0,0.16,s);
        float lip = 1 - smoothstep(0.0,0.045,s);
        y = w*sin(theta);
        z = h*cos(theta) + (0.024*bite - 0.012)*lip;
        float slope = (breadth(s+0.004)-breadth(max(s-0.004,0.0)))*125;
        normal = normalize(float3(slope + 0.68*lip,sin(theta),cos(theta)*w/h));
        detail = float3(s,theta,y);
    } else if (part == 1) {
        // Two diverging lobes, seen obliquely as the tail rolls and bends.
        float vane = b*2-1;
        float reach = 0.158 + 0.118*pow(abs(vane),1.45) - 0.027*smoothstep(0.90,1.0,abs(vane));
        s = 0.732 + a*reach;
        float sweep = sin(phase-6.56);
        z = vane*(0.026+0.095*a);
        y = z*(0.42 + 0.15*sweep + roll) + 0.037*a*a*sin(phase-7.6) - 0.015*a;
        normal = normalize(float3(0.14,0.8*sweep,0.74));
    } else if (part == 2 || part == 3) {
        bool front = part == 2;
        float pulse = sin(phase*0.82 + side*0.44);
        float root = front ? 0.229 : 0.46;
        float span = front ? 0.139 : 0.093;
        float arc = (b - 0.5)*1.17 + (front ? 0.68 : 0.94) + 0.235*pulse - 0.15*sin(a*3.14);
        float ray = span * (0.734 + 0.24*sin(3.72*b+0.39) - 0.09*b - 0.072*pow(1-b,8.0));
        ray += 0.003*sin(42.0*b);
        s = root + b*0.06 + a*ray*sin(arc);
        y = side * (breadth(root)*0.76 + a*ray*cos(arc));
        z = -0.033 + a*(0.032*cos(phase*0.82+side*0.44) + 0.024*sin(3.1*b));
        normal = normalize(float3(0.13,side*0.22*pulse,1));
    } else if (part == 4) {
        // Dorsal fin rises in a taper and folds backwards on the turn.
        s = 0.286 + 0.331*b + 0.074*a;
        float rise = (0.102-0.062*b)*a;
        z = breadth(s)*1.00 + rise;
        y = rise*(0.22+0.115*sin(phase-5.0*b) + roll);
        normal = normalize(float3(0.2,0.5,0.77));
    } else if (part == 5) {
        // Spherical eye at either cheek with a local iris coordinate.
        float phi = a*2*M_PI_F, theta = b*M_PI_F;
        float3 ball = float3(cos(phi)*sin(theta),sin(phi)*sin(theta),cos(theta));
        s = 0.092 - 0.014*ball.x;
        y = side*breadth(0.092)*0.887 + ball.y*0.010;
        z = 0.040 + ball.z*0.013;
        normal = ball;
        detail = float3(ball.x, ball.y-side*0.25,ball.z);
    } else {
        // Short tapered barbels at the lip.
        s = 0.013 + a*0.064;
        y = side * (0.038 + a*0.044 + 0.017*sin(a*2.67) + (b-0.5)*0.006*(1-a));
        z = 0.016 + 0.008*a*sin(phase+side) + 0.012*bite;
    }
    float2 crossSection = float2(y*cos(roll)-z*sin(roll), z*cos(roll)+y*sin(roll));
    float2 n = float2(normal.y*cos(roll)-normal.z*sin(roll), normal.z*cos(roll)+normal.y*sin(roll));
    float boneIndex = clamp(s*32,0.0,31.999);
    int bone = int(boneIndex);
    float4 spine = mix(data[2+bone], data[3+bone], fract(boneIndex));
    float2 tangent = normalize(spine.zw);
    float2 lateral = float2(-tangent.y,tangent.x);
    float2 xy = spine.xy + size * crossSection.x*lateral;
    float3 N = float3(normal.x*tangent + n.x*lateral,n.y);
    float clipDepth = 0.90 - 0.18*float(instance) - 0.32*crossSection.y;
    float2 pos = (xy-camera.zw) / camera.xy * float2(2,-2);
    return {float4(pos,clipDepth,1),u,N,detail,float3(style,depth,bite)};
}

float speck(float2 p) {
    float3 q = fract(float3(p.x,p.y,p.x)*float3(0.1031,0.103,0.0973));
    q += dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float dye(float2 p) {
    float2 tile = floor(p), f = fract(p);
    f = f*f*(3-2*f);
    return mix(mix(speck(tile),speck(tile+float2(1,0)),f.x),
               mix(speck(tile+float2(0,1)),speck(tile+1),f.x),f.y);
}
float spot(float2 p, float x, float y, float w, float h) {
    return 1-length((p-float2(x,y))/float2(w,h));
}
float3 pigment(float2 uv, int style, float noise) {
    float3 ivory(0.985,0.946,0.824), scarlet(1.0,0.244,0.064);
    float3 sumi(0.073,0.099,0.134), amber(1.0,0.693,0.145);
    float3 base = ivory;
    float red = -1, ink = -1;
    if (style == 0) {
        red = max(spot(uv,0.127,0.026,0.087,0.124),spot(uv,0.207,-0.095,0.069,0.104));
        red = max(red,spot(uv,0.355,0.055,0.102,0.134));
        red = max(red,spot(uv,0.565,-0.040,0.088,0.130));
    } else if (style == 1) {
        red = max(spot(uv,0.119,-0.030,0.087,0.154),spot(uv,0.261,0.042,0.107,0.095));
        red = max(red,spot(uv,0.462,-0.056,0.131,0.162));
        ink = max(spot(uv,0.199,-0.11,0.048,0.111),spot(uv,0.325,-0.041,0.078,0.133));
        ink = max(ink,spot(uv,0.507,0.089,0.048,0.125));
        ink = max(ink,spot(uv,0.627,-0.056,0.049,0.109));
    } else if (style == 2) {
        base = mix(amber, float3(1,0.918,0.53),saturate(0.52+noise*0.4-3.6*abs(uv.y)));
    } else if (style == 3) {
        red = spot(uv,0.12,0,0.067,0.076);
        noise *= 0.28;
    } else {
        base = mix(float3(0.23,0.335,0.405),ivory,smoothstep(0.07,0.17,abs(uv.y)));
        base = mix(base,ivory*0.78,1-smoothstep(0.15,0.24,uv.x));
        red = spot(abs(uv),0.179,0.136,0.078,0.069);
    }
    base = mix(base,scarlet,smoothstep(-0.057,0.057,red+noise));
    return mix(base,sumi,smoothstep(-0.080,0.080,ink-noise));
}

fragment float4 koiColor(KoiVertex in [[stage_in]]) {
    float a = in.uv.x, b = in.uv.y;
    int part = int(in.uv.z), style = int(in.id.x);
    float3 N = normalize(in.normal);
    float3 L = normalize(float3(-0.62,-0.72,1.36));
    float3 H = normalize(L+float3(0,0,1));
    float alpha = 1.0;
    float3 color;
    if (part == 0) {
        float s = in.detail.x;
        float theta = in.detail.y;
        float2 uv = float2(s,theta*0.10);
        float2 p = uv * float2(32,38);
        float row = floor(p.y);
        float2 cell = float2(p.x + 0.5*fmod(abs(row),2.0),p.y);
        float2 scale = fract(cell)-0.5;
        float grain = speck(floor(cell));
        float rim = fract(cell.x + scale.y*scale.y*1.6);
        float aa = 1-smoothstep(0.36,0.78,max(fwidth(p.x),fwidth(p.y)));
        float scales = smoothstep(0.2,0.255,s) * aa;
        float3 base = pigment(uv,style,0.47*(dye(uv*22.1)-0.5) + 0.24*(dye(uv*60.6)-0.5));
        float diffuse = saturate(dot(N,L));
        float sheen = pow(saturate(dot(N,H)),13.0);
        float rimDark = 1-smoothstep(0.0,0.20,rim);
        float contrast = style == 4 ? 0.28 : 0.101;
        base *= 1.0 + scales*(contrast*(grain-0.47) - rimDark*contrast);
        float glints = smoothstep(0.72,0.96,rim) * (0.05+0.24*grain*grain) * scales;
        float gill = s - (0.218 - 0.045*smoothstep(0.42,1.76,abs(theta)));
        float cheek = smoothstep(0.44,1.32,abs(theta));
        base *= 1-0.31*cheek*(1-smoothstep(0.0,0.01,abs(gill)));
        base += 0.115*cheek*(1-smoothstep(0.0,0.012,abs(gill+0.012)));
        float nostril = length((float2(s,abs(in.detail.z))-float2(0.042,0.031))*float2(1.0,1.1));
        base *= 1-0.65*(1-smoothstep(0.002,0.008,nostril));
        float lip = 1-smoothstep(0.002,0.016,s);
        base = mix(base, float3(0.945,0.612,0.46),lip);
        base *= 1-(0.30+0.56*in.id.z)*(1-smoothstep(0.0,0.011*in.id.z+0.002,s));
        color = base * (0.53 + 0.51*diffuse) + float3(0.85,0.93,1.0)*(sheen*0.083+glints*(0.37+sheen));
        color += float3(0.01,0.052,0.065) * (1.0 - saturate(N.z));
    } else if (part == 5) {
        float iris = length(in.detail.xy);
        color = mix(float3(0.027,0.032,0.041),float3(0.918,0.75,0.45),
                    smoothstep(0.48,0.54,iris) * (1-smoothstep(0.78,0.87,iris)));
        color += pow(saturate(dot(N,H)),14.0);
    } else if (part == 6) {
        color = float3(0.89,0.771,0.55);
        alpha = 0.89*(1-a*0.7);
    } else {
        float ribs = (part==1 ? 22.0 : part==4 ? 24.0 : 13.0)*b;
        float fiber = pow(abs(cos((ribs+0.23*sin(a*2.8))*M_PI_F)),5.0) * (1-smoothstep(0.4,0.82,fwidth(ribs)));
        float edge = 1-smoothstep(0.0,0.056,min(b,1-b));
        float3 base = style==2 ? float3(0.986,0.746,0.268) : float3(0.948,0.915,0.804);
        if (style == 1 && part==2) base *= mix(0.26,1.0,smoothstep(0.06,0.57,a));
        if (style == 4) base = mix(float3(0.934,0.306,0.113),base,smoothstep(0.02,0.58,a));
        if (part == 4) base = mix(base,float3(0.51,0.45,0.36),0.30);
        color = base*(0.80 + 0.13*fiber + 0.146*edge + 0.106*saturate(dot(N,L)));
        alpha = saturate(0.69 - a*0.41 + 0.26*fiber + 0.23*edge);
    }
    float depth = in.id.y;
    color = mix(color, float3(0.105,0.307,0.309),depth*(0.39+0.29*a));
    color *= 1.0 - depth * float3(0.153,0.077,0.046);
    return float4(color * alpha,alpha);
}
