// Glovebox interface. One hand-drawn surface, laid out at 760 x 560 and scaled to the window.
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Drawing.Text; using System.IO; using System.Linq; using System.Runtime.InteropServices; using System.Threading; using System.Windows.Forms; using Timer = System.Windows.Forms.Timer;
namespace Glovebox {
  public enum Page { Play, Mods, Settings }
  public class Stage : Control {
    public const int W = 760, H = 560;
    static readonly Color Back = C("252838"), Raised = C("333850"), Edge = C("4a5070"), Ivory = C("f4eedf"), Soft = C("b4b8cc"), Sun = C("f3bd4f"), SunHot = C("ffd27a"), Dark = C("20222f"), Bad = C("ff9a86");
    static Color C(string h) { return Color.FromArgb(255, Convert.ToInt32(h.Substring(0, 2), 16), Convert.ToInt32(h.Substring(2, 2), 16), Convert.ToInt32(h.Substring(4, 2), 16)); }
    class Hit { public RectangleF R; public string Id, Label; public Action Do; }
    class Card { public string Title, Body; public List<Tuple<string, Action>> Buttons = new List<Tuple<string, Action>>(); }

    public Garage G; public Settings S; public Page Page = Page.Play; public Action<string> LaunchHook = null; public Func<string> PickFolder, PickFile2; public Func<string[]> PickFiles;
    readonly Func<string, Stream> res; readonly PrivateFontCollection fonts = new PrivateFontCollection(); readonly List<IntPtr> fontMem = new List<IntPtr>(); readonly Dictionary<string, Font> fontCache = new Dictionary<string, Font>();
    List<Hit> hits = new List<Hit>(); string hover, focus, down; bool showFocus; float k = 1; Card card; string toast; Tuple<string, Action> toastDo; DateTime toastEnd; string busy; bool dropping; float scroll, scrollMax;
    public List<Mod> Mods = new List<Mod>(); public Engine Eng; public LoaderState Loader; public string Branch = ""; public bool Out, Roadworthy; bool sawGame; DateTime launchAt = DateTime.MinValue;
    readonly Timer frame = new Timer { Interval = 200 }, poll = new Timer { Interval = 1500 };

    public Stage(Func<string, Stream> resource) {
      res = resource; SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true); TabStop = true; AllowDrop = true; AccessibleRole = AccessibleRole.Client; AccessibleName = "Glovebox";
      foreach (var f in new[] { "BarlowMedium.ttf", "BarlowSemiBold.ttf" }) using (var s = res(f)) { var ms = new MemoryStream(); s.CopyTo(ms); var b = ms.ToArray(); IntPtr p = Marshal.AllocCoTaskMem(b.Length); Marshal.Copy(b, 0, p, b.Length); fonts.AddMemoryFont(p, b.Length); fontMem.Add(p); }
      frame.Tick += (a, b) => { if (toast == null || DateTime.Now > toastEnd) { toast = null; frame.Stop(); Invalidate(); } };
      poll.Tick += (a, b) => Poll();
    }
    public Updater Up; public Action Quit; public bool JustUpdated; bool newer;
    public void Begin() {
      Refresh2(); poll.Start(); if (G != null && Loader == LoaderState.Ready && !G.Running()) { try { G.WriteMenu(S.MenuOn); G.WriteTune(S.Tune, S.TuneOn); } catch (Exception e) { if (!(e is IOException || e is UnauthorizedAccessException)) throw; } Refresh2(); } // brings the built-in mods up to this version
      if (JustUpdated) Say("Updated to version " + Updater.Tag(Up.Now) + ".");
      if (Up != null) ThreadPool.QueueUserWorkItem(_ => { bool n = false; try { n = Up.Check(true); } catch (Exception) { } if (n) try { BeginInvoke((Action)(() => { newer = true; Invalidate(); })); } catch (InvalidOperationException) { } });
    }
    void CheckUpdate() { bool n = false; Work("Checking", () => n = Up.Check(false), () => { newer = n; if (!n) Say("You have the newest version."); else Page = Page.Play; }); }
    void DoUpdate() { Work("Updating", Up.Install, () => { if (Quit != null) Quit(); }); }

    // ---- state ----
    public void Refresh2() { try { Eng = G == null ? Engine.Missing : G.Engine; Loader = Eng == Engine.Unity ? G.Loader : LoaderState.None; Branch = G == null ? "" : Steam.Branch(G.Game); Mods = Eng == Engine.Unity ? G.Mods() : new List<Mod>(); Roadworthy = Eng == Engine.Unity && G.HasRoadworthy; } catch (Exception e) { if (!(e is IOException || e is UnauthorizedAccessException)) throw; Say("Some mod files couldn't be read. Close anything using them and try again."); } Invalidate(); }
    void Poll() {
      if (G == null) return; bool r = G.Running(); if (r) { sawGame = true; if (!Out) { Out = true; Invalidate(); } return; }
      if (Out && !sawGame && (DateTime.Now - launchAt).TotalSeconds > 90) { Out = false; Say("The game didn't start. Check Steam for a message."); }
      else if (Out && sawGame) { Out = false; sawGame = false; Refresh2(); int n = Loader == LoaderState.Ready && S.ModsOn ? G.LogProblems().Count : 0; if (n > 0) Say("Mods reported " + n + (n == 200 ? " or more" : "") + (n == 1 ? " error" : " errors") + " on that drive.", "Open log", OpenLog); }
    }
    public void Say(string t, string act = null, Action a = null) { toast = t; toastDo = act == null ? null : Tuple.Create(act, a); toastEnd = DateTime.Now.AddSeconds(act == null ? 5 : 8); frame.Start(); Invalidate(); }
    public void Ask(string title, string body, params object[] b) { card = new Card { Title = title, Body = body }; for (int i = 0; i < b.Length; i += 2) card.Buttons.Add(Tuple.Create((string)b[i], (Action)b[i + 1])); if (b.Length == 0) card.Buttons.Add(Tuple.Create("Close", (Action)null)); focus = "card" + (card.Buttons.Count - 1); Invalidate(); }
    static string Friendly(Exception e) { if (e is UserError) return e.Message; if (e is UnauthorizedAccessException) return "Windows didn't allow a change in that folder. Close the game and Steam's file check, then try again."; if (e is IOException) return "A file is in use or the disk is full. " + e.Message; return e.Message; }
    // Runs file work off the interface thread, then reports back.
    public void Work(string label, Action a, Action then) {
      if (busy != null) return; busy = label; Invalidate();
      ThreadPool.QueueUserWorkItem(_ => { Exception x = null; try { a(); } catch (Exception e) { x = e; } try { BeginInvoke((Action)(() => { busy = null; Refresh2(); if (x != null) Ask("That didn't work", Friendly(x)); else if (then != null) then(); })); } catch (InvalidOperationException) { } });
    }
    void Try(Action a) { try { a(); } catch (Exception e) { if (!(e is UserError || e is IOException || e is UnauthorizedAccessException || e is System.ComponentModel.Win32Exception)) throw; Ask("That didn't work", Friendly(e)); } Refresh2(); }
    void Open(string p) { Try(() => { if (!File.Exists(p) && !Directory.Exists(p)) throw new UserError("There's nothing there yet."); Process.Start(new ProcessStartInfo(p) { UseShellExecute = true }); }); }
    void OpenLog() { if (!File.Exists(G.LogFile)) { Ask("No log yet", "The log appears after you've played once with mods on."); return; } Try(() => Process.Start(new ProcessStartInfo("notepad.exe", "\"" + G.LogFile + "\"") { UseShellExecute = false })); }

    // ---- actions ----
    void Setup() { bool fix = Loader == LoaderState.Broken; Work(fix ? "Repairing" : "Installing", G.InstallLoader, () => { S.ModsOn = true; S.Save(); Say(fix ? "Mod loader repaired." : "Mod loader installed. You're ready to drive."); }); }
    void Play() {
      if (Out) return; Work("Starting", () => G.Prepare(S), () => { try { if (LaunchHook != null) LaunchHook("steam"); else Steam.Launch(); } catch (Exception) { Ask("Steam didn't open", "Start Steam yourself, then press Play again."); return; }
        Out = true; sawGame = false; launchAt = DateTime.Now; Invalidate(); });
    }
    void FindGame() { string p = PickFolder == null ? null : PickFolder(); if (p == null) return; var g = new Garage(p, res); if (g.Engine == Engine.Missing) { Ask("The game isn't in that folder", "Pick the folder that has TheLongDrive.exe in it. In Steam, right-click the game, then choose Manage and Browse local files."); return; } G = g; S.GamePath = p; S.Save(); Refresh2(); Say("Found the game."); }
    public void AddFiles(string[] files) {
      if (files == null || files.Length == 0) return; if (Eng != Engine.Unity) { Ask("Mods need the beta branch", SwitchHelp()); return; }
      if (Loader != LoaderState.Ready) { Ask("Install the mod loader first", "Mods need it to run. It takes a second.", "Install mod loader", (Action)Setup, "Not now", null); return; }
      var ok = new List<string>(); var no = new List<string>();
      Work("Adding", () => { foreach (var f in files) try { ok.Add(G.Add(f)); } catch (Exception e) { no.Add(Path.GetFileName(f) + "\n" + Friendly(e)); } }, () => { Page = Page.Mods; if (no.Count > 0) Ask(ok.Count > 0 ? "Some mods weren't added" : "That mod wasn't added", string.Join("\n\n", no.ToArray())); else Say(ok.Count == 1 ? ok[0] + " added." : ok.Count + " mods added."); });
    }
    string SwitchHelp() { return Eng == Engine.Godot ? "You have the new Godot version, which has no mod loader yet. To use mods, right-click The Long Drive in Steam, choose Properties, then Game Versions & Betas, and pick beta. Saves don't carry over between the two." : "Point Glovebox at your game in Settings first."; }
    void Toggle(Mod m) { Try(() => { if (m.BuiltIn) { S.TuneOn = !m.On; S.Save(); G.WriteTune(S.Tune, S.TuneOn); } else G.Toggle(m, !m.On); }); }
    void GetRevamp() { Work("Downloading", () => G.InstallRevamp(), () => Ask("RevaMP is in", "It replaces the game's own multiplayer. In a world, press F11 to host or join. Everyone you play with needs the same RevaMP version and the same mods, so send them Glovebox and swap codes at the bottom of this page.\n\nOnly the host can use the mod menu.")); }
    void Remove(Mod m) { Try(() => { string slot = G.Remove(m); Say(m.Name + " removed.", "Undo", () => Try(() => G.Undo(m, slot))); }); }
    void CopyCode() { Try(() => { string c = G.ShareCode(); try { Clipboard.SetText(c); } catch (ExternalException) { throw new UserError("Another program is using the clipboard. Try again."); } Say("Code copied. Send it to your friends."); }); }
    void CheckCode() { string t = ""; try { t = Clipboard.GetText(); } catch (ExternalException) { } CheckText(t); }
    public void CheckText(string t) { Try(() => { if (string.IsNullOrWhiteSpace(t) || !t.Contains("GLOVE1-")) throw new UserError("Copy your friend's code first, then press this again. Codes start with GLOVE1."); var d = G.Compare(t.Substring(t.IndexOf("GLOVE1-"))); if (d.Count == 0) Ask("You match", "You both have the same game files and the same mods."); else Ask("You don't match yet", string.Join("\n", d.Take(9).ToArray()) + (d.Count > 9 ? "\nand " + (d.Count - 9) + " more." : "")); }); }
    void SaveTune() { S.Save(); Try(() => { if (Loader == LoaderState.Ready && !Out) G.WriteTune(S.Tune, S.TuneOn); }); if (Out) Say("Saved. It takes effect next time you play."); }

    // ---- drawing helpers ----
    Font F(string fam, float px) { string key = fam + px; Font f; if (!fontCache.TryGetValue(key, out f)) { var ff = fonts.Families.FirstOrDefault(x => x.Name == fam) ?? fonts.Families.FirstOrDefault(x => x.Name.StartsWith(fam.Split(' ')[0])); f = ff == null ? new Font("Segoe UI", px, FontStyle.Regular, GraphicsUnit.Pixel) : new Font(ff, px, ff.IsStyleAvailable(FontStyle.Regular) ? FontStyle.Regular : FontStyle.Bold, GraphicsUnit.Pixel); fontCache[key] = f; } return f; }
    Font Body(float px) { return F("Barlow Medium", px); } Font Bold(float px) { return F("Barlow SemiBold", px); }
    static readonly StringFormat Typo = MakeTypo(false), TypoWrap = MakeTypo(true); static StringFormat MakeTypo(bool wrap) { var f = new StringFormat(StringFormat.GenericTypographic); f.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces; if (!wrap) { f.FormatFlags |= StringFormatFlags.NoWrap; f.Trimming = StringTrimming.EllipsisCharacter; } else f.FormatFlags &= ~StringFormatFlags.LineLimit; return f; }
    static float Wd(Graphics g, string s, Font f) { return g.MeasureString(s, f, 4000, Typo).Width; }
    static void Tx(Graphics g, string s, Font f, Color c, float x, float y, float w = 0) { using (var b = new SolidBrush(c)) if (w > 0) g.DrawString(s, f, b, new RectangleF(x, y, w, f.Size * 1.5f), Typo); else g.DrawString(s, f, b, x, y, Typo); }
    static float Wrap(Graphics g, string s, Font f, Color c, float x, float y, float w, bool draw = true) { var z = g.MeasureString(s, f, (int)w, TypoWrap); if (draw) using (var b = new SolidBrush(c)) g.DrawString(s, f, b, new RectangleF(x, y, w, z.Height + 4), TypoWrap); return z.Height; }
    static void Mid(Graphics g, string s, Font f, Color c, RectangleF r) { var z = g.MeasureString(s, f, 4000, Typo); Tx(g, s, f, c, r.X + (r.Width - z.Width) / 2, r.Y + (r.Height - z.Height) / 2); }
    static GraphicsPath Round(RectangleF r, float d) { var p = new GraphicsPath(); d *= 2; p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90); p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90); p.CloseFigure(); return p; }
    static void Fill(Graphics g, RectangleF r, float d, Color c) { using (var p = Round(r, d)) using (var b = new SolidBrush(c)) g.FillPath(b, p); }
    static void Line(Graphics g, RectangleF r, float d, Color c, float w) { using (var p = Round(r, d)) using (var n = new Pen(c, w)) g.DrawPath(n, p); }
    bool Hot(string id) { return hover == id && busy == null; }
    void Zone(string id, string label, RectangleF r, Action a) { hits.Add(new Hit { Id = id, Label = label, R = r, Do = a }); }
    void Ring(Graphics g) { if (!showFocus) return; var h = hits.FirstOrDefault(x => x.Id == focus); if (h == null) return; var r = h.R; r.Inflate(3, 3); Line(g, r, 8, Ivory, 2); }
    float Btn(Graphics g, string id, string t, float right, float y, Action a, bool main = false, bool danger = false) { // right-aligned; returns its left edge
      var f = Bold(15); float w = Wd(g, t, f) + 28; var r = new RectangleF(right - w, y, w, 34); Fill(g, r, 6, main ? (Hot(id) ? SunHot : Sun) : Hot(id) ? Edge : Raised); Mid(g, t, f, main ? Dark : danger ? Bad : Ivory, r); Zone(id, t, r, a); return r.X; }
    void Switch(Graphics g, string id, string label, float x, float y, bool on, Action a) { var r = new RectangleF(x, y, 48, 26); Fill(g, r, 13, on ? Sun : Edge); using (var b = new SolidBrush(on ? Dark : Ivory)) g.FillEllipse(b, on ? r.Right - 23 : r.X + 3, y + 3, 20, 20); Zone(id, label + (on ? ", on" : ", off"), r, a); }
    void Choice(Graphics g, string id, string title, float y, int sel, string[] names, Action<int> set, bool on) {
      var f = Bold(15); var ws = names.Select(n => Wd(g, n, f) + 24).ToArray(); float x = 720 - ws.Sum(); Fill(g, new RectangleF(x, y, ws.Sum(), 34), 6, Raised);
      for (int i = 0; i < names.Length; i++) { int v = i; var r = new RectangleF(x, y, ws[i], 34); if (i == sel) Fill(g, r, 6, on ? Sun : Edge); else if (on && Hot(id + i)) Fill(g, r, 6, Edge); Mid(g, names[i], f, i == sel && on ? Dark : on ? Ivory : Soft, r); if (on) Zone(id + i, title + ": " + names[i] + (i == sel ? ", selected" : ""), r, () => set(v)); x += ws[i]; } }
    void Row(Graphics g, float y, string t, string note, float w = 380) { Tx(g, t, Bold(17), Ivory, 40, y + 7, w); Tx(g, note, Body(14), Soft, 40, y + 30, w); }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) { Draw(e.Graphics, ClientSize.Width); }
    public void Draw(Graphics g, int width) {
      k = width / (float)W; hits = new List<Hit>(); g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.Clear(Back); g.ScaleTransform(k, k);
      string[] n = { "Play", "Mods", "Settings" }; float x = 40; for (int i = 0; i < 3; i++) { var p = (Page)i; bool sel = Page == p; var f = Bold(18); float w = Wd(g, n[i], f); Tx(g, n[i], f, sel ? Ivory : Hot("nav" + i) ? Ivory : Soft, x, 24); if (sel) Fill(g, new RectangleF(x, 52, w, 3), 1.5f, Sun); Zone("nav" + i, n[i], new RectangleF(x - 8, 16, w + 16, 42), () => { Page = p; scroll = 0; Refresh2(); }); x += w + 32; }
      if (newer) Btn(g, "update", "Update to " + Updater.Tag(Up.Next), 720, 20, DoUpdate, true);
      if (Page == Page.Play) DrawPlay(g); else if (Page == Page.Mods) DrawMods(g); else DrawSettings(g);
      if (dropping) { using (var b = new SolidBrush(Color.FromArgb(225, Back))) g.FillRectangle(b, 0, 0, W, H); Mid(g, "Drop to add mods", Bold(30), Ivory, new RectangleF(0, 0, W, H)); }
      if (card != null) DrawCard(g);
      if (toast != null) { var f = Bold(15); float w = Wd(g, toast, f), aw = toastDo == null ? 0 : Wd(g, toastDo.Item1, f) + 24; var r = new RectangleF((W - w - aw - 40) / 2, 500, w + aw + 40, 42); Fill(g, r, 6, Dark); Line(g, r, 6, Edge, 1.2f); Tx(g, toast, f, Ivory, r.X + 20, r.Y + 11); if (toastDo != null) { var z = new RectangleF(r.Right - aw - 8, r.Y + 5, aw, 32); Tx(g, toastDo.Item1, f, Sun, z.X + 6, r.Y + 11); var act = toastDo.Item2; Zone("toast", toastDo.Item1, z, () => { toast = null; act(); }); } }
      Ring(g); if (busy != null) { hits.Clear(); if (Page != Page.Play) { var r = new RectangleF(W / 2f - 100, 250, 200, 56); Fill(g, r, 6, Dark); Mid(g, busy, Bold(18), Ivory, r); } }
    }

    void DrawPlay(Graphics g) {
      int on = Mods.Count(m => m.On && !m.BuiltIn); bool ready = Loader == LoaderState.Ready; string head, line, main; Action act = null, act2 = null; string second = null;
      if (Eng == Engine.Missing) { head = "Where's the game?"; line = "Glovebox couldn't find The Long Drive in your Steam libraries."; main = "Find my game"; act = FindGame; }
      else if (Out) { head = "Playing"; line = "Glovebox will be here when you get back."; main = "Playing"; }
      else if (Eng == Engine.Godot) { head = "New Godot version"; line = "Mods don't work on this version yet. The beta branch supports them."; main = "Play"; act = Play; second = "Switch to beta"; act2 = () => Ask("How to switch to beta", SwitchHelp()); }
      else if (Eng == Engine.Unknown) { head = "Game files look incomplete"; line = "Ask Steam to verify the game's files, then come back."; main = "Play"; act = Play; }
      else if (Loader == LoaderState.None) { head = "Mods aren't set up yet"; line = "One click adds BepInEx, the loader that starts your mods."; main = "Set up mods"; act = Setup; second = "Play without mods"; act2 = Play; }
      else if (Loader == LoaderState.Broken) { head = "The mod loader needs a repair"; line = "Some of its files are missing. Your mods are safe."; main = "Repair"; act = Setup; second = "Play anyway"; act2 = Play; }
      else { head = "Ready to play"; string br = Branch == "" || Branch == "public" ? "Main version" : char.ToUpper(Branch[0]) + Branch.Substring(1) + " branch"; line = br + (Roadworthy ? " with Roadworthy" : "") + (!S.ModsOn ? ", mods off." : on == 0 ? ", no mods added." : on == 1 ? ", 1 mod on." : ", " + on + " mods on."); main = "Play"; act = Play; }
      Tx(g, head, Bold(36), Ivory, 40, 170); Tx(g, line, Body(17), Soft, 41, 222, 660); bool dis = act == null || busy != null; var r = new RectangleF(40, 270, 240, 64); Fill(g, r, 8, dis ? Raised : Hot("play") ? SunHot : Sun); Mid(g, busy ?? main, Bold(24), dis ? Soft : Dark, r); if (!dis) Zone("play", main, r, act);
      if (second != null && busy == null) Btn(g, "second", second, 40 + Wd(g, second, Bold(15)) + 28, 350, act2);
      if (ready && !Out && Eng == Engine.Unity) { Switch(g, "modsOn", "Play with mods", 40, 356, S.ModsOn, () => { S.ModsOn = !S.ModsOn; S.Save(); Try(() => G.SetModsOn(S.ModsOn)); }); Tx(g, "Play with mods", Bold(16), Ivory, 100, 359); }
    }

    void DrawMods(Graphics g) {
      var list = Mods.Where(m => !m.BuiltIn).ToList(); if (Loader != LoaderState.Ready) { Tx(g, Eng == Engine.Unity ? "Set up mods first" : Eng == Engine.Missing ? "Glovebox needs to find your game" : "Mods need the beta branch", Bold(26), Ivory, 40, 110); float h = Wrap(g, Eng == Engine.Unity ? "It's one click, and there's nothing to download." : SwitchHelp(), Body(16), Soft, 41, 152, 620); if (Eng == Engine.Unity) Btn(g, "setup", "Set up mods", 40 + Wd(g, "Set up mods", Bold(15)) + 28, 168 + h, Setup, true); return; }
      const float top = 84, bot = 462, rh = 58; bool rev = Mods.Any(m => m.Parts.Contains("plugins/TLDRevamp")); int ex = rev ? 1 : 2; scrollMax = Math.Max(0, (list.Count + ex) * rh - (bot - top)); scroll = Math.Max(0, Math.Min(scroll, scrollMax)); var clip = g.Save(); g.SetClip(new RectangleF(0, top, W, bot - top));
      for (int i = 0; i < list.Count + ex; i++) { float y = top + i * rh - scroll; if (y > bot || y + rh < top) continue; bool vis = y + 10 >= top && y + 46 <= bot; int before = hits.Count;
        if (i == 0) { Row(g, y, "In-game menu", "Spawn things, fly and fix cars. Host only, from the pause menu or F7.", 560); Switch(g, "menu", "In-game menu", 672, y + 16, S.MenuOn, () => { S.MenuOn = !S.MenuOn; S.Save(); Try(() => { if (!Out) G.WriteMenu(S.MenuOn); }); }); }
        else if (i < ex) { Row(g, y, "Multiplayer fix", "Swaps in TLD RevaMP, built to keep cars and items in sync.", 500); Btn(g, "revamp", "Install", 720, y + 12, GetRevamp, true); }
        else { var m = list[i - ex]; Tx(g, m.Name, Bold(17), m.On ? Ivory : Soft, 40, y + 7, 480); Tx(g, (m.Version == "" ? "Version not listed" : "Version " + m.Version) + (m.Kind == "TLDLoader" ? ", runs through RevaMP" : ""), Body(14), Soft, 40, y + 30, 480); Btn(g, "rm" + m.Key, "Remove", 656, y + 12, () => Remove(m)); Switch(g, "sw" + m.Key, m.Name, 672, y + 16, m.On, () => Toggle(m)); }
        if (!vis) hits.RemoveRange(before, hits.Count - before); }
      g.Restore(clip); if (scrollMax > 0) { float vh = bot - top, th = vh * vh / (vh + scrollMax); Fill(g, new RectangleF(738, top + (vh - th) * scroll / scrollMax, 4, th), 2, Edge); }
      if (toast == null) { float x = Btn(g, "add", "Add mods", 40 + Wd(g, "Add mods", Bold(15)) + 28, 490, () => AddFiles(PickFiles == null ? null : PickFiles()), true); float w = Wd(g, "Add mods", Bold(15)) + 28, w2 = Wd(g, "Open folder", Bold(15)) + 28; Btn(g, "folder", "Open folder", 40 + w + 10 + w2, 490, () => Open(G.Plugins)); float q = Btn(g, "check", "Check friend's code", 720, 490, CheckCode); Btn(g, "copy", "Copy my code", q - 10, 490, CopyCode); }
    }

    static bool Same(Tune a, Tune b) { return a.Mirrors == b.Mirrors && a.Shadow == b.Shadow && a.Lights == b.Lights; } static Tune Most() { return new Tune { Mirrors = 10, Shadow = 30, Lights = 1 }; }
    void DrawSettings(Graphics g) {
      const float rh = 62; float y = 78, x; bool u = Eng == Engine.Unity, rev = Mods.Any(m => m.On && m.Parts.Contains("plugins/TLDRevamp"));
      Row(g, y, "Lag fixes", rev ? "Off, because RevaMP has its own." : "Fewer mirror redraws, shorter shadows, VSync off."); Choice(g, "lag", "Lag fixes", y + 12, rev || !S.TuneOn ? 0 : Same(S.Tune, Most()) ? 2 : 1, new[] { "Off", "Balanced", "Most frames" }, v => { S.TuneOn = v > 0; if (v > 0) { int cap = S.Tune.FrameCap; S.Tune = v == 2 ? Most() : new Tune(); S.Tune.FrameCap = cap; } SaveTune(); }, !rev); y += rh;
      int[] caps = { 0, 60, 120, 144 }; bool en = S.TuneOn && !rev; Row(g, y, "Frame cap", en ? "The most frames per second the game may draw." : "Turn on lag fixes to use this."); Choice(g, "cap", "Frame cap", y + 12, Math.Max(0, Array.IndexOf(caps, S.Tune.FrameCap)), new[] { "Game's", "60", "120", "144" }, v => { S.Tune.FrameCap = caps[v]; SaveTune(); }, en); y += rh;
      Row(g, y, "Save backups", S.BackupSaves ? "Made each time you play. The newest ten are kept." : "Off."); if (G != null) { Switch(g, "bak", "Save backups", 672, y + 16, S.BackupSaves, () => { S.BackupSaves = !S.BackupSaves; S.Save(); }); Btn(g, "bopn", "Open", 656, y + 12, () => Open(G.Backups)); } y += rh;
      Row(g, y, "Mod loader", !u ? "Needs the beta branch." : Loader == LoaderState.Ready ? "BepInEx " + G.LoaderVersion : Loader == LoaderState.Broken ? "Some files are missing." : "Not installed."); if (u && Loader == LoaderState.None) Btn(g, "ins", "Install", 720, y + 12, Setup, true); else if (u) { x = Btn(g, "del", "Remove", 720, y + 12, () => Ask("Remove the mod loader?", "The game will start without mods. Your mods and their settings stay in the folder, so installing the loader again brings them back.", "Remove loader", (Action)(() => Work("Removing", G.RemoveLoader, () => Say("Mod loader removed."))), "Keep it", null), false, true); Btn(g, "rep", "Repair", x - 8, y + 12, Setup); } y += rh;
      Row(g, y, "Game folder", G == null ? "Not found yet." : G.Game, 480); x = Btn(g, "chg", G == null ? "Find" : "Change", 720, y + 12, FindGame, G == null); if (G != null) Btn(g, "opn", "Open", x - 8, y + 12, () => Open(G.Game)); y += rh;
      Row(g, y, "Mod log", "What your mods said last time you played."); if (u) Btn(g, "log", "Open", 720, y + 12, OpenLog); y += rh;
      if (toast == null) { Row(g, y, "Glovebox " + (Up == null ? "" : Updater.Tag(Up.Now)), "Fan-made, not from the game's developers."); x = Btn(g, "lic", "Credits", 720, y + 12, () => Ask("Credits", "BepInEx by the BepInEx team and Mono.Cecil by Jb Evain, both under the MIT license. The multiplayer fix is TLD RevaMP by its own authors, under GPL-3.0, downloaded from its GitHub page. Barlow by Jeremy Tribby, under the SIL Open Font License.\n\nThe Long Drive is made by Genesz. Glovebox includes none of its files.")); if (Up != null) Btn(g, "upd", "Check for updates", x - 8, y + 12, CheckUpdate); }
    }
    void DrawCard(Graphics g) {
      hits.Clear(); using (var b = new SolidBrush(Color.FromArgb(190, Dark))) g.FillRectangle(b, 0, 0, W, H); float w = 540, bh = Wrap(g, card.Body, Body(16), Ivory, 0, 0, w - 56, false), h = 76 + bh + 72; var r = new RectangleF((W - w) / 2, (H - h) / 2, w, h); Fill(g, r, 10, Raised); Tx(g, card.Title, Bold(23), Ivory, r.X + 28, r.Y + 22, w - 56); Wrap(g, card.Body, Body(16), Ivory, r.X + 28, r.Y + 62, w - 56);
      float x = r.Right - 28; var bs = card.Buttons; for (int i = 0; i < bs.Count; i++) { var a = bs[i].Item2; string id = "card" + i; var f = Bold(15); float bw = Wd(g, bs[i].Item1, f) + 28; var q = new RectangleF(x - bw, r.Bottom - 54, bw, 34); Fill(g, q, 6, i == 0 ? (Hot(id) ? SunHot : Sun) : Hot(id) ? Dark : Edge); Mid(g, bs[i].Item1, f, i == 0 ? Dark : Ivory, q); Zone(id, bs[i].Item1, q, () => { card = null; if (a != null) a(); Invalidate(); }); x -= bw + 10; }
    }

    // ---- input ----
    PointF Pt(Point p) { return new PointF(p.X / k, p.Y / k); } Hit At(Point p) { var q = Pt(p); return hits.LastOrDefault(h => h.R.Contains(q)); }
    protected override void OnMouseMove(MouseEventArgs e) { var h = At(e.Location); string id = h == null ? null : h.Id; if (id != hover) { hover = id; Cursor = h == null ? Cursors.Default : Cursors.Hand; Invalidate(); } }
    protected override void OnMouseLeave(EventArgs e) { hover = null; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { Focus(); showFocus = false; if (e.Button != MouseButtons.Left) return; var h = At(e.Location); down = h == null ? null : h.Id; if (h != null) focus = h.Id; Invalidate(); }
    protected override void OnMouseUp(MouseEventArgs e) { if (e.Button != MouseButtons.Left) return; var h = At(e.Location); if (h != null && h.Id == down && h.Do != null) h.Do(); down = null; Invalidate(); }
    protected override void OnMouseWheel(MouseEventArgs e) { if (card == null && Page == Page.Mods && scrollMax > 0) { scroll = Math.Max(0, Math.Min(scrollMax, scroll - e.Delta * .55f)); Invalidate(); } }
    protected override bool IsInputKey(Keys d) { return true; }
    protected override bool ProcessDialogKey(Keys d) { if ((d & Keys.KeyCode) == Keys.Tab) { Step((d & Keys.Shift) != 0 ? -1 : 1); return true; } return base.ProcessDialogKey(d); }
    void Step(int by) { if (hits.Count == 0) return; int i = hits.FindIndex(h => h.Id == focus); i = i < 0 ? (by > 0 ? 0 : hits.Count - 1) : (i + by + hits.Count) % hits.Count; focus = hits[i].Id; showFocus = true; AccessibleName = hits[i].Label; AccessibilityNotifyClients(AccessibleEvents.NameChange, -1); if (Page == Page.Mods && card == null) { } Invalidate(); }
    protected override void OnKeyDown(KeyEventArgs e) {
      if (e.KeyCode == Keys.Tab) { Step(e.Shift ? -1 : 1); e.Handled = true; } else if (e.KeyCode == Keys.Down || e.KeyCode == Keys.PageDown) { scroll += 64; Invalidate(); } else if (e.KeyCode == Keys.Up || e.KeyCode == Keys.PageUp) { scroll -= 64; Invalidate(); }
      else if (e.KeyCode == Keys.Escape && card != null) { card = null; Invalidate(); } else if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { var h = hits.FirstOrDefault(x => x.Id == focus); if (h != null && h.Do != null && (showFocus || card != null)) h.Do(); e.Handled = true; Invalidate(); }
    }
    protected override void OnDragEnter(DragEventArgs e) { if (e.Data.GetDataPresent(DataFormats.FileDrop) && busy == null) { e.Effect = DragDropEffects.Copy; dropping = true; Invalidate(); } }
    protected override void OnDragLeave(EventArgs e) { dropping = false; Invalidate(); }
    protected override void OnDragDrop(DragEventArgs e) { dropping = false; Invalidate(); AddFiles(e.Data.GetData(DataFormats.FileDrop) as string[]); }
    public void Press(string id) { var h = hits.FirstOrDefault(x => x.Id == id); if (h == null) throw new Exception("no control " + id + " in " + string.Join(",", hits.Select(x => x.Id).ToArray())); h.Do(); }
    public IEnumerable<string> Ids { get { return hits.Select(h => h.Id); } } public void Finish() { toast = null; }
    public void ShowFocus(string id) { focus = id; showFocus = true; }
  }
}
