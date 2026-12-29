// Keep scalar evaluation order in sync with library_mineral.blood.
// Pattern indices belong to each generator in pattern_registry.blood.
inline float3 mineral_scale(float3 c, float k) { return c*k; }
inline float mineral_white(float x, float y, float period, uint s) { return white_cell(int(x),int(y),int(period),s); }

// Independent integer periods keep the grains continuous after a UV wrap.
inline float mineral_grain(float u, float v, int kx, int ky, uint s) {
    return periodic_perlin2(u*float(kx),v*float(ky),kx,ky,s);
}

// Integrate a narrow mark across a pixel. The small inner ramp softens
// close-ups, while the width ratio preserves coverage at lower resolutions.
inline float mineral_line(float distance, float radius, float pixel) {
    float edge = max(pixel*0.55f,radius*0.24f);
    float inner = max(0.0f,radius-edge);
    return smooth(radius+edge,inner,abs(distance))*sat(2.0f*radius/(radius+edge));
}

// Six radial sectors, without a polar seam. The origin is inside the core.
inline float mineral_six(float x, float y) {
    float c = (x*x-y*y)/max(x*x+y*y,0.000001f);
    return 0.5f+0.5f*c*(4.0f*c*c-3.0f);
}

inline void mineral_porcelain(constant Params &r, float u, float v, float a, float b, float micro, float3 base, float3 accent, thread Surface &p) {
    int t = r.pattern;
    uint s = r.seed;
    int k = r.scale;
    float f = float(k);
    float x = u*f+0.163f;
    float y = v*f+0.237f;
    float pixel = f/float(r.n);
    float w = r.shape;
    float scar = r.wear*smooth(0.38f,0.75f,field(u,v,k*6,s+80)+0.3f*b+0.24f*r.wear);
    float ink = 0.0f;
    float glaze = 0.99f+0.041f*a+0.026f*b+0.027f*micro-0.18f*scar;
    p.h = 0.5f+0.028f*a+0.01f*b+0.014f*micro-0.09f*scar;
    p.rough = r.roughness+0.038f*a+0.022f*b+0.046f*micro+0.23f*scar;
    if (t == 0) {
        // A dilute underglaze splits into tapering strands; leave the clear coat level.
        float drift = (0.50f*a+0.10f*b+0.018f*micro)/f;
        float vein = mineral_grain(u+v+drift,v+drift,k,k/2+1,s+17)+0.08f*field(u,v,k*3,s+59)-0.073f;
        float width = 0.009f+0.058f*w;
        float fade = smooth(-0.43f,0.35f,b+0.84f*a);
        float fine = mineral_line(vein,width,pixel*2.7f);
        float split = mineral_line(vein+0.27f*field(u,v,k,s+83),width*0.45f,pixel*2.9f);
        ink = (0.13f+0.56f*fade)*fine+0.24f*split*fade+0.11f*smooth(0.24f,0.0f,abs(vein));
        p.h -= 0.012f*ink;
        p.rough += 0.021f*ink;
    } else if (t == 1) {
        float q = u+(0.17f*a+0.037f*b)/f;
        float z = v+(0.16f*b+0.032f*micro)/f;
        float crack = cell(q,z,k,s+5).edge;
        float hair = cell(q,z,k*3,s+7).edge;
        float width = 0.009f+0.043f*w;
        float m = mineral_line(crack,width,pixel*1.7f);
        float craze = mineral_line(hair,width*1.5f,pixel*4.9f)*smooth(-0.2f,0.21f,a+0.26f*b);
        ink = 0.52f*m+0.26f*craze+0.25f*smooth(0.19f,0.01f,crack);
        glaze += 0.31f*a+0.14f*b;
        p.h -= 0.052f*m+0.024f*craze;
        p.rough += 0.05f*ink;
    } else if (t == 2) {
        float q = u+(0.20f*a+0.036f*b+0.04f*micro)/f;
        float z = v+(0.14f*b-0.07f*a+0.06f*micro)/f;
        Cell c = cell(q,z,k,s+33);
        float width = (0.012f+0.052f*w)*(0.94f+0.52f*b);
        float spur = mineral_line(cell(q,z,k*2,s+43).edge,width*0.67f,pixel*3.3f)*smooth(0.30f,0.10f,c.edge)*smooth(-0.1f,0.3f,a);
        ink = max(mineral_line(c.edge,width,pixel*1.65f),spur)*(1.0f-0.32f*scar);
        float rim = mineral_line(c.edge,width*1.85f,pixel*1.85f);
        glaze += (cell_hash01(c.cell_id,s)-0.5f)*0.33f-0.44f*rim*(1.0f-ink);
        p.h += 0.19f*ink-0.073f*rim;
        p.rough -= 0.072f*ink;
        p.m *= ink;
    } else if (t == 3) {
        float dx = frac(x+0.035f*a)-0.5f;
        float dy = frac(y+0.047f*b)-0.5f;
        float d = len2(dx,dy);
        float petal = mineral_six(dx,dy);
        float border = 0.207f+0.132f*petal+0.018f*a+0.016f*micro;
        float width = 0.009f+0.023f*w;
        float outline = mineral_line(d-border,width,pixel*1.8f);
        float fill = smooth(border-0.012f,border-0.10f,d)*smooth(0.062f,0.13f,d);
        float stamen = mineral_line(d-0.057f,width*0.72f,pixel);
        float leaf = len2((0.5f-abs(dx))*0.77f,(0.5f-abs(dy))*1.28f);
        float sprig = mineral_line(leaf-0.128f,width,pixel)*0.82f+0.68f*smooth(0.084f,0.03f,leaf);
        ink = (outline+fill*(0.14f+0.56f*petal+0.11f*b)+stamen+sprig)*(1.0f-scar);
        p.rough += 0.028f*ink;
        p.h += 0.013f*ink;
    } else if (t == 4) {
        float line = abs(frac(x+0.104f*wave(v+0.19f*a)+0.068f*a+0.102f)-0.5f);
        float foot = 0.225f+0.235f*w;
        float flute = smooth(foot,0.0f,line);
        float edge = mineral_line(line-foot*0.92f,0.023f,pixel);
        ink = 0.16f*(1.0f-flute)+0.48f*edge+0.21f*sq(1.0f-flute);
        p.h += 0.39f*(flute-0.42f)-0.045f*edge;
        p.rough += 0.052f*(1.0f-flute);
    } else {
        // Paired ogees frame a flush diamond setting. Only the metal receives the mask.
        float dx = abs(frac(x+0.005f*a)-0.5f);
        float dy = abs(frac(y+0.007f*b)-0.5f);
        float width = 0.008f+0.025f*w;
        float arch = dx-0.25f-0.202f*wave(dy+0.25f);
        float frame = mineral_line(arch,width,pixel*1.36f);
        float inset = mineral_line(arch+0.062f,width*0.43f,pixel*1.36f);
        float gem = dx+dy*0.8f;
        float jewel = mineral_line(gem-0.112f,width*0.73f,pixel*1.35f)+smooth(0.069f,0.02f,gem);
        float bud = smooth(0.057f,0.028f,len2(dx-0.25f,dy-0.415f));
        ink = sat(frame+inset+jewel+bud)*(1.0f-0.47f*scar);
        float cut = mineral_line(arch,width*1.95f,pixel*1.36f);
        p.h += 0.088f*ink-0.072f*cut+0.026f*jewel;
        p.rough -= 0.069f*ink;
        p.m *= ink;
        glaze -= 0.32f*cut*(1.0f-ink);
    }
    p.mask = sat(ink);
    p.col = mineral_scale(surfaceTint(base,accent,p.mask),glaze);
}

inline void mineral_gemstone(constant Params &r, float u, float v, float a, float b, float micro, float3 base, float3 accent, thread Surface &p) {
    int t = r.pattern;
    uint s = r.seed;
    int k = r.scale;
    float f = float(k);
    float pixel = f/float(r.n);
    float w = r.shape;
    float fleck = field(u,v,k*5,s+61);
    float rub = r.wear*smooth(0.30f,0.72f,fleck+0.51f*b+0.32f*r.wear);
    float3 dye = base;
    float3 vein = accent;
    float tone = 0.94f+0.17f*a+0.08f*b+0.13f*micro-0.16f*rub;
    float m = 0.0f;
    p.h = 0.5f+0.029f*a+0.014f*b+0.009f*micro-0.05f*rub;
    p.rough = r.roughness+0.049f*a+0.031f*micro+0.24f*rub;
    if (t == 0) {
        // Nest concentric deposits around separate growth centres.
        float q = u+(0.21f*a+0.048f*b)/f;
        float z = v+(0.32f*a+0.09f*b)/f;
        Cell c = cell(q,z,k,s+37);
        float lobe = c.f1+0.11f*sq(sat(1.0f-c.edge*2.7f))+0.006f*fleck;
        float band = lobe*4.3f+0.26f*wave(lobe*1.7f);
        float rings = 0.5f+0.5f*wave(band);
        float fine = mineral_line(frac(band*2.0f)-0.46f,0.065f+0.091f*w,pixel*11.0f);
        m = 0.54f*smooth(0.77f-0.63f*w,1.05f,rings)+0.29f*fine+0.18f*wave(lobe*1.6f)+0.13f;
        tone += 0.22f*wave(band*3.0f)*sat(1.0f-pixel*21.0f);
        p.h += 0.018f*m;
        p.rough += 0.046f*rings;
    } else if (t == 1) {
        float flow = mineral_grain(u+0.23f*a/f,v+0.29f*b/f,k,k/2+1,s+36);
        float band = v*f+0.51f*a+0.66f*flow+0.055f*b+0.012f*micro;
        float ribbon = 0.5f+0.5f*wave(band+0.086f*wave(2.0f*band));
        float lace = mineral_line(frac(3.0f*band)-0.54f,0.034f+0.093f*w,pixel*7.0f);
        float haze = smooth(0.13f,0.64f,flow-0.28f*b);
        m = 0.55f*smooth(0.69f-0.5f*w,1.0f,ribbon)+0.24f*lace+0.51f*haze;
        tone += 0.11f*wave(8.0f*band)*sat(1.0f-pixel*20.0f);
        p.h += 0.021f*m;
        p.rough += 0.048f*haze;
    } else if (t == 2) {
        float q = u+(0.32f*a+0.11f*b)/f;
        float z = v+(0.15f*a+0.08f*micro)/f;
        Cell crystal = cell(q,z,k*6,s+19);
        float calcite = smooth(0.18f,0.035f,abs(field(q,z,k,s+24)+0.15f*fleck))*smooth(-0.15f,0.28f,a);
        float cluster = smooth(0.08f,0.42f,b+0.5f*fleck+0.21f*a);
        float gold = smooth(0.15f+0.34f*w,0.02f,crystal.f1)*smooth(0.5f,0.65f,cell_hash01(crystal.cell_id,s));
        m = sat(2.2f*gold*cluster+0.72f*smooth(0.52f,0.74f,fleck+0.65f*micro)*cluster);
        dye = surfaceTint(base,float3(0.51f),0.15f*calcite);
        tone += 0.45f*a+0.37f*b+0.12f*fleck;
        p.h += 0.074f*m-0.028f*calcite;
        p.m *= m;
        p.rough += 0.08f*calcite-0.069f*m;
    } else if (t == 3) {
        // Two offset scales of transparent flakes give independent colour and fire masks.
        float q = u+(0.32f*a+0.092f*b)/f;
        float z = v+(0.27f*a-0.16f*b)/f;
        Cell c = cell(q+0.33f*fleck/f,z+0.27f*fleck/f,k*2,s+8);
        Cell shard = cell(q,z,k*5,s+82);
        float hue = cell_hash01(c.cell_id,s+16);
        float glint = cell_hash01(shard.cell_id,s+6);
        float window = smooth(0.26f-0.51f*w,0.53f,b+0.6f*a+0.23f*fleck);
        m = sat(0.042f+0.41f*window+0.49f*window*glint)*(0.60f+0.40f*smooth(0.0f,0.14f,c.edge));
        vein = surfaceTint(accent,float3(accent.g,accent.b,accent.r),smooth(0.43f,0.91f,hue)*smooth(-0.2f,0.27f,a+0.42f*fleck));
        dye = surfaceTint(base,float3(accent.b,accent.r,accent.g),0.105f*smooth(-0.17f,0.46f,a-b));
        tone += 0.27f*(glint-0.5f)*window;
        p.h += 0.029f*m;
        p.rough -= 0.062f*m;
    } else {
        float drift = (0.13f*a+0.035f*b)/f;
        float filament = mineral_grain(u+drift,v,k*12,k,s+65);
        float fibre = mineral_grain(u+drift,v,k*4,k,s+47);
        float stripe = mineral_grain(u+drift,v,k,k/3+1,s+68);
        float ray = wave(u*f+0.65f*stripe+0.31f*a+0.09f*fibre);
        m = 0.055f+0.67f*smooth(0.72f-1.11f*w,1.0f,ray)+0.28f*fibre+0.18f*filament;
        tone += 0.32f*filament+0.28f*fibre+0.17f*stripe;
        p.h += 0.014f*filament+0.026f*stripe;
        p.rough -= 0.073f*sat(m);
    }
    p.mask = sat(m);
    p.col = mineral_scale(surfaceTint(dye,vein,p.mask),max(0.25f,tone));
}

// A corallite has a central pit, radial septa and a separate, porous outer lip.
// Sample adjacent rows so a cup can cross a repeat boundary intact.
inline float mineral_cups(float x, float y, float period, uint s, float w, float pixel) {
    float best = 0.0f;
    for (int j=0; j<3; ++j) {
        for (int i=0; i<3; ++i) {
            float cy = floor(y)+j-1.0f;
            float cx = floor(x)+i-1.0f;
            float px = mineral_white(cx,cy,period,s+4);
            float py = mineral_white(cx,cy,period,s+7);
            float dx = x-cx-0.5f+0.32f*px;
            float dy = (y-cy-0.5f+0.32f*py)*0.93f;
            float size = 0.34f+0.18f*mineral_white(cx,cy,period,s);
            float d = len2(dx,dy)/size;
            float radius = pixel/size;
            float teeth = sq(2.0f*mineral_six(dx+0.18f*dy*px,dy-0.18f*dx*px)-1.0f);
            float rim = mineral_line(d-0.79f,0.064f+0.10f*w,radius);
            float ribs = smooth(0.18f,0.43f,d)*smooth(1.13f,0.59f,d);
            float head = 0.17f*smooth(1.14f,0.82f,d)+0.36f*rim+ribs*(0.19f+teeth*(0.14f+0.30f*w));
            float bud = mineral_line(len2(dx-0.36f,dy-0.31f*px)-0.125f,0.049f,pixel);
            best = max(best,max(head,0.42f*bud*smooth(-0.36f,0.49f,py)));
        }
    }
    return best;
}

inline float mineral_shells(float x, float y, float w, float pixel) {
    float shell = 0.0f;
    for (int j=0; j<2; ++j) {
        float cy = floor(y)-j;
        float dx = abs(frac(x+0.5f*cy)-0.5f);
        float dy = y-cy;
        float front = 1.40f-dy-1.09f*sq(dx);
        float rib = 0.5f+0.5f*wave(14.0f*dx/(dy+0.83f)+0.25f);
        float rings = mineral_line(frac(front*8.0f)-0.5f,0.086f,pixel*8.0f);
        float body = 0.56f-0.87f*sq(dx)+0.26f*dy+(0.075f+0.23f*w)*(rib-0.5f)-0.062f*rings;
        float lip = smooth(0.01f,0.095f,front)*smooth(0.50f,0.44f,dx);
        shell = mix1(shell,body*lip,smooth(0.0f,0.055f,front));
    }
    return sat(shell);
}

inline void mineral_pearl(constant Params &r, float u, float v, float a, float b, float micro, float3 base, float3 accent, thread Surface &p) {
    int t = r.pattern;
    uint s = r.seed;
    int k = r.scale;
    float f = float(k);
    float x = u*f+0.164f;
    float y = v*f+0.335f;
    float w = r.shape;
    float pixel = f/float(r.n);
    float stain = r.wear*smooth(0.18f,0.73f,b+0.53f*a+0.64f*micro+0.36f*r.wear);
    float3 dye = base;
    float3 sheen = accent;
    float tone = 0.97f+0.14f*a+0.10f*b+0.061f*micro-0.25f*stain;
    float m = 0.0f;
    p.rough = r.roughness+0.031f*a+0.028f*micro+0.22f*stain;
    p.h = 0.50f+0.035f*a+0.017f*b+0.012f*micro-0.055f*stain;
    if (t == 0) {
        // Irregular aragonite sheets drift over a deeper, warmer colour layer.
        float drift = mineral_grain(u,v,k,k/2+1,s+17);
        float lamina = y+u+0.92f*a+0.38f*drift+0.061f*b+0.017f*micro;
        float turn = 0.5f+0.5f*wave(lamina);
        float hair = mineral_line(frac(3.0f*lamina)-0.39f,0.076f,pixel*6.0f);
        float crest = smooth(0.69f,1.0f,turn);
        float rose = 0.53f*smooth(0.09f,0.56f,drift-b*0.29f);
        m = 0.15f+0.14f*turn+w*(0.36f*crest+0.27f*hair+0.36f*drift)+0.19f*a;
        sheen = surfaceTint(accent,float3(accent.b,accent.r,accent.g),rose);
        tone += 0.22f*turn+0.11f*hair-0.14f;
        p.h += 0.028f*turn+0.017f*hair;
        p.rough += 0.029f*turn-0.057f*hair;
    } else if (t == 1) {
        float fog = fb(u+0.22f*a/f,v+0.21f*b/f,k,s+13);
        float cloud = 0.5f+0.5f*wave(1.58f*fog+0.47f*a+0.032f*micro);
        float skin = wave(5.0f*fog+1.6f*a+0.19f*b);
        float pin = smooth(0.119f,0.02f,cell(u,v,k*3,s+35).f1)*smooth(0.11f,0.52f,b);
        m = 0.13f+w*(0.70f*cloud+0.064f*skin+0.26f*b);
        sheen = surfaceTint(accent,float3(accent.b,accent.r,accent.g),smooth(-0.2f,0.44f,a));
        tone = 0.963f+0.081f*a+0.035f*b+0.022f*skin+0.027f*micro-0.13f*pin-0.20f*stain;
        p.h += 0.013f*cloud+0.004f*skin-0.031f*pin;
        p.rough += 0.021f*skin+0.096f*pin;
    } else if (t == 2) {
        float cup = mineral_cups(x+0.31f*a+0.09f*b,y-0.41f*a+0.09f*b,f,s,w,pixel);
        float pore = smooth(0.18f,0.011f,cell(u,v,k*4,s+3).f1);
        m = 0.063f+0.63f*cup+0.15f*b+0.13f*a;
        tone += 0.36f*cup-0.24f*pore+0.24f*micro-0.21f;
        p.h += 0.34f*cup-0.094f-0.092f*pore+0.036f*micro;
        p.rough += 0.15f*pore-0.072f*cup;
    } else if (t == 3) {
        Cell c = cell(u+0.39f*a/f,v+(0.42f*b+0.17f*a)/f,k,s+59);
        float fold = c.f1+0.19f*a+0.019f*micro;
        float ring = 0.5f+0.5f*wave(fold*3.4f+0.13f*wave(fold*6.0f));
        float flash = mineral_line(frac(fold*8.0f)-0.4f,0.096f,pixel*11.0f);
        float dark = smooth(0.0f,0.091f,c.edge)*smooth(0.07f,0.41f,ring+0.26f*a);
        m = dark*(0.28f+0.52f*w+0.26f*flash+0.25f*b);
        float green = smooth(0.05f,0.79f,0.5f+0.5f*wave(fold*1.65f+0.42f*a));
        sheen = surfaceTint(accent,float3(accent.g,accent.r,accent.b),green*0.67f);
        tone += 0.29f*flash-0.22f*(1.0f-dark)+0.12f*ring;
        p.h += 0.095f*dark+0.027f*flash-0.053f;
        p.rough += 0.13f*(1.0f-dark)-0.06f*flash;
    } else {
        float rows = float(k+k%2);
        float fan = mineral_shells(x+0.046f*a,v*rows+0.31f+0.036f*b,w,pixel);
        m = sq(fan);
        tone += 0.46f*fan-0.29f;
        p.h += 0.36f*(fan-0.52f);
        p.rough += 0.091f*(1.0f-fan);
    }
    p.mask = sat(m);
    p.col = mineral_scale(surfaceTint(dye,sheen,p.mask),tone);
}

// Each local frame carries a tilted needle bundle. Random centres and
// independent tip lengths avoid a repeating crosshatch in the clear matrix.
inline float mineral_needles(float x, float y, float period, uint s, float w, float pixel) {
    float best = 0.0f;
    for (int j=0; j<3; ++j) {
        for (int i=0; i<3; ++i) {
            float cx = floor(x)+i-1.0f;
            float cy = floor(y)+j-1.0f;
            float phase = mineral_white(cx,cy,period,s);
            float tilt = mineral_white(cx,cy,period,s+3);
            float dx = x-cx-0.5f+0.42f*mineral_white(cx,cy,period,s+7);
            float dy = y-cy-0.5f+0.41f*mineral_white(cx,cy,period,s+9);
            float cs = wave(0.25f+tilt*0.25f);
            float sn = wave(tilt*0.25f);
            float across = dx*cs+dy*sn;
            float along = dy*cs-dx*sn;
            float width = (0.008f+0.024f*w)*(1.0f+0.36f*phase);
            float needle = mineral_line(across,width,pixel)*smooth(0.72f+0.19f*phase,0.28f,abs(along));
            float threads = mineral_line(abs(across)-0.067f,width*0.49f,pixel)*smooth(0.53f,0.21f,abs(along+0.09f*phase));
            best = max(best,sat(needle+threads*0.64f*smooth(-0.62f,0.33f,phase)));
        }
    }
    return best;
}

inline float mineral_frost(float x, float y, float period, uint s, float w, float pixel) {
    float best = 0.0f;
    for (int j=0; j<3; ++j) {
        for (int i=0; i<3; ++i) {
            float cx = floor(x)+i-1.0f;
            float cy = floor(y)+j-1.0f;
            float tilt = 0.55f*mineral_white(cx,cy,period,s+6);
            float cs = 1.0f/sqrt(1.0f+sq(tilt));
            float px = x-cx-0.5f+0.36f*mineral_white(cx,cy,period,s+12);
            float py = y-cy-0.5f+0.39f*mineral_white(cx,cy,period,s+19);
            float dx = abs(px+tilt*py)*cs;
            float dy = abs(py-tilt*px)*cs;
            float axis = max(dx,0.50f*dx+0.8660254f*dy);
            float side = min(dy,abs(0.8660254f*dx-0.50f*dy));
            float radius = 0.396f+0.18f*mineral_white(cx,cy,period,s+15);
            float point = smooth(radius,0.65f*radius,axis+0.42f*side);
            float twig = frac((axis-0.69f*side)*12.0f)-0.5f;
            float width = 0.004f+0.017f*w;
            float tip = smooth(0.117f,0.035f,side)*smooth(0.045f,0.127f,axis);
            float limb = mineral_line(twig,width*7.0f,pixel*15.0f)*tip;
            float stem = mineral_line(side,width,pixel);
            float needles = mineral_line(frac(side*31.0f)-0.5f,width*8.0f,pixel*31.0f)*tip*0.36f;
            best = max(best,point*(stem+limb+needles));
        }
    }
    return best;
}

inline void mineral_crystals(constant Params &r, float u, float v, float a, float b, float micro, float3 base, float3 accent, thread Surface &p) {
    int t = r.pattern;
    uint s = r.seed;
    int k = r.scale;
    float f = float(k);
    float x = u*f+0.177f;
    float y = v*f+0.286f;
    float w = r.shape;
    float pixel = f/float(r.n);
    float chip = r.wear*smooth(0.14f,0.67f,field(u,v,k*5,s+44)+0.4f*b+0.36f*r.wear);
    float m = 0.0f;
    float tone = 0.94f+0.15f*a+0.11f*b+0.08f*micro-0.31f*chip;
    p.h = 0.5f+0.042f*a+0.018f*b+0.015f*micro-0.09f*chip;
    p.rough = r.roughness+0.042f*b+0.066f*micro+0.37f*chip;
    if (t == 0 || t == 3) {
        // Select the highest intersecting prism. Quartz has six sloping facets;
        // the cubic hopper grows stepped terraces around a recessed centre.
        float top = 0.0f;
        float band = 0.0f;
        float hue = 0.0f;
        for (int j=0; j<3; ++j) {
            for (int i=0; i<3; ++i) {
                float cx = floor(x)+i-1.0f;
                float cy = floor(y)+j-1.0f;
                float seed = mineral_white(cx,cy,f,s+86);
                float dx = x-cx-0.5f+0.359f*mineral_white(cx,cy,f,s+7);
                float dy = y-cy-0.5f+0.341f*mineral_white(cx,cy,f,s+14);
                float slope = 0.92f*seed;
                float cs = 1.0f/sqrt(1.0f+sq(slope));
                float rx = (dx-dy*slope)*cs;
                float ry = (dy+dx*slope)*cs;
                float px = abs(rx);
                float py = abs(ry);
                float size = 0.389f+0.28f*w+0.135f*seed;
                float value = 0.0f;
                float zone = 0.0f;
                float facet = 0.0f;
                if (t == 0) {
                    float dist = max(px*0.8660254f+py*0.5f,py)/size;
                    float crown = sat(1.0f-dist);
                    float side = smooth(-pixel,pixel,px*0.8660254f-py*0.5f);
                    float polar = smooth(-pixel,pixel,ry)-0.5f;
                    float split = smooth(-pixel,pixel,rx)-0.5f;
                    facet = mix1(0.61f*polar,0.46f*split-0.22f*polar,side)*smooth(0.0f,0.06f,crown);
                    float bevel = smooth(0.0f,0.21f,crown);
                    value = bevel*(0.30f+0.12f*seed+0.65f*crown);
                    zone = mineral_line(dist-0.77f,0.036f,pixel*1.9f)+0.3f*mineral_line(dist-0.52f,0.022f,pixel*1.9f);
                } else {
                    float dist = max(px,py)/size;
                    float terrace = smooth(0.12f,0.18f,dist)+smooth(0.37f,0.43f,dist)+smooth(0.65f,0.71f,dist);
                    value = (0.21f+0.17f*terrace+0.09f*seed)*smooth(1.0f,0.89f,dist);
                    zone = mineral_line(dist-0.87f,0.041f,pixel*1.65f)+0.46f*mineral_line(dist-0.61f,0.027f,pixel*1.65f);
                }
                if (value > top) {
                    top = value;
                    band = zone;
                    hue = seed+facet*3.1f;
                }
            }
        }
        m = sat(0.71f*top+0.24f*band+0.13f*hue+0.08f*b);
        tone += 0.45f*top-0.23f+0.18f*hue;
        p.h += 0.56f*top-0.21f;
        p.rough += 0.14f*(1.0f-top)-0.086f*m;
    } else if (t == 1) {
        float first = mineral_needles(x,y,f,s,w,pixel);
        float second = mineral_needles(x-y,x+y,f,s+17,w*0.63f,pixel*1.41f);
        m = sat(first+0.77f*second)*smooth(-0.57f,0.09f,a+0.15f*b);
        tone += 0.38f*a+0.23f*b;
        p.h += 0.013f*m;
        p.rough -= 0.036f*m;
        p.m *= m;
    } else if (t == 2) {
        float ice = mineral_frost(x+0.018f*b,y+0.025f*a,f,s,w,pixel);
        m = sat(ice+0.19f*smooth(0.13f,0.62f,b+0.7f*micro));
        p.h += 0.16f*m;
        p.rough += 0.19f*m;
    } else {
        float drift = (0.057f*a+0.019f*b)/f;
        float grain = mineral_grain(u+v+drift,v,k*15,k,s+13);
        float satin = mineral_grain(u+v+drift,v,k*4,k,s+18);
        float step = mineral_grain(u+v+drift,v,k*2,k,s+26);
        float band = x+y+0.056f*a+0.047f*satin;
        float rib = smooth(0.08f,0.73f,frac(band))*smooth(1.0f,0.93f,frac(band));
        m = sat(0.17f+0.44f*rib+0.18f*grain+0.34f*satin+0.56f*smooth(0.50f-0.55f*w,0.68f,step));
        tone += 0.14f*grain+0.14f*satin+0.24f*step;
        p.h += 0.128f*(rib-0.37f)+0.081f*satin+0.023f*grain;
        p.rough += 0.071f*grain;
    }
    p.mask = sat(m);
    p.col = mineral_scale(surfaceTint(base,accent,p.mask),tone);
}

inline void mineral_masonry(constant Params &r, float u, float v, float a, float b, float micro, float3 base, float3 accent, thread Surface &p) {
    int t = r.pattern;
    uint s = r.seed;
    int k = r.scale;
    float f = float(k);
    float x = u*f+0.217f+0.017f*a+0.014f*micro;
    float y = v*f+0.331f+0.016f*b-0.017f*micro;
    float pixel = f/float(r.n);
    float grain = field(u,v,k*6,s+45);
    float w = 0.009f+0.056f*r.shape;
    float gap = 0.0f;
    float hue = 0.0f;
    float relief = 0.0f;
    float inlay = 0.0f;
    float footprint = pixel;
    if (t == 0) {
        // Jitter a shared boundary once. Adjacent blocks always meet at the same x.
        float row = floor(2.0f*y);
        float h = frac(2.0f*y)-0.5f;
        float z = x+row*0.5f;
        float col = floor(z);
        float n = 2.0f*f;
        if (z < col+0.17f*mineral_white(2.0f*col,row,n,s)) {
            col -= 1.0f;
        } else if (z > col+1.0f+0.17f*mineral_white(2.0f*col+2.0f,row,n,s)) {
            col += 1.0f;
        }
        float left = col+0.17f*mineral_white(2.0f*col,row,n,s);
        float right = col+1.0f+0.17f*mineral_white(2.0f*col+2.0f,row,n,s);
        hue = mineral_white(2.0f*col,row,n,s+19);
        gap = -sd_box((z-0.5f*(left+right))*2.0f,h,right-left,0.5f,0.093f);
        relief = 0.037f*wave(2.0f*y+0.34f*hue)+0.048f*grain;
        footprint = 2.0f*pixel;
    } else if (t == 1) {
        // A four-cell phase alternates horizontal and vertical pairs. An even
        // number of diagonals closes both periods after the 45-degree rotation.
        float n = 2.0f*float(k+k%2);
        float q = (u+v)*n+0.071f+0.023f*micro;
        float z = (v-u)*n+0.345f+0.028f*micro;
        float ix = floor(q);
        float iy = floor(z);
        float phase = frac((ix+iy)*0.25f)*4.0f;
        if (phase < 2.0f) {
            gap = -sd_box(frac(q)+phase-1.0f,frac(z)-0.5f,1.0f,0.5f,0.10f);
            hue = mineral_white(ix-phase,iy,n,s+16);
        } else {
            gap = -sd_box(frac(z)+phase-3.0f,frac(q)-0.5f,1.0f,0.5f,0.10f);
            hue = mineral_white(ix,iy-phase+2.0f,n,s+16);
        }
        relief = 0.035f*grain+0.026f*b;
        footprint = n*1.414214f/float(r.n);
    } else if (t == 2) {
        Cell c = cell(u+(0.23f*a+0.051f*grain)/f,v+(0.21f*b-0.042f*grain)/f,k,s+37);
        hue = cell_hash01(c.cell_id,s)*2.0f-1.0f;
        gap = c.edge-0.17f*sq(c.f1)+0.023f*grain;
        relief = 0.23f*(0.39f-c.f1)+0.045f*grain;
        footprint = 1.8f*pixel;
    } else if (t == 3) {
        // Octagonal paving with a separate rotated stone in each corner.
        float dx = abs(frac(x)-0.5f);
        float dy = abs(frac(y)-0.5f);
        float cut = (0.694f-dx-dy)*0.707107f;
        if (cut > 0.0f) {
            gap = min(cut,0.5f-max(dx,dy));
            hue = mineral_white(floor(x),floor(y),f,s+55);
            relief = 0.018f*grain+0.026f*a;
        } else {
            gap = -cut;
            hue = mineral_white(floor(x+0.5f),floor(y+0.5f),f,s+79);
            inlay = 0.86f;
            relief = 0.041f*grain+0.065f;
        }
    } else {
        float seam = 2.0f*y+0.075f*wave(x)+0.048f*grain;
        float row = floor(seam);
        float z = x+0.5f*row;
        float edge = 0.5f-abs(frac(z)-0.5f);
        float lip = 0.5f-abs(frac(seam)-0.5f);
        gap = min(edge,lip*0.68f)-0.031f*smooth(0.13f,0.0f,edge+lip);
        hue = mineral_white(2.0f*floor(z),row,2.0f*f,s+5);
        float split = mineral_grain(u,v,k*7,k*2,s+82);
        relief = 0.22f*(frac(seam)-0.5f)+0.082f*split+0.034f*grain;
        footprint = 1.4f*pixel;
    }
    float chip = smooth(-0.02f,0.51f,grain+0.52f*b+0.38f*micro)*r.wear;
    float d = gap-0.058f*chip;
    float mortar = mineral_line(max(d,0.0f),w,footprint);
    float bevel = smooth(0.0f,0.095f+w,d);
    float shoulder = smooth(0.21f,0.085f,d)*bevel;
    float3 slab = surfaceTint(base,accent,inlay);
    float tone = 0.94f+0.25f*hue+0.19f*a+0.13f*b+0.13f*grain+0.19f*micro+0.14f*shoulder-0.22f*chip;
    float3 joint = mineral_scale(accent,0.85f+0.25f*a+0.21f*grain+0.23f*micro);
    p.col = surfaceTint(mineral_scale(slab,max(0.22f,tone)),joint,mortar);
    p.mask = sat(mortar+inlay*bevel);
    p.h = 0.21f+0.35f*bevel+0.051f*a+0.039f*micro+bevel*(0.051f*hue+relief-0.094f*chip);
    p.rough += 0.093f*mortar+0.048f*hue-0.068f*shoulder+0.084f*chip;
    p.m *= 1.0f-mortar;
}

inline void mineral_terrain(constant Params &r, float u, float v, float a, float b, float micro, float3 base, float3 accent, thread Surface &p) {
    int t = r.pattern;
    uint s = r.seed;
    int k = r.scale;
    float f = float(k);
    float pixel = f/float(r.n);
    float w = r.shape;
    float grain = fb(u,v,k*3,s+73);
    float wind = field(u,v,k,s+13);
    float wear = r.wear*smooth(0.07f,0.49f,grain+0.41f*b+0.22f*micro+0.19f*r.wear);
    float tone = 0.94f+0.32f*a+0.23f*b+0.21f*micro+0.33f*grain-0.15f*wear;
    float m = 0.0f;
    p.h = 0.5f+0.14f*a+0.065f*b+0.059f*micro+0.092f*grain-0.067f*wear;
    p.rough += 0.074f*grain+0.064f*wear;
    if (t == 0) {
        // Angular slabs contain two scales of gas pockets. Keep open fractures
        // dark and concentrate oxidised material on exposed shoulders.
        float q = u+(0.27f*a+0.13f*grain+0.029f*micro)/f;
        float z = v+(0.29f*wind-0.12f*grain)/f;
        Cell c = cell(q,z,k,s+67);
        float fissure = smooth(0.107f+0.088f*w,0.0f,c.edge)*smooth(-0.51f,0.11f,wind+0.37f*b+grain);
        float split = smooth(0.0f,0.38f,c.edge)*smooth(0.92f,0.07f,c.edge);
        float seam = 1.0f-fissure;
        float crust = cell_hash01(c.cell_id,s)-0.5f;
        Cell pit = cell(u+0.039f*grain/f,v-0.043f*grain/f,k*4,s+9);
        float radius = (0.091f+0.16f*w)*(0.64f+0.71f*cell_hash01(pit.cell_id,s));
        float pore = smooth(radius+0.046f,radius*0.36f,pit.f1)*smooth(-0.5f,0.26f,b+0.5f*wind);
        float grit = smooth(0.15f+0.1f*w,0.02f,cell(u,v,k*9,s+12).f1)*smooth(-0.3f,0.34f,a+0.71f*grain);
        float face = smooth(0.30f,0.06f,c.edge+0.12f*grain)*seam*smooth(-0.34f,0.20f,wind+grain);
        m = sat(0.36f*face+0.25f*wear+0.26f*smooth(0.12f,0.58f,wind+1.4f*grain)-0.38f*pore);
        tone += 0.41f*crust-0.60f*fissure-0.58f*pore-0.27f*grit+0.46f*grain+0.17f*split;
        p.h += 0.17f*seam+0.15f*crust-0.14f-0.21f*pore-0.084f*grit+0.066f*face+0.077f*grain;
        p.rough += 0.083f*pore+0.053f*grit-0.091f*face;
    } else if (t == 1) {
        float q = u+(0.56f*a+0.17f*grain+0.05f*micro)/f;
        float z = v+(0.35f*wind-0.11f*grain)/f;
        Cell c = cell(q,z,k,s+83);
        float core = mineral_line(c.edge,0.018f+0.094f*w,pixel*2.0f);
        float halo = smooth(0.24f+0.16f*w,0.0f,c.edge);
        float ember = mineral_line(cell(q,z,k*3,s+21).edge,0.026f+0.032f*w,pixel*5.9f);
        float heat = smooth(-0.39f,0.27f,a+0.64f*b+0.46f*grain);
        m = sat((0.71f*core+0.24f*halo)*(0.18f+0.96f*heat)+0.53f*ember*heat*halo);
        tone += 0.24f*wind-0.26f*halo;
        p.h += 0.083f*sat(c.edge)-0.23f*halo-0.11f*core-0.053f*ember;
        p.rough -= 0.28f*m;
    } else if (t == 2) {
        Cell c = cell(u+(0.22f*a+0.067f*grain)/f,v+(0.19f*wind+0.051f*grain)/f,k,s+92);
        float crust = smooth(0.107f+0.27f*w,0.015f,c.edge+0.12f*grain);
        float cut = mineral_line(c.edge,0.016f+0.027f*w,pixel*1.95f);
        float rim = crust*(1.0f-0.94f*cut);
        m = sat(0.88f*rim+0.19f*smooth(0.13f,0.47f,b+grain));
        tone = 0.97f+0.17f*a+0.14f*b+0.19f*grain+0.14f*micro-0.38f*cut-0.11f*wear;
        p.h += 0.19f*rim-0.14f*cut;
        p.rough -= 0.13f*rim;
    } else if (t == 3) {
        float drift = mineral_grain(u,v,k/2+1,k/3+1,s+91);
        float swell = v*f+u+0.83f*drift+0.42f*a+0.027f*b;
        float ridge = 0.5f+0.5f*wave(swell+0.109f*wave(swell+0.25f));
        float ripple = 0.5f+0.5f*wave(swell*6.0f+0.47f*wind+0.053f*grain);
        float lee = smooth(0.77f-0.46f*w,1.0f,ridge);
        m = 0.67f*lee+0.16f*ripple*(1.0f-lee)+0.15f*drift;
        tone = 0.94f+0.16f*a+0.13f*wind+0.074f*ripple+0.12f*micro-0.087f*wear;
        p.h = 0.31f+0.34f*ridge+0.084f*ripple*(1.0f-lee)+0.16f*a+0.022f*micro-0.052f*wear;
        p.rough += 0.046f*lee;
    } else {
        float slope = v+(0.37f*a+0.16f*wind+0.039f*grain)/f;
        float strata = mineral_grain(u,slope,k,k*4,s+49);
        float sheet = (slope*f+u)*3.0f+0.23f*strata;
        float ledge = smooth(0.0f,0.12f+0.32f*w,frac(sheet))*smooth(1.0f,0.92f,frac(sheet));
        float flake = mineral_grain(u,slope,k*2,k*9,s+35);
        float chip = smooth(-0.18f,0.28f,strata+0.35f*flake);
        m = sat(0.46f*ledge+0.35f*chip+0.22f*flake);
        tone += 0.28f*flake-0.23f*(1.0f-ledge);
        p.h += 0.16f*(ledge-0.65f)+0.15f*strata+0.069f*flake;
        p.rough -= 0.11f*chip;
    }
    p.mask = sat(m);
    p.col = mineral_scale(surfaceTint(base,accent,p.mask),max(0.19f,tone));
}

inline void libraryMineral(constant Params &r, float u, float v, float a, float b, float micro, float3 base, thread Surface &p) {
    float3 accent = r.accent;
    if (r.generator == TFPorcelain) {
        mineral_porcelain(r,u,v,a,b,micro,base,accent,p);
    } else if (r.generator == TFGemstone) {
        mineral_gemstone(r,u,v,a,b,micro,base,accent,p);
    } else if (r.generator == TFPearl) {
        mineral_pearl(r,u,v,a,b,micro,base,accent,p);
    } else if (r.generator == TFCrystalGrowth) {
        mineral_crystals(r,u,v,a,b,micro,base,accent,p);
    } else if (r.generator == TFMasonry) {
        mineral_masonry(r,u,v,a,b,micro,base,accent,p);
    } else {
        mineral_terrain(r,u,v,a,b,micro,base,accent,p);
    }
}
