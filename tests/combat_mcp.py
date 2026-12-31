"""Test the local Game Assets host. Pass a project for live Unity recordings."""
import asyncio
import json
import os
from pathlib import Path
import sys
import tempfile
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client
from vfx_mcp import ROOT, content


async def test(m,home,live):
    await m.initialize()
    expected={"combat_"+s for s in "inspect direct pose effect bind shot tempo distort fracture preview analyze compare export choreograph contact force secondary environment surface sequence atmosphere stylize audio variant review director action layers time world actor blockout".split()}
    assert expected <= {t.name for t in (await m.list_tools()).tools}

    async def call(op,**kwargs):
        return content(await m.call_tool("combat_"+op,kwargs))

    schema=await call("inspect")
    assert schema["compatible"]==[1,2,3,4] and "shatter" in schema["cinematic_defaults"]
    template=schema["example"]
    identity="eira_a2"
    score=await call("direct",recipe=template,changes={"id":identity,"name":"Frost relay"})
    if live:
        info=await call("inspect",ability=identity)
        assert "head" in info["bones"] and "action2" in info["frames"]
    score=await call("pose",recipe=score,track={"id":"nod","from":"bone:head","height":2})
    score=await call("effect",recipe=score,track={"id":"splinters","kind":"blades","count":4,"path":"seek"})
    score=await call("bind",recipe=score,binding={"id":"splinters","from":"cast","scope":"each"})
    assert (await call("analyze",recipe=score))["valid"]
    source=schema["direction_example"]
    directed=dict(source,version=1,id=identity,tracks=source["tracks"][-1:])
    for cue in source["tracks"][:-1]:
        directed=await call(cue["kind"],recipe=directed,track=cue)
    assert directed["version"]==4 and (await call("analyze",recipe=directed))["valid"]
    bad=await m.call_tool("combat_actor",dict(recipe=directed,track=dict(id="orphan",performer="weapon")))
    assert bad.isError
    assert (await m.call_tool("combat_inspect",dict(alternative="../"))).isError
    scene = score
    for op,t in [
        ("choreograph",dict(id="motion",curves=[dict(bone="head",keys=[dict(at=.37,turn=[6,0,0]),dict(at=.54,turn=[-4,9,1])])])),
        ("contact",dict(id="pressure",style="brace",scope="each")),
        ("force",dict(id="gust",style="wind",axis=[1,.5,0])),
        ("secondary",dict(id="nod_late",bones=["head"],swing=2.5)),
        ("environment",dict(id="spray",style="rain",count=12)),
        ("surface",dict(id="puddle",style="water",depth=.03,persist=2.5)),
        ("sequence",dict(id="dive",shots=[dict(at=0,orbit=8),dict(at=.4,orbit=-14,push=.68,look=.34,blur=.53)])),
        ("atmosphere",dict(id="storm",style="storm",fog=.25)),
        ("stylize",dict(id="rim",style="rim",radius=2.0)),
        ("audio",dict(id="tap",clip="hit1",power=.19)),
        ("variant",dict(id="heroic",condition="critical",include=["rim"]))]:
        scene=await call(op,recipe=scene,track=t)
    assert scene["version"]==3 and (await call("analyze",recipe=scene))["valid"]
    if live:
        scene_take = await call("preview",recipe=scene)
        inspected = await call("review",recipe=scene,take_id=scene_take["take"])
        assert inspected["cues"][0]["gap"]==0 and inspected["valid"] and scene_take["plans"]==2
        assert (await m.call_tool("combat_review",dict(recipe=score,take_id=scene_take["take"]))).isError
        print("PASS independent v3 take, all scene tools, exact review, controls",len(expected))
    movie=await call("shot",recipe=score,track=dict(id="orbit",offset=-.56,duration=1.12,peak=.5,
                      sync="hit",orbit=10,pitch=2.5,look=.37,zoom=2,kick=.14,**{"from":"center"}))
    movie=await call("tempo",recipe=movie,track=dict(id="hit_stop",freeze=.06,duration=.26,rate=.4))
    movie=await call("distort",recipe=movie,track=dict(id="lens",style="prism",radius=2.2,pixels=21,
                      offset=-.09,duration=.5,**{"from":"floor"}))
    movie=await call("fracture",recipe=movie,track=dict(id="shards",style="pearl",count=13,burst=2.1))
    report=await call("analyze",recipe=movie)
    assert movie["version"]==2 and report["cinematic"]["extra_ms"]==120 and report["valid"]
    result=await call("export",recipe=movie if live else score)
    package=Path(result["directory"])
    assert package.is_relative_to(home)
    assert json.loads((package/"recipe.json").read_text())==(movie if live else score)
    assert (package/"mobile"/(identity+".json")).is_file()
    assert (await m.call_tool("combat_compare",{"left":"../../","right":"missing"})).isError
    if live:
        first=await call("preview",recipe=score)
        second_score=await call("effect",recipe=movie,track={"id":"splinters","color":"#AF6AFF","width":.135})
        second=await call("preview",recipe=second_score)
        assert (await call("analyze",recipe=score,take_id=first["take"]))["capture"]["targets"]>0
        after=(await call("analyze",recipe=second_score,take_id=second["take"]))["capture"]
        assert after["peak_bodies"]==13 and len(after["hold_frames"])>1 and after["refracted_frames"]>0
        assert after["camera_peak"]>0 and abs(after["delay_ms"]-120)<.1
        assert (await m.call_tool("combat_analyze",dict(recipe=score,take_id=second["take"]))).isError
        combined=await call("compare",left=first["take"],right=second["take"])
        assert Path(combined["movie"]).stat().st_size>10000 and combined["tail_padding"][0]>0
        print("Fifth ability",first["hit_frame"],second["hit_frame"],combined["movie"])
        if os.environ.get("TF_COMBAT_REFERENCE"):
            reference = (await call("inspect",ability=os.environ["TF_COMBAT_REFERENCE"]))["recipe"]
            shot = await call("preview",recipe=reference)
            proof = await call("analyze",recipe=reference,take_id=shot["take"])
            assert proof["valid"] and proof["capture"]["peak_bodies"]>0
            pair = await call("compare",left="0.8",right=shot["take"])
            assert pair["left"]["hit_frame"] == pair["right"]["hit_frame"] and pair["tail_padding"][0]>0
            assert Path(pair["strip"]).stat().st_size>10000
            assert (await call("review",recipe=reference,take_id=shot["take"]))["valid"]
            newer = await call("compare",left="0.9",right=shot["take"])
            assert newer["tail_padding"]==[0,0] and newer["left"]["hit_frame"]==shot["hit_frame"]
            print("PASS 0.8, 0.9 and 1.0 frame",shot["hit_frame"])
        if os.environ.get("TF_COMBAT_DIRECTION"):
            info=await call("inspect",ability=os.environ["TF_COMBAT_DIRECTION"])
            assert len(info["alternatives"])>=2 and "arena_fx" in info["stage_layers"] and info["composition_layers"]
            assert "parents" in info and info["recipe"]["version"]==4
            alt=await call("inspect",ability=info["id"],alternative=info["alternatives"][-1])
            assert alt["recipe"]["name"]!=info["recipe"]["name"]
            assert (await m.call_tool("combat_inspect",dict(ability=info["id"],alternative="../../"))).isError
            recipe=alt["recipe"]
            bare=await call("blockout",recipe=recipe)
            shot=await call("preview",recipe=recipe)
            proof=await call("review",recipe=recipe,take_id=shot["take"],blockout_id=bare["take"])
            assert proof["direction"]["available"] and proof["valid"],proof.get("alerts")
            assert proof["direction"]["effects"]["samples"] and proof["metrics"]["target_visible"]>70
            assert proof["metrics"]["claw_to_guard_cm"]<1 and bare["solo"]
            repeat=await call("preview",recipe=recipe)
            assert repeat["take"]!=shot["take"]
            # Breathing, camera, contact and sound events must line up. Ambient
            # sound and frame shading can vary between independent Unity runs.
            for name in ("combat.tsv","capture.tsv","cues.tsv"):
                assert repeat["media_sha256"][name]==shot["media_sha256"][name],name
            print("PASS repeatable posing, silhouettes, camera and cue frames")
            assert (await m.call_tool("combat_review",dict(recipe=recipe,take_id=bare["take"],blockout_id=shot["take"]))).isError
            combined=await call("compare",left="1.0",right=shot["take"])
            assert combined["left"]["engine"].startswith("1.0.") and combined["tail_padding"]==[0,0]
            print("PASS 1.0 to 1.1 at contact",shot["hit_frame"],"with matched clean and final takes")
            if (Path(sys.argv[2])/"work/combat/references/1.0/x3/mobile"/info["id"]).is_dir():
                swift=await call("preview",recipe=recipe,speed=3,mobile=True)
                fast=await call("compare",left="1.0",right=swift["take"])
                assert fast["tail_padding"]==[0,0] and fast["opening_hold"]==[1,0]
                for take in (fast["left"],fast["right"]):
                    assert take["mobile"] and take["speed"]==3 and take["cut"]=="fast"
                    assert not take["hold_frames"] and not take["refracted_frames"]
                assert fast["left"]["outcomes"]==fast["right"]["outcomes"]
                print("PASS matching accelerated mobile profile from the original player at",swift["hit_frame"])
            if "forge" in info.get("scenarios",{}):
                feed=await call("preview",recipe=recipe,scenario="forge")
                pair=await call("compare",left="1.0",right=feed["take"])
                assert pair["left"]["scenario"]==pair["right"]["scenario"]=="forge"
                assert pair["left"]["outcomes"]==pair["right"]["outcomes"]
                assert "feed" in pair["left"]["outcomes"][0]["events"]
                print("PASS matching 1.0 archive for healing without substituting a lethal hit")
    print("PASS combat tools and score package. Live preview:",live)


async def main():
    host=Path(sys.argv[1]).resolve()
    live=len(sys.argv)>2
    with tempfile.TemporaryDirectory(prefix="combat-mcp-") as directory:
        home=Path(directory).resolve()
        project=Path(sys.argv[2]).resolve() if live else home/"project"
        env=dict(os.environ,GAME_ASSETS_HOME=str(home),GAME_ASSETS_PROJECT=str(project),
                 TEXTUREFORGE_CLI=str(ROOT/"bin/textureforge"),PYTHONDONTWRITEBYTECODE="1")
        paths=[str(ROOT/"integrations/mcp"),str(host)]
        if os.environ.get("TF_COMBAT_TEST_INSTALLED")=="1":
            paths=[str(host)]
        args=["-c","import sys,runpy; sys.path[:0]=sys.argv[1:]; runpy.run_module('server',run_name='__main__')",
              *paths]
        params=StdioServerParameters(command=sys.executable,args=args,cwd=host,env=env)
        async with stdio_client(params) as (r,w), ClientSession(r,w) as m:
            await test(m,home,live)


if __name__=="__main__":
    asyncio.run(main())
