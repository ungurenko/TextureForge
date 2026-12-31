"""Combat Studio 1.0 scene controls. Pure validation, offline motion and take review."""
import base64
import csv
import functools
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
KINDS = "choreograph contact force secondary environment surface sequence atmosphere stylize audio variant".split()
STYLES = {
    "contact": "reach plant strike brace lift pull kneel glance",
    "force": "gravity shock vortex pressure rise wind repel",
    "environment": "dust ash stones bubbles plumes sparks flames chains cloth leaves rain leviathan feather slabs rosette eruption corona spatter",
    "surface": "scorch lava frost storm water void light earth steam",
    "atmosphere": "air furnace deep dawn foundry storm frost",
    "stylize": "impact smear echo speed trail rim dissolve stretch fissure sunder ward heat temper",
    "audio": "cue mix"
}
STYLES = {k:v.split() for k,v in STYLES.items()}
OUTCOMES = "normal critical absorbed broken resisted lethal last revive single_revive group_revive awakened base burning ignited feed missed blocked healed defense_down".split()
LENS = dict(orbit=0,pitch=0,bank=0,push=0,zoom=0,look=0,kick=0,focus=0,blur=0)
DEFAULTS = {
    "choreograph": dict(curves=[],pivot=.5,offset=-.54,duration=1.08),
    "contact": dict(style="brace",height=0,root="",mid="",tip="",reach=.25,offset=0,duration=.5),
    "force": dict(style="shock",height=0,radius=5,speed=9,decay=1.5,axis=[0,1,0],offset=0,duration=.9,**{"from":"floor"}),
    "secondary": dict(bones=[],lag=.05,damping=4,frequency=2.2,swing=8,axis=[0,0,1]),
    "environment": dict(framing="field",style="dust",radius=3,count=18,height=1.7,width=.06,**{"from":"center"}),
    "surface": dict(style="scorch",radius=2.2,persist=1.4,depth=.12,offset=0,duration=.95,**{"from":"floor"}),
    "sequence": dict(shots=[],offset=-.6,duration=1.2),
    "atmosphere": dict(framing="both",style="air",exposure=0,saturation=1,fog=.2,glow=.2,shafts=.2,shadow=.25,tint=.15,**{"from":"center"}),
    "stylize": dict(framing="field",style="speed",radius=1.4,width=.08,count=9,offset=0,duration=.35),
    "audio": dict(style="cue",pan=0,pitch=1,spatial=.65,reverb=0,cutoff=22000,bass=0,
                  ambience=1,effects=1,music=1,voice=1,offset=0,duration=.2),
    "variant": dict(condition="critical",include=[],invert=False,minimum=1)
}
BONE = re.compile(r"[A-Za-z0-9._-]{1,80}")
GATE = re.compile(r"[a-z][a-z0-9_]{0,62}")

def require(ok, message):
    if not ok:
        raise ValueError(message)

def number(v,lo,hi,label):
    require(type(v) in (float,int) and math.isfinite(v) and lo<=v<=hi, f"{label} must be in [{lo}, {hi}]")
    return v

def bone(name, rig, label):
    require(isinstance(name,str) and BONE.fullmatch(name) and (not rig or name in rig["bones"]),
            label+": unknown joint "+str(name))

def vector(v,limit,label,unit=False):
    require(isinstance(v,list) and len(v)==3,label+": expected xyz array")
    for x in v: number(x,-limit,limit,label)
    if unit: require(sum(x*x for x in v)>.0001,label+": zero axis")

def checkpoints(items,lo,hi,label):
    require(isinstance(items,list) and lo<=len(items)<=hi, f"{label}: expected {lo}–{hi} items")
    require(all(isinstance(x,dict) for x in items),label+": expected objects")

def validate(t, rig):
    k, name = t["kind"], t["id"]
    def limit(key,a,b):
        return number(t[key],a,b,name+"."+key)
    if "framing" in t:
        require(t["framing"] in ("field","portrait","both"),name+": invalid staging")
        if t["framing"]=="portrait":
            require(t["scope"]=="single" and t["from"] not in ("center","feet","body","contact","floor") and not t["arrival"],
                    name+": anchor a portrait to the actor")
    if k in STYLES: require(t["style"] in STYLES[k], name+": unknown style")
    if k in ("force","choreograph","secondary","sequence","atmosphere","variant"):
        require(t["scope"]=="single",name+": only one source per track")
    if k in ("force","environment","surface","stylize"):
        limit("radius",.02,22)
    if k=="force":
        vector(t["axis"],10,name,True)
        limit("speed",.1,100)
        limit("decay",.1,6)
    if k=="choreograph":
        limit("duration",.4,5)
        limit("pivot",.3,.7)
        limit("power",0,1.35)
        checkpoints(t["curves"],1,32,name)
        names=set()
        for c in t["curves"]:
            require(set(c)=={"bone","keys"},name+": expected bone, keys")
            bone(c["bone"],rig,name)
            require(c["bone"] not in names,name+": duplicate joint")
            names.add(c["bone"])
            checkpoints(c["keys"],1,24,name)
            last=0
            for key in c["keys"]:
                require("at" in key and ({"move","turn"} & set(key)) and set(key)<={"at","turn","move"},name+": key needs at and turn or move")
                at=number(key["at"],.001,.999,name)
                require(at>last,name+": keys must be increasing")
                last=at
                if "turn" in key: vector(key["turn"],145,name)
                if "move" in key: vector(key["move"],.85,name)
    elif k=="contact":
        limit("reach",0,2)
        limit("power",0,1)
        if t["style"] in ("plant","reach"):
            for key in ("root","mid","tip"): bone(t[key],rig,name)
            require(len({t["root"],t["mid"],t["tip"]})==3 and t["scope"]=="single",name+": one three-joint chain required")
            if rig and "parents" in rig:
                def below(child,ancestor):
                    for _ in rig["bones"]:
                        child=rig["parents"].get(child)
                        if not child: return False
                        if child==ancestor: return True
                    return False
                require(below(t["tip"],t["mid"]) and below(t["mid"],t["root"]),
                        name+": the tip must descend from the middle joint and the middle from the root")
        elif t["style"]=="glance":
            bone(t["tip"],rig,name)
        elif t["tip"]:
            bone(t["tip"],rig,name)
    elif k=="secondary":
        require(type(t["bones"]) is list and 1<=len(t["bones"])<=48,name+": list the moving joints")
        for value in t["bones"]: bone(value,rig,name)
        require(len(set(t["bones"]))==len(t["bones"]),name+": duplicate joint")
        vector(t["axis"],10,name,True)
        limit("frequency",.1,12)
        limit("lag",0,.45)
        limit("swing",0,45)
        limit("damping",.1,18)
    elif k=="surface":
        limit("persist",0,12)
        limit("depth",0,.65)
    elif k=="sequence":
        checkpoints(t["shots"],1,12,name)
        last=-1
        for s in t["shots"]:
            require(set(s)<=(set(LENS)|{"at","from","height","cut","transition"}),name+": unknown shot fields")
            at=number(s.get("at"),0,1,name)
            require(at>last and (last>=0 or at==0),name+": sequence starts at 0 and increases")
            last=at
            anchor=s.get("from",t["from"])
            require(type(anchor) is str and (anchor in "cast eyes blade contact origin center feet floor body".split() or anchor.startswith("bone:")),name+": invalid shot anchor")
            if anchor.startswith("bone:"): bone(anchor[5:],rig,name)
            require(type(s.get("cut",False)) is bool,name+": invalid cut flag")
            require(s.get("transition","blend") in ("blend","veil","flash","wing","smoke"),name+": invalid transition")
            for key,lo,hi in (("orbit",-44,44),("pitch",-23,23),("bank",-8,8),("push",-4,4),
                              ("zoom",-16,16),("look",0,1),("kick",0,.44),("focus",0,40),("blur",0,1),("height",-4,8)):
                number(s.get(key,0),lo,hi,name+"."+key)
        limit("power",0,1)
    elif k=="atmosphere":
        limit("exposure",-2.5,2)
        limit("saturation",0,2)
        for key in ("fog","glow","shafts","shadow","tint"): limit(key,0,1)
        limit("power",0,1)
    elif k=="stylize":
        if t["style"]=="impact":
            limit("duration",.015,.1)
            require(t["scope"]=="single" and not t["arrival"] and t["framing"]!="portrait",name+": impact is one full-frame accent")
        if t["style"] in ("echo","smear","trail"):
            require(t["scope"]=="single",name+": only one weapon or body per history")
        if t["style"]=="smear": limit("count",1,9)
        if t["style"]=="echo": limit("count",1,4)
        limit("power",0,2)
    elif k=="audio":
        limit("pitch",.45,2)
        limit("pan",-1,1)
        for key in ("spatial","reverb","bass"): limit(key,0,1)
        limit("cutoff",200,22000)
        for key in ("effects","voice","ambience","music"): limit(key,0,1.25)
        if t["style"]=="mix":
            require(t["clip"]=="" and t["scope"]=="single",name+": mix has no clip and affects the entire scene")
        else:
            require(type(t["clip"]) is str and GATE.fullmatch(t["clip"]) and (not rig or t["clip"] in rig["sounds"]),name+": unknown sound")
        limit("power",0,1.5)
    elif k=="variant":
        require(t["condition"] in OUTCOMES,name+": unknown outcome")
        require(type(t["invert"]) is bool and type(t["minimum"]) is int and 1<=t["minimum"]<=32,name+": invalid gate")
        refs=t["include"]
        require(type(refs) is list and 1<=len(refs)<=48 and all(isinstance(s,str) and GATE.fullmatch(s) for s in refs) and len(set(refs))==len(refs),
                name+": list unique cue IDs")

def link(tracks,raw,hit):
    by_id={t["id"]:t for t in tracks}
    gates=set()
    for t in tracks:
        if t["kind"]=="variant":
            selected=[]
            for key in t["include"]:
                require(key in raw,t["id"]+": unknown track "+key)
                if key not in by_id: continue
                target=by_id[key]
                require(target["kind"] not in ("tempo","variant","force","sequence","shot"),t["id"]+": gate applies to presentation cues only")
                require(key not in gates,t["id"]+": cue already gated")
                if t["condition"] not in ("base","awakened","burning"):
                    require(target["start"]>=hit-.000001,t["id"]+": outcomes are available only from contact")
                gates.add(key)
                target["condition"]=t["condition"]
                target["invert"]=t["invert"]
                target["minimum"]=t["minimum"]
                selected.append(key)
            t["include"]=selected
    for kind,cap in (("choreograph",3),("secondary",8),("force",8),("surface",8),("atmosphere",4),("environment",12)):
        require(sum(t["kind"]==kind for t in tracks)<=cap,f"At most {cap} {kind} tracks")
    require(sum(t["kind"] in ("shot","sequence") for t in tracks)<=1,"Use one shot or a sequence")
    require(sum(t["kind"]=="audio" and t["style"]=="mix" for t in tracks)<=1,"Use one audio mix")
    require(sum(t["kind"]=="stylize" and t["style"]=="impact" for t in tracks)<=1,"Use one impact flash")
    require(sum(t["kind"]=="stylize" and t["style"] in ("smear","trail","echo") for t in tracks)<=4,"Too many pose histories")
    require(any(t["kind"]!="variant" for t in tracks),"Empty presentation")


def motion_binary():
    explicit=os.environ.get("TF_MOTIONFORGE")
    if explicit: return Path(explicit).expanduser().resolve()
    for path in (ROOT/"bin/motionforge",ROOT.parent/"MotionForge/bin/motionforge",
                 Path(shutil.which("motionforge") or "/nonexistent")):
        if path.is_file(): return path
    raise ValueError("Set TF_MOTIONFORGE to the MotionForge 0.2 executable for keyed choreography")

def bake_motion(t):
    # These are parent-local DELTAS on a neutral skeleton. The actual character
    # retains its source pose, proportions, grip and foot locks in the host.
    def xyz(a): return dict(x=-a[0],y=a[2],z=a[1])
    zero=xyz([0,0,0])
    bones=[]
    curves=[]
    for j,c in enumerate(t["curves"]):
        bones.append(dict(name=c["bone"],parent=-1 if j==0 else 0,offset=zero,rotation=dict(zero,w=1)))
        keys=[dict(phase=p["at"],degrees=xyz(p.get("turn",[0]*3)),offset=xyz(p.get("move",[0]*3))) for p in c["keys"]]
        curves.append(dict(bone=c["bone"],keys=keys))
    attack=dict(name="motion",kind="keyed",duration=t["duration"],contact=t["pivot"],power=1,
                aim=False,target=zero,curves=curves)
    job=dict(version=1,fps=60,bones=bones,marker=dict(bone=bones[-1]["name"],tip=zero),attacks=[attack])
    exe=motion_binary()
    require(exe.is_file(),"MotionForge executable missing")
    return _motion(str(exe),exe.stat().st_mtime_ns,json.dumps(job,separators=(",",":"),allow_nan=False))

@functools.lru_cache(maxsize=24)
def _motion(exe,revision,source):
    with tempfile.TemporaryDirectory(prefix="tf-gesture-") as tmp:
        tmp=Path(tmp)
        job=json.loads(source)
        (tmp/"combat.json").write_text(source.replace('{"bone":','\n{"bone":').replace('{"phase":','\n  {"phase":')+'\n')
        def run(*args):
            p=subprocess.run([exe,*args],text=True,capture_output=True,timeout=45)
            require(p.returncode==0,"MotionForge: "+(p.stdout+p.stderr)[-560:])
            return json.loads(p.stdout)
        plan=run("combat-plan",tmp)
        require(plan["status"]=="ready","MotionForge plan rejected")
        output=tmp/"take"
        result=run("combat",tmp,output,plan["input_sha256"])
        data=(output/"rig.bytes").read_bytes()
        header=struct.unpack_from("<4siii",data)
        require(header==(b"MFR2",60,len(job["bones"]),1) and hashlib.sha256(data).hexdigest()==result["output_sha256"],
                "Unexpected MotionForge clip")
        take=result["attacks"][0]
        require(result["status"]=="ok" and take["passed"] and 1<=take["contact_frame"]<take["frames"]-1,"MotionForge motion rejected")
        return base64.b64encode(data).decode("ascii"),take["contact_frame"]

def measure(path, report, score, *, solo=False, fast=False):
    """Report observable defects. A frame budget or a heuristic is not an art score."""
    with (path/"combat.tsv").open() as f:
        rows=[r for r in csv.DictReader(f,delimiter="\t") if r["ability"]==score["id"]]
    require(rows,"Empty combat take")
    hit=report["hit_frame"]
    alerts=[]
    def alert(kind,frames):
        if frames: alerts.append(dict(check=kind,frames=sorted(set(frames))[:48],count=len(set(frames))))
    alert("off_screen",report["outside_frames"])
    alert("overlapping_targets",report["possible_overlap_frames"])
    fields={}
    for col,name,cap in (("foot_cm","planted_foot_drift",2.0),("miss_cm","contact_error",6.0),
                          ("mask","target_occlusion",.65),("pose_step","joint_discontinuity",35.0)):
        if col not in rows[0]: continue
        observed=[(int(r["frame"]),float(r[col])) for r in rows if r.get(col) and float(r[col])>=0]
        if not observed: continue
        fields[col]=round(max(v for _,v in observed),3)
        alert(name,[f for f,v in observed if v>cap])
    if "backdrop_m" in rows[0]:
        margins=[(int(r["frame"]),float(r["backdrop_m"])) for r in rows if float(r["backdrop_m"])!=-100]
        if margins:
            fields["backdrop_m"]=round(min(v for _,v in margins),3)
            alert("portrait_clipping",[f for f,v in margins if v<=0])
    expected=[]
    with (path/"cues.tsv").open() as f:
        cues=list(csv.DictReader(f,delimiter="\t"))
    for t in score["tracks"]:
        if solo or t["kind"] not in ("sound","audio") or not t.get("clip") or t.get("condition") or t["scope"]!="single": continue
        if abs(t["start"]-score["hit"])>1e-5 or t.get("playback") == ("full" if fast else "fast"): continue
        if t.get("framing")=="portrait": continue
        if any(m["kind"]=="layers" and m.get("framing")!="portrait" and
               m.get("playback")!=("full" if fast else "fast") and "track:"+t["id"] in m["hide"] and
               m["start"]<=score["hit"]<m["start"]+m["duration"] for m in score["tracks"]): continue
        actual=[int(c["frame"]) for c in cues if c.get("clip")==t["clip"]]
        gap=min((abs(x-hit) for x in actual),default=None)
        expected.append(dict(clip=t["clip"],at=hit,actual=actual,gap=gap))
        if gap is None or gap>1: alert("audio_contact:"+t["clip"],[hit])
    meta=[int(x) for x in (path/"capture.tsv").read_text().split()]
    require(len(meta)==6 and 0<meta[2]<=240 and 0<=hit<meta[3],"Invalid capture timing")
    fps=meta[2]
    sample=subprocess.run([shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg","-v","error","-nostdin",
                           "-i",str(path/"movie.mp4"),"-an","-vf","scale=96:54:flags=area,format=gray",
                           "-f","rawvideo","pipe:1"],capture_output=True,check=True,timeout=60)
    length=96*54
    require(len(sample.stdout)==length*meta[3],"Movie and telemetry lengths differ")
    clip=[]
    for i in range(0,len(sample.stdout),length):
        values=sample.stdout[i:i+length]
        clip.append(sum(v>248 for v in values)/length)
    alert("highlight_clipping",[k for k,x in enumerate(clip) if x>.18])
    return dict(ability=score["id"],fps=fps,hit_frame=hit,metrics=fields,cues=expected,outcomes=report.get("outcomes",[]),
                peak_white_percent=round(max(clip)*100,2),alerts=alerts,
                review_frames=sorted(set([hit,*[f for item in alerts for f in item["frames"][:2]]])),
                checks_not_observed=[k for k in ("foot_cm","miss_cm","mask","pose_step") if k not in fields],
                note="Frame and cue checks use projected anchors, measured constraints and scheduling, not perceived quality or DSP latency. Inspect the movie.")
