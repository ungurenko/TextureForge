"""Combat Studio. JSON in, portable Unity scores out. No game code in recipes."""
from __future__ import annotations

import argparse
import copy
import csv
import functools
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import uuid

# The MCP entry point can be a symbolic link under the asset host.
import importlib.util
_scene_spec = importlib.util.spec_from_file_location("textureforge_scene", Path(__file__).resolve().with_name("textureforge_scene.py"))
scene = importlib.util.module_from_spec(_scene_spec)
_scene_spec.loader.exec_module(scene)

_direction_spec = importlib.util.spec_from_file_location("textureforge_direction", Path(__file__).resolve().with_name("textureforge_direction.py"))
direction = importlib.util.module_from_spec(_direction_spec)
_direction_spec.loader.exec_module(direction)
_review_spec = importlib.util.spec_from_file_location("textureforge_review",Path(__file__).resolve().with_name("textureforge_review.py"))
capture_review = importlib.util.module_from_spec(_review_spec)
_review_spec.loader.exec_module(capture_review)

GEOMETRY = "stream link seal crown shards plume fracture nova blades fan vortex crater".split()
KINDS = GEOMETRY+"light camera sound pose reaction shot tempo distort shatter".split()
KINDS+=scene.KINDS+direction.KINDS
EXTRA = {
    "tempo":dict(freeze=.06,rate=.35,offset=0,duration=.24),
    "shot":dict(orbit=0,pitch=0,bank=0,push=0,zoom=0,look=0,kick=0),
    "distort":dict(style="shock",pixels=12,aspect=1,width=.15,mobile=False),
    "shatter":dict(form="plate",style="obsidian",split=0,burst=3,lift=4,gravity=22,spin=8,
                   bounce=.32,hollow=.52,gap=.026,height=0,radius=1.35,width=.09,count=20,offset=0,duration=.9),
    "fan":dict(count=11),
    "crater":dict(count=14),
    "vortex":dict(count=7)
}
EXTRA.update(scene.DEFAULTS)
EXTRA.update(direction.DEFAULTS)
STYLES = {"distort":["shock","heat","vortex","prism"],"shatter":["obsidian","basalt","iron","pearl","gold"]}
FORMS = ["plate","halo","shell"]
PATHS = "line arc spiral seek bolt".split()
SOCKETS = "origin cast eyes blade contact floor center feet body".split()
SCOPES = ["single", "each", "chain"]
EASING = ["linear", "smooth", "snap", "in"]
ID = re.compile(r"[a-z][a-z0-9_]{0,62}")
BONE = re.compile(r"bone:[A-Za-z0-9._-]{1,80}")
DEFAULT = dict(kind="stream", event="hit", offset=-.4, duration=.4, to="body",
               scope="single", path="arc", color="#FFE6A5", clip="", ease="linear",
               width=.08, radius=.4, height=.65, turns=1, power=1, peak=.55,
               count=1, seed=7, stagger=0, arrival=False, mobile=True, **{"from":"cast"})
ROOT = Path(__file__).resolve().parents[2]


def require(test, message):
    if not test:
        raise ValueError(message)


def unique(items):
    result = {}
    for key, value in items:
        require(key not in result, "Duplicate key "+key)
        result[key] = value
    return result


def read(path):
    path = Path(path)
    require(path.is_file() and path.stat().st_size <= 1048576, "Expected a JSON file up to 1 MiB")
    return json.loads(path.read_bytes(), object_pairs_hook=unique)


def dump(value):
    return json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False)+"\n"


def ident(value):
    require(isinstance(value,str) and ID.fullmatch(value), f"Invalid ID {value!r}")
    return value


def scalar(value, low, high, name):
    require(type(value) in (float,int) and math.isfinite(value) and low<=value<=high,
            f"{name} must be in [{low}, {high}]")
    return value


def physics_python():
    specific=os.environ.get("TF_PHYSIKA_PYTHON")
    if specific:
        return Path(specific).expanduser()
    local=Path.home()/"AI/game-assets-mcp/.physika-env/bin/python"
    return local if local.is_file() else Path(sys.executable)


@functools.lru_cache(maxsize=32)
def baked_fracture(arguments):
    exe=physics_python()
    worker=Path(__file__).resolve().with_name("textureforge_fracture.py")
    require(exe.is_file(),"Set TF_PHYSIKA_PYTHON to the Python interpreter with Physika and NumPy")
    run=subprocess.run([str(exe),"-B",str(worker)],input=arguments,text=True,capture_output=True,timeout=60)
    if run.returncode:
        raise ValueError("Rigid body bake failed. Check TF_PHYSIKA_PYTHON, Physika and NumPy. "+run.stderr[-480:])
    data=run.stdout.strip()
    require(100<len(data)<=300000 and re.fullmatch(r"[a-zA-Z0-9+/]+={0,2}",data),"Invalid physics clip")
    return data


def physics_clip(t):
    fields=(*EXTRA["shatter"],"seed")
    return baked_fracture(dump({key:t[key] for key in fields if key!="offset"}))


def validate_cinematic(t,ev):
    kind,key=t["kind"],t["id"]
    def limit(name,low,high):
        return scalar(t[name],low,high,key+"."+name)
    if kind=="tempo":
        require(t["start"]==ev["hit"],key+": tempo must start at first contact")
        limit("duration",.015,.65)
        limit("freeze",0,min(.14,t["duration"]))
        limit("rate",.12,1)
    if kind=="shot":
        limit("orbit",-38,38)
        limit("pitch",-18,18)
        limit("bank",-7,7)
        limit("push",-2.8,2.8)
        limit("zoom",-14,14)
        limit("look",0,1)
        limit("kick",0,.44)
        limit("power",0,1)
    if kind=="distort":
        require(t["style"] in STYLES[kind],key+": invalid optical profile")
        require(not t["mobile"],key+": refraction requires the full profile")
        limit("pixels",0,48)
        limit("width",.01,1)
        limit("aspect",.12,3)
        limit("radius",.02,12)
        limit("power",0,1.5)
    if kind=="shatter":
        require(t["form"] in FORMS and t["style"] in STYLES[kind],key+": invalid solid or material")
        require(t["from"] in ("floor","feet","center","origin"),key+": choose a stable base at ground level")
        limit("count",6,32)
        limit("radius",.15,6)
        limit("height",0,8)
        limit("width",.015,min(.6,t["radius"]*.42))
        limit("split",0,.85)
        limit("duration",.15,3)
        limit("burst",-10,12)
        limit("lift",-4,13)
        limit("gravity",-15,45)
        limit("bounce",0,.9)
        limit("spin",0,30)
        limit("hollow",.12,.86)
        limit("gap",.005,.6)
        if t["form"]=="shell":
            require(t["height"]>=t["radius"],key+": shell would penetrate the floor")
    if kind in ("fan","crater","vortex"):
        limit("count",3,32)
        limit("radius",.05,12)


def schema():
    return dict(version=4, compatible=[1,2,3,4], layers=direction.LAYERS, bases=direction.BASIS,
                clocks=direction.CLOCKS, worlds=direction.WORLDS, actors=direction.ACTORS,
                direction_example=read(ROOT/"combat/director.json"), scene_styles=scene.STYLES, outcomes=scene.OUTCOMES,
                scene_example=read(ROOT/"combat/tempest.json"), lens_defaults=scene.LENS,
                framing=["field","portrait","both"], cuts=["full","short","fast"], cinematic_defaults=EXTRA, styles=STYLES, forms=FORMS,
                fan_destination="view", kinds=KINDS, paths=PATHS, sockets=SOCKETS+["bone:<name>"],
                scopes=SCOPES, ease=EASING, defaults=DEFAULT, units="seconds, metres, degrees for pose and camera, rad/s spin",
                controls=dict(**direction.HELP,tempo="One per cast. Starts at hit. Duration .015–.65 including freeze 0–.14. Release rate .12–1.",
                    shot="One per cast. Orbit ±38°, pitch ±18°, bank ±7°, push ±2.8 m, zoom ±14°, look and power 0–1, kick 0–.44.",
                    distort="High only. Set mobile=false. Pixels at 1080p 0–48. Aspect .12–3. Width .01–1.",
                    shatter="Use combat_fracture. From floor, center, origin or feet. Count 6–32. Split 0–.85 of duration. Shell height >= radius. Negative burst collapses. Set gap .005–.6 for clearance.",
                    choreograph="MotionForge MFR2. curves[{bone, keys[{at,turn:[x,y,z],move:[x,y,z]}]}]. Additive local degrees and metres. 1–32 bones, 1–24 increasing keys, 0<at<1, duration .4–5 s, pivot .3–.7.",
                    contact="reach or plant needs root, mid and tip on one limb. Use from=cast for the hand socket. v4 guardHeight selects a real defender surface in metres above the ground. For paired brace, lift, pull, kneel, use scope=each. strike checks distance at impact.",
                    sequence="One camera. shots[{at,from,height,orbit,pitch,bank,push,zoom,look,kick,focus,blur,cut,transition}], first at 0. Use blend, veil, wing, smoke or flash. focus=0 follows the anchor.",
                    force="Up to eight fields. axis is a nonzero XYZ direction, radius in metres. speed controls propagation, decay spatial falloff.",
                    secondary="List 1–48 distinct bones. Set lag in seconds, swing in degrees, frequency in Hz, damping and axis.",
                    surface="Set radius, depth and persist (0–12 s). Steam joins hot and wet surfaces. Storm arcs on water.",
                    atmosphere="Lit scene. exposure -2.5–2 EV, saturation 0–2, tint, glow, fog, shafts and shadow 0–1.",
                    environment="Set framing=portrait, field or both for environment, atmosphere and stylize. Portrait anchors use the caster. Set count, width, radius, height, turns and seed. Particles use the same fields as bones and stream paths. Spatter is a directed ballistic cone in the strike's basis.",
                    stylize="In a weapon trail or smear use from/to sockets, width in seconds and count for history. Echo uses up to 4 poses. Impact lasts .015–.1 s. v4 temper heats the skinned surface progressively between the two supplied joints.",
                    audio="cue requires clip. mix ducks music, voice, ambience and effects. Set reverb, bass and spatial 0–1, pan -1–1 and cutoff in Hz.",
                    variant="condition and include:[track IDs]. Use each on the destination track for individual targets. Use arrival=true for the wave. Outcome cues start no earlier than hit.",
                    review="Use take_id from combat_preview on the same recipe. Scenarios come from combat_inspect. 1.1 uses live silhouettes, hand travel and matched blockout pixels (CLI --left BLOCKOUT, MCP blockout_id). A 1.0 capture only has the projected overlap estimate.",
                    sync="Set sync to an event to align the peak, shatter split or sound onset within 1/60 s. Editing duration or peak updates offset if omitted."),
                max_tracks=64, example=read(ROOT/"combat/storm.json"), cinematic_example=read(ROOT/"combat/impact.json"))


def compile_score(doc, rig=None, mobile=False, *, bake=True):
    require(isinstance(doc,dict) and set(doc)=={"version","id","name","duration","events","tracks"},
            "Expected version, id, name, duration, events and tracks")
    require(type(doc["version"]) is int and doc["version"] in (1,2,3,4), "Unsupported combat version")
    ident(doc["id"])
    require(isinstance(doc["name"],str) and 0<len(doc["name"].strip())<=100 and doc["name"].isprintable(), "Invalid name")
    length=scalar(doc["duration"],.1,30,"duration")
    ev=doc["events"]
    require(isinstance(ev,dict) and "hit" in ev and 1<=len(ev)<=32, "Expected 1–32 events including hit")
    for key,value in ev.items():
        scalar(value,0,length,ident(key))
    require(0<ev["hit"]<length,"hit must be inside the action")
    require(isinstance(doc["tracks"],list) and 1<=len(doc["tracks"])<=64,"Expected 1–64 tracks")
    tracks=[]
    ids=set()
    cost=0
    solids=0
    optical=0
    special=set()
    for raw in doc["tracks"]:
        require(isinstance(raw,dict) and "id" in raw,"Missing track ID")
        key=ident(raw["id"])
        require(key not in ids, "Duplicate track "+key)
        ids.add(key)
        kind=raw.get("kind",DEFAULT["kind"])
        require(isinstance(kind,str) and kind in KINDS,key+": unknown kind")
        fields=EXTRA.get(kind,{})
        require(not fields or doc["version"]>=2,key+": use combat recipe version 2")
        if kind in scene.KINDS: require(doc["version"]>=3,key+": use combat recipe version 3")
        if kind in direction.KINDS: require(doc["version"]==4,key+": use combat recipe version 4")
        if doc["version"]==4:
            fields={"playback":"all","clock":"",**fields}
            if kind=="contact": fields["guardHeight"]=0
            if "framing" in raw:
                require(raw["framing"] in ("field","both","portrait") and kind not in ("tempo","variant","force"),
                        key+": invalid framing")
                fields["framing"]=raw["framing"]
        if kind=="variant":
            require(raw.get("condition")!="ignited" or doc["version"]==4,key+": new ignition needs combat version 4")
            require(set(raw)<={"kind","id","condition","include","invert","minimum"},key+": variant is a rule, not a timed effect")
            raw=dict(raw,event="hit",offset=0,duration=length-ev["hit"])
        unknown=set(raw)-DEFAULT.keys()-fields.keys()-{"id","sync"}
        require(not unknown, f"{key}: unknown fields {sorted(unknown)}")
        t={**DEFAULT,**fields,**raw}
        if doc["version"]==4:
            require(t["playback"] in ("all","fast","full"),key+": unknown playback group")
            require(t["clock"]=="" or (kind not in ("tempo","time","layers","variant","audio","sound","force") and
                    t["clock"] in direction.CLOCKS),key+": invalid clock selection")
            if kind in ("variant","tempo","force"): require(t["playback"]=="all",key+": global cue must be available at all speeds")
        if (kind=="shatter" and t["style"]=="basalt") or (kind=="stylize" and t["style"]=="temper") or (kind=="environment" and t["style"]=="spatter"):
            require(doc["version"]==4,key+": use combat recipe version 4")
            if kind=="stylize": require(t["from"]!=t["to"],key+": choose both ends of a hot surface")
        if "guardHeight" in t:
            scalar(t["guardHeight"],0,3,key+".guardHeight")
            require(not t["guardHeight"] or t["style"]=="reach" and t["from"]=="cast" and t["to"]=="contact" and
                    t["playback"]=="all" and t["mobile"],key+": use a persistent hand reach to the contact point")
        if kind=="stylize" and "count" not in raw:
            t["count"]={"speed":9,"echo":2,"smear":7,"trail":12}.get(t["style"],1)
        if kind=="environment" and t["style"] in ("feather","slabs","leviathan") and "count" not in raw:
            t["count"]=1
        kind=t["kind"]
        require(kind in KINDS and t["path"] in PATHS and t["scope"] in SCOPES and t["ease"] in EASING,
                key+": invalid kind, path, scope or easing")
        for field in ("mobile","arrival"):
            require(type(t[field]) is bool, key+": invalid "+field)
        for field in ("from","to"):
            ref=t[field]
            require(isinstance(ref,str) and (ref in SOCKETS or BONE.fullmatch(ref) or
                    (ref=="view" and field=="to" and kind=="fan")),key+": unknown socket")
            if rig is not None and ref.startswith("bone:"):
                require(ref[5:] in rig["bones"],key+": unavailable "+ref)
        for field,lo,hi in (("width",.001,2),("power",0,8),("peak",.001,.999),("height",-50,50),
                            ("radius",-50,50),("turns",-36,36),("duration",.015,30),
                            ("offset",-30,30),("stagger",0,10),("count",1,32),("seed",0,65535)):
            scalar(t[field],lo,hi,key+"."+field)
        require(type(t["count"]) is int and type(t["seed"]) is int,key+": count and seed must be integers")
        require(isinstance(t["color"],str) and re.fullmatch("#[0-9a-fA-F]{6}",t["color"]),key+": expected #RRGGBB")
        require(isinstance(t["event"],str) and t["event"] in ev,key+": unknown marker")
        start=round(ev[t.pop("event")]+t.pop("offset"),7)
        require(0<=start and start+t["duration"]<=length+1e-6,key+": track outside timeline")
        t["start"]=start
        require(not t["arrival"] or (t["scope"]=="each" and start>=ev["hit"]),key+": arrival needs each, at or after hit")
        if t["scope"]=="chain":
            require(kind in ("link","stream") and t["to"] in ("body","feet") and t["stagger"]>0,
                    key+": chain needs consecutive target anchors and stagger")
        if kind in ("pose","camera","light","sound","shot","tempo"):
            require(t["scope"]=="single",key+": global cues play once per cast")
        if kind in ("shot","tempo"):
            require(kind not in special,key+": only one "+kind+" per action")
            special.add(kind)
        if kind in scene.KINDS:
            scene.validate(t,rig)
            if kind=="stylize" and t["style"]=="impact":
                require(abs(start-ev["hit"])<1e-6,key+": impact must start on hit")
            if kind=="atmosphere": t["tintAmount"]=t.pop("tint")
        elif kind in direction.KINDS:
            direction.validate(t,rig,ev["hit"],scene)
        elif kind in EXTRA:
            validate_cinematic(t,ev)
        if kind=="pose":
            require(BONE.fullmatch(t["from"]),key+": pose needs a bone")
        if kind=="camera":
            require(abs(t["height"]*t["power"])<=.85,key+": camera offset exceeds 0.85 m")
        if kind=="light":
            require(.01<=t["radius"]<=12,key+": invalid light range")
        if kind=="sound":
            ident(t["clip"])
            require(t["power"]<=1.5,key+": sound gain too high")
            if rig is not None:
                require(t["clip"] in rig["sounds"],key+": sound unavailable")
        elif kind!="audio":
            require(t["clip"]=="",key+": clip is only valid on sound cues")
        if "sync" in t:
            require(kind not in ("director","layers","time","world","actor"),key+": use explicit timing for this track")
            sync=t.pop("sync")
            require(isinstance(sync,str) and sync in ev,key+": unknown peak marker")
            fraction=0 if kind in ("sound","tempo","audio") else t.get("pivot",t.get("split",t["peak"]))
            instant=start+fraction*t["duration"]
            require(abs(instant-ev[sync])<=1/60+1e-7,
                    f"{key}: peak misses {sync} by {(instant-ev[sync])*1000:+.1f} ms")
        if mobile and not t["mobile"]:
            continue
        tracks.append(t)
        repeat=1 if t["scope"]=="single" else 8
        if kind in GEOMETRY+["environment","stylize","surface"]:
            cost+=t["count"]*repeat
        if kind=="shatter":
            solids+=1
            cost+=t["count"]*repeat
        if kind=="distort":
            optical+=repeat
    require(tracks and cost<=768,"Empty profile or geometry budget exceeded")
    require(solids<=3 and optical<=16,"Exceeded rigid body or refraction budget")
    if doc["version"]>=3:
        scene.link(tracks,{t["id"]:t for t in doc["tracks"]},ev["hit"])
    if doc["version"]==4:
        direction.link(tracks,doc["tracks"])
        if mobile:
            # A full-quality cue can be hidden by a shared mute group. Strip
            # just that reference from the reduced score, after validation.
            present={t["id"] for t in tracks}
            for t in tracks:
                if t["kind"]=="layers":
                    t["hide"]=[key for key in t["hide"] if not key.startswith("track:") or key[6:] in present]
            tracks=[t for t in tracks if t["kind"]!="layers" or t["hide"]]
            require(any(t["kind"]!="variant" for t in tracks),"Empty mobile presentation")
    if bake:
        for t in tracks:
            if t["kind"]=="choreograph" or (t["kind"]=="action" and t["curves"]):
                t["motion"],t["strikeFrame"]=scene.bake_motion(t)
                del t["curves"]
            if t["kind"]=="shatter":
                t["physics"]=physics_clip(t)
    return dict(version=doc["version"],id=doc["id"],name=doc["name"],duration=length,hit=ev["hit"],
                events=[dict(id=k,time=v) for k,v in sorted(ev.items(),key=lambda item:item[1])],tracks=tracks)


def analyze(doc, rig=None, composition=None):
    score=compile_score(doc,rig,bake=False)
    mobile=compile_score(doc,rig,True,bake=False)
    warnings=[]
    hit=score["hit"]
    for t in score["tracks"]:
        if t["scope"]!="single" and t["start"]+t["duration"]+3*t["stagger"]>score["duration"]+.001:
            warnings.append(t["id"]+": fourth target may be cut short")
    if composition is not None:
        markers={m["id"]:m["time"] for m in composition["events"]}
        for layer in composition["layers"]:
            if layer["enabled"] and layer["shape"]=="jaw":
                # Same full closure as ForgeShapes.Jaws and the Mac Composer.
                dt=markers.get(layer["event"],0)+layer["start"]+.412*layer["duration"]-markers["hit"]
                if abs(dt)>1/60:
                    warnings.append(f'{layer["id"]}: full jaw closure misses hit by {1000*dt:+.1f} ms')
    timing=next((x for x in score["tracks"] if x["kind"]=="tempo"),None)
    cinema=dict(freeze_ms=round(1000*timing["freeze"],2) if timing else 0,
                recovery_rate=timing["rate"] if timing else 1,
                extra_ms=round(1000*(timing["freeze"]+.5*(1-timing["rate"])*(timing["duration"]-timing["freeze"])),2) if timing else 0,
                bodies_per_origin=sum(x["count"] for x in score["tracks"] if x["kind"]=="shatter"),
                optics=[x["style"] for x in score["tracks"] if x["kind"]=="distort"],
                camera=any(x["kind"] in ("shot","sequence","director") for x in score["tracks"]),
                scene=[x["id"] for x in score["tracks"] if x["kind"] in scene.KINDS+direction.KINDS],
                plans=sum(len(x.get("plans",x.get("shots",[]))) for x in score["tracks"]),
                branches=[x["condition"] for x in score["tracks"] if x["kind"]=="variant"])
    return dict(id=score["id"],tracks=len(score["tracks"]),mobile=len(mobile["tracks"]),cinematic=cinema,
                at_hit=[t["id"] for t in score["tracks"] if t["start"]<=hit<t["start"]+t["duration"]],
                sockets=sorted({t[k] for t in score["tracks"] for k in ("from","to")}),
                hit=hit,warnings=warnings,valid=not warnings)


def edit(doc, action, changes):
    """Apply one focused operation without mutating an existing take."""
    d=copy.deepcopy(doc)
    if action=="direct":
        require(set(changes)<={"id","name","duration","events","tracks"},"Unknown scene fields")
        d.update(changes)
    else:
        key=ident(changes.get("id"))
        track=next((x for x in d["tracks"] if x["id"]==key),None)
        if action=="bind":
            require(track is not None and set(changes)<={"id","from","to","scope","stagger","arrival"},"Unknown binding")
        elif action=="pose":
            require(changes.get("kind","pose") in ("pose","reaction"),"Expected pose or reaction")
            changes={"kind":"pose",**changes}
        elif action!="effect":
            raise ValueError("Unknown edit")
        if track is None:
            track=dict(changes)
            d["tracks"].append(track)
        else:
            track.update(changes)
        if "sync" in track and "offset" not in changes and set(changes)&{"duration","event","peak","split","pivot","sync"}:
            t={**DEFAULT,**EXTRA.get(track.get("kind"),{}),**track}
            anchors=d["events"]
            if t["event"] in anchors and t["sync"] in anchors:
                ratio=0 if t["kind"] in ("tempo","sound","audio") else t.get("pivot",t.get("split",t["peak"]))
                if type(ratio) in (float,int) and type(t["duration"]) in (float,int):
                    track["offset"]=round(anchors[t["sync"]]-anchors[t["event"]]-ratio*t["duration"],7)
    if d.get("version")==1 and isinstance(d.get("tracks"),list) and any(isinstance(t,dict) and t.get("kind") in EXTRA for t in d["tracks"]):
        d["version"]=2
    if d.get("version") in (1,2) and isinstance(d.get("tracks"),list) and any(isinstance(t,dict) and t.get("kind") in scene.KINDS for t in d["tracks"]):
        d["version"]=3
    def directed(t):
        return isinstance(t,dict) and (t.get("kind") in direction.KINDS or t.get("style") in ("temper","spatter","basalt") or
                t.get("condition")=="ignited" or "playback" in t or "clock" in t or "guardHeight" in t or
                "framing" in t and "framing" not in EXTRA.get(t.get("kind"),{}))
    if d.get("version") in (1,2,3) and isinstance(d.get("tracks"),list) and any(directed(t) for t in d["tracks"]):
        d["version"]=4
    compile_score(d,bake=False)
    return d


def export(doc,dest,rig=None):
    dest=Path(dest).absolute()
    require(not dest.exists() and not dest.is_symlink(),"Choose a new export directory")
    scores=[compile_score(doc,rig,mobile) for mobile in (False,True)]
    dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        package=Path(tmp)/"score"
        package.mkdir()
        (package/"recipe.json").write_text(dump(doc))
        for quality,score in zip(("high","mobile"),scores):
            (package/quality).mkdir()
            (package/quality/(doc["id"]+".json")).write_text(dump(score))
        package.rename(dest)
    return dict(directory=str(dest),**analyze(doc,rig))


def project_root():
    configured=os.environ.get("TF_COMBAT_PROJECT") or os.environ.get("GAME_ASSETS_PROJECT")
    return Path(configured).expanduser().resolve() if configured else ROOT.parent/"RPG"


def inventory(project):
    folder=project/"ArtSource/VFX/Combat"
    return sorted(p.stem for p in folder.glob("*.json") if ID.fullmatch(p.stem))


def inspect(project, ability, alternative=""):
    # The game owns its rig metadata. An independent Unity project can supply
    # its own catalog without embedding private models in the public engine.
    hero,sep,skill=ident(ability).rpartition("_a")
    require(sep and skill in ("1","2","3"),"Expected <hero>_a<slot>")
    catalog=read(project/"Tools/ForgeProject/combat-catalog.json")
    require(hero in catalog["actors"],"Actor not found in combat catalog")
    rig=catalog["actors"][hero]
    result=dict(rig,id=ability,sounds=catalog["sounds"],sockets=SOCKETS)
    result["stage_layers"]=direction.LAYERS
    binding=project/"Tools/ForgeProject/combat-compositions.json"
    if binding.is_file():
        comp=read(binding).get(ability)
        if comp:
            result["composition"]=ident(comp)
            result["composition_layers"]=[x["id"] for x in read(project/"ArtSource/VFX/Composer"/(comp+".json"))["layers"] if x["enabled"]]
    scenarios=project/"Tools/ForgeProject/combat-scenarios.json"
    if scenarios.is_file(): result["scenarios"]=read(scenarios).get(ability,{})
    folder=project/"ArtSource/VFX/CombatAlternatives"/ability
    if folder.is_symlink() or folder.parent.is_symlink(): raise ValueError("Unexpected alternative directory link")
    options={p.stem:p for p in sorted(folder.glob("*.json")) if ID.fullmatch(p.stem) and not p.is_symlink()}
    result["alternatives"]=sorted(options)
    source=project/"ArtSource/VFX/Combat"/(ability+".json")
    if alternative:
        require(ident(alternative) in options,"Unknown alternate take")
        source=options[alternative]
    if source.is_file():
        recipe=read(source)
        require(recipe["id"]==ability,"Recipe does not match the selected skill")
        result["recipe"]=recipe
    return result


def rig_for(project, doc):
    return inspect(project,doc["id"]) if (project/"Tools/ForgeProject/combat-catalog.json").is_file() else None


OUTCOMES="normal critical absorbed broken resisted lethal last revive burning feed missed blocked healed defense_down".split()
TAKE_FILES=("movie.mp4","combat.tsv","capture.tsv","cues.tsv")


def take_fingerprint(path):
    def checksum(file):
        digest=hashlib.sha256()
        with file.open("rb") as f:
            for block in iter(lambda:f.read(1024*1024),b""): digest.update(block)
        return digest.hexdigest()
    return {name:checksum(path/name) for name in TAKE_FILES}


def verify_capture(path,report):
    if report.get("engine") in ("1.0.0","1.1.0"): require("media_sha256" in report,"Missing recording checksums")
    if "media_sha256" in report:
        require(take_fingerprint(path)==report["media_sha256"],"The movie or telemetry changed after capture")


def frame_report(path,ability):
    with (path/"combat.tsv").open() as f:
        rows=[r for r in csv.DictReader(f,delimiter="\t") if r["ability"]==ability]
    require(rows,"No matching combat frames. Check the Unity QA build and take.")
    hit=[int(r["frame"]) for r in rows if r["hit"]=="1"]
    require(len(hit)==1, f"Expected exactly one first contact, saw {len(hit)}")
    at=next(r for r in rows if r["hit"]=="1")
    metrics={}
    if "impact_age" in at:
        held=[int(r["frame"]) for r in rows if r["held"]=="1"]
        require(not held or held==list(range(hit[0],hit[0]+len(held))),"Impact hold must be continuous from contact")
        require(all(abs(float(r["phase"])-float(at["phase"]))<.00001 and r["actions"]==at["actions"]
                    for r in rows if r["held"]=="1"),"Motion or combat advanced during hit stop")
        metrics=dict(hold_frames=held,delay_ms=round(max(float(r["delay"]) for r in rows)*1000,3),
                     peak_bodies=max(int(r["bodies"]) for r in rows),
                     refracted_frames=sum(int(r["optics"])>0 for r in rows),
                     camera_peak=max(float(r["shot"]) for r in rows),
                     fov_range=[round(f(float(r["fov"]) for r in rows),3) for f in (min,max)])
    if "forces" in at:
        metrics.update({key:max(int(r[key]) for r in rows) for key in ("forces","fields","branches","choreography","plans","lights","surfaces")})
    if "outcomes" in at:
        require(len(at["outcomes"].split("|"))==int(at["targets"]),"Incomplete target telemetry")
        targets=[]
        for i,value in enumerate(at["outcomes"].split("|")):
            bits,arrival,stacks=value.split(",")
            flags=[name for j,name in enumerate(OUTCOMES) if int(bits)&(1<<j)]
            contact=next((int(r["frame"]) for r in rows if int(r["frame"])>=hit[0] and
                          float(r["phase"])+.00001>=float(arrival)),None)
            targets.append(dict(index=i,burns=int(stacks),events=flags,arrival=float(arrival),frame=contact))
        metrics.update(outcomes=targets,fuel=int(at["fuel"]),revivals=int(at["revivals"]))
    return dict(hit_frame=hit[0],targets=int(at["targets"]),active_at_hit=int(at["active"]),**metrics,
                peak_vertices=max(int(r["vertices"]) for r in rows),
                closeup_frames=[int(r["frame"]) for r in rows if r.get("focus")=="caster" and abs(int(r["frame"])-hit[0])>2],
                outside_frames=[int(r["frame"]) for r in rows if int(r["outside"]) and
                                (r.get("focus")!="caster" or abs(int(r["frame"])-hit[0])<=2)],
                possible_overlap_frames=[int(r["frame"]) for r in rows if int(r["overlap"])])


def media(args):
    tool=shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg"
    subprocess.run([tool,"-nostdin","-v","error","-n",*map(str,args)],check=True,timeout=180)


def strip(movie,frame,output):
    total=int((Path(movie).parent/"capture.tsv").read_text().split()[3])
    require(total>=9 and 0<=frame<total,"Incomplete preview or missing hit frame")
    times={frame+i for i in (-30,-15,-5,-1,0,1,5,12,24) if 0<=frame+i<total}
    for i in range(9):
        if len(times)==9: break
        times.add(round((total-1)*i/8))
    times=sorted(times)
    select="+".join(f"eq(n\\,{n})" for n in times)
    media(["-i",movie,"-an","-vf",f"select={select},scale=480:-2,tile=3x3:padding=2",
           "-frames:v",1,"-q:v",2,output])
    require(output.is_file(),"No strip captured")
    return times


def preview(project,doc,dest,speed=1,mobile=False,awake=True,cut="full",solo=False,scenario="standard",steady=False):
    rig=inspect(project,doc["id"])
    alternatives=rig.get("scenarios",{})
    require(scenario=="standard" or (isinstance(scenario,str) and ID.fullmatch(scenario) and scenario in alternatives),
            "Use standard or a scenario returned by inspect for this ability")
    if scenario!="standard" and alternatives[scenario].get("awakened"):
        require(awake,"This scenario needs the awakened form")
    score=compile_score(doc,rig,mobile)
    require(cut in ("full","short","fast"),"Use full, short or fast")
    require(type(speed) is int and speed in (1,2,3),"Speed must be 1, 2 or 3")
    require(all(type(x) is bool for x in (mobile,awake,solo,steady)),"Use boolean playback options")
    if speed>1: cut="fast"
    script=project/"Tools/ForgeProject/combat-preview.sh"
    require(script.is_file(),"Install the Unity QA preview adapter in the trusted project")
    dest=Path(dest).absolute()
    dest.mkdir(parents=True,exist_ok=False)
    (dest/"score.json").write_text(dump(score))
    (dest/"recipe.json").write_text(dump(doc))
    label="combat-"+uuid.uuid4().hex
    source=project/"work/tests"/label
    env={**os.environ,"TF_COMBAT_SCORE":str(dest/"score.json"),"TF_COMBAT_OFF":"0",
         "TF_VFX_MOBILE":str(int(mobile)),"TF_COMBAT_CUT":cut,"TF_SOLO_MOTION":str(int(solo)),"TF_COMBAT_SCENARIO":scenario,"TF_COMBAT_STEADY":str(int(steady))}
    with (dest/"preview.log").open("w") as log:
        proc=subprocess.run(["/bin/bash",str(script),score["id"],label,str(speed),str(int(awake))],
                            cwd=project,env=env,stdout=log,stderr=subprocess.STDOUT,timeout=300)
    if proc.returncode:
        raise ValueError(f'Unity preview failed. See {dest/"preview.log"}: '+(dest/"preview.log").read_text()[-650:])
    for name in TAKE_FILES:
        shutil.copyfile(source/name,dest/name)
    report=frame_report(dest,doc["id"])
    require(solo or report["peak_vertices"] or not any(t["kind"] in GEOMETRY+["shatter","distort"] for t in score["tracks"]),
            "The score produced no visible geometry")
    frames=strip(dest/"movie.mp4",report["hit_frame"],dest/"strip.jpg")
    if mobile or speed!=1 or cut=="fast":
        require(not report.get("refracted_frames"),"Unexpected refraction on reduced or accelerated playback")
    if steady:
        require(not report.get("hold_frames") and not report.get("refracted_frames"),"Steady take has shake effects or a hit stop")
    if speed!=1 or cut=="fast":
        require(not report.get("hold_frames") and not report.get("camera_peak"),"Unexpected cinematic delay on fast playback")
    info=dict(ability=doc["id"],scenario=scenario,steady=steady,media_sha256=take_fingerprint(dest),mobile=mobile,speed=speed,awake=awake,frames=frames,engine="1.1.0",cut=cut,solo=solo,
              sha256=hashlib.sha256((dest/"score.json").read_bytes()).hexdigest(),**report)
    if doc["version"]>=3:
        inspection=scene.measure(dest,report,score,solo=solo,fast=cut!="full")
        if doc["version"]==4:
            inspection["direction"]=capture_review.measure(dest,inspection,report)
        (dest/"review.json").write_text(dump(inspection))
        info["review_count"]=len(inspection["alerts"])
    (dest/"report.json").write_text(dump(info))
    # Keep one canonical take, without a second profile, raw PCM and lossless capture.
    if source.is_dir() and not source.is_symlink() and source.resolve().parent==project.resolve()/"work/tests":
        shutil.rmtree(source)
    return dict(movie=str(dest/"movie.mp4"),strip=str(dest/"strip.jpg"),**info)


def review_take(doc,rig,path,report):
    proof=read(path/"report.json")
    require(proof.get("ability")==doc["id"],"Stale take, capture this revision")
    baked=(path/"score.json").read_bytes()
    require(hashlib.sha256(baked).hexdigest()==proof["sha256"],"The baked score changed after capture")
    # JSON object key order may change in a native or MCP round trip. The
    # bytes in the take must stay exact and the compiled data must agree.
    recorded=json.loads(baked,object_pairs_hook=unique)
    require(recorded==compile_score(doc,rig,proof["mobile"]),"Stale take, capture this revision")
    verify_capture(path,proof)
    report["capture"]=capture=frame_report(path,doc["id"])
    if capture["outside_frames"]:
        report["warnings"].append("Review targets outside the camera frustum")
    if capture["possible_overlap_frames"]:
        report["warnings"].append("Review projected target overlap")
    if proof["speed"]==1 and proof.get("cut","full")=="full" and not proof["mobile"] and not proof.get("steady") and report["cinematic"]["extra_ms"]>0:
        if abs(report["cinematic"]["extra_ms"]-capture.get("delay_ms",0))>1:
            report["warnings"].append("The recorded impact delay differs from the score. Check comfort and skip settings.")
    report["valid"]=not report["warnings"]
    return report


def review(doc,rig,path,blockout=None):
    report=review_take(doc,rig,path,analyze(doc,rig))
    proof=read(path/"report.json")
    measured=scene.measure(path,report["capture"],compile_score(doc,rig,proof["mobile"]),solo=proof.get("solo",False),fast=proof.get("cut","full")!="full")
    if blockout is not None:
        require(doc["version"]==4 and not proof.get("solo"),"Review the directed take with a matching blockout")
        review_take(doc,rig,blockout,analyze(doc,rig))
        base=read(blockout/"report.json")
        require(base.get("solo"),"Use a blockout as the clean reference")
        require(bool(base.get("steady"))==bool(proof.get("steady")),"Mismatched blockout shake setting")
        for key in ("ability","mobile","speed","cut","awake","hit_frame","scenario","targets"):
            require(base.get(key)==proof.get(key),"Mismatched blockout "+key)
    if doc["version"]==4:
        measured["direction"]=capture_review.measure(path,measured,report["capture"],blockout)
        measured["note"]="Review geometry from the live camera, pose samples, sound scheduling and rendered pixels. Brightness changes include light and colour grading. Inspect the movie."
    return dict(**measured,valid=report["valid"] and not measured["alerts"],warnings=report["warnings"])


def reference_take(project,right,version="0.8"):
    info=read(right/"report.json")
    name=ident(info["ability"])
    scenario=ident(info.get("scenario","standard"))
    require(version in ("0.8","0.9","1.0"),"Unknown reference")
    speed,cut=info.get("speed",1),info.get("cut","full")
    require(type(speed) is int and speed in (1,2,3) and cut in ("full","fast","short") and
            (speed==1 or cut=="fast"),"Invalid recording speed or cut")
    for option in ("mobile","steady","awake"):
        require(type(info.get(option,False)) is bool,"Invalid recording profile")
    # Keep the original release gallery intact. Additional captures made
    # with an archived player live under the same playback paths as v4.
    parts=[]
    if version=="1.0":
        if speed>1: parts.append(f"x{speed}")
        elif cut!="full": parts.append(cut)
        if not info.get("awake",True) and inspect(project,name).get("awakened") is not False: parts.append("base")
        if info.get("mobile"): parts.append("mobile")
        if info.get("steady"): parts.append("steady")
    parent=project/"work/combat"
    root=parent/"references"/version if parts else parent/("gallery" if version=="0.8" else "gallery-"+version)
    base=root.joinpath(*parts)
    folder=base/name if scenario=="standard" else base/"variants"/name/scenario
    require(folder.is_dir() and not folder.is_symlink() and not root.is_symlink() and
            root.resolve().is_relative_to(parent.resolve()) and folder.resolve().is_relative_to(root.resolve()) and
            read(folder/"score.json")["version"]=={"0.8":1,"0.9":2,"1.0":3}[version],
            f"Missing {version} reference for {name} ({scenario})")
    reference=read(folder/"report.json")
    engine=reference.get("engine","0.8.0")
    require(reference.get("ability")==name and reference.get("scenario","standard")==scenario and
            reference.get("speed",1)==speed and reference.get("cut","full")==cut and
            all(reference.get(k,False)==info.get(k,False) for k in ("mobile","steady")) and
            not reference.get("solo") and isinstance(engine,str) and engine.startswith(version+"."),
            f"Mismatched {version} reference for {name} ({scenario})")
    return folder


def opening_hold(path,report):
    # The 1.0 manual recorder switched off the controls one tick late.
    # Only the derived reel may repeat the clean pre-roll frame.
    if report.get("engine")!="1.0.0" or report["hit_frame"]<=1: return 0
    with (Path(path)/"cues.tsv").open() as f:
        cue=next(csv.DictReader(f,delimiter="\t"),{})
    return int(cue.get("bus")=="fx" and cue.get("clip")=="confirm" and
               (cue.get("frame") or "").isdecimal() and 1<int(cue["frame"])<=report["hit_frame"])


def compare(left,right,dest,project=None):
    a,b=(read(Path(x)/"report.json") for x in (left,right))
    for k in ("ability","speed","hit_frame","targets"):
        require(a[k]==b[k], "Cannot compare different "+k)
    if a["awake"]!=b["awake"]:
        require(project is not None and inspect(project,a["ability"]).get("awakened") is False,
                "Cannot compare different forms")
    require(a.get("cut","full")==b.get("cut","full"),"Cannot compare different cuts")
    require(a.get("scenario","standard")==b.get("scenario","standard"),"Cannot compare different scenarios")
    for path,report in ((left,a),(right,b)): verify_capture(Path(path),report)
    meta=[list(map(int,(Path(x)/"capture.tsv").read_text().split())) for x in (left,right)]
    require(len(meta[0])==len(meta[1])==6 and meta[0][:3]==meta[1][:3],"Capture size or frame rate mismatch")
    frames=max(row[3] for row in meta)
    w,h,fps=meta[0][:3]
    require(w>0 and h>0 and 1<=fps<=240 and all(0<=a["hit_frame"]<r[3]<fps*300 for r in meta),
            "Invalid capture duration or contact frame")
    # Never shift contact or sound. Only pad a shorter tail and a known
    # pre-action HUD flash. Leave every recording on disk unchanged.
    holds=[opening_hold(left,a),opening_hold(right,b)]
    filters=[f"[{i}:v]trim=start_frame={holds[i]},scale=960:-2,setpts=PTS-STARTPTS,"
             f"tpad=start_mode=clone:start={holds[i]}:stop_mode=clone:stop={frames-row[3]}[v{i}]"
             for i,row in enumerate(meta)]
    filters+=["[v0][v1]hstack=shortest=1[out]",
              f"[1:a]aresample=48000,apad,atrim=end_sample={round(frames*48000/fps)},asetpts=PTS-STARTPTS[audio]"]
    dest=Path(dest).absolute()
    dest.mkdir(parents=True,exist_ok=False)
    media(["-i",Path(left)/"movie.mp4","-i",Path(right)/"movie.mp4",
           "-filter_complex",";".join(filters),
           "-map","[out]","-map","[audio]","-c:a","aac","-b:a","256k","-c:v","libx264","-crf","16",
           "-movflags","+faststart",dest/"comparison.mp4"])
    media(["-i",Path(left)/"strip.jpg","-i",Path(right)/"strip.jpg","-filter_complex",
           "hstack,scale=1920:-2","-frames:v",1,"-q:v",2,dest/"strip.jpg"])
    return dict(movie=str(dest/"comparison.mp4"),strip=str(dest/"strip.jpg"),left=a,right=b,frames=frames,opening_hold=holds,tail_padding=[frames-r[3] for r in meta])


def control(doc,action,patch):
    kind="shatter" if action=="fracture" else action
    require(isinstance(patch,dict) and patch.get("kind",kind)==kind,"Expected "+kind+" track")
    existing=next((t for t in doc["tracks"] if t.get("id")==patch.get("id")),None)
    if existing is not None:
        require(existing.get("kind")==kind,"This ID is already bound to another track kind")
    elif kind=="shatter":
        patch={"from":"floor",**patch}
    return edit(doc,"effect",dict(patch,kind=kind))


def main():
    parser=argparse.ArgumentParser(prog="textureforge combat")
    parser.add_argument("op",choices="schema list inspect direct effect bind pose shot tempo distort fracture validate analyze bake export preview compare review blockout".split()+scene.KINDS+direction.KINDS)
    for name in ("recipe","composition","out","ability","changes","left","right","project","take","alternative"):
        parser.add_argument("--"+name)
    parser.add_argument("--mobile",action="store_true")
    parser.add_argument("--scenario",default="standard",help="Choose a project scenario from inspect")
    parser.add_argument("--solo",action="store_true",help="Review bare choreography")
    parser.add_argument("--cut",choices=["full","short","fast"],default="full")
    parser.add_argument("--base",action="store_true")
    parser.add_argument("--steady",action="store_true",help="Disable shake in the preview profile")
    parser.add_argument("--speed",type=int,default=1)
    args=parser.parse_args()
    project=Path(args.project).resolve() if args.project else project_root()
    if args.op=="schema": return schema()
    if args.op=="list": return dict(abilities=inventory(project))
    if args.alternative:
        require(args.ability and not args.recipe and args.op!="compare","Select --alternative with --ability")
    if args.op=="inspect": return inspect(project,args.ability,args.alternative)
    if args.op in ("export","preview","blockout","compare"): require(args.out,"Specify --out NEW_DIRECTORY")
    if args.op=="compare":
        require(args.left and args.right,"Specify --left and --right")
        right=Path(args.right)
        before=reference_take(project,right,args.left) if args.left in ("0.8","0.9","1.0") else Path(args.left)
        return compare(before,right,args.out,project)
    if args.recipe: doc=read(args.recipe)
    elif args.ability: doc=inspect(project,args.ability,args.alternative)["recipe"]
    else: raise ValueError("Supply --recipe or --ability")
    if args.op in ("direct","pose","effect","bind","shot","tempo","distort","fracture") or args.op in scene.KINDS+direction.KINDS:
        require(args.changes,"Provide --changes JSON_FILE")
        func=control if args.op in ("shot","tempo","distort","fracture") or args.op in scene.KINDS+direction.KINDS else edit
        return func(doc,args.op,read(args.changes))
    if args.op in ("preview","blockout"): return preview(project,doc,args.out,args.speed,args.mobile,not args.base,args.cut,args.solo or args.op=="blockout",args.scenario,args.steady)
    rig=rig_for(project,doc) if args.ability or args.project else None
    if args.op=="review":
        require(args.take,"Specify --take TAKE_DIRECTORY")
        return review(doc,rig,Path(args.take),Path(args.left) if args.left else None)
    if args.op=="export": return export(doc,args.out,rig)
    if args.op=="bake": return compile_score(doc,rig,args.mobile)
    report=analyze(doc,rig,read(args.composition) if args.composition else None)
    if args.take: report=review_take(doc,rig,Path(args.take),report)
    if args.op=="validate": require(report["valid"],"; ".join(report["warnings"]))
    return report


if __name__=="__main__":
    try:
        print(dump(main()),end="")
    except (ValueError,TypeError,KeyError,OSError,subprocess.SubprocessError,RecursionError,OverflowError) as exc:
        print(json.dumps({"error":str(exc)},ensure_ascii=False),file=sys.stderr)
        sys.exit(2)


def register(m):
    from registry import HOME, PROJECT
    from mcp.server.fastmcp import Image

    jobs=HOME/"lab"/"combat"
    def take(name):
        require(isinstance(name,str) and re.fullmatch("take-[0-9a-f]{32}",name),"Invalid take ID")
        p=jobs/name
        require(not p.is_symlink() and p.is_dir(),"Missing take")
        return p

    def show(result):
        result["take"]=Path(result["movie"]).parent.name
        return [json.dumps(result,ensure_ascii=False), Image(path=result["strip"])]

    @m.tool()
    def combat_inspect(ability: str = "", alternative: str = "") -> dict:
        """List scores and controls, or inspect a rig, sounds, layers, scenarios and a recipe. Select an alternative by one of the returned IDs."""
        if ability:
            return inspect(PROJECT,ability,alternative)
        require(not alternative,"Specify an ability")
        result=dict(abilities=inventory(PROJECT),**schema())
        catalog=PROJECT/"Tools/ForgeProject/combat-catalog.json"
        if catalog.is_file():
            result["actors"]=sorted(read(catalog)["actors"])
        return result

    @m.tool()
    def combat_direct(recipe: dict, changes: dict | None = None) -> dict:
        """Start or retime a complete combat recipe. Supply changes to replace events, name or tracks."""
        return edit(recipe,"direct",changes or {})

    @m.tool()
    def combat_effect(recipe: dict, track: dict) -> dict:
        """Insert or patch a visual, camera, light or sound track by ID. Returns an editable copy."""
        return edit(recipe,"effect",track)

    @m.tool()
    def combat_pose(recipe: dict, track: dict) -> dict:
        """Add a pose on bone:<name> or a target reaction. Height, turns, radius are X,Y,Z degrees."""
        return edit(recipe,"pose",track)

    @m.tool()
    def combat_shot(recipe: dict, track: dict) -> dict:
        """Add or tune the cinematic lens. Track fields include id, from, height, look, push, orbit, pitch, bank, zoom and kick."""
        return control(recipe,"shot",track)

    @m.tool()
    def combat_tempo(recipe: dict, track: dict) -> dict:
        """Define a single hit stop. Use freeze seconds, duration including the release and rate for the initial recovery speed."""
        return control(recipe,"tempo",track)

    @m.tool()
    def combat_distort(recipe: dict, track: dict) -> dict:
        """Refract the opaque scene inside a moving local mask. Set style to heat, shock, vortex or prism and pixels for strength."""
        return control(recipe,"distort",track)

    @m.tool()
    def combat_fracture(recipe: dict, track: dict) -> dict:
        """Author a Physika shatter track with form plate, halo or shell, a material style, count, split, burst, lift, gravity, spin and bounce. Export or preview bakes collisions."""
        return control(recipe,"fracture",track)

    @m.tool()
    def combat_bind(recipe: dict, binding: dict) -> dict:
        """Rebind an existing track by id. Supply from, to, scope, stagger or arrival."""
        revised=edit(recipe,"bind",binding)
        compile_score(revised,rig_for(PROJECT,revised),bake=False)
        return revised

    @m.tool()
    def combat_analyze(recipe: dict, take_id: str = "", composition: dict | None = None) -> dict:
        """Validate both profiles, bindings and sync. Optionally inspect a capture of this exact score and jaw timing."""
        rig=rig_for(PROJECT,recipe)
        report=analyze(recipe,rig,composition)
        if take_id:
            return review_take(recipe,rig,take(take_id),report)
        return report

    @m.tool()
    def combat_preview(recipe: dict, speed: int = 1, mobile: bool = False, awake: bool = True, cut: str = "full", solo: bool = False, scenario: str = "standard", steady: bool = False):
        """Run the trusted Unity QA player on an isolated test profile. Use a scenario key from combat_inspect, full, short, fast or solo=true for a motion study. Return the movie and nine contact frames."""
        return show(preview(PROJECT,recipe,jobs/("take-"+uuid.uuid4().hex),speed,mobile,awake,cut,solo,scenario,steady))

    @m.tool()
    def combat_compare(left: str, right: str):
        """Compare matching take IDs, or use left='0.8', '0.9' or '1.0' to compare against the project's original take. Right-side audio, no retiming."""
        now=take(right)
        before=reference_take(PROJECT,now,left) if left in ("0.8","0.9","1.0") else take(left)
        return show(compare(before,now,jobs/("take-"+uuid.uuid4().hex),PROJECT))

    @m.tool()
    def combat_export(recipe: dict) -> dict:
        """Write a fresh local package containing source and two validated Unity scores. Never modify the game."""
        return export(recipe,jobs/("export-"+uuid.uuid4().hex),rig_for(PROJECT,recipe))

    @m.tool()
    def combat_choreograph(recipe: dict, track: dict) -> dict:
        """Bake MotionForge curves with bone, keys of at 0–1, turn and move XYZ arrays. Set pivot for the contact."""
        return control(recipe,"choreograph",track)

    @m.tool()
    def combat_contact(recipe: dict, track: dict) -> dict:
        """Bind a three-joint reach/plant chain (root, mid, tip), glance at a target, or pair a strike, brace, pull, lift or kneel with each target."""
        return control(recipe,"contact",track)

    @m.tool()
    def combat_force(recipe: dict, track: dict) -> dict:
        """Drive the scene with gravity, shock, vortex, pressure, rise, wind or repel. Set from, radius, speed, axis, decay and power."""
        return control(recipe,"force",track)

    @m.tool()
    def combat_secondary(recipe: dict, track: dict) -> dict:
        """Drive lagged joint motion with bones, frequency, damping, swing, lag and a local axis."""
        return control(recipe,"secondary",track)

    @m.tool()
    def combat_environment(recipe: dict, track: dict) -> dict:
        """Create field-responsive dust, ash, stones, bubbles, plumes, sparks, fire, chains, cloth, leaves, rain a leviathan, a falling feather, travelling slabs, a rosette or an eruption."""
        return control(recipe,"environment",track)

    @m.tool()
    def combat_surface(recipe: dict, track: dict) -> dict:
        """Deform a surface or leave persistent scorch, frost, water, storm, lava, steam, earth, light or void. Set depth and persist."""
        return control(recipe,"surface",track)

    @m.tool()
    def combat_sequence(recipe: dict, track: dict) -> dict:
        """Author ordered camera shots (at 0–1, from, height, orbit, pitch, bank, zoom, push, focus, blur, cut, transition). Replaces a single shot after removing it."""
        return control(recipe,"sequence",track)

    @m.tool()
    def combat_atmosphere(recipe: dict, track: dict) -> dict:
        """Grade the lit scene and tune shafts, shadow, tint, glow, fog, exposure and saturation."""
        return control(recipe,"atmosphere",track)

    @m.tool()
    def combat_stylize(recipe: dict, track: dict) -> dict:
        """Stage an impact frame, smear, echo, speed lines, weapon trail, rim, dissolve, stretch, fissures or a breaking/intact ward."""
        return control(recipe,"stylize",track)

    @m.tool()
    def combat_audio(recipe: dict, track: dict) -> dict:
        """Schedule a spatial cue or a mix for effects, voice, ambience and music. Set pitch, pan, spatial, bass, reverb or cutoff."""
        return control(recipe,"audio",track)

    @m.tool()
    def combat_variant(recipe: dict, track: dict) -> dict:
        """Gate cues on outcome. Supply condition, list of cue IDs in include, optional minimum or invert. No changes to rules."""
        return control(recipe,"variant",track)

    @m.tool()
    def combat_director(recipe: dict, track: dict) -> dict:
        """Key an absolute shot rig with plans. Aim at a socket, mix in a second subject, place the eye, set FOV, roll, hard cuts and handoff weight."""
        return control(recipe,"director",track)

    @m.tool()
    def combat_action(recipe: dict, track: dict) -> dict:
        """Author a path, MotionForge joint replacements, changing limb scale, anchored feet or a mass-dependent paired reaction."""
        return control(recipe,"action",track)

    @m.tool()
    def combat_layers(recipe: dict, track: dict) -> dict:
        """Hide named RPG layers, layer:<composition layer> or track:<cue id> for a precise interval. Inspect the ability first."""
        revised=control(recipe,"layers",track)
        compile_score(revised,rig_for(PROJECT,revised),bake=False)
        return revised

    @m.tool()
    def combat_time(recipe: dict, track: dict) -> dict:
        """Remap independent presentation clocks with ordered at/value keys, including holds. Gameplay and hit time are invariant."""
        return control(recipe,"time",track)

    @m.tool()
    def combat_world(recipe: dict, track: dict) -> dict:
        """Stage a temporary forge, abyss, dawn, bridge or void. Tune speed, color, horizon and detail."""
        return control(recipe,"world",track)

    @m.tool()
    def combat_actor(recipe: dict, track: dict) -> dict:
        """Stage an animated double, titan or spirit using a participant's own mesh and a keyed blocking path."""
        return control(recipe,"actor",track)

    @m.tool()
    def combat_blockout(recipe: dict, speed: int = 1, mobile: bool = False, awake: bool = True, cut: str = "full", scenario: str = "standard", steady: bool = False):
        """Record a clean staging pass in the QA player. Keep camera, actors, timing, contact and reactions. Suppress decorations."""
        return show(preview(PROJECT,recipe,jobs/("take-"+uuid.uuid4().hex),speed,mobile,awake,cut,True,scenario,steady))

    @m.tool()
    def combat_review(recipe: dict, take_id: str, blockout_id: str = "") -> dict:
        """Check exact take, guard contact, silhouette pixels, visibility, camera, poses and cues. A matching blockout_id also compares luminance on the same performer pixels at contact."""
        return review(recipe,rig_for(PROJECT,recipe),take(take_id),take(blockout_id) if blockout_id else None)
