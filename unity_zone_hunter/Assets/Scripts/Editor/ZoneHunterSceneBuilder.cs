#if UNITY_EDITOR
using System.IO;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace ZoneHunter.Editor
{
    public static class ZoneHunterSceneBuilder
    {
        private const string ScenePath = "Assets/Scenes/MainArena.unity";

        [MenuItem("ZoneHunter/Build MainArena Scene")]
        public static void BuildMainArenaScene()
        {
            Directory.CreateDirectory("Assets/Scenes");
            var scene = EditorSceneManager.NewScene(NewSceneSetup.EmptyScene, NewSceneMode.Single);

            // Directional Sun Light
            var lightGo = new GameObject("Directional Sun");
            var light = lightGo.AddComponent<Light>();
            light.type = LightType.Directional;
            light.intensity = 1.25f;
            light.color = new Color(1.0f, 0.96f, 0.88f);
            light.shadows = LightShadows.Soft;
            lightGo.transform.rotation = Quaternion.Euler(48f, -35f, 0f);

            // Main Camera
            var camGo = new GameObject("Main Camera");
            camGo.tag = "MainCamera";
            var cam = camGo.AddComponent<Camera>();
            cam.farClipPlane = 1200f;
            camGo.AddComponent<AudioListener>();

            // World Generator
            var worldGo = new GameObject("WorldGenerator");
            var worldGen = worldGo.AddComponent<WorldGenerator>();

            // Player
            var playerGo = new GameObject("Player");
            var playerCtrl = playerGo.AddComponent<PlayerController3D>();
            playerCtrl.worldGenerator = worldGen;
            playerCtrl.playerCamera = cam;

            // Flutter Bridge
            var bridgeGo = new GameObject("ZoneHunterBridge");
            var bridge = bridgeGo.AddComponent<ZoneHunterBridge>();
            bridge.worldGenerator = worldGen;
            bridge.playerController = playerCtrl;

            EditorSceneManager.SaveScene(scene, ScenePath);
            EditorBuildSettings.scenes = new[]
            {
                new EditorBuildSettingsScene(ScenePath, true)
            };
            Debug.Log("[ZoneHunterSceneBuilder] Built and saved MainArena.unity");
        }

        [MenuItem("ZoneHunter/Export Android Library")]
        public static void ExportAndroidLibrary()
        {
            BuildMainArenaScene();

            EditorUserBuildSettings.SwitchActiveBuildTarget(BuildTargetGroup.Android, BuildTarget.Android);
            EditorUserBuildSettings.exportAsGoogleAndroidProject = true;

            PlayerSettings.SetScriptingBackend(BuildTargetGroup.Android, ScriptingImplementation.IL2CPP);
            PlayerSettings.Android.targetArchitectures = AndroidArchitecture.ARM64;
            PlayerSettings.Android.minSdkVersion = AndroidSdkVersions.AndroidApiLevel24;
            PlayerSettings.defaultInterfaceOrientation = UIOrientation.LandscapeLeft;

            string exportDir = Path.GetFullPath(Path.Combine(Application.dataPath, "../../build/unity_android_export"));
            Directory.CreateDirectory(exportDir);

            var options = new BuildPlayerOptions
            {
                scenes = new[] { ScenePath },
                locationPathName = exportDir,
                target = BuildTarget.Android,
                options = BuildOptions.None
            };

            var report = BuildPipeline.BuildPlayer(options);
            Debug.Log($"[ZoneHunterSceneBuilder] Export result: {report.summary.result} -> {exportDir}");
        }
    }
}
#endif
