// The Workshop: mods for the new-test version, listed in workshop/index.txt in the GitHub repo and kept in the game's glovebox folder.
using System; using System.Collections.Generic; using System.IO; using System.IO.Compression; using System.Linq; using System.Net; using System.Security.Cryptography; using System.Text; using System.Text.RegularExpressions;
namespace Glovebox {
  public class ShopFile { public string Path, Sum; public long Size; }
  public class ShopMod { public string Id, Name, Version = "", Author = "", About = "", Have = ""; public bool Installed, On, Listed, Part; public List<ShopFile> Files = new List<ShopFile>(); public bool Old { get { return Listed && Installed && Have != Version; } } }
  public class Change { public string Title; public List<string> Lines = new List<string>(); }

  public class Shop {
    const string Raw = "https://raw.githubusercontent.com/" + Updater.Repo + "/", Newest = "https://github.com/" + Updater.Repo + ".git/info/refs?service=git-upload-pack";
    string at = "main"; DateTime listedAt = DateTime.MinValue; string Base { get { return Raw + at + "/workshop/"; } }
    class Mixed : UserError { public Mixed() : base("That mod's files on GitHub don't match its list, so nothing was changed. Whoever made it needs to publish it again.") { } }
    static readonly string[] Kinds = { ".gd", ".txt", ".cfg", ".md", ".glb", ".png", ".jpg", ".ogg", ".wav", ".json" };
    readonly string cache; public string Game; public Func<string, byte[]> Get = Updater.Http; public Func<bool> Running = Garage.GameRunning;
    string coreVersion = ""; List<ShopFile> core = new List<ShopFile>(); List<ShopMod> listed = new List<ShopMod>(); public List<Change> Changes = new List<Change>();
    public Shop(string cacheFile) { cache = cacheFile; try { if (File.Exists(cache)) Read(File.ReadAllText(cache)); } catch (IOException) { } catch (UserError) { } }

    string P(params string[] a) { return Path.Combine(new[] { Game }.Concat(a).ToArray()); }
    string ModsDir { get { return P("glovebox", "mods"); } } string OffDir { get { return P("glovebox", "off"); } }
    string Cfg { get { return P("override.cfg"); } }
    static bool Ours(string f) { try { return File.Exists(f) && File.ReadAllText(f).Contains("res://glovebox/loader.gd"); } catch (IOException) { return false; } }
    public bool Ready { get { return Game != null && File.Exists(P("glovebox", "loader.gd")) && (Ours(Cfg) || Ours(Cfg + ".off")); } }
    public bool ModsOn { get { return Ours(Cfg); } }
    public bool Known { get { return listed.Count > 0; } }
    string HaveCore { get { return Value(P("glovebox", "core.txt"), "version"); } }
    public bool Behind { get { return coreVersion != "" && HaveCore != coreVersion || Mods().Any(m => m.Old || m.Part && !m.Installed); } }
    public string CoreVersion { get { return HaveCore; } }
    static string Value(string file, string key) { try { foreach (var l in File.ReadAllLines(file)) if (l.StartsWith(key + "=")) return l.Substring(key.Length + 1).Trim(); } catch (IOException) { } catch (UnauthorizedAccessException) { } return ""; }
    void Parked() { if (Running()) throw new UserError("The game is running. Close it first, then try again."); }

    // ---- the list ----
    // GitHub keeps handing out old copies of "main" for minutes after a change. So this asks which exact version is newest, and takes the list and every file from that one.
    public bool Refresh() {
      string now = "main"; try { var m = Regex.Match(Encoding.ASCII.GetString(Get(Newest)), "([0-9a-f]{40}) refs/heads/main\n"); if (m.Success) now = m.Groups[1].Value; } catch (Exception e) { if (!(e is WebException || e is IOException)) throw; }
      byte[] b = null; foreach (string v in new[] { now, "main" }) try { b = Get(Raw + v + "/workshop/index.txt" + (v == "main" ? "?" + DateTime.UtcNow.Ticks : "")); now = v; break; } catch (Exception e) { if (!(e is WebException || e is IOException)) throw; }
      if (b == null) return false; string t = Encoding.UTF8.GetString(b); Read(t); at = now; listedAt = DateTime.UtcNow; try { Directory.CreateDirectory(Path.GetDirectoryName(cache)); File.WriteAllText(cache, t); } catch (IOException) { } catch (UnauthorizedAccessException) { } return true;
    }
    // Looks for the newest version before installing, and once more if something was published halfway through.
    T Latest<T>(Func<T> a) { if ((DateTime.UtcNow - listedAt).TotalSeconds > 10) Refresh(); for (int i = 0; ; i++) try { return a(); } catch (Mixed) { if (i == 2) throw; System.Threading.Thread.Sleep(Pause); Refresh(); } }
    public int Pause = 2000;
    void Read(string t) {
      var lines = t.Replace("\r", "").Split('\n').Select(l => l.Split('\t')).ToList(); if (lines.Count == 0 || lines[0][0] != "glovebox-workshop" || lines[0].Length < 2 || lines[0][1] != "1") throw new UserError("The mod list had something unexpected in it. You may need a newer Glovebox.");
      string cv = ""; var cf = new List<ShopFile>(); var ms = new List<ShopMod>(); var ch = new List<Change>();
      foreach (var l in lines.Skip(1)) switch (l[0]) {
        case "core": if (l.Length > 1) cv = l[1]; break;
        case "corefile": if (l.Length >= 5) cf.Add(FileOf(l)); break;
        case "mod": if (l.Length >= 6 && Regex.IsMatch(l[1], "^[a-z0-9]+(-[a-z0-9]+)*$")) ms.Add(new ShopMod { Id = l[1], Version = l[2], Name = l[3], Author = l[4], About = l[5], Listed = true }); break;
        case "part": foreach (var x in ms) if (l.Length > 1 && x.Id == l[1]) x.Part = true; break; // one of Glovebox's own features, not an extra mod
        case "file": var m = ms.FirstOrDefault(x => x.Id == (l.Length > 1 ? l[1] : "")); if (m != null && l.Length >= 5) m.Files.Add(FileOf(l)); break;
        case "change": if (l.Length >= 3) { if (ch.Count == 0 || ch[ch.Count - 1].Title != l[1]) ch.Add(new Change { Title = l[1] }); ch[ch.Count - 1].Lines.Add(l[2].Replace("**", "")); } break; }
      coreVersion = cv; core = cf; listed = ms; Changes = ch;
    }
    static ShopFile FileOf(string[] l) { long n; long.TryParse(l[4], out n); return new ShopFile { Path = l[2], Sum = l[3].ToLowerInvariant(), Size = n }; }

    public List<ShopMod> Mods() {
      var all = listed.Select(m => new ShopMod { Id = m.Id, Name = m.Name, Version = m.Version, Author = m.Author, About = m.About, Listed = true, Part = m.Part, Files = m.Files }).ToList(); if (Game == null) return all;
      foreach (var on in new[] { true, false }) { string d = on ? ModsDir : OffDir; if (!Directory.Exists(d)) continue;
        foreach (var f in Directory.GetDirectories(d)) { if (!File.Exists(Path.Combine(f, "mod.gd"))) continue; string id = Path.GetFileName(f), txt = Path.Combine(f, "mod.txt"); var m = all.FirstOrDefault(x => x.Id == id);
          if (m == null) { string n = Value(txt, "name"); m = new ShopMod { Id = id, Name = n == "" ? id : n, Version = Value(txt, "version"), Author = Value(txt, "author"), About = Value(txt, "about") }; if (m.About == "") m.About = "Added by you."; all.Add(m); }
          if (m.Installed) continue; m.Installed = true; m.On = on; m.Have = Value(txt, "version"); } }
      return all;
    }

    // ---- installing ----
    static string Inside(string root, string rel) { string r = Path.GetFullPath(root).TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar, f = Path.GetFullPath(Path.Combine(root, rel.Replace('/', Path.DirectorySeparatorChar)));
      if (!f.StartsWith(r, StringComparison.OrdinalIgnoreCase) || !Kinds.Contains(Path.GetExtension(f).ToLowerInvariant())) throw new UserError("A mod had a file that isn't allowed, so it wasn't installed."); return f; }
    static string Sum(byte[] b) { using (var s = SHA256.Create()) return BitConverter.ToString(s.ComputeHash(b)).Replace("-", "").ToLowerInvariant(); }
    // Everything is downloaded and checked before anything is written.
    Dictionary<string, byte[]> Fetch(string folder, List<ShopFile> files) {
      var got = new Dictionary<string, byte[]>(); foreach (var f in files) { byte[] b; try { b = Get(Base + folder + string.Join("/", f.Path.Split('/').Select(Uri.EscapeDataString).ToArray()) + (at == "main" ? "?" + f.Sum.Substring(0, 12) : "")); } catch (WebException) { throw new UserError("The download didn't finish. Check your internet connection and try again."); }
        if (Sum(b) != f.Sum) throw new Mixed(); got[f.Path] = b; } return got; }
    static void Write(string root, Dictionary<string, byte[]> files) { var to = files.ToDictionary(f => Inside(root, f.Key), f => f.Value); foreach (var f in to) { Directory.CreateDirectory(Path.GetDirectoryName(f.Key)); if (File.Exists(f.Key) && File.ReadAllBytes(f.Key).SequenceEqual(f.Value)) continue; File.WriteAllBytes(f.Key, f.Value); } }

    public void InstallCore() { Latest(() => { Core(); return 0; }); }
    void Core() {
      Parked(); Need(); var files = Fetch("core/", core); foreach (var f in files.Keys) if (f != "override.cfg" && !f.StartsWith("glovebox/")) throw new UserError("The mod loader had a file in an unexpected place, so nothing was changed.");
      bool off = !ModsOn && Ours(Cfg + ".off"); if (!off && File.Exists(Cfg) && !Ours(Cfg)) File.Copy(Cfg, Cfg + ".before-glovebox", true); if (off) { var c = files["override.cfg"]; files.Remove("override.cfg"); File.WriteAllBytes(Cfg + ".off", c); }
      Write(Game, files); foreach (var old in new[] { "parts.gd", "car.gd" }) if (File.Exists(P("glovebox", old))) File.Delete(P("glovebox", old)); // the first version kept its parts here
      File.WriteAllText(P("glovebox", "core.txt"), "version=" + coreVersion + "\n");
    }
    void Need() { if (!Known && !Refresh()) throw new UserError("Couldn't reach GitHub. Check your internet connection and try again."); if (Game == null) throw new UserError("Glovebox needs to find your game first."); }
    public void Install(string id) { Parked(); Latest(() => { One(id); return 0; }); }
    void One(string id) {
      Parked(); Need(); if (!Ready || HaveCore != coreVersion) Core(); var m = Mods().FirstOrDefault(x => x.Id == id); if (m == null || !m.Listed) return; string root = Path.Combine(m.Installed && !m.On ? OffDir : ModsDir, id); var files = Fetch("mods/" + id + "/", m.Files); Write(root, files);
      foreach (var f in Directory.GetFiles(root, "*.gd", SearchOption.AllDirectories)) if (!files.Keys.Any(k => string.Equals(Inside(root, k), Path.GetFullPath(f), StringComparison.OrdinalIgnoreCase))) File.Delete(f); // scripts the new version no longer has; your own models stay
    }
    // Glovebox's own features always come along. Extra mods only when you ask for them.
    public int InstallParts() { Parked(); return Latest(() => { Need(); Core(); return Parts(); }); }
    int Parts() { int n = 0; foreach (var m in Mods().Where(m => m.Listed && m.Part && !m.Installed)) { One(m.Id); n++; if (Directory.Exists(P("glovebox", "removed", m.Id))) Toggle(Mods().First(x => x.Id == m.Id), false); } return n; } // taken out in an older Glovebox: it comes back switched off
    public int InstallAll() { Parked(); return Latest(() => { Need(); Core(); int n = Parts(); foreach (var m in Mods().Where(m => m.Listed && (!m.Installed || m.Old))) { One(m.Id); n++; } return n; }); }
    // Brings everything up to date. Never adds an extra mod you don't have.
    public List<string> Update() { var done = new List<string>(); return !Ready || Running() ? done : Latest(() => Bring(done)); }
    List<string> Bring(List<string> done) { if (HaveCore != coreVersion && coreVersion != "") { Core(); done.Add("Glovebox"); } if (Parts() > 0 && done.Count == 0) done.Add("Glovebox"); foreach (var m in Mods().Where(m => m.Old)) { One(m.Id); string n = m.Part ? "Glovebox" : m.Name; if (!done.Contains(n)) done.Add(n); } return done; }

    static void Move(string a, string b) { Directory.CreateDirectory(Path.GetDirectoryName(b)); if (Directory.Exists(b)) Directory.Delete(b, true); Directory.Move(a, b); }
    public void Toggle(ShopMod m, bool on) { Parked(); if (m.On != on) Move(Path.Combine(m.On ? ModsDir : OffDir, m.Id), Path.Combine(on ? ModsDir : OffDir, m.Id)); }
    public string Remove(ShopMod m) { Parked(); string to = P("glovebox", "removed", m.Id); Move(Path.Combine(m.On ? ModsDir : OffDir, m.Id), to); return to; }
    public void Undo(ShopMod m, string from) { Parked(); Move(from, Path.Combine(m.On ? ModsDir : OffDir, m.Id)); }
    public void SetModsOn(bool on) { Parked(); if (on == ModsOn) return; if (on) { if (File.Exists(Cfg)) File.Copy(Cfg, Cfg + ".before-glovebox", true); if (File.Exists(Cfg)) File.Delete(Cfg); File.Move(Cfg + ".off", Cfg); } else { if (File.Exists(Cfg + ".off")) File.Delete(Cfg + ".off"); File.Move(Cfg, Cfg + ".off"); } }

    // A mod someone made themselves: a .zip with mod.gd in it.
    public string Add(string file) {
      Parked(); if (Path.GetExtension(file).ToLowerInvariant() != ".zip") throw new UserError("Mods for this version come as a .zip."); if (!Ready) InstallCore(); ZipArchive z; try { z = ZipFile.OpenRead(file); } catch (InvalidDataException) { throw new UserError("That .zip is damaged or isn't really a .zip."); }
      using (z) { var es = z.Entries.Where(e => e.Name != "").ToList(); if (es.Sum(e => e.Length) > 200L << 20) throw new UserError("That .zip unpacks to more than 200 MB, so Glovebox left it alone."); var main = es.Where(e => e.Name == "mod.gd").OrderBy(e => e.FullName.Length).FirstOrDefault(); if (main == null) throw new UserError("There's no mod.gd in that .zip, so it isn't a mod for this version.");
        string full = main.FullName.Replace('\\', '/'), head = full.Substring(0, full.Length - 6); string id = head.Trim('/') == "" ? Path.GetFileNameWithoutExtension(file) : head.Trim('/').Split('/').Last(); id = Regex.Replace(id.ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-'); if (id == "") id = "my-mod";
        var files = new Dictionary<string, byte[]>(); foreach (var e in es) { string n = e.FullName.Replace('\\', '/'); if (!n.StartsWith(head)) continue; var ms = new MemoryStream(); using (var s = e.Open()) s.CopyTo(ms); files[n.Substring(head.Length)] = ms.ToArray(); }
        string root = Path.Combine(ModsDir, id); foreach (var f in files.Keys) Inside(root, f); if (Directory.Exists(root)) Move(root, P("glovebox", "removed", id)); Write(root, files); return Mods().First(m => m.Id == id).Name; }
    }
  }
}
