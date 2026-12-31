"""Capture-only v4 diagnostics. Requires ffmpeg, no NumPy or extra SDK."""
import base64
import csv
import math
import shutil
import subprocess

WIDTH=224
HEIGHT=126
AREA=WIDTH*HEIGHT

def unpack(data):
    payload=base64.b64decode(data,validate=True)
    mask=bytearray()
    for c in payload:
        mask.extend(bytes([c>>6])*(1+(c&63)))
        if len(mask)>AREA: raise ValueError("Invalid combat matte run")
    if len(mask)!=AREA: raise ValueError("Truncated combat matte")
    return mask

def columns(path,ability):
    with (path/"combat.tsv").open() as f:
        return {int(row["frame"]):row for row in csv.DictReader(f,delimiter="\t") if row["ability"]==ability}

def image_data(path,meta):
    if not 0<meta[3]<=7200: raise ValueError("Invalid review duration")
    cmd=[shutil.which("ffmpeg") or "/opt/homebrew/bin/ffmpeg","-v","error","-nostdin",
         "-i",str(path/"movie.mp4"),"-an","-vf",f"scale={WIDTH}:{HEIGHT}:flags=area,format=gray",
         "-frames:v",str(meta[3]+1),"-f","rawvideo","pipe:1"]
    raw=subprocess.run(cmd,capture_output=True,check=True,timeout=90).stdout
    if len(raw)!=meta[3]*AREA: raise ValueError("Video length differs from the telemetry")
    return raw

def coords(raw):
    a=tuple(float(x) for x in raw.split(","))
    if len(a)!=3 or not all(math.isfinite(x) for x in a): raise ValueError("Invalid review vector")
    return a

def percent(value,total):
    return round(100*value/total,3) if total else None

def measure(path,review,info,blockout=None):
    rows=columns(path,review["ability"])
    if not rows or any(not row.get("matte") for row in rows.values()):
        review["alerts"].append(dict(check="missing_matte",frames=[review["hit_frame"]],count=1))
        return {"available":False,"note":"Capture with the 1.1 development player for silhouette data."}
    meta=[int(x) for x in (path/"capture.tsv").read_text().split()]
    hit=review["hit_frame"]
    if len(meta)!=6 or hit not in rows or min(rows)<0 or max(rows)>=meta[3] or not 1<=meta[2]<=240:
        raise ValueError("Invalid capture range")
    if len(rows)!=max(rows)-min(rows)+1: raise ValueError("Discontinuous combat samples")
    fps=meta[2]
    frame=lambda seconds:hit+round(fps*seconds)
    def frames(start,end):
        return [i for i in rows if frame(start)<=i<=frame(end)]
    strike=frames(-.033,.15)
    focus=frames(-.12,.39)
    def flag(name,issue):
        if not issue: return
        review["alerts"].append(dict(check=name,frames=issue[:48],count=len(issue)))
        review["review_frames"]=sorted(set(review["review_frames"]+issue[:2]))
    masks={}
    for i,r in rows.items():
        data=masks[i]=unpack(r["matte"])
        for j,key in ((1,"caster"),(2,"target")):
            n=int(r[key+"_px"])
            if data.count(j)!=n or not 0<=n<=int(r[key+"_full"])<=AREA:
                raise ValueError(f"Matte and visible area disagree at frame {i}")
    def visible(i,who):
        return percent(int(rows[i][who+"_px"]),int(rows[i][who+"_full"]))
    def area(i,who):
        return percent(int(rows[i][who+"_px"]),AREA)
    def at(i):
        row=rows[i]
        return dict(frame=i,focus=row["focus"],caster_percent=area(i,"caster"),target_percent=area(i,"target"),
                    caster_visible=visible(i,"caster"),target_visible=visible(i,"target"),
                    hand_gap_cm=round(math.dist(coords(row["cast_xyz"]),(0,0,0))*100,2),
                    contact_xy=[round(x,4) for x in coords(row["contact_uv"])[:2]])
    # Include the hit even in a declared close-up. The artistic choice to hold
    # a portrait earlier is reported separately from accidental missing subjects.
    # The isolated pass counts on-screen pixels only. Zero indicates an
    # absent subject, never 100% visibility. A dead target can leave at the end.
    def missing(i,who): return not int(rows[i][who+"_full"])
    flag("missing_caster",[i for i in rows if
         (rows[i]["focus"]=="caster" and missing(i,"caster")) or
         i in strike and rows[i]["focus"]!="target" and (missing(i,"caster") or visible(i,"caster")<12)])
    flag("hidden_primary",[i for i in rows if
         (rows[i]["focus"]=="target" and missing(i,"target")) or
         i in strike and rows[i]["focus"]!="caster" and (missing(i,"target") or visible(i,"target")<35)])
    flag("missing_pair",[i for i in rows if (i<=frame(.39) and rows[i]["focus"]=="pair" or i==hit)
                         and (missing(i,"caster") or missing(i,"target"))])
    for i in strike:
        if rows[i]["focus"]!="pair": continue
        x,y,z=coords(rows[i]["contact_uv"])
        if z<=0 or not (.04<x<.96 and .04<y<.96):
            flag("contact_outside_safe_area",[i])
            break
    def intersection(i,j,who):
        x,y=masks[i],masks[j]
        both=sum(a==b==who for a,b in zip(x,y))
        size=x.count(who)+y.count(who)-both
        return percent(size-both,size)
    # Pose coordinates are expressed in the strike basis. Subtract the root so
    # a dolly, a leap and the actual movement of the arm are distinguishable.
    def local(i):
        row=rows[i]
        return tuple(v-q for v,q in zip(coords(row["cast_xyz"]),coords(row["origin_xyz"])))
    def diff(i,j):
        return dict(frames=[i,j],arm_m=round(math.dist(local(i),local(j)),3),
                    root_m=round(math.dist(coords(rows[i]["origin_xyz"]),coords(rows[j]["origin_xyz"])),3),
                    camera_m=round(math.dist(coords(rows[i]["camera_xyz"]),coords(rows[j]["camera_xyz"])),3),
                    caster_mask_change=intersection(i,j,1),target_mask_change=intersection(i,j,2))
    peak=max((i for i in rows if i<=hit),key=lambda i:math.dist(local(i),local(hit)))
    beats={label:at(i) for label,i in (("ready",min(rows)),("load",peak),("last_before",hit-1),
          ("hit",hit),("resistance",frame(.12)),("release",frame(.30)),("settle",frame(.68))) if i in rows}
    pairs=[(peak,hit),(hit,frame(.12)),(hit,frame(.30))]
    report=dict(available=True,mask_size=[WIDTH,HEIGHT],first_recipient=True,beats=beats,
                phases=[diff(i,j) for i,j in pairs if i in rows and j in rows],
                frames=[at(i) for i in strike],intentional_closeups=info.get("closeup_frames",[]),
                projected_actors=max(int(x["actors"]) for x in rows.values()),
                temporary_worlds=max(int(x["worlds"]) for x in rows.values()))
    review["metrics"].update(caster_area=area(hit,"caster"),target_area=area(hit,"target"),
                             claw_to_guard_cm=at(hit)["hand_gap_cm"],arm_travel_m=round(math.dist(local(peak),local(hit)),3))
    if visible(hit,"target") is not None: review["metrics"]["target_visible"]=visible(hit,"target")
    if blockout is not None:
        clean=columns(blockout,review["ability"])
        size=[int(x) for x in (blockout/"capture.tsv").read_text().split()]
        if clean.keys()!=rows.keys() or size[:4]!=meta[:4]: raise ValueError("Blockout and movie clocks differ")
        painted=image_data(path,meta)
        plain=image_data(blockout,meta)
        # Compare luminance on pixels of the same performer present in BOTH
        # renders. This includes lighting changes. It is not an alpha channel.
        totals={}
        for i in rows:
            if rows[i]["phase"]!=clean[i]["phase"] or rows[i]["outcomes"]!=clean[i]["outcomes"]:
                raise ValueError("Blockout and movie battle phases differ")
        for i in focus:
            other=unpack(clean[i]["matte"])
            counts=[0,0,0]; changed=[0,0,0]; white=[0,0,0]
            start=i*AREA
            for j,who in enumerate(masks[i]):
                if who not in (1,2) or other[j]!=who: continue
                counts[who]+=1
                a,b=painted[start+j],plain[start+j]
                changed[who]+=abs(a-b)>=64
                white[who]+=a>=224 and a-b>=64
            totals[i]={}
            for j,person in ((1,"caster"),(2,"target")):
                totals[i][person]=dict(shared=counts[j],changed=percent(changed[j],counts[j]),glare=percent(white[j],counts[j]))
        report["effects"]=dict(note="On matched silhouette pixels, changed = delta >=64 of 255, glare = brighter by >=64 and final >=224. Includes exposure.",
                               samples=[dict(frame=i,**v) for i,v in totals.items()])
        for who in ("caster","target"):
            samples=[totals[i][who]["glare"] for i in strike if totals[i][who]["shared"]]
            if samples: review["metrics"][who+"_glare"]=max(samples)
            flag("unmatched_"+who,[i for i in strike if not totals[i][who]["shared"] and
                                   (i==hit or rows[i]["focus"] in (who,"pair"))])
        flag("target_glare",[i for i in focus if i not in (hit,hit+1) and totals[i]["target"]["shared"]
                            and totals[i]["target"]["glare"]>25])
    return report
