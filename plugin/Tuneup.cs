// Glovebox Tune-up: small, local-only performance tweaks for The Long Drive (Unity versions).
// It only changes how your own PC draws the game. It sends nothing over the network.
using System; using System.Collections.Generic; using System.Reflection; using System.Runtime.CompilerServices;
using BepInEx; using BepInEx.Bootstrap; using BepInEx.Configuration; using BepInEx.Logging; using HarmonyLib; using UnityEngine;
[assembly: AssemblyTitle("Glovebox Tune-up")] [assembly: AssemblyVersion("1.0.0.0")]
namespace GloveboxTuneup {
  // Decides which mirrors get redrawn this frame. No Unity calls, so it can be tested on its own.
  public sealed class MirrorPacer {
    sealed class State { public float Next; public bool Shown; }
    readonly ConditionalWeakTable<object, State> states = new ConditionalWeakTable<object, State>();
    int frame = -1, drawn; public int PerFrame = 2;
    // Returns true when the game should redraw this mirror now.
    public bool ShouldRun(object mirror, bool on, bool render, float now, int frameNo, float interval) {
      State s = states.GetValue(mirror, k => new State());
      if (!on || !render) { s.Shown = false; return true; }
      if (interval <= 0f || !s.Shown) { s.Shown = true; s.Next = now + interval; return true; }
      if (frameNo != frame) { frame = frameNo; drawn = 0; }
      if (now < s.Next || drawn >= PerFrame) return false;
      drawn++; s.Next = now + interval; return true;
    }
  }
  [BepInPlugin(Id, "Glovebox Tune-up", "1.0.0")]
  public class Plugin : BaseUnityPlugin {
    public const string Id = "glovebox.tuneup";
    internal static ManualLogSource L; internal static readonly MirrorPacer Pacer = new MirrorPacer();
    internal static float MirrorInterval; internal static int FrameCap, Shadow, Lights; internal static bool VsyncOff;
    void Awake() {
      L = Logger;
      FrameCap = Config.Bind("Tune-up", "FrameCap", 0, "Highest frame rate. 0 leaves the game's own setting alone.").Value;
      VsyncOff = Config.Bind("Tune-up", "VSyncOff", false, "Turn VSync off.").Value;
      Shadow = Config.Bind("Tune-up", "ShadowDistance", 0, "Furthest distance for shadows, in metres. 0 leaves it alone.").Value;
      Lights = Config.Bind("Tune-up", "PixelLights", -1, "Most detailed lights per object. -1 leaves it alone.").Value;
      int hz = Config.Bind("Tune-up", "MirrorsPerSecond", 0, "How often each mirror redraws. 0 means every frame.").Value;
      bool revamp = System.IO.Directory.Exists(System.IO.Path.Combine(Paths.PluginPath, "TLDRevamp"));
      foreach (var p in Chainloader.PluginInfos.Keys) if (p.StartsWith("tldrevamp", StringComparison.OrdinalIgnoreCase)) revamp = true;
      if (revamp) {
        L.LogInfo("TLD RevaMP is running and has its own performance fixes, so Tune-up is standing down."); return; }
      MirrorInterval = hz > 0 ? 1f / hz : 0f;
      if (hz > 0) PatchMirrors();
      // The game destroys BepInEx's own object when a scene loads, so the per-frame work lives on a separate one.
      var go = new GameObject("GloveboxTuneup"); go.hideFlags = HideFlags.HideAndDontSave; DontDestroyOnLoad(go); go.AddComponent<Runner>();
      L.LogInfo("Ready. Frame cap " + FrameCap + ", VSync " + (VsyncOff ? "off" : "unchanged") + ", shadows " + Shadow + " m, mirrors " + hz + " per second, lights " + Lights + ".");
    }
    static void PatchMirrors() {
      try {
        var t = AccessTools.TypeByName("mainscript+mirror") ?? AccessTools.Inner(AccessTools.TypeByName("mainscript"), "mirror");
        var m = t == null ? null : AccessTools.Method(t, "Turn", new[] { typeof(bool), typeof(bool) });
        if (m == null) { L.LogWarning("This game version handles mirrors differently, so the mirror setting is skipped."); return; }
        new Harmony(Id).Patch(m, prefix: new HarmonyMethod(typeof(Plugin).GetMethod("MirrorPrefix", BindingFlags.Static | BindingFlags.NonPublic)));
      } catch (Exception e) { L.LogWarning("Could not change the mirrors: " + e.Message); }
    }
    static bool MirrorPrefix(object __instance, bool __0, bool __1) {
      return Pacer.ShouldRun(__instance, __0, __1, Time.unscaledTime, Time.frameCount, MirrorInterval);
    }
  }
  public class Runner : MonoBehaviour {
    float next;
    // LateUpdate runs after the game has set its own frame limit for this frame. A lower limit from the game always wins.
    void LateUpdate() {
      if (Plugin.VsyncOff && QualitySettings.vSyncCount != 0) QualitySettings.vSyncCount = 0;
      if (Plugin.FrameCap > 0) { int c = Application.targetFrameRate; if (c <= 0 || c > Plugin.FrameCap) Application.targetFrameRate = Plugin.FrameCap; }
      if (Time.unscaledTime < next) return; next = Time.unscaledTime + 1f;
      if (Plugin.Shadow > 0 && QualitySettings.shadowDistance > Plugin.Shadow) QualitySettings.shadowDistance = Plugin.Shadow;
      if (Plugin.Lights >= 0 && QualitySettings.pixelLightCount > Plugin.Lights) QualitySettings.pixelLightCount = Plugin.Lights;
    }
  }
}
