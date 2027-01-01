// The whole game without Glovebox, next to the real one: to see what people without Glovebox see, also while your own game runs. It has a folder,
// settings and worlds of its own. The big files are hard links, so they take no space, and neither game can change the other.
using System; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Linq; using System.Runtime.InteropServices; using System.Text; using System.Text.RegularExpressions;
namespace Glovebox {
  public class Second {
    public const string Folder = "The Long Drive without Glovebox", Exe = "TheLongDrive without Glovebox.exe", Own = "TLD without Glovebox"; // its exe has another name, so it never counts as the real game running
    // Everything the game itself is made of. Mod loaders (winhttp.dll) and override.cfg stay out.
    static bool Part(string f) { string n = Path.GetFileName(f).ToLowerInvariant(); return n == "thelongdrive.exe" || n.EndsWith(".pck") || n == "steam_api64.dll" || n.StartsWith("lib") && n.EndsWith(".dll"); }
    readonly string game, data; public Func<string, string, bool> Link = HardLink; public Action<string> Launch = Run; public Func<string, long> Free = p => new DriveInfo(Path.GetPathRoot(p)).AvailableFreeSpace;
    public Second(string gameFolder, string appData) { game = gameFolder; data = appData; }
    public string At { get { return Path.Combine(Path.GetDirectoryName(Path.GetFullPath(game).TrimEnd('\\', '/')), Folder); } }
    string Mine { get { return Path.Combine(data, Own); } }

    public bool Made { get { return File.Exists(Path.Combine(At, Exe)); } }
    public void Start() { Make(); Launch(Path.Combine(At, Exe)); }

    public void Make() {
      var parts = Directory.GetFiles(game).Where(Part).ToList(); if (!parts.Any(p => Path.GetFileName(p).ToLowerInvariant() == "thelongdrive.exe")) throw new UserError("The game isn't where it was. Find it again in Settings."); Directory.CreateDirectory(At);
      var want = parts.ToDictionary(p => { string n = Path.GetFileName(p); return Path.Combine(At, n.ToLowerInvariant() == "thelongdrive.exe" ? Exe : n); }, p => p, StringComparer.OrdinalIgnoreCase);
      foreach (var w in want) { var a = new FileInfo(w.Value); var b = new FileInfo(w.Key); if (b.Exists && b.Length == a.Length && b.LastWriteTimeUtc == a.LastWriteTimeUtc) continue; // after a game update the old one is replaced
        if (b.Exists) try { b.Delete(); } catch (IOException) { throw Busy(); } catch (UnauthorizedAccessException) { throw Busy(); }
        if (Link(w.Key, w.Value)) continue; if (Free(At) < a.Length + (200L << 20)) throw new UserError("There isn't enough free space for a second copy of the game on that drive."); File.Copy(w.Value, w.Key); File.SetLastWriteTimeUtc(w.Key, a.LastWriteTimeUtc); }
      foreach (var f in Directory.GetFiles(At)) if (Part(f) && !want.ContainsKey(f)) try { File.Delete(f); } catch (IOException) { } catch (UnauthorizedAccessException) { }
      File.WriteAllText(Path.Combine(At, "override.cfg"), "; Made by Glovebox: this copy of the game has no mods, and keeps its own settings and worlds.\n[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name=\"" + Own + "\"\n", new UTF8Encoding(false));
      File.WriteAllText(Path.Combine(At, "What is this.txt"), "Glovebox made this folder for \"Play without Glovebox\".\r\nIt's the game without mods, with its own settings and worlds. You can delete this folder at any time. Your real game stays as it is.\r\n");
      Settle();
    }
    static UserError Busy() { return new UserError("The game without Glovebox is still running. Close it first."); }

    // The first time it gets your graphics, sound, keys, name and server password, so it runs like yours. Not your player number: the host would take it for you.
    void Settle() {
      try { Directory.CreateDirectory(Mine); string mine = Path.Combine(Mine, "settings.cfg"), yours = Path.Combine(data, "TLD", "settings.cfg"); if (!File.Exists(mine) && File.Exists(yours)) File.WriteAllText(mine, Copy(File.ReadAllText(yours)), new UTF8Encoding(false)); else { string was = File.Exists(mine) ? File.ReadAllText(mine) : "", now = Calm(was); if (now != was) File.WriteAllText(mine, now, new UTF8Encoding(false)); } } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
    public static string Copy(string t) {
      var o = new List<string>(); string at = ""; foreach (var l in t.Replace("\r\n", "\n").Split('\n')) { var h = Regex.Match(l, "^\\[([a-z_]+)\\]$"); if (h.Success) at = h.Groups[1].Value;
        if (at == "net" ? h.Success || Regex.IsMatch(l, "^(player_name|password)=\".*\"$") : !new[] { "", "glovebox", "dev", "tld", "game" }.Contains(at)) o.Add(l); } return Calm(string.Join("\n", o.ToArray()) + "\n"); }
    // Two games at full speed are too much for some graphics cards, so this one always runs at 60.
    public static string Calm(string t) {
      var o = new List<string>(); string at = ""; bool done = false; foreach (var l in t.Replace("\r\n", "\n").TrimEnd('\n').Split('\n')) { var h = Regex.Match(l, "^\\[([a-z_]+)\\]$"); if (h.Success) at = h.Groups[1].Value; if (at == "video" && Regex.IsMatch(l, "^fps_limit(_enabled)?=")) continue;
        o.Add(l); if (h.Success && at == "video") { o.Add("fps_limit_enabled=true"); o.Add("fps_limit=60"); done = true; } } if (!done) o.AddRange(new[] { "", "[video]", "fps_limit_enabled=true", "fps_limit=60" }); return string.Join("\n", o.ToArray()).TrimStart('\n') + "\n"; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateHardLink(string to, string from, IntPtr no);
    static bool HardLink(string to, string from) { try { return CreateHardLink(to, from, IntPtr.Zero); } catch (DllNotFoundException) { return false; } catch (EntryPointNotFoundException) { return false; } }
    // Steam gives a game its number when it starts it. This one starts without Steam, and needs the number to find the Steam servers.
    static void Run(string exe) { var i = new ProcessStartInfo(exe) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe) }; i.EnvironmentVariables["SteamAppId"] = Steam.AppId; i.EnvironmentVariables["SteamGameId"] = Steam.AppId; Process.Start(i); }
  }
}
