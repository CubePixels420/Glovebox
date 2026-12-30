// Suggestions go to the project's GitHub page, opened in the browser with the text already filled in. There's nothing secret in here to send them with.
// Limits: one every ten minutes, three a day, never the same one twice. GitHub has its own limits for every account on top.
using System; using System.Collections.Generic; using System.Globalization; using System.IO; using System.Linq; using System.Security.Cryptography; using System.Text; using System.Text.RegularExpressions;
namespace Glovebox {
  public class Suggest {
    public const int PerDay = 3, Wait = 10, Least = 15, Most = 500; const int Address = 1950;     // Windows cuts off longer addresses
    readonly string file; public Func<DateTime> Now = () => DateTime.UtcNow; readonly List<Tuple<DateTime, string>> sent = new List<Tuple<DateTime, string>>();
    public Suggest(string f) {
      file = f; try { if (File.Exists(f)) foreach (var l in File.ReadAllLines(f)) { var p = l.Split(' '); long t; if (p.Length == 2 && long.TryParse(p[0], NumberStyles.None, CultureInfo.InvariantCulture, out t) && t < DateTime.MaxValue.Ticks) sent.Add(Tuple.Create(new DateTime(t, DateTimeKind.Utc), p[1])); } } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
    static string Mark(string t) { using (var s = SHA256.Create()) return BitConverter.ToString(s.ComputeHash(Encoding.UTF8.GetBytes(Regex.Replace(t.ToLowerInvariant(), @"[\W_]+", "")))).Replace("-", "").Substring(0, 16); }
    // Turning the clock back doesn't help: a time that hasn't come yet counts as just now.
    IEnumerable<double> Ages() { var n = Now(); return sent.Select(x => Math.Max(0, (n - x.Item1).TotalMinutes)); }
    public int Left { get { return Math.Max(0, PerDay - Ages().Count(a => a < 1440)); } }
    public int Minutes { get { var a = Ages().ToList(); double w = 0; if (a.Count > 0) w = Wait - a.Min(); if (a.Count(x => x < 1440) >= PerDay) w = Math.Max(w, 1440 - a.Where(x => x < 1440).OrderBy(x => x).ElementAt(PerDay - 1)); return (int)Math.Ceiling(Math.Max(0, w)); } }
    // The page to open. Says what's wrong when it can't be sent.
    public string Page(string text, string version) {
      text = (text ?? "").Replace("\r", "").Trim(); if (text.Length < Least) throw new UserError("Write a little more, so it's clear what you mean.");
      int w = Minutes; if (Left == 0) throw new UserError("That's three suggestions today. You can send more tomorrow."); if (w > 0) throw new UserError("You can send the next one in " + w + (w == 1 ? " minute." : " minutes."));
      if (sent.Any(x => x.Item2 == Mark(text))) throw new UserError("You already sent that one.");
      string title = text.Split('\n')[0].Trim(); if (title.Length > 60) title = title.Substring(0, 57).Trim() + "..."; if (title.Length > 0 && char.IsHighSurrogate(title[title.Length - 1])) title = title.Substring(0, title.Length - 1);
      string u = "https://github.com/" + Updater.Repo + "/issues/new?template=suggestion.yml&title=" + Uri.EscapeDataString(title) + "&idea=" + Uri.EscapeDataString(text) + "&version=" + Uri.EscapeDataString(version);
      if (u.Length > Address) throw new UserError("That's too long to send. Make it a little shorter."); return u;
    }
    public void Sent(string text) {
      sent.Add(Tuple.Create(Now(), Mark((text ?? "").Trim()))); if (sent.Count > 50) sent.RemoveRange(0, sent.Count - 50);
      try { Directory.CreateDirectory(Path.GetDirectoryName(file)); File.WriteAllLines(file, sent.Select(x => x.Item1.Ticks.ToString(CultureInfo.InvariantCulture) + " " + x.Item2).ToArray()); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
  }
}
