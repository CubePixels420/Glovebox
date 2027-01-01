// Glovebox core: everything that touches files. No user interface code in here.
using System; using System.Threading; using System.Collections.Generic; using System.Diagnostics; using System.Globalization; using System.IO; using System.IO.Compression;
using System.Linq; using System.Net; using System.Reflection; using System.Security.Cryptography; using System.Text; using System.Text.RegularExpressions; using Microsoft.Win32;
namespace Glovebox {
  public class UserError : Exception { public UserError(string m) : base(m) { } }
  public enum Engine { Missing, Unity, Godot, Unknown }
  public enum LoaderState { None, Ready, Broken }
  public class Mod {
    public string Name, Version = "", Guid = "", Kind = "BepInEx"; public bool On; public string Key; public bool BuiltIn;
    public List<string> Parts = new List<string>(); // paths relative to BepInEx, such as plugins/Thing and patchers/Thing
    public string Hash = "";
  }
  public class Tune { public int FrameCap = 60, Shadow = 60, Mirrors = 20, Lights = 2; public bool VsyncOff = true; }

  public class Settings {
    public string GamePath = ""; public bool ModsOn = true, BackupSaves = true, TuneOn = true, MenuOn = true, NewsHidden, AutoApp = true, AutoMods = true, Wheel = true; public int Lang; public Tune Tune = new Tune(); public string File_;
    public static Settings Load(string file) {
      var s = new Settings { File_ = file };
      try { foreach (var line in File.ReadAllLines(file)) { int i = line.IndexOf('='); if (i < 1) continue; string k = line.Substring(0, i), v = line.Substring(i + 1); int n; int.TryParse(v, out n);
        switch (k) { case "game": s.GamePath = v; break; case "modsOn": s.ModsOn = v == "1"; break; case "backup": s.BackupSaves = v == "1"; break; case "tuneOn": s.TuneOn = v == "1"; break; case "menuOn": s.MenuOn = v == "1"; break; case "newsHidden": s.NewsHidden = v == "1"; break; case "autoApp": s.AutoApp = v == "1"; break; case "autoMods": s.AutoMods = v == "1"; break; case "wheel": s.Wheel = v == "1"; break; case "lang": s.Lang = n < 0 || n > 2 ? 0 : n; break;
          case "cap": s.Tune.FrameCap = n; break; case "shadow": s.Tune.Shadow = n; break; case "mirrors": s.Tune.Mirrors = n; break; case "lights": s.Tune.Lights = n; break; case "vsyncOff": s.Tune.VsyncOff = v == "1"; break; } } } catch (IOException) { } catch (UnauthorizedAccessException) { }
      return s;
    }
    public void Save() {
      try { Directory.CreateDirectory(Path.GetDirectoryName(File_)); File.WriteAllLines(File_, new[] { "game=" + GamePath, "modsOn=" + (ModsOn ? 1 : 0), "backup=" + (BackupSaves ? 1 : 0), "tuneOn=" + (TuneOn ? 1 : 0), "menuOn=" + (MenuOn ? 1 : 0), "newsHidden=" + (NewsHidden ? 1 : 0), "autoApp=" + (AutoApp ? 1 : 0), "autoMods=" + (AutoMods ? 1 : 0), "wheel=" + (Wheel ? 1 : 0), "lang=" + Lang, "cap=" + Tune.FrameCap, "shadow=" + Tune.Shadow, "mirrors=" + Tune.Mirrors, "lights=" + Tune.Lights, "vsyncOff=" + (Tune.VsyncOff ? 1 : 0) }); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
  }

  public static class Steam {
    public const string AppId = "1017180";
    public static string Root() {
      foreach (var t in new[] { Tuple.Create(Registry.CurrentUser, @"Software\Valve\Steam", "SteamPath"), Tuple.Create(Registry.LocalMachine, @"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath"), Tuple.Create(Registry.LocalMachine, @"SOFTWARE\Valve\Steam", "InstallPath") })
        try { using (var k = t.Item1.OpenSubKey(t.Item2)) { var v = k == null ? null : k.GetValue(t.Item3) as string; if (!string.IsNullOrEmpty(v) && Directory.Exists(v)) return v.Replace('/', Path.DirectorySeparatorChar); } } catch (Exception) { }
      string d = @"C:\Program Files (x86)\Steam"; return Directory.Exists(d) ? d : null;
    }
    public static string Value(string vdf, string key) { var m = Regex.Match(vdf, "\"" + Regex.Escape(key) + "\"\\s*\"([^\"]*)\"", RegexOptions.IgnoreCase); return m.Success ? m.Groups[1].Value.Replace(@"\\", @"\") : ""; }
    public static List<string> Libraries(string root) {
      var l = new List<string>(); if (root == null) return l; l.Add(root);
      string f = Path.Combine(root, "steamapps", "libraryfolders.vdf");
      if (File.Exists(f)) foreach (Match m in Regex.Matches(File.ReadAllText(f), "\"path\"\\s*\"([^\"]+)\"")) { var p = m.Groups[1].Value.Replace(@"\\", @"\"); if (!l.Any(x => string.Equals(x.TrimEnd('\\', '/'), p.TrimEnd('\\', '/'), StringComparison.OrdinalIgnoreCase))) l.Add(p); }
      return l;
    }
    public static string FindGame(string root) {
      foreach (var lib in Libraries(root)) { string man = Path.Combine(lib, "steamapps", "appmanifest_" + AppId + ".acf"); if (!File.Exists(man)) continue;
        string dir = Value(File.ReadAllText(man), "installdir"); if (dir == "") dir = "The Long Drive"; string g = Path.Combine(lib, "steamapps", "common", dir); if (Directory.Exists(g)) return g; }
      return null;
    }
    // The branch Steam has installed, read from the manifest beside the game's library.
    public static string Branch(string game) {
      try { string man = Path.Combine(Path.GetFullPath(Path.Combine(game, "..", "..")), "appmanifest_" + AppId + ".acf"); if (!File.Exists(man)) return "";
        string t = File.ReadAllText(man); int u = t.IndexOf("\"MountedConfig\"", StringComparison.OrdinalIgnoreCase); string b = u >= 0 ? Value(t.Substring(u), "BetaKey") : ""; if (b == "") b = Value(t, "BetaKey"); return b == "" ? "public" : b; } catch (Exception) { return ""; }
    }
    public static void Launch() { Process.Start(new ProcessStartInfo("steam://rungameid/" + AppId) { UseShellExecute = true }); }
  }

  public class Garage {
    public readonly string Game; public Func<bool> Running = GameRunning; public string Documents;
    public Garage(string game, string pack) { Game = game; PackFile = pack; Documents = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments); }
    string P(params string[] a) { return Path.Combine(new[] { Game }.Concat(a).ToArray()); }
    public string Bep { get { return P("BepInEx"); } } public string Plugins { get { return P("BepInEx", "plugins"); } }
    string Off { get { return P("BepInEx", "glovebox", "off"); } } string Removed { get { return P("BepInEx", "glovebox", "removed"); } } string Records { get { return P("BepInEx", "glovebox", "records"); } }
    public string LogFile { get { return P("BepInEx", "LogOutput.log"); } }
    public string Saves { get { return Path.Combine(Documents, "TheLongDrive", "Saves"); } } public string Backups { get { return Path.Combine(Documents, "TheLongDrive", "Glovebox backups"); } }
    const string TuneKey = "Glovebox.Tuneup.dll"; public const string MenuKey = "Glovebox.Menu.dll";
    // The RevaMP release this version of Glovebox was tested with. The checksum is the one published beside it on GitHub.
    public const string RevampVersion = "0.70.5"; const string RevampUrl = "https://github.com/TLD-RevaMP/TLD-RevaMP/releases/download/v0.70.5/TLD-RevaMP-0.70.5.zip", RevampSha = "9175d4e8bdc76b03f769b3cc60bdbfe1803387a9112bc77d21f53c112bdc5ebb"; public Action<string, string> Fetch = Download;
    static readonly string[] RootFiles = { "winhttp.dll", "doorstop_config.ini", ".doorstop_version" };
    static readonly string[] Blocked = { ".exe", ".bat", ".cmd", ".ps1", ".vbs", ".js", ".lnk", ".scr", ".msi", ".com", ".hta", ".reg" };
    // The game can leave a process behind after its window has closed. That one doesn't count: nobody is playing it. A game that closed just now gets a few seconds to finish.
    static DateTime noWindow = DateTime.MaxValue; static bool seen; public const int StartTime = 90, Leftover = 8;
    public static bool Counts(bool window, double age, double gone) { return window || age < StartTime || gone < Leftover; }
    public static bool GameRunning() { try { bool any = false, window = false; double age = double.MaxValue; foreach (var p in Process.GetProcessesByName("TheLongDrive")) using (p) { if (stone.Contains(p.Id) || Gone(p)) continue; any = true; try { if (p.MainWindowHandle != IntPtr.Zero) window = true; age = Math.Min(age, (DateTime.Now - p.StartTime).TotalSeconds); } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { window = true; } } if (!any || window) { noWindow = DateTime.MaxValue; seen = window; return any; } if (noWindow == DateTime.MaxValue) noWindow = DateTime.Now; return Counts(false, age, seen ? (DateTime.Now - noWindow).TotalSeconds : double.MaxValue); } catch (InvalidOperationException) { return false; } }
    // Ends what's left of a game that has already closed, so Steam can start it again.
    public static void EndLeftover() { if (!GameRunning()) EndAll(); }
    static readonly HashSet<int> stone = new HashSet<int>();     // processes Windows itself can't end
    static bool Gone(Process p) { try { return p.HasExited; } catch (InvalidOperationException) { return true; } catch (System.ComponentModel.Win32Exception) { return false; } }
    static List<int> Left() { var l = new List<int>(); foreach (var p in Process.GetProcessesByName("TheLongDrive")) using (p) if (!stone.Contains(p.Id) && !Gone(p)) l.Add(p.Id); return l; }
    // Force close: ends what's left of the game and looks whether it's really gone.
    public static bool EndAll() {
      for (int go = 0; go < 3; go++) { foreach (int id in Left()) try { using (var p = Process.GetProcessById(id)) { p.Kill(); p.WaitForExit(1500); } } catch (ArgumentException) { } catch (InvalidOperationException) { } catch (System.ComponentModel.Win32Exception) { } if (Left().Count == 0) return true; }
      for (int i = 0; i < 12 && Left().Count > 0; i++) Thread.Sleep(250); // What has no window any more isn't a game you could play. Windows sometimes keeps such a rest until the next restart, and it doesn't count.
      bool open = false; foreach (int id in Left()) if (Windowed(id)) open = true; else stone.Add(id); return !open;
    }
    static bool Windowed(int id) { try { using (var p = Process.GetProcessById(id)) return !p.HasExited && p.MainWindowHandle != IntPtr.Zero; } catch (ArgumentException) { return false; } catch (InvalidOperationException) { return false; } catch (System.ComponentModel.Win32Exception) { return false; } }
    // A rest of an old game is still in Windows. Steam can take it for a running game and not start another one.
    public static bool Rest { get { return stone.Count > 0 && Process.GetProcessesByName("TheLongDrive").Any(p => { using (p) return stone.Contains(p.Id); }); } }
    public Func<bool> ForceEnd = EndAll;
    public Action Tidy = EndLeftover;
    // Asks the game to quit the way its own Quit button does. With force it's ended on the spot. False when there was no window to ask.
    public Func<bool, bool> CloseGame = CloseRunning;
    [System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true)] static extern bool PostMessage(IntPtr window, uint message, IntPtr a, IntPtr b);
    public static bool CloseRunning(bool force) { if (force) return EndAll(); bool asked = false; try { foreach (var p in Process.GetProcessesByName("TheLongDrive")) using (p) { try { if (p.MainWindowHandle != IntPtr.Zero) asked |= PostMessage(p.MainWindowHandle, 0x10, IntPtr.Zero, IntPtr.Zero); } catch (InvalidOperationException) { asked = true; } catch (System.ComponentModel.Win32Exception) { } } } catch (InvalidOperationException) { } return asked; }
    void MustBeParked() { if (Running()) throw new UserError("The game is running. Close it first, then try again."); }

    public Engine Engine { get {
      if (!Directory.Exists(Game) || !File.Exists(P("TheLongDrive.exe"))) return Glovebox.Engine.Missing;
      if (new FileInfo(P("TheLongDrive.exe")).Length > 200L << 20) return Glovebox.Engine.Godot; // the new version keeps the whole game inside the exe
      if (File.Exists(P("UnityPlayer.dll")) && File.Exists(P("TheLongDrive_Data", "Managed", "Assembly-CSharp.dll"))) return Glovebox.Engine.Unity;
      if (Directory.GetFiles(Game, "libgodot*").Length > 0 || Directory.GetFiles(Game, "*.pck").Length > 0) return Glovebox.Engine.Godot; return Glovebox.Engine.Unknown; } }
    public LoaderState Loader { get { bool dll = File.Exists(P("winhttp.dll")), core = File.Exists(P("BepInEx", "core", "BepInEx.dll")) && File.Exists(P("BepInEx", "core", "BepInEx.Preloader.dll")), ini = File.Exists(P("doorstop_config.ini"));
      if (dll && core && ini) return LoaderState.Ready; return dll || core || ini ? LoaderState.Broken : LoaderState.None; } }
    public string LoaderVersion { get { try { return AssemblyName.GetAssemblyName(P("BepInEx", "core", "BepInEx.dll")).Version.ToString(); } catch (Exception) { return ""; } } }
    public bool HasRevamp { get { return Directory.Exists(P("BepInEx", "plugins", "TLDRevamp")); } }

    // Roadworthy rewrites the game's own code file, so it shows up there rather than as a mod.
    public bool HasRoadworthy { get { try { return Encoding.Unicode.GetString(File.ReadAllBytes(P("TheLongDrive_Data", "Managed", "Assembly-CSharp.dll"))).IndexOf("Roadworthy", StringComparison.Ordinal) >= 0 || Encoding.Unicode.GetString(File.ReadAllBytes(P("TheLongDrive_Data", "Managed", "Assembly-CSharp.dll")).Skip(1).ToArray()).IndexOf("Roadworthy", StringComparison.Ordinal) >= 0; } catch (IOException) { return false; } } }

    static string Inside(string root, string rel) { // refuses paths that climb out of the folder
      string r = Path.GetFullPath(root).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar, f = Path.GetFullPath(Path.Combine(root, rel.Replace('/', Path.DirectorySeparatorChar)));
      if (!f.StartsWith(r, StringComparison.OrdinalIgnoreCase)) throw new UserError("That file tries to write outside the game folder, so it was not installed."); return f; }
    static void Put(ZipArchiveEntry e, string dest) { Directory.CreateDirectory(Path.GetDirectoryName(dest)); using (var i = e.Open()) using (var o = File.Create(dest)) i.CopyTo(o); }

    // The loader for the old version of the game isn't inside Glovebox. It's its own file in Glovebox's GitHub repository, fetched when somebody sets up mods for the old game.
    // This is the only file that's accepted: its checksum is written here.
    public const string PackUrl = "https://raw.githubusercontent.com/" + Updater.Repo + "/main/download/old-game-loader-1.zip", PackSha = "da011f88b457395dccd2c8c5f23b1b3fefee06e3e5a8c104c7855575233bc5e8"; public string PackFile = "";
    static string Sha(string f) { using (var sha = SHA256.Create()) using (var s = File.OpenRead(f)) return BitConverter.ToString(sha.ComputeHash(s)).Replace("-", "").ToLowerInvariant(); }
    public bool HasPack { get { try { return PackFile != "" && File.Exists(PackFile) && Sha(PackFile) == PackSha; } catch (IOException) { return false; } } }
    Stream Packed(string name) {
      if (!HasPack) { Directory.CreateDirectory(Path.GetDirectoryName(PackFile)); string part = PackFile + ".part"; try { Fetch(PackUrl, part); if (Sha(part) != PackSha) throw new UserError("The download didn't match what was published, so nothing was changed. Try again in a minute."); if (File.Exists(PackFile)) File.Delete(PackFile); File.Move(part, PackFile); } finally { if (File.Exists(part)) File.Delete(part); } }
      using (var z = ZipFile.OpenRead(PackFile)) using (var i = z.GetEntry(name).Open()) { var m = new MemoryStream(); i.CopyTo(m); m.Position = 0; return m; }
    }

    public void InstallLoader() {
      MustBeParked(); if (Engine != Glovebox.Engine.Unity) throw new UserError("This game version can't use the mod loader. Switch to the beta branch in Steam first.");
      using (var s = Packed("bepinex.zip")) using (var z = new ZipArchive(s, ZipArchiveMode.Read)) foreach (var e in z.Entries) { if (e.FullName.EndsWith("/")) continue; if (e.FullName == "changelog.txt") continue; Put(e, Inside(Game, e.FullName)); }
      Directory.CreateDirectory(Plugins); Directory.CreateDirectory(P("BepInEx", "config")); BuiltIn(TuneKey, true); BuiltIn(MenuKey, true);
    }
    // Takes out the loader itself and leaves mods and their settings on disk, so putting it back restores everything.
    public void RemoveLoader() { MustBeParked(); foreach (var f in RootFiles) if (File.Exists(P(f))) File.Delete(P(f)); if (Directory.Exists(P("BepInEx", "core"))) Directory.Delete(P("BepInEx", "core"), true); }
    public void SetModsOn(bool on) {
      string f = P("doorstop_config.ini"); if (!File.Exists(f)) return; string t = File.ReadAllText(f);
      string n = Regex.Replace(t, @"(?im)^(\s*enabled\s*=\s*)(true|false)", m => m.Groups[1].Value + (on ? "true" : "false")); if (n != t) File.WriteAllText(f, n);
    }
    public bool ModsOn { get { string f = P("doorstop_config.ini"); return File.Exists(f) && Regex.IsMatch(File.ReadAllText(f), @"(?im)^\s*enabled\s*=\s*true"); } }

    void BuiltIn(string key, bool on) { string d = Path.Combine(Plugins, key); if (!on) { if (File.Exists(d)) File.Delete(d); return; } if (File.Exists(d) && !HasPack) return; using (var i = Packed(key)) { var ms = new MemoryStream(); i.CopyTo(ms); var b = ms.ToArray(); if (File.Exists(d) && File.ReadAllBytes(d).SequenceEqual(b)) return; Directory.CreateDirectory(Plugins); File.WriteAllBytes(d, b); } }
    public void WriteMenu(bool on) { if (Loader == LoaderState.Ready) BuiltIn(MenuKey, on); }
    static void Download(string url, string to) { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; try { using (var w = new WebClient()) { w.Headers[HttpRequestHeader.UserAgent] = "Glovebox"; w.DownloadFile(url, to); } } catch (WebException) { throw new UserError("The download didn't finish. Check your internet connection and try again."); } }
    // Downloads RevaMP from its own release page and refuses anything that isn't exactly the published file.
    public string InstallRevamp() {
      MustBeParked(); if (Loader != LoaderState.Ready) throw new UserError("Install the mod loader first. It's one click on the Play page."); string dir = Path.Combine(Path.GetTempPath(), "Glovebox-" + Guid.NewGuid().ToString("N")), f = Path.Combine(dir, "TLD-RevaMP-" + RevampVersion + ".zip"); Directory.CreateDirectory(dir);
      try { Fetch(RevampUrl, f); string h; using (var sha = SHA256.Create()) using (var s = File.OpenRead(f)) h = BitConverter.ToString(sha.ComputeHash(s)).Replace("-", "").ToLowerInvariant(); if (h != RevampSha) throw new UserError("The download didn't match the published RevaMP file, so it wasn't installed. Try again in a minute."); string n = Add(f); WriteTune(new Tune(), false); return n; }
      finally { try { Directory.Delete(dir, true); } catch (IOException) { } catch (UnauthorizedAccessException) { } }
    }
    public void WriteTune(Tune t, bool on) {
      if (Loader != LoaderState.Ready) return; if (!on || HasRevamp) { BuiltIn(TuneKey, false); return; }
      BuiltIn(TuneKey, true); Directory.CreateDirectory(P("BepInEx", "config"));
      File.WriteAllText(P("BepInEx", "config", "glovebox.tuneup.cfg"), "## Written by Glovebox. Change these in Glovebox's settings.\r\n\r\n[Tune-up]\r\n\r\nFrameCap = " + t.FrameCap + "\r\nVSyncOff = " + (t.VsyncOff ? "true" : "false") + "\r\nShadowDistance = " + t.Shadow + "\r\nPixelLights = " + t.Lights + "\r\nMirrorsPerSecond = " + t.Mirrors + "\r\n");
    }

    // ---- mods ----
    public static void Inspect(Stream dll, out string name, out string ver, out string guid, out bool tldLoader) {
      name = ver = guid = null; tldLoader = false;
      try { var ms = new MemoryStream(); dll.CopyTo(ms); var m = new ModFile(ms.ToArray()); tldLoader = m.Uses.Any(r => r.StartsWith("TLDLoader", StringComparison.OrdinalIgnoreCase)); guid = m.Guid; name = m.Name; ver = m.Version; }
      catch (BadImageFormatException) { } catch (ArgumentException) { } catch (IndexOutOfRangeException) { }
    }
    static IEnumerable<string> Dlls(string path) { if (File.Exists(path)) return path.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) ? new[] { path } : new string[0]; return Directory.Exists(path) ? Directory.GetFiles(path, "*.dll", SearchOption.AllDirectories).OrderBy(x => x, StringComparer.OrdinalIgnoreCase) : Enumerable.Empty<string>(); }
    static bool Exists(string p) { return File.Exists(p) || Directory.Exists(p); }
    static string Clean(string s) { s = Regex.Replace(s ?? "", @"[^\w \-\.\(\)]", "").Trim(' ', '.'); return s == "" ? "Mod" : s.Length > 60 ? s.Substring(0, 60).Trim() : s; }
    static readonly string[] Sections = { "plugins", "patchers", "TLDLoaderMods" };

    public List<Mod> Mods() {
      var list = new List<Mod>(); if (!Directory.Exists(Bep)) return list; var claimed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
      foreach (bool on in new[] { true, false }) { string root = on ? Bep : Off;
        if (Directory.Exists(Records)) foreach (var rec in Directory.GetFiles(Records, "*.txt")) { var parts = File.ReadAllLines(rec).Where(x => x != "" && !claimed.Contains(on + x) && Exists(Path.Combine(root, x))).ToList(); if (parts.Count == 0) continue; foreach (var p in parts) claimed.Add(on + p); list.Add(Read(root, parts, on, Path.GetFileNameWithoutExtension(rec))); }
        foreach (var sec in new[] { "plugins", "TLDLoaderMods" }) { string d = Path.Combine(root, sec); if (!Directory.Exists(d)) continue;
          foreach (var e in Directory.GetFileSystemEntries(d).OrderBy(x => x, StringComparer.OrdinalIgnoreCase)) { string rel = sec + "/" + Path.GetFileName(e); if (claimed.Contains(on + rel)) continue; if (!Dlls(e).Any()) continue;
            var parts = new List<string> { rel }; if (sec == "plugins") { string pd = Path.Combine(root, "patchers"); if (Directory.Exists(pd)) foreach (var q in Directory.GetFileSystemEntries(pd)) if (Path.GetFileName(q).StartsWith(Path.GetFileNameWithoutExtension(e), StringComparison.OrdinalIgnoreCase)) parts.Add("patchers/" + Path.GetFileName(q)); }
            list.Add(Read(root, parts, on, Path.GetFileNameWithoutExtension(e))); } } }
      return list.OrderBy(m => m.BuiltIn ? 0 : 1).ThenBy(m => m.Name, StringComparer.OrdinalIgnoreCase).ToList();
    }
    Mod Read(string root, List<string> parts, bool on, string fallback) {
      var m = new Mod { Name = fallback, On = on, Parts = parts, Key = parts[0], BuiltIn = parts[0] == "plugins/" + TuneKey || parts[0] == "plugins/" + MenuKey }; if (parts[0].StartsWith("TLDLoaderMods")) m.Kind = "TLDLoader";
      using (var sha = SHA256.Create()) { var all = new StringBuilder();
        foreach (var part in parts) foreach (var f in Dlls(Path.Combine(root, part))) { byte[] b; try { b = File.ReadAllBytes(f); } catch (IOException) { continue; } all.Append(BitConverter.ToString(sha.ComputeHash(b)));
          if (m.Guid == "") { string n, v, g; bool t; Inspect(new MemoryStream(b), out n, out v, out g, out t); if (g != null) { m.Guid = g; if (!string.IsNullOrEmpty(n)) m.Name = n; m.Version = v ?? ""; } } }
        m.Hash = BitConverter.ToString(sha.ComputeHash(Encoding.ASCII.GetBytes(all.ToString()))).Replace("-", "").Substring(0, 12).ToLowerInvariant(); }
      return m;
    }
    static void Move(string a, string b) { Directory.CreateDirectory(Path.GetDirectoryName(b)); if (Exists(b)) throw new UserError("There is already a \"" + Path.GetFileName(b) + "\" in that place. Remove one of them first."); if (File.Exists(a)) File.Move(a, b); else if (Directory.Exists(a)) Directory.Move(a, b); }
    static void MoveAll(List<string> parts, string from, string to) { var done = new List<string>(); try { foreach (var p in parts) { Move(Path.Combine(from, p), Path.Combine(to, p)); done.Add(p); } } catch (Exception) { foreach (var p in done) try { Move(Path.Combine(to, p), Path.Combine(from, p)); } catch (Exception) { } throw; } }
    public void Toggle(Mod m, bool on) { MustBeParked(); if (m.On == on) return; MoveAll(m.Parts, m.On ? Bep : Off, on ? Bep : Off); m.On = on; }
    // Removed mods are moved aside rather than deleted, so Undo can bring them back.
    public string Remove(Mod m) { MustBeParked(); string slot = Path.Combine(Removed, DateTime.Now.ToString("yyyyMMdd-HHmmssfff", CultureInfo.InvariantCulture)); MoveAll(m.Parts, m.On ? Bep : Off, slot); return slot; }
    public void Undo(Mod m, string slot) { MustBeParked(); MoveAll(m.Parts, slot, m.On ? Bep : Off); try { Directory.Delete(slot, true); } catch (IOException) { } }

    // Installs a .zip or .dll. Returns the mod's name.
    public string Add(string file) {
      MustBeParked(); if (Loader != LoaderState.Ready) throw new UserError("Install the mod loader first. It's one click on the Play page.");
      string ext = Path.GetExtension(file).ToLowerInvariant();
      if (ext == ".dll") return AddDll(file); if (ext != ".zip") throw new UserError("Glovebox can install .zip and .dll mods. This is a " + (ext == "" ? "file with no type" : ext + " file") + "."); return AddZip(file);
    }
    string AddDll(string file) { string n, v, g; bool tld; using (var s = File.OpenRead(file)) Inspect(s, out n, out v, out g, out tld); string bn = Path.GetFileName(file);
      if (tld && g == null) return AddTld(File.ReadAllBytes(file), bn); if (g == null) throw new UserError("\"" + bn + "\" isn't a mod Glovebox recognises. It may be a helper file that belongs inside another mod.");
      Replace(new List<string> { "plugins/" + Path.GetFileNameWithoutExtension(bn) }, () => { string d = Inside(Plugins, Path.GetFileNameWithoutExtension(bn) + "/" + bn); Directory.CreateDirectory(Path.GetDirectoryName(d)); File.Copy(file, d, true); }); return n ?? bn; }
    string AddTld(byte[] b, string bn) { if (!HasRevamp) throw new UserError("\"" + bn + "\" was made for the older TLDLoader. It needs TLD RevaMP to run here. Install RevaMP first, then add this again.");
      Replace(new List<string> { "TLDLoaderMods/" + bn }, () => { string d = Inside(P("BepInEx", "TLDLoaderMods"), bn); Directory.CreateDirectory(Path.GetDirectoryName(d)); File.WriteAllBytes(d, b); }); return Path.GetFileNameWithoutExtension(bn); }
    // Moves any older copy aside, runs the install, and puts the old copy back if it fails.
    void Replace(List<string> parts, Action install) {
      string slot = Path.Combine(Removed, DateTime.Now.ToString("yyyyMMdd-HHmmssfff", CultureInfo.InvariantCulture)); var moved = new List<Tuple<string, string>>();
      foreach (var root in new[] { Bep, Off }) foreach (var p in parts) if (Exists(Path.Combine(root, p))) { string to = Path.Combine(slot, root == Bep ? "on" : "off", p); Move(Path.Combine(root, p), to); moved.Add(Tuple.Create(Path.Combine(root, p), to)); }
      try { install(); } catch (Exception) { foreach (var p in parts) { string x = Path.Combine(Bep, p); if (File.Exists(x)) File.Delete(x); else if (Directory.Exists(x)) Directory.Delete(x, true); } foreach (var t in moved) Move(t.Item2, t.Item1); throw; }
    }
    string AddZip(string file) {
      ZipArchive z; try { z = ZipFile.OpenRead(file); } catch (InvalidDataException) { throw new UserError("That .zip is damaged or isn't really a .zip. Try downloading it again."); }
      using (z) {
        var es = z.Entries.Where(e => !e.FullName.EndsWith("/") && !e.FullName.EndsWith("\\") && e.Name != "").Select(e => Tuple.Create(e.FullName.Replace('\\', '/'), e)).ToList();
        if (es.Count == 0) throw new UserError("That .zip is empty."); if (es.Count > 20000 || es.Sum(e => e.Item2.Length) > 2L * 1024 * 1024 * 1024) throw new UserError("That .zip unpacks to more than 2 GB, so Glovebox left it alone.");
        foreach (var e in es) Inside(Game, e.Item1);
        var map = new List<Tuple<string, ZipArchiveEntry>>(); string label = Clean(Regex.Replace(Path.GetFileNameWithoutExtension(file), @"[-_ ]v?\d+(\.\d+)+.*$", ""));
        bool full = es.Any(e => Regex.IsMatch(e.Item1, @"(^|/)BepInEx/", RegexOptions.IgnoreCase));
        if (full) foreach (var e in es) { var m = Regex.Match(e.Item1, @"(?:^|/)BepInEx/(.+)$", RegexOptions.IgnoreCase); if (m.Success) map.Add(Tuple.Create(m.Groups[1].Value, e.Item2)); else if (RootFiles.Contains(e.Item2.Name.ToLowerInvariant())) map.Add(Tuple.Create("../" + e.Item2.Name, e.Item2)); }
        else { string head = es[0].Item1.Contains("/") ? es[0].Item1.Substring(0, es[0].Item1.IndexOf('/') + 1) : ""; if (head != "" && !es.All(e => e.Item1.StartsWith(head))) head = ""; if (Regex.IsMatch(head, "^(plugins|patchers|config)/$", RegexOptions.IgnoreCase)) head = "";
          bool sect = es.Any(e => Regex.IsMatch(e.Item1.Substring(head.Length), "^(plugins|patchers)/", RegexOptions.IgnoreCase));
          foreach (var e in es) { string r = e.Item1.Substring(head.Length); if (sect) { if (Regex.IsMatch(r, "^(plugins|patchers|config)/", RegexOptions.IgnoreCase)) map.Add(Tuple.Create(r, e.Item2)); } else map.Add(Tuple.Create("plugins/" + label + "/" + r, e.Item2)); } }
        map = map.Where(t => !Blocked.Contains(Path.GetExtension(t.Item1).ToLowerInvariant())).Select(t => Tuple.Create(Regex.Replace(t.Item1, "^(plugins|patchers|config|core)/", x => x.Value.ToLowerInvariant(), RegexOptions.IgnoreCase), t.Item2)).ToList();
        // Work out what kind of mod this is before anything is written.
        string name = null; bool plugin = false, tldOnly = false; var tldDlls = new List<ZipArchiveEntry>();
        foreach (var t in map.Where(t => t.Item1.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) && !t.Item1.StartsWith("core/") && !t.Item1.StartsWith("../"))) { var ms = new MemoryStream(); using (var i = t.Item2.Open()) i.CopyTo(ms); ms.Position = 0; string n, v, g; bool tld; Inspect(ms, out n, out v, out g, out tld); if (g != null) { plugin = true; if (name == null) name = n; } else if (tld) tldDlls.Add(t.Item2); if (t.Item1.StartsWith("patchers/")) plugin = true; }
        tldOnly = !plugin && tldDlls.Count > 0; if (tldOnly) { string last = null; foreach (var e in tldDlls) { var ms = new MemoryStream(); using (var i = e.Open()) i.CopyTo(ms); last = AddTld(ms.ToArray(), Path.GetFileName(e.Name)); } return last; }
        if (!plugin) throw new UserError("Glovebox couldn't find a mod inside that .zip. Check that you downloaded the mod itself and not its source code.");
        var parts = map.Select(t => t.Item1.Split('/')).Where(a => a.Length >= 2 && Sections.Contains(a[0])).Select(a => a[0] + "/" + a[1]).Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(x => x.StartsWith("plugins/") ? 0 : 1).ToList();
        Replace(parts, () => { foreach (var t in map) { string rel = "BepInEx/" + t.Item1; string dest = Inside(Game, rel); if (t.Item1.StartsWith("config/") && File.Exists(dest)) continue; Put(t.Item2, dest); } });
        if (Directory.Exists(Records)) foreach (var old in Directory.GetFiles(Records, "*.txt")) if (File.ReadAllLines(old).Any(x => parts.Contains(x, StringComparer.OrdinalIgnoreCase))) File.Delete(old); // a newer install of the same mod replaces its record
        if (parts.Count > 1) { Directory.CreateDirectory(Records); File.WriteAllLines(Path.Combine(Records, Clean(name ?? label) + ".txt"), parts); }
        return name ?? label;
      }
    }

    // ---- friends check ----
    string GameHash() { try { using (var s = SHA256.Create()) using (var f = File.OpenRead(P("TheLongDrive_Data", "Managed", "Assembly-CSharp.dll"))) return BitConverter.ToString(s.ComputeHash(f)).Replace("-", "").Substring(0, 12).ToLowerInvariant(); } catch (IOException) { return "?"; } }
    static string Field(string s) { return (s ?? "").Replace("\t", " ").Replace("\n", " ").Replace("\r", " "); }
    public string ShareCode() {
      var sb = new StringBuilder("game\t" + GameHash() + "\n"); foreach (var m in Mods().Where(m => m.On && (!m.BuiltIn || m.Guid == "glovebox.menu"))) sb.Append("mod\t" + Field(m.Guid == "" ? m.Name : m.Guid) + "\t" + Field(m.Name) + "\t" + Field(m.Version) + "\t" + m.Hash + "\n");
      var o = new MemoryStream(); using (var d = new DeflateStream(o, CompressionMode.Compress, true)) { var b = Encoding.UTF8.GetBytes(sb.ToString()); d.Write(b, 0, b.Length); }
      return "GLOVE1-" + Convert.ToBase64String(o.ToArray()).TrimEnd('=').Replace('+', '.').Replace('/', '_');
    }
    static string Unpack(string code) {
      code = Regex.Replace(code ?? "", @"\s", ""); if (!code.StartsWith("GLOVE1-") || code.Length > 60000) throw new UserError("That isn't a Glovebox code. Ask your friend to press Copy my code and send you what it copies.");
      try { string b = code.Substring(7).Replace('.', '+').Replace('_', '/'); b += new string('=', (4 - b.Length % 4) % 4); using (var d = new DeflateStream(new MemoryStream(Convert.FromBase64String(b)), CompressionMode.Decompress)) { var buf = new byte[262144]; int n = 0, r; while (n < buf.Length && (r = d.Read(buf, n, buf.Length - n)) > 0) n += r; if (n == buf.Length) throw new InvalidDataException(); return Encoding.UTF8.GetString(buf, 0, n); } }
      catch (Exception e) { if (e is UserError) throw; throw new UserError("That code is incomplete. Ask your friend to copy it again."); }
    }
    public List<string> Compare(string code) {
      var lines = Unpack(code).Split('\n').Select(l => l.Split('\t')).ToList(); var res = new List<string>(); var g = lines.FirstOrDefault(l => l[0] == "game" && l.Length > 1);
      if (g != null && g[1] != GameHash()) res.Add("Your game files differ. One of you is on another branch, or only one of you has a patch such as Roadworthy.");
      var mine = Mods().Where(m => m.On && (!m.BuiltIn || m.Guid == "glovebox.menu")).ToDictionary2(m => m.Guid == "" ? m.Name : m.Guid); var theirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
      foreach (var l in lines.Where(l => l[0] == "mod" && l.Length >= 5)) { theirs.Add(l[1]); Mod m; string nv = l[2] + (l[3] == "" ? "" : " " + l[3]); if (!mine.TryGetValue(l[1], out m)) res.Add("You're missing " + nv + "."); else if (m.Hash != l[4]) res.Add(m.Version != l[3] ? "Different versions of " + m.Name + ": you have " + (m.Version == "" ? "another one" : m.Version) + ", they have " + l[3] + "." : "Your copies of " + m.Name + " " + m.Version + " aren't identical. One of you should reinstall it."); }
      foreach (var k in mine) if (!theirs.Contains(k.Key)) res.Add("They're missing " + k.Value.Name + (k.Value.Version == "" ? "" : " " + k.Value.Version) + "."); return res;
    }

    // ---- saves, log, launch ----
    public string BackupSaves() {
      if (!Directory.Exists(Saves) || !Directory.EnumerateFiles(Saves, "*", SearchOption.AllDirectories).Any()) return null; Directory.CreateDirectory(Backups); string f = Path.Combine(Backups, "saves-" + DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture) + ".zip"); if (File.Exists(f)) return f;
      string tmp = f + ".part"; if (File.Exists(tmp)) File.Delete(tmp); 
      using (var z = ZipFile.Open(tmp, ZipArchiveMode.Create)) foreach (var x in Directory.GetFiles(Saves, "*", SearchOption.AllDirectories)) using (var i = new FileStream(x, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (var o = z.CreateEntry("Saves/" + x.Substring(Saves.Length).TrimStart('\\', '/').Replace('\\', '/'), CompressionLevel.Fastest).Open()) i.CopyTo(o); // also reads files another program has open
      File.Move(tmp, f);
      foreach (var old in Directory.GetFiles(Backups, "saves-*.zip").OrderByDescending(x => x).Skip(10)) File.Delete(old); return f;
    }
    public List<string> LogProblems() { var r = new List<string>(); try { using (var s = new FileStream(LogFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) using (var t = new StreamReader(s)) { string l; while ((l = t.ReadLine()) != null) if (l.StartsWith("[Error") || l.StartsWith("[Fatal")) { r.Add(l); if (r.Count >= 200) break; } } } catch (IOException) { } catch (UnauthorizedAccessException) { } return r; }
    public bool BackupProblem;
    // Only the old version keeps its worlds in this folder. A backup that fails never stops the game from starting.
    public void Prepare(Settings s) { if (Running()) throw new UserError("The game is already running."); BackupProblem = false; if (s.BackupSaves && Engine == Glovebox.Engine.Unity) try { BackupSaves(); } catch (IOException) { BackupProblem = true; } catch (UnauthorizedAccessException) { BackupProblem = true; }
      if (Engine == Glovebox.Engine.Unity && Loader == LoaderState.Ready) { SetModsOn(s.ModsOn); WriteTune(s.Tune, s.TuneOn); WriteMenu(s.MenuOn); } }
  }
  static class Ext { public static Dictionary<string, T> ToDictionary2<T>(this IEnumerable<T> s, Func<T, string> k) { var d = new Dictionary<string, T>(StringComparer.OrdinalIgnoreCase); foreach (var x in s) d[k(x)] = x; return d; } }
}
