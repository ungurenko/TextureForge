// Native Metal counterpart of library_loom.blood. Pattern indices follow pattern_registry.blood.
inline float3 loomMul(float3 dye, float value) { return dye*value; }

// Lengths are measured in repeats of the design. Fade detail close to Nyquist
// instead of changing the number of threads when the map size changes.
inline float loom_center(float t) {
    return frac(t+0.5f)-0.5f;
}

// Use a polynomial bend for leaf placement. A transcendental difference of
// one ULP in a nested offset can move a narrow leaf edge in a 16-bit export.
inline float loom_bend(float t) {
    float x = loom_center(t);
    float a = 8.0f*x*(1.0f-2.0f*abs(x));
    return a+0.225f*a*(abs(a)-1.0f);
}

inline float loom_band(float d, float w, float aa) {
    return smooth(w+aa,w-aa,abs(d));
}

inline float loom_grain(float u, float v, int kx, int ky, uint s) {
    return periodic_perlin2(u*float(kx),v*float(ky),kx,ky,s);
}

// Concentric layers follow the tool path through a deformed steel billet.
// A second family of lines follows the finishing wheel rather than the welds.
inline void loom_steel(constant Params &r, float x, float y, float a, float b, float micro, float3 base, float3 accent, float pitch, thread Surface &p) {
    float f = float(r.scale);
    float bend = 0.18f+0.96f*r.shape;
    float ripple = 0.11f*wave(x+0.51f*a+0.36f*wave(y))+0.61f*a+0.15f*b;
    float flow = loom_grain(x/f,y/f,4,r.scale*2,r.seed+161);
    float z = y*4.0f+bend*(ripple+1.34f*a+0.17f*wave(x+y)+1.04f*flow+0.43f*b);
    if (r.pattern == 1 /* ladder */) {
        float notch = wave(x+0.12f*a)*0.46f+0.5f;
        z = y*4.0f+bend*(ripple+notch*wave(y+0.15f*a)*1.12f);
    } else if (r.pattern == 2 /* raindrop */) {
        float basin = cell((x+0.11f*a)/f,(y+0.08f*b)/f,r.scale,r.seed+342).f1;
        z = y*2.0f+bend*(ripple+2.42f*smooth(0.61f,0.0f,basin));
    } else if (r.pattern == 3 /* feathered */) {
        float ridge = abs(loom_center(x+0.07f*a+0.025f*b));
        z = y*5.0f+bend*(ripple+5.9f*ridge-2.85f*sq(ridge)+0.91f*flow+0.44f*b);
    }
    float body = wave(z+0.031f*wave(z*2.0f)+0.085f*micro);
    float wire = smooth(0.32f,0.97f,wave(2.0f*z+0.11f))*smooth(21.0f,49.0f,pitch);
    float etch = mix1(0.37f,0.68f*smooth(-0.49f,0.86f,body)+0.27f*wire,smooth(9.0f,22.0f,pitch));
    float streak = loom_grain(x/f,y/f,6,r.scale*24,r.seed+98)*r.micro*smooth(17.0f,55.0f,pitch);
    float oxide = r.wear*smooth(0.07f,0.52f,0.91f*a+0.46f*b+0.11f*micro+0.10f*etch);
    p.mask = etch;
    p.col = loomMul(surfaceTint(base,accent,etch),1.0f+0.13f*a+0.24f*streak+0.087f*micro-0.31f*oxide);
    p.h = 0.56f-0.095f*etch-0.017f*wire+0.039f*streak+0.041f*a+0.017f*micro-0.055f*oxide;
    p.rough += 0.13f*etch+0.103f*streak+0.31f*oxide;
    p.m *= 1.0f-0.59f*oxide;
}

// Project round wire to an ellipse. The sheared rows have opposite tilts.
// Each wire has a separate crown so the upper band can cover a crossing.
inline float loom_link(float x, float y, float rx, float ry, float skew) {
    float u = loom_center(x);
    float v = loom_center(y)+skew*u;
    return (len2(u/rx,v/ry)-1.0f)*min(rx,ry);
}

// A constant-width wire around a rotated ellipse. The gradient converts
// elliptical radius to a distance along the local outward normal.
inline float loom_oval(float x, float y) {
    float a = 1.58f*(x+y);
    float b = 2.67f*(x-y);
    float radius = len2(a,b);
    float scale = max(0.264f,radius/max(0.01f,len2(2.23446f*a,3.776f*b)));
    return (radius-1.0f)*scale;
}

inline void loom_mail(constant Params &r, float x, float y, float a, float b, float micro, float3 base, float3 accent, float aa, thread Surface &p) {
    float u = x+0.023f*a+0.009f*b;
    float v = y+0.024f*b;
    float width = 0.033f+0.051f*r.shape;
    float first = loom_link(u,v,0.396f,0.346f,0.27f);
    float second = loom_link(u+0.5f,v+0.5f,0.396f,0.346f,-0.27f);
    float head = 0.0f;
    if (r.pattern == 0 /* riveted */) {
        float seat = len2(loom_center(u),loom_center(v-0.346f));
        head = smooth(width*1.35f+aa,0.0f,seat);
        first = min(abs(first),seat*0.83f);
    } else if (r.pattern == 1 /* kingsmail */) {
        first = abs(loom_link(u,v,0.358f,0.298f,0.235f))-0.052f;
        second = abs(loom_link(u+0.5f,v+0.5f,0.358f,0.298f,-0.235f))-0.052f;
        width *= 0.67f;
    } else if (r.pattern == 2 /* gusoku */) {
        first = loom_link(u,v,0.314f,0.314f,0.0f);
        float horizontal = loom_link(u+0.5f,v,0.277f,0.112f,0.0f);
        float vertical = loom_link(v+0.5f,u,0.277f,0.112f,0.0f);
        second = min(abs(horizontal),abs(vertical))*1.23f;
    } else {
        float s = loom_center(u);
        float t = loom_center(v);
        float w = loom_center(u+0.5f);
        float z = loom_center(v+0.5f);
        first = abs(loom_oval(s,t))-0.052f;
        second = abs(loom_oval(w,-z))-0.052f;
        width *= 0.63f;
    }
    float row1 = loom_band(first,width,aa);
    float row2 = loom_band(second,width,aa);
    float wire = row1+row2*(1.0f-row1);
    float crown1 = row1*(0.61f+0.29f*wave(v)+0.36f*smooth(1.13f,0.0f,abs(first)/width));
    float crown2 = row2*(0.61f-0.24f*wave(u)+0.36f*smooth(1.13f,0.0f,abs(second)/width));
    float rise = max(crown1,crown2);
    float polish = smooth(0.65f,1.14f,rise);
    float shadow = (1.0f-polish)*r.wear*sat(0.70f+a+0.31f*b);
    float contact = smooth(2.1f,1.08f,max(abs(first),abs(second))/width);
    float exposed = smooth(0.67f,1.11f,max(abs(first),abs(second))/width);
    float joint = 1.0f-0.42f*contact*exposed;
    float join = smooth(-0.11f,0.09f,crown2-crown1)*row2;
    float3 dye = surfaceTint(base,accent,0.56f*join+0.44f*head);
    float3 backing = loomMul(base,0.074f+0.012f*b+0.031f*micro);
    p.mask = wire;
    p.col = surfaceTint(backing,loomMul(dye,(0.19f+0.68f*rise+0.14f*polish+0.18f*micro-0.108f*shadow+0.29f*head)*joint),wire);
    p.h = 0.24f+0.41f*rise+0.118f*head-0.102f*(1.0f-joint)+0.024f*micro+0.027f*a;
    p.rough = mix1(0.84f,r.roughness+0.16f*(1.0f-polish)+0.24f*shadow+0.051f*micro,wire);
    p.m *= wire*(1.0f-0.52f*shadow);
}

// A pointed leaf with a controllable waist. Values below zero are inside.
inline float loom_leaf(float x, float y, float w, float h) {
    return max(abs(x)-w*(1.0f-sq(y/h)),abs(y)-h);
}

// Three sets of curved leaves around a spear-shaped centre and a beaded foot.
inline float loom_palm(float x, float y, float w, float aa) {
    float a = abs(loom_center(x));
    float b = loom_center(y);
    float lance = loom_leaf(a,b+0.152f,0.065f+w,0.27f);
    float spine = loom_leaf(a,b+0.145f,0.023f,0.173f);
    float spear = smooth(aa,-aa,max(lance,-spine));
    float leaf = loom_leaf(a-0.174f+0.61f*b+1.12f*sq(b),b+0.012f,0.054f+w,0.204f);
    float wing = loom_leaf(a-0.294f+0.99f*(b-0.118f)+2.6f*sq(b-0.118f),b-0.118f,0.052f+w,0.159f);
    float tip = loom_leaf(a-0.197f+0.74f*(b-0.288f),b-0.288f,0.042f+w,0.081f);
    float fan = smooth(aa,-aa,min(leaf,min(wing,tip)));
    float collar = max(abs(b-0.222f-2.8f*sq(a))-w, a-0.112f);
    float bead = abs(len2(a,b-0.361f)-0.055f)-w*0.81f;
    return max(max(spear,fan),smooth(aa,-aa,min(collar,bead)));
}

inline void loom_embroidery(constant Params &r, float x, float y, float a, float b, float micro, float3 base, float3 accent, float pitch, float aa, thread Surface &p) {
    float u = x+0.023f*a+0.008f*b;
    float v = y+0.017f*b;
    float s = abs(loom_center(u));
    float t = abs(loom_center(v));
    float width = 0.011f+0.027f*r.shape;
    float mark = 0.0f;
    float relief = 0.0f;
    float direction = v*19.0f+0.97f*wave(u);
    if (r.pattern == 0 /* palmette */) {
        mark = loom_palm(u,v,width,aa);
        float bud = loom_band(len2(0.5f-s,0.5f-t)-0.115f,width*0.79f,aa);
        float pearl = loom_band(len2(0.5f-s,0.5f-t),1.44f*width,aa);
        mark = max(mark,max(bud,pearl));
        relief = mark*(0.78f+0.27f*wave(s*5.0f+v));
        direction = v*21.0f+8.0f*s;
    } else if (r.pattern == 1 /* laurel */) {
        float arc = loom_center(u+0.057f*loom_bend(v));
        float step = loom_center(v*3.0f+0.22f*loom_bend(arc));
        float petal = loom_leaf(abs(arc)-0.162f+0.33f*step,step,0.052f+width,0.38f);
        float vein = loom_leaf(abs(arc)-0.162f+0.33f*step,step,0.011f,0.26f);
        float leaf = smooth(aa,-aa,max(petal,-vein));
        float bud = len2(abs(arc)-0.33f,step*0.33f+0.066f);
        mark = max(leaf,max(loom_band(arc,width,aa),loom_band(bud,width*1.76f,aa)));
        direction = step*4.0f-abs(arc)*11.0f;
        relief = mark*(0.74f+0.25f*smooth(0.0f,-0.096f,petal));
    } else if (r.pattern == 2 /* starburst */) {
        float m = max(s,t);
        float n = min(s,t);
        float star = min(m+1.92f*n,(2.92f*m-0.92f*n)*0.707107f);
        float outer = loom_band(star-0.432f,width*1.48f,aa*1.68f);
        float rays = smooth(0.29f+aa,0.29f-aa,star)*smooth(0.069f-aa,0.069f+aa,len2(s,t));
        float jewel = loom_band(len2(s,t),width*1.22f,aa);
        float corner = loom_band(abs(0.87f-s-t),width,aa);
        mark = max(max(outer,rays),max(jewel,corner));
        relief = mark*(0.66f+0.29f*wave(2.0f*star));
        direction = 10.0f*star;
    } else if (r.pattern == 3 /* braid */) {
        float bend = 0.216f*wave(u);
        float cross1 = loom_band(loom_center(v-bend),width*2.7f,aa);
        float cross2 = loom_band(loom_center(v+bend),width*2.7f,aa);
        float high = smooth(-0.2f,0.2f,wave(u+0.25f));
        float upper = mix1(cross1,cross2,high);
        float lower = mix1(cross2,cross1,high);
        float edging = loom_band(t-0.37f,width*0.64f,aa);
        mark = max(upper,max(lower,edging));
        relief = upper+0.54f*lower*(1.0f-upper)+0.55f*edging;
        direction = 20.0f*u+2.0f*wave(2.0f*v);
    } else {
        float gx = abs(floor(13.0f*loom_center(u)+0.5f));
        float gy = abs(floor(13.0f*loom_center(v)+0.5f));
        float petal = min(abs(gx-gy)+0.22f*gx,gx+gy);
        float knot = min(abs(gx+gy-7.0f)+0.5f*min(gx,gy),abs(gx+gy-10.0f));
        float dist = min(abs(gx+gy-5.0f),min(petal,knot));
        float dx = loom_center(u*13.0f);
        float dy = loom_center(v*13.0f);
        float cross1 = loom_band(dx-dy,0.11f+width*2.0f,13.0f*aa);
        float cross2 = loom_band(dx+dy,0.11f+width*2.0f,13.0f*aa);
        float motif = smooth(0.96f,0.80f,dist)*smooth(0.51f,0.33f,max(abs(dx),abs(dy)));
        mark = max(cross1,cross2)*motif;
        relief = (cross1+0.56f*cross2*(1.0f-cross1))*motif;
        direction = 13.0f*(u+v);
    }
    float filament = wave(direction+0.087f*micro)*r.micro*smooth(35.0f,79.0f,pitch);
    float weave = wave(u*18.0f)*wave(v*18.0f)*r.micro*smooth(34.0f,77.0f,pitch);
    float loss = r.wear*smooth(0.0f,0.52f,0.73f*a+0.67f*b+0.32f*micro);
    float3 dye = loomMul(base,1.0f+0.13f*a+0.25f*weave+0.13f*micro);
    float3 floss = loomMul(accent,0.68f+0.31f*relief+0.22f*filament+0.13f*micro);
    p.mask = mark*(1.0f-0.79f*loss);
    p.col = surfaceTint(dye,floss,p.mask);
    p.h = 0.39f+0.30f*relief*(1.0f-0.52f*loss)+0.041f*filament*mark+0.038f*weave*(1.0f-mark)+0.02f*micro;
    p.rough += 0.06f*weave+0.18f*loss-(0.22f+0.11f*filament)*p.mask;
    p.m *= p.mask;
}

// A cord has a raised core, twisted fibres and a soft, alpha-covered edge.
// Keep pigment outside the silhouette for filtering along transparent borders.
inline void loom_lace(constant Params &r, float x, float y, float a, float b, float micro, float3 base, float3 accent, float pitch, float aa, thread Surface &p) {
    float u = x+0.017f*a+0.008f*b;
    float v = y+0.018f*b;
    float s = abs(loom_center(u));
    float t = abs(loom_center(v));
    float m = max(s,t);
    float n = min(s,t);
    float radius = len2(s,t);
    float width = 0.015f+0.036f*r.shape;
    float gap = 0.0f;
    float bead = 0.0f;
    float direction = 17.0f*(u+v);
    if (r.pattern == 0 /* quatrefoil */) {
        float arc = len2(m-0.207f,n);
        float sprig = len2(0.5f-s,0.5f-t);
        float rim = min(abs(arc-0.208f),1.39f*abs(arc-0.127f));
        float stem = max(abs(s-t),0.23f-m);
        float spoke = max(n-0.012f,0.404f-m);
        gap = min(rim,min(stem,min(spoke,abs(sprig-0.13f))));
        bead = smooth(0.064f+aa,0.028f-aa,min(sprig,radius));
        direction = 17.0f*(m-n)+0.23f*wave(4.0f*n);
    } else if (r.pattern == 1 /* tulle */) {
        float hex1 = min(0.5f-s,0.5f-0.5f*s-1.5f*t);
        float hex2 = min(s,0.5f*s+1.5f*t-0.5f);
        gap = max(hex1,hex2)*0.82f;
        width *= 0.86f;
        float knot1 = len2(0.5f-s,1.732f*(t-0.166667f));
        float knot2 = len2(s,1.732f*(t-0.333333f));
        bead = smooth(width*2.7f+aa,width-aa,min(knot1,knot2));
    } else {
        float petal = len2((m-0.277f)*0.46f,n);
        float diagonal = len2(((s+t)*0.707107f-0.27f)*0.58f,(s-t)*0.707107f);
        float fringe = len2(0.5f-s,0.5f-t);
        float rim = min(abs(petal-0.084f),abs(diagonal-0.073f));
        float chain = abs(fringe-0.306f)*1.36f;
        gap = min(rim,min(chain,abs(radius-0.098f)));
        bead = smooth(0.055f+aa,0.021f-aa,len2(0.5f-m,n));
        direction = 19.0f*m+12.0f*n;
    }
    float filament = wave(direction+0.085f*micro)*r.micro*smooth(32.0f,66.0f,pitch);
    float twist = wave(direction*2.0f)*r.micro*smooth(65.0f,120.0f,pitch);
    float loss = r.wear*smooth(0.13f,0.45f,a+0.49f*b+0.39f*micro);
    float cord = smooth(width+aa,width-aa,gap-0.003f*filament+0.013f*loss);
    float crown = smooth(width+aa,0.0f,gap);
    float trim = max(crown,bead);
    p.alpha = max(cord,bead)*(1.0f-loss*0.52f);
    p.mask = trim;
    p.col = loomMul(surfaceTint(base,accent,0.64f*trim+0.3f*bead),0.91f+0.10f*a+0.16f*filament+0.12f*twist+0.09f*micro);
    p.h = 0.37f+p.alpha*(0.15f+0.12f*trim+0.035f*filament+0.06f*bead)+0.025f*micro;
    p.rough += 0.11f*loss-0.18f*trim+0.09f*twist;
    p.m *= trim;
}

// Thread relief and colour are independent. Warp floats catch more light than
// the weft, and fulling or raised pile can hide the interlacing underneath.
inline void loom_cloth(constant Params &r, float x, float y, float a, float b, float micro, float3 base, float3 accent, float pitch, float aa, thread Surface &p) {
    int k = r.scale;
    float f = float(k);
    float u = x+0.013f*a+0.005f*b;
    float v = y+0.015f*b+0.005f*a;
    float s = abs(loom_center(u));
    float t = abs(loom_center(v));
    float loft = 0.21f+0.23f*r.shape;
    float fade = smooth(12.0f,33.0f,pitch);
    float warp = wave(7.0f*u+0.08f*b+0.054f*micro);
    float weft = wave(8.0f*v+0.09f*a-0.037f*micro);
    float fibre = loom_grain(x/f,y/f,k*14,k*3,r.seed+105)*r.micro*smooth(12.0f,38.0f,pitch);
    float fuzz = loom_grain(x/f,y/f,k*5,k*19,r.seed+185)*r.micro*smooth(16.0f,45.0f,pitch);
    float yarn = (0.32f*warp+0.26f*weft+0.33f*warp*weft)*r.micro*fade;
    float rubbed = r.wear*smooth(0.06f,0.46f,0.68f*a+0.49f*b+0.51f*micro+0.22f*fibre);
    float mark = 0.0f;
    float loft_h = 0.0f;
    float nap = 0.0f;
    float sheen = 0.0f;
    if (r.pattern == 0 /* broadcloth */) {
        float rib = wave(5.0f*u+4.0f*v+0.21f*a+0.07f*b+0.064f*micro);
        float twill = smooth(-0.49f,0.76f,rib)-0.50f;
        float mat = sat(0.48f+0.8f*b+0.53f*fuzz+0.51f*micro);
        float float_wool = (0.94f-r.shape*0.46f)*twill*(1.0f-0.40f*mat)*smooth(8.0f,23.0f,pitch);
        mark = sat(0.19f+0.17f*a+0.12f*mat+0.17f*float_wool+0.084f*fibre);
        nap = 0.158f*float_wool+0.143f*fuzz+0.164f*fibre+0.072f*yarn+0.044f*mat;
        loft_h = 0.12f*float_wool+0.061f*fibre+0.058f*fuzz+0.021f*yarn;
        sheen = 0.068f*mat-0.14f*float_wool+0.06f*fuzz;
    } else if (r.pattern == 1 /* jacquard */) {
        float bud = loom_palm(u+0.5f,v,loft*0.071f,aa);
        float ribbon = 0.25f+0.181f*wave(v+0.25f);
        float ogee = loom_band(abs(s-ribbon)-0.037f,0.038f*loft,aa);
        float seed = loom_leaf(s,loom_center(v-0.5f),0.11f+0.14f*loft,0.279f);
        float border = loom_band(seed,0.045f*loft,aa);
        float sprout = smooth(aa,-aa,loom_leaf(s,loom_center(v-0.5f),0.056f,0.166f));
        mark = max(bud,max(ogee,max(border,sprout)));
        float shine = mix1(weft,warp,mark)*fade*r.micro;
        nap = 0.078f*shine+0.073f*wave(v+0.08f*b)*(0.5f-mark)+0.085f*fibre;
        loft_h = 0.109f*mark+0.028f*shine+0.03f*fibre;
        sheen = -0.165f*mark+0.093f*shine;
    } else if (r.pattern == 2 /* charmeuse */) {
        float slant = wave(u+v+0.36f*a+0.037f*b);
        float drift = loom_grain(x/f,y/f,k*2,3,r.seed+713);
        float knot = smooth(0.67f,1.0f,wave(3.0f*u+2.0f*v+0.07f*a))*smooth(0.57f,0.98f,weft)*fade;
        float shine = (warp*fade*(1.0f-knot)-0.32f*knot)*r.micro*(1.27f-loft);
        mark = sat(0.32f+0.23f*drift+0.063f*slant+0.23f*fibre+0.09f*shine);
        nap = 0.049f*drift+0.089f*shine+0.143f*fibre+0.058f*fuzz;
        loft_h = 0.028f*shine+0.024f*drift+0.028f*fibre-0.017f*knot;
        sheen = 0.088f*drift-0.14f*loft+0.094f*knot+0.08f*shine;
    } else if (r.pattern == 3 /* herringbone */) {
        float rib = wave(6.0f*s+5.0f*v+0.061f*b);
        float turn = smooth(-0.25f,0.25f,wave(u));
        float comb = smooth(-0.75f,0.73f,rib);
        mark = sat(0.21f+0.16f*turn+fade*(comb-0.3f)*(0.35f+loft));
        nap = 0.073f*yarn+0.19f*fibre+0.11f*fuzz;
        loft_h = 0.12f*mark+0.037f*yarn+0.049f*fibre;
        sheen = -0.119f*mark+0.076f*turn;
    } else if (r.pattern == 4 /* basket */) {
        float run = wave(u+0.25f);
        float pick = wave(v+0.25f);
        float turn = smooth(-0.21f,0.21f,run*pick);
        float span = mix1(abs(run),abs(pick),turn);
        float strands = mix1(wave(u*6.0f),wave(v*6.0f),turn)*r.micro*fade;
        float crown = smooth(0.0f,1.18f-loft,span);
        mark = sat(0.073f+0.59f*turn+0.17f*crown+0.16f*strands);
        nap = -0.33f*(1.0f-crown)+0.17f*strands+0.115f*fuzz;
        loft_h = 0.235f*(crown-0.52f)+0.06f*strands+0.038f*yarn;
        sheen = -0.111f*crown+0.11f*strands;
    } else if (r.pattern == 5 /* corduroy */) {
        float channel = smooth(loft+0.064f,0.0f,s);
        float pile = smooth(loft+0.058f,loft-0.103f,s);
        float plush = fibre+fuzz+micro;
        mark = sat(0.61f*channel+0.17f*pile+0.13f*plush);
        nap = -0.17f*(1.0f-pile)+0.15f*plush;
        loft_h = 0.18f*(channel-0.5f)+0.12f*(pile-0.5f)+0.057f*plush+0.018f*yarn;
        sheen = 0.11f*channel-0.073f*plush;
    } else if (r.pattern == 6 /* tartan */) {
        float across = loom_band(s,loft*0.47f,aa);
        float along = loom_band(t,loft*0.47f,aa);
        float fine1 = loom_band(abs(s-0.296f)-0.037f,0.018f,aa);
        float fine2 = loom_band(abs(t-0.296f)-0.037f,0.018f,aa);
        float cross = wave(7.0f*u+6.0f*v)*fade*r.micro;
        float plaid = mix1(across,along,0.5f+0.27f*cross);
        mark = sat(plaid*0.63f+0.31f*max(fine1,fine2)+0.26f*across*along);
        float line = max(loom_band(s,0.018f,aa),loom_band(t,0.018f,aa));
        nap = 0.29f*line+0.11f*cross+0.13f*yarn+0.12f*fibre;
        loft_h = 0.055f*cross+0.065f*yarn+0.051f*line+0.023f*fuzz;
        sheen = 0.076f*cross-0.12f*line;
    } else if (r.pattern == 7 /* matelasse */) {
        float arc = 0.011f*wave(4.0f*u);
        float left = abs(loom_center(u+v+arc));
        float right = abs(loom_center(u-v+arc));
        float edge = min(left,right);
        float pouf = smooth(0.0f,loft,edge);
        float seam = loom_band(edge-0.057f,0.018f,aa);
        float pearl = loom_band(len2(left,right)-0.54f,0.021f,aa)*smooth(0.22f,0.35f,edge);
        mark = sat(0.63f*seam+0.3f*pouf+0.34f*pearl);
        nap = -0.18f*(1.0f-pouf)+0.086f*yarn+0.085f*fibre;
        loft_h = 0.235f*(pouf-0.45f)+0.049f*seam-0.076f*pearl+0.023f*yarn;
        sheen = -0.11f*mark+0.04f*fuzz;
    } else if (r.pattern == 8 /* slub */) {
        float flax = loom_grain(x/f,y/f,k*2,k*9,r.seed+126);
        float linen = loom_grain(x/f,y/f,k*11,k*2,r.seed+179);
        float bulge = smooth(0.49f-loft*0.72f,0.56f,max(flax,linen));
        float cross = wave(5.0f*u+0.17f*linen)*wave(5.0f*v+0.21f*flax)*fade;
        mark = sat(0.18f+0.41f*bulge+0.23f*cross+0.13f*yarn+0.14f*linen);
        nap = 0.21f*cross+0.23f*fibre+0.21f*fuzz;
        loft_h = 0.123f*bulge+0.073f*cross+0.059f*yarn+0.043f*fuzz;
        sheen = 0.063f*cross-0.13f*bulge;
    } else {
        float drift = loom_grain(x/f,y/f,4,k*2,r.seed+191);
        float pile = smooth(-loft,loft,0.73f*b+drift+0.37f*a);
        float plush = 0.73f*fibre+0.75f*fuzz+micro;
        mark = sat(0.043f+0.43f*pile+0.12f*plush);
        nap = 0.14f*drift+0.33f*plush;
        loft_h = 0.067f*drift+0.043f*plush;
        sheen = 0.207f*pile+0.054f*plush-0.115f;
    }
    float3 dye = surfaceTint(base,accent,mark);
    p.mask = mark;
    p.col = loomMul(dye,1.0f+0.105f*a+0.049f*b+0.085f*micro+nap+0.19f*rubbed);
    p.h = 0.5f+0.025f*a+0.018f*b+0.016f*micro+loft_h-0.049f*rubbed;
    p.rough = r.roughness+0.057f*a+0.084f*micro+sheen-0.13f*rubbed;
}

// Relief drives both the polishing of the upper skin and pigment in low areas.
// Tooling, pebbling and ray skin share only their fine pores and wear model.
inline void loom_hide(constant Params &r, float x, float y, float a, float b, float micro, float3 base, float3 accent, float pitch, float aa, thread Surface &p) {
    int k = r.scale;
    float f = float(k);
    float u = x+0.033f*a+0.019f*b+0.009f*micro;
    float v = y+0.026f*b+0.021f*a;
    float s = abs(loom_center(u));
    float t = abs(loom_center(v));
    float pore = smooth(0.27f,0.02f,cell(u/f,v/f,k*9,r.seed+511).f1)*r.micro*smooth(11.0f,33.0f,pitch);
    Cell flex = cell((u+0.038f*micro)/f,(v+0.044f*micro)/f,k*3,r.seed+317);
    float wrinkle = smooth(0.15f,0.013f,flex.edge)*sat(0.39f+0.56f*a+0.41f*b+0.29f*micro);
    float pressure = 0.41f+0.81f*r.shape;
    float relief = 0.0f;
    float mark = 0.0f;
    float face = 0.0f;
    if (r.pattern == 0 /* tooled */) {
        float frame = abs(s+t-0.5f);
        float bevel = loom_band(frame,0.043f,aa);
        float cut = loom_band(frame-0.065f,0.016f,aa);
        float petal = loom_leaf(s-0.123f+0.48f*(t-0.126f),t-0.126f,0.041f,0.121f);
        float fleur = loom_band(petal,0.016f,aa);
        float bead = smooth(0.073f+aa,0.0f,len2(s,t));
        float outer = max(0.5f-s,0.5f-t);
        float inner = min(0.5f-s,0.5f-t);
        float rosette = loom_leaf(inner,outer-0.082f,0.043f,0.076f);
        float bud = smooth(aa,-aa,rosette);
        float stud = loom_band(len2(0.5f-s,0.5f-t),0.032f,aa);
        float edge = loom_band(len2(0.5f-s,0.5f-t)-0.172f,0.014f,aa);
        relief = 0.13f*bevel-0.12f*cut+0.084f*fleur+0.107f*bead+0.11f*bud-0.105f*edge+0.077f*stud;
        mark = sat(0.49f*bevel+0.35f*fleur+0.58f*bead+0.44f*bud+0.61f*stud);
        face = 0.13f+0.44f*b-0.39f*cut-0.46f*edge;
    } else if (r.pattern == 1 /* pebbled */) {
        Cell leather = cell((u+0.12f*b+0.059f*micro)/f,(v+0.171f*a)/f,k,r.seed+13);
        float pebble = smooth(0.0f,0.34f,leather.edge);
        float fold = smooth(0.18f,0.008f,leather.edge)*sat(0.65f+0.45f*a+0.36f*micro);
        relief = 0.065f*pebble-0.132f*fold+0.071f*b-0.077f*wrinkle;
        mark = sat(0.19f*pebble+0.23f*b+0.147f*micro);
        face = pebble*0.52f-0.61f*fold;
    } else if (r.pattern == 2 /* shagreen */) {
        Cell bead = cell((u+0.067f*a)/f,(v+0.068f*b)/f,k,r.seed+41);
        float pearl = smooth(0.05f,0.47f,bead.edge)*smooth(0.61f,0.0f,bead.f1);
        float wall = smooth(0.01f,0.18f,bead.edge);
        float dot = smooth(0.15f+aa,0.015f,bead.f1);
        relief = 0.15f*pearl+0.136f*(wall-0.52f)-0.046f*dot;
        mark = sat(0.54f*pearl+0.16f*wall+0.21f*dot+0.046f*b);
        face = 0.74f*pearl+0.42f*wall-0.37f;
    } else if (r.pattern == 3 /* quilted */) {
        float left = abs(loom_center(u+v));
        float right = abs(loom_center(u-v));
        float seam = min(left,right);
        float pad = smooth(0.015f,0.37f,seam);
        float filament = loom_band(seam-0.051f,0.016f,aa)*smooth(0.023f,0.279f,abs(loom_center(9.0f*u)));
        float button = smooth(0.107f+aa,0.017f,len2(left,right));
        relief = 0.244f*(pad-0.55f)+0.097f*filament+0.158f*button;
        mark = sat(0.75f*filament+0.95f*button+0.082f*pad);
        face = pad-0.53f;
    } else {
        float across = wave(u+v+0.25f);
        float along = wave(u-v+0.25f);
        float turn = smooth(-0.038f,0.038f,across*along);
        float ribbon = mix1(abs(across),abs(along),turn);
        float seam = smooth(0.24f,0.059f,ribbon);
        float score = loom_band(ribbon-0.47f,0.058f,aa*4.8f);
        relief = 0.156f*(ribbon-0.36f)-0.139f*seam-0.057f*score;
        mark = sat(0.59f*turn+0.11f*ribbon-0.08f*seam);
        face = 0.76f*ribbon-0.92f*seam-0.28f*score-0.31f;
    }
    float wear = r.wear*smooth(0.04f,0.58f,a+0.61f*b+0.43f*micro+0.56f*face)*sat(0.47f+0.87f*face);
    p.mask = mark;
    float3 dye = surfaceTint(base,accent,sat(mark+wear*0.77f));
    p.col = loomMul(dye,1.0f+0.16f*a+0.117f*b+0.21f*micro+0.32f*face-0.23f*wrinkle-0.16f*pore);
    p.h = 0.51f+0.046f*a+0.041f*b+0.057f*micro+pressure*relief-0.077f*wrinkle-0.069f*pore;
    p.rough += 0.097f*wrinkle+0.061f*pore-0.14f*face-0.12f*mark-0.16f*wear;
}

inline void libraryLoom(constant Params &r, float u, float v, float a, float b, float micro, float3 base, thread Surface &p) {
    float f = float(r.scale);
    float x = u*f;
    float y = v*f;
    float pitch = float(r.n)/f;
    float aa = min(0.24f,0.65f/pitch);
    if (r.generator == TFDamascus) {
        loom_steel(r,x,y,a,b,micro,base,r.accent,pitch,p);
    } else if (r.generator == TFMail) {
        loom_mail(r,x,y,a,b,micro,base,r.accent,aa,p);
    } else if (r.generator == TFEmbroidery) {
        loom_embroidery(r,x,y,a,b,micro,base,r.accent,pitch,aa,p);
    } else if (r.generator == TFLace) {
        loom_lace(r,x,y,a,b,micro,base,r.accent,pitch,aa,p);
    } else if (r.generator == TFTextile) {
        loom_cloth(r,x,y,a,b,micro,base,r.accent,pitch,aa,p);
    } else {
        loom_hide(r,x,y,a,b,micro,base,r.accent,pitch,aa,p);
    }
}
