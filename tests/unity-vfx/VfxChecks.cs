// Copied only to the isolated project by tests/unity-vfx/run.sh.
using System;
using System.IO;
using System.Linq;
using TextureForge.VFX;
using TextureForge.VFX.Editor;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEditor.Rendering;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;
using Object = UnityEngine.Object;

#if UNITY_6000_7_OR_NEWER
[Unity.Scripting.LifecycleManagement.NoAutoStaticsCleanup]
#endif
public static class VfxChecks
{
    private static Camera camera;
    private static string renders;
    private static readonly Color Night = new Color(.057f, .073f, .117f);
    private const string Source = "Assets/Exports/";

    private static void Lab()
    {
        string path = Environment.GetEnvironmentVariable("TF_LAB");
        Check(!string.IsNullOrEmpty(path) && Path.Combine(path, "Unity", "Assets") == Application.dataPath,
            "Run in the disposable TF_LAB project only.");
        renders = Path.Combine(path, "renders");
        Directory.CreateDirectory(renders);
    }

    private static void Check(bool flag, string message)
    {
        if (!flag) throw new InvalidOperationException(message);
    }

    public static void Prepare()
    {
        Lab();
        PlayerSettings.colorSpace = ColorSpace.Linear;
        AssetDatabase.SaveAssets();
    }

    private static void Studio()
    {
        Lab();
        Check(QualitySettings.activeColorSpace == ColorSpace.Linear, "Use linear rendering.");
        EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        ShaderUtil.allowAsyncCompilation = false;
        const string asset = "Assets/Studio.asset";
        var pipeline = AssetDatabase.LoadAssetAtPath<UniversalRenderPipelineAsset>(asset);
        if (!pipeline)
        {
            var renderer = ScriptableObject.CreateInstance<UniversalRendererData>();
            AssetDatabase.CreateAsset(renderer, "Assets/StudioRenderer.asset");
            pipeline = ScriptableObject.CreateInstance<UniversalRenderPipelineAsset>();
            var settings = new SerializedObject(pipeline);
            var list = settings.FindProperty("m_RendererDataList");
            list.arraySize = 1;
            list.GetArrayElementAtIndex(0).objectReferenceValue = renderer;
            settings.ApplyModifiedPropertiesWithoutUndo();
            AssetDatabase.CreateAsset(pipeline, asset);
        }
        pipeline.msaaSampleCount = 4;
        GraphicsSettings.defaultRenderPipeline = pipeline;
        QualitySettings.renderPipeline = pipeline;
        AssetDatabase.SaveAssets();
        camera = new GameObject("Camera").AddComponent<Camera>();
        camera.orthographic = true;
        camera.allowMSAA = true;
        camera.clearFlags = CameraClearFlags.SolidColor;
        camera.backgroundColor = Night;
        camera.nearClipPlane = .005f;
        camera.farClipPlane = 100;
        camera.GetUniversalAdditionalCameraData().renderPostProcessing = false;
    }

    private static Color32[] Render(string path, Vector3 focus, float halfHeight, float yaw = 0, float pitch = 13, int width = 576)
    {
        camera.transform.rotation = Quaternion.Euler(pitch, yaw, 0);
        camera.transform.position = focus - camera.transform.forward * (halfHeight * 6);
        camera.orthographicSize = halfHeight;
        var target = RenderTexture.GetTemporary(width, width, 24, RenderTextureFormat.ARGB32, RenderTextureReadWrite.Default, 4);
        var previous = RenderTexture.active;
        var image = new Texture2D(width, width, TextureFormat.RGB24, false);
        try
        {
            camera.targetTexture = target;
            var request = new UniversalRenderPipeline.SingleCameraRequest { destination = target };
            RenderPipeline.SubmitRenderRequest(camera, request);
            RenderPipeline.SubmitRenderRequest(camera, request);
            RenderTexture.active = target;
            image.ReadPixels(new Rect(0, 0, width, width), 0, 0);
            image.Apply();
            File.WriteAllBytes(Path.Combine(renders, path + ".png"), image.EncodeToPNG());
            Color32[] pixels = image.GetPixels32();
            Check(pixels.Count(p => p.r > 245 && p.g < 10 && p.b > 245) < 20, "Error shader " + path);
            return pixels;
        }
        finally
        {
            RenderTexture.active = previous;
            camera.targetTexture = null;
            RenderTexture.ReleaseTemporary(target);
            Object.DestroyImmediate(image);
        }
    }

    private static void CheckShaders()
    {
        foreach (string name in new[] { "Layers", "Orb", "Facet", "Shield", "Composer", "Fragments", "Refraction", "Stage", "Echo", "World", "Projection", "Matte" })
        {
            var shader = Resources.Load<Shader>((name is "Composer" or "Refraction" or "Fragments" or "Stage" or "Echo" or "World" or "Projection" or "Matte" ? "TF" : "TFVfx") + name);
            Check(shader && shader.isSupported && !ShaderUtil.ShaderHasError(shader),
                name + " shader " + (shader ? string.Join("\n", ShaderUtil.GetShaderMessages(shader).Select(m => m.message)) : "missing"));
        }
    }

    private static void Combat()
    {
        var root = new GameObject("Combat lab");
        try
        {
            using var director = new ForgeDirector(root, File.ReadAllText("Assets/Storm.json"));
            var stage = new ForgeDirector.Stage { count = 2, cast = new Vector3(-1, 1, 0) };
            for (int i = 0; i < stage.count; i++)
            {
                var p = new Vector3(.5f + i, 0, i * .4f);
                stage.targets[i] = new ForgeDirector.Target { feet = p, body = p + Vector3.up, arrival = .48f };
            }
            Check(Mathf.Approximately(director.TimeAt(.48f, .48f), 1.15f), "Missed hit");
            Color32[] Picture(string name) => Render("storm-" + name, Vector3.up * .83f, 3.8f);
            director.Sample(stage, .55f, .48f);
            var pixels = Picture("first");
            int vertices = director.Vertices;
            Check(vertices > 0 && director.ActiveTracks >= 3, "Missing combat geometry");
            director.Sample(stage, .2f, .48f);
            director.Sample(stage, .55f, .48f);
            Check(pixels.SequenceEqual(Picture("seek")), "Combat seek diverged");
            stage.reduced = true;
            director.Sample(stage, .55f, .48f);
            Check(director.Vertices > 0 && director.Vertices <= vertices, "Mobile combat budget");
            Picture("mobile");
            director.Stop();
            Check(pixels.Zip(Picture("off"), (x,y) => !x.Equals(y)).Count(d => d) > 400, "Combat invisible");
        }
        finally { Object.DestroyImmediate(root); }
        Debug.Log("TF_PASS Combat hit, chain, deterministic seek, mobile and stop.");
    }

    private static void Impact()
    {
        if (!File.Exists("Assets/Impact.json")) return;
        var root = new GameObject("Impact lab");
        var optics = camera.GetUniversalAdditionalCameraData();
        try
        {
            using var director = new ForgeDirector(root, File.ReadAllText("Assets/Impact.json"));
            var clock = new ForgeImpactClock();
            foreach (var hz in new[] { 24, 30, 60, 120 })
            {
                clock.Trigger(director);
                float elapsed = 0;
                for (int i=0;i<hz;i++) elapsed += clock.Advance(1f / hz);
                Check(Mathf.Abs(elapsed - .86145f) < .00001f, "Frame-rate dependent impact");
            }
            clock.Trigger(director);
            Check(clock.Advance(.075f)==0 && clock.Holding, "Contact boundary must still be held");
            Check(clock.Advance(1f/60)>0 && !clock.Holding, "Held the first release sample");
            clock.Trigger(director);
            Check(clock.Advance(.06f)==0 && clock.Holding, "Lost hold");
            Check(clock.Advance(0)==0 && clock.Holding, "Paused clock advanced");
            Check(clock.Advance(.04f)>0 && !clock.Holding, "Lost partial step");
            Check(clock.Advance(.03f,false)==.03f && clock.Age<0, "Skip did not release hold");
            var stage = new ForgeDirector.Stage { count = 1, allowRefraction = true,
                eyes = new Vector3(-1,1,0), cast = new Vector3(-1,1,0), impactAge=.05f };
            stage.targets[0] = new ForgeDirector.Target { body = Vector3.up, arrival = .48f };
            camera.orthographic = false;
            camera.fieldOfView = 42;
            camera.transform.SetPositionAndRotation(new Vector3(0,1,-7), Quaternion.identity);
            var custom = camera.projectionMatrix;
            custom.m02 = .0625f;
            camera.projectionMatrix = custom;
            var baseline = new ForgeLensState(camera);
            stage.shot = shot => shot.Apply(camera,stage);
            director.Sample(stage,.48f,.48f);
            Check(Vector3.Distance(camera.transform.position,baseline.position)>.35f &&
                  camera.projectionMatrix.m02==custom.m02, "Missing camera motion or changed principal point");
            baseline.Restore(camera);
            Check(camera.transform.position==baseline.position && camera.projectionMatrix==baseline.projection,
                  "Lens not restored");
            var shot = director.score.tracks.First(t => t.kind == "shot");
            float pitch = shot.pitch;
            shot.pitch=16;
            stage.cameraCeiling=1.2f;
            director.Sample(stage,.48f,.48f);
            Check(camera.transform.position.y<=1.20001f && camera.transform.position.y>1.01f, "Host ceiling ignored");
            baseline.Restore(camera);
            stage.cameraCeiling=float.PositiveInfinity;
            shot.pitch=pitch;
            stage.comfort=true;
            director.Sample(stage,.48f,.48f);
            Check(camera.transform.position==baseline.position && camera.projectionMatrix==baseline.projection &&
                  !director.NeedsOpaqueTexture, "Camera or copy leaked through reduced motion");
            stage.comfort=false;
            stage.shot=null;
            camera.ResetProjectionMatrix();
            camera.orthographic=true;
            optics.requiresColorOption=CameraOverrideOption.On;
            Color32[] Picture(string name) => Render("impact-"+name,Vector3.up*.57f,3.15f,25,26);
            director.Sample(stage,.53f,.48f);
            Check(director.Bodies==18 && director.NeedsOpaqueTexture, "Missing debris or refraction");
            var pixels=Picture("first");
            director.Sample(stage,.72f,.48f);
            director.Sample(stage,.53f,.48f);
            Check(pixels.SequenceEqual(Picture("seek")), "Impact seek diverged");
            stage.comfort=true;
            director.Sample(stage,.53f,.48f);
            Check(!director.NeedsOpaqueTexture && director.Bodies==18, "Reduced motion override");
            var plain=Picture("no-glass");
            Check(pixels.Zip(plain,(x,y)=>!x.Equals(y)).Count(d=>d)>80, "Inactive refraction");
            stage.comfort=false;
            stage.reduced=true;
            director.Sample(stage,.53f,.48f);
            Check(!director.NeedsOpaqueTexture && director.Bodies>0, "Mobile refraction copy");
            director.Stop();
            Check(director.Bodies==0 && director.Vertices==0 && !director.NeedsOpaqueTexture, "Stale geometry");
            Debug.Log("TF_PASS Cinematic clock, lens restore, fracture seek, distortion, mobile and comfort.");
        }
        finally
        {
            optics.requiresColorOption=CameraOverrideOption.UsePipelineSettings;
            camera.orthographic=true;
            camera.ResetProjectionMatrix();
            Object.DestroyImmediate(root);
        }
    }

    private static void Scenes()
    {
        var root=new GameObject("Combat Studio 1.0 lab");
        var optics=camera.GetUniversalAdditionalCameraData();
        try
        {
            using var scene=new ForgeDirector(root,File.ReadAllText("Assets/Tempest.json"));
            using var ground=new ForgeGround(root);
            var stage=new ForgeDirector.Stage { count=2, ground=ground, lens=camera,
                cast=new Vector3(-1,1,0), eyes=new Vector3(-1,1.5f,0), origin=Vector3.left,
                center=Vector3.zero, impactAge=.11f };
            stage.targets[0]=new ForgeDirector.Target { body=Vector3.up,arrival=.48f,
                result=ForgeDirector.Result.Critical|ForgeDirector.Result.Broken };
            stage.targets[1]=new ForgeDirector.Target { body=new Vector3(.94f,1,0),feet=Vector3.right,
                arrival=.59f,result=ForgeDirector.Result.Revive|ForgeDirector.Result.Healed };
            var filter=scene.score.tracks.Single(t=>t.id=="sparks");
            Check(!ForgeDirector.Matches(filter,stage,0,.4f),"Predicted an unplayed outcome");
            Check(ForgeDirector.Matches(filter,stage,0,.49f) && !ForgeDirector.Matches(filter,stage,1,.6f),"Critical event leaked to neighbours");
            var gate=new ForgeDirector.Track { condition="single_revive", minimum=1, scope="single" };
            stage.revivals=1;
            Check(!ForgeDirector.Matches(gate,stage,0,.50f) && ForgeDirector.Matches(gate,stage,0,.6f),"Wave arrival ignored");
            gate.condition="group_revive";
            Check(!ForgeDirector.Matches(gate,stage,0,.6f),"Single revival started a choir");
            stage.revivals=2;
            Check(ForgeDirector.Matches(gate,stage,0,.6f),"Missing choir");
            stage.targets[0].result=ForgeDirector.Result.None;
            gate.condition="critical"; gate.invert=true;
            Check(!ForgeDirector.Matches(gate,stage,0,.5f),"Negation fired before resolution");
            stage.targets[0].result=ForgeDirector.Result.Critical;
            gate.condition="broken";
            Check(!ForgeDirector.Matches(gate,stage,0,.50f) && ForgeDirector.Matches(gate,stage,0,.6f),
                "Inverted group cue fired before the final arrival");
            gate.condition="burning"; gate.minimum=2; gate.invert=false;
            stage.fuel=2;
            Check(ForgeDirector.Matches(gate,stage,0,0),"Missing pre-cast fuel");
            gate.scope="each";
            stage.targets[1].burns=2;
            Check(!ForgeDirector.Matches(gate,stage,0,0) && ForgeDirector.Matches(gate,stage,1,0),"Fuel leaked between units");
            optics.requiresDepthOption=optics.requiresColorOption=CameraOverrideOption.On;
            // Screen-space projection is part of the input. Set exactly the
            // same lens as Picture before the first sample, as on a seek.
            camera.transform.rotation=Quaternion.Euler(10,22,0);
            camera.transform.position=Vector3.up*.89f-camera.transform.forward*(3.8f*6);
            camera.orthographicSize=3.8f;
            float amount=0;
            stage.mix=(track,value)=>amount=value;
            ground.Begin(0,1,false);
            scene.Sample(stage,.39f,.48f);
            ground.Present();
            Check(scene.NeedsDepthTexture && scene.NeedsOpaqueTexture && scene.Fields>0 &&
                scene.Forces>0 && stage.ForceAt(Vector3.right).sqrMagnitude>.0001f &&
                amount>.1f && scene.Plans>0,"Fields, grade, camera or mix not bound");
            Check(stage.ForceAt(Vector3.right*50)==Vector3.zero,"Field escaped radius");
            Color32[] Picture(string name)=>Render("scene-"+name,Vector3.up*.89f,3.8f,22,10);
            var first=Picture("depth");
            scene.Sample(stage,.39f,.48f);
            Check(first.SequenceEqual(Picture("held")),"Parked stage drift");
            stage.comfort=true;
            scene.Sample(stage,.39f,.48f);
            Check(!scene.NeedsDepthTexture && scene.Plans==0,"Comfort retained lens effects");
            stage.comfort=false;
            stage.reduced=true;
            scene.Sample(stage,.39f,.48f);
            Check(!scene.NeedsDepthTexture,"Mobile depth copy");
            stage.reduced=false;
            stage.solo=true;
            scene.Sample(stage,.55f,.48f);
            Check(scene.Vertices==0 && !scene.NeedsDepthTexture && scene.Surfaces==0,"Solo drew geometry");
            stage.solo=false;
            stage.fast=true;
            scene.Sample(stage,.55f,.48f);
            Check(scene.Plans==0,"Accelerated camera");
            stage.fast=false;
            for (int j=0;j<2;j++)
            {
                ground.Begin(j*.03f,1+j,false);
                var stamp=scene.score.tracks.First(t=>t.kind=="surface");
                stamp.style=j==0 ? "water":"lava";
                scene.Sample(stage,.55f,.48f);
                ground.Present();
                Check(ground.Vertices>0 && scene.Branches>0,"Unplayed floor or outcome");
                if (j==0)
                {
                    scene.Stop();
                    ground.Begin(.01f,1,false); ground.Present();
                    Check(ground.Count==1,"Lost lingering surface");
                    // Preserve the earlier recipe while a second instance enters the stage.
                    using var other=new ForgeDirector(root,File.ReadAllText("Assets/Tempest.json"));
                    other.score.tracks.First(t=>t.kind=="surface").style="lava";
                    ground.Begin(.16f,2,false); other.Sample(stage,.55f,.48f); ground.Present();
                    int original=ground.Vertices;
                    ground.Begin(.39f,2,false); ground.Present();
                    Check(ground.Count==2 && ground.Deformation.w>0 && ground.Vertices>=original,
                        "Element overlap did not persist");
                    Picture("steam");
                    ground.Clear();
                }
            }
            ground.Begin(30,2,false); ground.Present();
            Check(ground.Count==0 && ground.Deformation.w==0,"Expired surface");
            scene.Stop();
            Check(!scene.NeedsDepthTexture && !scene.NeedsOpaqueTexture && scene.Vertices==0,"Scene was not released");
            Debug.Log("TF_PASS Scene fields, camera, depth grade, comfort, mobile, solo, event gates, wave, mix and terrain lifetime.");
        }
        finally
        {
            optics.requiresDepthOption=optics.requiresColorOption=CameraOverrideOption.UsePipelineSettings;
            Object.DestroyImmediate(root);
        }
    }


    private static void Direction()
    {
        var root=new GameObject("Combat Studio 1.1 lab");
        var mesh=new Mesh { name="Silhouette probe" };
        var baseline=new ForgeLensState(camera);
        float oldAspect=camera.aspect;
        try
        {
            camera.orthographic=false;
            camera.aspect=16f/9;
            camera.ResetProjectionMatrix();
            var verts=new[] { new Vector3(-.4f,0,0), new Vector3(.4f,0,0), new Vector3(.35f,1.8f,0), new Vector3(-.35f,1.8f,0) };
            mesh.vertices=verts;
            mesh.triangles=new[]{0,2,1,0,3,2};
            mesh.normals=Enumerable.Repeat(Vector3.back,4).ToArray();
            mesh.uv=new[]{Vector2.zero, Vector2.right, Vector2.one, Vector2.up};
            mesh.bindposes=new[]{Matrix4x4.identity};
            mesh.boneWeights=Enumerable.Repeat(new BoneWeight{boneIndex0=0,weight0=1},4).ToArray();
            SkinnedMeshRenderer Person(string name,Vector3 position)
            {
                var body=new GameObject(name).AddComponent<SkinnedMeshRenderer>();
                body.transform.SetParent(root.transform,false);
                body.transform.position=position;
                body.rootBone=body.transform;
                body.bones=new[]{body.transform};
                body.sharedMesh=mesh;
                body.updateWhenOffscreen=true;
                return body;
            }
            var actor=Person("Caster",Vector3.left);
            var target=Person("Defender",Vector3.right);
            int cuts=0, saved=0, shots=0;
            var stage=new ForgeDirector.Stage { count=1, lens=camera, actor=actor.transform, skin=actor,
                eyes=Vector3.left+Vector3.up*1.6f, cast=Vector3.up, origin=Vector3.left, contact=Vector3.up,
                preserve=_=>saved++, beforeCamera=_=>shots++, cut=()=>cuts++ };
            stage.targets[0]=new ForgeDirector.Target{body=Vector3.right+Vector3.up, root=target.transform,
                skin=target, feet=Vector3.right, arrival=.5f, result=ForgeDirector.Result.Burning, mass=1};
            var fire=new ForgeDirector.Track{scope="single",condition="ignited",minimum=1};
            Check(!ForgeDirector.Matches(fire,stage,0,.49f) && ForgeDirector.Matches(fire,stage,0,.5f),"Fresh ignition needs actual arrival");
            fire.condition="burning";
            Check(!ForgeDirector.Matches(fire,stage,0,.5f),"Fresh ignition was confused with initial fuel");
            string data=File.ReadAllText("Assets/Director.json");
            using var director=new ForgeDirector(root,data);
            director.Prepare(stage,.64f);
            Check(Mathf.Abs(stage.TimeFor("caster")-.46f)<1e-4f && stage.TimeFor("weapon")==.64f &&
                stage.hidden.Contains("extras") && stage.hidden.Contains("composer"),"Independent time and layer windows");
            director.Prepare(stage,1.13f);
            Check(stage.TimeFor("caster")==1 && stage.TimeFor("target")==1.13f,"Held arm drifted");
            Check(Mathf.Abs(director.TimeAt(director.PhaseAt(1.63f,.44f),.44f)-1.63f)<1e-5f,"Stage normalization");
            void Step(float at)
            {
                actor.transform.SetPositionAndRotation(Vector3.left,Quaternion.identity);
                target.transform.SetPositionAndRotation(Vector3.right,Quaternion.identity);
                stage.origin=Vector3.left;
                stage.presentationTime=at;
                director.Sample(stage,at/2,.5f);
            }
            Step(.61f);
            Check(director.Projections==1 && director.Worlds==1 && director.DirectedVertices>mesh.vertexCount &&
                  shots==1 && director.Plans==2 && saved>0 && actor.transform.position.z<-.05f,"Live pose, camera and actor");
            Step(.71f);
            Check(cuts==1 && director.Plans==3,"Hard edit did not reset the camera once");
            Step(.71f);
            Check(cuts==1,"Paused edit retriggered");
            var cameraKeys=director.score.tracks.Single(t=>t.kind=="director").plans;
            foreach (var key in cameraKeys) key.fit=1;
            var endpoints=new[]{Vector3.zero,Vector3.up*3.4f};
            stage.outline=()=>endpoints;
            Step(.71f);
            var unmasked=camera.transform.position;
            stage.frameInset=.108f;
            Step(.71f);
            float ScreenY(Vector3 p) => camera.WorldToViewportPoint(p).y;
            Check((camera.transform.position-unmasked).magnitude>.18f && ScreenY(endpoints[0])>.108f &&
                ScreenY(endpoints[1])<.892f,"Director cropped the subjects under the host's matte");
            stage.frameInset=0;
            Step(.71f);
            Check(Vector3.Distance(camera.transform.position,unmasked)<.0001f,"Clean frame retained UI inset");
            stage.outline=null;
            foreach (var key in cameraKeys) key.fit=0;
            Step(1f+.49f*.75f);
            Check(Mathf.Abs(target.transform.position.z-.28f)<1e-4f && Mathf.Abs(target.transform.position.y-.12f)<1e-4f,
                "Missing target choreography: "+target.transform.position);
            stage.solo=true;
            Step(.71f);
            Check(director.Projections==0 && director.Worlds==0 && director.Plans==3 && actor.transform.position.z<-.05f,
                  "Blockout did not retain the performance and camera");
            stage.solo=false;
            stage.comfort=true;
            Step(.65f);
            Check(director.Plans==0,"Comfort retained authored movement");
            stage.steadyDirector=true;
            Step(.65f);
            Check(director.Plans==2 && Mathf.Abs(camera.transform.right.y)<.00001f,"Steady camera lost the edit or retained roll");
            stage.steadyDirector=false;
            stage.fast=true;
            Step(.65f);
            Check(stage.hidden.Count==0 && director.Worlds==0 && director.Plans==0,"Fast-only filters");
            director.Stop();
            stage.frameInset=.09f;
            stage.ClearDirection();
            Check(director.DirectedVertices==0 && director.Vertices==0 && stage.frameInset==0 && stage.presentationTime<0,"Leaked directed geometry");

            // Compare isolated panels with a fully obscured subject and a scaled rig.
            camera.transform.SetPositionAndRotation(new Vector3(0,.84f,-5),Quaternion.identity);
            camera.fieldOfView=35;
            camera.ResetProjectionMatrix();
            actor.transform.SetPositionAndRotation(Vector3.left,Quaternion.identity);
            target.transform.SetPositionAndRotation(Vector3.right,Quaternion.identity);
            using var matte=new ForgeReview();
            matte.Capture(stage);
            int first=matte.CasterPixels;
            Check(first>150 && matte.TargetPixels>150 && !string.IsNullOrEmpty(matte.Mask),"Empty live matte");
            actor.transform.localScale=Vector3.one*.5f;
            matte.Capture(stage);
            Check(matte.CasterPixels>first*.18f && matte.CasterPixels<first*.34f,"Scaled rig was transformed twice");
            actor.transform.localScale=Vector3.one;
            target.transform.position=Vector3.left+Vector3.forward*.6f;
            matte.Capture(stage);
            Check(matte.FullTarget>100 && matte.TargetPixels<matte.FullTarget*.17f,"Occlusion mask did not use depth");
            Debug.Log("TF_PASS Directed motion, hard cuts, actor, world, layer windows, blockout, steady view and scaled depth mattes.");
        }
        finally
        {
            camera.orthographic=true;
            camera.aspect=oldAspect;
            baseline.Restore(camera);
            Object.DestroyImmediate(root);
            Object.DestroyImmediate(mesh);
        }
    }

    public static void Composer()
    {
        Studio();
        Combat();
        Impact();
        Scenes();
        Direction();
        foreach (var id in new[] { "sky_chorus", "abyssal_bloom", "furnace_bite" })
        {
            string path = "Assets/Compositions/" + id + "/manifest.json";
            string guid = AssetDatabase.AssetPathToGUID(AssetDatabase.GetAssetPath(ForgeCompositionImporter.Create(path)));
            var prefab = ForgeCompositionImporter.Create(path);
            Check(guid.Length > 0 && guid == AssetDatabase.AssetPathToGUID(AssetDatabase.GetAssetPath(prefab)), "Changed GUID");
            var root = (GameObject)PrefabUtility.InstantiatePrefab(prefab);
            try
            {
                var player = root.GetComponent<ForgeComposition>();
                string markers = "";
                player.Marker += name => markers += "/" + name;
                float hit = player.CueTime("hit");
                Vector3 a = Vector3.zero, b = Vector3.right * .35f;
                Color32[] Picture(string name) => Render(id + name, Vector3.up * .83f, 3.8f);
                player.Sample(hit, a, b, 0);
                var pixels = Picture("");
                player.Sample(.71f, a, b);
                player.Sample(hit, a, b, hit);
                Check(markers == "/release/hit", id + " marker order or duplicates");
                Check(pixels.SequenceEqual(Picture("-seek")), id + " seek diverged");
                player.Stop();
                Check(pixels.Zip(Picture("-off"), (x,y) => !x.Equals(y)).Count(d => d) > 400, id + " invisible");
                player.reducedDetail = true;
                player.Sample(hit, a, b);
                Picture("-mobile");
                player.Sample(player.Duration, a, b, hit);
                Check(markers == "/release/hit/settle" && !player.IsPlaying, "Missing final event");
            }
            finally { Object.DestroyImmediate(root); }
        }
        CheckShaders();
        Debug.Log("TF_PASS Composer prefab reimport, markers, deterministic seek, quality and stop.");
    }

    public static void Compile()
    {
        Studio();
        foreach (string name in new[] { "Layers", "Orb", "Facet", "Shield", "Composer", "Fragments", "Refraction", "Stage", "Echo", "World", "Projection", "Matte" })
        {
            var shader = Resources.Load<Shader>((name is "Composer" or "Refraction" or "Fragments" or "Stage" or "Echo" or "World" or "Projection" or "Matte" ? "TF" : "TFVfx") + name);
            var pass = ShaderUtil.GetShaderData(shader).GetSubshader(0).GetPass(0);
            foreach (var backend in new[] { ShaderCompilerPlatform.Metal, ShaderCompilerPlatform.Vulkan, ShaderCompilerPlatform.GLES3x })
            {
                bool metal = backend == ShaderCompilerPlatform.Metal;
                // This editor exposes Android pass data through the vertex request.
                var stages = metal ? new[] { ShaderType.Vertex, ShaderType.Fragment } : new[] { ShaderType.Vertex };
                foreach (var stage in stages)
                {
                    var variant = pass.CompileVariant(stage, Array.Empty<string>(), backend,
                        metal ? BuildTarget.StandaloneOSX : BuildTarget.Android);
                    Check(variant.Success && variant.ShaderData.Length > 0, backend + " " + name + " " +
                        string.Join(", ", variant.Messages.Select(m => m.message)));
                    Debug.Log($"TF_COMPILED {name} {stage} {backend}");
                }
            }
        }
        Debug.Log("TF_PASS Metal, Vulkan and OpenGL ES 3 compile.");
    }

    public static void Orb()
    {
        Studio();
        const string input = "Assets/Exports/ice_orb/effect.json";
        var prefab = ForgeEffectImporter.Create(input);
        var instance = (GameObject)PrefabUtility.InstantiatePrefab(prefab);
        try
        {
            var player = instance.GetComponent<ForgeEffect>();
            player.AutoPlay = false;
            player.UseLight = false;
            Vector3 source = new Vector3(.3f, .81f, -.155f);
            Vector3 target = new Vector3(1.38f, 1.03f, -.08f);
            player.Sample(1.13f, source, target);
            Check((player.Center - source - Vector3.up * .17f).magnitude < 1e-5f, "Wrong socket lift");
            Check(player.Stage == ForgeStage.Hold && Mathf.Abs(player.Energy - 1.25f) < 1e-5f, "Wrong stage");
            var reference = Render("ice_orb", player.Center, .217f, width: 864);
            CheckShaders();
            Render("ice_orb-3q", player.Center, .217f, 58, 24, 864);
            Render("ice_orb-side", player.Center, .217f, 93, -20);
            Render("ice_orb-back", player.Center, .217f, 178, 9);
            Render("ice_orb-distance", player.Center, 1.26f);
            camera.backgroundColor = new Color(.7f, .68f, .63f);
            Render("ice_orb-day", player.Center, .217f);
            camera.backgroundColor = Night;
            foreach (float time in new[] { .12f, .39f, .71f, 2.37f, 2.75f, 2.98f, 3f, 3.04f, 3.13f, 3.34f, 3.65f, 3.91f })
            {
                player.Sample(time, source, target);
                Render("ice_orb-" + Mathf.RoundToInt(time * 1000), player.Center, time > 2.5f ? .53f : .217f);
            }
            player.Sample(3.069f, source, target);
            var shell = ActiveLayers<MeshRenderer>().Single(r => r.sharedMaterial.name == "Shell").sharedMaterial;
            Check(shell.HasProperty("_DepthWrite") && shell.GetFloat("_DepthWrite") == 0, "Fading orb occludes the flash.");
            var flash = Render("ice_orb-flash", player.Center, .28f);
            shell.SetFloat("_DepthWrite", 1);
            var occluded = Render("ice_orb-flash-control", player.Center, .28f);
            int center = 288 * 576 + 288;
            Check(flash[center].r > occluded[center].r + 10, "Depth change had no visible effect on the impact.");
            player.Sample(1.13f, source, target);
            Check(shell.GetFloat("_DepthWrite") == 1, "Depth not restored after seeking.");
            Check(reference.SequenceEqual(Render("ice_orb-seek", player.Center, .217f, width: 864)), "Random seek diverged.");
            Debug.Log("TF_PASS ice_orb render, seek and stages.");
        }
        finally { Object.DestroyImmediate(instance); }
    }

#pragma warning disable CS0649
    [Serializable]
    private sealed class Recipe
    {
        public string id, generator, quality;
        public float diameter, lift;
        public Timing timeline;
    }

    [Serializable]
    private sealed class Timing
    {
        public float appear, charge, hold, release, flight, impact;
    }
#pragma warning restore CS0649

    public static void Run()
    {
        Studio();
        string[] paths = Directory.GetDirectories(Source).OrderBy(p => p).ToArray();
        Check(paths.Length == 54, "Expected 50 presets and four additional quality exports.");
        Selection.activeObject = AssetDatabase.LoadAssetAtPath<TextAsset>(Source + "ice_orb/effect.json");
        Check(EditorApplication.ExecuteMenuItem("Tools/TextureForge/Create VFX Prefab"), "VFX menu unavailable.");
        Check(Selection.activeObject is GameObject prefab && prefab.GetComponent<ForgeEffect>(),
            "The menu did not create and select a prefab.");
        ColorCheck();
        foreach (string path in paths)
        {
            CheckExport(path);
            Check(!Resources.FindObjectsOfTypeAll<GameObject>().Any(
                go => go.name.StartsWith("TextureForge VFX ", StringComparison.Ordinal)), "Leftover VFX instance " + path);
        }
        CheckShaders();
        CheckOwnership();
        Debug.Log("TF_PASS 50 rendered presets, 5 quality tiers, stable prefab GUID and invalid input handling.");
    }

    private static void ColorCheck()
    {
        // Unlit linear-space sample of the same shader property path as the
        // main shell. The centre of a halo should reproduce the sRGB input.
        var item = new GameObject("VFX color check");
        var mesh = new Mesh();
        var material = new Material(Resources.Load<Shader>("TFVfxLayers"));
        try
        {
            mesh.vertices = new Vector3[4];
            mesh.normals = new[] { new Vector3(-1, -1), new Vector3(1, -1), new Vector3(-1, 1), new Vector3(1, 1) };
            mesh.SetUVs(0, new[] { new Vector4(-1, -1, 2), new Vector4(1, -1, 2), new Vector4(-1, 1, 2), new Vector4(1, 1, 2) });
            mesh.SetUVs(1, Enumerable.Repeat(new Vector4(1, 0, 0, 1), 4).ToArray());
            mesh.triangles = new[] { 0, 1, 2, 1, 3, 2 };
            mesh.bounds = new Bounds(Vector3.zero, 2 * Vector3.one);
            item.AddComponent<MeshFilter>().sharedMesh = mesh;
            item.AddComponent<MeshRenderer>().sharedMaterial = material;
            material.SetColor("_Color", new Color32(53, 157, 251, 255));
            material.SetFloat("_Opacity", 1);
            material.SetFloat("_Energy", 1);
            camera.backgroundColor = Color.black;
            Color32 center = Render("color", Vector3.zero, 1, 0, 0, 240)[120 * 240 + 120];
            Debug.Log($"TF_COLOR requested=53,157,251 read={center.r},{center.g},{center.b}");
            Check(Mathf.Abs(center.r - 53) <= 2 && Mathf.Abs(center.g - 157) <= 2
                && Mathf.Abs(center.b - 251) <= 2, "Incorrect sRGB conversion.");
        }
        finally
        {
            camera.backgroundColor = Night;
            Object.DestroyImmediate(item);
            Object.DestroyImmediate(mesh);
            Object.DestroyImmediate(material);
        }
    }

    private static void CheckExport(string path)
    {
        string label = Path.GetFileName(path);
        string effectPath = path + "/effect.json";
        var r = JsonUtility.FromJson<Recipe>(File.ReadAllText(effectPath));
        GameObject prefab = ForgeEffectImporter.Create(effectPath);
        var map = (TextureImporter)AssetImporter.GetAtPath(path + "/field.png");
        Check(!map.sRGBTexture && !map.alphaIsTransparency && map.wrapMode == TextureWrapMode.Repeat
            && map.textureCompression == TextureImporterCompression.Uncompressed && map.mipmapEnabled, "Field import " + label);
        var instance = (GameObject)PrefabUtility.InstantiatePrefab(prefab);
        try
        {
            instance.transform.localScale = new Vector3(.012f, .22f, 4.7f);
            instance.transform.rotation = Quaternion.Euler(12, 42, 17);
            var player = instance.GetComponent<ForgeEffect>();
            Check(player.AutoPlay && player.EffectId == r.id && player.Quality == r.quality, "Prefab data " + label);
            player.AutoPlay = false;
            const float scale = 1.37f;
            player.SizeMultiplier = scale;
            var origin = new Vector3(.13f, -.21f, .47f);
            float d = r.diameter * scale;
            var target = origin + Vector3.right * (d * 4);
            var timing = r.timeline;
            float seconds = timing.appear + timing.charge + timing.hold * .44f;
            if (timing.hold == 0) seconds += timing.release + timing.flight + timing.impact * .15f;
            player.Sample(seconds, origin, target);
            Check(player.Energy > 0, "Empty stage " + label);
            if (timing.flight == 0 || timing.hold > 0)
                Check((player.Center - origin - Vector3.up * (r.lift * scale)).magnitude < 1e-4f, "Drift " + label);

            bool column = r.generator == "smoke" || r.generator == "fire";
            Vector3 center = player.Center + (column ? Vector3.up * (d * .32f) : Vector3.zero);
            float angle = r.generator == "vortex" ? 37 : 17;
            float half = d * (r.generator == "impact" ? 1.85f : 1.1f);
            var pixels = Render("preset-" + label, center, half, 12, angle, 480);
            Color32 bg = pixels[0];
            int coverage = pixels.Count(p => Mathf.Abs(p.r - bg.r) + Mathf.Abs(p.g - bg.g) + Mathf.Abs(p.b - bg.b) > 15);
            Check(coverage > 180, "Visually empty render " + label);
            foreach (float t in new[] { .001f, .14f, .5f, .75f, .93f, .99f })
            {
                player.SampleNormalized(t, origin, target);
                if (timing.flight == 0)
                    Check((player.Center - origin - Vector3.up * (r.lift * scale)).magnitude < 1e-4f, "Stationary flight " + label);
            }
            player.SampleNormalized(1, origin, target);
            Check(player.Energy == 0 && !player.IsPlaying, "Terminal frame " + label);
            player.Bind(instance.transform);
            player.Play(true);
            Check(player.IsPlaying, "Play " + label);
            player.Release(target);
            player.Stop();
            Check(!player.IsPlaying && player.Energy == 0, "Failed stop " + label);
            if (label == "ice_orb")
            {
                CheckIce(player, origin, target);
                CheckAllocation(player, origin, target);
            }
            Debug.Log($"TF_RENDER {label} {coverage} pixels, duration {player.Duration:F3}");
        }
        finally { Object.DestroyImmediate(instance); }
    }

    private static T[] ActiveLayers<T>() where T : Component
    {
        return Resources.FindObjectsOfTypeAll<T>().Where(item => item.gameObject.activeInHierarchy &&
            item.transform.root.name.StartsWith("TextureForge VFX ", StringComparison.Ordinal)).ToArray();
    }

    private static void CheckIce(ForgeEffect player, Vector3 origin, Vector3 target)
    {
        float[] times = { .09f, .54f, 1.5f, 2.37f, 2.78f, 3f, 3.48f, 3.75f };
        for (int i = 0; i < times.Length; i++)
        {
            player.Sample(times[i], origin, target);
            Check((int)player.Stage == i && player.StageProgress >= 0 && player.StageProgress <= 1,
                "Unexpected stage " + player.Stage + " at " + times[i]);
        }
        Check((player.Center - target).magnitude < 1e-5f, "Final impact centre.");
        player.Sample(1, origin, target);
        var layers = ActiveLayers<MeshRenderer>();
        var shell = layers.Single(r => r.sharedMaterial.name == "Shell");
        Check(Mathf.Abs(shell.transform.lossyScale.x - .21f * player.SizeMultiplier) < 1e-5f,
            "The rig distorted the shell.");
        Check(layers.Length == 4, "Unexpected number of visible layers.");
        bool rejected = false;
        try { player.Configure(null, null, null, null); }
        catch (ArgumentException) { rejected = true; }
        Check(rejected && player.Energy > 0, "Invalid reconfigure disrupted playback.");
        player.Stop();
        Check(ActiveLayers<MeshRenderer>().Length == 0 &&
            ActiveLayers<Light>().Length == 0, "Residual layers or lights.");
    }

    private static void CheckAllocation(ForgeEffect player, Vector3 origin, Vector3 target)
    {
        for (int i = 0; i < 80; i++) player.Sample(.01f + .046f * i, origin, target);
        var sw = System.Diagnostics.Stopwatch.StartNew();
        long start = GC.GetAllocatedBytesForCurrentThread();
        const int frames = 1000;
        for (int i = 0; i < frames; i++) player.Sample(.01f + .016f * (i % 238), origin, target);
        long bytes = GC.GetAllocatedBytesForCurrentThread() - start;
        sw.Stop();
        Check(bytes == 0, "Sampling allocated " + bytes + " bytes.");
        Debug.Log($"TF_COST {frames} samples main thread allocations={bytes} bytes, updates={sw.Elapsed.TotalMilliseconds:F3} ms.");
    }

    private static void CheckOwnership()
    {
        const string input = Source + "ice_orb/effect.json";
        const string output = Source + "ice_orb/ice_orb.prefab";
        string before = AssetDatabase.AssetPathToGUID(output);
        var original = PrefabUtility.LoadPrefabContents(output);
        try
        {
            original.GetComponent<ForgeEffect>().UseLight = false;
            PrefabUtility.SaveAsPrefabAsset(original, output);
        }
        finally { PrefabUtility.UnloadPrefabContents(original); }
        var result = ForgeEffectImporter.Create(input);
        Check(!string.IsNullOrEmpty(before) && AssetDatabase.AssetPathToGUID(output) == before &&
            !result.GetComponent<ForgeEffect>().UseLight, "Reimport reset a prefab setting or GUID.");
        original = PrefabUtility.LoadPrefabContents(output);
        try
        {
            original.GetComponent<ForgeEffect>().UseLight = true;
            PrefabUtility.SaveAsPrefabAsset(original, output);
        }
        finally { PrefabUtility.UnloadPrefabContents(original); }

        bool rejected = false;
        try { ForgeEffectImporter.Create("Assets/../effect.json"); }
        catch (ArgumentException) { rejected = true; }
        Check(rejected, "Accepted an invalid asset path.");

        const string foreign = "Assets/Occupied";
        if (!AssetDatabase.IsValidFolder(foreign)) AssetDatabase.CreateFolder("Assets", "Occupied");
        foreach (string file in new[] { "effect.json", "timeline.json", "particles.json", "field.png" })
            if (!File.Exists(foreign + "/" + file))
                Check(AssetDatabase.CopyAsset(Source + "ice_orb/" + file, foreign + "/" + file), "Missing test fixture.");
        string occupied = foreign + "/ice_orb.prefab";
        var unrelated = new GameObject("Hand-made prefab");
        try { PrefabUtility.SaveAsPrefabAsset(unrelated, occupied); }
        finally { Object.DestroyImmediate(unrelated); }
        byte[] bytes = File.ReadAllBytes(occupied);
        rejected = false;
        try { ForgeEffectImporter.Create(foreign + "/effect.json"); }
        catch (IOException) { rejected = true; }
        Check(rejected && bytes.SequenceEqual(File.ReadAllBytes(occupied)), "Overwrote an unrelated prefab.");
    }
}
