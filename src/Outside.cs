// Mods from TLD Workshop for the new-test version: a .zip with a mods-unpacked folder. They run through the TLD mod loader, which lives in the game's own
// settings folder and starts next to Glovebox. If the TLD Workshop app put a loader there, that one is used and never changed.
using System; using System.Collections.Generic; using System.IO; using System.IO.Compression; using System.Linq; using System.Security.Cryptography; using System.Text; using System.Text.RegularExpressions; using System.Web.Script.Serialization;
namespace Glovebox {
  public class OutMod { public string Id, Name, Version = "", Author = "", About = "", File_; public bool On, Hooks; public List<string> Needs = new List<string>(); }

  public class Outside {
    public const string Site = "https://tldworkshop.com/";
    // The loader as its makers publish it (CC0), in Glovebox's own GitHub repository. Only this exact file is accepted.
    public const string PackUrl = "https://raw.githubusercontent.com/" + Updater.Repo + "/main/download/workshop-loader-1.zip", PackSha = "10e7ee55c71cab6fcf7bdbfb0782db7d5ac0ae1ad34547510833b4aa1e79d0ec";
    public readonly string Root; public Func<string, byte[]> Get = Updater.Http; public Func<bool> Running = Garage.GameRunning;
    public Outside(string root) { Root = root; }
    string P(params string[] a) { return Path.Combine(new[] { Root }.Concat(a).ToArray()); }
    public string OnDir { get { return P("mods"); } } string OffDir { get { return P("glovebox", "mods-off"); } } string Cfg { get { return P("override.cfg"); } }
    void Parked() { if (Running()) throw new UserError("The game is running. Close it first, then try again."); }

    // ---- the loader ----
    // Godot starts these from the last to the first. The bootstrap has to be first, because it opens the zip that holds the others.
    static readonly string[] Keys = { "ModLoader", "ModLoaderStore", "ModLoaderMod", "TldBootstrap" }, Lines = { "ModLoader=\"*res://addons/mod_loader/mod_loader.gd\"", "ModLoaderStore=\"*res://addons/mod_loader/mod_loader_store.gd\"", "ModLoaderMod=\"*res://addons/mod_loader/api/mod.gd\"", "TldBootstrap=\"*user://modloader/bootstrap.gd\"" };
    bool Files { get { return File.Exists(P("modloader", "godot-mod-loader.zip")) && File.Exists(P("modloader", "bootstrap.gd")); } }
    bool Listed { get { try { string t = File.Exists(Cfg) ? File.ReadAllText(Cfg) : ""; return t.Contains("user://modloader/bootstrap.gd") && t.Contains("res://addons/mod_loader/mod_loader.gd"); } catch (IOException) { return false; } } }
    public bool Ready { get { return Files && Listed; } }
    public void SetUp() {
      Parked(); if (!Files) { byte[] b; try { b = Get(PackUrl); } catch (System.Net.WebException) { throw new UserError("The download didn't finish. Check your internet connection and try again."); }
        string h; using (var s = SHA256.Create()) h = BitConverter.ToString(s.ComputeHash(b)).Replace("-", "").ToLowerInvariant(); if (h != PackSha) throw new UserError("The download didn't match what was published, so nothing was changed. Try again in a minute.");
        Directory.CreateDirectory(P("modloader")); using (var z = new ZipArchive(new MemoryStream(b), ZipArchiveMode.Read)) foreach (var n in new[] { "godot-mod-loader.zip", "bootstrap.gd", "LICENSES.txt" }) using (var i = z.GetEntry(n).Open()) using (var o = File.Create(P("modloader", n))) i.CopyTo(o); }
      Directory.CreateDirectory(OnDir); if (Listed) return; string old = File.Exists(Cfg) ? File.ReadAllText(Cfg) : "", now = WithLoader(old); if (old != "") File.Copy(Cfg, Cfg + ".before-glovebox", true); File.WriteAllText(Cfg, now, new UTF8Encoding(false));
    }
    // The game keeps its own graphics settings in this file, so everything else in it stays as it is.
    public static string WithLoader(string t) {
      string nl = t.Contains("\r\n") ? "\r\n" : "\n"; var l = t.Replace("\r\n", "\n").Split('\n').ToList(); int s = l.FindIndex(x => x.Trim() == "[autoload_prepend]");
      if (s < 0) { while (l.Count > 0 && l[l.Count - 1].Trim() == "") l.RemoveAt(l.Count - 1); if (l.Count > 0) l.Add(""); l.Add("[autoload_prepend]"); l.Add(""); l.AddRange(Lines); l.Add(""); return string.Join(nl, l.ToArray()); }
      int e = l.FindIndex(s + 1, x => x.TrimStart().StartsWith("[")); if (e < 0) e = l.Count; for (int i = e - 1; i > s; i--) if (Keys.Contains(l[i].Split('=')[0].Trim()) || l[i].Contains("user://modloader/bootstrap.gd")) { l.RemoveAt(i); e--; }
      while (e > s + 1 && l[e - 1].Trim() == "") e--; l.InsertRange(e, Lines); return string.Join(nl, l.ToArray());
    }

    // ---- the mods ----
    public static bool Is(string file) { try { if (Path.GetExtension(file).ToLowerInvariant() != ".zip") return false; using (var z = ZipFile.OpenRead(file)) return z.Entries.Any(e => e.FullName.Replace('\\', '/').StartsWith("mods-unpacked/")); } catch (InvalidDataException) { return false; } catch (IOException) { return false; } catch (UnauthorizedAccessException) { return false; } }
    static string Text(IDictionary<string, object> d, string k, int most) { object v; if (d == null || !d.TryGetValue(k, out v) || v == null) return ""; string s = Regex.Replace(v.ToString(), @"\s+", " ").Trim(); return s.Length > most ? s.Substring(0, most) : s; }
    static List<string> Texts(IDictionary<string, object> d, string k) { object v; var a = d != null && d.TryGetValue(k, out v) ? v as System.Collections.IEnumerable : null; return a == null || a is string ? new List<string>() : a.Cast<object>().Where(x => x != null).Select(x => x.ToString()).ToList(); }
    static IDictionary<string, object> Under(IDictionary<string, object> d, string k) { object v; return d != null && d.TryGetValue(k, out v) ? v as IDictionary<string, object> : null; }
    // Reads what the mod says about itself, and refuses what the loader couldn't run anyway.
    public static OutMod Look(string file) {
      ZipArchive z; try { z = ZipFile.OpenRead(file); } catch (InvalidDataException) { throw new UserError("That .zip is damaged or isn't really a .zip."); }
      using (z) {
        var names = z.Entries.Select(e => e.FullName.Replace('\\', '/')).Where(n => n.StartsWith("mods-unpacked/")).ToList(); var ids = names.Select(n => n.Split('/')).Where(a => a.Length > 2 && a[1] != "").Select(a => a[1]).Distinct().ToList();
        if (ids.Count != 1 || !Regex.IsMatch(ids[0], "^[A-Za-z0-9_]{1,64}-[A-Za-z0-9_]{1,64}$")) throw new UserError("That .zip isn't packed the way TLD Workshop mods are, so it can't run.");
        var m = z.Entries.FirstOrDefault(e => e.FullName.Replace('\\', '/') == "mods-unpacked/" + ids[0] + "/manifest.json"); if (m == null || m.Length > 1 << 20 || !names.Contains("mods-unpacked/" + ids[0] + "/mod_main.gd")) throw new UserError("That .zip isn't packed the way TLD Workshop mods are, so it can't run.");
        IDictionary<string, object> j; try { using (var r = new StreamReader(m.Open(), Encoding.UTF8)) j = new JavaScriptSerializer().DeserializeObject(r.ReadToEnd()) as IDictionary<string, object>; } catch (ArgumentException) { j = null; } catch (InvalidOperationException) { j = null; } if (j == null) throw new UserError("That mod's manifest.json can't be read, so it can't run.");
        var g = Under(Under(j, "extra"), "godot"); var o = new OutMod { Id = ids[0], Name = Text(j, "name", 60), Version = Text(j, "version_number", 20), About = Text(j, "description", 400), Author = string.Join(", ", Texts(g, "authors").Take(4).ToArray()), Needs = Texts(j, "dependencies"), File_ = file, Hooks = Texts(g, "hooked_scripts").Count > 0 };
        if (o.Name == "") o.Name = ids[0].Split('-')[1]; if (o.Author == "") o.Author = ids[0].Split('-')[0]; if (o.Author.Length > 60) o.Author = o.Author.Substring(0, 60); return o; }
    }
    public List<OutMod> Mods() {
      var l = new List<OutMod>(); foreach (bool on in new[] { true, false }) { string d = on ? OnDir : OffDir; if (!Directory.Exists(d)) continue;
        foreach (var f in Directory.GetFiles(d, "*.zip")) { OutMod m; try { m = Look(f); } catch (UserError) { m = new OutMod { Id = Path.GetFileName(f), Name = Path.GetFileNameWithoutExtension(f), About = "Glovebox can't read this one." }; } catch (IOException) { continue; } catch (UnauthorizedAccessException) { continue; } m.File_ = f; m.On = on; l.Add(m); } }
      return l.OrderBy(m => m.Name, StringComparer.OrdinalIgnoreCase).ToList();
    }
    public void Check(OutMod m) {
      if (m.Id == "CubePixels420-Glovebox") throw new UserError("That's an old copy of Glovebox itself, made for TLD Workshop. You already have the real one here.");
      if (m.Hooks && !File.Exists(P("modloader", "mod-hooks.zip"))) throw new UserError("\"" + m.Name + "\" changes the game's own scripts. Only the TLD Workshop app can prepare that, so install it there. It runs next to Glovebox.");
    }
    // Puts it in, in place of an older copy. Returns the mods it needs that aren't here yet.
    public List<string> Add(OutMod m) {
      Parked(); Check(m); SetUp(); var old = Mods().Where(x => x.Id == m.Id).ToList(); bool on = old.Count == 0 || old.Any(x => x.On); string to = Path.Combine(on ? OnDir : OffDir, m.Id + ".zip"), part = to + ".part"; Directory.CreateDirectory(Path.GetDirectoryName(to));
      File.Copy(m.File_, part, true); foreach (var x in old) if (!Same(x.File_, m.File_)) Aside(x); else if (!Same(x.File_, to)) File.Delete(x.File_); if (File.Exists(to)) File.Delete(to); File.Move(part, to);
      var have = new HashSet<string>(Mods().Where(x => x.On).Select(x => x.Id)); return m.Needs.Where(n => !have.Contains(n)).ToList();
    }
    static bool Same(string a, string b) { return string.Equals(Path.GetFullPath(a), Path.GetFullPath(b), StringComparison.OrdinalIgnoreCase); }
    string Aside(OutMod m) { string to = P("glovebox", "mods-removed", Path.GetFileName(m.File_)); Directory.CreateDirectory(Path.GetDirectoryName(to)); if (File.Exists(to)) File.Delete(to); File.Move(m.File_, to); return to; }
    public void Toggle(OutMod m, bool on) { Parked(); if (m.On == on) return; if (on) { Check(m); SetUp(); } string to = Path.Combine(on ? OnDir : OffDir, Path.GetFileName(m.File_)); Directory.CreateDirectory(Path.GetDirectoryName(to)); if (File.Exists(to)) File.Delete(to); File.Move(m.File_, to); m.File_ = to; m.On = on; }
    // Glovebox used to come as a .zip for the TLD mod loader too. An old one lies over the files of this one, so the game would run a mix of both.
    public int ClearOurs() { if (Running()) return 0; int n = 0; foreach (var m in Mods()) if (m.On && m.Id == "CubePixels420-Glovebox") try { Aside(m); n++; } catch (IOException) { } catch (UnauthorizedAccessException) { } return n; }
    public string Remove(OutMod m) { Parked(); return Aside(m); }
    public void Undo(OutMod m, string from) { Parked(); if (!File.Exists(m.File_)) File.Move(from, m.File_); }
  }
}
