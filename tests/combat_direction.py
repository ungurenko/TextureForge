"""Version 4 authoring rules and meter semantics. Pass --motion for the actual bake."""
import argparse
import base64
import copy
import csv
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"integrations/mcp"))
import textureforge_combat as tf

parser=argparse.ArgumentParser()
parser.add_argument("--motion",action="store_true")
parser.add_argument("--cli",action="store_true",help="Check the built wrapper and engine help")
args=parser.parse_args()
schema=tf.schema()
source=schema["direction_example"]
snapshot=copy.deepcopy(source)
rig=dict(bones=["head","arm","fore","hand"],parents=dict(head=None,arm=None,fore="arm",hand="fore"),
         sounds=["glass"],composition_layers=["burst"])
assert schema["compatible"]==[1,2,3,4] and "ignited" in schema["outcomes"]
assert all(x in schema["controls"] for x in tf.direction.HELP)
if args.cli:
    def cli(*ops):
        return subprocess.check_output([ROOT/"bin/textureforge",*ops],text=True).strip()
    assert cli("--version")==json.loads(cli("doctor"))["engine"]
    summary=next(s for s in cli("--help").splitlines() if s.startswith("textureforge combat "))
    commands=set(summary.split()[2].split("|"))
    assert set(tf.direction.HELP)<=commands
    help_text=cli("combat","--help")
    assert all(x in help_text for x in commands)
assert tf.compile_score(source,rig)["tracks"][4]["plans"][0]["focus"]=="auto"
assert tf.analyze(source,rig)["valid"] and source==snapshot
n=0

def rejects(call,msg=""):
    global n
    try:
        call()
    except ValueError as exc:
        assert msg in str(exc),(str(exc),msg)
        n+=1
    else:
        raise AssertionError("Invalid input accepted: "+msg)

def find(doc,key):
    return next(t for t in doc["tracks"] if t["id"]==key)

def change(key,**values):
    doc=copy.deepcopy(source)
    find(doc,key).update(values)
    return doc

def add(*tracks):
    return dict(source,tracks=source["tracks"]+list(tracks))

def invalid(doc,msg=""):
    rejects(lambda:tf.compile_score(doc,rig,bake=False),msg)

for t in source["tracks"][:-1]:
    if t["kind"]!="action": invalid(change(t["id"],sync="hit"),"explicit timing")
    invalid(change(t["id"],playback="both"),"playback")
invalid(dict(source,version=3),"version 4")
for plans in ([],[dict(at=.1,eye=[0,0,1])],[dict(at=0,eye=[0,0,.1])],
              [dict(at=0,eye=[0,1,1],focus="no")],[dict(at=0,eye=[0,1,1],aim="bone:ear")],
              [dict(at=0,eye=[0,1,1],fit=1.1)],[dict(at=0,eye=[0,1,1],roll=float("nan"))],
              [dict(at=0,eye=[0,1,1],cut=1)],[dict(at=0,eye=[1,1,1])]*2):
    invalid(change("lens",plans=plans))
invalid(add(dict(id="second",kind="shot")),"camera")
invalid(change("lens",scope="each"))
invalid(change("windup",clock="day"))
invalid(change("windup",poseMode="replace"),"keyed")
invalid(change("windup",performer="weapon"),"joint")
invalid(change("windup",scaleBone="ankle"),"joint")
invalid(change("throw",plantFeet=True))
invalid(change("throw",blocking=[dict(at=0,scale=3.1)]))
invalid(change("throw",blocking=[dict(at=0,move=[0,17,0])]))
invalid(change("guardian",style="boss"))
invalid(change("guardian",pin="feet"))
invalid(change("guardian",performer="weapon"))
invalid(change("guardian",pin="cast",performer="target"))
invalid(change("guardian",pin="bone:missing"))
invalid(change("guardian",falloff=-.5))
invalid(change("guardian",blocking=[dict(at=0,bend=[0,10,0])]))
invalid(change("guardian",blocking=[dict(at=0,scale=9.01)]))
for style in tf.direction.ACTORS:
    tf.compile_score(change("guardian",style=style,pin="cast",falloff=1.8),rig)
for style in tf.direction.WORLDS:
    tf.compile_score(change("night",style=style),rig)
invalid(change("night",span=3))
invalid(change("night",power=1.01))
invalid(change("night",style="missing"))
invalid(add(dict(find(source,"night"),id="sky2")),"conflicting")
tf.compile_score(add(dict(find(source,"night"),id="sky2",playback="fast")),rig)
invalid(add(dict(find(source,"arm_clock"),id="bad")),"conflicting")
for channel in tf.direction.CLOCKS:
    tf.compile_score(change("arm_clock",channel=channel),rig)
for points in (((0,0),(1,.99)),((0,0),(.49,.72),(.5,.5),(1,1)),((0,0),(.5,.42),(1,1)),
               ((0,.11),(.5,.5),(1,1)),((0,0),(.6,.5),(1,1)),((0,0),(.5,.5),(.7,1))):
    invalid(change("arm_clock",remap=[dict(at=a,value=b) for a,b in points]))
for hidden in ([],["layer:gone"],["track:lens"],["track:absent"],["track:arm_clock"],
               ["extras","extras"],["track:../file"],["vfx"],["track:soloist"]):
    invalid(change("soloist",hide=hidden))
doc=change("soloist",hide=["layer:burst","track:guardian","arena_lights"])
find(doc,"guardian")["mobile"]=False
assert find(tf.compile_score(doc,rig,True),"soloist")["hide"]==["layer:burst","arena_lights"]
assert find(tf.compile_score(doc,rig),"soloist")["hide"]==find(doc,"soloist")["hide"]
find(doc,"soloist")["hide"]=["track:guardian"]
assert all(t["id"]!="soloist" for t in tf.compile_score(doc,rig,True)["tracks"])
gate=dict(id="hot",kind="variant",condition="ignited",include=["hit_ring"])
assert find(tf.compile_score(add(gate),rig),"hit_ring")["condition"]=="ignited"
invalid(add(dict(gate,include=["windup"])),"outcome")
action=dict(id="palm",kind="contact",style="reach",root="arm",mid="fore",tip="hand",to="contact",guardHeight=1.32)
tf.compile_score(add(action),rig)
invalid(add(dict(action,root="head")),"descend")
invalid(add(dict(action,mid="hand",tip="fore")),"descend")
for values in (dict(mobile=False),dict(playback="fast"),dict(style="plant"),dict(guardHeight=4)):
    invalid(add(dict(action,**values)))
invalid(add(action,dict(action,id="guard2")),"guard")
clip=dict(id="swing",kind="action",curves=[dict(bone="arm",keys=[dict(at=.3,turn=[0,9,-15])])],
          poseMode="replace",sync="hit",pivot=.5)
tf.compile_score(add(clip),rig,bake=False)
if args.motion:
    baked=find(tf.compile_score(add(clip),rig),"swing")
    assert base64.b64decode(baked["motion"])[:4]==b"MFR2" and "curves" not in baked
patched=tf.control(add(clip),"action",dict(id="swing",duration=.8,pivot=.4))
assert find(patched,"swing")["offset"]==-.32
for t in source["tracks"][:-1]:
    base=dict(source,version=1,tracks=source["tracks"][-1:])
    updated=tf.control(base,t["kind"],t)
    assert updated["version"]==4 and len(updated["tracks"])==2 and len(base["tracks"])==1
assert source==snapshot

meter=tf.capture_review
def mask(*spans):
    data=bytearray()
    for label,count in spans:
        while count>0:
            run=min(64,count)
            data.append(label*64+run-1)
            count-=run
    return base64.b64encode(data).decode()

rejects(lambda:meter.unpack(mask((1,meter.AREA+1))),"Invalid")
rejects(lambda:meter.unpack(mask((0,meter.AREA-1))),"Truncated")
with tempfile.TemporaryDirectory() as tmp:
    project=Path(tmp)
    tools=project/"Tools/ForgeProject"
    tools.mkdir(parents=True)
    (tools/"combat-catalog.json").write_text(json.dumps(dict(actors=dict(sunfall=rig),sounds=[])))
    folder=project/"ArtSource/VFX/CombatAlternatives/sunfall_a3"
    folder.mkdir(parents=True)
    (folder/"special.json").write_text(tf.dump(source))
    assert tf.inspect(project,"sunfall_a3")["alternatives"]==["special"]
    assert tf.inspect(project,"sunfall_a3","special")["recipe"]==source
    rejects(lambda:tf.inspect(project,"sunfall_a3","../special"))
    rejects(lambda:tf.inspect(project,"sunfall_a3","missing"))
    (folder/"bad.json").write_text(tf.dump(dict(source,id="stranger_a3")))
    rejects(lambda:tf.inspect(project,"sunfall_a3","bad"),"match")
    gallery=project/"work/combat/gallery-1.0"
    current=project/"current"
    current.mkdir()
    report=dict(ability="sunfall_a3",scenario="boss")
    (current/"report.json").write_text(tf.dump(report))
    for case in ("standard","boss"):
        ref=gallery/"sunfall_a3" if case=="standard" else gallery/"variants/sunfall_a3"/case
        ref.mkdir(parents=True)
        (ref/"score.json").write_text(tf.dump(dict(version=3)))
        (ref/"report.json").write_text(tf.dump(dict(report,scenario=case,engine="1.0.0")))
    assert tf.reference_take(project,current,"1.0")==ref
    (ref/"report.json").write_text(tf.dump(dict(report,scenario="standard",engine="1.0.0")))
    rejects(lambda:tf.reference_take(project,current,"1.0"),"Mismatched")
    for bad in ("dry","../../standard","",None):
        (current/"report.json").write_text(tf.dump(dict(report,scenario=bad)))
        rejects(lambda:tf.reference_take(project,current,"1.0"))
    (current/"report.json").write_text(tf.dump(dict(ability="sunfall_a3")))
    assert tf.reference_take(project,current,"1.0")==gallery/"sunfall_a3"
    for suffix,profile in (("x2",dict(speed=2,cut="fast")),("x3/mobile",dict(speed=3,cut="fast",mobile=True)),
                           ("short",dict(cut="short")),("fast",dict(cut="fast")),("steady",dict(steady=True)),
                           ("base/mobile",dict(awake=False,mobile=True))):
        now=dict(ability="sunfall_a3",**profile)
        (current/"report.json").write_text(tf.dump(now))
        rejects(lambda:tf.reference_take(project,current,"1.0"),"Missing")
        candidate=project/"work/combat/references/1.0"/suffix/"sunfall_a3"
        candidate.mkdir(parents=True)
        (candidate/"score.json").write_text(tf.dump(dict(version=3)))
        (candidate/"report.json").write_text(tf.dump(dict(now,engine="1.0.0")))
        assert tf.reference_take(project,current,"1.0")==candidate
        (candidate/"report.json").write_text(tf.dump(dict(now,engine="1.0.0",mobile=not now.get("mobile",False))))
        rejects(lambda:tf.reference_take(project,current,"1.0"),"Mismatched")
    for profile in (dict(speed=True),dict(speed=3,cut="short"),dict(cut="../gallery"),dict(mobile=1)):
        (current/"report.json").write_text(tf.dump(dict(ability="sunfall_a3",**profile)))
        rejects(lambda:tf.reference_take(project,current,"1.0"),"Invalid")
    cue=current/"cues.tsv"
    early=dict(engine="1.0.0",hit_frame=35)
    for frame,clip,hold in ((20,"confirm",1),(0,"confirm",0),(36,"confirm",0),(20,"impact",0)):
        cue.write_text(f"frame\tbus\tclip\n{frame}\tfx\t{clip}\n")
        assert tf.opening_hold(current,early)==hold
        assert tf.opening_hold(current,dict(early,engine="1.1.0"))==0
    def take(name,where=0,omit=False):
        folder=project/name
        folder.mkdir(exist_ok=True)
        (folder/"capture.tsv").write_text("224\t126\t60\t3\t48000\t2400\n")
        with (folder/"combat.tsv").open("w") as out:
            writer=csv.writer(out,delimiter="\t")
            writer.writerow("frame ability caster_px caster_full target_px target_full focus cast_xyz origin_xyz camera_xyz contact_uv actors worlds phase outcomes matte".split())
            for i in range(3):
                size=0 if omit else 100
                stencil=mask((0,where),(1,100),(2,size),(0,meter.AREA-100-size-where))
                writer.writerow([i,"sunfall_a3",100,110,size,size,"pair",str(abs(i-1))+",0,0","0,0,0","0,0,-2",".5,.5,2",1,1,.4+i*.1,1,stencil])
        return folder
    def measure(folder,other=None):
        data=dict(ability="sunfall_a3",hit_frame=1,metrics={},alerts=[],review_frames=[])
        data["direction"]=meter.measure(folder,data,{},other)
        return data
    first=take("first")
    ref=take("ref")
    clean=bytes(3*meter.AREA)
    painted=bytearray(clean)
    painted[meter.AREA+100:meter.AREA+150]=bytes([250])*50
    with patch.object(meter,"image_data",side_effect=[painted,clean]):
        report=measure(first,ref)
        assert not report["alerts"] and report["metrics"]["target_glare"]==50
        assert report["metrics"]["caster_glare"]==0 and report["metrics"]["arm_travel_m"]==1
    with patch.object(meter,"image_data",side_effect=[painted,clean]):
        no_overlap=measure(first,take("shifted",where=400))
        assert "target_glare" not in no_overlap["metrics"]
        assert "unmatched_target" in [a["check"] for a in no_overlap["alerts"]]
    missing=measure(take("absent",omit=True))
    assert "missing_pair" in [a["check"] for a in missing["alerts"]]
    (first/"combat.tsv").write_text("frame\tability\n1\tsunfall_a3\n")
    empty=measure(first)
    assert not empty["direction"]["available"] and empty["alerts"][0]["check"]=="missing_matte"
print("PASS v4:",n,"rejected inputs, rig constraints, split profiles, named takes, mattes and glare")
