using System; using System.Drawing; using System.IO; using System.Reflection; using System.Runtime.InteropServices; using System.Runtime.Versioning; using System.Threading; using System.Windows.Forms;
[assembly: AssemblyTitle("Glovebox")] [assembly: AssemblyDescription("Mod loader for The Long Drive")] [assembly: AssemblyProduct("Glovebox")] [assembly: AssemblyCompany("CubePixels420")] [assembly: AssemblyCopyright("CubePixels420, github.com/CubePixels420/Glovebox")] [assembly: AssemblyVersion("1.10.2.0")] [assembly: AssemblyFileVersion("1.10.2.0")] [assembly: TargetFramework(".NETFramework,Version=v4.7.2", FrameworkDisplayName = ".NET Framework 4.7.2")]
namespace Glovebox {
  static class Program {
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
    static readonly string Data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Glovebox");
    static Stream Res(string n) { return Assembly.GetExecutingAssembly().GetManifestResourceStream(n); }
    [STAThread] static void Main(string[] args) {
      bool updated = args.Length > 0 && args[0] == "--updated"; string me = Assembly.GetExecutingAssembly().Location;
      if (updated) for (int i = 0; i < 50; i++) { bool free; using (var t = new Mutex(false, "Glovebox.TheLongDrive", out free)) { } if (free) break; Thread.Sleep(200); } // wait for the old version to close
      Lang.Use(Settings.Load(Path.Combine(Data, "settings.ini")).Lang, Res); bool first; using (var one = new Mutex(true, "Glovebox.TheLongDrive", out first)) { if (!first) { MessageBox.Show(Lang.T("Glovebox is already open."), "Glovebox"); return; } Updater.Clean(me); Run(me, updated); }
    }
    static void Crash(Exception e) { try { Directory.CreateDirectory(Data); File.AppendAllText(Path.Combine(Data, "error.log"), DateTime.Now + "\r\n" + e + "\r\n\r\n"); } catch (Exception) { } MessageBox.Show(Lang.T("Glovebox hit a problem:") + " " + e.Message + "\n\n" + Lang.T("Details are in") + " " + Path.Combine(Data, "error.log"), "Glovebox"); }
    static void Run(string me, bool updated) {
      Application.EnableVisualStyles(); Application.SetCompatibleTextRenderingDefault(false); Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException); Application.ThreadException += (s, e) => Crash(e.Exception); AppDomain.CurrentDomain.UnhandledException += (s, e) => Crash(e.ExceptionObject as Exception ?? new Exception("Unknown error"));
      var set = Settings.Load(Path.Combine(Data, "settings.ini")); string game = null; try { game = set.GamePath != "" && File.Exists(Path.Combine(set.GamePath, "TheLongDrive.exe")) ? set.GamePath : Steam.FindGame(Steam.Root()); } catch (Exception) { }
      var stage = new Stage(Res) { Dock = DockStyle.Fill, S = set, Up = new Updater(Assembly.GetExecutingAssembly().GetName().Version, me), JustUpdated = updated, G = game == null ? null : new Garage(game, Path.Combine(Data, "old-game-loader-1.zip")), Shop = new Shop(Path.Combine(Data, "workshop.txt")), Out2 = new Outside(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "TLD")), Two = () => new Second(set.GamePath != "" && File.Exists(Path.Combine(set.GamePath, "TheLongDrive.exe")) ? set.GamePath : game, Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData)), Ideas = new Suggest(Path.Combine(Data, "suggestions.txt")) };
      using (var f = new Form { Text = "Glovebox " + Updater.Tag(Assembly.GetExecutingAssembly().GetName().Version), FormBorderStyle = FormBorderStyle.FixedSingle, MaximizeBox = false, StartPosition = FormStartPosition.CenterScreen, BackColor = Color.Black, AutoScaleMode = AutoScaleMode.None }) {
        using (var i = Res("app.ico")) f.Icon = new Icon(i); f.Controls.Add(stage);
        float dpi; using (var g = Graphics.FromHwnd(IntPtr.Zero)) dpi = g.DpiX / 96f; var wa = Screen.PrimaryScreen.WorkingArea; float k = Math.Min(dpi, Math.Min((wa.Width - 40f) / Stage.W, (wa.Height - 60f) / Stage.H)); f.ClientSize = new Size((int)(Stage.W * k), (int)(Stage.H * k));
        stage.PickFolder = () => { using (var d = new FolderBrowserDialog { Description = Lang.T("Pick the folder that has TheLongDrive.exe in it"), ShowNewFolderButton = false }) return d.ShowDialog(f) == DialogResult.OK ? d.SelectedPath : null; };
        stage.Quit = f.Close; stage.PickFiles = () => { using (var d = new OpenFileDialog { Title = Lang.T("Add mods"), Filter = Lang.T("Mods") + " (*.zip;*.dll)|*.zip;*.dll", Multiselect = true }) return d.ShowDialog(f) == DialogResult.OK ? d.FileNames : null; };
        f.HandleCreated += (s, e) => { try { int dark = 1, cap = 0x14181c, txt = 0xd8e4ea; DwmSetWindowAttribute(f.Handle, 20, ref dark, 4); DwmSetWindowAttribute(f.Handle, 35, ref cap, 4); DwmSetWindowAttribute(f.Handle, 36, ref txt, 4); } catch (Exception) { } };
        f.FormClosing += (s, e) => { if (e.CloseReason == CloseReason.UserClosing && !stage.MayClose()) e.Cancel = true; }; f.FormClosed += (s, e) => Wheel.Stop(); f.Shown += (s, e) => { stage.Focus(); stage.Begin(); }; f.Activated += (s, e) => { if (stage.S != null && f.Visible) stage.Refresh2(); }; Application.Run(f);
      }
    }
  }
}
