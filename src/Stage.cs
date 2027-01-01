// Glovebox interface, drawn to look like the game's own menu: cream keys on the left, a dark wood panel on the right.
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Drawing.Text; using System.IO; using System.Linq; using System.Runtime.InteropServices; using System.Threading; using System.Windows.Forms; using Timer = System.Windows.Forms.Timer;
namespace Glovebox {
  public enum Page { Play, Mods, Settings }
  public class Stage : Control {
    public const int W = 960, H = 600;
    static readonly Color Ink = C("3b3a32"), White = C("f3f1ea"), Grey = C("b3b0a8"), Green = C("258f17"), Red = C("a51e1e"), Orange = C("ff9d1e"), Title = C("f1720e"), Blue = C("386b9e"), Head = C("6fb0ff"), Navy = C("222a36"), Tab = C("2e333d");
    static Color C(string h) { return Color.FromArgb(255, Convert.ToInt32(h.Substring(0, 2), 16), Convert.ToInt32(h.Substring(2, 2), 16), Convert.ToInt32(h.Substring(4, 2), 16)); }
    class Hit { public RectangleF R; public string Id, Label; public Action Do; }
    class Card { public string Title, Body; public List<Tuple<string, Action>> Buttons = new List<Tuple<string, Action>>(); }

    public Garage G; public Shop Shop; public Outside Out2; public Settings S; public Page Page = Page.Play; public Action<string> LaunchHook = null; public Func<string> PickFolder, PickFile2; public Func<string[]> PickFiles; public Func<string> Clock = () => DateTime.Now.ToString("HH:mm");
    readonly Func<string, Stream> res; readonly PrivateFontCollection fonts = new PrivateFontCollection(); readonly List<IntPtr> fontMem = new List<IntPtr>(); readonly Dictionary<float, Font> fontCache = new Dictionary<float, Font>();
    List<Hit> hits = new List<Hit>(); string hover, focus, down; bool showFocus; float k = 1; Card card; string toast; Tuple<string, Action> toastDo; DateTime toastEnd; string busy; bool dropping; float scroll, scrollMax; int tab; Bitmap wood, wall;
    public List<Mod> Mods = new List<Mod>(); public List<ShopMod> Listed = new List<ShopMod>(); public List<OutMod> Brought = new List<OutMod>(); public Engine Eng; public LoaderState Loader; public string Branch = ""; public bool Out, Waiting, Closing, Roadworthy; DateTime closeAt; public double StuckAfter = 20; DateTime launchAt = DateTime.MinValue;
    readonly Timer frame = new Timer { Interval = 200 }, poll = new Timer { Interval = 1500 };
    bool New { get { return Eng == Engine.Godot && Shop != null; } }

    public Stage(Func<string, Stream> resource) {
      res = resource; SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true); TabStop = true; AllowDrop = true; AccessibleRole = AccessibleRole.Client; AccessibleName = "Glovebox";
      using (var s = res("LiberationSans-Bold.ttf")) { var ms = new MemoryStream(); s.CopyTo(ms); var b = ms.ToArray(); IntPtr p = Marshal.AllocCoTaskMem(b.Length); Marshal.Copy(b, 0, p, b.Length); fonts.AddMemoryFont(p, b.Length); fontMem.Add(p); }
      frame.Tick += (a, b) => { if (toast == null || DateTime.Now > toastEnd) { toast = null; frame.Stop(); Invalidate(); } }; string shown = ""; poll.Tick += (a, b) => { Poll(); if (Clock() != shown) { shown = Clock(); Invalidate(); } };
    }
    public Updater Up; public Action Quit; public bool JustUpdated; bool newer, later;
    public void Begin() {
      Refresh2(); poll.Start(); if (G != null && Loader == LoaderState.Ready && !G.Running()) { try { G.WriteMenu(S.MenuOn); G.WriteTune(S.Tune, S.TuneOn); } catch (Exception e) { if (!(e is UserError || e is IOException || e is UnauthorizedAccessException)) throw; } Refresh2(); } // brings the built-in mods up to this version
      if (JustUpdated) { S.NewsHidden = false; Say("Updated to version " + Updater.Tag(Up.Now) + "."); }
      ThreadPool.QueueUserWorkItem(_ => { bool n = false; var done = new List<string>(); try { if (Shop != null && Shop.Refresh() && New && S.AutoMods) done = Shop.Update(); } catch (Exception) { } try { n = Up != null && Up.Check(true); } catch (Exception) { }
        try { BeginInvoke((Action)(() => { Refresh2(); if (done.Count > 0) Say(done.Count == 1 ? done[0] + " was updated." : done.Count + " mods were updated."); if (n) { newer = true; Auto(); } Invalidate(); })); } catch (InvalidOperationException) { } });
    }
    // With automatic updates on, the new version goes straight in. If that doesn't work out, it asks the way it always did.
    void Auto() {
      if (!S.AutoApp || JustUpdated || card != null || busy != null) { Offer(); return; } busy = "Updating"; Invalidate();
      ThreadPool.QueueUserWorkItem(_ => { bool ok = false; try { Up.Install(); ok = true; } catch (Exception) { } try { BeginInvoke((Action)(() => { busy = null; if (ok) { if (Quit != null) Quit(); } else Offer(); Invalidate(); })); } catch (InvalidOperationException) { } });
    }
    // Shown once each time Glovebox opens, until the update is in.
    void Offer() { if (card != null || later || busy != null) return; var c = Shop == null ? null : Shop.Changes.FirstOrDefault(x => x.Title.StartsWith(Updater.Tag(Up.Next))); string what = c == null ? "" : "\n\n" + string.Join("\n", c.Lines.Take(7).Select(l => "- " + l).ToArray());
      Ask("Update available", "Glovebox " + Updater.Tag(Up.Next) + " is out. You have " + Updater.Tag(Up.Now) + ". It takes a few seconds, and your mods and settings stay." + what, "Update now", (Action)DoUpdate, "Later", (Action)(() => later = true)); }
    void CheckUpdate() { bool n = false, wait = false; var done = new List<string>(); Work("Checking", () => { n = Up.Check(false); if (Shop == null || !Shop.Refresh() || !New) return; if (Shop.Ready && Shop.Behind && G.Running()) wait = true; else done = Shop.Update(); }, () => { newer = n; if (n) { later = false; Offer(); } else Say(wait ? "There's an update. Close the game and press Play to get it." : done.Count > 0 ? string.Join(" and ", done.ToArray()) + " updated." : "You have the newest version."); }); }
    void DoUpdate() { Work("Updating", Up.Install, () => { if (Quit != null) Quit(); }); }

    // ---- state ----
    public void Refresh2() { try { Eng = G == null ? Engine.Missing : G.Engine; Loader = Eng == Engine.Unity ? G.Loader : LoaderState.None; Branch = G == null ? "" : Steam.Branch(G.Game); Mods = Eng == Engine.Unity ? G.Mods() : new List<Mod>(); Roadworthy = Eng == Engine.Unity && G.HasRoadworthy; if (Shop != null) { Shop.Game = Eng == Engine.Godot ? G.Game : null; Listed = Shop.Mods(); } Brought = Out2 != null && New ? Out2.Mods() : new List<OutMod>(); } catch (Exception e) { if (!(e is IOException || e is UnauthorizedAccessException)) throw; Say("Some mod files couldn't be read. Close anything using them and try again."); } Invalidate(); }
    void Poll() {
      if (G == null) return; bool r = G.Running(); if (r) { if (!Out) { Out = true; Waiting = false; Invalidate(); } if (Closing && (DateTime.Now - closeAt).TotalSeconds > StuckAfter) { Closing = false; Stuck(); } return; }
      if (Waiting && (DateTime.Now - launchAt).TotalSeconds > 60) { Waiting = false; ThreadPool.QueueUserWorkItem(_ => Wheel.Stop()); Invalidate(); }
      if (Out) { Out = false; ThreadPool.QueueUserWorkItem(_ => Wheel.Stop()); if (Closing) { Closing = false; card = null; } Refresh2(); int n = Loader == LoaderState.Ready && S.ModsOn ? G.LogProblems().Count : 0; if (n > 0) Say("Mods reported " + n + (n == 200 ? " or more" : "") + (n == 1 ? " error" : " errors") + " on that drive.", "Open log", OpenLog); }
    }
    void AskClose() { Ask("Close the game?", (Eng == Engine.Godot ? "Anything since the last save is lost. The game autosaves every few minutes, or press F6 in the game to save now." : "This version doesn't save when it closes. Save in the game first.") + " If you're hosting, your friends are disconnected.", "Close game", (Action)(() => CloseGame(false)), "Keep playing", null); }
    void CloseGame(bool force) { if (G.CloseGame(force)) { Closing = true; closeAt = DateTime.Now; Invalidate(); } else if (G.Running()) Stuck(); }
    void Stuck() { Ask("The game isn't closing", "It may be busy or frozen. Force it to close? Anything you haven't saved is lost.", "Force close", (Action)Force, "Wait", null); }
    void Force() { bool ok = false; Closing = false; Work("Closing", () => ok = G.ForceEnd(), () => { Poll(); if (ok) Say("The game is closed."); else Ask("Still there", "Not even Windows can end it. Restart your PC before you play again."); }); }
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
      if (Out || Waiting && (DateTime.Now - launchAt).TotalSeconds < 3) return; IntPtr top = TopLevelControl == null ? Handle : TopLevelControl.Handle; Work("Starting", () => { if (!G.Running()) G.Tidy(); if (Out2 != null) Out2.ClearOurs(); Fresh(); G.Prepare(S); TakeWheel(top); }, () => { if (Wheel.On) Say(Wheel.Name + " is ready. Leave Glovebox open while you play."); try { if (LaunchHook != null) LaunchHook("steam"); else Steam.Launch(); } catch (Exception) { Ask("Steam didn't open", "Start Steam yourself, then press Play again."); return; }
        Waiting = true; launchAt = DateTime.Now; if (G.BackupProblem) Say("Your saves couldn't be backed up this time. Starting anyway."); Invalidate(); }); // only the running game counts as playing: Steam's own window can be cancelled
    }
    // Before the game starts, or it has the wheel for itself. While Glovebox is open and the game runs, it stays ours.
    void TakeWheel(IntPtr top) { if (S.Wheel && New && Shop != null && Shop.Ready && Shop.ModsOn && !G.Running()) try { Wheel.Start(top); } catch (Exception) { } }
    // Closing it now would take the wheel out of the game.
    bool leave; public bool MayClose() { if (leave || !Wheel.On || !Out) return true; Ask("Your steering wheel needs Glovebox", "The game gets the wheel from Glovebox. If you close it now, the wheel stops working until you start the game again.", "Minimize", (Action)(() => { var f = FindForm(); if (f != null) f.WindowState = FormWindowState.Minimized; }), "Close anyway", (Action)(() => { leave = true; if (Quit != null) Quit(); })); return false; }
    // The newest version goes in right before the game starts. Without internet it just starts.
    void Fresh() { if (!S.AutoMods || !New || Shop == null || !Shop.Ready || !Shop.ModsOn) return; try { if (Shop.Refresh()) Shop.Update(); } catch (UserError) { } catch (IOException) { } catch (UnauthorizedAccessException) { } }
    void FindGame() { string p = PickFolder == null ? null : PickFolder(); if (p == null) return; var g = new Garage(p, G == null ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Glovebox", "old-game-loader-1.zip") : G.PackFile); if (g.Engine == Engine.Missing) { Ask("The game isn't in that folder", "Pick the folder that has TheLongDrive.exe in it. In Steam, right-click the game, then choose Manage and Browse local files."); return; } G = g; S.GamePath = p; S.Save(); Refresh2(); Say("Found the game."); }
    public void AddFiles(string[] files) {
      if (files == null || files.Length == 0) return; if (New && Out2 != null) { var theirs = files.Where(Outside.Is).ToArray(); if (theirs.Length > 0) { AddTheirs(theirs, files.Except(theirs).ToArray()); return; } } if (New) { var good = new List<string>(); var bad = new List<string>(); Work("Adding", () => { foreach (var f in files) try { good.Add(Shop.Add(f)); } catch (Exception e) { bad.Add(Path.GetFileName(f) + "\n" + Friendly(e)); } }, () => { Page = Page.Mods; if (good.Count > 0) { kind = 1; scroll = 0; } if (bad.Count > 0) Ask("That mod wasn't added", string.Join("\n\n", bad.ToArray())); else Say(good[0] + " added."); }); return; }
      if (Eng != Engine.Unity) { Ask("Glovebox needs your game first", SwitchHelp()); return; }
      if (Loader != LoaderState.Ready) { Ask("Install the mod loader first", "Mods need it to run. It takes a second.", "Install mod loader", (Action)Setup, "Not now", null); return; }
      var ok = new List<string>(); var no = new List<string>();
      Work("Adding", () => { foreach (var f in files) try { ok.Add(G.Add(f)); } catch (Exception e) { no.Add(Path.GetFileName(f) + "\n" + Friendly(e)); } }, () => { Page = Page.Mods; if (no.Count > 0) Ask(ok.Count > 0 ? "Some mods weren't added" : "That mod wasn't added", string.Join("\n\n", no.ToArray())); else Say(ok.Count == 1 ? ok[0] + " added." : ok.Count + " mods added."); });
    }
    // Mods from TLD Workshop aren't ours and can do anything on the computer, so it asks first.
    void AddTheirs(string[] files, string[] rest) {
      var l = new List<OutMod>(); var bad = new List<string>(); foreach (var f in files) try { var m = Outside.Look(f); Out2.Check(m); l.Add(m); } catch (Exception e) { if (!(e is UserError || e is IOException || e is UnauthorizedAccessException)) throw; bad.Add(Path.GetFileName(f) + "\n" + Friendly(e)); }
      Page = Page.Mods; kind = 2; scroll = 0; if (l.Count == 0) { Ask("That mod wasn't added", string.Join("\n\n", bad.ToArray())); return; } var need = new List<string>();
      Ask(l.Count == 1 ? "Add this mod?" : "Add these mods?", string.Join("\n", l.Take(8).Select(m => m.Name + " " + m.Version + ", by " + m.Author).ToArray()) + "\n\nMods from other people can do anything a program on your PC can. Only add ones you got from TLD Workshop or from somebody you trust.", "Add", (Action)(() => Work("Adding", () => { foreach (var m in l) Out2.Add(m); var on = new HashSet<string>(Out2.Mods().Where(m => m.On).Select(m => m.Id)); need = l.SelectMany(m => m.Needs).Distinct().Where(n => !on.Contains(n)).ToList(); }, () => {
        if (bad.Count > 0) Ask("Some mods weren't added", string.Join("\n\n", bad.ToArray())); else if (need.Count > 0) Ask("It needs another mod", "Get this from TLD Workshop too, or it won't start:\n\n" + string.Join("\n", need.Take(9).ToArray()), "Open TLD Workshop", (Action)OpenSite, "Close", null); else Say(l.Count == 1 ? l[0].Name + " added." : l.Count + " mods added."); if (rest.Length > 0) AddFiles(rest); })), "Cancel", null);
    }
    void OpenSite() { Try(() => OpenPage(Outside.Site)); }
    string SwitchHelp() { return "Point Glovebox at your game in Settings first."; }
    void InstallAll() { Work("Installing", () => Shop.InstallAll(), () => { Page = Page.Mods; kind = 0; Say("You have all the mods, and they're up to date."); }); }
    // The first Play brings in everything Glovebox does, then starts the game.
    void FirstPlay() { Work("Setting up", () => Shop.InstallParts(), Play); }
    void InstallOne(ShopMod m) { Work("Installing", () => Shop.Install(m.Id), () => Say(m.Name + (m.Installed ? " updated." : " installed."))); }
    // Ours come from GitHub. For an imported one, you pick its newer .zip.
    void UpdateOne(ShopMod m) {
      if (!m.Listed) { AddFiles(PickFiles == null ? null : PickFiles()); return; } bool got = false;
      Work("Checking", () => { if (!Shop.Refresh()) throw new UserError("Couldn't reach GitHub. Check your internet connection and try again."); var n = Shop.Mods().First(x => x.Id == m.Id); if (got = n.Old) Shop.Install(n.Id); }, () => Say(m.Name + (got ? " updated." : " is up to date."))); }
    void Versions() { Ask("Change the game version", "Steam keeps the versions of the game:\n\nnew-test is the new game. The Glovebox mods are for this one.\nbeta is the old multiplayer version. It has its own mods.\n\nIn the window that opens, choose Game Versions & Betas and pick one. Worlds don't carry over between them.", "Open in Steam", (Action)(() => Try(() => Process.Start(new ProcessStartInfo("steam://gameproperties/" + Steam.AppId) { UseShellExecute = true }))), "Close", null); }
    void Toggle(Mod m) { Try(() => { if (m.BuiltIn) { S.TuneOn = !m.On; S.Save(); G.WriteTune(S.Tune, S.TuneOn); } else G.Toggle(m, !m.On); }); }
    void GetRevamp() { Work("Downloading", () => G.InstallRevamp(), () => Ask("RevaMP is in", "It replaces the game's own multiplayer. In a world, press F11 to host or join. Everyone you play with needs the same RevaMP version and the same mods, so send them Glovebox and swap codes at the bottom of this page.\n\nOnly the host can use the mod menu.")); }
    void Remove(Mod m) { Try(() => { string slot = G.Remove(m); Say(m.Name + " removed.", "Undo", () => Try(() => G.Undo(m, slot))); }); }
    void CopyCode() { Try(() => { string c = G.ShareCode(); try { Clipboard.SetText(c); } catch (ExternalException) { throw new UserError("Another program is using the clipboard. Try again."); } Say("Code copied. Send it to your friends."); }); }
    void CheckCode() { string t = ""; try { t = Clipboard.GetText(); } catch (ExternalException) { } CheckText(t); }
    public void CheckText(string t) { Try(() => { if (string.IsNullOrWhiteSpace(t) || !t.Contains("GLOVE1-")) throw new UserError("Copy your friend's code first, then press this again. Codes start with GLOVE1."); var d = G.Compare(t.Substring(t.IndexOf("GLOVE1-"))); if (d.Count == 0) Ask("You match", "You both have the same game files and the same mods."); else Ask("You don't match yet", string.Join("\n", d.Take(9).ToArray()) + (d.Count > 9 ? "\nand " + (d.Count - 9) + " more." : "")); }); }
    void SaveTune() { S.Save(); Try(() => { if (Loader == LoaderState.Ready && !Out) G.WriteTune(S.Tune, S.TuneOn); }); if (Out) Say("Saved. It takes effect next time you play."); }

    // ---- drawing helpers ----
    Font F(float px) { Font f; if (!fontCache.TryGetValue(px, out f)) fontCache[px] = f = new Font(fonts.Families[0], px, FontStyle.Bold, GraphicsUnit.Pixel); return f; }
    static readonly StringFormat Typo = MakeTypo(false), TypoWrap = MakeTypo(true); static StringFormat MakeTypo(bool wrap) { var f = new StringFormat(StringFormat.GenericTypographic); f.FormatFlags |= StringFormatFlags.MeasureTrailingSpaces; if (!wrap) { f.FormatFlags |= StringFormatFlags.NoWrap; f.Trimming = StringTrimming.EllipsisCharacter; } else f.FormatFlags &= ~StringFormatFlags.LineLimit; return f; }
    static float Wd(Graphics g, string s, Font f) { s = Lang.T(s); return g.MeasureString(s, f, 4000, Typo).Width; }
    static void Put(Graphics g, string s, Font f, Brush b, float x, float y, float w) { s = Lang.T(s); if (w > 0) g.DrawString(s, f, b, new RectangleF(x, y, w, f.Size * 1.5f), Typo); else g.DrawString(s, f, b, x, y, Typo); }
    // The game's letters all have a soft edge: dark round light letters, pale round dark ones.
    static void Tx(Graphics g, string s, Font f, Color c, float x, float y, float w = 0, Color? edge = null, float e = .9f) { var ed = edge ?? Color.FromArgb(120, 0, 0, 0); using (var b = new SolidBrush(ed)) for (int i = 0; i < 8; i++) Put(g, s, f, b, x + e * (float)Math.Cos(i * Math.PI / 4), y + e * (float)Math.Sin(i * Math.PI / 4), w); using (var b = new SolidBrush(c)) Put(g, s, f, b, x, y, w); }
    static float Wrap(Graphics g, string s, Font f, Color c, float x, float y, float w, bool draw = true) { s = Lang.T(s); var z = g.MeasureString(s, f, (int)w, TypoWrap); if (draw) { var r = new RectangleF(x, y, w, z.Height + 4); using (var b = new SolidBrush(Color.FromArgb(150, 0, 0, 0))) g.DrawString(s, f, b, new RectangleF(x + .8f, y + .8f, w, z.Height + 4), TypoWrap); using (var b = new SolidBrush(c)) g.DrawString(s, f, b, r, TypoWrap); } return z.Height; }
    static void Mid(Graphics g, string s, Font f, Color c, RectangleF r, Color? edge = null) { s = Lang.T(s); var z = g.MeasureString(s, f, 4000, Typo); Tx(g, s, f, c, r.X + (r.Width - z.Width) / 2, r.Y + (r.Height - z.Height) / 2, 0, edge); }
    static GraphicsPath Round(RectangleF r, float d) { var p = new GraphicsPath(); d *= 2; p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90); p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90); p.CloseFigure(); return p; }
    static void Fill(Graphics g, RectangleF r, float d, Color c) { using (var p = Round(r, d)) using (var b = new SolidBrush(c)) g.FillPath(b, p); }
    static void Line(Graphics g, RectangleF r, float d, Color c, float w) { using (var p = Round(r, d)) using (var n = new Pen(c, w)) g.DrawPath(n, p); }
    bool Hot(string id) { return hover == id && busy == null; }
    void Zone(string id, string label, RectangleF r, Action a) { hits.Add(new Hit { Id = id, Label = label, R = r, Do = a }); }
    void Ring(Graphics g) { if (!showFocus) return; var h = hits.FirstOrDefault(x => x.Id == focus); if (h == null) return; var r = h.R; r.Inflate(3, 3); Line(g, r, 4, Orange, 2); }

    static double Hash(int x, int y) { unchecked { uint h = (uint)(x * 374761393 + y * 668265263); h = (h ^ (h >> 13)) * 1274126177; return (h ^ (h >> 16)) / 4294967295.0; } }
    static double Smooth(double x, int row) { int i = (int)Math.Floor(x); double f = x - i; f = f * f * (3 - 2 * f); return Hash(i, row) * (1 - f) + Hash(i + 1, row) * f; }
    static Bitmap Paint(int w, int h, Func<int, int, Color> px) { var b = new Bitmap(w, h, PixelFormat.Format32bppArgb); var d = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb); var a = new int[w * h]; for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) a[y * w + x] = px(x, y).ToArgb(); Marshal.Copy(a, 0, d.Scan0, a.Length); b.UnlockBits(d); return b; }
    static Color Mix(double r, double g, double b, double k) { return Color.FromArgb(255, (int)Math.Max(0, Math.Min(255, r * k)), (int)Math.Max(0, Math.Min(255, g * k)), (int)Math.Max(0, Math.Min(255, b * k))); }
    // Dark grained wood for the panels, bricks in poor light for the wall behind them. Both are made here, not taken from the game.
    static Bitmap MakeWood() { return Paint(740, 520, (x, y) => { double bend = Smooth(x / 210.0, 5) * 5; int row = (int)(y + bend); double n = Smooth(x / 120.0, row * 3) * .55 + Smooth(x / 34.0, row * 7 + 1) * .3 + Hash(x, y) * .15, band = Smooth((y + bend) / 9.0, 77); double k = .72 + n * .42 + band * .2; bool warm = Hash(3, row) > .62; return warm ? Mix(56, 43, 34, k) : Mix(45, 41, 39, k); }); }
    static Bitmap MakeWall() { return Paint(W, H, (x, y) => { const int bw = 92, bh = 34; double wob = Smooth(x / 40.0, 11) * 4; int row = (int)((y + wob) / bh); double yy = (y + wob) - row * bh; int xx = x + (row % 2) * bw / 2 + (int)(Hash(row, 9) * 14); int col = xx / bw; double inx = xx - col * bw; double rough = Smooth(x / 5.0, y / 3) * 3; bool mortar = yy < 3 + rough * .6 || inx < 3 + rough * .6; double n = Smooth(x / 9.0, y / 2 + 500) * .35 + Hash(x, y) * .2 + .65;
        double dx = (x - 640) / 620.0, dy = (y - 120) / 520.0, light = Math.Max(.16, 1 - (dx * dx + dy * dy)) * .62; double t = Hash(col * 7 + row * 31, row); if (mortar) return Mix(74, 64, 54, n * light); return Mix(112 + t * 34, 58 + t * 16, 40 + t * 10, n * light * (.72 + t * .45)); }); }

    // One of the game's cream keys: a bevelled edge with a raised, lightly brushed face.
    void KeyCap(Graphics g, RectangleF r, bool on, bool hot, bool dead) {
      double k = dead ? .62 : on ? .86 : hot ? 1.06 : 1; Fill(g, new RectangleF(r.X - 1.5f, r.Y - 1, r.Width + 3, r.Height + 3), 4.5f, Color.FromArgb(150, 12, 10, 8)); float b = Math.Min(5.5f, r.Height * .17f);
      using (var clip = Round(r, 3.5f)) { var st = g.Save(); g.SetClip(clip, CombineMode.Intersect); using (var under = new SolidBrush(Mix(170, 166, 140, k))) g.FillRectangle(under, r);
        Quad(g, Mix(160, 156, 130, k), r.X, r.Y, r.Right, r.Y, r.Right - b, r.Y + b, r.X + b, r.Y + b); Quad(g, Mix(126, 122, 101, k), r.X, r.Y, r.X + b, r.Y + b, r.X + b, r.Bottom - b, r.X, r.Bottom); Quad(g, Mix(205, 201, 171, k), r.Right, r.Y, r.Right, r.Bottom, r.Right - b, r.Bottom - b, r.Right - b, r.Y + b); Quad(g, Mix(136, 132, 110, k), r.X, r.Bottom, r.X + b, r.Bottom - b, r.Right - b, r.Bottom - b, r.Right, r.Bottom); g.Restore(st); }
      var q = new RectangleF(r.X + b, r.Y + b, r.Width - 2 * b, r.Height - 2 * b); using (var p = Round(q, 3)) using (var br = new LinearGradientBrush(new RectangleF(q.X, q.Y - 1, q.Width, q.Height + 2), Mix(199, 195, 164, k), Mix(222, 218, 184, k), 90f)) g.FillPath(br, p);
      using (var n = new Pen(Color.FromArgb(16, 60, 50, 20), .8f)) for (int i = 0; i < q.Height / 2; i++) { float y = q.Y + 1 + i * 2, x0 = q.X + 3 + (float)Hash(i, (int)r.X) * q.Width * .5f; g.DrawLine(n, x0, y, Math.Min(q.Right - 3, x0 + q.Width * (.2f + (float)Hash(i, 4) * .4f)), y); }
      Line(g, q, 3, Color.FromArgb(70, 250, 246, 220), 1); }
    static void Quad(Graphics g, Color c, params float[] p) { using (var b = new SolidBrush(c)) g.FillPolygon(b, new[] { new PointF(p[0], p[1]), new PointF(p[2], p[3]), new PointF(p[4], p[5]), new PointF(p[6], p[7]) }); }
    void KeyAt(Graphics g, string id, string t, RectangleF r, Action a, bool on = false, Color? ink = null, float px = 15) { bool dead = a == null; KeyCap(g, r, on, Hot(id), dead); var c = dead ? Color.FromArgb(255, 78, 76, 66) : on ? Green : ink ?? Ink; Mid(g, t, F(px), c, r, Color.FromArgb(on || ink != null ? 170 : 60, 250, 247, 225)); if (!dead) Zone(id, t + (on ? ", selected" : ""), r, a); }
    float Btn(Graphics g, string id, string t, float right, float y, Action a, bool on = false, Color? ink = null) { float w = Wd(g, t, F(15)) + 30; KeyAt(g, id, t, new RectangleF(right - w, y, w, 33), a, on, ink); return right - w - 6; } // right-aligned; returns where the next one ends
    void OnOff(Graphics g, string id, string label, float right, float y, bool on, Action<bool> set) { Pick(g, id, label, right, y, on ? 1 : 0, new[] { "Off", "On" }, v => set(v == 1), true); }
    void Pick(Graphics g, string id, string label, float right, float y, int sel, string[] names, Action<int> set, bool live) { for (int i = names.Length - 1; i >= 0; i--) { int v = i; right = Btn(g, id + i, names[i], right, y, live ? () => { if (v != sel) set(v); } : (Action)null, i == sel && live); } }
    void Row(Graphics g, float y, string t, string note, float w = 400) { Tx(g, t, F(16), White, 262, y + 4, w); if (note != "") Tx(g, note, F(12.5f), Grey, 262, y + 24, w); }
    void Panel(Graphics g, string title, Action close) { g.DrawImage(wood, new RectangleF(215, 58, 725, 505), new RectangleF(0, 0, 725, 505), GraphicsUnit.Pixel); Tx(g, title, F(22), White, 233, 71); if (close != null) { var r = new RectangleF(898, 68, 28, 28); Mid(g, "\u00d7", F(26), Hot("x") ? White : Grey, r); Zone("x", "Close", r, close); } }
    static void Well(Graphics g, float y, float h) { Fill(g, new RectangleF(232, y, 691, h), 4, Color.FromArgb(60, 0, 0, 0)); }

    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnResize(EventArgs e) { base.OnResize(e); Invalidate(); }
    protected override void OnPaint(PaintEventArgs e) { boxAt = RectangleF.Empty; Draw(e.Graphics, ClientSize.Width); PlaceBox(); }
    public void Draw(Graphics g, int width) {
      if (wood == null) { wood = MakeWood(); wall = MakeWall(); } k = width / (float)W; hits = new List<Hit>(); g.SmoothingMode = SmoothingMode.AntiAlias; g.TextRenderingHint = TextRenderingHint.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality; g.InterpolationMode = InterpolationMode.HighQualityBilinear; g.Clear(Color.Black); g.ScaleTransform(k, k); g.DrawImage(wall, new RectangleF(0, 0, W, H), new RectangleF(0, 0, W, H), GraphicsUnit.Pixel);
      string now = Clock(); float cw = Wd(g, now, F(22)) + 16; Fill(g, new RectangleF(7, 5, cw, 27), 2, Color.FromArgb(235, Navy)); Tx(g, now, F(22), Orange, 15, 5); float tw = Wd(g, "Glovebox", F(28)); Tx(g, "Glovebox", F(28), Title, W - 16 - tw, 6, 0, Color.FromArgb(230, 40, 16, 4), 1.6f);
      bool need; Action play; string word = PlayWord(out play, out need); KeyAt(g, "play", word, new RectangleF(22, 135, 180, 33), busy == null ? play : null, false, Out ? Red : Green); bool news = Page == Page.Play && !need && !S.NewsHidden;
      KeyAt(g, "nav1", "Mods", new RectangleF(22, 185, 180, 33), () => Go(Page.Mods), Page == Page.Mods); KeyAt(g, "nav2", "Settings", new RectangleF(22, 227, 180, 33), () => Go(Page.Settings), Page == Page.Settings);
      KeyAt(g, "news", "What's new", new RectangleF(22, 269, 180, 33), () => { bool open = news; Page = Page.Play; scroll = 0; S.NewsHidden = open; S.Save(); Refresh2(); }, news); KeyAt(g, "ver", "Game version", new RectangleF(22, 311, 180, 33), Versions);
      if (newer) KeyAt(g, "update", "Update to " + Updater.Tag(Up.Next), new RectangleF(22, 437, 180, 33), DoUpdate, false, C("b3560a")); KeyAt(g, "quit", "Quit", new RectangleF(22, 479, 180, 33), () => { if (Quit != null) Quit(); }, false, Red);
      if (Page == Page.Mods) { if (Eng == Engine.Unity) DrawMods(g); else DrawMine(g); } else if (Page == Page.Settings) DrawSettings(g); else if (need) DrawNeed(g); else if (news) DrawNews(g);
      if (toast == null && busy == null) { string h = Status(); float w = Wd(g, h, F(14)); Tx(g, h, F(14), Grey, W - 18 - w, 573); }
      if (dropping) { using (var b = new SolidBrush(Color.FromArgb(200, 10, 8, 6))) g.FillRectangle(b, 0, 0, W, H); Mid(g, "Drop to add mods", F(30), White, new RectangleF(0, 0, W, H)); }
      if (card != null) DrawCard(g);
      string say = busy != null ? busy + "..." : toast; if (say != null) { var f = F(15); var act = busy == null ? toastDo : null; float w = Wd(g, say, f), aw = act == null ? 0 : Wd(g, act.Item1, f) + 24; var r = new RectangleF(W - 18 - w - aw - 24, 567, w + aw + 24, 28); Fill(g, r, 2, Color.FromArgb(240, Navy)); Tx(g, say, f, White, r.X + 12, r.Y + 5); if (act != null) { var z = new RectangleF(r.Right - aw - 4, r.Y, aw, 28); Tx(g, act.Item1, f, Orange, z.X + 4, r.Y + 5); Zone("toast", act.Item1, z, () => { toast = null; act.Item2(); }); } }
      if (busy != null) hits.Clear(); Ring(g);
    }
    void Go(Page p) { Page = Page == p ? Page.Play : p; scroll = 0; Refresh2(); }
    string PlayWord(out Action act, out bool need) { need = true; act = null; if (Eng == Engine.Missing) { act = FindGame; return "Find my game"; } if (Out) { need = false; if (Closing) return "Closing"; act = AskClose; return "Close game"; } if (New && !Shop.Ready) { act = FirstPlay; return "Play"; } if (Eng == Engine.Unity && Loader != LoaderState.Ready) { act = Setup; return Loader == LoaderState.Broken ? "Repair mods" : "Set up mods"; } need = Eng == Engine.Unknown; act = Play; return "Play"; }
    string Status() { if (Eng == Engine.Missing) return "Game not found"; if (Out) return Closing ? "Closing the game" : "The game is running"; if (Waiting) return "Waiting for Steam. If you cancelled, press Play again."; string b = Branch == "" || Branch == "public" ? "Main version" : Branch; int n = New ? Listed.Count(m => m.Installed && m.On && !m.Part) + Brought.Count(m => m.On) : Mods.Count(m => m.On && !m.BuiltIn); if (New) return b + (!Shop.Ready ? "" : !Shop.ModsOn ? ", Glovebox is off" : n == 0 ? "" : n == 1 ? ", 1 mod on" : ", " + n + " mods on"); bool on = New ? Shop.ModsOn : S.ModsOn && Loader == LoaderState.Ready; return b + (on ? ", " + n + (n == 1 ? " mod on" : " mods on") : ", mods off"); }

    void DrawNeed(Graphics g) {
      string head, line, main; Action act, act2 = null; bool n; PlayWord(out act, out n); main = PlayWord(out act, out n); string second = null;
      if (Eng == Engine.Missing) { head = "Where's the game?"; line = "Glovebox couldn't find The Long Drive in your Steam libraries. Pick the folder that has TheLongDrive.exe in it."; }
      else if (Eng == Engine.Unknown) { head = "Game files are missing"; line = "In Steam, right-click The Long Drive, choose Properties, then Installed Files, and verify the files. Then come back."; }
      else if (New) { head = "Ready to drive"; line = "Glovebox adds doors you pull by hand, windows that roll, gloveboxes that hold things, crash damage, better FPS and more. Press Play and it sets itself up. You can switch any of it off on the Mods page.\n\nFriends you play with need Glovebox too."; second = "Play the plain game"; act2 = Play; }
      else if (Loader == LoaderState.Broken) { head = "The mods need a repair"; line = "Some files are missing. Your mods are safe."; second = "Play anyway"; act2 = Play; }
      else { head = "Set up mods"; line = "One click adds BepInEx, which starts the mods for this version."; second = "Play without mods"; act2 = Play; }
      Panel(g, head, null); float h = Wrap(g, line, F(17), White, 262, 130, 620); float w = Wd(g, main, F(17)) + 60; KeyAt(g, "main", main, new RectangleF(262, 160 + h, w, 42), busy == null ? act : null, false, Green, 17); if (second != null) KeyAt(g, "second", second, new RectangleF(262 + w + 10, 160 + h, Wd(g, second, F(17)) + 46, 42), busy == null ? act2 : null, false, null, 17); }

    void DrawNews(Graphics g) {
      Panel(g, "What's new", () => { S.NewsHidden = true; S.Save(); Say("Hidden. Press What's new to see it again."); }); var list = Shop == null ? new List<Change>() : Shop.Changes; const float top = 112, bot = 548; Well(g, top - 4, bot - top + 8); if (list.Count == 0) { Wrap(g, "Glovebox couldn't reach GitHub, so there's no news to show.", F(16), Grey, 262, 130, 600); return; }
      var st = g.Save(); g.SetClip(new RectangleF(232, top, 691, bot - top)); float y = top + 6 - scroll, y0 = y; foreach (var c in list) { Tx(g, c.Title, F(18), Head, 250, y); y += 30; foreach (var l in c.Lines) { Fill(g, new RectangleF(256, y + 6, 6, 6), 1, Orange); y += Wrap(g, l, F(15), White, 274, y, 610) + 7; } y += 14; } g.Restore(st); scrollMax = Math.Max(0, y - y0 - (bot - top) + 6); scroll = Math.Min(scroll, scrollMax); Bar(g, top, bot); }
    void Bar(Graphics g, float top, float bot) { if (scrollMax <= 0) return; float vh = bot - top, th = Math.Max(30, vh * vh / (vh + scrollMax)); Fill(g, new RectangleF(902, top + 2, 15, vh - 4), 6, Color.FromArgb(120, 0, 0, 0)); Fill(g, new RectangleF(902, top + 2 + (vh - 4 - th) * scroll / scrollMax, 15, th), 6, C("6d6a66")); }

    int kind; // 0: Glovebox mods, 1: imported mods
    float Tabs(Graphics g, string id, string[] names, int now, Action<int> pick) { float x = 238; for (int i = 0; i < names.Length; i++) { int v = i; float w = Wd(g, names[i], F(16)) + 26; var r = new RectangleF(x, 108, w, 30); Fill(g, r, 4, i == now ? Blue : Hot(id + i) ? C("3a4150") : Tab); Mid(g, names[i], F(16), i == now ? White : Grey, r); Zone(id + i, names[i] + (i == now ? ", selected" : ""), r, () => { pick(v); scroll = 0; }); x += w + 1; } return x; }
    // Everything of ours, features and extra mods alike, and next to it what you brought yourself.
    void DrawMine(Graphics g) {
      Panel(g, "Mods", () => Go(Page.Mods)); if (Eng != Engine.Godot) { Wrap(g, SwitchHelp(), F(16), White, 262, 130, 600); return; }
      Tabs(g, "kind", Out2 == null ? new[] { "Glovebox mods", "Imported mods" } : new[] { "Glovebox mods", "Imported mods", "TLD Workshop" }, kind, v => kind = v); if (kind == 2) { DrawTheirs(g); return; } var mine = kind == 0 ? Listed.Where(m => m.Listed).OrderBy(m => m.Part).ThenBy(m => m.Name, StringComparer.OrdinalIgnoreCase).ToList() : Listed.Where(m => m.Installed && !m.Listed).ToList(); var have = mine.Where(m => m.Installed).ToList();
      if (mine.Count == 0) { Well(g, 138, 374); scrollMax = 0; float h = Wrap(g, kind == 1 ? "Nothing here yet. Press Import and pick a mod's .zip, or drop it on this window." : "Glovebox couldn't reach GitHub. Check your internet connection, then try again.", F(16), White, 262, 160, 600);
        if (kind == 0) Btn(g, "again", "Try again", 262 + Wd(g, "Try again", F(15)) + 30, 180 + h, () => Work("Checking", () => { if (!Shop.Refresh()) throw new UserError("Couldn't reach GitHub. Check your internet connection and try again."); }, null)); }
      else ModRows(g, mine, (m, right, y) => { if (!m.Installed) return Btn(g, "get" + m.Id, "Install", right, y + 16, () => InstallOne(m), false, Green); OnOff(g, "sw" + m.Id, m.Name, right, y + 16, m.On, v => Try(() => Shop.Toggle(m, v)));
        return Btn(g, "up" + m.Id, "Update", right - Wd(g, "Off", F(15)) - Wd(g, "On", F(15)) - 72, y + 16, () => UpdateOne(m), false, m.Old ? C("b3560a") : (Color?)null); }, 142);
      float x = 232; if (have.Count > 1) { bool any = have.Any(m => m.On); KeyAt(g, "flip", any ? "All off" : "All on", new RectangleF(x, 521, 100, 33), () => Try(() => { foreach (var m in have) Shop.Toggle(m, !any); })); x += 106; }
      if (kind == 0 && mine.Count > 0) { bool miss = mine.Any(m => !m.Installed), old = mine.Any(m => m.Old); KeyAt(g, "all", miss ? "Get everything" : "Update all", new RectangleF(x, 521, 140, 33), InstallAll, false, miss ? Green : old ? C("b3560a") : (Color?)null); }
      float q = Btn(g, "own", "Import", 923, 521, () => AddFiles(PickFiles == null ? null : PickFiles()), false, Green); if (Shop.Ready) Btn(g, "folder", "Open folder", q, 521, () => Open(Path.Combine(G.Game, "glovebox", "mods"))); }
    // The list of mods. `keys` draws a row's buttons and says where they start.
    void ModRows(Graphics g, List<ShopMod> list, Func<ShopMod, float, float, float> keys, float top = 112) {
      const float bot = 508, rh = 72; Well(g, top - 4, bot - top + 8); scrollMax = Math.Max(0, list.Count * rh - (bot - top)); scroll = Math.Max(0, Math.Min(scroll, scrollMax)); var clip = g.Save(); g.SetClip(new RectangleF(232, top, 691, bot - top));
      for (int i = 0; i < list.Count; i++) { var m = list[i]; float y = top + i * rh - scroll; if (y > bot || y + rh < top) continue; int before = hits.Count; float w = keys(m, scrollMax > 0 ? 890 : 910, y); bool dim = m.Installed && !m.On;
        Tx(g, m.Name, F(16), dim ? Grey : White, 250, y + 6, w - 256); g.SetClip(new RectangleF(232, Math.Max(top, y), w - 232, Math.Min(bot, y + rh) - Math.Max(top, y))); Wrap(g, m.About, F(12.5f), Grey, 250, y + 27, w - 262); g.SetClip(new RectangleF(232, top, 691, bot - top));
        if (y + 16 < top || y + 49 > bot) hits.RemoveRange(before, hits.Count - before); }
      g.Restore(clip); Bar(g, top, bot); }
    // Mods from TLD Workshop. You pick and download them on its website, and bring the .zip here.
    void DrawTheirs(Graphics g) {
      if (Brought.Count == 0) { Well(g, 138, 374); scrollMax = 0; Wrap(g, "Mods by other people, from tldworkshop.com. They run next to Glovebox.\n\n1. Press Open TLD Workshop and download a mod for the Godot version.\n2. Press Import and pick the .zip, or drop it on this window.\n\nFriends you play with need the same ones.", F(16), White, 262, 160, 600); }
      else { var rows = Brought.Select(m => new ShopMod { Id = m.Id, Name = m.Name + (m.Version == "" ? "" : " " + m.Version), About = (m.Author == "" ? "" : "By " + m.Author + ". ") + m.About, Installed = true, On = m.On }).ToList();
        ModRows(g, rows, (r, right, y) => { var m = Brought[rows.IndexOf(r)]; OnOff(g, "tw" + m.Id, m.Name, right, y + 16, m.On, v => Try(() => Out2.Toggle(m, v)));
          return Btn(g, "tr" + m.Id, "Remove", right - Wd(g, "Off", F(15)) - Wd(g, "On", F(15)) - 72, y + 16, () => Try(() => { string at = Out2.Remove(m); Say(m.Name + " removed.", "Undo", () => Try(() => Out2.Undo(m, at))); })); }, 142); }
      KeyAt(g, "site", "Open TLD Workshop", new RectangleF(232, 521, Wd(g, "Open TLD Workshop", F(15)) + 30, 33), OpenSite); float q = Btn(g, "own", "Import", 923, 521, () => AddFiles(PickFiles == null ? null : PickFiles()), false, Green); if (Brought.Count > 0) Btn(g, "folder", "Open folder", q, 521, () => Open(Out2.OnDir)); }
    void Web(string page) { Try(() => Process.Start(new ProcessStartInfo("https://github.com/" + Updater.Repo + "/" + page) { UseShellExecute = true })); }

    void DrawMods(Graphics g) {
      Panel(g, "Mods", () => Go(Page.Mods)); var list = Mods.Where(m => !m.BuiltIn).ToList(); if (Loader != LoaderState.Ready) { float h = Wrap(g, "Set up mods first. It's one click and a small download.", F(16), White, 262, 130, 600); Btn(g, "setup", "Set up mods", 262 + Wd(g, "Set up mods", F(15)) + 30, 150 + h, Setup, false, Green); return; }
      const float top = 112, bot = 508, rh = 56; Well(g, top - 4, bot - top + 8); bool rev = Mods.Any(m => m.Parts.Contains("plugins/TLDRevamp")); int ex = rev ? 1 : 2; scrollMax = Math.Max(0, (list.Count + ex) * rh - (bot - top)); scroll = Math.Max(0, Math.Min(scroll, scrollMax)); var clip = g.Save(); g.SetClip(new RectangleF(232, top, 691, bot - top)); float right = scrollMax > 0 ? 890 : 910;
      for (int i = 0; i < list.Count + ex; i++) { float y = top + i * rh - scroll; if (y > bot || y + rh < top) continue; int before = hits.Count;
        if (i == 0) { Row(g, y, "In-game menu", "Spawn things, fly and fix cars. For the host, from the pause menu or F7.", 510); OnOff(g, "menu", "In-game menu", right, y + 10, S.MenuOn, v => { S.MenuOn = v; S.Save(); Try(() => { if (!Out) G.WriteMenu(S.MenuOn); }); }); }
        else if (i < ex) { Row(g, y, "Multiplayer fix", "Swaps in TLD RevaMP, built to keep cars and items in sync.", 510); Btn(g, "revamp", "Install", right, y + 10, GetRevamp, false, Green); }
        else { var m = list[i - ex]; Row(g, y, m.Name, (m.Version == "" ? "Version not listed" : "Version " + m.Version) + (m.Kind == "TLDLoader" ? ", runs through RevaMP" : ""), 390); OnOff(g, "sw" + m.Key, m.Name, right, y + 10, m.On, v => Toggle(m)); Btn(g, "rm" + m.Key, "Remove", right - Wd(g, "Off", F(15)) - Wd(g, "On", F(15)) - 72, y + 10, () => Remove(m)); }
        if (y + 10 < top || y + 43 > bot) hits.RemoveRange(before, hits.Count - before); }
      g.Restore(clip); Bar(g, top, bot); float a = Wd(g, "Add mods", F(15)) + 30; KeyAt(g, "add", "Add mods", new RectangleF(232, 521, a, 33), () => AddFiles(PickFiles == null ? null : PickFiles())); KeyAt(g, "folder", "Open folder", new RectangleF(238 + a, 521, Wd(g, "Open folder", F(15)) + 30, 33), () => Open(G.Plugins)); float q = Btn(g, "check", "Check friend's code", 923, 521, CheckCode); Btn(g, "copy", "Copy my code", q, 521, CopyCode); }

    static bool Same(Tune a, Tune b) { return a.Mirrors == b.Mirrors && a.Shadow == b.Shadow && a.Lights == b.Lights; } static Tune Most() { return new Tune { Mirrors = 10, Shadow = 30, Lights = 1 }; }
    void DrawSettings(Graphics g) {
      Panel(g, "Settings", () => Go(Page.Settings)); bool u = Eng == Engine.Unity, rev = Mods.Any(m => m.On && m.Parts.Contains("plugins/TLDRevamp")); var tabs = u ? new[] { "Game", "Lag fixes", "Glovebox" } : new[] { "Game", "Glovebox" }; if (tab >= tabs.Length) tab = 0; Tabs(g, "tab", tabs, tab, v => tab = v);
      scrollMax = 0;
      Well(g, 138, 416); float y = 150; const float rh = 56, R = 906; string on = tabs[tab];
      if (on == "Game") {
        if (New && Shop.Ready) { Row(g, y, "Play with Glovebox", "Off starts the plain game. Your mods and settings stay."); OnOff(g, "modsOn", "Play with Glovebox", R, y + 6, Shop.ModsOn, v => Try(() => Shop.SetModsOn(v))); y += rh; }
        if (u && Loader == LoaderState.Ready) { Row(g, y, "Play with mods", "Off starts the plain game. Your mods stay where they are."); OnOff(g, "modsOn", "Play with mods", R, y + 6, S.ModsOn, v => { S.ModsOn = v; S.Save(); Try(() => G.SetModsOn(v)); }); y += rh; }
        if (New && Shop.Ready) { Row(g, y, "Force feedback for steering wheels", S.Wheel ? "For the G920 and others. Use Play here, not Steam." : "The wheel still steers, but it doesn't push back."); OnOff(g, "wheel", "Force feedback for steering wheels", R, y + 6, S.Wheel, v => { S.Wheel = v; S.Save(); if (Out) Say("It takes effect next time you play."); }); y += rh; }
        Row(g, y, "Game folder", G == null ? "Not found yet." : G.Game, 440); float q = Btn(g, "chg", G == null ? "Find" : "Change", R, y + 6, FindGame); if (G != null) Btn(g, "opn", "Open", q, y + 6, () => Open(G.Game)); y += rh;
        if (u) { Row(g, y, "Save backups", S.BackupSaves ? "Made each time you play. The newest ten are kept." : ""); OnOff(g, "bak", "Save backups", R, y + 6, S.BackupSaves, v => { S.BackupSaves = v; S.Save(); }); Btn(g, "bopn", "Open", R - Wd(g, "Off", F(15)) - Wd(g, "On", F(15)) - 72, y + 6, () => Open(G.Backups)); y += rh; }
        if (u) { Row(g, y, "Mod loader", Loader == LoaderState.Ready ? "BepInEx " + G.LoaderVersion : Loader == LoaderState.Broken ? "Some files are missing." : "Not installed."); if (Loader == LoaderState.None) Btn(g, "ins", "Install", R, y + 6, Setup, false, Green); else { q = Btn(g, "del", "Remove", R, y + 6, () => Ask("Remove the mod loader?", "The game will start without mods. Your mods and their settings stay in the folder, so installing the loader again brings them back.", "Remove loader", (Action)(() => Work("Removing", G.RemoveLoader, () => Say("Mod loader removed."))), "Keep it", null), false, Red); Btn(g, "rep", "Repair", q, y + 6, Setup); } y += rh; }
        if (u || New) { Row(g, y, "Mod log", "What your mods said last time you played."); Btn(g, "log", "Open", R, y + 6, () => { if (u) OpenLog(); else { string f = Path.Combine(G.Game, "glovebox", "log.txt"); if (!File.Exists(f)) Ask("No log yet", "The log appears after you've played once with mods on."); else Try(() => Process.Start(new ProcessStartInfo("notepad.exe", "\"" + f + "\"") { UseShellExecute = false })); } }); y += rh; } }
      else if (on == "Lag fixes") {
        Row(g, y, "Lag fixes", rev ? "Off, because RevaMP has its own." : "Fewer mirror redraws, shorter shadows, VSync off."); Pick(g, "lag", "Lag fixes", R, y + 6, rev || !S.TuneOn ? 0 : Same(S.Tune, Most()) ? 2 : 1, new[] { "Off", "Balanced", "Most frames" }, v => { S.TuneOn = v > 0; if (v > 0) { int cap = S.Tune.FrameCap; S.Tune = v == 2 ? Most() : new Tune(); S.Tune.FrameCap = cap; } SaveTune(); }, !rev); y += rh;
        int[] caps = { 0, 60, 120, 144 }; bool en = S.TuneOn && !rev; Row(g, y, "Frame cap", en ? "The most frames per second." : "Turn on lag fixes to use this."); Pick(g, "cap", "Frame cap", R, y + 6, Math.Max(0, Array.IndexOf(caps, S.Tune.FrameCap)), new[] { "Game's", "60", "120", "144" }, v => { S.Tune.FrameCap = caps[v]; SaveTune(); }, en); }
      else { Row(g, y, "Version " + (Up == null ? "" : Updater.Tag(Up.Now)), newer ? "Version " + Updater.Tag(Up.Next) + " is out." : "It looks for updates when it opens and when you press Play."); if (newer) Btn(g, "upd", "Update now", R, y + 6, DoUpdate, false, Green); else if (Up != null) Btn(g, "upd", "Check for updates", R, y + 6, CheckUpdate); y += rh;
        Row(g, y, "Update Glovebox by itself", S.AutoApp ? "A new version goes in when you open Glovebox." : "It only tells you when there's a new version."); OnOff(g, "autoApp", "Update Glovebox by itself", R, y + 6, S.AutoApp, v => { S.AutoApp = v; S.Save(); if (v && newer) DoUpdate(); }); y += rh;
        Row(g, y, "Update mods by themselves", S.AutoMods ? "When Glovebox opens and before the game starts." : "Update them on the Mods page. Everyone you play with needs the same ones."); OnOff(g, "autoMods", "Update mods by themselves", R, y + 6, S.AutoMods, v => { S.AutoMods = v; S.Save(); if (v && Up != null) CheckUpdate(); }); y += rh;
        Row(g, y, "Language", "Auto takes the language of your computer."); Pick(g, "lang", "Language", R, y + 6, S.Lang, new[] { "Auto", "English", "\u0420\u0443\u0441\u0441\u043a\u0438\u0439" }, v => { S.Lang = v; S.Save(); Lang.Use(v, res); Invalidate(); }, true); y += rh;
        Row(g, y, "GitHub and credits", "The code, every mod, and who made what.", 440); float cr = Btn(g, "lic", "Credits", R, y + 6, () => Ask("Credits", "The Long Drive is made by Genesz. Glovebox includes none of its files.\n\nLiberation Sans is under the SIL Open Font License. For the beta version: BepInEx by the BepInEx team, under the MIT license. It's a separate download. TLD RevaMP is by its own authors under GPL-3.0 and is downloaded from its GitHub page.\n\nMods from TLD Workshop run through the TLD mod loader by TLDModding, based on Godot Mod Loader. Both are CC0. Glovebox isn't part of TLD Workshop.")); Btn(g, "git", "Open GitHub", cr, y + 6, () => Web("")); y += rh;
        if (Ideas != null) { int left = Ideas.Left, wait = Ideas.Minutes; Tx(g, "Suggestions", F(16), White, 262, y + 4); float sx = 262 + Wd(g, "Suggestions", F(16)) + 12; Tx(g, left == 0 ? "That's all for today. You can send more tomorrow." : wait > 0 ? "You can send the next one in " + wait + (wait == 1 ? " minute." : " minutes.") : "Something to add or fix? " + left + " more today.", F(13), Grey, sx, y + 7, R - sx);
          Btn(g, "send", "Send", R, y + 28, wait > 0 ? (Action)null : SendIdea, false, wait > 0 ? (Color?)null : Green); boxAt = new RectangleF(262, y + 28, R - 262 - Wd(g, "Send", F(15)) - 42, 548 - y - 34); } } }

    // The box you type in is a real Windows text box, laid over the page while it shows.
    public Suggest Ideas; RectangleF boxAt; TextBox box; public string Idea { get { return box == null ? "" : box.Text; } set { box.Text = value; } }
    void PlaceBox() {
      bool show = Ideas != null && !boxAt.IsEmpty && card == null && busy == null && !dropping; if (box == null) { if (!show) return; box = new TextBox { Multiline = true, MaxLength = Suggest.Most, BorderStyle = BorderStyle.FixedSingle, BackColor = C("1b1d22"), ForeColor = White, AccessibleName = "Suggestions", AcceptsReturn = true, Visible = false }; Controls.Add(box); }
      if (show) { var r = new Rectangle((int)(boxAt.X * k), (int)(boxAt.Y * k), (int)(boxAt.Width * k), (int)(boxAt.Height * k)); if (box.Bounds != r) { box.Bounds = r; box.Font = new Font("Segoe UI", 14 * k, FontStyle.Regular, GraphicsUnit.Pixel); } } if (box.Visible != show) box.Visible = show; }
    void SendIdea() { Try(() => { string t = Idea, u = Ideas.Page(t, Up == null ? "" : Updater.Tag(Up.Now)); OpenPage(u); Ideas.Sent(t); box.Text = ""; Ask("One more click", "Your browser has your suggestion filled in. Press the green button there to send it. You need a free GitHub account."); }); }
    public Action<string> OpenPage = u => Process.Start(new ProcessStartInfo(u) { UseShellExecute = true });

    void DrawCard(Graphics g) {
      hits.Clear(); using (var b = new SolidBrush(Color.FromArgb(150, 0, 0, 0))) g.FillRectangle(b, 0, 0, W, H); float w = 560, bh = Wrap(g, card.Body, F(15), White, 0, 0, w - 48, false), h = 70 + bh + 74; var r = new RectangleF((W - w) / 2, (H - h) / 2, w, h); g.DrawImage(wood, r, new RectangleF(60, 30, w, Math.Min(h, 480)), GraphicsUnit.Pixel); Line(g, r, 1, Color.FromArgb(160, 0, 0, 0), 2); Tx(g, card.Title, F(22), White, r.X + 24, r.Y + 16, w - 48); Wrap(g, card.Body, F(15), White, r.X + 24, r.Y + 56, w - 48);
      float x = r.Right - 24; var bs = card.Buttons; for (int i = 0; i < bs.Count; i++) { var a = bs[i].Item2; string id = "card" + i; float bw = Wd(g, bs[i].Item1, F(15)) + 34; KeyAt(g, id, bs[i].Item1, new RectangleF(x - bw, r.Bottom - 52, bw, 35), () => { card = null; if (a != null) a(); Invalidate(); }, false, i == 0 && bs.Count > 1 ? Green : (Color?)null); x -= bw + 8; } }

    // ---- input ----
    PointF Pt(Point p) { return new PointF(p.X / k, p.Y / k); } Hit At(Point p) { var q = Pt(p); return hits.LastOrDefault(h => h.R.Contains(q)); }
    protected override void OnMouseMove(MouseEventArgs e) { var h = At(e.Location); string id = h == null ? null : h.Id; if (id != hover) { hover = id; Cursor = h == null ? Cursors.Default : Cursors.Hand; Invalidate(); } }
    protected override void OnMouseLeave(EventArgs e) { hover = null; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { Focus(); showFocus = false; if (e.Button != MouseButtons.Left) return; var h = At(e.Location); down = h == null ? null : h.Id; if (h != null) focus = h.Id; Invalidate(); }
    protected override void OnMouseUp(MouseEventArgs e) { if (e.Button != MouseButtons.Left) return; var h = At(e.Location); if (h != null && h.Id == down && h.Do != null) h.Do(); down = null; Invalidate(); }
    protected override void OnMouseWheel(MouseEventArgs e) { if (card == null && scrollMax > 0) { scroll = Math.Max(0, Math.Min(scrollMax, scroll - e.Delta * .55f)); Invalidate(); } }
    protected override bool IsInputKey(Keys d) { return true; }
    protected override bool ProcessDialogKey(Keys d) { if ((d & Keys.KeyCode) == Keys.Tab) { Step((d & Keys.Shift) != 0 ? -1 : 1); return true; } return base.ProcessDialogKey(d); }
    void Step(int by) { if (hits.Count == 0) return; int i = hits.FindIndex(h => h.Id == focus); i = i < 0 ? (by > 0 ? 0 : hits.Count - 1) : (i + by + hits.Count) % hits.Count; focus = hits[i].Id; showFocus = true; AccessibleName = hits[i].Label; AccessibilityNotifyClients(AccessibleEvents.NameChange, -1); Invalidate(); }
    protected override void OnKeyDown(KeyEventArgs e) {
      if (e.KeyCode == Keys.Tab) { Step(e.Shift ? -1 : 1); e.Handled = true; } else if (e.KeyCode == Keys.Down || e.KeyCode == Keys.PageDown) { scroll = Math.Min(scrollMax, scroll + 64); Invalidate(); } else if (e.KeyCode == Keys.Up || e.KeyCode == Keys.PageUp) { scroll = Math.Max(0, scroll - 64); Invalidate(); }
      else if (e.KeyCode == Keys.Escape && card != null) { card = null; Invalidate(); } else if (e.KeyCode == Keys.Enter || e.KeyCode == Keys.Space) { var h = hits.FirstOrDefault(x => x.Id == focus); if (h != null && h.Do != null && (showFocus || card != null)) h.Do(); e.Handled = true; Invalidate(); }
    }
    protected override void OnDragEnter(DragEventArgs e) { if (e.Data.GetDataPresent(DataFormats.FileDrop) && busy == null) { e.Effect = DragDropEffects.Copy; dropping = true; Invalidate(); } }
    protected override void OnDragLeave(EventArgs e) { dropping = false; Invalidate(); }
    protected override void OnDragDrop(DragEventArgs e) { dropping = false; Invalidate(); AddFiles(e.Data.GetData(DataFormats.FileDrop) as string[]); }
    public void Press(string id) { var h = hits.FirstOrDefault(x => x.Id == id); if (h == null) throw new Exception("no control " + id + (card == null ? "" : " [" + card.Title + ": " + card.Body + "]") + " in " + string.Join(",", hits.Select(x => x.Id).ToArray())); h.Do(); }
    public bool Newer { set { newer = value; } }
    public void ScrollTo(float y) { scroll = Math.Max(0, y); }
    public IEnumerable<string> Ids { get { return hits.Select(h => h.Id); } } public void Finish() { toast = null; }
    public void ShowFocus(string id) { focus = id; showFocus = true; }
  }
}
