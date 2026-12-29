// Glovebox in-game menu: layout, item names and behaviour. Knows nothing about Unity, so it can be drawn and tested on its own.
using System; using System.Collections.Generic; using System.Linq; using System.Text; using System.Text.RegularExpressions;
namespace GloveboxMenu {
  public struct R { public float X, Y, W, H; public R(float x, float y, float w, float h) { X = x; Y = y; W = w; H = h; } public bool Has(float x, float y) { return x >= X && y >= Y && x < X + W && y < Y + H; } public float Right { get { return X + W; } } public float Bottom { get { return Y + H; } } }
  public enum Fnt { Body, Bold } public enum Al { Left, Mid, Right }
  public interface ICanvas { void Fill(R r, uint rgba); void Frame(R r, uint rgba, float w); bool Icon(int item, R r); void Text(string s, R r, Fnt f, float px, uint rgba, Al a); float Width(string s, Fnt f, float px); void Clip(R r); void Unclip(); }
  public class Item { public int Id; public string Name, Raw, Group; public bool Vehicle; public string Find; }
  public class Target { public string Name; public object Obj; public bool IsCar; public string Fuel = ""; }
  // Everything the menu can ask of the game.
  public interface IGame {
    bool InWorld { get; } string Blocked { get; } bool CanSetTime { get; } List<Item> Items();
    void Spawn(int id, int condition, uint? paint, int count);
    bool God { get; set; } bool Fly { get; set; } bool NoNeeds { get; set; } bool Freeze { get; set; } int FlySpeed { get; set; }
    void Heal(); void Time(int phase); void Sandstorm(); Target Car(); Target Looking();
    void Fuel(Target t); void Oil(Target t); void Coolant(Target t); void Repair(Target t); void Flip(Target t); void Bring(); void GoToCar(); void Delete(Target t); int SpawnedCount { get; } int DeleteSpawned(); string Store { get; set; }
  }

  public static class Names {
    static readonly Dictionary<string, string> Exact = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) {
      {"radio01","Radio"},{"radio02","Radio, second kind"},{"napellenzo01l","Sun visor, left"},{"napellenzo01r","Sun visor, right"},{"towinghook","Tow hook"},{"utanfuto","Trailer, body only"},{"utanfutofull","Trailer"},{"oilcan","Oil bottle"},{"leszivocso","Siphon hose"},{"box01","Box"},{"katana","Katana"},{"magnum","Magnum revolver"},{"sulyzo01","Dumbbell"},{"lamp01","Lamp"},{"beergib01","Broken beer bottle, piece 1"},{"beergib02","Broken beer bottle, piece 2"},{"cactigib01","Cactus piece"},{"barrel","Barrel"},{"beer","Beer"},{"gascan","Jerry can"},{"gep01","Machine"},{"cigi","Cigarettes"},{"gold","Gold"},{"bbgunammo","BB gun ammo"},{"legycsapo","Fly swatter"},{"bbgun","BB gun"},{"magazin01","Magazine"},{"gazpalack","Gas cylinder"},{"raklap","Pallet"},{"rubberwoman","Inflatable doll"},{"szifon","Soda siphon"},{"turd","Turd"},{"binoculars","Binoculars"},{"bucket","Bucket"},{"deszka01","Plank"},{"deszka02","Plank, second kind"},{"bed01","Bed"},{"kezdolevel","Starting letter"},{"trophy01","Trophy"},{"trophy02_stark","Trophy, second kind"},{"pumpkin","Pumpkin"},{"nyul","Rabbit"},{"busheadlight","Bus headlight"},{"ww2compass","Compass"},{"spraypaint01","Spray paint"},{"drotkefe01","Wire brush"},{"sponge01","Sponge"},{"portorlo","Dust cloth"},{"jizzonit","Jizzonit"},{"broom01","Broom"},{"teve01","Camel"},{"hand01","Hand"},{"leg","Leg"},{"szelveny","Ticket"},{"musicbox","Music box"},{"plate","Plate"},{"elephant","Elephant"},{"clock01","Clock"},{"barszek","Bar stool"},{"wc","Toilet"},{"ginlamp","Gin lamp"},{"crowbar","Crowbar"},{"revolverammo","Revolver ammo"},{"geppityu","Submachine gun"},{"geppityuammo","Submachine gun ammo"},{"shovel","Shovel"},{"sunglasses","Sunglasses"},{"hat","Hat"},{"railAnvil","Rail anvil"},{"buntetosapka","Dunce cap"},{"szalonna","Bacon"},{"zsemle","Bread roll"},{"kifli","Crescent roll"},{"kolbasz","Sausage"},{"linzer","Linzer cookie"},{"csoki","Chocolate"},{"szalcigi","Single cigarette"},{"fridge","Fridge"},{"bolya","Buoy"},{"szanko","Sled"},{"soccerball","Soccer ball"},{"radiator","Radiator"},{"shotgun1","Shotgun"},{"shotgun2","Shotgun, second kind"},{"shotgun3","Shotgun, third kind"},{"shotgunammo","Shotgun ammo"},{"ragdoll","Ragdoll"},{"thumbleweed","Tumbleweed"},{"pohar01","Drinking glass"},{"csonti","Skeleton"},{"munkas01","Worker"},{"randomBatFlyer","Flyer"},{"woodenChair","Wooden chair"},{"oldflashlight","Old flashlight"},{"kocsog","Jug"},{"book","Book"},{"fedlap","Cover plate"},{"jimmy","Jimmy"},{"metalDetector","Metal detector"},{"biketaska","Bike bag"},{"coffin","Coffin"},{"waterlevel","Spirit level"},{"izzokorte","Light bulb"},{"neonkorte","Neon bulb"},{"bigmirror","Big mirror"},{"tape","Tape"},{"snowball","Snowball"},{"snowwall","Snow wall"},{"easterEgg420","Easter egg"},{"konyvespolc","Bookshelf"},{"bloodCan","Blood can"},{"dieselCan","Diesel can"},{"milkCan","Milk can"},{"waterCan","Water can"},{"alcoholCan","Alcohol can"},{"mediumroundheadlight","Round headlight"} };
    static readonly Dictionary<string, string> Part = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) {
      {"fldoor","front left door"},{"frdoor","front right door"},{"rldoor","rear left door"},{"rrdoor","rear right door"},{"fbumper","front bumper"},{"rbumper","rear bumper"},{"frontbumper","front bumper"},{"rearbumper","rear bumper"},{"hood","hood"},{"innerhood","inner hood"},{"trunk","trunk lid"},{"trunkl","trunk lid, left"},{"trunkr","trunk lid, right"},{"engine","engine"},{"enginebenzin","gasoline engine"},{"enginediesel","diesel engine"},{"coolant","radiator"},{"kmh","speedometer"},{"kmh2","speedometer, second kind"},{"mph","speedometer in mph"},{"kmhspeed","speedometer"},{"kmhrpm","tachometer"},{"kmhstuff","gauges"},{"kmhbal","gauge, left"},{"kmhjobb","gauge, right"},{"rpm","tachometer"},{"tacho","tachometer"},{"temp","temperature gauge"},{"kesztyutarto","glove box"},{"glovebox","glove box"},{"fmirror","inside mirror"},{"lmirror","left mirror"},{"rmirror","right mirror"},{"leftmirror","left mirror"},{"rightmirror","right mirror"},{"frame","frame"},{"frontframe","front frame"},{"headlight","headlight"},{"headlightl","headlight, left"},{"headlightr","headlight, right"},{"lamp","headlight"},{"indicators","turn signals"},{"indicator","turn signal"},{"rearseat","rear seat"},{"seat","seat"},{"trapdoor","hatch"},{"wheelfelni","wheel rim"},{"wheeltire","tire"},{"wheelfull","wheel"},{"felni","rim"},{"rim","rim"},{"rimf","front rim"},{"rimr","rear rim"},{"tire","tire"},{"tiref","front tire"},{"tirer","rear tire"},{"tirefull","wheel"},{"tirefelnigumi","rim with tire"},{"felnigumi","rim with tire"},{"hubcap","hubcap"},{"wheel","wheel"},{"kosar","basket"},{"sunroof","sunroof"},{"radioplate","radio plate"},{"simli","sun visor"},{"skukafedel","bin lid"},{"sreardoor","rear door"},{"srooffedel","roof cover"},{"sfedel","cover"},{"utanfuto","trailer, body only"},{"utanfutofull","trailer"},{"platoajto","flatbed gate"},{"tank","fuel tank"},{"fueltank","fuel tank"},{"tank1","fuel tank, first kind"},{"tank2","fuel tank, second kind"},{"slidedoor","sliding door"},{"sidedoor","side door"},{"reardoor","rear door"},{"separator","partition"},{"gril","grille"},{"fez","dash trim"} };
    static readonly HashSet<string> Food = Set("beer szalonna zsemle kifli kolbasz linzer csoki pumpkin szifon milkCan waterCan alcoholCan"), Fluid = Set("oilcan gascan barrel bucket leszivocso gazpalack bloodCan dieselCan milkCan waterCan alcoholCan szifon kocsog ginlamp"), Weapon = Set("katana magnum bbgun bbgunammo revolverammo geppityu geppityuammo shotgun1 shotgun2 shotgun3 shotgunammo crowbar legycsapo shovel snowball"), Tool = Set("spraypaint01 drotkefe01 sponge01 portorlo jizzonit broom01 binoculars ww2compass metalDetector oldflashlight waterlevel tape crowbar shovel leszivocso towinghook railAnvil"), Home = Set("lamp01 bed01 clock01 barszek wc fridge radiator woodenChair konyvespolc bigmirror musicbox pohar01 plate coffin ginlamp izzokorte neonkorte box01 raklap");
    static HashSet<string> Set(string s) { return new HashSet<string>(s.Split(' '), StringComparer.OrdinalIgnoreCase); }
    public static readonly string[] Groups = { "All", "Favorites", "Vehicles", "Car parts", "Food and drink", "Weapons", "Tools", "Cans and fluids", "Home", "Odd stuff", "Mods" };
    static string Kind(string k) { k = k.ToLowerInvariant(); return k == "k" ? " wagon" : k == "p" ? " pickup" : k == "c" ? " C" : k == "t" ? " T" : ""; }
    static readonly Regex Veh = new Regex(@"^(car|bus|bike)(\d\d)(.*)$", RegexOptions.IgnoreCase);
    public static Item Make(int id, string raw, string prefab, bool modded) {
      var it = new Item { Id = id, Raw = raw ?? prefab ?? "" }; string n = null, g = "Odd stuff"; Match m;
      if (modded || raw == null) { n = Tidy(prefab ?? raw); g = "Mods"; }
      else if (raw == "oilCan") { n = "Oil can"; g = "Cans and fluids"; } else if (raw == "bus02Tank") { n = "Bus 2 fuel tank, second kind"; g = "Car parts"; }
      else if (Exact.TryGetValue(raw, out n)) { g = raw.StartsWith("utanfuto") ? "Vehicles" : Weapon.Contains(raw) ? "Weapons" : Food.Contains(raw) ? "Food and drink" : Tool.Contains(raw) ? "Tools" : Fluid.Contains(raw) ? "Cans and fluids" : Home.Contains(raw) ? "Home" : raw.StartsWith("napellenzo") || raw.StartsWith("radio0") || raw.EndsWith("headlight", StringComparison.OrdinalIgnoreCase) ? "Car parts" : "Odd stuff"; }
      else if ((m = Veh.Match(raw)).Success) {
        string kind = char.ToUpper(m.Groups[1].Value[0]) + m.Groups[1].Value.Substring(1).ToLower() + " " + int.Parse(m.Groups[2].Value), rest = m.Groups[3].Value, part; g = "Car parts";
        // Try the longest reading first, so "headlight" is never taken for something else.
        if (rest == "") { n = kind + ", body only"; g = "Vehicles"; }
        else if (Regex.IsMatch(rest, "^full[a-z0-9]?$", RegexOptions.IgnoreCase)) { string x = rest.Substring(4); n = kind + (x == "" ? "" : x == "2" ? ", second version" : ", version " + x.ToUpper()); g = "Vehicles"; it.Vehicle = true; }
        else if (Part.TryGetValue(rest, out part)) n = kind + " " + part;
        else { string k = rest.Substring(0, 1), r2 = rest.Substring(1), kn = Kind(k); if (kn != "") { if (r2 == "") { n = kind + kn + ", body only"; g = "Vehicles"; } else if (r2.Equals("full", StringComparison.OrdinalIgnoreCase)) { n = kind + kn; g = "Vehicles"; it.Vehicle = true; } else if (Part.TryGetValue(r2, out part)) n = kind + kn + " " + part; } if (n == null) n = kind + " " + Tidy(rest).ToLowerInvariant(); }
      }
      else if ((m = Regex.Match(raw, @"^mediumwheel01(\w+)$")).Success) { string part; g = "Car parts"; n = m.Groups[1].Value == "full" ? "Medium wheel" : "Medium wheel " + (Part.TryGetValue(m.Groups[1].Value, out part) ? part : m.Groups[1].Value); }
      else if ((m = Regex.Match(raw, @"^attachable(\d\d)$")).Success) { n = "Attachment " + int.Parse(m.Groups[1].Value); g = "Car parts"; }
      else if ((m = Regex.Match(raw, @"^crated(\d\d)$")).Success) { n = "Crate " + int.Parse(m.Groups[1].Value); g = "Home"; }
      else if ((m = Regex.Match(raw, @"^wcgib(\d\d)$")).Success) n = "Toilet piece " + int.Parse(m.Groups[1].Value);
      else if ((m = Regex.Match(raw, @"^kocsogGib(\d\d)$")).Success) n = "Jug piece " + (int.Parse(m.Groups[1].Value) + 1);
      else n = Tidy(raw);
      it.Name = n; it.Group = g; it.Find = (n + " " + raw + " " + prefab + " " + id + " " + g).ToLowerInvariant(); return it;
    }
    // Sorts "Car 2" before "Car 10".
    public static string Order(string s) { return Regex.Replace(s, @"\d+", m => m.Value.PadLeft(4, '0')).Replace(",", " ,").ToLowerInvariant(); }
    public static string Tidy(string s) { s = Regex.Replace(s ?? "", @"\(Clone\)", ""); s = Regex.Replace(s, @"[_\-]+", " "); s = Regex.Replace(s, @"(?<=[a-z])(?=[A-Z0-9])", " ").Trim(); return s == "" ? "Unnamed" : char.ToUpper(s[0]) + s.Substring(1); }
  }

  public class Menu {
    public const float W = 1120, H = 720; const uint Ink = 0xf4eedfff, Ink2 = 0xb4b8ccff, Cream = 0x20222fff, Sun = 0xf3bd4fff, Teal = 0xf3bd4fff, Rust = 0xff9a86ff, Bark = 0xf3bd4fff, Night = 0x20222ff2, Raised = 0x333850ff, Edge = 0x4a5070ff;
    public readonly IGame G; public bool Open; public int Page; public string Search = "", Group = "All"; public int Condition = 0, Count = 1; public uint? Paint; float scroll, max; List<Item> all = new List<Item>(); readonly HashSet<string> fav = new HashSet<string>(); string note; double noteEnd; string armed; double armEnd; Target car, look; public Action Closed;
    static readonly string[] Tabs = { "Items", "Vehicles", "You", "Your car", "World" }; static readonly uint[] Paints = { 0xe8e4d8ff, 0x1c1c1fff, 0x8e2b22ff, 0xd9712cff, 0xe5b53aff, 0x4f7a3aff, 0x4f8c89ff, 0x2d4f86ff, 0x6b3f78ff, 0x8a5a34ff };
    static readonly string[] Conds = { "New", "Used", "Worn", "Old", "Rusty", "Random" }; static readonly int[] CondV = { 0, 1, 2, 3, 4, -1 };
    float mx, my; bool click, alt; float wheel; double now; ICanvas c;
    public Menu(IGame g) { G = g; foreach (var f in (g.Store ?? "").Split(',')) if (f != "") fav.Add(f); }
    public void Show() { Open = true; all = G.InWorld ? G.Items() : new List<Item>(); Look(); } public void Hide() { if (!Open) return; Open = false; armed = null; if (Closed != null) Closed(); }
    void Look() { try { car = G.Car(); look = G.Looking(); } catch (Exception e) { Say(e.Message); } }
    public void Say(string s) { note = s; noteEnd = now + 3.5; }
    public string Note { get { return now < noteEnd ? note : null; } }
    // Typing goes to the search box on the two spawn pages.
    public void Key(char ch, bool back, bool esc) { if (esc) { if (Page < 2 && Search != "") { Search = ""; scroll = 0; } else Hide(); return; } if (Page > 1) return; if (back) { if (Search.Length > 0) Search = Search.Substring(0, Search.Length - 1); scroll = 0; } else if (ch >= ' ' && ch != 127 && Search.Length < 32) { Search += ch; scroll = 0; } }
    void Do(string done, Action a) { try { a(); if (done != null) Say(done); } catch (Exception e) { Say("That didn't work: " + e.Message); } Look(); }
    bool Hot(R r) { return r.Has(mx, my); }
    bool Btn(string t, R r, bool main = false, bool danger = false, bool on = true) { bool h = on && Hot(r); if (main) c.Fill(r, h ? 0xffd27aff : on ? Bark : 0xf3bd4f66); else c.Fill(r, h ? Edge : Raised); c.Text(t, r, Fnt.Bold, 16, main ? Cream : danger ? Rust : on ? Ink : 0xb4b8cc80, Al.Mid); return h && click; }
    bool Switch(R r, bool on) { c.Fill(r, on ? Sun : Edge); c.Fill(new R(on ? r.Right - r.H + 3 : r.X + 3, r.Y + 3, r.H - 6, r.H - 6), on ? Cream : Ink); return click && Hot(r); }
    int Seg(float right, float y, string[] n, int sel) { float w = 0; var ws = n.Select(s => Math.Max(44, c.Width(s, Fnt.Bold, 15) + 22)).ToArray(); w = ws.Sum(); float x = right - w; c.Fill(new R(x, y, w, 34), Raised); int res = -1; for (int i = 0; i < n.Length; i++) { var r = new R(x, y, ws[i], 34); if (i == sel) c.Fill(r, Teal); else if (Hot(r)) c.Fill(r, Edge); c.Text(n[i], r, Fnt.Bold, 15, i == sel ? Cream : Ink, Al.Mid); if (click && Hot(r)) res = i; x += ws[i]; } return res; }
    void Rule(float y) { c.Fill(new R(290, y, 768, 1.2f), 0x4a507080); }
    void Row(float y, string t, string s) { c.Text(t, new R(290, y, 500, 26), Fnt.Bold, 19, Ink, Al.Left); c.Text(s, new R(290, y + 25, 540, 22), Fnt.Body, 15, Ink2, Al.Left); Rule(y + 62); }

    public void Draw(ICanvas cv, float x, float y, bool clicked, bool altClicked, float wheelBy, double time) {
      c = cv; mx = x; my = y; click = clicked; alt = altClicked; wheel = wheelBy; now = time; if (armed != null && now > armEnd) armed = null;
      c.Fill(new R(256, 0, 836, 690), 0x252838f7);
      float tx = 290; for (int i = 0; i < Tabs.Length; i++) { bool sel = Page == i; float w = c.Width(Tabs[i], Fnt.Bold, 18); var r = new R(tx - 10, 4, w + 20, 44); c.Text(Tabs[i], new R(tx, 4, w + 4, 40), Fnt.Bold, 18, sel || Hot(r) ? Ink : Ink2, Al.Left); if (sel) c.Fill(new R(tx, 41, w, 3), Sun); if (click && Hot(r)) { Page = i; scroll = 0; Look(); click = false; } tx += w + 30; }
      string why = !G.InWorld ? "Load a world first, then open this menu." : G.Blocked;
      if (why != null) { c.Text(!G.InWorld ? "Nothing to change yet" : "You can't use this here", new R(290, 180, 700, 36), Fnt.Bold, 28, Ink, Al.Left); c.Text(why, new R(290, 222, 740, 26), Fnt.Body, 17, Ink2, Al.Left); }
      else if (Page == 0 || Page == 1) Grid(Page == 1); else if (Page == 2) You(); else if (Page == 3) Car(); else World();
      var x2 = new R(1040, 8, 34, 34); if (Hot(x2)) c.Fill(x2, Edge); c.Text("×", x2, Fnt.Bold, 26, Ink, Al.Mid); if (click && Hot(x2)) Hide();
      if (Note != null) { float w = c.Width(Note, Fnt.Bold, 16) + 44; var r = new R(674 - w / 2, 696, w, 40); c.Fill(r, Night); c.Frame(r, Edge, 1.3f); c.Text(Note, r, Fnt.Bold, 16, Ink, Al.Mid); }
    }
    IEnumerable<Item> Shown(bool vehicles) { string[] q = Search.ToLowerInvariant().Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries); return all.Where(i => (vehicles ? i.Vehicle : Group == "All" || (Group == "Favorites" ? fav.Contains(i.Raw) : i.Group == Group)) && q.All(w => i.Find.Contains(w))); }
    public List<Item> Visible(bool vehicles) { return Shown(vehicles).ToList(); }
    void Grid(bool veh) {
      c.Text(veh ? "Vehicles" : "Items", new R(290, 56, 300, 44), Fnt.Bold, 34, Ink, Al.Left);
      var box = new R(560, 60, 460, 36); c.Fill(box, Raised); c.Text(Search == "" ? (veh ? "Type to search vehicles" : "Type to search items") : Search + (((int)(now * 2)) % 2 == 0 ? "|" : ""), new R(574, 60, 430, 36), Fnt.Body, 17, Search == "" ? Ink2 : Ink, Al.Left);
      float top = 112; if (!veh) { float x = 290; foreach (var g in Names.Groups) { if (g == "Mods" && !all.Any(i => i.Group == "Mods")) continue; float w = c.Width(g, Fnt.Bold, 14) + 18; var r = new R(x, 108, w, 28); bool s = g == Group; if (s) c.Fill(r, Teal); else if (Hot(r)) c.Fill(r, Edge); c.Text(g, r, Fnt.Bold, 14, s ? Cream : Ink2, Al.Mid); if (click && Hot(r)) { Group = g; scroll = 0; } x += w + 2; } top = 146; }
      Rule(top - 3); float bot = 566; int cols = veh ? 4 : 6; float cw = 768f / cols, chh = veh ? 172 : 136; var list = Visible(veh); int rows = (list.Count + cols - 1) / cols; max = Math.Max(0, rows * chh - (bot - top)); var view = new R(286, top, 780, bot - top); if (Hot(view)) scroll -= wheel * 70; scroll = Math.Max(0, Math.Min(max, scroll));
      if (list.Count == 0) { c.Text(Group == "Favorites" && !veh && Search == "" ? "No favorites yet. Right-click any item to add it." : "Nothing matches \"" + Search + "\".", new R(290, top + 30, 740, 28), Fnt.Body, 18, Ink2, Al.Left); }
      c.Clip(view); Item over = null;
      for (int i = (int)(scroll / chh) * cols; i < list.Count; i++) { float cy = top + (i / cols) * chh - scroll; if (cy > bot) break; var it = list[i]; var r = new R(290 + (i % cols) * cw + 3, cy + 3, cw - 6, chh - 6); bool h = Hot(r) && Hot(view); if (h) { over = it; c.Fill(r, Edge); }
        float ic = veh ? 118 : 78; var ir = new R(r.X + (r.W - ic) / 2, r.Y + 5, ic, ic); if (!c.Icon(it.Id, ir)) c.Fill(new R(ir.X + ic * .3f, ir.Y + ic * .3f, ic * .4f, ic * .4f), 0xb4b8cc30);
        var ln = Two(it.Name, r.W - 8, veh ? 16 : 14); for (int j = 0; j < ln.Count; j++) c.Text(ln[j], new R(r.X + 4, r.Y + ic + 7 + j * (veh ? 19 : 17), r.W - 8, 19), Fnt.Bold, veh ? 16 : 14, Ink, Al.Mid);
        if (fav.Contains(it.Raw)) c.Fill(new R(r.Right - 14, r.Y + 5, 9, 9), Sun);
        if (h && click) Do((Count > 1 && !veh ? Count + " × " : "") + it.Name + " spawned.", () => G.Spawn(it.Id, CondV[Condition], Paint, veh ? 1 : Count)); if (h && alt) { if (!fav.Remove(it.Raw)) fav.Add(it.Raw); G.Store = string.Join(",", fav.ToArray()); } }
      c.Unclip(); if (max > 0) { float vh = bot - top, th = vh * vh / (vh + max); c.Fill(new R(1066, top + (vh - th) * scroll / max, 5, th), Edge); }
      Rule(bot + 2); c.Text("Condition", new R(290, 580, 100, 34), Fnt.Bold, 16, Ink, Al.Left); int s2 = Seg(376 + 396, 580, Conds, Condition); if (s2 >= 0) Condition = s2;
      if (!veh) { c.Text("How many", new R(838, 580, 90, 34), Fnt.Bold, 16, Ink, Al.Left); int[] cs = { 1, 5, 10 }; int s3 = Seg(1058, 580, new[] { "1", "5", "10" }, Array.IndexOf(cs, Count)); if (s3 >= 0) Count = cs[s3]; }
      c.Text("Paint", new R(290, 624, 80, 30), Fnt.Bold, 16, Ink, Al.Left); float px = 376; var nr = new R(px, 626, 92, 28); if (Paint == null) c.Fill(nr, Teal); else if (Hot(nr)) c.Fill(nr, Edge); c.Text("Original", nr, Fnt.Bold, 15, Paint == null ? Cream : Ink, Al.Mid); if (click && Hot(nr)) Paint = null; px += 100;
      foreach (var p in Paints) { var r = new R(px, 626, 28, 28); c.Fill(r, p); c.Frame(r, Paint == p ? Ink : 0x20222f88, Paint == p ? 3 : 1.2f); if (click && Hot(r)) Paint = p; px += 34; }
      c.Text(over != null ? "Item " + over.Id + (fav.Contains(over.Raw) ? ". Right-click to remove from favorites." : ". Right-click to add to favorites.") : "Things appear where you're looking.", new R(820, 626, 240, 28), Fnt.Body, 13, Ink2, Al.Right);
    }
    List<string> Two(string s, float w, float px) { var l = new List<string>(); string cur = ""; foreach (var word in s.Split(' ')) { string t = cur == "" ? word : cur + " " + word; if (c.Width(t, Fnt.Bold, px) <= w || cur == "") cur = t; else { l.Add(cur); cur = word; } } l.Add(cur); if (l.Count > 2) { l[1] = l[1] + "…"; l.RemoveRange(2, l.Count - 2); } return l; }
    void Head(string t) { c.Text(t, new R(290, 56, 600, 44), Fnt.Bold, 34, Ink, Al.Left); Rule(116); }
    void You() {
      Head("You"); Row(136, "God mode", "You can't be hurt."); if (Switch(new R(1004, 148, 54, 28), G.God)) Do(null, () => G.God = !G.God);
      Row(216, "No hunger or thirst", "Keeps food and water topped up."); if (Switch(new R(1004, 228, 54, 28), G.NoNeeds)) Do(null, () => G.NoNeeds = !G.NoNeeds);
      Row(296, "Fly", "Move with your walking keys. Space goes up, Ctrl goes down, Shift is faster."); if (Switch(new R(1004, 308, 54, 28), G.Fly)) Do(null, () => G.Fly = !G.Fly);
      Row(376, "Fly speed", "Fast is about highway speed."); int s = Seg(1058, 386, new[] { "Slow", "Normal", "Fast", "Very fast" }, G.FlySpeed); if (s >= 0) G.FlySpeed = s;
      Row(456, "Heal and feed", "Full health, food and water, once."); if (Btn("Heal me", new R(948, 466, 110, 36), true)) Do("Good as new.", G.Heal);
      Row(536, "Your last car", "Get back to it, or bring it to you."); if (Btn("Bring it here", new R(918, 546, 140, 36))) Do("Here it is.", G.Bring); if (Btn("Go to it", new R(806, 546, 102, 36))) Do("You're there.", G.GoToCar);
    }
    void Car() {
      Head("Your car"); if (car == null) { c.Text("No car nearby", new R(290, 150, 600, 32), Fnt.Bold, 26, Ink, Al.Left); c.Text("Sit in one, look at one, or stand next to one, then open this menu again.", new R(290, 188, 740, 26), Fnt.Body, 17, Ink2, Al.Left); return; }
      c.Text(car.Name, new R(500, 62, 520, 36), Fnt.Body, 18, Ink2, Al.Right); var t = car;
      Row(136, "Fuel", "Fills the tank with " + (t.Fuel == "" ? "the right fuel" : t.Fuel) + "."); if (Btn("Fill fuel", new R(938, 146, 120, 36), true)) Do("Tank's full.", () => G.Fuel(t));
      Row(216, "Oil", "Fills the engine oil."); if (Btn("Fill oil", new R(938, 226, 120, 36))) Do("Oil's full.", () => G.Oil(t));
      Row(296, "Radiator", "Fills it with water."); if (Btn("Fill radiator", new R(918, 306, 140, 36))) Do("Radiator's full.", () => G.Coolant(t));
      Row(376, "Condition", "Makes every part on the car new again."); if (Btn("Repair it all", new R(918, 386, 140, 36), true)) Do("Everything's new.", () => G.Repair(t));
      Row(456, "Upside down?", "Lifts the car and sets it on its wheels."); if (Btn("Flip upright", new R(918, 466, 140, 36))) Do("Back on its wheels.", () => G.Flip(t));
      Row(536, "Get rid of it", "Deletes the car for good."); if (Confirm("car", "Delete car", new R(888, 546, 170, 36))) Do("Car deleted.", () => { G.Delete(t); });
    }
    bool Confirm(string id, string label, R r, bool on = true) { bool a = armed == id; if (!Btn(a ? "Click again" : label, r, false, true, on)) return false; if (a) { armed = null; return true; } armed = id; armEnd = now + 3; return false; }
    void World() {
      Head("World"); bool t = G.CanSetTime; Row(136, "Time of day", t ? "Jumps the clock forward or back." : "Only the host can change the time."); int s = Seg(1058, 146, new[] { "Morning", "Noon", "Evening", "Night" }, -1); if (s >= 0) { if (t) Do("Time changed.", () => G.Time(s)); else Say("Only the host can change the time."); }
      Row(216, "Stop the clock", "Keeps the time of day where it is."); if (Switch(new R(1004, 228, 54, 28), G.Freeze)) { if (t) Do(null, () => G.Freeze = !G.Freeze); else Say("Only the host can change the time."); }
      Row(296, "Sandstorm", "Starts one right where you are."); if (Btn("Start sandstorm", new R(898, 306, 160, 36))) Do("Here it comes.", G.Sandstorm);
      Row(376, "What you're looking at", look == null ? "Look at something before you open the menu." : look.Name); if (Confirm("look", "Delete it", new R(918, 386, 140, 36), look != null) && look != null) { var l = look; Do(l.Name + " deleted.", () => G.Delete(l)); }
      int n = G.SpawnedCount; Row(456, "Clean up", n == 0 ? "Nothing you've spawned is still around." : n == 1 ? "1 thing you spawned since you started playing." : n + " things you spawned since you started playing."); if (Confirm("all", "Delete my spawns", new R(878, 466, 180, 36), n > 0) && n > 0) Do(null, () => Say(G.DeleteSpawned() + " deleted."));
    }
  }
}
