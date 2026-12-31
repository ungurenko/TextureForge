"""Combat Director (recipe v4). Strict, host-independent authoring contracts."""
import math
import re

KINDS = "director action layers time world actor".split()
CLOCKS = "caster weapon target camera debris particles world actor".split()
LAYERS = "composer arena_fx arena_lights extras scenery".split()
BASIS = "actor strike arena camera".split()
WORLDS = "forge abyss dawn void bridge".split()
ACTORS = "double titan spirit".split()
DEFAULTS = {
    "director":dict(plans=[], framing="both", duration=1, offset=-.5),
    "action":dict(performer="caster", poseMode="add", curves=[], pivot=.5, scaleBone="",
                  blocking=[], basis="actor", blendIn=.09, blendOut=.12, duration=1, offset=-.5,
                  framing="both", plantFeet=False),
    "layers":dict(hide=[], framing="both"),
    "time":dict(channel="caster", remap=[], framing="both"),
    "world":dict(style="forge", framing="both", horizon=.34, span=13, speed=.35, detail=1,
                 blendIn=.16, blendOut=.22, **{"from":"origin"}),
    "actor":dict(style="spirit", performer="caster", blocking=[], basis="actor", pin="", falloff=0,
                 blendIn=.12, blendOut=.16, framing="field", **{"from":"origin"})
}
HELP = {
    "director":"Absolute shots. plans [{at,aim,other,mix,offset,eye,eyeFrom,basis,fov,roll,weight,cut,focus,fit}]. fit 0–1 protects the silhouette of a large target. XYZ in metres. Start at 0. Weight 0 hands back to host.",
    "action":"Animate caster, weapon or target. blocking [{at,move,turn,scale,bend}], optional scaleBone, plantFeet. MotionForge curves + poseMode add/replace. Replace writes absolute joint rotations.",
    "layers":"Suppress named stage layers, layer:<composer_id> or track:<id> during this window. Includes solo-safe extras control.",
    "time":"Warp one visual channel. remap [{at,value}] from (0,0) to (1,1), monotonic. Equal values hold. Pin contact on a crossing.",
    "world":"A temporary environment, e.g. forge, dawn, abyss, bridge or void. Tune span, speed, horizon, detail, blendIn, blendOut and color.",
    "actor":"A real animated mesh projection of caster or target. Use double, spirit or titan. Place pin (a source joint or socket, default root) at from + blocking in metres. Optional falloff radius masks distant parts. No battle slot.",
    "blockout":"Record the same performance with director, posing, cuts and reaction but without decorative effects.",
}
NAME = re.compile(r"[a-z][a-z0-9_]{0,62}")

def check(test, why):
    if not test: raise ValueError(why)

def num(v, lo, hi, name):
    check(type(v) in (float,int) and math.isfinite(v) and lo<=v<=hi, f"{name}: expected {lo} to {hi}")
    return v

def vec(v, limit, name):
    check(type(v)==list and len(v)==3, name+": expected [x,y,z]")
    for x in v: num(x,-limit,limit,name)

def keys(rows, minimum, limit, allow, name):
    check(type(rows)==list and minimum<=len(rows)<=limit, f"{name}: expected {minimum} to {limit} keys")
    prior=-1
    for row in rows:
        check(type(row)==dict and not set(row)-allow, name+": unknown key fields")
        at=num(row.get("at"),0,1,name+".at")
        check(at>prior and (prior>=0 or at==0),name+": start at zero and use increasing keys")
        prior=at

def validate(t, rig, hit, scene):
    kind, name=t["kind"], t["id"]
    check(t["scope"]=="single" or kind in ("action","actor") and t["performer"]=="target" and t["scope"]=="each",
          name+": choose a single subject or each recipient")
    check(t.get("framing") in ("portrait","both","field"),name+": invalid framing")
    if kind!="world": num(t["power"],0,1,name+".power")
    if kind in ("director","layers","time"):
        check(t["power"]==1 and not t["arrival"] and not t["stagger"],name+": global control must be at full weight")
    def anchor(v):
        check(isinstance(v,str) and (v in "origin cast eyes blade contact feet body center floor".split() or v.startswith("bone:")),
              name+": invalid stage anchor")
        if v.startswith("bone:"): scene.bone(v[5:],rig,name)
    if kind=="director":
        keys(t["plans"],1,32,{"at","aim","other","mix","eye","offset","eyeFrom","basis","fov","roll","weight","cut","focus","fit"},name)
        expanded=[]
        for p in t["plans"]:
            item=dict(aim="cast",focus="auto",fit=0,offset=[0,0,0],mix=0,other="contact",basis="actor",eyeFrom="",fov=34,roll=0,weight=1,cut=False)
            item.update(p)
            anchor(item["aim"]); anchor(item["other"])
            check(isinstance(item["eyeFrom"],str),name+": invalid eyeFrom")
            if item["eyeFrom"]: anchor(item["eyeFrom"])
            vec(item.get("eye"),45,name+".eye")
            if not item["eyeFrom"]: check(sum(x*x for x in item["eye"])>=.04,name+": lens too close")
            vec(item["offset"],12,name+".offset")
            for key,lo,hi in (("fit",0,1),("fov",12,88),("mix",0,1),("weight",0,1),("roll",-65,65)):
                num(item[key],lo,hi,name+"."+key)
            check(type(item["cut"])==bool and item["basis"] in BASIS,name+": invalid camera basis or cut")
            check(item["focus"] in ("auto","caster","target","pair"),name+": invalid subjects")
            expanded.append(item)
        t["plans"]=expanded
    if kind=="time":
        check(t["channel"] in CLOCKS and t["framing"]=="both",name+": unknown clock or framing")
        keys(t["remap"],2,32,{"at","value"},name)
        last=0
        for p in t["remap"]:
            val=num(p.get("value"),last,1,name+".value")
            last=val
        check(t["remap"][0]["value"]==0 and last==1 and t["remap"][-1]["at"]==1,name+": remap must span 0..1")
        pivot=(hit-t["start"])/t["duration"]
        if 1e-5<pivot<.99999:
            check(any(abs(p["at"]-pivot)<.00001 and abs(p["value"]-pivot)<.00001 for p in t["remap"]),
                  name+": pin contact with an identity key")
    if kind=="layers":
        names=t["hide"]
        check(type(names)==list and 0<len(names)<=64 and all(type(x)==str for x in names) and len(names)==len(set(names)),
              name+": list unique layers")
        for value in names:
            head,_,tail=value.partition(":")
            check(value in LAYERS or head in ("layer","track") and NAME.fullmatch(tail),name+": invalid layer "+value)
            if head=="layer" and rig and "composition_layers" in rig:
                check(tail in rig["composition_layers"],name+": unknown composition layer "+tail)
    if kind=="world":
        check(t["style"] in WORLDS,name+": unknown world")
        for key,lo,hi in (("blendIn",0,.5),("blendOut",0,.5),("span",4,60),("speed",-4,4),("horizon",-1,1),("detail",.1,2),("power",0,1)):
            num(t[key],lo,hi,name+"."+key)
    if kind not in ("actor","action"): return
    check(t["basis"] in BASIS and t["performer"] in ("caster","target","weapon"),name+": unknown performer or basis")
    if kind=="actor":
        check(t["style"] in ACTORS and t["performer"]!="weapon",name+": invalid projected actor")
        check(t["scope"]=="single",name+": one projection per actor track")
        check(isinstance(t["pin"],str),name+": invalid actor pin")
        if t["pin"]:
            anchor(t["pin"])
            check((t["pin"] in ("body","feet")) if t["performer"]=="target" else
                  t["pin"] in ("origin","cast","blade","eyes") or t["pin"].startswith("bone:"),
                  name+": pin must belong to the projected performer")
        num(t["falloff"],0,12,name+".falloff")
    if kind=="action":
        check(t["poseMode"] in ("add","replace") and type(t["plantFeet"])==bool,name+": invalid pose or foot lock")
        check(isinstance(t["scaleBone"],str),name+": invalid scaleBone")
        if t["scaleBone"]: scene.bone(t["scaleBone"],rig,name)
        check(t["performer"]!="target" or not (t["curves"] or t["scaleBone"] or t["plantFeet"]),
              name+": use bend and blocking for heterogeneous targets")
        check(t["performer"]!="weapon" or t["scaleBone"] or t["curves"],name+": specify a weapon joint")
        check(isinstance(t["curves"],list) and (t["curves"] or t["blocking"]),name+": supply curves or blocking")
        if t["curves"]: scene.validate(dict(t,kind="choreograph"),rig)
        check(t["poseMode"]=="add" or t["curves"],name+": replace needs keyed joints")
    for field in ("blendIn","blendOut"): num(t[field],0,.5,name+"."+field)
    keys(t["blocking"],0 if kind=="action" else 1,32,{"at","move","turn","scale","bend"},name)
    rows=[]
    for p in t["blocking"]:
        item=dict(move=[0,0,0],turn=[0,0,0],scale=1,bend=[0,0,0])
        item.update(p)
        vec(item["move"],12,name+".move")
        vec(item["turn"],360,name+".turn")
        vec(item["bend"],85,name+".bend")
        num(item["scale"],.3,9 if kind=="actor" else 3,name+".scale")
        check(item["bend"]==[0,0,0] or kind=="action" and t["performer"]=="target",name+": bend is for target torsos")
        rows.append(item)
    t["blocking"]=rows

def link(tracks, raw):
    for k,n in (("actor",4),("action",10),("world",3),("time",12),("layers",12)):
        check(sum(t["kind"]==k for t in tracks)<=n,f"At most {n} {k} tracks")
    check(sum(t["kind"] in ("director","shot","sequence") for t in tracks)<=1,"Use one camera controller")
    check(sum(t.get("guardHeight",0)>0 for t in tracks)<=1,"Use one guard surface per score")
    by_id={t["id"]:t for t in raw}
    for t in tracks:
        kind=t["kind"]
        if kind=="layers":
            for value in t["hide"]:
                if not value.startswith("track:"): continue
                key=value[6:]
                check(key in by_id and by_id[key].get("kind") not in ("layers","time","tempo","variant","force","director","sequence","shot"),
                      t["id"]+": hide an existing presentation track")
        if kind in ("layers","time","director"):
            check(not t.get("condition"),"Do not gate global controls on battle outcomes")
    for k in ("world","time"):
        rows=[t for t in tracks if t["kind"]==k]
        for j,t in enumerate(rows):
            for prior in rows[:j]:
                if k=="time" and t["channel"]!=prior["channel"]: continue
                if k=="world" and t["framing"]!=prior["framing"] and "both" not in (t["framing"],prior["framing"]): continue
                if {t["playback"],prior["playback"]}=={"fast","full"}: continue
                check(t["start"]>=prior["start"]+prior["duration"]-1e-6 or
                      prior["start"]>=t["start"]+t["duration"]-1e-6,t["id"]+": conflicting "+k+" window")
