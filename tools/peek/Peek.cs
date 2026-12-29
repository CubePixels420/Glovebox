// Glovebox Peek: reads The Long Drive's new-test file and copies out only its scripts, small scene layouts and a list of file names.
// It opens the game file for reading only, sends nothing anywhere, and leaves one .zip in the Downloads folder.
using System; using System.Collections.Generic; using System.IO; using System.IO.Compression; using System.Linq; using System.Text; using Microsoft.Win32;
namespace GloveboxPeek {
  public class Oops : Exception { public Oops(string m) : base(m) { } }
  public class Entry { public string Path; public long Offset, Size; public uint Flags; }
  public class Pack {
    public uint Format, Major, Minor, Patch, Flags; public List<Entry> Files = new List<Entry>(); const uint Magic = 0x43504447; // "GDPC"
    static bool At(BinaryReader r, long p) { if (p < 0 || p + 4 > r.BaseStream.Length) return false; r.BaseStream.Position = p; return r.ReadUInt32() == Magic; }
    // Where the game data starts: the beginning of a .pck, a "pck" section inside the .exe, or a block at the very end of the .exe.
    static long Start(BinaryReader r) {
      var s = r.BaseStream; if (At(r, 0)) return 0;
      s.Position = 0; if (s.Length > 512 && r.ReadUInt16() == 0x5A4D) { s.Position = 0x3C; long pe = r.ReadUInt32(); if (pe + 24 < s.Length) { s.Position = pe; if (r.ReadUInt32() == 0x4550) { r.ReadUInt16(); int n = r.ReadUInt16(); s.Position = pe + 20; int opt = r.ReadUInt16(); long tab = pe + 24 + opt;
        for (int i = 0; i < n; i++) { s.Position = tab + i * 40; string name = Encoding.ASCII.GetString(r.ReadBytes(8)).TrimEnd('\0'); if (name != "pck") continue; s.Position = tab + i * 40 + 20; long off = r.ReadUInt32(); for (int k = 0; k < 8; k++) if (At(r, off + k)) return off + k; } } } }
      if (At(r, s.Length - 4)) { s.Position = s.Length - 12; long size = r.ReadInt64(), p = s.Length - 12 - size; if (At(r, p)) return p; }
      return -1;
    }
    public static Pack Read(Stream s) {
      var r = new BinaryReader(s); long start = Start(r); if (start < 0) return null; s.Position = start + 4; var p = new Pack { Format = r.ReadUInt32(), Major = r.ReadUInt32(), Minor = r.ReadUInt32(), Patch = r.ReadUInt32() };
      if (p.Format < 2 || p.Format > 4) throw new Oops("The game uses a newer file format (" + p.Format + ") than this tool knows.");
      p.Flags = r.ReadUInt32(); if ((p.Flags & 1) != 0) throw new Oops("The developers have locked the list of files, so this tool leaves it alone.");
      long bas = r.ReadInt64(); if (p.Format >= 3 || (p.Flags & 2) != 0) bas += start; if (p.Format >= 3) s.Position = start + r.ReadInt64(); else s.Position += 64;
      uint count = r.ReadUInt32(); if (count > 2000000) throw new Oops("The game file looks damaged.");
      for (uint i = 0; i < count; i++) { int n = (int)r.ReadUInt32(); if (n < 0 || n > 65536) throw new Oops("The game file looks damaged."); var e = new Entry { Path = Encoding.UTF8.GetString(r.ReadBytes(n)).TrimEnd('\0'), Offset = bas + r.ReadInt64(), Size = r.ReadInt64() }; r.ReadBytes(16); e.Flags = r.ReadUInt32(); p.Files.Add(e); }
      return p;
    }
  }
  public static class Peek {
    const long SceneMax = 3 << 20, All = 150L << 20; static readonly string[] Code = { ".gd", ".gdc", ".gdextension", ".remap", ".cfg" }, Scenes = { ".tscn", ".scn", ".tres", ".res" };
    static readonly string[] Heavy = { "mesh", "texture", "image", "audio", "sound", "font", "animation", ".ctex", "material" };
    // Models, pictures and sounds never match.
    public static bool Wanted(Entry e) {
      string p = e.Path.ToLowerInvariant(); if (p.StartsWith("res://")) p = p.Substring(6); if ((e.Flags & 1) != 0 || e.Size <= 0) return false; string x = Path.GetExtension(p);
      if (p.ToLowerInvariant().Contains("_meshes/")) return false; if (p == "project.binary" || p == "project.godot") return true; if (p.EndsWith("global_script_class_cache.cfg") || p.EndsWith("uid_cache.bin")) return true;
      if (Code.Contains(x)) return e.Size < 8 << 20; if (!Scenes.Contains(x) || e.Size > SceneMax) return false; string f = Path.GetFileName(p); return x == ".tscn" || x == ".scn" || !Heavy.Any(h => f.Contains(h)); }
    static string Safe(string p) { if (p.StartsWith("res://")) p = p.Substring(6); return string.Join("/", p.Split('/', '\\').Where(x => x != "" && x != "." && x != "..").Select(x => string.Concat(x.Select(c => c < 32 || "<>:\"|?*".IndexOf(c) >= 0 ? '_' : c)))); }
    public static string Run(string file, string zip, Action<string> say) {
      using (var s = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) {
        var p = Pack.Read(s); if (p == null) return null; int n = 0, locked = p.Files.Count(e => (e.Flags & 1) != 0); long total = 0; string tmp = zip + ".part";
        using (var o = File.Create(tmp)) using (var z = new ZipArchive(o, ZipArchiveMode.Create)) {
          using (var w = new StreamWriter(z.CreateEntry("_files.txt").Open(), new UTF8Encoding(false))) { w.WriteLine("engine " + p.Major + "." + p.Minor + "." + p.Patch + " format " + p.Format + " flags " + p.Flags + " files " + p.Files.Count + " locked " + locked + " source " + Path.GetFileName(file) + " " + s.Length); foreach (var e in p.Files) w.WriteLine(e.Size + "\t" + e.Flags + "\t" + e.Path); }
          var buf = new byte[1 << 16]; var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
          foreach (var e in p.Files.Where(Wanted).OrderBy(e => Scenes.Contains(Path.GetExtension(e.Path).ToLowerInvariant()) ? 1 : 0)) {
            if (total + e.Size > All) break; if (e.Offset < 0 || e.Offset + e.Size > s.Length || !seen.Add(Safe(e.Path))) continue; s.Position = e.Offset; long left = e.Size;
            using (var d = z.CreateEntry("game/" + Safe(e.Path), CompressionLevel.Fastest).Open()) while (left > 0) { int k = s.Read(buf, 0, (int)Math.Min(buf.Length, left)); if (k <= 0) break; d.Write(buf, 0, k); left -= k; }
            n++; total += e.Size; } }
        if (File.Exists(zip)) File.Delete(zip); File.Move(tmp, zip); say("Engine version: Godot " + p.Major + "." + p.Minor + "." + p.Patch); say("Copied " + n + " of " + p.Files.Count + " files (" + (total / 1048576.0).ToString("0.0") + " MB). No models, pictures or sounds."); if (locked > 0) say(locked + " files are locked by the developers and were left alone."); return zip; } }

    static IEnumerable<string> Folders() {
      var roots = new List<string>(); foreach (var k in new[] { @"HKEY_CURRENT_USER\Software\Valve\Steam|SteamPath", @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam|InstallPath" }) { var a = k.Split('|'); string v = null; try { v = Registry.GetValue(a[0], a[1], null) as string; } catch (Exception) { } if (!string.IsNullOrEmpty(v)) roots.Add(v.Replace('/', '\\')); }
      roots.Add(@"C:\Program Files (x86)\Steam"); var libs = new List<string>(roots);
      foreach (var r in roots) { string f = Path.Combine(r, "steamapps", "libraryfolders.vdf"); if (File.Exists(f)) foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(File.ReadAllText(f), "\"path\"\\s*\"([^\"]+)\"")) libs.Add(m.Groups[1].Value.Replace(@"\\", @"\")); }
      return libs.Distinct(StringComparer.OrdinalIgnoreCase).Select(l => Path.Combine(l, "steamapps", "common", "The Long Drive")).Where(Directory.Exists); }
    public static string Find(string dir) { return new DirectoryInfo(dir).GetFiles("*.*").Where(f => f.Extension.ToLowerInvariant() == ".pck" || f.Extension.ToLowerInvariant() == ".exe").OrderByDescending(f => f.Length).Select(f => f.FullName).FirstOrDefault(f => { try { using (var s = new FileStream(f, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)) { try { return Pack.Read(s) != null; } catch (Oops) { return true; } } } catch (IOException) { return false; } }); }

    public static int Main(string[] a) {
      Console.Title = "Glovebox Peek"; bool quiet = a.Contains("--quiet"); a = a.Where(x => x != "--quiet").ToArray(); int code = 0; Action<string> say = Console.WriteLine;
      try {
        say("Looking for The Long Drive (new-test)..."); string file = a.Length > 0 ? a[0] : null; if (file == null) { var dirs = Folders().ToList(); if (dirs.Count == 0) throw new Oops("Couldn't find The Long Drive. Is it installed through Steam?"); file = dirs.Select(Find).FirstOrDefault(x => x != null); if (file == null) throw new Oops("The new-test version isn't installed. In Steam, right-click The Long Drive > Properties > Game Versions & Betas > new-test, wait for the download, then run this again."); }
        string here = Path.GetDirectoryName(System.Reflection.Assembly.GetExecutingAssembly().Location), zip = a.Length > 1 ? a[1] : Path.Combine(here, "new-test-code.zip"); if (Run(file, zip, say) == null) throw new Oops("That file isn't the new-test version."); say(""); say("Done. Saved " + zip); say("Go back to the chat and say it's done.");
      } catch (Oops e) { say(""); say(e.Message); code = 1; } catch (Exception e) { say(""); say("Something went wrong: " + e.Message); code = 2; }
      if (!quiet) { say(""); say("Press any key to close."); try { Console.ReadKey(true); } catch (InvalidOperationException) { } } return code;
    }
  }
}
