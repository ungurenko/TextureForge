// One branch survives preprocessing. Each response can adjust the substrate
// before URP lighting and add a directional lobe, transmission or emission.
#if defined(_TF_SKIN)
    // Local wrap and back-scattering approximation, not a screen-space blur.
    float scatter = TF_SAMPLE(_SubsurfaceMap, uv).r;
    float wrap = saturate((ndl + .44) / 1.44) - saturate(ndl);
    float through = saturate(1 - thickness) * saturate(-ndl);
    #if defined(_TF_HIGH)
        through *= .65 + 1.8 * pow(saturate(dot(view, -key.direction)), 4);
    #endif
    s.smoothness *= 1 - .12 * scatter * amount;
    accent = base.rgb * half3(1,.41,.25) * irradiance * scatter * (wrap + .84 * through);
#elif defined(_TF_EYE)
    s.albedo *= 1 + .21 * motif * amount;
    s.smoothness = lerp(s.smoothness, .83, amount);
    s.clearCoatMask = .6 * amount;
    s.clearCoatSmoothness = .93;
    accent = direct * (.25 * motif * pow(ndh, 36)) * base.rgb;
#elif defined(_TF_HAIR)
    // Longitudinal highlight along each strand, with a second tinted lobe
    // displaced by the varying strand mask at full quality.
    float strand = dot(weft, h) + (.5 - motif) * .16;
    float lobe = pow(saturate(1 - strand * strand), 55);
    accent = direct * (.18 * lobe * anisotropy);
    #if defined(_TF_HIGH)
        float second = pow(saturate(1 - TFSquare(strand + .19)), 28);
        accent += direct * sqrt(base.rgb) * (.55 * second * anisotropy);
    #endif
#elif defined(_TF_FUR)
    // Short fibres on cards: light from behind and a view-dependent second
    // density sample suggest depth without shells or extra geometry.
    float loft = saturate(.55 + 3 * (relief - .5));
    #if defined(_TF_HIGH)
        float2 lift = depth * (viewTS.xy + float2(.11, .38)) * (.54 + loft);
        float top = TF_SAMPLE(_BaseMap, uv + lift).a;
        float middle = TF_SAMPLE(_BaseMap, uv + lift * .47).a;
        float cover = top + middle * (1 - top);
        s.albedo *= lerp(1, .53 + .77 * cover, amount);
        loft *= .55 + .72 * top;
    #endif
    float fuzz = (.22 + rim * rim) * (.6 + .4 * motif + .32 * loft);
    s.smoothness *= 1 - .8 * amount;
    accent = sqrt(base.rgb) * fuzz * (.88 * ambient + irradiance * (.35 + .65 * saturate(-ndl)));
#elif defined(_TF_SILK)
    float across = dot(h, weft);
    float along = dot(h, warp);
    float satin = exp2(-80 * across * across - 7 * along * along);
    #if defined(_TF_HIGH)
        satin += .32 * motif * exp2(-72 * along * along - 9 * across * across);
    #endif
    half3 thread = lerp(sqrt(base.rgb), half3(.88,.9,1), .2 + .33 * rim);
    accent = thread * anisotropy * (direct * (.48 * satin) + (direct + ambient) * (.21 * rim));
    s.smoothness *= 1 - .12 * amount;
#elif defined(_TF_VELVET)
    float pile = saturate(.65 + 4 * (relief - .5));
    float sheen = pow(rim, 1.8) * (.64 + .65 * pile);
    #if defined(_TF_HIGH)
        sheen += .55 * pow(saturate(1 - ndh * ndh), 1.9) * pile;
    #endif
    s.smoothness *= 1 - .67 * amount;
    s.albedo *= 1 - .31 * amount;
    accent = sqrt(base.rgb) * sheen * (ambient + irradiance * saturate(.32 + ndl));
#elif defined(_TF_LEATHER)
    float polish = saturate(1 - 2.5 * TF_SAMPLE(_CavityMap, uv).r);
    s.clearCoatMask = (.17 + .3 * motif) * polish * amount;
    s.clearCoatSmoothness = .54;
    float broad = pow(ndh, 10 + 16 * s.smoothness);
    accent = direct * (.064 * broad * polish) + (ambient + direct) * (.049 * rim * rim);
#elif defined(_TF_METAL)
    float grain = saturate(.15 + anisotropy * 1.7);
    float streak = exp2(-8 * TFSquare(dot(h, weft)) - 210 * TFSquare(dot(h, warp)));
    #if defined(_TF_HIGH)
        // Bend the specular frame toward the brush axis for elongated probe reflections.
        float3 brushed = SafeNormalize(view - warp * dot(view, warp));
        inputData.normalWS = normalize(lerp(n, brushed, grain * .46 * amount));
    #endif
    s.clearCoatMask = amount * (.15 + .7 * motif);
    s.clearCoatSmoothness = .75;
    s.smoothness = saturate(s.smoothness + motif * .12 * amount);
    accent = direct * lerp(.04, base.rgb, s.metallic) * (grain * streak * (1.35 + motif));
#elif defined(_TF_GEMSTONE)
    // A refracted inner facet layer. The surface reflection stays stationary
    // relative to the exterior normals when the camera moves.
    float cut = motif;
    #if !defined(_TF_LOW)
        float3 ray = refract(-viewTS, float3(0,0,1), 1.0 / 1.65);
        cut = TF_SAMPLE(_MaskMap, uv + ray.xy * depth * (1 + relief)).r;
    #endif
    float facet = floor(saturate(cut) * 13) / 13;
    float flash = pow(saturate(cos(23 * facet + 7 * dot(view, warp) + 4 * ndl)), 6);
    s.albedo *= lerp(1, .55 + 2.3 * facet, amount);
    s.smoothness = lerp(s.smoothness, .86, amount);
    s.clearCoatMask = .45 * amount;
    s.clearCoatSmoothness = .94;
    accent = sqrt(base.rgb) * (ambient + direct) * (.08 + .69 * flash) * (.4 + relief);
#elif defined(_TF_CRYSTAL)
    s.alpha = base.a * lerp(1, saturate(.09 + .24 * thickness + .44 * rim * rim + .27 * motif), amount);
    s.smoothness = lerp(s.smoothness, .87, amount);
    s.emission *= 1 - .75 * amount;
    s.clearCoatMask = .4 * amount;
    s.clearCoatSmoothness = .9;
    accent = (ambient + direct) * sqrt(base.rgb) * (.95 * rim * rim + .28 * motif);
#elif defined(_TF_IRIDESCENT)
    float phase = .21 + .86 * rim + .33 * (relief - .5) + .13 * motif;
    half3 film = TFSpectrum(phase);
    s.albedo *= lerp(1, .61 + .9 * film, amount);
    accent = film * (direct + ambient) * (.03 + .18 * rim + .12 * pow(ndh, 18));
#elif defined(_TF_ICE)
    float fracture = motif;
    #if !defined(_TF_LOW)
        fracture = max(motif, .7 * TF_SAMPLE(_MaskMap, uv - viewTS.xy * depth * thickness).r);
    #endif
    float haze = saturate(.18 + .44 * thickness + .32 * fracture);
    s.albedo = lerp(s.albedo, half3(.31,.53,.74), .26 * haze * amount);
    s.smoothness = lerp(s.smoothness, .81 - .17 * haze, amount);
    accent = half3(.5,.83,1) * (ambient + irradiance * saturate(.24 - ndl)) * (.39 * fracture + .13 * rim);
#elif defined(_TF_LAVA)
    float heat = smoothstep(.18,.92,motif);
    float ember = .84 + .16 * sin(2 * time + dot(uv,float2(14,9)));
    #if defined(_TF_HIGH)
        ember *= .9 + .1 * sin(23 * motif - time * 3);
    #endif
    accent = (s.emission + half3(.76,.19,.021) * heat) * (heat * ember * 1.65);
    s.smoothness *= 1 - .5 * heat * amount;
#elif defined(_TF_ORGANIC)
    float wet = saturate(.38 + .54 * motif + .12 * thickness);
    s.smoothness = lerp(s.smoothness, .86, wet * amount);
    s.clearCoatMask = wet * amount;
    s.clearCoatSmoothness = .9;
    accent = wet * (.13 * direct * pow(ndh, 48) + ambient * rim * rim * .29);
    accent += base.rgb * irradiance * (.27 * saturate(-ndl) * (1 - thickness));
#elif defined(_TF_MAGIC)
    float pulse = .68 + .32 * cos(time * 2.2 + 5 * motif);
    #if defined(_TF_HIGH)
        pulse *= .82 + .18 * sin(18 * length(frac(uv) - .5) - 2.6 * time);
    #endif
    accent = (s.emission + half3(.08,.27,.54) * motif) * (pulse * (1.3 + .8 * rim));
#elif defined(_TF_HOLOGRAPHIC)
    float bands = uv.y * 68 + time * .85;
    float scan = .5 + .5 * cos(6.2831853 * bands) * saturate(1 - fwidth(bands));
    half3 spectrum = TFSpectrum(.47 + .58 * rim + .12 * uv.y - .055 * time);
    s.albedo *= 1 - .82 * amount;
    s.alpha = base.a * lerp(1, saturate(.23 + .32 * scan + .42 * rim + .34 * motif), amount);
    accent = spectrum * (.22 + .4 * scan + .65 * rim + .39 * motif);
#elif defined(_TF_ETHEREAL)
    float drift = .75 + .25 * sin(time * 1.4 + uv.y * 9 + thickness * 6);
    float veil = saturate(.21 + .64 * rim + .23 * thickness) * drift;
    s.alpha = base.a * lerp(1, veil, amount);
    accent = half3(.44,.77,1) * sqrt(base.rgb) * (.12 + .89 * rim * rim) * drift;
#endif
