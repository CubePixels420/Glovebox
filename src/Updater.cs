// Keeps Glovebox itself up to date from its GitHub releases. Each release holds Glovebox.exe and version.txt.
using System; using System.Diagnostics; using System.IO; using System.Net; using System.Reflection; using System.Security.Cryptography; using System.Text.RegularExpressions; using System.Threading;
namespace Glovebox {
  public class Updater {
    public const string Repo = "CubePixels420/Glovebox"; const string Base = "https://github.com/" + Repo + "/releases/"; public const string Page = Base + "latest"; const int Most = 80 * 1024 * 1024;
    public readonly Version Now; public readonly string Exe; public Version Next; public string Notes = ""; string sum; public Func<string, byte[]> Get = Http; public Action<string> Start = p => Process.Start(new ProcessStartInfo(p, "--updated") { UseShellExecute = false });
    public Updater(Version now, string exe) { Now = Trim(now); Exe = exe; }
    static Version Trim(Version v) { return new Version(v.Major, v.Minor, Math.Max(0, v.Build)); }
    public static byte[] Http(string url) {
      ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; var q = (HttpWebRequest)WebRequest.Create(url); q.UserAgent = "Glovebox"; q.Timeout = 15000; q.ReadWriteTimeout = 30000; q.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
      using (var r = q.GetResponse()) { if (r.ResponseUri.Scheme != "https") throw new IOException("The update site isn't secure."); using (var s = r.GetResponseStream()) { var m = new MemoryStream(); var b = new byte[65536]; int n; while ((n = s.Read(b, 0, b.Length)) > 0) { m.Write(b, 0, n); if (m.Length > Most) throw new IOException("The update is too big."); } return m.ToArray(); } } }
    // True when a newer version is out. Being offline just means there's nothing to report.
    public bool Check(bool quiet) {
      string t; try { t = System.Text.Encoding.UTF8.GetString(Get(Base + "latest/download/version.txt")); } catch (Exception e) { if (!(e is WebException || e is IOException)) throw; if (quiet) return false; throw new UserError("Couldn't reach the update page. Check your internet connection and try again."); }
      var m = Regex.Match(t, @"^\s*version=(\d+\.\d+(\.\d+)?)\s+sha256=([0-9a-fA-F]{64})\s*$"); if (!m.Success) { if (quiet) return false; throw new UserError("The update page had something unexpected on it, so nothing was changed."); }
      var v = Trim(new Version(m.Groups[1].Value)); if (v <= Now) { Next = null; return false; } Next = v; sum = m.Groups[3].Value.ToLowerInvariant(); Notes = Said(v); return true;
    }
    // What's written under the release on GitHub, so both places say the same. Empty when it can't be had.
    string Said(Version v) {
      try { var d = new System.Web.Script.Serialization.JavaScriptSerializer { MaxJsonLength = 4 << 20 }.DeserializeObject(System.Text.Encoding.UTF8.GetString(Get("https://api.github.com/repos/" + Repo + "/releases/tags/v" + Tag(v)))) as System.Collections.Generic.Dictionary<string, object>; object b; return d != null && d.TryGetValue("body", out b) && b is string ? Plain((string)b) : ""; } catch (Exception) { return ""; }
    }
    public static string Plain(string t) {
      t = Regex.Replace(t.Replace("\r", ""), @"!\[[^\]]*\]\([^)]*\)|<[^>\n]*>", ""); t = Regex.Replace(t, @"\[([^\]]*)\]\([^)]*\)", "$1"); t = Regex.Replace(t, @"^\s*#+\s*|\*\*|`", "", RegexOptions.Multiline); t = Regex.Replace(t, @"^\s*[-*]\s+", "- ", RegexOptions.Multiline); t = Regex.Replace(t, @"\n{3,}", "\n\n").Trim(); return t.Length > 900 ? t.Substring(0, t.LastIndexOf('\n', 900) > 200 ? t.LastIndexOf('\n', 900) : 900).TrimEnd() + "\n..." : t;
    }
    public static string Tag(Version v) { return v.Build > 0 ? v.ToString(3) : v.ToString(2); }
    // Downloads and checks the new version, swaps it in under the same name, then starts it. The old file is put back if anything fails.
    public void Install() {
      if (Next == null) throw new UserError("There's no update to install."); byte[] b; try { b = Get(Base + "download/v" + Tag(Next) + "/Glovebox.exe"); } catch (WebException) { throw new UserError("The download didn't finish. Try again in a minute."); }
      string h; using (var s = SHA256.Create()) h = BitConverter.ToString(s.ComputeHash(b)).Replace("-", "").ToLowerInvariant(); if (h != sum) throw new UserError("The download didn't match what was published, so nothing was changed. Try again in a minute.");
      string fresh = Exe + ".new", old = Exe + ".old"; try { File.WriteAllBytes(fresh, b); } catch (UnauthorizedAccessException) { throw new UserError("Windows won't let Glovebox change files in this folder. Move Glovebox.exe to your Desktop or Documents, then update again."); }
      try { var a = AssemblyName.GetAssemblyName(fresh); if (a.Name != "Glovebox" || Trim(a.Version) != Next) throw new BadImageFormatException(); } catch (BadImageFormatException) { File.Delete(fresh); throw new UserError("The download isn't the version it says it is, so nothing was changed."); }
      if (File.Exists(old)) File.Delete(old); File.Move(Exe, old); try { File.Move(fresh, Exe); Start(Exe); } catch (Exception) { if (File.Exists(Exe)) File.Delete(Exe); File.Move(old, Exe); throw new UserError("The new version wouldn't start, so the old one was put back."); }
    }
    public static void Clean(string exe) { foreach (var x in new[] { ".old", ".new" }) for (int i = 0; i < 20 && File.Exists(exe + x); i++) try { File.Delete(exe + x); } catch (IOException) { Thread.Sleep(150); } catch (UnauthorizedAccessException) { Thread.Sleep(150); } }
  }
}
