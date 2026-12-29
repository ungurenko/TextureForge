// Run with -executeMethod VfxPlayChecks.Run and no -quit. The watchdog
// terminates only this disposable Unity process on failure.
using System;
using System.IO;
using System.Linq;
using TextureForge.VFX;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using Object = UnityEngine.Object;

[InitializeOnLoad]
#if UNITY_6000_7_OR_NEWER
[Unity.Scripting.LifecycleManagement.NoAutoStaticsCleanup]
#endif
public static class VfxPlayChecks
{
    private const string Running = "TextureForge.VfxChecks.Play";
    private static double deadline;
    private static int firstFrame, lastFrame, checkpoint;
    private static float paused;
    private static ForgeEffect player;
    private static ForgeComposition score;
    private static string cues;
    private static Transform socket;
    private static readonly Vector3 Target = new Vector3(3.2f, .34f, -.61f);

    static VfxPlayChecks()
    {
        if (SessionState.GetBool(Running, false)) Listen();
    }

    private static void Listen()
    {
        EditorApplication.playModeStateChanged -= State;
        EditorApplication.playModeStateChanged += State;
        EditorApplication.update -= Update;
        EditorApplication.update += Update;
        deadline = EditorApplication.timeSinceStartup + 100;
    }

    public static void Run()
    {
        string lab = Environment.GetEnvironmentVariable("TF_LAB");
        Check(!string.IsNullOrEmpty(lab) && Path.Combine(lab, "Unity", "Assets") == Application.dataPath,
            "Play checks require a disposable TF_LAB.");
        EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);
        SessionState.SetBool(Running, true);
        Listen();
        // Let the editor finish index and package startup before switching scenes.
        EditorApplication.delayCall += () => EditorApplication.delayCall += EditorApplication.EnterPlaymode;
    }

    private static void State(PlayModeStateChange state)
    {
        if (state != PlayModeStateChange.EnteredPlayMode) return;
        try
        {
            Time.captureDeltaTime = 1f / 60;
            firstFrame = lastFrame = Time.frameCount;
            socket = new GameObject("Moving socket").transform;
            socket.localScale = new Vector3(.001f, .13f, 3.04f);
            var prefab = AssetDatabase.LoadAssetAtPath<GameObject>("Assets/Exports/ice_orb/ice_orb.prefab");
            player = Object.Instantiate(prefab, socket).GetComponent<ForgeEffect>();
            Check(player.IsPlaying && player.UseLight, "Prefab did not auto-play.");
            player.SizeMultiplier = 1.5f;
            player.Bind(socket);
            player.Play(true);
            var composition = AssetDatabase.LoadAssetAtPath<GameObject>(
                "Assets/Compositions/abyssal_bloom/abyssal_bloom.prefab");
            score = Object.Instantiate(composition, socket).GetComponent<ForgeComposition>();
            Check(score.IsPlaying, "Composition did not auto-play.");
            score.Bind(socket, null);
            score.targetRadiusScale = 1.4f;
            cues = "";
            score.Marker += id => {
                cues += "/" + id;
                if (id == "hit") score.Stop();
            };
            score.Play();
        }
        catch (Exception ex) { Fail(ex); }
    }

    private static void Update()
    {
        try
        {
            Check(EditorApplication.timeSinceStartup < deadline, "Play mode timed out.");
            if (!player || !Application.isPlaying || lastFrame == Time.frameCount) return;
            lastFrame = Time.frameCount;
            int age = lastFrame - firstFrame;
            if (checkpoint == 0 && age >= 57)
            {
                Check(player.Stage == ForgeStage.Hold, "Expected hold after charge.");
                Check(player.StageStart(ForgeStage.Impact) == 3, "Impact start drift.");
                Check(Mathf.Abs(player.LiftMetres - .17f) < .00001f, "Wrong lift.");
                paused = player.Elapsed;
                Time.timeScale = 0;
                checkpoint++;
            }
            else if (checkpoint == 1 && age >= 61)
            {
                Check(Mathf.Abs(player.Elapsed - paused) < .0001f, "Paused timeline moved.");
                Time.timeScale = 1;
                socket.position += new Vector3(.43f, .22f, -.06f);
                checkpoint++;
            }
            else if (checkpoint == 2 && age >= 187)
            {
                Check(!score.IsPlaying && cues == "/release/hit", "Composer advance, callback stop or marker order.");
                score.autoPlay = false;
                score.gameObject.SetActive(false);
                score.gameObject.SetActive(true);
                Check(!score.IsPlaying, "Pooled composition restarted.");
                Check(player.Stage == ForgeStage.Hold && player.IsPlaying, "Manual hold expired.");
                Check((player.Center - socket.position - Vector3.up * .255f).magnitude < .0001f, "Lost moving socket.");
                Light light = Lights().Single();
                Check(light.enabled && light.intensity > 0 && light.shadows == LightShadows.None
                    && Mathf.Abs(light.range - player.LightRadius * 1.5f) < .0001f && light.color == player.LightColor
                    && Vector3.Distance(light.transform.position, player.Center) < .0001f, "Incorrect light.");
                player.Release(Target);
                Check(player.Stage == ForgeStage.Release, "Release did not start.");
                checkpoint++;
            }
            else if (checkpoint == 3 && player.Stage == ForgeStage.Flight && player.StageProgress > .15f)
            {
                socket.position += Vector3.right * 100;
                player.Release(Vector3.left * 50);
                checkpoint++;
            }
            else if (checkpoint == 4 && player.Stage == ForgeStage.Impact)
            {
                Check(Vector3.Distance(player.Center, Target) < .0001f, "Impact missed its target.");
                checkpoint++;
            }
            else if (checkpoint == 5 && !player.IsPlaying)
            {
                Check(player.Energy == 0 && Lights().Length == 0, "Residual illumination.");
                player.AutoPlay = false;
                player.UseLight = false;
                player.Sample(1, socket.position, Target);
                Check(!player.IsPlaying && Lights().All(l => !l.enabled), "Disabled light survived manual seek.");
                player.gameObject.SetActive(false);
                player.gameObject.SetActive(true);
                Check(!player.IsPlaying && player.Energy == 0, "Pooled instance restarted.");
                Object.Destroy(socket.gameObject);
                checkpoint++;
                EditorApplication.delayCall += VerifyCleanup;
            }
        }
        catch (Exception ex) { Fail(ex); }
    }

    private static Light[] Lights()
    {
        return Resources.FindObjectsOfTypeAll<Light>().Where(l => l.gameObject.activeInHierarchy
            && l.name == "TextureForge VFX ice_orb").ToArray();
    }

    private static void VerifyCleanup()
    {
        try
        {
            if (player || score || Resources.FindObjectsOfTypeAll<GameObject>().Any(go =>
                go.name == "TextureForge VFX ice_orb" || go.name == "TextureForge • score"))
            {
                EditorApplication.delayCall += VerifyCleanup;
                return;
            }
            Debug.Log("TF_PASS Play mode Composer events, callback stop, auto-start, pause, bind, hold, release, hit, light, pooled reuse and destruction.");
            Finish(0);
        }
        catch (Exception ex) { Fail(ex); }
    }

    private static void Check(bool success, string reason)
    {
        if (!success) throw new InvalidOperationException(reason);
    }

    private static void Fail(Exception ex)
    {
        Debug.LogException(ex);
        Finish(1);
    }

    private static void Finish(int exitCode)
    {
        SessionState.EraseBool(Running);
        EditorApplication.update -= Update;
        EditorApplication.playModeStateChanged -= State;
        EditorApplication.Exit(exitCode);
    }
}
