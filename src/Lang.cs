using System; using System.Collections.Generic; using System.Globalization; using System.IO; using System.Linq; using System.Text; using System.Text.RegularExpressions;
namespace Glovebox {
  // The app is written in English. ru.txt (the mods' words, the same file the game uses) and ru-app.txt have an English text, a tab and the Russian one on each line.
  // %s and %d stand for anything. What isn't in there stays English. Texts are translated at the moment they're drawn.
  public static class Lang {
    static readonly Dictionary<string, string> exact = new Dictionary<string, string>(), seen = new Dictionary<string, string>(); static readonly List<Tuple<Regex, string>> forms = new List<Tuple<Regex, string>>(); static bool on, read;
    static readonly Regex End = new Regex(@"(?<=[.!?])\s+");
    // 0: the computer's own language, 1: English, 2: Russian
    public static void Use(int pick, Func<string, Stream> res) {
      on = pick == 2 || pick == 0 && CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ru"; if (!on || read) return; read = true;
      foreach (var n in new[] { "ru-app.txt", "ru.txt" }) try { using (var s = res(n)) if (s != null) using (var r = new StreamReader(s, Encoding.UTF8)) { string l; while ((l = r.ReadLine()) != null) Line(l); } } catch (IOException) { }
    }
    static void Line(string l) {
      int i = l.IndexOf('\t'); if (i < 1 || l[0] == '#') return; string a = l.Substring(0, i).Replace("\\n", "\n"), b = l.Substring(i + 1).TrimEnd().Replace("\\n", "\n");
      if (a.Contains("%s") || a.Contains("%d")) { forms.Add(Tuple.Create(new Regex("^" + Regex.Escape(a).Replace("%s", "(.+?)").Replace("%d", "(-?[0-9]+)") + "$", RegexOptions.Singleline), b)); return; }
      if (!exact.ContainsKey(a)) exact[a] = b; string[] x = End.Split(a), y = End.Split(b); if (x.Length > 1 && x.Length == y.Length) for (int k = 0; k < x.Length; k++) if (!exact.ContainsKey(x[k])) exact[x[k]] = y[k];
    }
    public static string T(string s) {
      if (!on || string.IsNullOrEmpty(s)) return s; string o; if (exact.TryGetValue(s, out o) || seen.TryGetValue(s, out o)) return o;
      if (s.Length < 2 || s.Length > 6000) return s; if (seen.Count > 800) seen.Clear(); o = Work(s); seen[s] = o; return o;
    }
    static string Work(string s) {
      foreach (var f in forms) { var m = f.Item1.Match(s); if (!m.Success) continue; string o = f.Item2; int from = 0; for (int i = 1; i < m.Groups.Count; i++) { int a = o.IndexOf("%s", from, StringComparison.Ordinal), b = o.IndexOf("%d", from, StringComparison.Ordinal), at = a < 0 ? b : b < 0 ? a : Math.Min(a, b); if (at < 0) break; string t = T(m.Groups[i].Value); o = o.Substring(0, at) + t + o.Substring(at + 2); from = at + t.Length; } return o; }
      if (s.Contains("\n")) return string.Join("\n", s.Split('\n').Select(T).ToArray());
      var p = End.Split(s); if (p.Length < 2) return s; var q = p.Select(T).ToArray(); int done = 0; for (int i = 0; i < p.Length; i++) if (p[i] != q[i]) done++; return done * 2 >= p.Length ? string.Join(" ", q) : s;
    }
  }
}
