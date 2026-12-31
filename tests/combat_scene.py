"""Combat Studio 1.0 scene tests. Pass --motion to verify the MotionForge bake."""
import argparse
import base64
import copy
import hashlib
import json
from pathlib import Path
import struct
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"integrations/mcp"))
import textureforge_combat as tf

parser=argparse.ArgumentParser()
parser.add_argument("--motion",action="store_true")
args=parser.parse_args()
source=tf.schema()["scene_example"]
rig=dict(bones=["head","arm","fore","hand"],sounds=["glass"])
original=copy.deepcopy(source)
baked=tf.compile_score(source,rig)
assert source==original and source["version"]==3
assert tf.analyze(source,rig)["valid"] and baked["tracks"][8]["condition"]=="critical"
assert tf.compile_score(tf.schema()["example"])["version"]==1
tests=0


def rejects(call,msg=""):
    global tests
    try:
        call()
    except ValueError as exc:
        assert msg in str(exc), (str(exc),msg)
        tests+=1
        return
    raise AssertionError("Invalid input accepted")


key=dict(bone="arm",keys=[dict(at=.2,turn=[0,5,-12]),dict(at=.5,move=[.1,0,0],turn=[8,0,0])])
motion=dict(kind="choreograph",id="swing",curves=[key],sync="hit")
hand=dict(kind="contact",style="reach",id="grip",root="arm",mid="fore",tip="hand",reach=.22)
cuff=dict(kind="secondary",id="cuff",bones=["hand"],axis=[0,1,0])
cue=dict(kind="audio",id="ring",clip="glass",reverb=.35,spatial=.78,cutoff=3000)
face={"id":"circle","kind":"environment","style":"corona","from":"eyes","framing":"portrait","mobile":False}
flash=dict(id="beat",kind="stylize",style="impact",duration=.032,mobile=False)
scene=copy.deepcopy(source)
for track in [motion,hand,cuff,cue,face,flash]:
    scene=tf.control(scene,track["kind"],track)
assert tf.analyze(scene,rig)["valid"]
assert set(tf.scene.KINDS)<={x["kind"] for x in scene["tracks"]}
assert "circle" not in {x["id"] for x in tf.compile_score(scene,rig,True,bake=False)["tracks"]}
updated=tf.edit(scene,"effect",dict(id="swing",duration=1.2,pivot=.4))
assert next(t for t in updated["tracks"] if t["id"]=="swing")["offset"]==-.48
assert next(t for t in scene["tracks"] if t["id"]=="swing")==dict(motion,offset=-.54)
legacy=tf.schema()["example"]
upgraded=tf.control(legacy,"contact",hand)
assert legacy["version"]==1 and upgraded["version"]==3
assert tf.schema()["framing"]==["field","portrait","both"]


def invalid(name,changes):
    doc=copy.deepcopy(scene)
    next(t for t in doc["tracks"] if t["id"]==name).update(changes)
    rejects(lambda:tf.compile_score(doc,rig,bake=False))


for name,changes in {
    "swing":[dict(curves=[]),dict(curves=[key,key]),dict(curves=[dict(key,bone="foot")]),
             dict(pivot=.19),dict(curves=[dict(key,keys=[dict(at=.5)])]),dict(curves=[dict(key,keys=key["keys"][::-1])]),
             dict(curves=[dict(key,keys=[dict(at=.5,turn=[0,0,181])])]),dict(curves=[dict(key,keys=[dict(at=.5,move=[1,0,0])])])],
    "grip":[dict(root="arm",mid="arm"),dict(tip="shoe"),dict(scope="each"),dict(power=1.02),dict(reach=3)],
    "cuff":[dict(bones=[]),dict(bones=["arm","arm"]),dict(axis=[0]*3),dict(axis=[1]),dict(lag=.9),dict(frequency=0)],
    "draw":[dict(style="lava"),dict(axis=[1,0,float("nan")]),dict(decay=0),dict(scope="each")],
    "circle":[{"from":"feet"},dict(scope="each"),dict(framing="bad"),dict(radius=24),dict(style="bad")],
    "rail":[dict(shots=[]),dict(shots=[{"at":.5}]),dict(shots=[{"at":0},{"at":0}]),
            dict(shots=[{"at":0,"cut":1}]),dict(shots=[{"at":0,"transition":"unknown"}]),
            dict(shots=[{"at":0,"focus":-2}]),dict(shots=[{"at":0,"blur":1.1}]),dict(shots=[{"at":0,"from":"bone:shoe"}])],
    "release":[dict(depth=-1),dict(persist=14)],
    "haze":[dict(glow=1.1),dict(exposure=-3),dict(fog=-.1),dict(shadow=1.1)],
    "beat":[dict(offset=.01),dict(duration=.111),dict(scope="each"),dict(framing="portrait",**{"from":"eyes"})],
    "ring":[dict(clip="unlisted"),dict(pitch=0),dict(pan=-2),dict(reverb=1.01),dict(cutoff=80),dict(spatial=-1)],
    "quiet":[dict(clip="glass"),dict(scope="each"),dict(music=2)],
    "on_crit":[dict(include=[]),dict(include=["flight"]),dict(include=["rail"]),dict(include=["hold"]),
               dict(include=["sparks","sparks"]),dict(include=["missing"]),dict(minimum=True),
               dict(invert=1),dict(condition="maybe"),dict(duration=.2)]}.items():
    for patch in changes: invalid(name,patch)
for more in [[dict(kind="variant",id="again",include=["sparks"])],
             [dict(kind="shot",id="shot2")],
             [dict(kind="audio",style="mix",id="mix2")],
             [dict(kind="force",id="f"+str(i)) for i in range(7)]]:
    rejects(lambda:tf.compile_score(dict(scene,tracks=scene["tracks"]+more),rig,bake=False))
for k,styles in tf.scene.STYLES.items():
    for style in styles:
        t=dict(id="one",kind=k,style=style)
        if k=="contact": t=dict(hand,style=style)
        if k=="audio" and style=="cue": t.update(clip="glass")
        if style=="impact": t.update(duration=.032)
        if (k,style) in (("stylize","temper"),("environment","spatter")):
            if style=="temper": t.update({"from":"origin","to":"cast"})
            old=dict(source,tracks=[t])
            rejects(lambda:tf.compile_score(old,rig,bake=False))
            promoted=tf.control(source,k,t)
            assert promoted["version"]==4 and source["version"]==3
            tf.compile_score(promoted,rig,bake=False)
        else:
            tf.compile_score(dict(source,tracks=[t]),rig,bake=False)
if args.motion:
    first=tf.compile_score(scene,rig)
    tf.scene._motion.cache_clear()
    assert first==tf.compile_score(scene,rig)
    clip=next(t for t in first["tracks"] if t["id"]=="swing")
    assert struct.unpack_from("<4siii",base64.b64decode(clip["motion"]))==(b"MFR2",60,1,1)
    assert 0<clip["strikeFrame"]<65 and "curves" not in clip
    print("PASS deterministic MotionForge additive bake")

# Frame and cue diagnostics must remain tied to the exact recording.
with tempfile.TemporaryDirectory() as name:
    folder=Path(name)
    for f in tf.TAKE_FILES: (folder/f).write_bytes(b"fixture")
    (folder/"combat.tsv").write_text(
        "frame\tability\thit\ttargets\tactive\tvertices\toutside\toverlap\tphase\tfuel\trevivals\toutcomes\n"
        "11\ttempest_a3\t1\t2\t4\t10\t0\t0\t0.48\t2\t0\t768,0.48,2|8194,0.50,0\n"
        "12\ttempest_a3\t0\t2\t4\t10\t0\t0\t0.50\t2\t0\t768,0.48,2|8194,0.50,0\n")
    proof=tf.frame_report(folder,"tempest_a3")
    assert proof["outcomes"][0]["events"]==["burning","feed"]
    assert proof["outcomes"][1]["events"]==["critical","defense_down"]
    assert proof["outcomes"][1]["frame"]==12
    data=tf.dump(baked).encode()
    report=dict(engine="1.0.0",ability=source["id"],mobile=False,speed=1,awake=True,scenario="standard",
                media_sha256=tf.take_fingerprint(folder),sha256=hashlib.sha256(data).hexdigest())
    (folder/"score.json").write_bytes(data)
    (folder/"report.json").write_text(tf.dump(report))
    def check(recipe):
        return tf.review_take(recipe,rig,folder,dict(warnings=[],cinematic=dict(extra_ms=0)))["capture"]
    assert check(json.loads(json.dumps(source,sort_keys=True)))==proof
    rejects(lambda:check(dict(source,name="Different")),"Stale")
    (folder/"movie.mp4").write_bytes(b"wrong")
    rejects(lambda:check(source),"telemetry")
    (folder/"score.json").write_bytes(data+b" ")
    rejects(lambda:check(source),"baked")
    other=folder/"other"
    other.mkdir()
    (other/"report.json").write_text(tf.dump(dict(report,scenario="four",hit_frame=11,targets=2)))
    (folder/"report.json").write_text(tf.dump(dict(report,hit_frame=11,targets=2)))
    rejects(lambda:tf.compare(folder,other,folder/"pair"),"different scenarios")
print("PASS scene controls, styles, gates, timing, outcome telemetry and capture checksums,",tests,"rejections")
