// Glovebox in-game menu: the Unity side. Draws the menu and turns its buttons into calls the game already has.
using System; using System.Collections.Generic; using System.IO; using System.Linq; using System.Reflection; using BepInEx; using BepInEx.Configuration; using BepInEx.Logging; using HarmonyLib; using UnityEngine; using UnityEngine.UI; using TMPro;
[assembly: AssemblyTitle("Glovebox Menu")] [assembly: AssemblyVersion("1.2.0.0")]
namespace GloveboxMenu {
  [BepInPlugin(Id, "Glovebox Menu", "1.2.0")]
  public class Plugin : BaseUnityPlugin {
    public const string Id = "glovebox.menu"; internal static ManualLogSource L; internal static ConfigEntry<KeyCode> Key; internal static ConfigEntry<string> Fav; internal static ConfigEntry<bool> Icons; internal static Runner Run;
    void Awake() {
      L = Logger; Key = Config.Bind("Menu", "OpenKey", KeyCode.F7, "The key that opens and closes the menu."); Fav = Config.Bind("Menu", "Favorites", "", "Items marked as favorites."); Icons = Config.Bind("Menu", "ItemPictures", true, "Show a picture of each item. Turn off if opening the menu stutters.");
      var h = new Harmony(Id);
      Patch(h, typeof(mainscript), "SomeMenuOpen", null, "MenuOpen"); Patch(h, typeof(mainscript), "SomeInputSelected", null, "MenuOpen"); Patch(h, typeof(mainscript), "SetCursorVisible", "Cursor", null); Patch(h, typeof(mainscript), "PressedEscape", "Escape", null);
      // The game destroys BepInEx's own object when a scene loads, so the menu lives on a separate one.
      var go = new GameObject("GloveboxMenu"); go.hideFlags = HideFlags.HideAndDontSave; DontDestroyOnLoad(go); Run = go.AddComponent<Runner>(); L.LogInfo("Ready. The host can open the menu from the pause menu or with " + Key.Value + ".");
    }
    static void Patch(Harmony h, Type t, string m, string pre, string post) { try { var o = AccessTools.Method(t, m); if (o == null) { L.LogWarning("The game has no " + m + " in this version."); return; } h.Patch(o, pre == null ? null : new HarmonyMethod(AccessTools.Method(typeof(Plugin), pre)), post == null ? null : new HarmonyMethod(AccessTools.Method(typeof(Plugin), post))); } catch (Exception e) { L.LogWarning(m + ": " + e.Message); } }
    static bool IsOpen { get { return Run != null && Run.M != null && Run.M.Open; } }
    static void MenuOpen(ref bool __result) { if (IsOpen) __result = true; }
    static void Cursor(ref bool __0) { if (IsOpen) __0 = true; }
    static bool Escape() { return !IsOpen && Time.frameCount != Runner.EscFrame; }
  }

  public class Runner : MonoBehaviour {
    public Menu M; Game g; Canvas2 cv; internal static int EscFrame = -1;
    void Start() { g = new Game(); M = new Menu(g); M.Closed = () => { try { if (mainscript.s != null && !mainscript.s.pauseMenuOpen) mainscript.s.SetCursorVisible(false); } catch (Exception e) { Plugin.L.LogWarning(e.Message); } }; cv = new Canvas2(); }
    // ---- the pause menu's button: a copy of the game's own Settings button, placed beside it so it never moves the others ----
    RectTransform btn, settings; TMP_Text label; menuhandler builtFor; bool pending;
    static RectTransform Named(Transform root, string n) { foreach (var t in root.GetComponentsInChildren<RectTransform>(true)) if (t.name == n) return t; return null; }
    void Build(menuhandler m) {
      builtFor = m; btn = null; settings = Named(m.transform, "ButtonSettings"); if (settings == null) { Plugin.L.LogWarning("Couldn't find the pause menu's Settings button, so there's no Mod menu button. " + Plugin.Key.Value + " still works."); return; }
      var go = Instantiate(settings.gameObject, settings.parent, false); go.name = "ButtonGloveboxMenu"; btn = go.GetComponent<RectTransform>(); label = go.GetComponentInChildren<TMP_Text>(true); var b = go.GetComponent<Button>() ?? go.GetComponentInChildren<Button>(true); if (b == null) { Destroy(go); btn = null; Plugin.L.LogWarning("The Settings button isn't built as expected, so there's no Mod menu button."); return; }
      b.onClick = new Button.ButtonClickedEvent(); b.onClick.AddListener(() => { try { pending = true; menuhandler.s.PressedContinue(); } catch (Exception e) { pending = false; Plugin.L.LogError(e); } }); Plugin.L.LogInfo("Mod menu button added to the pause menu.");
    }
    readonly Vector3[] cs = new Vector3[4];
    void LateUpdate() {
      try {
        var m = menuhandler.s; if (m == null) return; if (m != builtFor || (btn == null && settings != null)) Build(m); if (btn == null || settings == null) return;
        bool show = settings.gameObject.activeSelf && DataFromMenuScript.s != null && !DataFromMenuScript.s.mainmenu && g.InWorld && g.IsHost; if (btn.gameObject.activeSelf != show) btn.gameObject.SetActive(show); if (!show) return;
        settings.GetWorldCorners(cs); var across = cs[3] - cs[0]; btn.rotation = settings.rotation; btn.localScale = settings.localScale; btn.position = settings.position + across * 1.06f; if (label != null && label.text != "Mod menu") label.text = "Mod menu"; // the game may put "Settings" back when the language changes
      } catch (Exception e) { Once(e); }
    }
    void Update() {
      try { if (pending && mainscript.s != null && !mainscript.s.pauseMenuOpen) { pending = false; M.Show(); mainscript.s.SetCursorVisible(true); } if (Input.GetKeyDown(Plugin.Key.Value)) { if (M.Open) M.Hide(); else if (mainscript.s == null || (!mainscript.s.pauseMenuOpen && !mainscript.s.SomeInputSelected())) { M.Show(); if (mainscript.s != null) mainscript.s.SetCursorVisible(true); } } g.Tick(M.Open); }
      catch (Exception e) { Once(e); }
    }
    void FixedUpdate() { try { g.Fixed(); } catch (Exception e) { Once(e); } }
    readonly HashSet<string> seen = new HashSet<string>(); void Once(Exception e) { if (seen.Add(e.GetType().Name + e.TargetSite)) Plugin.L.LogError(e); }
    void OnGUI() {
      if (M == null || !M.Open) return; var e = Event.current;
      try {
        cv.Begin(); GUI.depth = -1000;
        if (e.type == EventType.KeyDown) { if (e.keyCode == KeyCode.Escape) { EscFrame = Time.frameCount; M.Key('\0', false, true); } else if (e.keyCode == KeyCode.Backspace) M.Key('\0', true, false); else if (e.character != '\0' && e.character != '\n' && e.character != '\t') M.Key(e.character, false, false); e.Use(); return; }
        // Draw on repaint, and once more for each click or scroll so the controls can react to it.
        bool press = e.type == EventType.MouseDown, roll = e.type == EventType.ScrollWheel; if (e.type != EventType.Repaint && !press && !roll) { if (e.isMouse) e.Use(); return; }
        cv.Quiet = e.type != EventType.Repaint; var p = cv.Mouse(e.mousePosition); if (!cv.Quiet) cv.Shade(); M.Draw(cv, p.x, p.y, press && e.button == 0, press && e.button == 1, roll ? -e.delta.y / 3f : 0, Time.unscaledTime); if (press || roll) e.Use();
      } catch (Exception x) { Once(x); }
    }
  }

  class Canvas2 : ICanvas {
    readonly Texture2D white; readonly Dictionary<Fnt, Font> fonts = new Dictionary<Fnt, Font>(); readonly Dictionary<int, Texture2D> icons = new Dictionary<int, Texture2D>(); readonly HashSet<int> bad = new HashSet<int>(); readonly GUIStyle st = new GUIStyle(); float k = 1, ox, oy, cx, cy; int iconFrame = -1; public bool Quiet;
    public Canvas2() { white = new Texture2D(1, 1) { hideFlags = HideFlags.HideAndDontSave }; white.SetPixel(0, 0, Color.white); white.Apply(); fonts[Fnt.Body] = LoadFont("BarlowMedium.ttf"); fonts[Fnt.Bold] = LoadFont("BarlowSemiBold.ttf"); st.wordWrap = false; st.clipping = TextClipping.Overflow; st.padding = new RectOffset(0, 0, 0, 0); }
    static byte[] Res(string n) { using (var s = typeof(Canvas2).Assembly.GetManifestResourceStream(n)) { var b = new byte[s.Length]; int o = 0, r; while (o < b.Length && (r = s.Read(b, o, b.Length - o)) > 0) o += r; return b; } }
    static Font LoadFont(string n) { try { string d = Path.Combine(Paths.CachePath, "glovebox"); Directory.CreateDirectory(d); string f = Path.Combine(d, n); if (!File.Exists(f)) File.WriteAllBytes(f, Res(n)); var x = new Font(f); if (x != null && x.dynamic) { x.hideFlags = HideFlags.HideAndDontSave; return x; } } catch (Exception e) { Plugin.L.LogWarning(n + ": " + e.Message); } return Font.CreateDynamicFontFromOSFont("Segoe UI", 16); }
    public void Begin() { k = Mathf.Min(Screen.height / 860f, Screen.width / 900f); ox = (Screen.width - 836 * k) / 2 - 256 * k; oy = (Screen.height - 740 * k) / 2; cx = cy = 0; }
    public Vector2 Mouse(Vector2 p) { return new Vector2((p.x - ox) / k, (p.y - oy) / k); }
    Rect Rc(R r) { return new Rect(ox + r.X * k - cx, oy + r.Y * k - cy, r.W * k, r.H * k); }
    static Color Cl(uint c) { return new Color((c >> 24 & 255) / 255f, (c >> 16 & 255) / 255f, (c >> 8 & 255) / 255f, (c & 255) / 255f); }
    public void Shade() { var o = GUI.color; GUI.color = new Color(.06f, .05f, .09f, .45f); GUI.DrawTexture(new Rect(0, 0, Screen.width, Screen.height), white); GUI.color = o; }
    public void Fill(R r, uint c) { if (Quiet) return; var o = GUI.color; GUI.color = Cl(c); GUI.DrawTexture(Rc(r), white); GUI.color = o; }
    public void Frame(R r, uint c, float w) { Fill(new R(r.X, r.Y, r.W, w), c); Fill(new R(r.X, r.Bottom - w, r.W, w), c); Fill(new R(r.X, r.Y + w, w, r.H - 2 * w), c); Fill(new R(r.Right - w, r.Y + w, w, r.H - 2 * w), c); }
    // The game makes these pictures itself. One new picture per frame keeps scrolling smooth.
    public bool Icon(int id, R r) {
      Texture2D t; if (!icons.TryGetValue(id, out t) || t == null) { if (Quiet || !Plugin.Icons.Value || bad.Contains(id) || iconFrame == Time.frameCount) return false; iconFrame = Time.frameCount; try { var p = itemdatabase.s.items[id]; t = p == null ? null : mainscript.CaptureIconTexture(p, true, 160, 160); } catch (Exception e) { Plugin.L.LogWarning("No picture for item " + id + ": " + e.Message); } if (t == null) { bad.Add(id); return false; } t.hideFlags = HideFlags.HideAndDontSave; icons[id] = t; }
      if (!Quiet) GUI.DrawTexture(Rc(r), t, ScaleMode.ScaleToFit, true); return true; }
    void Style(Fnt f, float px) { st.font = fonts[f]; st.fontSize = Mathf.Max(8, Mathf.RoundToInt(px * k)); }
    public void Text(string s, R r, Fnt f, float px, uint c, Al a) { if (Quiet || string.IsNullOrEmpty(s)) return; Style(f, px); st.normal.textColor = Cl(c); st.alignment = a == Al.Left ? TextAnchor.MiddleLeft : a == Al.Mid ? TextAnchor.MiddleCenter : TextAnchor.MiddleRight; GUI.Label(Rc(r), s, st); }
    readonly GUIContent gc = new GUIContent(); public float Width(string s, Fnt f, float px) { Style(f, px); gc.text = s; return st.CalcSize(gc).x / k; }
    public void Clip(R r) { var q = Rc(r); GUI.BeginGroup(q); cx = q.x; cy = q.y; } public void Unclip() { GUI.EndGroup(); cx = cy = 0; }
  }

  class Game : IGame {
    static mainscript S { get { return mainscript.s; } } static fpscontroller P { get { return mainscript.s == null ? null : mainscript.s.player; } }
    readonly List<GameObject> made = new List<GameObject>(); List<Item> items; int itemsFor; bool god, fly, needs, freeze; float blockedAt = -9; string blocked; carscript last;
    public bool InWorld { get { return P != null && itemdatabase.s != null && itemdatabase.s.items != null; } }
    // RevaMP lets the host decide who may use developer commands. This menu follows that rule.
    static readonly PropertyInfo Allowed = Find("TLDRevamp.Net.DeveloperAccess", "Allowed"); static readonly FieldInfo Client = AccessTools.Field(AccessTools.TypeByName("TLDRevamp.Net.Mp") ?? typeof(Game), "Client");
    static PropertyInfo Find(string t, string p) { var x = AccessTools.TypeByName(t); return x == null ? null : AccessTools.Property(x, p); }
    // Playing alone counts as hosting.
    public bool IsHost { get { try { if (Client != null && Client.GetValue(null) != null) return false; return syncScript.IsHostOrSingle(); } catch (Exception) { return true; } } }
    public string Blocked { get { if (Time.unscaledTime - blockedAt > .5f) { blockedAt = Time.unscaledTime; blocked = IsHost ? null : "Only the host can use the mod menu."; try { if (blocked == null && Allowed != null && !(bool)Allowed.GetValue(null, null)) blocked = "Developer commands are set to nobody. You can change that on the F11 screen."; } catch (Exception e) { Plugin.L.LogWarning(e.Message); } if (blocked != null) { God = Fly = NoNeeds = Freeze = false; } } return blocked; } }
    public bool CanSetTime { get { return IsHost; } }
    public List<Item> Items() { var a = itemdatabase.s.items; if (items != null && itemsFor == a.Length) return items; var l = new List<Item>(); for (int i = 1; i < a.Length; i++) { if (a[i] == null) continue; string raw = Enum.GetName(typeof(itemdatabase.i), i); if (raw == "error" || raw == "notfound") continue; var it = Names.Make(i, raw, a[i].name, raw == null); if (!it.Vehicle && raw == null && a[i].GetComponentInChildren<carscript>(true) != null) it.Vehicle = true; l.Add(it); } itemsFor = a.Length; return items = l.OrderBy(x => Names.Order(x.Name), StringComparer.Ordinal).ToList(); }
    public void Spawn(int id, int cond, uint? paint, int count) {
      var p = itemdatabase.s.items[id]; for (int i = 0; i < count; i++) { GameObject go; if (paint == null) go = S.Spawn(p, false, cond, -1); else { uint c = paint.Value; go = S.Spawn(p, new Color((c >> 24 & 255) / 255f, (c >> 16 & 255) / 255f, (c >> 8 & 255) / 255f, 1f), cond < 0 ? UnityEngine.Random.Range(0, 5) : cond, -1, true); } if (go == null) continue; made.Add(go); if (i > 0) go.transform.position += new Vector3((i % 3 - 1) * .4f, .35f * i, (i / 3 % 3 - 1) * .4f); } }
    static kaposztaleves Dev { get { return kaposztaleves.s; } }
    public bool God { get { return god; } set { god = value; if (!value && Dev != null) Dev.settings.god = false; } }
    public bool Fly { get { return fly; } set { fly = value; if (!value && Dev != null) Dev.settings.fly = false; } }
    public bool NoNeeds { get { return needs; } set { needs = value; } } public bool Freeze { get { return freeze; } set { freeze = value; } } public int FlySpeed { get; set; } public string Store { get { return Plugin.Fav.Value; } set { Plugin.Fav.Value = value; } }
    public Game() { FlySpeed = 1; }
    static readonly float[] Speeds = { 4, 12, 30, 90 };
    public void Tick(bool open) {
      if (!InWorld || Dev == null) return; if (god || fly || needs || freeze) { var b = Blocked; if (b != null) return; } var p = P; if (p.Car != null) last = p.Car;
      if (god) { Dev.settings.god = true; p.survival.hp = p.survival.maxHp; } if (needs) { p.survival.food = p.survival.maxFood; p.survival.water = p.survival.maxWater; }
      if (fly && p.Car == null) { Dev.settings.fly = true; if (p.RB != null) p.RB.velocity = Vector3.zero; if (open || S.pauseMenuOpen || S.SomeInputSelected()) return; var c = p.Cam.transform; Vector3 v = Vector3.zero; if (Input.GetButton("forward")) v += c.forward; if (Input.GetButton("backward")) v -= c.forward; if (Input.GetButton("right")) v += c.right; if (Input.GetButton("left")) v -= c.right; if (Input.GetKey(KeyCode.Space)) v += Vector3.up; if (Input.GetKey(KeyCode.LeftControl)) v -= Vector3.up; if (v != Vector3.zero) p.transform.root.position += v.normalized * Speeds[FlySpeed] * (Input.GetKey(KeyCode.LeftShift) ? 4 : 1) * Time.unscaledDeltaTime; } else if (fly) Dev.settings.fly = false;
    }
    public void Fixed() { var n = napszakvaltakozas.s; if (freeze && n != null && InWorld && CanSetTime) n.startTime += Time.fixedDeltaTime; }
    public void Heal() { var s = P.survival; s.hp = s.maxHp; s.food = s.maxFood; s.water = s.maxWater; s.UpdBlood(); }
    // The game counts a day as daylight (dt, with sunrise rt at the start and sunset et at the end) followed by night (nt).
    public void Time_(int ph) { var n = napszakvaltakozas.s; float t = ph == 0 ? n.rt * .8f : ph == 1 ? n.dt * .5f : ph == 2 ? n.dt - n.et * .6f : n.dt + n.nt * .5f; n.startTime = n.time + n.tekeres - t; }
    void IGame.Time(int phase) { Time_(phase); }
    public void Sandstorm() { S.sandStormSpawn.SpawnAtPlayer(); }
    string NameOf(tosaveitemscript t) { var i = Items().FirstOrDefault(x => x.Id == t.id); return i != null ? i.Name : Names.Tidy(t.name); }
    static tosaveitemscript Save(Component c) { return c == null ? null : c.GetComponent<tosaveitemscript>() ?? c.GetComponentInParent<tosaveitemscript>(); }
    tosaveitemscript Aim() { var c = P.Cam.transform; foreach (var h in Physics.RaycastAll(c.position, c.forward, 80f, ~0, QueryTriggerInteraction.Ignore).OrderBy(x => x.distance)) { if (h.collider.transform.IsChildOf(P.transform)) continue; return h.collider.GetComponentInParent<tosaveitemscript>(); } return null; }
    public Target Looking() { if (!InWorld) return null; var t = Aim(); return t == null ? null : new Target { Name = NameOf(t), Obj = t, IsCar = t.car != null }; }
    public Target Car() {
      if (!InWorld) return null; var c = P.Car; if (c == null) { var a = Aim(); if (a != null) c = a.GetComponentInParent<carscript>(); } if (c == null) { float best = 12; foreach (var x in UnityEngine.Object.FindObjectsOfType<carscript>()) { float d = Vector3.Distance(x.transform.position, P.transform.position); if (d < best) { best = d; c = x; } } }
      if (c == null) return null; var s = Save(c); return new Target { Name = s == null ? Names.Tidy(c.name) : NameOf(s), Obj = c, IsCar = true, Fuel = FuelName(c) }; }
    static string FuelName(carscript c) { var f = c.Engine == null || c.Engine.FuelConsumption == null ? null : c.Engine.FuelConsumption.fluids.Where(x => x.amount > 0).ToList(); if (f == null || f.Count == 0) return ""; bool oil = f.Any(x => x.type == mainscript.fluidenum.oil); var m = f.OrderByDescending(x => x.amount).First().type; string n = m == mainscript.fluidenum.gas ? "gasoline" : m.ToString(); return oil && m != mainscript.fluidenum.oil ? n + " and oil mix" : n; }
    static void Refill(tankscript t, List<mainscript.fluid> mix) { if (t == null || t.F == null) throw new Exception("this car has no tank for that"); float all = mix.Sum(x => x.amount); if (all <= 0) throw new Exception("couldn't tell what goes in it"); var m = mix.Select(x => new { x.type, part = x.amount / all }).ToList(); t.F.fluids.Clear(); foreach (var x in m) t.F.ChangeOne(t.F.maxC * x.part, x.type); }
    static List<mainscript.fluid> One(mainscript.fluidenum e) { return new List<mainscript.fluid> { new mainscript.fluid { type = e, amount = 1 } }; }
    static carscript Cr(Target t) { var c = t.Obj as carscript; if (c == null) throw new Exception("that car is gone"); return c; }
    public void Fuel(Target t) { var c = Cr(t); var mix = c.Engine == null || c.Engine.FuelConsumption == null ? null : c.Engine.FuelConsumption.fluids.Where(x => x.amount > 0).ToList(); Refill(c.Tank, mix == null || mix.Count == 0 ? One(mainscript.fluidenum.gas) : mix); }
    public void Oil(Target t) { var c = Cr(t); if (c.Engine == null) throw new Exception("there's no engine in it"); if (c.Engine.T == null) throw new Exception("this engine takes its oil in the fuel"); Refill(c.Engine.T, One(c.Engine.Oilfluid)); }
    public void Coolant(Target t) { var c = Cr(t); if (c.coolant == null || c.coolant.coolant == null) throw new Exception("this car has no radiator fitted"); Refill(c.coolant.coolant, One(mainscript.fluidenum.water)); }
    // Same steps as the game's own repair, taken all the way to new.
    public void Repair(Target t) { foreach (var p in Cr(t).GetComponentsInChildren<partconditionscript>()) { if (p.state <= 0) continue; p.state = 0; p.repairValue = 0; p.Refresh(true); } }
    static Rigidbody Body(carscript c) { var r = c.RB != null ? c.RB : c.GetComponentInParent<Rigidbody>(); if (r == null) throw new Exception("couldn't move that car"); return r; }
    static void Place(Rigidbody r, Vector3 p, Quaternion q) { r.velocity = Vector3.zero; r.angularVelocity = Vector3.zero; r.transform.position = p; r.transform.rotation = q; }
    public void Flip(Target t) { var r = Body(Cr(t)); Place(r, r.transform.position + Vector3.up * 1.6f, Quaternion.Euler(0, r.transform.eulerAngles.y, 0)); }
    carscript Last() { if (last == null) throw new Exception("you haven't driven a car yet"); return last; }
    public void Bring() { if (P.Car != null) throw new Exception("you're already in it"); var r = Body(Last()); var f = P.Cam.transform.forward; f.y = 0; Place(r, P.transform.position + f.normalized * 5f + Vector3.up * 1.2f, Quaternion.Euler(0, P.Cam.transform.eulerAngles.y + 90, 0)); }
    public void GoToCar() { if (P.Car != null) throw new Exception("you're already in it"); var c = Last(); P.Teleport(c.transform.position + Vector3.up * 3f); }
    static void Kill(GameObject g) { var ch = g.GetComponent<cheatedStuff>(); if (ch == null) ch = g.AddComponent<cheatedStuff>(); ch.Delete(); }
    public void Delete(Target t) { var c = t.Obj as Component; if (c == null) throw new Exception("it's already gone"); if (P.Car != null && c.transform.root == P.transform.root) throw new Exception("get out of the car first"); var s = Save(c); Kill(s == null ? c.gameObject : s.gameObject); }
    public int SpawnedCount { get { made.RemoveAll(x => x == null); return made.Count; } }
    public int DeleteSpawned() { int n = 0; foreach (var m in made.ToArray()) { if (m == null || (P.Car != null && P.Car.transform.root == m.transform.root)) continue; Kill(m); n++; } made.RemoveAll(x => x == null); return n; }
  }
}
