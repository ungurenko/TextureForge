using System;
using System.Collections.Generic;
using UnityEngine;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // One score per ability. The host owns the clock, contacts, targets and camera.
    // Track start times are resolved by the offline compiler. Sampling never advances combat.
    public sealed partial class ForgeDirector : IDisposable
    {
        [Serializable] public sealed class Score
        {
            public int version;
            public string id, name;
            public float duration, hit;
            public Track[] tracks;
            public Marker[] events;
        }
        [Serializable] public sealed class Marker { public string id; public float time; }
        [Serializable] public sealed partial class Track
        {
            public string id, kind, from, to, scope, path, color, clip, ease;
            public float start, duration, stagger, width, radius, height, turns, power, peak;
            public int count, seed;
            public bool arrival, mobile;
            public float freeze, rate;
            public float orbit, pitch, bank, push, zoom, look, kick;
            public float pixels, aspect, split;
            public string style, physics;
            [NonSerialized] internal ForgeBreak breakup;
            [NonSerialized] internal Color tint;
        }
        // Optional emission atlas and finish bands. Surface.x stores the
        // material id, Surface.z emissivity and vertex color the pigment.
        public struct ProjectionPaint
        {
            public Texture mask;
            public Vector4 bands; // hot centre/half-range, eye centre/half-range
        }
        public struct Target
        {
            public V feet, body;
            public float arrival; // normalized action phase, not seconds
            public Transform reaction, root, hips, left, right;
            public SkinnedMeshRenderer skin;
            public float mass, framingHeight, framingRadius;
            public Func<V[]> outline;
            public ProjectionPaint projectionPaint;
            public Result result;
            public int burns;
        }
        public sealed partial class Stage
        {
            public V origin, cast, eyes, blade, contact, floor, center;
            // Optional host-owned world-space points from the current pose.
            public Func<V[]> outline;
            public ProjectionPaint projectionPaint;
            public readonly Dictionary<string,Transform> joints = new Dictionary<string,Transform>();
            public readonly Target[] targets = new Target[16];
            public int count;
            public bool reduced, comfort;
            public bool allowRefraction;
            public float impactAge = -1;
            public float cameraCeiling = float.PositiveInfinity;
            public V viewForward = V.forward;
            public Action<ForgeShot> shot;
            public Action<V,Color,float,float> illuminate;
            public Action<string, float> sound;
            public Action<Transform, V> rotate;
            public Action<float> dolly;
            public V Point(string key, int index)
            {
                switch (key)
                {
                    case "origin": return origin;
                    case "cast": return cast;
                    case "eyes": return eyes;
                    case "blade": return blade;
                    case "contact": return contact;
                    case "floor": return floor;
                    case "center": return center;
                    case "feet": return targets[index].feet;
                    case "body": return targets[index].body;
                    default:
                        if (!joints.TryGetValue(key,out var joint) || !joint)
                            throw new ArgumentException("Missing combat socket "+key);
                        return joint.position;
                }
            }
        }

        public readonly Score score;
        readonly ForgeShapes shapes;
        readonly GameObject owner;
        Light flash;
        readonly ForgeImpactBatch glass, solids;
        public Track Tempo { get; private set; }
        public int Refractions => glass?.Instances ?? 0;
        public int Bodies => solids?.Instances ?? 0;
        public bool NeedsOpaqueTexture => Refractions>0 || NeedsDepthTexture;
        public bool NeedsDepthTexture => screen?.Visible==true;
        public int ActiveTracks { get; private set; }
        public int Vertices => ActiveTracks==0 ? 0 : shapes.Vertices+DirectedVertices+(glass?.Vertices??0)+(solids?.Vertices??0)+(echoes?.Vertices??0);

        public ForgeDirector(GameObject owner, string json)
        {
            this.owner=owner;
            score=JsonUtility.FromJson<Score>(json);
            if (score==null || (score.version!=1 && score.version!=2 && score.version!=3 && score.version!=4) || !(score.hit>0 && score.hit<score.duration && score.duration<=30)
                || score.tracks==null || score.tracks.Length>64 || score.tracks.Length==0)
                throw new ArgumentException("Invalid combat score");
            int budget=0, optical=0, broken=0;
            bool shotTrack=false,opaqueFragments=false;
            foreach (var t in score.tracks)
            {
                if (t==null || !(t.duration>0 && t.start>=0 && t.start+t.duration<=score.duration+.0001f)
                    || t.count<1 || t.count>32 || !(t.peak>0 && t.peak<1) || !(t.power>=0 && t.power<=8)
                    || !(t.width>0 && t.width<=2 && Mathf.Abs(t.radius)<=50 && Mathf.Abs(t.height)<=50 &&
                         Mathf.Abs(t.turns)<=36 && t.stagger>=0 && t.stagger<=10)
                    || !(t.scope is "single" or "each" or "chain") ||
                    !(IsDirection(t.kind) || IsScene(t.kind) || t.kind is "stream" or "link" or "blades" or "seal" or "crown" or "plume" or "shards" or
                      "fracture" or "nova" or "sound" or "camera" or "pose" or "reaction" or "light" or "tempo" or "shot"
                      or "distort" or "shatter" or "fan" or "vortex" or "crater")
                    || !ColorUtility.TryParseHtmlString(t.color,out Color c))
                    throw new ArgumentException("Invalid combat track");
                if (score.version<2 && t.kind is "tempo" or "shot" or "distort" or "shatter" or "fan" or "vortex" or "crater")
                    throw new ArgumentException("Expected version 2 for cinematic controls");
                if (IsDirection(t.kind)) ValidateDirection(t,ref shotTrack);
                if (IsScene(t.kind)) ValidateScene(t,ref shotTrack);
                if (!string.IsNullOrEmpty(t.condition)) ValidateCondition(t);
                if (t.kind=="tempo")
                {
                    if (Tempo!=null || t.scope!="single" || !(t.freeze>=0 && t.freeze<=.14f && t.freeze<=t.duration &&
                        t.duration<=.65f && t.rate>=.12f && t.rate<=1 && Mathf.Abs(t.start-score.hit)<.00001f))
                        throw new ArgumentException("Invalid impact clock");
                    Tempo=t;
                }
                if (t.kind=="shot")
                {
                    if (shotTrack || t.scope!="single" || !(Mathf.Abs(t.orbit)<=38 && Mathf.Abs(t.pitch)<=18 &&
                        Mathf.Abs(t.bank)<=7 && Mathf.Abs(t.zoom)<=14 && Mathf.Abs(t.push)<=2.8f &&
                        t.kick>=0 && t.kick<=.44f && t.look>=0 && t.look<=1 && t.power<=1))
                        throw new ArgumentException("Invalid cinematic camera");
                    shotTrack=true;
                }
                int repeats=t.scope=="single"?1:8;
                if (t.kind=="distort")
                {
                    optical+=repeats;
                    if (optical>16 || t.mobile || !(t.style is "heat" or "shock" or "prism" or "vortex") ||
                        !(t.pixels>=0 && t.pixels<=48 && t.aspect>=.12f && t.aspect<=3 && t.radius>0 && t.radius<=12 &&
                          t.width>=.01f && t.width<=1 && t.power<=1.5f))
                        throw new ArgumentException("Invalid optical mask");
                }
                if (t.kind=="shatter")
                {
                    if (++broken>3 || !(t.split>=0 && t.split<=.85f) || !(t.style is "iron" or "obsidian" or "pearl" or "gold" || score.version==4 && t.style=="basalt"))
                        throw new ArgumentException("Invalid fracture");
                    opaqueFragments |= t.style is "obsidian" or "iron" or "basalt";
                    t.breakup=new ForgeBreak(t);
                    t.physics=null;
                }
                if (!IsDirection(t.kind) && (!IsScene(t.kind) || t.kind is "environment" or "stylize" or "surface") && !(t.kind is "sound" or "camera" or "pose" or "reaction" or "light" or "tempo" or "shot" or "distort"))
                    budget+=t.count*repeats;
                if (budget>768) throw new ArgumentException("Combat geometry budget exceeded");
                t.tint=c.linear;
            }
            if (score.version>=4) CompileControls();
            else sampleOrder=score.tracks;
            shapes=new ForgeShapes(owner);
            try
            {
                if (optical>0) glass=new ForgeImpactBatch(owner,"TFRefraction");
                if (broken>0) solids=new ForgeImpactBatch(owner,"TFFragments",!opaqueFragments);
            }
            catch { Dispose(); throw; }
        }

        public float TimeAt(float phase, float hitPhase)
        {
            if (!(hitPhase>0 && hitPhase<1)) throw new ArgumentOutOfRangeException(nameof(hitPhase));
            return phase<=hitPhase ? score.hit*(phase/hitPhase) :
                Mathf.Lerp(score.hit,score.duration,(phase-hitPhase)/(1-hitPhase));
        }

        // Passing no previous time is a silent seek. Only live forward crossings play sound.
        public void Sample(Stage stage, float phase, float hitPhase, float previous=float.PositiveInfinity)
        {
            if (stage.count<1 || stage.count>stage.targets.Length || !(phase>=0 && phase<1)) { Stop(); return; }
            bool directed=score.version>=4;
            bool explicitTime=directed && stage.presentationTime>=0 && stage.presentationTime<=score.duration;
            float now=explicitTime ? stage.presentationTime:TimeAt(phase,hitPhase);
            float before=previous<0 ? -1 : previous<phase ? TimeAt(previous,hitPhase) : float.PositiveInfinity;
            if (explicitTime && previous>=0 && previous<=phase && lastSceneTime>=0)
                before=now>lastSceneTime && now-lastSceneTime<=.22f ? lastSceneTime :
                    previous<hitPhase && phase>=hitPhase ? score.hit-.00001f : float.PositiveInfinity;
            if (directed) Prepare(stage,now);
            ActiveTracks=0;
            shapes.Begin(stage.reduced,1);
            glass?.Begin();
            solids?.Begin();
            if (flash) flash.enabled=false;
            float best=0;
            V lampPosition=default;
            Track lamp=null;
            if (score.version>=3) BeginScene(stage,now);
            else stage.forceCount=0;
            int lights=0;
            foreach (var t in sampleOrder)
            {
                if (stage.reduced && !t.mobile) continue;
                if (directed && (t.kind is "time" or "layers" || !Playback(t,stage) || stage.mutedTracks.Contains(t.id))) continue;
                if (stage.portrait)
                {
                    if (t.framing=="field") continue;
                    if (!(t.kind is "choreograph" or "secondary" or "atmosphere" or "audio") &&
                        !(t.framing is "portrait" or "both")) continue;
                }
                else if (t.framing=="portrait") continue;
                if (t.kind is "tempo" or "variant" or "force") continue;
                if (stage.solo && !(t.kind is "director" or "action" or "pose" or "reaction" or "choreograph" or "contact" or "secondary")) continue;
                if (stage.comfort && (t.kind=="sequence" || t.kind=="director" && !stage.steadyDirector)) continue;
                if (stage.comfort && (t.kind is "shot" or "camera" or "distort")) continue;
                if (t.kind=="distort" && !stage.allowRefraction) continue;
                float at=directed ? stage.clocks[t.clockSlot]:now;
                int repeat=t.scope=="single" ? 1 : stage.count;
                for (int i=0;i<repeat;i++)
                {
                    float start=t.start+t.stagger*i;
                    if (t.arrival) start+=TimeAt(stage.targets[i].arrival,hitPhase)-score.hit;
                    if (t.kind=="sound" || t.kind=="audio" && t.style=="cue")
                    {
                        if (before<start && now>=start && Passes(t,stage,i,phase))
                        {
                            if (t.kind=="sound") stage.sound?.Invoke(t.clip,t.power);
                            else stage.audio?.Invoke(t,stage.Point(t.from,i));
                        }
                        continue;
                    }
                    float u=(at-start)/t.duration;
                    if (u<0 || u>=1 || !Passes(t,stage,i,phase)) continue;
                    float weight=Mathf.SmoothStep(0,1,u<t.peak ? u/t.peak : (1-u)/(1-t.peak))*t.power;
                    ActiveTracks++;
                    if (directed && IsDirection(t.kind)) { Direct(stage,t,i,u,weight); continue; }
                    if (IsScene(t.kind)) { SampleScene(stage,t,i,u,weight,at); continue; }
                    if (t.kind=="camera") { stage.dolly?.Invoke(weight*t.height); continue; }
                    if (t.kind=="pose" || t.kind=="reaction")
                    {
                        var joint=t.kind=="pose" ? stage.joints[t.from] : stage.targets[i].reaction;
                        if (joint) stage.rotate?.Invoke(joint,new V(t.height,t.turns,t.radius)*weight);
                        continue;
                    }
                    V a=t.scope=="chain" && i>0 ? stage.Point(t.to,i-1) : stage.Point(t.from,i);
                    if (t.kind=="shot")
                    {
                        stage.shot?.Invoke(new ForgeShot(t,a+V.up*t.height,weight,stage.impactAge));
                        continue;
                    }
                    if (t.kind=="distort") { glass.Refraction(t,a,u,weight); continue; }
                    if (t.kind=="shatter") { solids.Shatter(t,a,u,stage.reduced); continue; }
                    if (t.kind=="light")
                    {
                        if (score.version>=3 && stage.illuminate!=null && lights<(stage.reduced ? 1:4) && weight>.002f)
                        {
                            stage.illuminate(a+V.up*t.height,t.tint,weight,t.radius);
                            lights++; Lights=lights;
                            continue;
                        }
                        if (score.version>=3 && stage.illuminate!=null) continue;
                        // Preserve the single light of legacy scores.
                        if (weight<=best) continue;
                        lamp=t;
                        lampPosition=a+V.up*t.height;
                        best=weight;
                        continue;
                    }
                    var destination=t.kind=="fan" && t.to=="view" ? a+stage.viewForward : stage.Point(t.to,i);
                    shapes.Combat(t,u,weight,a,destination,i,score.version>=3 ? stage:null);
                }
            }
            if (lamp!=null)
            {
                if (stage.illuminate!=null) stage.illuminate(lampPosition,lamp.tint,best,lamp.radius);
                else
                {
                    if (!flash)
                    {
                        var go=new GameObject("Combat accent");
                        go.transform.SetParent(owner.transform,false);
                        flash=go.AddComponent<Light>();
                        flash.type=LightType.Point;
                        flash.shadows=LightShadows.None;
                    }
                    flash.enabled=true;
                    flash.transform.position=lampPosition;
                    flash.color=lamp.tint.gamma;
                    flash.intensity=best;
                    flash.range=lamp.radius;
                }
            }
            if (score.version>=3) EndScene(stage,now);
            shapes.End();
            glass?.End();
            solids?.End();
        }

        public void Stop() { StopScene(); ActiveTracks=0; shapes.Hide(); glass?.Hide(); solids?.Hide(); if (flash) flash.enabled=false; }
        public void Dispose()
        {
            Stop();
            DisposeDirection();
            shapes.Dispose(); glass?.Dispose(); solids?.Dispose(); screen?.Dispose(); echoes?.Dispose();
            if (flash) ForgeRenderer.Destroy(flash.gameObject);
        }
    }
}
