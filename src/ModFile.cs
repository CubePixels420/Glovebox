// Reads what a mod's .dll says about itself: which libraries it uses and its [BepInPlugin(guid, name, version)] label.
// It only looks at the file's tables, the way the .NET standard (ECMA-335) lays them out. Nothing in the file is ever loaded or run.
using System; using System.Collections.Generic; using System.IO; using System.Text;
namespace Glovebox {
  public class ModFile {
    public readonly List<string> Uses = new List<string>(); public string Guid, Name, Version;
    readonly byte[] b; int strings, blobs; bool wideS, wideG, wideB; readonly int[] rows = new int[64], size = new int[64], start = new int[64];
    int U2(int o) { return b[o] | b[o + 1] << 8; } int I4(int o) { return b[o] | b[o + 1] << 8 | b[o + 2] << 16 | b[o + 3] << 24; }
    int Ix(int o, bool wide) { return wide ? I4(o) : U2(o); }
    string Text(int i) { int s = strings + i, e = s; while (b[e] != 0) e++; return Encoding.UTF8.GetString(b, s, e - s); }
    // How each table's rows are made up: 2 and 4 are plain numbers, s g b point into the text, id and blob heaps, tNN into a table, and the rest into one of several tables.
    static readonly string[] Rows = { "2 s g g g", "Rs s s", "4 s s Td t04 t06", "t04", "2 s b", "t06", "4 2 2 s b t08", "t08", "2 2 s", "t02 Td", "Mp s b", "2 Hc b", "Ch Ca b", "Hf b", "2 Hd b", "2 4 t02", "4 t04", "b",
      "t02 t14", "t14", "2 s Td", "t02 t17", "t17", "2 s b", "2 t06 Hs", "t02 Md Md", "s", "b", "2 Mf s t1A", "4 t04", "4 4", "4", "4 2 2 2 2 4 b s s", "4", "4 4 4", "2 2 2 2 4 b s s b" };
    static readonly Dictionary<string, int[]> Any = new Dictionary<string, int[]> { { "Td", new[] { 2, 2, 1, 27 } }, { "Hc", new[] { 2, 4, 8, 23 } }, { "Ch", new[] { 5, 6, 4, 1, 2, 8, 9, 10, 0, 14, 23, 20, 17, 26, 27, 32, 35, 38, 39, 40, 42, 44, 43 } }, { "Hf", new[] { 1, 4, 8 } }, { "Hd", new[] { 2, 2, 6, 32 } },
      { "Mp", new[] { 3, 2, 1, 26, 6, 27 } }, { "Hs", new[] { 1, 20, 23 } }, { "Md", new[] { 1, 6, 10 } }, { "Mf", new[] { 1, 4, 6 } }, { "Rs", new[] { 2, 0, 26, 35, 1 } }, { "Ca", new[] { 3, 6, 10 } } };   // bits for the kind, then the tables
    int Wide(string c) {
      if (c == "2" || c == "4") return c[0] - '0'; if (c == "s") return wideS ? 4 : 2; if (c == "g") return wideG ? 4 : 2; if (c == "b") return wideB ? 4 : 2;
      if (c[0] == 't') return rows[Convert.ToInt32(c.Substring(1), 16)] < 65536 ? 2 : 4; var a = Any[c]; int most = 0; for (int i = 1; i < a.Length; i++) most = Math.Max(most, rows[a[i]]); return most < 1 << 16 - a[0] ? 2 : 4; }
    int Cell(int table, int row, int col) { int o = start[table] + (row - 1) * size[table]; var c = Rows[table].Split(' '); for (int i = 0; i < col; i++) o += Wide(c[i]); int w = Wide(c[col]); return w == 2 ? U2(o) : I4(o); }
    public ModFile(byte[] file) {
      b = file; int pe = I4(0x3C); if (U2(0) != 0x5A4D || I4(pe) != 0x4550) throw new BadImageFormatException(); int opt = pe + 24, dirs = opt + (U2(opt) == 0x20B ? 112 : 96), sect = opt + U2(pe + 20), n = U2(pe + 6);
      Func<int, int> at = rva => { for (int i = 0; i < n; i++) { int s = sect + i * 40, va = I4(s + 12); if (rva >= va && rva < va + Math.Max(I4(s + 8), I4(s + 16))) return rva - va + I4(s + 20); } throw new BadImageFormatException(); };
      int clr = I4(dirs + 14 * 8); if (clr == 0) throw new BadImageFormatException(); int root = at(I4(at(clr) + 8)); if (I4(root) != 0x424A5342) throw new BadImageFormatException();
      int p = root + 16 + I4(root + 12), many = U2(p + 2), tabs = 0; p += 4;
      for (int i = 0; i < many; i++) { int off = root + I4(p), q = p + 8; var nm = new StringBuilder(); while (b[q] != 0) nm.Append((char)b[q++]); p += 8 + (nm.Length + 4) / 4 * 4; string h = nm.ToString(); if (h == "#~" || h == "#-") tabs = off; else if (h == "#Strings") strings = off; else if (h == "#Blob") blobs = off; }
      if (tabs == 0) throw new BadImageFormatException(); wideS = (b[tabs + 6] & 1) != 0; wideG = (b[tabs + 6] & 2) != 0; wideB = (b[tabs + 6] & 4) != 0; ulong have = BitConverter.ToUInt64(b, tabs + 8); int o = tabs + 24;
      for (int i = 0; i < 64; i++) if ((have >> i & 1) != 0) { rows[i] = I4(o); o += 4; } if ((b[tabs + 6] & 0x40) != 0) o += 4;
      for (int i = 0; i < Rows.Length; i++) { if (rows[i] == 0) continue; foreach (var c in Rows[i].Split(' ')) size[i] += Wide(c); start[i] = o; o += rows[i] * size[i]; }
      for (int r = 1; r <= rows[35]; r++) Uses.Add(Text(Cell(35, r, 6)));
      for (int r = 1; r <= rows[12]; r++) { int who = Cell(12, r, 0); if ((who & 31) != 3) continue; int ctor = Cell(12, r, 1), row = ctor >> 3; string type = null;
        if ((ctor & 7) == 3) { int parent = Cell(10, row, 0); if ((parent & 7) == 1) type = Text(Cell(1, parent >> 3, 1)); else if ((parent & 7) == 0) type = Text(Cell(2, parent >> 3, 1)); }
        else if ((ctor & 7) == 2) for (int t = rows[2]; t > 0; t--) if (Cell(2, t, 5) <= row) { type = Text(Cell(2, t, 1)); break; }
        if (type != "BepInPlugin") continue; int v = blobs + Cell(12, r, 2); Packed(ref v); v += 2; Guid = Str(ref v); Name = Str(ref v); Version = Str(ref v); return; }
    }
    int Packed(ref int o) { int x = b[o]; if (x < 0x80) { o++; return x; } if (x < 0xC0) { o += 2; return (x & 0x3F) << 8 | b[o - 1]; } o += 4; return (x & 0x1F) << 24 | b[o - 3] << 16 | b[o - 2] << 8 | b[o - 1]; }
    string Str(ref int o) { if (b[o] == 0xFF) { o++; return null; } int n = Packed(ref o); o += n; return Encoding.UTF8.GetString(b, o - n, n); }
  }
}
