// Force feedback for steering wheels. The game's engine can't do it, and it takes a wheel for itself when it starts. So Glovebox takes the
// wheel before the game does, tells the game where it stands, and pushes it the way the game says. Both only over this computer's own
// 127.0.0.1, nothing goes out.
using System; using System.Collections.Generic; using System.Globalization; using System.Linq; using System.Net; using System.Net.Sockets; using System.Runtime.InteropServices; using System.Text; using System.Threading;
namespace Glovebox {
  public static class Wheel {
    public const int Port = 47921; public static string Name = "", Problem = ""; static Thread run; static volatile bool stop; static readonly object gate = new object(); static readonly AutoResetEvent ready = new AutoResetEvent(false);
    public static bool On { get { return run != null && run.IsAlive && Name != ""; } }

    // Takes the first steering wheel there is. False when there's none or somebody else has it.
    public static bool Start(IntPtr window) {
      lock (gate) { if (On) return true; Stop(); stop = false; Name = Problem = ""; run = new Thread(() => { try { Loop(window); } catch (Exception e) { Problem = e.Message; } finally { Name = ""; ready.Set(); } }) { IsBackground = true, Name = "Wheel", Priority = ThreadPriority.AboveNormal }; run.SetApartmentState(ApartmentState.STA); ready.Reset(); run.Start(); ready.WaitOne(5000); return On; }
    }
    public static void Stop() { stop = true; var r = run; if (r != null && r.IsAlive) r.Join(1500); run = null; Name = ""; }

    static void Loop(IntPtr window) {
      IDirectInput8 di; var iid = new Guid("BF798031-483A-4DA2-AA99-5D64ED369700"); Check(DirectInput8Create(GetModuleHandle(null), 0x0800, ref iid, out di, IntPtr.Zero), "DirectInput");
      var found = new List<DeviceInstance>(); EnumDevice each = (ref DeviceInstance d, IntPtr x) => { found.Add(d); return 1; }; Check(di.EnumDevices(4, each, IntPtr.Zero, 0x101), "EnumDevices"); GC.KeepAlive(each);
      // A steering wheel says so itself. If one doesn't, its name does.
      var pick = found.Where(d => (d.DevType & 0xff) == 0x16 || Named(d.ProductName)).ToList(); if (pick.Count == 0) { Problem = "none"; return; }
      IDevice8 dev; var g = pick[0].Instance; Check(di.CreateDevice(ref g, out dev, IntPtr.Zero), "CreateDevice"); Effects fx = null; Socket s = null;
      try {
        Setup(dev, window); int hr = dev.Acquire(); if (hr < 0) { Problem = "taken"; return; }
        fx = new Effects(dev); s = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp) { Blocking = false }; s.Bind(new IPEndPoint(IPAddress.Loopback, Port)); Quiet(s);
        Name = pick[0].ProductName.Trim(); ready.Set(); var st = new JoyState(); var buf = new byte[512]; EndPoint from = new IPEndPoint(IPAddress.Loopback, 0), game = null; long heard = 0, sent = 0; string last = "";
        while (!stop) {
          long now = Now(); try { while (s.Available > 0) { int n = s.ReceiveFrom(buf, ref from); if (!IPAddress.IsLoopback(((IPEndPoint)from).Address)) continue; var f = Force.Read(Encoding.ASCII.GetString(buf, 0, n)); if (f == null) continue; game = from; from = new IPEndPoint(IPAddress.Loopback, 0); heard = now; fx.Set(f); } } catch (SocketException) { }
          if (heard != 0 && now - heard > 400) { heard = 0; fx.Set(new Force { Spring = 1500, Damper = 1000 }); }       // the game is gone or stands still: let go
          dev.Poll(); hr = dev.GetDeviceState(Marshal.SizeOf(typeof(JoyState)), ref st); if (hr == unchecked((int)0x8007001E) || hr == unchecked((int)0x8007000C)) { if (dev.Acquire() >= 0) fx.Again(); Thread.Sleep(50); continue; }
          if (hr < 0) { Problem = "gone"; return; }
          if (game != null) { string t = Say(Name, st); if (t != last || now - sent > 100) { last = t; sent = now; var b = Encoding.ASCII.GetBytes(t); try { s.SendTo(b, game); } catch (SocketException) { } } }
          Thread.Sleep(4);
        }
      } finally { Name = ""; if (s != null) s.Close(); if (fx != null) fx.Free(); try { dev.SendForceFeedbackCommand(1); } catch (Exception) { } dev.Unacquire(); Marshal.ReleaseComObject(dev); Marshal.ReleaseComObject(di); }
    }
    static long Now() { return System.Diagnostics.Stopwatch.GetTimestamp() * 1000 / System.Diagnostics.Stopwatch.Frequency; }
    // Or Windows reports the game's closed port as an error on ours.
    static void Quiet(Socket s) { try { s.IOControl(unchecked((int)0x9800000C), new byte[4], null); } catch (Exception) { } }
    public static bool Named(string n) { n = (n ?? "").ToLowerInvariant(); return new[] { "g920", "g923", "g29", "g27", "g25", "driving force", "racing wheel", "steering", "t300", "t150", "t248", "tmx", "fanatec", "moza" }.Any(n.Contains); }
    public static string Say(string name, JoyState s) {
      uint b = 0; for (int i = 0; i < 32; i++) if ((s.Buttons[i] & 0x80) != 0) b |= 1u << i; int pov = (int)s.Pov[0]; var clean = new string(name.Select(c => c < 32 || c > 126 || c == '|' ? '_' : c).ToArray());
      return "GBW1|" + clean + "|" + string.Join(" ", new[] { s.X, s.Y, s.Z, s.Rx, s.Ry, s.Rz, s.Slider0, s.Slider1 }) + "|" + (pov < 0 || pov > 36000 ? -1 : pov / 100) + "|" + b.ToString("x");
    }

    static void Setup(IDevice8 dev, IntPtr window) {
      Check(dev.SetCooperativeLevel(window, 0x1 | 0x8), "SetCooperativeLevel");      // for us alone, also when the game is in front
      var o = new ObjectFormat[44]; var guids = new[] { "A36D02E0", "A36D02E1", "A36D02E2", "A36D02F4", "A36D02F5", "A36D02E3", "A36D02E4", "A36D02E4" }.Select(x => new Guid(x + "-C9F3-11CF-BFC7-444553540000")).ToList(); var pov = new Guid("A36D02F2-C9F3-11CF-BFC7-444553540000");
      IntPtr mem = Marshal.AllocHGlobal(16 * 9); for (int i = 0; i < 9; i++) Marshal.Copy((i < 8 ? guids[i] : pov).ToByteArray(), 0, IntPtr.Add(mem, 16 * i), 16);
      for (int i = 0; i < 8; i++) o[i] = new ObjectFormat { Guid = IntPtr.Add(mem, 16 * i), Offset = (uint)(4 * i), Type = 0x80FFFF03, Flags = 0x100 };
      for (int i = 0; i < 4; i++) o[8 + i] = new ObjectFormat { Guid = IntPtr.Add(mem, 16 * 8), Offset = (uint)(32 + 4 * i), Type = 0x80FFFF10 };
      for (int i = 0; i < 32; i++) o[12 + i] = new ObjectFormat { Offset = (uint)(48 + i), Type = 0x80FFFF0C };
      int size = Marshal.SizeOf(typeof(ObjectFormat)); IntPtr list = Marshal.AllocHGlobal(size * o.Length); for (int i = 0; i < o.Length; i++) Marshal.StructureToPtr(o[i], IntPtr.Add(list, size * i), false);
      try { var f = new DataFormat { Size = (uint)Marshal.SizeOf(typeof(DataFormat)), ObjSize = (uint)size, Flags = 1, DataSize = (uint)Marshal.SizeOf(typeof(JoyState)), Count = (uint)o.Length, Objects = list }; Check(dev.SetDataFormat(ref f), "SetDataFormat"); } finally { Marshal.FreeHGlobal(list); Marshal.FreeHGlobal(mem); }
      var r = new PropRange { Size = 24, HeaderSize = 16, Min = -32767, Max = 32767 }; dev.SetRange((IntPtr)4, ref r); var c = new PropDword { Size = 20, HeaderSize = 16, Data = 0 }; dev.SetDword((IntPtr)9, ref c); var gain = new PropDword { Size = 20, HeaderSize = 16, Data = 10000 }; dev.SetDword((IntPtr)7, ref gain);      // the spring is ours, not the driver's
    }
    static void Check(int hr, string what) { if (hr < 0) throw new Exception(what + " 0x" + hr.ToString("X8")); }

    // What the game wants: how hard it pushes to the right (-10000 to 10000), how hard it goes back to the middle, how stiff it is, and a shaking.
    public class Force {
      public int Push, Spring, Damper, Shake, Hz = 30;
      public static Force Read(string t) { var p = t.Split(' '); int a, b, c, d, e; var ci = CultureInfo.InvariantCulture; if (p.Length != 6 || p[0] != "GBW1" || !int.TryParse(p[1], NumberStyles.AllowLeadingSign, ci, out a) || !int.TryParse(p[2], NumberStyles.None, ci, out b) || !int.TryParse(p[3], NumberStyles.None, ci, out c) || !int.TryParse(p[4], NumberStyles.None, ci, out d) || !int.TryParse(p[5], NumberStyles.None, ci, out e)) return null;
        return new Force { Push = Math.Max(-10000, Math.Min(10000, a)), Spring = Math.Min(10000, b), Damper = Math.Min(10000, c), Shake = Math.Min(10000, d), Hz = Math.Max(1, Math.Min(200, e)) }; }
    }
    // One effect of each kind, running all the time. Only its numbers change. A wheel that can't do one of them does the others.
    class Effects {
      readonly Dictionary<string, IEffect> all = new Dictionary<string, IEffect>(); readonly Dictionary<string, int[]> was = new Dictionary<string, int[]>(); readonly IDevice8 dev;
      public Effects(IDevice8 d) { dev = d; dev.SendForceFeedbackCommand(1); dev.SendForceFeedbackCommand(0x10); Make("push", "13541C20", new[] { 0 }); Make("spring", "13541C27", Cond(1500)); Make("damper", "13541C28", Cond(1000)); Make("shake", "13541C23", new[] { 0, 0, 0, 33000 }); if (all.Count == 0) throw new Exception("No effects"); }
      static int[] Cond(int k) { return new[] { 0, k, k, 10000, 10000, 0 }; }
      void Make(string n, string id, int[] p) { var g = new Guid(id + "-8E33-11D0-9AD0-00A0C9A06E35"); using (var e = new Packed(p)) { IEffect x; if (dev.CreateEffect(ref g, ref e.E, out x, IntPtr.Zero) < 0 || x == null) return; all[n] = x; was[n] = p; x.Start(1, 0); } }
      void Put(string n, int[] p) { IEffect x; if (!all.TryGetValue(n, out x) || was[n].SequenceEqual(p)) return; was[n] = p; using (var e = new Packed(p)) { int hr = x.SetParameters(ref e.E, 0x100); if (hr < 0 && dev.Acquire() >= 0) Again(); } }
      public void Set(Force f) { Put("push", new[] { f.Push }); Put("spring", Cond(f.Spring)); Put("damper", Cond(f.Damper)); Put("shake", new[] { f.Shake, 0, 0, 1000000 / f.Hz }); }
      public void Again() { dev.SendForceFeedbackCommand(0x10); foreach (var x in all.Values) x.Start(1, 0); }
      public void Free() { foreach (var x in all.Values) try { x.Stop(); x.Unload(); Marshal.ReleaseComObject(x); } catch (Exception) { } all.Clear(); }
    }
    // An effect on the one axis a wheel has, with its numbers behind it in plain memory.
    class Packed : IDisposable { public Effect E; readonly IntPtr m;
      public Packed(int[] p) { m = Marshal.AllocHGlobal(8 + 4 * p.Length); Marshal.WriteInt32(m, 0); Marshal.WriteInt32(m, 4, 0); Marshal.Copy(p, 0, IntPtr.Add(m, 8), p.Length); E = new Effect { Size = (uint)Marshal.SizeOf(typeof(Effect)), Flags = 0x12, Duration = 0xFFFFFFFF, Gain = 10000, Trigger = 0xFFFFFFFF, AxisCount = 1, Axes = m, Direction = IntPtr.Add(m, 4), ParamSize = (uint)(4 * p.Length), Params = IntPtr.Add(m, 8) }; }
      public void Dispose() { Marshal.FreeHGlobal(m); } }

    // ---- Windows' DirectInput, as much of it as this needs. The order of the functions is what counts ----
    [DllImport("dinput8.dll")] static extern int DirectInput8Create(IntPtr module, uint version, ref Guid iid, out IDirectInput8 di, IntPtr outer);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string n);
    delegate int EnumDevice(ref DeviceInstance d, IntPtr x);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct DeviceInstance { public uint Size; public Guid Instance, Product; public uint DevType; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string InstanceName; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string ProductName; public Guid Driver; public ushort UsagePage, Usage; }
    [StructLayout(LayoutKind.Sequential)] public struct JoyState { public int X, Y, Z, Rx, Ry, Rz, Slider0, Slider1; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 4)] public uint[] Pov; [MarshalAs(UnmanagedType.ByValArray, SizeConst = 32)] public byte[] Buttons; }
    [StructLayout(LayoutKind.Sequential)] struct ObjectFormat { public IntPtr Guid; public uint Offset, Type, Flags; }
    [StructLayout(LayoutKind.Sequential)] struct DataFormat { public uint Size, ObjSize, Flags, DataSize, Count; public IntPtr Objects; }
    [StructLayout(LayoutKind.Sequential)] struct PropRange { public uint Size, HeaderSize, Obj, How; public int Min, Max; }
    [StructLayout(LayoutKind.Sequential)] struct PropDword { public uint Size, HeaderSize, Obj, How, Data; }
    [StructLayout(LayoutKind.Sequential)] struct Effect { public uint Size, Flags, Duration, SamplePeriod, Gain, Trigger, TriggerRepeat, AxisCount; public IntPtr Axes, Direction, Envelope; public uint ParamSize; public IntPtr Params; public uint StartDelay; }
    [ComImport, Guid("BF798031-483A-4DA2-AA99-5D64ED369700"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IDirectInput8 {
      [PreserveSig] int CreateDevice(ref Guid g, out IDevice8 d, IntPtr outer); [PreserveSig] int EnumDevices(uint type, EnumDevice cb, IntPtr x, uint flags); }
    [ComImport, Guid("54D41081-DC15-4833-A41B-748F73A38179"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IDevice8 {
      [PreserveSig] int GetCapabilities(IntPtr c); [PreserveSig] int EnumObjects(IntPtr cb, IntPtr x, uint f); [PreserveSig] int GetProperty(IntPtr p, IntPtr h); [PreserveSig] int SetProperty(IntPtr p, IntPtr h); [PreserveSig] int Acquire(); [PreserveSig] int Unacquire(); [PreserveSig] int GetDeviceState(int size, ref JoyState s);
      [PreserveSig] int GetDeviceData(uint a, IntPtr b, IntPtr c, uint d); [PreserveSig] int SetDataFormat(ref DataFormat f); [PreserveSig] int SetEventNotification(IntPtr e); [PreserveSig] int SetCooperativeLevel(IntPtr w, uint f); [PreserveSig] int GetObjectInfo(IntPtr a, uint b, uint c); [PreserveSig] int GetDeviceInfo(IntPtr a); [PreserveSig] int RunControlPanel(IntPtr a, uint b); [PreserveSig] int Initialize(IntPtr a, uint b, IntPtr c);
      [PreserveSig] int CreateEffect(ref Guid g, ref Effect e, out IEffect x, IntPtr outer); [PreserveSig] int EnumEffects(IntPtr a, IntPtr b, uint c); [PreserveSig] int GetEffectInfo(IntPtr a, IntPtr b); [PreserveSig] int GetForceFeedbackState(out uint s); [PreserveSig] int SendForceFeedbackCommand(uint c); [PreserveSig] int EnumCreatedEffectObjects(IntPtr a, IntPtr b, uint c); [PreserveSig] int Escape(IntPtr a); [PreserveSig] int Poll(); }
    static void SetRange(this IDevice8 d, IntPtr p, ref PropRange r) { var m = Marshal.AllocHGlobal(24); try { Marshal.StructureToPtr(r, m, false); d.SetProperty(p, m); } finally { Marshal.FreeHGlobal(m); } }
    static void SetDword(this IDevice8 d, IntPtr p, ref PropDword r) { var m = Marshal.AllocHGlobal(20); try { Marshal.StructureToPtr(r, m, false); d.SetProperty(p, m); } finally { Marshal.FreeHGlobal(m); } }
    [ComImport, Guid("E7E1F7C0-88D2-11D0-9AD0-00A0C9A06E35"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IEffect {
      [PreserveSig] int Initialize(IntPtr a, uint b, ref Guid c); [PreserveSig] int GetEffectGuid(out Guid g); [PreserveSig] int GetParameters(IntPtr e, uint f); [PreserveSig] int SetParameters(ref Effect e, uint f); [PreserveSig] int Start(uint n, uint f); [PreserveSig] int Stop(); [PreserveSig] int GetEffectStatus(out uint s); [PreserveSig] int Download(); [PreserveSig] int Unload(); }
  }
}
