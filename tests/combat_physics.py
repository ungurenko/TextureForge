"""Integration test for the optional local Physika environment and TFR1 decoder contract."""
from pathlib import Path
import base64
import math
import struct
import sys

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"integrations/mcp"))
import textureforge_combat as tf


def lowest(vertex,pose):
    # Y row of the transform, in Unity's coordinate system (quaternion XYZW).
    _,y,_,a,b,c,d=pose
    x0,y0,z0=vertex
    return y+2*(a*b+c*d)*x0+(1-2*(a*a+c*c))*y0+2*(b*c-a*d)*z0


def inspect(data,track):
    cursor=0
    def read(layout):
        nonlocal cursor
        result=struct.unpack_from("<"+layout,data,cursor)
        cursor+=struct.calcsize("<"+layout)
        return result
    magic,n,frames=read("4sHH")
    assert magic==b"TFR1" and n==track["count"]
    assert frames==1+math.ceil(60*track["duration"]*(1-track["split"]))
    low=100
    rebound=0
    movement=0
    for _ in range(n):
        v,f=read("HH")
        assert 6<=v<=128 and v%2==0 and 4<=f<=256
        vertices=[read("3f") for _ in range(v)]
        triangles=[read("3H") for _ in range(f)]
        assert set(k for face in triangles for k in face)==set(range(v))
        assert all(len(set(face))==3 for face in triangles)
        poses=[read("7f") for _ in range(frames)]
        assert all(math.isfinite(x) for frame in poses for x in frame)
        assert all(abs(sum(x*x for x in frame[3:])-1)<.0001 for frame in poses)
        heights=[min(lowest(point,p) for point in vertices) for p in poses]
        low=min(low,*heights)
        assert heights[0]>-.003
        # A downward pass must resolve into an upward motion or a ground rest.
        if any(heights[i]<.03 and heights[i-1]>heights[i] and heights[i+1]>heights[i] for i in range(1,frames-1)):
            rebound+=1
        movement+=math.dist(poses[0][:3],poses[10][:3])
    assert cursor==len(data) and movement>n*.1
    assert low>-.065 and rebound>0,(low,rebound)
    print(track["form"],n,"bodies",frames,"frames",rebound,"contacts with reversal","lowest y",round(low,4))


for form in ("plate","halo","shell"):
    base=tf.schema()["cinematic_example"]
    changes=dict(id="crust",form=form,count=26,height=1.6 if form=="shell" else 0,
                 gap=.36 if form=="shell" else .042,burst=-6 if form=="shell" else 3.5,
                 lift=3.4,spin=8,gravity=22,bounce=.4)
    doc=tf.control(base,"fracture",changes)
    def bake():
        return tf.compile_score(doc)["tracks"][4]
    first=bake()
    tf.baked_fracture.cache_clear()
    assert first==bake(),"Fresh bakes must be byte-identical"
    data=base64.b64decode(first["physics"],validate=True)
    inspect(data,first)
    assert tf.compile_score(doc,mobile=True)["tracks"][4]["physics"]==first["physics"]
    doc=tf.control(doc,"fracture",dict(id="crust",seed=8121))
    assert bake()["physics"]!=first["physics"]
print("PASS TFR1 rigid bodies, cell topology, rigid transforms, contacts, seeds and mobile parity.")
