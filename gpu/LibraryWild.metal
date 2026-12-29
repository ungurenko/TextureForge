// Keep in sync with library_wild.blood and pattern_registry.blood.
// Evaluate wrapped cells in lattice coordinates. Bark needs two distinct periods.
inline Cell wild_cell(float x,float y,int cols,int rows,uint s) {
    int i = int(floor(x)), j = int(floor(y));
    float a = frac(x), b = frac(y), d1 = 100.f, d2 = 100.f;
    uint best = 0;
    for (int oy=-2; oy<=2; ++oy) {
        uint row = lattice_wrap(j+oy,rows)*tfHY;
        for (int ox=-2; ox<=2; ++ox) {
            uint id = lattice_wrap(i+ox,cols)*tfHX+row;
            uint h = noise_mix(s^id);
            float dx = float(ox)+(.5f+(jitter(h)-.5f)*.86f)-a;
            float dy = float(oy)+(.5f+(jitter(h>>16)-.5f)*.86f)-b;
            float d = dx*dx+dy*dy;
            if (d<d1) { d2 = d1; d1 = d; best = id; }
            else d2 = min(d2,d);
        }
    }
    float f1 = sqrt(d1), f2 = sqrt(d2);
    return Cell{f1,f2,f2-f1,noise_mix((s^0x517cc1b7u)^best)};
}


// Local pigment coverage, linear albedo gain, signed relief and roughness offset.
// Interpolate whole samples at overlaps, so color, mask and relief stay aligned.
struct WildMark { float dye, gain, h, rough; };

inline WildMark wild_mark(float dye, float gain, float h, float rough) {
    return WildMark{dye,gain,h,rough};
}
inline WildMark wild_over(WildMark lo, WildMark hi, float t) {
    return wild_mark(mix1(lo.dye,hi.dye,t),mix1(lo.gain,hi.gain,t),mix1(lo.h,hi.h,t),mix1(lo.rough,hi.rough,t));
}
// Smooth periodic ridge with a unit period, using only float arithmetic.
inline float wild_wave(float x) {
    return 1.0f-2.0f*smooth(0.0f,0.5f,abs(frac(x)-0.5f));
}
inline float wild_line(float x, float width) {
    return smooth(width,0.0f,abs(frac(x+0.5f)-0.5f));
}
inline float wild_id(float x, float y, float nx, float ny, uint s) {
    auto col = frac((x+0.5f)/nx)*nx;
    auto row = frac((y+0.5f)/ny)*ny;
    return cell_hash01(uint(col)+512*uint(row),s);
}
inline float wild_grain(float u, float v, int nx, int ny, uint s) {
    return periodic_perlin2(u*float(nx),v*float(ny),nx,ny,s);
}

// The single flight feather is for an existing wing mesh. Its shaft follows
// u=0.5 without bending, letting the geometry supply the silhouette and curl.
inline WildMark wild_quill(constant Params & r, float u, float v, float a, float b, float micro) {
    auto x = frac(u)-0.5f;
    auto w = 2.0f*abs(x);
    auto side = x*(1.0f-w);
    auto phase = v+(0.068f+0.21f*r.shape)*w*(1.0f-0.38f*w)+0.045f*side+0.014f*a+0.002f*b;
    auto shaft = smooth(0.049f,0.006f,w);
    auto lip = smooth(0.026f,0.0f,abs(w-0.048f));
    auto bundle = wild_grain(u,phase,4,18,r.seed+114);
    auto strand = phase+0.0061f*bundle+0.0032f*wild_grain(u,phase,3,7,r.seed+155);
    auto fray = smooth(0.028f,0.48f,bundle+0.29f*r.wear)*smooth(0.062f,0.46f,w);
    auto brush = wild_grain(u,strand,3,92,r.seed+87);
    auto fibers = wild_grain(u,strand,5,178,r.seed+235)*smooth(230.0f,562.0f,float(r.n));
    auto barb = wild_wave(strand*44.0f+0.092f*brush+0.14f*micro);
    auto fine = wild_wave(strand*123.0f+0.14f*brush)*smooth(225.0f,530.0f,float(r.n));
    auto vane = (0.29f*barb+0.24f*fine+0.46f*bundle+0.68f*brush+0.67f*fibers)*r.micro*(1.0f-shaft);
    auto crack = fray*wild_line(strand*19.0f+0.032f*brush,0.091f)*(0.49f+0.73f*r.wear);
    auto slit = smooth(0.29f,0.74f,brush+0.19f*barb)*smooth(0.061f,0.57f,w)*r.wear;
    auto dye = 0.18f+0.59f*shaft+0.15f*side+0.19f*(1.0f-w)+0.13f*vane-0.18f*crack;
    auto gain = 0.99f+0.31f*vane-0.73f*crack-0.21f*lip-0.49f*slit;
    auto relief = 0.23f*shaft-0.09f*lip+0.127f*vane-0.19f*crack-0.07f*w-0.12f*slit;
    return wild_mark(dye,gain,relief,0.06f*crack-0.06f*shaft+0.11f*slit);
}

// Short plumes drift in loose, overlapping tufts. The two independent
// fiber directions follow a low-frequency curl instead of a row lattice.
inline WildMark wild_down(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = r.scale;
    auto f = float(k);
    auto wind = wild_grain(u,v,k,3,r.seed+670);
    auto bend = (0.18f+0.39f*r.shape)*wind+0.136f*a;
    auto x = u+bend/f;
    auto y = v+0.092f*a/f;
    auto axis = wild_grain(x,y,k,k*2,r.seed+824);
    auto tuft = wild_grain(x,y,k*3,k*2,r.seed+321);
    auto curl = 0.095f*wild_wave(v*f+0.49f*axis);
    auto hair = wild_grain(x+curl/f,y,k*12,k*2,r.seed+673);
    auto fluff = wild_grain(x-0.57f*curl/f,y,k*9,k*3,r.seed+275);
    auto filaments = mix1(hair,fluff,smooth(-0.49f,0.42f,axis))*r.micro*smooth(11.0f,29.0f,float(r.n)/f);
    auto gap = smooth(0.18f,0.7f,axis-0.38f*tuft+0.17f*micro+0.19f*b)*r.wear;
    auto dye = 0.47f+0.24f*tuft+0.45f*filaments-0.38f*gap;
    return wild_mark(dye,0.914f+0.095f*tuft+0.21f*filaments-0.49f*gap,0.11f*filaments+0.13f*tuft-0.14f*gap,0.06f*tuft+0.082f*gap);
}

inline WildMark wild_feather(constant Params & r, float u, float v, float a, float b, float micro) {
    if (r.pattern == 0 && r.scale == 1) return wild_quill(r,u,v,a,b,micro);
    auto slender = r.pattern == 0 || r.pattern == 2 || r.pattern == 3;
    if (r.pattern == 4) return wild_down(r,u,v,a,b,micro);
    auto k = float(r.scale);
    auto pitch = (slender) ? 0.17f : 0.34f;
    auto rows = 2.0f*max(1.0f,floor(k*pitch+0.5f));
    auto drift = (r.pattern == 1) ? 0.22f : 0.13f;
    auto x = u*k+0.19f+drift*a+0.14f*wild_wave(v+0.17f);
    auto y = v*rows+0.34f+0.037f*a;
    auto detail = r.micro*smooth(12.0f,52.0f,float(r.n)/rows);
    auto result = wild_mark(0.08f,0.28f,-0.26f,0.14f);
    for (int j=0; j<2; ++j) {
        auto cy = floor(y)-float(j);
        auto t = y-cy;
        auto cx = x+frac(cy*0.5f);
        auto id = wild_id(floor(cx),cy,k,rows,r.seed+77);
        auto dx = 2.0f*frac(cx)-1.0f;
        auto shift = (1.0f-sq(dx))*(id-0.5f)*(0.38f-0.14f*t);
        auto w = abs(dx+shift);
        auto fan = (0.096f+0.24f*r.shape)*w+0.115f*sq(w);
        auto phase = t-fan+id*0.64f+0.026f*a+0.031f*dx;
        auto wisps = wild_wave(8.0f*phase+0.27f*id+0.084f*b);
        auto barb = wild_wave(phase*24.0f+0.073f*wisps+0.091f*micro);
        auto barbs = (0.61f*barb+0.48f*wisps+0.15f*micro)*detail;
        auto notch = smooth(0.58f,0.96f,w)*smooth(0.33f,0.87f,wisps+0.45f*b);
        auto gaps = r.wear*(0.39f+0.66f*notch)*wild_line(phase*7.0f+0.14f*b,0.19f);
        auto tip = (slender) ? 0.41f*w+0.19f*sq(w) : 0.42f*sq(w);
        auto edge = 1.67f+0.19f*(id-0.5f)-t-tip+0.037f*barbs-0.055f*gaps;
        auto side = 1.0f-w-0.28f*gaps;
        auto border = min(side,edge);
        auto mixWidth = 0.081f;
        auto cover = smooth(0.0f,mixWidth,border)*smooth(0.0f,0.23f,t);
        auto shaft = smooth(0.082f-0.03f*t,0.0f,w);
        auto glint = smooth(0.105f,0.0f,abs(border-0.084f));
        auto tuft = 0.12f*id+0.135f*t+0.12f*(1.0f-w);
        auto dye = tuft+0.39f*shaft+0.09f*glint;
        auto gain = 0.69f+0.19f*id+0.14f*t+0.065f*dx;
        if (r.pattern == 1) {
            dye = 0.14f+0.16f*id+0.51f*smooth(0.42f,0.11f,edge)+0.12f*shaft;
        } else if (r.pattern == 2) {
            auto stripe = wild_wave(3.12f*(phase-id*0.55f)+0.051f*barbs+0.061f*a);
            dye = 0.038f+0.71f*smooth(-0.2f,0.48f,stripe)+0.13f*shaft;
        } else if (r.pattern == 3) {
            auto eye = len2(w*1.27f,(t-1.11f)*2.91f)+0.036f*barbs+0.031f*id;
            auto band = smooth(0.155f,0.04f,abs(eye-0.82f));
            dye = 0.041f+0.61f*band+0.87f*smooth(0.65f,0.49f,eye)-0.82f*smooth(0.43f,0.27f,eye);
            gain *= 0.65f+0.39f*smooth(0.29f,0.52f,eye)+0.16f*shaft;
        }
        auto grain = barbs*(1.0f-shaft);
        auto lip = smooth(0.155f,0.0f,border);
        auto relief = -0.084f+0.12f*t-0.088f*sq(w)+0.112f*shaft-0.09f*lip+0.067f*grain-0.12f*gaps;
        auto top = wild_mark(dye+0.067f*grain,gain+0.23f*grain-0.38f*lip-0.36f*gaps,relief,0.072f*lip+0.044f*w-0.041f*shaft);
        result = wild_over(result,top,cover);
    }
    return result;
}

// Plates can be irregular (carapace), paired wing cases, articulated bands,
// tessellated shields or a field of hard spikes with collars at their bases.
inline WildMark wild_chitin(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = r.scale;
    auto f = float(k);
    auto x = u*f+0.19f+0.14f*a;
    auto y = v*f+0.37f+0.084f*b;
    auto hard = 0.045f+0.102f*r.shape;
    auto scuff = r.wear*smooth(0.06f,0.51f,a+0.37f*b+0.57f*micro);
    if (r.pattern == 0 || r.pattern == 4) {
        auto c = cell((x+0.024f*micro)/f,(y+0.015f*micro)/f,k,r.seed+82);
        auto id = cell_hash01(c.cell_id,r.seed);
        auto d = c.edge;
        auto wall = smooth(0.0f,hard*1.6f,d);
        auto rim = smooth(hard,0.0f,abs(d-hard*1.22f));
        auto grit = wild_grain(u,v,k*6,k*5,r.seed+11)*r.micro;
        if (r.pattern == 4) {
            auto spike = smooth(0.28f+0.31f*r.shape,0.0f,c.f1);
            auto collar = smooth(0.081f,0.0f,abs(c.f1-0.18f-0.23f*r.shape));
            auto raised = wall*(0.14f+0.16f*id+0.43f*spike+0.114f*collar);
            auto dye = 0.095f*rim+0.78f*spike+0.21f*collar+0.27f*scuff;
            return wild_mark(dye,0.48f+0.57f*wall+0.16f*grit,raised-0.24f,0.09f-0.19f*spike+0.07f*scuff);
        }
        auto crack = smooth(hard*0.68f,0.0f,d);
        auto amber = crack*sat(0.41f+1.23f*a+0.96f*b+0.37f*grit);
        auto facet = sq(sat(1.0f-c.f1))+0.24f*grit+0.29f*b;
        auto chips = scuff*rim;
        auto fracture = smooth(0.051f,0.0f,abs(b+0.26f*grit+0.21f*a))*smooth(0.32f,0.036f,d)*wall;
        auto flake = smooth(0.08f,0.35f,grit+0.071f*b)*wall*r.wear;
        auto plate = wall*(0.22f+0.108f*id+0.139f*facet+0.059f*rim-0.17f*chips+0.068f*grit-0.087f*fracture-0.13f*flake);
        auto dye = 0.94f*amber+0.024f*rim+0.18f*chips+0.057f*fracture+0.068f*flake;
        auto gain = 0.49f+wall*(0.33f+0.36f*id)+0.39f*facet+0.12f*rim+0.23f*grit-0.36f*fracture;
        return wild_mark(dye,gain,plate-0.23f,0.12f-0.17f*wall+0.077f*grit+0.21f*chips);
    }
    if (r.pattern == 1) {
        auto w = abs(frac(x+0.066f*wild_wave(v))-0.5f)*2.0f;
        auto mid = smooth(hard,0.0f,w);
        auto side = smooth(0.78f,1.0f,w);
        auto arc = w+0.042f*wild_wave(2.0f*v)*w*(1.0f-w);
        auto flutes = wild_line(arc*6.0f+0.032f*b,0.31f);
        auto pit = flutes*wild_line(y*5.0f+0.41f*arc+0.16f*a,0.35f)*r.micro;
        auto dome = 0.5f+0.5f*wild_wave(w);
        auto dye = 0.07f+0.67f*dome+0.24f*scuff-0.25f*pit;
        auto relief = 0.21f*dome-0.21f*mid-0.13f*side-0.062f*pit-0.036f*flutes;
        return wild_mark(dye,1.03f-0.6f*mid-0.51f*side-0.38f*pit-0.094f*flutes,relief,0.11f*pit-0.064f*dome);
    }
    if (r.pattern == 3) {
        auto bend = abs(wild_wave(u*2.0f+0.055f*a));
        auto band = y+(0.13f+0.43f*r.shape)*bend;
        auto ramp = frac(band);
        auto cavity = wild_line(band,hard*1.43f);
        auto lip = wild_line(band+0.115f,0.091f);
        auto crests = 0.5f+0.5f*wild_wave(x*2.0f);
        auto dye = 0.047f+0.19f*crests+0.36f*lip+0.09f*wild_wave(band)+scuff*lip;
        auto raised = 0.177f*ramp*(1.0f-cavity)+0.06f*crests+0.084f*lip-0.19f*cavity;
        return wild_mark(dye,0.91f+0.13f*crests-0.58f*cavity,raised-0.079f,0.08f*cavity-0.06f*lip);
    }
    // A continuous diamond lattice built from two offset, bevelled shields.
    auto dx = 2.0f*abs(frac(x)-0.5f);
    auto dy = 2.0f*abs(frac(y)-0.5f);
    auto rev = dx+dy > 1.0f;
    auto w = (rev) ? 1.0f-dx : dx;
    auto h = (rev) ? 1.0f-dy : dy;
    auto d = 1.0f-w-h-0.17f*sq(w-h);
    auto plate = smooth(0.0f,hard*1.35f,d);
    auto keel = smooth(0.31f,0.0f,w)*plate;
    auto bevel = smooth(0.15f,0.0f,abs(d-0.18f))*plate;
    auto dye = 0.11f*plate+0.57f*keel+0.15f*bevel+0.41f*scuff;
    return wild_mark(dye,0.27f+0.71f*plate+0.14f*bevel,0.23f*plate+0.19f*keel+0.082f*bevel-0.21f,0.1f-0.18f*plate+0.14f*scuff);
}

inline WildMark wild_horn(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = r.scale;
    auto f = float(k);
    auto x = u*f+0.32f*a;
    auto y = v*f+0.27f+0.25f*a;
    auto grain = wild_grain(u+0.178f*a/f,v,k*6,k,r.seed+333);
    auto fibre = wild_grain(u+0.32f*a/f,v,k*14,k*2,r.seed+441)*r.micro;
    auto split = smooth(0.24f,0.77f,grain+0.33f*fibre)*r.wear;
    auto thickness = 0.049f+0.12f*r.shape;
    if (r.pattern == 0) {
        auto t = y+0.14f*wild_wave(u*3.0f)+0.071f*b+0.017f*grain+0.009f*micro;
        auto ring = wild_line(t,thickness);
        auto lip = wild_line(t-0.125f,0.16f);
        auto flute = wild_line(t*3.0f+0.074f*b,0.34f)*r.micro;
        auto age = smooth(-0.2f,0.63f,a+0.35f*grain);
        auto dye = 0.039f+0.41f*ring+0.19f*flute+0.26f*age+0.39f*split+0.061f*grain;
        auto lift = 0.083f*wild_wave(t)-0.11f*ring+0.089f*lip-0.051f*flute+0.049f*fibre;
        return wild_mark(dye,0.98f+0.13f*lip-0.16f*ring+0.19f*fibre+0.082f*grain,lift-0.15f*split,0.15f*ring-0.049f*lip+0.06f*age);
    }
    if (r.pattern == 1) {
        auto marks = wild_wave(x+0.13f*b+0.079f*grain);
        auto stria = wild_line(4.0f*x+0.34f*grain+0.07f*fibre,0.16f+0.22f*r.shape);
        auto stain = smooth(0.59f,-0.43f,a+0.26f*grain);
        auto dye = 0.039f+0.44f*stain+0.12f*marks+0.19f*stria+0.15f*fibre;
        auto lift = 0.044f*marks+0.047f*grain+0.036f*fibre-0.063f*stria-0.17f*split;
        return wild_mark(dye,0.99f-0.49f*split+0.12f*fibre,lift,0.14f*split+0.071f*stria);
    }
    if (r.pattern == 2) {
        auto z = frac(2.0f*u+0.071f*a+0.16f)-0.5f;
        auto keel = smooth(0.083f,0.0f,abs(z));
        auto w = 2.0f*abs(z);
        auto band = y+(0.39f+0.71f*r.shape)*w+0.13f*sq(w)+0.032f*grain;
        auto groove = wild_line(band,thickness);
        auto edge = wild_line(band+0.14f,0.11f);
        auto cut = smooth(0.89f,1.0f,w);
        auto ridge = frac(band)*(1.0f-groove);
        auto steps = wild_line(band*4.0f+0.19f*b,0.34f)*r.micro;
        auto dye = 0.038f+0.41f*edge+0.19f*keel+0.16f*ridge+0.53f*split*edge+0.067f*steps;
        auto relief = 0.21f*ridge+0.054f*edge-0.13f*groove+0.11f*keel-0.17f*cut+0.061f*steps;
        return wild_mark(dye,0.98f-0.42f*groove-0.52f*cut+0.19f*grain,relief-0.089f+0.033f*fibre,0.097f*cut-0.084f*edge);
    }
    auto spiral = x+v*2.0f+0.25f*wild_wave(v);
    auto flank = wild_wave(spiral);
    auto groove = wild_line(spiral,thickness*1.55f);
    auto ribs = wild_line(spiral*7.0f+0.57f*flank+0.13f*grain,0.27f)*r.micro;
    auto dye = 0.34f+0.23f*flank+0.23f*ribs+0.086f*fibre;
    return wild_mark(dye,1.0f-0.59f*groove-0.41f*split,0.13f*flank-0.11f*groove+0.064f*ribs-0.15f*split,0.11f*groove-0.03f*flank);
}

inline WildMark wild_bone(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = r.scale;
    auto f = float(k);
    auto x = u*f+0.26f+0.32f*a;
    auto y = v*f+0.19f+0.18f*b;
    auto patina = smooth(0.13f,0.61f,0.35f*b-a+0.51f*micro)*r.wear;
    if (r.pattern == 0 || r.pattern == 1) {
        auto grain = wild_grain(x/f,v,k*6,k,r.seed+44);
        auto pores = wild_grain(u+0.067f*a/f,v,k*5,k*2,r.seed+12);
        auto channel = smooth(0.26f,0.71f,pores+0.28f*micro);
        if (r.pattern == 0) {
            auto band = x+v+0.21f*wild_wave(v*3.0f)+0.13f*b+0.023f*grain;
            auto layer = wild_line(band,0.057f+0.21f*r.shape);
            auto ribbon = wild_line(band*4.0f+0.15f*grain,0.24f)*r.micro;
            auto bevel = wild_line(band-0.18f,0.16f);
            auto dye = 0.079f+0.34f*layer+0.096f*ribbon+0.17f*channel+0.3f*patina;
            auto lift = 0.046f*wild_wave(band)-0.115f*layer+0.054f*bevel-0.039f*ribbon-0.06f*channel;
            return wild_mark(dye,0.96f+0.11f*bevel-0.22f*channel+0.11f*grain,lift,0.092f*layer+0.054f*channel);
        }
        auto pit = smooth(0.58f-0.49f*r.shape,0.84f-0.26f*r.shape,pores+0.18f*b);
        auto wall = smooth(0.48f,0.0f,abs(pores-0.23f));
        auto fibre = wild_line(3.0f*x+0.21f*grain,0.27f)*r.micro;
        auto dye = 0.051f+0.46f*pit+0.25f*patina+0.09f*fibre+0.034f*grain;
        auto lift = 0.039f*grain-0.18f*pit+0.031f*wall-0.028f*fibre;
        return wild_mark(dye,0.99f-0.48f*pit+0.073f*wall,lift,0.13f*pit+0.049f*fibre);
    }
    auto c = cell((x+0.26f*b+0.061f*micro)/f,(y+0.19f*a+0.034f*micro)/f,k,r.seed+196);
    if (r.pattern == 2) {
        auto bars = smooth(0.17f+0.42f*r.shape,0.019f,c.edge);
        auto bridge = smooth(0.32f,0.69f,c.f1+0.13f*b);
        auto walls = sat(bars+bridge);
        auto well = smooth(0.47f,0.042f,c.f1)*(1.0f-walls);
        auto dye = 0.72f-0.65f*walls+0.27f*patina;
        return wild_mark(dye,0.68f+0.32f*walls-0.36f*well,0.32f*walls-0.23f*well-0.13f,0.13f-0.094f*walls);
    }
    auto ring = c.f1+0.018f*micro;
    auto envelope = smooth(0.0f,0.2f,c.edge);
    auto canal = smooth(0.09f+0.18f*r.shape,0.025f,ring)*envelope;
    auto lamina = wild_line(6.0f*ring,0.34f)*envelope;
    auto split = smooth(0.087f,0.0f,c.edge)*smooth(0.02f,0.32f,b);
    auto dye = 0.19f+0.37f*lamina+0.69f*canal+0.49f*split+0.31f*patina;
    return wild_mark(dye,0.93f-0.49f*canal-0.27f*split,0.089f*lamina-0.17f*canal-0.093f*split,0.12f*split-0.081f*lamina);
}

// A scallop radiates from its hinge. For fish scales only the exposed
// crescent is ridged. Even row counts preserve the stagger at both edges.
inline WildMark wild_fan(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = float(r.scale);
    auto shell = r.pattern == 1;
    auto pitch = (shell) ? 0.47f : 0.81f;
    auto rows = 2.0f*max(1.0f,floor(k*pitch+0.5f));
    auto x = u*k+0.28f+0.11f*a;
    auto y = v*rows+0.21f+0.069f*b;
    auto detail = r.micro*smooth(7.0f,23.0f,float(r.n)/k);
    auto result = wild_mark(0.05f,0.35f,-0.23f,0.16f);
    for (int j=0; j<2; ++j) {
        auto cy = floor(y)-float(j);
        auto t = y-cy;
        auto dx = x+frac(cy*0.5f);
        auto id = wild_id(floor(dx),cy,k,rows,r.seed+43);
        auto w = 2.0f*frac(dx)-1.0f;
        auto radius = t+(0.27f+0.45f*r.shape)*sq(w);
        auto fan = 0.5f+0.5f*wild_wave(0.5f+w*5.38f/(t+0.29f));
        auto contour = (shell) ? 0.14f+0.061f*fan : 0.0f;
        auto tip = 1.53f+0.17f*(id-0.5f)+contour-radius;
        auto width = (shell) ? 0.61f+0.39f*smooth(0.0f,0.85f,t) : 1.0f;
        auto border = min(tip,width-abs(w));
        auto cover = smooth(0.0f,0.083f,border)*smooth(0.0f,0.37f,t);
        auto lip = smooth(0.133f,0.0f,abs(border-0.15f));
        auto trim = smooth(0.17f,0.0f,border);
        auto etch = wild_line(radius*9.0f+0.27f*b+0.16f*micro,0.36f)*detail;
        auto wear = r.wear*smooth(0.031f,0.52f,micro-0.43f*b)*lip;
        auto dye = 0.091f+0.28f*id+0.42f*lip+0.1f*t+0.11f*etch;
        auto lift = 0.15f*t-0.079f*sq(w)-0.11f*trim+0.076f*lip-0.024f*etch;
        auto gain = 0.67f+0.28f*t-0.41f*trim+0.13f*id-0.41f*wear;
        if (shell) {
            dye = 0.13f+0.31f*fan+0.13f*id+0.19f*lip+0.11f*etch;
            lift += 0.172f*fan-0.071f;
            gain += 0.27f*fan-0.171f;
        } else {
            auto crescent = wild_line(tip*3.0f+0.05f*b,0.21f)*smooth(0.74f,0.22f,tip);
            lift += 0.042f*crescent;
            dye += 0.23f*crescent+0.078f*wild_wave(w);
        }
        auto top = wild_mark(dye,gain,lift-0.12f-0.08f*wear,0.077f*trim+0.13f*wear-0.074f*lip);
        result = wild_over(result,top,cover);
    }
    return result;
}

inline WildMark wild_shell(constant Params & r, float u, float v, float a, float b, float micro) {
    if (r.pattern == 2 || r.pattern == 1) return wild_fan(r,u,v,a,b,micro);
    auto k = r.scale;
    auto f = float(k);
    auto current = wild_grain(u,v,k,k*3,r.seed+97);
    auto sea = fb(u+0.24f*b/f,v+0.38f*a/f,k,r.seed+714);
    auto growth = v*f+0.32f+0.84f*a+0.34f*sea+0.13f*current;
    auto etch = wild_line(4.0f*growth+0.13f*micro,0.27f)*r.micro;
    auto scratch = smooth(0.28f,0.68f,micro+0.36f*b+0.18f*a)*r.wear;
    if (r.pattern == 0) {
        auto ripple = wild_wave(growth);
        auto blush = smooth(-0.49f,0.61f,sea+0.72f*a+0.23f*ripple);
        auto line = wild_line(growth,0.079f+0.18f*r.shape);
        auto dye = 0.067f+0.62f*blush+0.25f*line+0.143f*etch;
        auto relief = 0.059f*ripple+0.053f*line-0.038f*etch-0.151f*scratch;
        return wild_mark(dye,0.96f+0.16f*sea+0.102f*line-0.123f*etch,relief,0.037f*ripple-0.061f*line+0.18f*scratch);
    }
    if (r.pattern == 3) {
        auto curve = 2.14f*sea+0.84f*a+0.19f*current+u+v;
        auto ribbon = wild_wave(curve);
        auto band = wild_line(curve,0.11f+0.21f*r.shape);
        auto filament = wild_line(curve*3.0f+0.23f*sea,0.23f)*r.micro;
        auto dye = 0.38f+0.34f*ribbon+0.071f*sea+0.21f*filament;
        auto relief = 0.031f*ribbon+0.042f*filament-0.067f*band-0.21f*scratch;
        return wild_mark(dye,1.09f-0.58f*band+0.23f*filament,relief,0.086f*band-0.031f*ribbon);
    }
    auto shell = growth+0.24f*wild_wave(u*2.0f)+0.053f*micro;
    auto lip = wild_line(shell-0.15f,0.18f+0.19f*r.shape);
    auto split = wild_line(shell+0.079f,0.182f);
    auto ridges = smooth(-0.39f,0.24f,sea+0.27f*current);
    auto dye = 0.047f+0.16f*etch+0.34f*ridges+0.27f*lip+0.13f*sea;
    auto relief = 0.123f*lip-0.13f*split+0.068f*etch+0.14f*sea-0.21f*scratch;
    return wild_mark(dye,0.87f-0.45f*split+0.24f*lip,relief,0.14f*split-0.073f*lip);
}

// Midrib, branching secondary veins and a finer, irregular reticulum.
inline WildMark wild_leaf(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = r.scale;
    auto f = float(k);
    auto x = u*f+0.32f+0.31f*a+0.12f*wild_wave(v);
    auto y = v*f+0.17f+0.079f*a;
    auto w = 2.0f*abs(frac(x)-0.5f);
    auto stem = smooth(0.054f+0.078f*r.shape,0.0f,w);
    auto margin = smooth(0.88f,1.0f,w);
    auto arc = y-(0.114f+0.34f*r.shape)*w+0.071f*sq(w);
    auto veins = wild_line(5.0f*arc+0.06f*b,0.169f)*(1.0f-0.44f*w);
    auto stain = r.wear*smooth(0.17f,0.61f,0.52f*b-a+0.41f*micro);
    if (r.pattern == 2) {
        auto local = arc*4.0f+0.16f*b+0.077f*micro;
        auto rib = wild_line(local,0.112f);
        auto bend = abs(frac(local+0.5f)-0.5f);
        auto leaf = smooth(0.089f,0.0f,bend-0.28f+0.49f*sq(w)+0.064f*b)*smooth(0.98f,0.81f,w);
        auto lines = wild_wave(w*9.0f-bend*2.0f+0.21f*a)*r.micro;
        auto blade = sat(leaf+stem);
        auto dye = 0.051f+0.71f*stem+leaf*(0.19f+0.31f*rib+0.27f*w)+0.26f*stain;
        auto relief = 0.19f*blade+0.075f*rib*leaf+0.117f*stem+0.031f*lines*leaf;
        return wild_mark(dye,0.29f+0.68f*blade+0.18f*lines*leaf,relief-0.16f,0.14f-0.19f*blade);
    }
    if (r.pattern == 1) {
        auto pleat = (y-w*(0.33f+0.52f*r.shape))*3.0f;
        auto fold = wild_wave(pleat);
        auto cut = wild_line(pleat,0.156f)*smooth(0.12f,0.84f,w);
        auto strands = wild_line(pleat*5.0f+0.16f*b,0.28f)*r.micro;
        auto dye = 0.24f+0.21f*fold+0.091f*strands+0.42f*stem+0.32f*stain;
        auto relief = 0.12f*fold+0.042f*strands+0.15f*stem-0.127f*cut-0.09f*margin;
        return wild_mark(dye,0.93f-0.49f*cut+0.16f*w,relief,0.12f*cut-0.042f*fold);
    }
    // Keep the lattice coordinates in cell units to avoid division drift at high scales.
    auto network = wild_cell((x+0.09f*b)*6.0f,(arc+0.039f*b)*6.0f,k*6,k*6,r.seed+610);
    auto net = smooth(0.16f+0.13f*r.shape,0.0f,network.edge);
    if (r.pattern == 3) {
        auto ribs = sat(stem+veins+0.74f*net);
        auto dye = 0.026f+0.85f*ribs*(1.0f-0.61f*stain);
        // Primary veins sit above the paper-thin network that survives drying.
        auto relief = 0.057f*ribs+0.073f*veins+0.155f*stem-0.058f-0.13f*stain;
        return wild_mark(dye,0.68f+0.38f*ribs,relief,0.071f-0.16f*ribs);
    }
    auto dye = 0.11f+0.54f*stem+0.29f*veins+0.13f*net*r.micro+0.084f*w+0.41f*stain;
    auto relief = 0.18f*stem+0.092f*veins+0.054f*net*r.micro-0.097f*margin-0.069f*stain;
    return wild_mark(dye,0.99f-0.26f*margin+0.067f*net,relief-0.057f,0.09f*margin-0.054f*veins+0.113f*stain);
}

inline WildMark wild_bark(constant Params & r, float u, float v, float a, float b, float micro) {
    auto k = r.scale;
    auto f = float(k);
    auto bend = wild_grain(u,v,k,3,r.seed+341);
    auto x = u*f+0.34f+0.48f*a+0.26f*bend+0.043f*b;
    auto y = v*f+0.22f+0.31f*a;
    auto stria = wild_grain(x/f,v,k*6,k,r.seed+87)*r.micro;
    auto decay = smooth(0.081f,0.46f,b-0.42f*a+0.29f*micro)*r.wear;
    auto width = 0.084f+0.19f*r.shape;
    if (r.pattern == 1) {
        auto marks = wild_grain(u,v+0.18f*a/f,k,k*8,r.seed+165);
        auto flecks = smooth(0.57f-0.33f*r.shape,0.71f,marks+0.27f*b+0.13f*micro);
        auto tears = wild_line(y*2.0f+0.13f*b,width)*smooth(0.07f,0.48f,bend+0.17f*a);
        auto curl = wild_line(y*2.0f+0.13f*b-0.159f,width)*smooth(0.07f,0.48f,bend+0.17f*a);
        auto dye = 0.026f+0.91f*flecks+0.42f*tears+0.39f*decay+0.059f*marks;
        auto lift = 0.067f*curl-0.098f*tears-0.127f*flecks+0.035f*marks;
        return wild_mark(dye,0.97f-0.38f*flecks+0.126f*curl,lift,0.12f*flecks-0.031f*curl);
    }
    if (r.pattern == 3) {
        auto strand = wild_line(x+0.097f*stria,width);
        auto fibres = wild_line(3.0f*x+0.31f*bend+0.13f*stria,0.26f);
        auto dye = 0.21f+0.16f*stria+0.199f*fibres+0.31f*decay+0.12f*bend;
        auto relief = 0.082f*bend-0.18f*strand-0.072f*fibres+0.064f*stria;
        return wild_mark(dye,1.04f-0.52f*strand+0.14f*stria-0.22f*fibres,relief,0.083f*strand-0.059f*fibres);
    }
    auto warped = x+0.052f*micro;
    auto vertical = (r.pattern == 0) ? (k+2)/3 : (k+1)/2;
    auto stretch = float(vertical);
    auto lat = v*stretch+0.096f*b+0.16f*a+0.25f;
    auto c = wild_cell(warped,lat,k,vertical,r.seed+740);
    auto wall = smooth(0.0f,width,c.edge);
    auto id = cell_hash01(c.cell_id,r.seed+3)*wall;
    if (r.pattern == 0) {
        auto split = wild_line(1.74f*bend+0.079f*micro,width*0.41f)*smooth(-0.15f,0.43f,b);
        auto dye = 0.021f+0.32f*wall+0.17f*id+0.12f*stria+0.33f*decay;
        auto relief = 0.27f*wall+0.13f*id-0.17f*split+0.058f*stria-0.12f*decay;
        return wild_mark(dye,0.39f+0.47f*wall+0.18f*id-0.21f*split+0.23f*stria,relief-0.23f,0.13f-0.16f*wall);
    }
    auto plate = smooth(0.0f,0.17f,c.edge+0.027f*stria);
    auto curl = wild_line(c.edge*2.0f-0.37f,0.29f)*plate;
    auto scales = wild_line(c.f1*4.0f+0.15f*b,width)*plate;
    auto dye = 0.063f+0.36f*id+0.13f*curl+0.16f*scales+0.21f*decay;
    auto relief = 0.26f*wall+0.079f*id+0.091f*curl-0.038f*scales+0.032f*stria;
    return wild_mark(dye,0.34f+0.63f*plate+0.24f*curl+0.17f*stria,relief-0.24f,0.19f-0.17f*wall);
}

inline void libraryWild(constant Params &r, float u, float v, float a, float b, float micro, float3 base, thread Surface &p) {
    WildMark m;
    switch (r.generator) {
        case TFFeather: m = wild_feather(r,u,v,a,b,micro); break;
        case TFChitin: m = wild_chitin(r,u,v,a,b,micro); break;
        case TFHorn: m = wild_horn(r,u,v,a,b,micro); break;
        case TFBone: m = wild_bone(r,u,v,a,b,micro); break;
        case TFShell: m = wild_shell(r,u,v,a,b,micro); break;
        case TFLeaf: m = wild_leaf(r,u,v,a,b,micro); break;
        default: m = wild_bark(r,u,v,a,b,micro); break;
    }
    float erosion = r.wear*smooth(0.11f,0.56f,a+0.38f*b+0.48f*micro);
    float grain = 0.16f*a+0.064f*b+0.103f*micro;
    p.mask = sat(m.dye);
    p.col = surfaceTint(base,r.accent,p.mask)*clamp(m.gain+grain-0.071f*erosion,0.12f,1.52f);
    p.h = 0.5f+m.h+0.046f*a+0.025f*b+0.027f*micro-0.074f*erosion;
    p.rough += m.rough+0.081f*erosion;
}
