"""Portable Combat Studio tests, without a Unity player or installed asset service."""
import copy
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"integrations/mcp"))
import textureforge_combat as tf

source = tf.schema()["example"]
baseline = copy.deepcopy(source)
rig = {"bones": ["arm", "head"], "sounds": ["glass"]}
score = tf.compile_score(source)
assert score["hit"] == 1.15 and score["tracks"][-1]["start"] == 1.05
assert source == baseline and tf.analyze(source)["valid"]
new = tf.edit(source,"pose",{"id":"turn","from":"bone:head","turns":12})
new = tf.edit(new,"effect",{"id":"note","kind":"sound","clip":"glass","offset":0,"sync":"hit"})
new = tf.edit(new,"bind",{"id":"first","from":"bone:arm"})
new = tf.edit(new,"effect",{"id":"first","mobile":False})
assert source == baseline and len(new["tracks"]) == 6 and tf.analyze(new,rig)["mobile"] == 5
jaw = dict(events=[dict(id="hit",time=1)],layers=[
    dict(id="bite",shape="jaw",enabled=True,event="hit",start=-.612,duration=1)])
assert "-200.0 ms" in tf.analyze(new,rig,jaw)["warnings"][0]
jaw["layers"][0]["start"]=-.412
assert tf.analyze(new,rig,jaw)["valid"]
tested = 0


def reject(call, message=""):
    global tested
    try:
        call()
    except ValueError as error:
        assert message in str(error),str(error)
        tested += 1
        return
    raise AssertionError("Invalid input accepted")


for patch in [{"width":0},{"height":float("inf")},{"color":"#000"},{"count":True},
              {"count":2.5},{"kind":"script"},{"event":"fake"},{"from":"bone:unknown"},
              {"to":"../x"},{"ease":"bounce"},{"mobile":1},{"peak":0},{"path":"orbit"},
              {"scope":"chain","stagger":0},{"scope":"each","arrival":True},
              {"offset":-5},{"id":"branch"},{"foo":0},{"clip":"glass"},{"duration":3},
              {"scope":"each","kind":"light"},{"kind":"camera","height":2},
              {"kind":"pose","from":"cast"},{"kind":"sound","clip":"unknown"}]:
    bad = copy.deepcopy(new)
    bad["tracks"][1].update(patch)
    reject(lambda:tf.compile_score(bad,rig))
reject(lambda:tf.edit(new,"effect",{"id":"halo","offset":0.1}),"+200.0 ms")
reject(lambda:tf.edit(new,"bind",{"id":"missing","from":"cast"}))
reject(lambda:tf.edit(new,"direct",{"id":"../fire"}))
reject(lambda:tf.edit(new,"direct",{"tracks":[]}))
reject(lambda:tf.edit(new,"direct",{"events":{"hit":0}}))
reject(lambda:tf.edit(new,"direct",{"tracks":[dict(id=f"x{i}") for i in range(65)]}))
reject(lambda:tf.edit(new,"direct",{"tracks":[dict(id=f"x{i}",count=32,scope="each") for i in range(4)]}))
reject(lambda:tf.compile_score(dict(new,tracks=[dict(id="off",mobile=False)]),rig,True))
with tempfile.TemporaryDirectory() as name:
    tmp = Path(name)
    p = tmp/"Рецепт с пробелами.json"
    p.write_text('{"id":"a","id":"b"}')
    reject(lambda:tf.read(p),"Duplicate key")
    p.write_text(tf.dump(new))
    target = tmp/"kit"
    reject(lambda:tf.export(new,target,dict(rig,bones=[])))
    assert not target.exists()
    tf.export(new,target,rig)
    assert tf.read(target/"recipe.json")==new
    reject(lambda:tf.export(new,target,rig))
    for quality in ["high","mobile"]:
        args = [ROOT/"bin/textureforge","combat","bake","--recipe",p]
        if quality=="mobile": args.append("--mobile")
        assert json.loads(subprocess.check_output(args))==tf.read(target/quality/"storm_a2.json")
    log = tmp/"combat.tsv"
    log.write_text("frame\tability\thit\ttargets\tactive\tvertices\toutside\toverlap\n"
                   "2\tstorm_a2\t1\t2\t4\t216\t1\t0\n3\tstorm_a2\t0\t2\t4\t360\t0\t1\n")
    proof = tf.frame_report(tmp,"storm_a2")
    assert proof["peak_vertices"]==360 and proof["outside_frames"]==[2] and proof["possible_overlap_frames"]==[3]
    log.write_text(log.read_text().replace("a2\t0","a2\t1"))
    reject(lambda:tf.frame_report(tmp,"storm_a2"),"exactly one")

scene = tf.schema()["cinematic_example"]
assert scene["version"] == 2 and tf.analyze(scene)["cinematic"]["extra_ms"] == 138.55
assert tf.compile_score(scene,bake=False)["tracks"][4]["start"] == 1.1
assert not any(t["kind"]=="distort" for t in tf.compile_score(scene,mobile=True,bake=False)["tracks"])
assert tf.compile_score(source)==score and source==baseline
for op in ["shot","tempo","distort","fracture"]:
    patch={"id":"impact_test"}
    changed=tf.control(source,op,patch)
    assert changed["version"]==2 and source==baseline and tf.analyze(changed)["valid"]
    assert patch=={"id":"impact_test"}
    reject(lambda:tf.control(source,op,{"id":"first"}),"another track kind")
    reject(lambda:tf.control(source,op,{"id":"test","kind":"sound"}),"Expected")
    reject(lambda:tf.compile_score(dict(changed,version=1),bake=False),"version 2")
timed=tf.control(scene,"fracture",{"id":"crust","duration":.9,"split":.27})
assert timed["tracks"][4]["offset"]==-.243 and scene["tracks"][4]["offset"]==-.1
assert tf.control(scene,"shot",dict(id="arc",peak=.41))["tracks"][0]["offset"]==-.82
for op,track,patches in [
    ("shot","arc",[dict(pitch=19),dict(zoom=-20),dict(bank=-12),dict(push=3),dict(orbit=55),
                   dict(look=1.01),dict(kick=-.1),dict(power=1.2),dict(scope="each")]),
    ("tempo","catch",[dict(freeze=.15),dict(offset=.001),dict(rate=0),dict(duration=.68),
                      dict(freeze=.13,duration=.06),dict(rate=True),dict(scope="each")]),
    ("distort","shock",[dict(style="noise"),dict(pixels=60),dict(mobile=True),dict(aspect=0),
                        dict(radius=-1),dict(width=1.01),dict(power=2)]),
    ("fracture","crust",[dict(style="wood"),dict(form="hull"),dict(split=.9),dict(count=3),
                         dict(count=32.0),dict(height=-.1),dict(gravity=100),dict(width=.62),
                         dict(lift=14),dict(spin=31),dict(gap=.94),dict(hollow=.88),dict(bounce=-.2),
                         dict(burst=-11),dict(form="shell"),dict(physics="AAA"),dict(seed=2.2),
                         {"from":"cast"},dict(offset=.1),dict(pixels=15)])]:
    for patch in patches:
        reject(lambda:tf.control(scene,op,dict(patch,id=track)))
for op in ["shot","tempo"]:
    reject(lambda:tf.control(scene,op,{"id":"another"}),"only one")
for kind,number in [("distort",3),("shatter",4)]:
    group=dict(scene,tracks=[{"id":f"effect_{n}","from":"feet","scope":"each","kind":kind} for n in range(number)])
    reject(lambda:tf.compile_score(group,bake=False),"budget")
fan=tf.edit(scene,"effect",dict(kind="fan",id="wings",to="view",**{"from":"feet"}))
assert tf.analyze(fan)["valid"]
reject(lambda:tf.edit(fan,"effect",dict(kind="crater",id="wings")),"unknown socket")
with tempfile.TemporaryDirectory() as name:
    tmp=Path(name)
    for op in ["shot","tempo","distort","fracture"]:
        arg = tmp/"edit.json"
        arg.write_text('{"id":"demo"}')
        command = [ROOT/"bin/textureforge","combat",op,"--recipe",ROOT/"combat/storm.json","--changes",arg]
        assert json.loads(subprocess.check_output(command))==tf.control(source,op,{"id":"demo"})
    log=tmp/"combat.tsv"
    headers="frame ability hit targets active vertices outside overlap phase impact_age held delay shot fov optics bodies actions"
    samples=["2 storm_a2 1 1 2 44 0 0 .48 0 1 0 1 33 1 4 2","3 storm_a2 0 1 2 44 0 0 .48 .01 1 .01 1 33 1 4 2",
             "4 storm_a2 0 1 2 44 0 0 .49 .12 0 .08 .9 33.4 0 2 2"]
    def write_log(rows):
        log.write_text("\n".join([headers,*rows]).replace(" ","\t")+"\n")
    write_log(samples)
    proof=tf.frame_report(tmp,"storm_a2")
    assert proof["hold_frames"]==[2,3] and proof["delay_ms"]==80 and proof["refracted_frames"]==2
    assert proof["fov_range"]==[33.,33.4] and proof["peak_bodies"]==4
    for wrong in [samples[1][:-1]+"3",samples[1].replace(".48",".49"),samples[1].replace("3 storm","8 storm")]:
        write_log([samples[0],wrong,samples[2]])
        reject(lambda:tf.frame_report(tmp,"storm_a2"))
print("PASS v1/v2 Combat Studio, 4 typed tools, auto-sync, mobile, atomic export, capture and",tested,"rejected inputs.")
