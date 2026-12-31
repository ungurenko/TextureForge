using System;
using System.Collections.Generic;
using UnityEngine;
using static UnityEngine.Mathf;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // Recipe v4. The battle reports a result and a presentation timestamp. Nothing
    // here can advance simulation, spend a turn, or produce another damage event.
    public sealed partial class ForgeDirector
    {
        [Serializable] public sealed class CameraKey
        {
            public float at, mix, fov, roll, weight, fit;
            public string aim, other, eyeFrom, basis, focus;
            public float[] offset, eye;
            public bool cut;
        }
        [Serializable] public sealed class ActionKey
        {
            public float at, scale;
            public float[] move, turn, bend;
        }
        [Serializable] public sealed class TimeKey
        {
            public float at, value;
        }
        public sealed partial class Track
        {
            public CameraKey[] plans;
            public ActionKey[] blocking;
            public TimeKey[] remap;
            public string[] hide;
            public string channel, clock, playback, basis, performer, poseMode, scaleBone, pin;
            public float falloff;
            public bool plantFeet;
            public float blendIn, blendOut, horizon, span, detail, guardHeight;
            [NonSerialized] internal string scaleKey;
            [NonSerialized] internal int clockSlot;
            [NonSerialized] internal ForgeProjection projection;
        }
        public sealed partial class Stage
        {
            // Set to -1 to use the normalized action phase. Use real presentation
            // seconds when camera or FX must move during a held character pose.
            public float presentationTime=-1;
            // Hosts with a separate shake setting can retain planned cuts
            // without re-enabling roll, shake, refraction or screen flashes.
            public bool steadyDirector;
            // Occupied height at either screen edge as a fraction of the viewport.
            // Only a shot with fit > 0 should move in response to host UI.
            public float frameInset;
            public Quaternion attackAxis=Quaternion.identity;
            public Action<float> beforeCamera;
            public Transform leftFoot, rightFoot;
            public readonly HashSet<string> hidden=new HashSet<string>();
            public readonly HashSet<string> hiddenComposition=new HashSet<string>();
            internal readonly HashSet<string> mutedTracks=new HashSet<string>();
            internal readonly float[] clocks=new float[9];
            public void ClearDirection()
            {
                presentationTime=-1;
                steadyDirector=false;
                frameInset=0;
                hidden.Clear(); hiddenComposition.Clear(); mutedTracks.Clear();
            }
            public float TimeFor(string channel) => clocks[ClockSlot(channel)];
        }
        public float GuardHeight { get; private set; }
        public string Focus { get; private set; }="auto";
        ForgeWorld world;
        int nActions, nWorlds, nActors, nLayers, nTimes;
        public int Worlds { get; private set; }
        public int Projections { get; private set; }
        public int DirectedVertices { get; private set; }

        static bool IsDirection(string kind) => kind is "director" or "action" or "layers" or "time" or "actor" or "world";
        static bool BasisName(string name) => name is "actor" or "strike" or "arena" or "camera";
        static bool Anchor(string name) => name is "origin" or "cast" or "eyes" or "blade" or "contact" or "floor" or "center" or "body" or "feet" ||
            name!=null && name.Length>5 && name.Length<=85 && name.StartsWith("bone:",StringComparison.Ordinal);
        static bool Triple(float[] v,float bound) => v?.Length==3 && Abs(v[0])<=bound && Abs(v[1])<=bound && Abs(v[2])<=bound;
        static V Vec(float[] p) => new V(p[0],p[1],p[2]);
        static int ClockSlot(string key) => key switch
        {
            null or "" => 0, "caster"=>1, "weapon"=>2, "target"=>3, "camera"=>4,
            "debris"=>5, "particles"=>6, "world"=>7, "actor"=>8,
            _ => throw new ArgumentException("Unknown combat clock "+key)
        };
        static int ClockOf(Track t)
        {
            if (!string.IsNullOrEmpty(t.clock)) return ClockSlot(t.clock);
            return t.kind switch
            {
                "action"=>ClockSlot(t.performer),
                "pose" or "choreograph" or "secondary"=>1,
                "contact" when t.style is "reach" or "strike"=>2,
                "contact" when t.style=="plant"=>1,
                "contact" or "reaction"=>3,
                "director" or "shot" or "camera" or "sequence"=>4,
                "shatter" or "shards" or "fracture" or "crater"=>5,
                "world" or "surface" or "atmosphere"=>7, "actor"=>8,
                "layers" or "time" or "tempo" or "audio" or "sound" or "force" or "variant"=>0,
                _=>6
            };
        }
        static bool Ordered(float x,float last) => UnitRange(x) && (last<0 ? x==0:x>last);

        void ValidateDirection(Track t,ref bool shotTrack)
        {
            void Require(bool ok)
            {
                if (!ok) throw new ArgumentException("Invalid "+t.kind+" control: "+t.id);
            }
            Require(score.version==4 && t.power<=1 && t.framing is "portrait" or "field" or "both");
            Require(t.scope=="single" || t.kind=="action" && t.scope=="each" && t.performer=="target");
            Require(Anchor(t.from) && (!t.arrival || t.scope=="each" && t.start>=score.hit));
            if (t.kind is "director" or "time" or "layers")
                Require(t.power==1 && t.stagger==0 && !t.arrival && string.IsNullOrEmpty(t.condition));
            float prior=-1;
            switch (t.kind)
            {
                case "director":
                    Require(!shotTrack && t.plans?.Length is >=1 and <=32);
                    foreach (var k in t.plans)
                    {
                        Require(k!=null && Ordered(k.at,prior) && Anchor(k.aim) && Anchor(k.other) && BasisName(k.basis) &&
                            Triple(k.offset,12) && Triple(k.eye,45) && k.fov>=12 && k.fov<=88 && Abs(k.roll)<=65 &&
                            UnitRange(k.fit) && UnitRange(k.mix) && UnitRange(k.weight) && k.focus is "auto" or "caster" or "target" or "pair" &&
                            (string.IsNullOrEmpty(k.eyeFrom) ? Vec(k.eye).sqrMagnitude>=.039999f:Anchor(k.eyeFrom)));
                        prior=k.at;
                    }
                    shotTrack=true;
                    break;
                case "time":
                    Require(++nTimes<=12 && ClockSlot(t.channel)>0 && t.framing=="both" && t.remap?.Length is >=2 and <=32);
                    float last=0, pivot=(score.hit-t.start)/t.duration;
                    bool pinned=pivot<=.00001f || pivot>=.99999f;
                    foreach (var k in t.remap)
                    {
                        Require(k!=null && Ordered(k.at,prior) && (prior>=0 || k.value==0) && k.value>=last && k.value<=1);
                        if (Abs(k.at-pivot)<.00001f && Abs(k.value-pivot)<.00001f) pinned=true;
                        prior=k.at; last=k.value;
                    }
                    Require(pinned && prior==1 && last==1);
                    break;
                case "layers":
                    Require(++nLayers<=12 && t.hide?.Length is >=1 and <=64);
                    // Decode prefixes once. No substring allocation during playback.
                    t.jointKeys=new string[t.hide.Length];
                    for (int j=0;j<t.hide.Length;j++)
                    {
                        string id=t.hide[j];
                        Require(!string.IsNullOrEmpty(id) && id.Length<=69);
                        if (id is "composer" or "arena_fx" or "arena_lights" or "extras" or "scenery") continue;
                        Require(id.Length>6 && (id.StartsWith("track:",StringComparison.Ordinal) || id.StartsWith("layer:",StringComparison.Ordinal)));
                        string key=t.jointKeys[j]=id.Substring(6);
                        if (id[0]=='t') Require(Array.Exists(score.tracks,x=>x!=null && x.id==key &&
                            !(x.kind is "time" or "layers" or "tempo" or "variant" or "force" or "shot" or "director" or "sequence")));
                    }
                    break;
                case "world":
                    Require(++nWorlds<=3 && t.style is "forge" or "abyss" or "dawn" or "bridge" or "void" &&
                        t.blendIn>=0 && t.blendIn<=.5f && t.blendOut>=0 && t.blendOut<=.5f &&
                        t.span>=4 && t.span<=60 && Abs(t.speed)<=4 && Abs(t.horizon)<=1 && t.detail>=.1f && t.detail<=2);
                    break;
                default:
                    bool projection=t.kind=="actor";
                    Require(BasisName(t.basis) && t.performer is "caster" or "target" or "weapon" &&
                        t.blendIn>=0 && t.blendIn<=.5f && t.blendOut>=0 && t.blendOut<=.5f);
                    if (projection)
                    {
                        Require(++nActors<=4 && t.performer!="weapon" && t.style is "spirit" or "titan" or "double" && t.blocking?.Length>0);
                        Require(t.falloff>=0 && t.falloff<=12 && (string.IsNullOrEmpty(t.pin) ||
                            (t.performer=="target" ? t.pin is "feet" or "body" :
                            t.pin is "origin" or "eyes" or "cast" or "blade" || t.pin.StartsWith("bone:",StringComparison.Ordinal) && Anchor(t.pin))));
                    }
                    else
                    {
                        Require(++nActions<=10 && t.poseMode is "add" or "replace");
                        if (!string.IsNullOrEmpty(t.motion)) t.gesture=new ForgeGesture(t);
                        if (!string.IsNullOrEmpty(t.scaleBone)) t.scaleKey="bone:"+t.scaleBone;
                        Require(t.gesture!=null || t.poseMode=="add" && t.blocking?.Length>0);
                        Require(t.performer!="weapon" || t.gesture!=null || t.scaleKey!=null);
                        Require(t.performer!="target" || !t.plantFeet && t.gesture==null && t.scaleKey==null);
                    }
                    if (t.blocking==null) break;
                    Require(t.blocking.Length<=32);
                    foreach (var k in t.blocking)
                    {
                        Require(k!=null && Ordered(k.at,prior) && Triple(k.move,12) && Triple(k.turn,360) &&
                            Triple(k.bend,85) && (Vec(k.bend).sqrMagnitude==0 || !projection && t.performer=="target") &&
                            k.scale>=.3f && k.scale<=(projection?9:3));
                        prior=k.at;
                    }
                    break;
            }
        }

        static int Order(Track t) => t.kind switch
        {
            "action" when t.performer=="caster"=>0,
            "pose" or "choreograph"=>1,
            "action"=>2,
            "contact" or "reaction" or "secondary"=>3,
            "director" or "sequence" or "shot" or "camera"=>4, _=>5
        };
        Track[] sampleOrder;
        void CompileControls()
        {
            // Stable by construction: the last hand correction sees the authored
            // pose, and the camera and lighting both see the corrected sockets.
            sampleOrder=new Track[score.tracks.Length];
            var ids=new HashSet<string>();
            foreach (var t in score.tracks)
            {
                if (string.IsNullOrEmpty(t.id) || !ids.Add(t.id) ||
                    (!string.IsNullOrEmpty(t.framing) && !(t.framing is "field" or "portrait" or "both")) ||
                    (t.kind is "tempo" or "force" or "variant") && t.playback!="all")
                    throw new ArgumentException("Invalid directed cue "+t.id);
            }
            int i=0;
            for (int pass=0;pass<=5;pass++)
                foreach (var t in score.tracks)
                {
                    if (Order(t)!=pass) continue;
                    if (!(t.playback is "fast" or "full" or "all") ||
                        (!string.IsNullOrEmpty(t.clock) && t.kind is "time" or "layers" or "tempo" or "audio" or "sound" or "force" or "variant"))
                        throw new ArgumentException("Invalid playback group or clock "+t.id);
                    if (t.guardHeight!=0)
                    {
                        if (GuardHeight>0 || !(t.guardHeight>0 && t.guardHeight<=3) || t.kind!="contact" ||
                            t.style!="reach" || t.from!="cast" || t.to!="contact" || t.playback!="all" || !t.mobile)
                            throw new ArgumentException("Expected a single, all-speed guard point");
                        GuardHeight=t.guardHeight;
                    }
                    if (t.kind is "time" or "world")
                        for (int j=0;j<i;j++)
                        {
                            var p=sampleOrder[j];
                            if (t.kind!=p.kind || t.kind=="time" && t.channel!=p.channel ||
                                t.kind=="world" && p.framing!=t.framing && p.framing!="both" && t.framing!="both" ||
                                p.playback!=t.playback && p.playback!="all" && t.playback!="all") continue;
                            if (p.start<t.start+t.duration-.000001f && t.start<p.start+p.duration-.000001f)
                                throw new ArgumentException("Overlapping "+t.kind+" controls "+p.id+" and "+t.id);
                        }
                    t.clockSlot=ClockOf(t);
                    sampleOrder[i++]=t;
                }
        }
        static bool Playback(Track t,Stage s) => t.playback switch
        {
            "fast"=>s.fast || s.quick, "full"=>!s.fast && !s.quick, _=>true
        };
        static float Retime(Track t,float now)
        {
            float u=(now-t.start)/t.duration;
            for (int i=1;i<t.remap.Length;i++)
            {
                var a=t.remap[i-1]; var b=t.remap[i];
                if (b.at>=u) return t.start+t.duration*Lerp(a.value,b.value,(u-a.at)/(b.at-a.at));
            }
            return now;
        }
        // Called before the host draws its legacy layers, and again from Sample
        // so an engine that only uses the new score needs no explicit prepass.
        public void Prepare(Stage s,float now)
        {
            s.hidden.Clear(); s.hiddenComposition.Clear(); s.mutedTracks.Clear();
            for (int j=0;j<s.clocks.Length;j++) s.clocks[j]=now;
            if (score.version<4) return;
            foreach (var t in score.tracks)
            {
                if (!(t.kind is "time" or "layers") || now<t.start || now>=t.start+t.duration ||
                    !Playback(t,s) || s.reduced && !t.mobile || (s.portrait ? t.framing=="field":t.framing=="portrait")) continue;
                if (t.kind=="time") s.clocks[ClockSlot(t.channel)]=Retime(t,now);
                else for (int j=0;j<t.hide.Length;j++)
                {
                    string key=t.jointKeys[j];
                    if (key==null) s.hidden.Add(t.hide[j]);
                    else if (t.hide[j][0]=='l') s.hiddenComposition.Add(key);
                    else s.mutedTracks.Add(key);
                }
            }
        }
        public float PhaseAt(float seconds,float hitPhase) => seconds<=score.hit ?
            hitPhase*Clamp01(seconds/score.hit) : Lerp(hitPhase,1,(seconds-score.hit)/(score.duration-score.hit));

        void HideDirection()
        {
            Focus="auto";
            Worlds=Projections=DirectedVertices=0;
            world?.Hide();
            if (nActors>0) foreach (var t in score.tracks) t.projection?.Hide();
        }
        void DisposeDirection()
        {
            world?.Dispose();
            if (nActors>0) foreach (var t in score.tracks) t.projection?.Dispose();
        }
        void Direct(Stage s,Track t,int i,float u,float weight)
        {
            switch (t.kind)
            {
                case "director": CameraPlan(s,t,u); break;
                case "action": Perform(s,t,i,u); break;
                case "world":
                    weight=Envelope(t,u);
                    if (weight<.0001f || !s.lens) return;
                    world ??=new ForgeWorld(owner);
                    world.Draw(s,t,u,weight);
                    Worlds++; DirectedVertices+=world.Vertices;
                    break;
                case "actor":
                    var skin=t.performer=="target"?s.targets[i].skin:s.skin;
                    var root=t.performer=="target"?s.targets[i].root:s.actor;
                    weight=Envelope(t,u);
                    if (weight<.0005f || !skin || !skin.sharedMesh || !root) return;
                    var pose=Block(t,u);
                    t.projection ??=new ForgeProjection(owner);
                    var axis=Basis(s,t.basis);
                    var where=s.Point(t.from,i)+axis*pose.move;
                    V pin=string.IsNullOrEmpty(t.pin) ? root.position:s.Point(t.pin,i);
                    t.projection.Draw(skin,pin,where,WorldTurn(axis,pose.turn),pose.scale,t,weight,u,
                        t.performer=="target"?s.targets[i].projectionPaint:s.projectionPaint);
                    Projections++; DirectedVertices+=t.projection.Vertices;
                    break;
            }
        }
    }
}
