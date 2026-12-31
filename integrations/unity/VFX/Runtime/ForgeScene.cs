using System;
using UnityEngine;
using static UnityEngine.Mathf;
using V = UnityEngine.Vector3;

namespace TextureForge.VFX
{
    // One world-space query shared by joint responses, trajectories and environment.
    // Time is supplied by the score, so a paused or sought sample never integrates twice.
    public readonly struct ForgeField
    {
        readonly ForgeDirector.Track t;
        readonly V center, direction;
        readonly float local;

        internal ForgeField(ForgeDirector.Track t,V center,float elapsed)
        {
            this.t=t;
            this.center=center+V.up*t.height;
            direction=t.axisVector;
            local=elapsed;
        }

        public V At(V position,float lag=0)
        {
            float age=local-lag;
            if (age<0 || age>=t.duration) return V.zero;
            V d=position-center;
            float radius=d.magnitude;
            if (radius>t.radius) return V.zero;
            V normal=d/Max(radius,.001f);
            V tangent=V.Cross(direction,normal);
            float gain=t.power*Pow(1-radius/t.radius,t.decay);
            float u=age/t.duration;
            float pulse=SmoothStep(0,1,u<t.peak ? u/t.peak : (1-u)/(1-t.peak));
            float phase=t.speed*age;
            switch (t.style)
            {
                case "shock":
                    float band=(radius-phase)/Max(.18f,t.width*5);
                    return (normal+direction*.52f)*gain*Exp(-band*band)*(1-u)*Min(1,age*55);
                case "vortex": return (tangent*(.82f+.18f*Cos(phase-radius))-.74f*normal+direction*.21f)*gain*pulse;
                case "rise": return (direction+tangent*.29f*Sin(phase))*gain*pulse;
                case "wind": return direction*gain*pulse*(.84f+.16f*Sin(phase+radius*2.7f));
                case "gravity": return -normal*gain*pulse;
                case "pressure": return -direction*V.Dot(direction,normal)*gain*pulse;
                default: return normal*gain*pulse;
            }
        }
    }

    public sealed partial class ForgeDirector
    {
        [Flags] public enum Result
        {
            None=0, Normal=1, Critical=2, Absorbed=4, Broken=8, Resisted=16,
            Lethal=32, Last=64, Revive=128, Burning=256, Feed=512, Missed=1024, Blocked=2048, Healed=4096, DefenseDown=8192
        }

        [Serializable] public sealed class LensKey
        {
            public float at, height, pitch, bank, push, orbit, zoom, look, kick, focus, blur;
            public string from, transition;
            public bool cut;
        }

        public sealed partial class Track
        {
            public string root, mid, tip, condition, motion, framing;
            public int strikeFrame, minimum;
            public string[] bones, include;
            public float[] axis;
            public LensKey[] shots;
            public bool invert;
            public float reach, lag, frequency, damping, swing, decay, speed, depth, persist, pivot;
            public float exposure, saturation, fog, shafts, shadow, tintAmount, glow;
            public float pan, spatial, reverb, cutoff, bass, ambience, voice, effects, music;
            [NonSerialized] internal V axisVector;
            [NonSerialized] internal ForgeGesture gesture;
            [NonSerialized] internal string[] jointKeys;
            [NonSerialized] internal string firstJoint, middleJoint, lastJoint;
            [NonSerialized] internal V lockPoint;
            [NonSerialized] internal bool locked;
            [NonSerialized] internal ForgeTrail trail;
        }

        public sealed partial class Stage
        {
            public Action<Transform> preserve;
            public Action<SkinnedMeshRenderer,float,Color> materialize;
            public Action cut;
            public Action<Stage> refreshSockets;
            public Action<Track,V> audio;
            public Action<Track,float> mix;
            public ForgeGround ground;
            public Camera lens;
            public Transform actor;
            public SkinnedMeshRenderer skin;
            public bool solo, awake, quick, fast, portrait;
            internal bool separate;
            public V right=V.right;
            public int revivals, fuel;
            public readonly ForgeField[] forces=new ForgeField[8];
            public int forceCount;
            public V ForceAt(V world,float lag=0)
            {
                V force=default;
                for (int j=0;j<forceCount;j++) force+=forces[j].At(world,lag);
                return V.ClampMagnitude(force,3.8f);
            }
        }

        public int Forces { get; private set; }
        public int Fields { get; private set; }
        public int Branches { get; private set; }
        public int Choreography { get; private set; }
        public int Plans { get; private set; }
        public int Lights { get; private set; }
        public int Surfaces { get; private set; }
        public float ContactError { get; private set; }=-1;
        public float FootError { get; private set; }=-1;
        public float JointStep { get; private set; }=-1;
        readonly Track view=new Track();
        ForgeScreen screen;
        ForgeEcho echoes;
        float lastSceneTime=-1;
        int priorPlan;
        int nForces, nGestures, nChains, nSurfaces, nAir, nWeather, nImpacts, nMix, nHistories;
        readonly ForgeGrade grade=new ForgeGrade();

        static bool IsScene(string kind) => kind is "choreograph" or "contact" or "force" or "secondary"
            or "environment" or "surface" or "sequence" or "atmosphere" or "stylize" or "audio" or "variant";

        void ValidateCondition(Track t)
        {
            bool early=t.condition is "base" or "awakened" or "burning";
            if (t.condition=="ignited" && score.version<4)
                throw new ArgumentException("Ignition results need a directed score");
            if (score.version<3 || t.minimum<1 || t.minimum>32 ||
                t.kind is "tempo" or "force" or "sequence" or "shot" ||
                !early && (t.start<score.hit-.00001f || !(t.condition is "normal" or "critical" or "absorbed" or
                    "broken" or "resisted" or "lethal" or "last" or "revive" or "single_revive" or
                    "group_revive" or "ignited" or "feed" or "missed" or "blocked" or "healed" or "defense_down")))
                throw new ArgumentException("Invalid outcome rule on "+t.id);
        }

        static bool UnitRange(float value) => value>=0 && value<=1;

        void ValidateScene(Track t,ref bool shotTrack)
        {
            if (score.version<3) throw new ArgumentException("Expected version 3 scene");
            if (t.scope!="single" && t.kind is "force" or "sequence" or "atmosphere" or "secondary" or "choreograph" or "variant")
                throw new ArgumentException("Scene-wide track requires a single source");
            if (!string.IsNullOrEmpty(t.framing) && !(t.framing is "portrait" or "both" or "field"))
                throw new ArgumentException("Invalid shot selection");
            if (t.framing=="portrait" && (t.scope!="single" || t.arrival || t.from is "center" or "body" or "floor" or "contact" or "feet"))
                throw new ArgumentException("Portrait tracks require caster anchors");
            if (t.kind is "environment" or "force" or "surface" or "stylize" && !(t.radius>=.02f && t.radius<=22))
                throw new ArgumentException("Scene radius");
            if (t.style is "temper" or "spatter" && score.version<4) throw new ArgumentException("Expected version 4 accent");
            if (t.kind=="choreograph")
            {
                if (++nGestures>3 || t.power>1.35f || t.duration<.4f || t.duration>5) throw new ArgumentException("Choreography budget");
                t.gesture=new ForgeGesture(t); t.motion=null;
            }
            if (t.kind=="environment" && (++nWeather>12 || !(t.style is "dust" or "ash" or "stones" or
                "bubbles" or "plumes" or "sparks" or "flames" or "chains" or "cloth" or "leaves" or "rain" or
                "leviathan" or "feather" or "slabs" or "rosette" or "eruption" or "corona" or "spatter")))
                throw new ArgumentException("Invalid environment");
            if (t.kind=="surface" && (++nSurfaces>8 || !(t.depth>=0 && t.depth<=.65f && t.persist>=0 && t.persist<=12) ||
                !(t.style is "scorch" or "lava" or "frost" or "storm" or "water" or "void" or "light" or "earth" or "steam")))
                throw new ArgumentException("Invalid surface");
            if (t.kind=="atmosphere" && (++nAir>4 || !(t.exposure>=-2.5f && t.exposure<=2 && t.saturation>=0 &&
                t.saturation<=2 && UnitRange(t.tintAmount) && UnitRange(t.glow) && UnitRange(t.shadow) &&
                UnitRange(t.fog) && UnitRange(t.shafts) && t.power<=1) ||
                !(t.style is "air" or "furnace" or "deep" or "dawn" or "foundry" or "storm" or "frost")))
                throw new ArgumentException("Invalid atmosphere");
            if (t.kind=="audio")
            {
                bool Bus(float v)=>v>=0 && v<=1.25f;
                if (!(t.pitch>=.45f && t.pitch<=2 && Abs(t.pan)<=1 && UnitRange(t.spatial) && UnitRange(t.reverb) &&
                    UnitRange(t.bass) && t.cutoff>=200 && t.cutoff<=22000 && t.power<=1.5f &&
                    Bus(t.music) && Bus(t.effects) && Bus(t.voice) && Bus(t.ambience)))
                    throw new ArgumentException("Invalid sound mix");
                if (t.style=="mix" ? ++nMix>1 || t.scope!="single" || !string.IsNullOrEmpty(t.clip) :
                    t.style!="cue" || string.IsNullOrWhiteSpace(t.clip))
                    throw new ArgumentException("Expected a single mix or named clip");
            }
            if (t.kind=="stylize")
            {
                if (t.power>2 || !(t.style is "impact" or "smear" or "echo" or "speed" or "trail" or "rim" or
                    "dissolve" or "stretch" or "fissure" or "sunder" or "ward" or "heat" or "temper"))
                    throw new ArgumentException("Invalid accent");
                if (t.style=="impact" && (++nImpacts>1 || t.duration<.015f || t.duration>.1f || t.scope!="single" ||
                    t.framing=="portrait" || Abs(t.start-score.hit)>.00001f))
                    throw new ArgumentException("Invalid impact accent");
                if (t.style is "smear" or "echo" or "trail" && (++nHistories>4 || t.scope!="single" ||
                    t.style=="echo" && t.count>4 || t.style=="smear" && t.count>9))
                    throw new ArgumentException("Invalid trail history");
            }
            if (t.kind=="contact")
            {
                t.firstJoint="bone:"+t.root; t.middleJoint="bone:"+t.mid; t.lastJoint="bone:"+t.tip;
                if (!(t.reach>=0 && t.reach<=2 && t.power<=1) || !(t.style is "reach" or "plant" or "strike" or
                    "brace" or "lift" or "pull" or "kneel" or "glance")) throw new ArgumentException("Contact limit");
                if (t.style is "reach" or "plant" && (t.scope!="single" || string.IsNullOrEmpty(t.root) ||
                    string.IsNullOrEmpty(t.mid) || string.IsNullOrEmpty(t.tip) || t.root==t.tip || t.root==t.mid || t.mid==t.tip))
                    throw new ArgumentException("Expected a limb chain");
            }
            if (t.kind=="secondary" || t.kind=="force")
            {
                if (t.axis==null || t.axis.Length!=3) throw new ArgumentException("Missing field direction");
                t.axisVector=new V(t.axis[0],t.axis[1],t.axis[2]).normalized;
                if (!(t.axisVector.sqrMagnitude>.99f)) throw new ArgumentException("Field direction");
                if (t.kind=="force" && (++nForces>8 || !(t.speed>=.1f && t.speed<=100 && t.decay>=.1f && t.decay<=6)
                    || !(t.style is "gravity" or "shock" or "vortex" or "pressure" or "rise" or "wind" or "repel")))
                    throw new ArgumentException("Force budget exceeded");
                if (t.kind=="secondary")
                {
                    if (++nChains>8 || t.bones==null || t.bones.Length==0 || t.bones.Length>48 ||
                        !(t.lag>=0 && t.lag<=.45f && t.swing>=0 && t.swing<=45 && t.frequency>=.1f && t.frequency<=12 &&
                          t.damping>=.1f && t.damping<=18)) throw new ArgumentException("Invalid secondary motion");
                    t.jointKeys=Array.ConvertAll(t.bones,x=>"bone:"+x);
                }
            }
            if (t.kind=="sequence")
            {
                if (shotTrack || t.shots==null || t.shots.Length<1 || t.shots.Length>12 || t.shots[0]==null || t.shots[0].at!=0 || t.power>1)
                    throw new ArgumentException("Invalid shot sequence");
                float prior=-1;
                foreach (var k in t.shots)
                {
                    if (k==null || !(k.at>prior && k.at<=1 && k.focus>=0 && k.focus<=40 && k.height>=-4 && k.height<=8 && Abs(k.orbit)<=44 && Abs(k.pitch)<=23 && Abs(k.bank)<=8 &&
                        Abs(k.push)<=4 && Abs(k.zoom)<=16 && k.look>=0 && k.look<=1 && k.kick>=0 && k.kick<=.44f &&
                        k.blur>=0 && k.blur<=1)) throw new ArgumentException("Invalid lens key");
                    prior=k.at;
                }
                shotTrack=true;
            }
            if (t.kind=="stylize" && t.style is "trail" or "smear") t.trail=new ForgeTrail();
        }

        public static bool Matches(Track t,Stage stage,int i,float phase)
        {
            if (string.IsNullOrEmpty(t.condition)) return true;
            bool ok=false;
            if (t.condition=="awakened") ok=stage.awake;
            else if (t.condition=="base") ok=!stage.awake;
            else if (t.condition=="burning")
            {
                if (t.scope=="single") ok=stage.fuel>=t.minimum;
                else if (i>=0 && i<stage.count) ok=stage.targets[i].burns>=t.minimum;
                else return false;
            }
            else
            {
                if (stage.count<1 || i<0 || i>=stage.count) return false;
                int first=t.scope=="single" ? 0 : i;
                int end=t.scope=="single" ? stage.count : i+1;
                int matches=0, arrived=0;
                for (int j=first;j<end;j++)
                {
                    if (stage.targets[j].result==Result.None || phase+.00001f<stage.targets[j].arrival) continue;
                    arrived++;
                    Result r=stage.targets[j].result;
                    Result flag=t.condition switch
                    {
                        "critical"=>Result.Critical, "absorbed"=>Result.Absorbed, "broken"=>Result.Broken,
                        "resisted"=>Result.Resisted, "lethal"=>Result.Lethal, "last"=>Result.Last,
                        "revive" or "single_revive" or "group_revive"=>Result.Revive,
                        "blocked"=>Result.Blocked, "ignited"=>Result.Burning, "feed"=>Result.Feed, "missed"=>Result.Missed,
                        "defense_down"=>Result.DefenseDown, "healed"=>Result.Healed, "normal"=>Result.Normal, _=>Result.None
                    };
                    if ((r&flag)!=0) matches++;
                }
                if (arrived==0) return false;
                // A negative global branch cannot announce that nothing hit
                // while the front is still on its way to the remaining actors.
                if (t.invert && t.scope=="single" && arrived<end && matches+end-arrived>=t.minimum)
                    return false;
                ok=matches>=t.minimum;
                if (t.condition=="single_revive") ok&=stage.revivals==1;
                if (t.condition=="group_revive") ok&=stage.revivals>=2;
            }
            return ok!=t.invert;
        }

        bool Passes(Track t,Stage stage,int i,float phase)
        {
            if (string.IsNullOrEmpty(t.condition)) return true;
            bool ok=Matches(t,stage,i,phase);
            if (ok) Branches++;
            return ok;
        }

        void StopScene()
        {
            lastSceneTime=-1;
            priorPlan=0;
            Forces=Fields=Branches=Choreography=Plans=Lights=Surfaces=0;
            JointStep=ContactError=FootError=-1;
            echoes?.Reset(); screen?.Hide(); HideDirection();
            foreach (var t in score.tracks)
            {
                t.locked=false;
                t.gesture?.Reset();
                t.trail?.Reset();
            }
        }

        void BeginScene(Stage s,float now)
        {
            if (now<lastSceneTime-.0001f || now-lastSceneTime>.22f) StopScene();
            lastSceneTime=now;
            s.forceCount=0;
            Fields=Branches=Choreography=Plans=Lights=Surfaces=0;
            JointStep=ContactError=FootError=-1;
            grade.Reset();
            if (score.version>=4) HideDirection();
            echoes?.Begin();
            foreach (var t in score.tracks)
            {
                if (t.kind!="force" || now<t.start || now>t.start+t.duration+.45f || s.reduced && !t.mobile) continue;
                s.forces[s.forceCount++]=new ForgeField(t,s.Point(t.from,0),now-t.start);
            }
            Forces=s.forceCount;
        }

        void SampleScene(Stage s,Track t,int i,float u,float weight,float now)
        {
            V a=s.Point(t.from,i);
            switch (t.kind)
            {
                case "choreograph":
                    JointStep=Max(JointStep,t.gesture.Apply(s,u,t.power*(s.fast?.54f:1)));
                    s.refreshSockets?.Invoke(s);
                    Choreography++;
                    break;
                case "contact": Contact(s,t,i,weight); break;
                case "secondary": Pendulum(s,t,now-t.start,weight*(s.fast?.65f:1)); break;
                case "environment":
                    shapes.Weather(s,t,u,weight,a);
                    Fields++; break;
                case "surface":
                    if (s.ground!=null) s.ground.Mark(t,i,a,u,weight);
                    else shapes.Terrain(t,a,u,weight);
                    Surfaces++; break;
                case "sequence":
                    if (!s.portrait && !s.fast) Sequence(s,t,u,weight); break;
                case "atmosphere":
                    if (!s.comfort && !s.reduced) grade.Set(t,weight,a);
                    if (s.reduced || s.comfort) shapes.Shafts(s,t,a,u,weight);
                    break;
                case "stylize":
                    if (t.style=="stretch")
                    {
                        var root=t.scope=="each" ? s.targets[i].root:s.actor;
                        if (!root || s.preserve==null) break;
                        s.preserve(root);
                        float scale=1+Clamp(t.height*weight,-.24f,.24f);
                        root.localScale=V.Scale(root.localScale,new V(1/Sqrt(scale),scale,1/Sqrt(scale)));
                    }
                    else if (t.style=="impact")
                    {
                        if (!s.comfort && !s.reduced && s.impactAge>=0 && s.impactAge<t.duration)
                            grade.Impact(t,1-s.impactAge/t.duration,a,score.version>=4);
                    }
                    else if (t.style=="echo")
                    {
                        if (!s.reduced && !s.comfort && s.lens && s.skin)
                        {
                            echoes??=new ForgeEcho(owner);
                            echoes.Sample(s,t,now,weight);
                        }
                    }
                    else if (t.style=="smear" || t.style=="trail")
                        t.trail.Draw(shapes,s,t,now,a,s.Point(t.to,i),weight);
                    else if (t.style=="sunder" || t.style=="ward")
                        shapes.Armor(s,t,a,u,weight);
                    else if (t.style=="speed")
                    {
                        if (!s.comfort) shapes.Speed(s,t,a,u,weight);
                    }
                    else
                    {
                        if (t.style=="dissolve" && !s.reduced && !s.comfort)
                            s.materialize?.Invoke(t.scope=="each"?s.targets[i].skin:s.skin,u,t.tint);
                        if (!s.reduced && !s.comfort) grade.Highlight(s,t,i,a,weight,u);
                        else shapes.Aura(s,t,a,u,weight);
                    }
                    break;
                case "audio":
                    if (t.style=="mix") s.mix?.Invoke(t,Clamp01(weight));
                    break;
            }
        }

        void EndScene(Stage s,float now)
        {
            if (grade.Active && s.lens && !s.reduced && !s.comfort && !s.solo)
            {
                screen??=new ForgeScreen(owner);
                screen.Draw(s,grade,now);
            }
            else screen?.Hide();
            echoes?.End();
        }

        void Sequence(Stage s,Track t,float u,float weight)
        {
            int k=0;
            while (k+1<t.shots.Length && t.shots[k+1].at<=u) k++;
            Plans=k+1;
            var a=t.shots[k]; var b=t.shots[Min(k+1,t.shots.Length-1)];
            if (a.cut && priorPlan!=Plans) s.cut?.Invoke();
            priorPlan=Plans;
            float f=b.cut ? 0:SmoothStep(0,1,InverseLerp(a.at,b.at,u));
            V At(LensKey shot) => s.Point(string.IsNullOrEmpty(shot.from)?t.from:shot.from,0)+V.up*shot.height;
            V point=V.Lerp(At(a),At(b),f);
            view.push=Lerp(a.push,b.push,f); view.zoom=Lerp(a.zoom,b.zoom,f);
            view.pitch=Lerp(a.pitch,b.pitch,f); view.bank=Lerp(a.bank,b.bank,f);
            view.orbit=Lerp(a.orbit,b.orbit,f); view.look=Lerp(a.look,b.look,f);
            view.kick=Lerp(a.kick,b.kick,f);
            float gain=weight*(s.quick ? .52f:1);
            s.separate=true;
            try { s.shot?.Invoke(new ForgeShot(view,point,gain,s.impactAge)); }
            finally { s.separate=false; }
            if (!s.lens) return;
            s.viewForward=s.lens.transform.forward;
            s.right=s.lens.transform.right;
            if (s.quick) return;
            float focus=Lerp(a.focus,b.focus,f);
            grade.focus=focus>0 ? focus:V.Dot(point-s.lens.transform.position,s.viewForward);
            grade.blur=Lerp(a.blur,b.blur,f)*gain;
            var nearest=Abs(u-a.at)<Abs(u-b.at)?a:b;
            if (nearest.cut && nearest.at>0)
                grade.Transition(nearest.transition,(u-nearest.at)*t.duration);
        }
    }
}
