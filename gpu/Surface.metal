// These zero-based codes follow the host recipe encoder and pattern_registry.blood.
// Keep this path in linear color through all layers. Conversion is an export step.
enum TFGenerator : int {
    TFMetal, TFLeather, TFFabric, TFSkin, TFEye, TFStone, TFWood,
    TFNature, TFFantasy, TFHair, TFSource, TFNoise, TFPattern,
    TFDamascus, TFMail, TFEmbroidery, TFLace, TFTextile, TFHidework,
    TFFeather, TFChitin, TFHorn, TFBone, TFShell, TFLeaf, TFBark,
    TFPorcelain, TFGemstone, TFPearl, TFCrystalGrowth, TFMasonry, TFTerrain
};
enum TFLayer : int {
    TFScratches, TFEngraving, TFDirt, TFEdgeWear, TFRust, TFEmission, TFColor,
    TFMaskNoise, TFDust, TFSnow, TFMoss, TFBurn, TFBlood, TFWater, TFCorruption, TFPaintDamage
};
enum TFBlend : int {
    TFNormal, TFMultiply, TFScreen, TFOverlay, TFSoftLight, TFAdd, TFSubtract,
    TFDifference, TFMin, TFMax, TFHeightBlend, TFMaskBlend
};
enum TFNode : int {
    TFConstant, TFPerlin, TFWorley, TFWave, TFValue, TFInvert,
    TFNodeAdd, TFNodeMultiply, TFNodeMax, TFNodeMin
};

inline float3 surfaceTint(float3 a, float3 b, float t) { return a + (b - a) * t; }

inline float surfaceBlend(float x, float y, int op) {
    switch (op) {
        case TFMultiply: return x*y;
        case TFScreen: return x+y-x*y;
        case TFOverlay: return x < 0.5f ? 2.f*x*y : 1.f-2.f*(1.f-x)*(1.f-y);
        case TFSoftLight: {
            if (y < 0.5f) return x-(1.f-2.f*y)*x*(1.f-x);
            float d = x <= 0.25f ? ((16.f*x-12.f)*x+4.f)*x : sqrt(x);
            return x+(2.f*y-1.f)*(d-x);
        }
        case TFAdd: return sat(x+y);
        case TFSubtract: return sat(x-y);
        case TFDifference: return abs(x-y);
        case TFMin: return min(x,y);
        case TFMax: return max(x,y);
        default: return y;
    }
}

inline float surfaceNode(constant Node &node, float u, float v, thread const float *values) {
    int k = node.scale;
    float f = float(k);
    // Only read inputs for operators that require them. The host resolves
    // references to earlier nodes and uses -1 for an absent input.
    switch (node.op) {
        case TFConstant: return node.value;
        case TFPerlin: return 0.5f+0.5f*field(u,v,k,node.seed);
        case TFWorley: return sat(cell(u,v,k,node.seed).edge);
        case TFWave: return 0.5f+0.5f*wave(u*f+node.value);
        case TFValue: return 0.5f+0.5f*periodic_value2(u*f,v*f,k,k,node.seed);
        case TFInvert: return 1.f-values[node.a];
        case TFNodeAdd: return sat(values[node.a]+values[node.b]);
        case TFNodeMultiply: return values[node.a]*values[node.b];
        case TFNodeMax: return max(values[node.a],values[node.b]);
        case TFNodeMin: return min(values[node.a],values[node.b]);
        default: return 0.f;
    }
}

inline float surfaceLayerMask(int type, int k, float u, float v, uint seed,
                              float h, float previous, bool masked) {
    float n = field(u,v,7,seed);
    float cavity = smooth(0.55f,0.27f,h);
    float edge = smooth(0.47f,0.66f,h);
    switch (type) {
        case TFScratches:
            return smooth(0.90f,0.995f,wave(39.f*u+57.f*v+0.21f*n))
                    * smooth(0.19f,0.50f,field(u,v,12,seed));
        case TFEngraving: return ornament(float(k)*u,float(k)*v);
        case TFEdgeWear: return edge*sat(0.65f+n);
        case TFDirt: return cavity*sat(0.8f+n);
        case TFRust: return smooth(0.08f,0.46f,n+cavity*0.3f);
        case TFDust: return sat(0.55f+0.35f*n+cavity*0.2f);
        case TFSnow: return smooth(0.32f,0.74f,h+0.2f*n);
        case TFMoss: return smooth(0.35f,0.74f,0.26f+cavity*0.4f+0.6f*n);
        case TFWater: return smooth(0.11f,0.33f,field(u,0.f,33,seed)+0.1f*n);
        case TFPaintDamage: return smooth(0.3f,0.6f,edge*0.42f+0.6f*n);
        case TFBlood: return smooth(0.36f,0.42f,n+0.2f*field(u,v,32,seed));
        case TFCorruption: return 1.f-smooth(0.01f,0.14f,cell(u,v,k,seed).edge);
        case TFBurn: return smooth(-0.15f,0.26f,n);
        case TFEmission: return masked ? 1.f : previous;
        case TFMaskNoise: return sat(0.5f+0.5f*n);
        default: return 1.f;
    }
}

// Geometry is already baked in the mesh UV frame. The pattern may rotate
// independently of the object's elevation and exposure.
inline void surfaceGeometry(int type, device const float *geo, uint plane, uint pixel,
                            thread float &w, thread float &mask) {
    float air = geo[pixel];
    float level = geo[plane+pixel];
    float top = smooth(0.47f,0.93f,geo[2*plane+pixel]);
    float edge = geo[3*plane+pixel];
    switch (type) {
        case TFEdgeWear: case TFPaintDamage: w *= sat(edge*2.f)*air; break;
        case TFSnow: case TFDust: w *= top; break;
        case TFMoss: w *= top*(1.f-level*0.52f)*(1.f-air*0.38f); break;
        case TFDirt: w *= sat(1.f-air+0.78f*sq(1.f-level)); break;
        case TFWater: w *= 1.f-top; break;
        case TFRust: w *= sat(0.2f+0.75f*(1.f-air)+0.4f*(1.f-level)); break;
        default: return;
    }
    mask = w;
}

inline void surfaceLayers(constant Params &r, constant Layer *layers, constant Node *nodes,
                          float u, float v, float control, device const float *geo,
                          device const float *cached, uint pixel, thread Surface &p) {
    float values[64];
    for (uint j=0; j<r.nodeCount; ++j)
        values[j] = (r.flags&16) ? cached[j*r.n*r.n+pixel] : surfaceNode(nodes[j],u,v,values);
    for (uint i=0; i<r.layerCount; ++i) {
        constant Layer &l = layers[i];
        if (!l.enabled || l.opacity == 0.f) continue;
        float w = surfaceLayerMask(l.type,r.scale,u,v,l.seed,p.h,p.mask,l.mask>=0)*l.opacity*control;
        if (r.geo) surfaceGeometry(l.type,geo,r.n*r.n,pixel,w,p.mask);
        if (l.blend == TFMaskBlend) w *= p.mask;
        if (l.mask >= 0) w *= values[l.mask];
        if (l.blend == TFHeightBlend) w *= smooth(0.25f,0.62f,p.h);
        if (l.type == TFEmission) {
            p.light = surfaceTint(p.light,l.color,w);
            continue;
        }
        float3 painted = float3(surfaceBlend(p.col.r,l.color.r,l.blend),
                                surfaceBlend(p.col.g,l.color.g,l.blend),
                                surfaceBlend(p.col.b,l.color.b,l.blend));
        p.col = surfaceTint(p.col,painted,w);
        switch (l.type) {
            case TFEdgeWear:
                p.rough = mix1(p.rough,0.22f,w); p.h -= 0.052f*w;
                break;
            case TFEngraving:
                p.h -= w*0.21f; p.m = mix1(p.m,0.94f,w); p.mask = w;
                break;
            case TFScratches: case TFPaintDamage:
                p.h -= w*0.17f; p.rough += w*0.21f; p.m = mix1(p.m,0.95f,w*p.m);
                break;
            case TFRust: case TFDirt: case TFMoss: case TFSnow: case TFDust: case TFBurn:
                p.m *= 1.f-w; p.rough = mix1(p.rough,0.83f,w); p.h += w*0.07f;
                break;
            case TFWater: case TFBlood:
                p.rough = mix1(p.rough,0.2f,w); p.m *= 1.f-w;
                break;
        }
        if (l.mask >= 0) p.mask = w;
    }
}

inline float surfaceOval(float x,float y,float w,float h) {
    return 1.f-smooth(0.1f,1.f,sq(x/w)+sq(y/h));
}

inline void surfacePortrait(constant Params &r, float u, float v, float a, float b,
                            float3 base, device const float *anatomy, uint pixel, thread Surface &p) {
    float x = u-0.5f, y = v-0.5f;
    int k = r.scale;
    uint s = r.seed;
    if (r.generator == TFEye) {
        float radius = len2(x,y)*2.f;
        float theta = (x==0.f && y==0.f) ? 0.f : atan2(y,x)/6.283185307179586f;
        float ray = fb(theta,radius*0.05f,k,s);
        float fine = field(theta,radius*0.014f,k*4,s+11);
        float iris = 1.f-smooth(0.685f,0.706f,radius);
        float edge = smooth(0.573f,0.686f,radius);
        bool slit = r.pattern == 1;
        float pupil = 1.f-smooth(0.14f+0.08f*r.shape,0.156f+0.08f*r.shape,
                           len2(x*(slit?5.2f:2.f),y*(slit?0.8f+r.shape*2.f:2.f)));
        float band = smooth(0.64f,0.2f,radius+0.12f*ray+0.055f*fine);
        float vein = smooth(0.74f,0.97f,radius)*(1.f-smooth(0.f,0.045f,abs(ray+0.3f*b)));
        float3 stroma = surfaceTint(base,r.accent,band)*sat(0.73f+0.59f*ray+0.22f*fine-0.62f*edge);
        float3 white = surfaceTint(float3(0.79f,0.74f,0.69f),float3(0.62f,0.22f,0.22f),0.38f*vein);
        p.col = surfaceTint(surfaceTint(white,stroma,iris),float3(0.003f),pupil);
        p.h = 0.5f+iris*(1.f-pupil)*(0.18f*ray+0.04f*fine);
        p.mask = iris*(1.f-pupil)*(1.f-edge);
        p.rough = r.roughness+0.04f*ray;
        return;
    }
    if (r.generator == TFHair) {
        float lockU = u+0.018f*wave(v+a*0.1f)+0.014f*a;
        float strand = periodic_perlin2(lockU*float(k)*5.f,v*2.f,k*5,2,s);
        p.alpha = smooth(-0.41f,0.15f,strand+0.15f*b-0.35f*v)*smooth(1.f,0.75f,v);
        p.col = surfaceTint(base,r.accent,sat(v+0.23f*strand))*(1.f+0.29f*strand);
        p.h += 0.1f*strand;
        p.mask = 0.5f+0.5f*wave(v+0.1f*a);
        return;
    }
    float cheek, nose, forehead, eyelid, chin, under, ear, neck, mouth;
    if (r.anatomy) {
        uint plane = r.n*r.n;
        cheek    = r.anatomy &   1u ? anatomy[pixel] : 0.f;
        nose     = r.anatomy &   2u ? anatomy[plane+pixel] : 0.f;
        forehead = r.anatomy &   4u ? anatomy[2*plane+pixel] : 0.f;
        eyelid   = r.anatomy &   8u ? anatomy[3*plane+pixel] : 0.f;
        chin     = r.anatomy &  16u ? anatomy[4*plane+pixel] : 0.f;
        under    = r.anatomy &  32u ? anatomy[5*plane+pixel] : 0.f;
        ear      = r.anatomy &  64u ? anatomy[6*plane+pixel] : 0.f;
        neck     = r.anatomy & 128u ? anatomy[7*plane+pixel] : 0.f;
        mouth    = r.anatomy & 256u ? anatomy[8*plane+pixel] : 0.f;
    } else {
        cheek = surfaceOval(abs(x)-0.207f,y-0.045f,0.18f,0.17f);
        nose = surfaceOval(x,y-0.01f,0.083f,0.17f);
        forehead = surfaceOval(x,y+0.28f,0.28f,0.16f);
        eyelid = surfaceOval(abs(x)-0.17f,y+0.095f,0.128f,0.07f);
        chin = surfaceOval(x,y-0.33f,0.20f,0.11f);
        under = surfaceOval(abs(x)-0.175f,y+0.051f,0.12f,0.047f);
        ear = surfaceOval(abs(x)-0.448f,y,0.05f,0.17f);
        neck = smooth(0.38f,0.48f,y);
        mouth = 0.f;
    }
    float tissue = sat(0.2f+0.45f*cheek+0.49f*nose+0.19f*chin+0.11f*a+0.55f*ear+0.12f*under+0.54f*mouth);
    float pore = 1.f-smooth(0.f,0.21f,cell(u,v,k*3,s).f1);
    float freckle = (1.f-smooth(0.024f,0.101f,cell(u,v,k*2,s+531).f1))*smooth(-0.1f,0.25f,b);
    float age = smooth(0.73f,1.f,wave(v*43.f+1.6f*a+0.13f*b))*(forehead+eyelid)*r.shape*smooth(-0.3f,0.17f,b+0.19f);
    bool lip = r.pattern == 1;
    float relief = lip ? 0.16f*field(u,v*0.12f,k*2,s) : -0.13f*pore*(0.54f+tissue-0.42f*eyelid)-0.07f*age;
    p.h = 0.5f+relief*r.micro+0.047f*a+0.018f*b;
    p.col = surfaceTint(base,r.accent,lip ? sat(0.43f+a) : tissue*0.54f)
            * (1.f+0.115f*a+0.038f*b-0.37f*freckle*r.wear*(cheek+nose)-0.075f*age);
    p.rough += 0.035f*cheek-0.115f*nose-0.055f*forehead-0.04f*eyelid+0.052f*pore*r.micro;
    if (!lip) {
        float capillary = smooth(0.025f,0.004f,abs(b+0.36f*field(u,v,8,s+97)))*sat(ear+0.43f*cheek+0.21f*nose);
        float mole = smooth(0.036f,0.011f,cell(u,v,8,s+107).f1)*smooth(0.13f,0.42f,a);
        p.col = surfaceTint(p.col,r.accent,0.16f*capillary)*(1.f-0.08f*under-0.22f*mole);
        p.rough += 0.055f*neck+0.03f*under-0.07f*mouth;
        p.h += 0.012f*mole-0.025f*r.shape*under*smooth(0.71f,0.99f,wave(v*56.f+1.6f*a));
    }
    p.mask = tissue;
}

inline void libraryLoom(constant Params &, float, float, float, float, float, float3, thread Surface &);
inline void libraryWild(constant Params &, float, float, float, float, float, float3, thread Surface &);
inline void libraryMineral(constant Params &, float, float, float, float, float, float3, thread Surface &);

inline Surface makeSurface(constant Params &r, constant Layer *layers, constant Node *nodes,
                           float u0, float v0, float3 base, float control,
                           device const float *geo, device const float *anatomy, device const float *cached, uint pixel, float4 fibre) {
    float u = u0, v = v0;
    switch (r.rotation) {
        case 90:  u = v0; v = 1.f-u0; break;
        case 180: u = 1.f-u0; v = 1.f-v0; break;
        case 270: u = 1.f-v0; v = u0; break;
    }
    uint s = r.seed;
    int k = r.scale, t = r.pattern;
    float f = float(k), x = u*f, y = v*f;
    float a = fb(u,v,3,s);
    float b = field(u,v,k*2,s+141);
    float micro = field(u,v,k*9,s+232)*r.micro*sat(float(r.n)/(f*18.f));
    Surface p;
    p.col = base*(1.f+0.19f*a+0.04f*b);
    p.h = 0.5f+0.03f*a+0.025f*micro;
    p.rough = r.roughness+0.08f*a+0.07f*micro;
    p.m = r.metallic;
    p.mask = 0.f;
    p.alpha = 1.f;
    switch (r.generator) {
        case TFDamascus: case TFMail: case TFEmbroidery: case TFLace: case TFTextile: case TFHidework:
            libraryLoom(r,u,v,a,b,micro,base,p);
            break;
        case TFFeather: case TFChitin: case TFHorn: case TFBone: case TFShell: case TFLeaf: case TFBark:
            libraryWild(r,u,v,a,b,micro,base,p);
            break;
        case TFPorcelain: case TFGemstone: case TFPearl: case TFCrystalGrowth: case TFMasonry: case TFTerrain:
            libraryMineral(r,u,v,a,b,micro,base,p);
            break;
        case TFSource: {
            float luma = base.r*0.2126f+base.g*0.7152f+base.b*0.0722f;
            p.col = base;
            p.h = 0.5f+0.14f*(luma-0.25f)+0.012f*micro;
            p.rough = r.roughness-0.20f*(luma-0.25f)+0.03f*micro;
            p.mask = smooth(0.12f,0.44f,luma);
            break;
        }
        case TFMetal: {
            float streak = periodic_perlin2(u*5.f,v*f*14.f,5,k*14,s+137);
            float hammer = t==1 ? cell(u,v,k,s).f1-0.4f : 0.f;
            float mark = 0.f;
            if (t==2 || t==3)
                mark = ornament(x+0.035f*a,y+0.027f*b)*(0.94f+0.06f*wave(u+v));
            else if (t==4)
                mark = 1.f-smooth(0.46f,0.50f,max(abs(frac(x)-0.5f),abs(frac(y)-0.5f)));
            float patina = smooth(0.31f,0.62f,a+0.19f*b+0.55f*r.wear)*r.wear;
            p.col = surfaceTint(p.col*(1.f+streak*0.17f*r.micro+0.3f*hammer),r.accent,sat(patina+mark));
            p.h += 0.17f*hammer+0.025f*streak*r.micro-0.12f*mark-0.06f*patina;
            p.rough += 0.085f*streak*r.micro+0.35f*patina-0.06f*mark;
            p.m *= 1.f-patina;
            p.mask = mark;
            break;
        }
        case TFLeather: {
            Cell c = cell(u+0.017f*a,v+0.013f*b,k,s);
            float pore = 1.f-smooth(0.f,0.12f,cell(u,v,k*4,s+1).f1);
            float crease = (1.f-smooth(0.f,0.18f,c.edge))*sat(0.4f+a+r.wear);
            float emboss = t==1 ? ornament(x,y) : t==2 ? smooth(0.90f,0.97f,wave(3.f*u))*smooth(-0.5f,0.f,wave(y)) : 0.f;
            p.h += 0.08f*b-0.14f*crease-0.08f*pore+0.21f*emboss;
            p.col = surfaceTint(p.col*(1.f-0.32f*crease-0.14f*pore),r.accent,sat(emboss+0.3f*r.wear*sq(b)));
            p.rough += 0.12f*crease-0.09f*emboss;
            p.mask = emboss;
            break;
        }
        case TFFabric: {
            float tx = wave(x+0.045f*a), ty = wave(y+0.032f*b);
            float weave = t==1 ? wave(x+y+0.1f*a) : tx*ty;
            float yarn = 0.5f+0.25f*tx+0.25f*ty;
            float embroidery = t==2 ? ornament(4.f*u,4.f*v) : t==3 ? smooth(0.82f,0.92f,wave(6.f*u)) : 0.f;
            p.col = surfaceTint(p.col*(1.f+0.12f*weave+0.19f*(yarn-0.5f)),r.accent,embroidery);
            p.h += 0.064f*weave+0.075f*yarn+0.15f*embroidery;
            p.rough += 0.05f*weave-0.1f*embroidery;
            if (t==4) p.alpha = 0.3f+0.66f*yarn;
            p.mask = embroidery;
            break;
        }
        case TFStone: case TFNature: {
            Cell c = cell(u+0.03f*a,v+0.02f*b,k,s);
            float crack = 1.f-smooth(0.008f,0.115f,c.edge+0.02f*micro);
            float vein = 1.f-smooth(0.01f,0.095f,abs(a+0.17f*b+0.035f*micro));
            float grit = cell_hash01(c.cell_id,s);
            bool stone = r.generator == TFStone;
            float m;
            if (t==3) m = vein*0.87f; // marble or ice
            else if (stone && t==2) m = smooth(0.22f,0.72f,grit)*0.46f;
            else if (stone ? t==4 : t==0) m = 0.5f+0.46f*wave(y+1.2f*a+0.18f*b);
            else if (!stone && (t==1 || t==2 || t==6)) m = smooth(-0.34f,0.49f,a+0.5f*b+0.27f*micro);
            else if (!stone && t==4) m = crack*sat(0.72f+a+0.24f*b);
            else m = sat(0.26f*grit+0.74f*crack);
            p.col = surfaceTint(p.col*(1.f+0.23f*b+0.13f*micro),r.accent,m);
            p.h += 0.18f*a+0.09f*b+0.05f*micro;
            if (stone ? (t==0 || t==1) : (t==4 || t==5))
                p.h += 0.09f*grit-0.32f*crack+0.11f*sat(c.edge);
            else p.h += 0.065f*m;
            p.mask = m;
            p.rough += 0.10f*b-0.13f*m;
            break;
        }
        case TFWood: {
            float grain = t==3 ? len2(wave(u)*0.33f,wave(v)*0.33f)*f : x;
            float fibre = wave(grain+1.3f*a+0.13f*b+0.04f*micro);
            float groove = t==1 ? smooth(0.97f,1.f,wave(u*4.f)) : 0.f;
            p.mask = sat(0.33f+0.24f*fibre+0.4f*a+0.1f*b);
            p.col = surfaceTint(p.col,r.accent,p.mask)*(1.f-0.55f*groove);
            p.h += 0.065f*fibre+0.15f*a-0.22f*groove;
            if (t==2) p.h += 0.15f*fibre+0.09f*b;
            break;
        }
        case TFFantasy: {
            float m = t==1 ? ornament(x,y) : t==2 ? cell(u,v,k,s).edge :
                      t==3 ? smooth(-0.25f,0.58f,a+0.18f*b) : scutes(u,v,k,s,r.shape,a,b);
            p.mask = sat(m);
            p.h += 0.46f*(m-0.5f)+0.03f*b;
            p.col = surfaceTint(p.col*(0.76f+0.31f*sat(m)),r.accent,sat(sq(m)+r.wear*0.22f*b));
            p.rough += 0.1f-0.21f*m;
            break;
        }
        case TFSkin: case TFEye: case TFHair:
            if (r.flags&32) {
                float silver = sat((fibre.y-1.5f)/2.2f);
                float3 dye = surfaceTint(base,r.accent,smoothstep(.06f,1.f,fibre.x));
                p.col = surfaceTint(dye,float3(.51f),silver)*clamp(fibre.y-3.f*silver,.42f,1.75f);
                p.h = fibre.z;
                p.alpha = fibre.w;
                p.mask = fibre.x;
                p.rough = r.roughness+.07f*(fibre.z-.5f);
            } else surfacePortrait(r,u,v,a,b,base,anatomy,pixel,p);
            break;
        case TFNoise: case TFPattern: {
            float m = pattern(r.generator,t,u,v,k,s,r.shape);
            p.col = surfaceTint(base,r.accent,m);
            p.mask = m;
            p.h = 0.15f+0.70f*m;
            break;
        }
    }
    p.light = r.accent*(p.mask*r.glow);
    if (r.layerCount) surfaceLayers(r,layers,nodes,u,v,control,geo,cached,pixel,p);
    p.rough = clamp(p.rough,0.045f,1.f);
    p.h = sat(0.5f+(p.h-0.5f)*r.depth);
    return p;
}
