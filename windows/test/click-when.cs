// For click-when-test.js: the watching part of helper.cs, with a picture in memory for a screen, and a pretend mouse. Nothing here touches the real ones.
//   without arguments: checks. With PIPE PID: a pretend computer that is asked over a real pipe. On its screen is a game: a click makes it red, then it turns green, and the
//   click on green is measured.
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing; using System.IO; using System.IO.Pipes; using System.Linq; using System.Runtime.InteropServices; using System.Security.AccessControl; using System.Security.Principal; using System.Threading;
using Dict = System.Collections.Generic.Dictionary<string, object>;

class Paper {                                          // a picture in memory. left, top: where its corner is, as for a second screen on the left
  [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
  [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc, byte[] i, uint use, out IntPtr bits, IntPtr file, uint at);
  [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
  [DllImport("gdi32.dll")] static extern bool SetViewportOrgEx(IntPtr dc, int x, int y, IntPtr old);
  public readonly IntPtr dc, bits; readonly int w, left, top;
  public Paper(int w, int h, int left, int top) {
    this.w = w; this.left = left; this.top = top; var i = new byte[44]; BitConverter.GetBytes(40).CopyTo(i, 0); BitConverter.GetBytes(w).CopyTo(i, 4); BitConverter.GetBytes(-h).CopyTo(i, 8); i[12] = 1; i[14] = 32;
    dc = CreateCompatibleDC(IntPtr.Zero); SelectObject(dc, CreateDIBSection(dc, i, 0, out bits, IntPtr.Zero, 0)); SetViewportOrgEx(dc, -left, -top, IntPtr.Zero);
  }
  public void Dot(int x, int y, int rgb) { Marshal.WriteInt32(bits, ((y - top) * w + x - left) * 4, rgb); }
  public void Fill(int rgb, Rectangle r) { var row = Enumerable.Repeat(rgb, r.Width).ToArray(); for (int y = r.Top; y < r.Bottom; y++) Marshal.Copy(row, 0, new IntPtr(bits.ToInt64() + ((y - top) * w + r.X - left) * 4L), r.Width); }
}

static class Test {
  static int bad; static void Check(string name, bool good, object what) { Console.WriteLine((good ? "ok    " : "FAIL  ") + name + (good ? "" : "\n        " + what)); if (!good) bad++; }
  const int RED = 0xCE2636, GREEN = 0x4BDB6A, BLUE = 0x2B87D1;   // about those of the reaction test on Human Benchmark
  static int Main(string[] a) { if (a.Length > 1) { Serve(a[0], int.Parse(a[1])); return 0; } Checks(); return bad > 0 ? 1 : 0; }

  static void Checks() {
    var names = new Dictionary<int, string> { { RED, "red" }, { GREEN, "green" }, { BLUE, "blue" }, { 0xFF8800, "orange" }, { 0xFFD91E, "yellow" }, { 0x8E44CC, "purple" }, { 0xFF5FA8, "pink" }, { 0xFFFFFF, "white" }, { 0x101010, "black" }, { 0x808080, "grey" }, { 0x0F7B0F, "green" }, { 0xC42B1C, "red" }, { 0x0067C0, "blue" } };
    foreach (var n in names) Check("the name of #" + n.Key.ToString("X6") + " is " + n.Value, Spot.Colour(n.Key) == n.Value, Spot.Colour(n.Key));

    // Each dot of the picture has a colour of its own, which says where it is. So one that is read at the wrong place can't go unnoticed
    var main = new Rectangle(0, 0, 1920, 1200); var paper = new Paper(1920, 1200, 0, 0); for (int y = 0; y < 1200; y++) for (int x = 0; x < 1920; x++) paper.Dot(x, y, y << 12 | x);
    foreach (var k in new[] { 1.0, 1.25, 1.5, 2.0 }) {
      var d = Spot.Dots(960, 600, k, main); using (var p = new Spot.Piece(paper.dc, d)) { var c = p.Look(); Check("at " + k * 100 + " %, it reads the 24 dots around the place", c.Length == 24 && c.Select((v, i) => v == (d[i].Y << 12 | d[i].X)).All(v => v), string.Join(" ", c.Take(4))); }
      Check("  and they are " + 40 * k + " x " + 24 * k + " pixels wide", d.Max(p => p.X) - d.Min(p => p.X) == 40 * k && Math.Abs(d.Max(p => p.Y) - d.Min(p => p.Y) - 24 * k) < 2, d.Max(p => p.X) - d.Min(p => p.X));
    }
    var edge = Spot.Dots(1919, 1, 1.25, main); using (var p = new Spot.Piece(paper.dc, edge)) { var c = p.Look(); Check("at the edge, no dot is outside of the screen", edge.All(q => main.Contains(q)) && c.Select((v, i) => v == (edge[i].Y << 12 | edge[i].X)).All(v => v), string.Join(" ", edge)); }
    var second = new Rectangle(-1280, -200, 1280, 1024); var left = new Paper(1280, 1024, -1280, -200); for (int y = 0; y < 1024; y++) for (int x = 0; x < 1280; x++) left.Dot(x - 1280, y - 200, y << 12 | x);
    var there = Spot.Dots(-700, -150, 1, second); using (var p = new Spot.Piece(left.dc, there)) { var c = p.Look(); Check("a second screen to the left and higher up has negative positions", c.Select((v, i) => v == (there[i].Y + 200 << 12 | there[i].X + 1280)).All(v => v), string.Join(" ", c.Take(4))); }

    var whole = new int[24]; Func<int, int, int, int[]> mix = (n, one, other) => Enumerable.Range(0, 24).Select(i => i < n ? one : other).ToArray();
    Check("11 dots of 24 are enough, 10 aren't", Spot.Fits(whole, mix(11, GREEN, 0xFFFFFF), "green") && !Spot.Fits(whole, mix(10, GREEN, 0xFFFFFF), "green"), ""); Check("another colour isn't", !Spot.Fits(whole, mix(24, RED, 0), "green"), "");
    Check("a change is a change of any colour, but not a slight one", Spot.Fits(mix(24, RED, 0), mix(24, GREEN, 0), "change") && Spot.Fits(mix(24, 0x202020, 0), mix(24, 0x202060, 0), "change") && !Spot.Fits(mix(24, 0x202020, 0), mix(24, 0x404040, 0), "change"), "");

    // The waiting: with colours that change after a while
    var known = new Names.Read { h = new IntPtr(7), of = "Game|https://a.b|1.2", words = "Click when it is green", at = 1000 }; Func<int, string, int, string> recent = (h, of, now) => Names.Recent(known, new IntPtr(h), of, now);
    Check("the words that were read ahead count for the same window and page", recent(7, known.of, 1300) == known.words, recent(7, known.of, 1300)); Check("but not for another window, title, page or dialog, and not for long", recent(8, known.of, 1300) == null && recent(7, "Delete?|https://a.b|1.2", 1300) == null && recent(7, "Game|https://a.b|1.3", 1300) == null && recent(7, known.of, 1800) == null && Names.Recent(null, known.h, known.of, 1300) == null, "");
    int looks; double saw; Func<int, int, Func<int[]>> turns = (after, to) => { var t0 = Stopwatch.StartNew(); return () => mix(24, t0.ElapsedMilliseconds < after ? RED : to, 0); }; Func<string> no = () => ""; Stopwatch t;
    t = Stopwatch.StartNew(); string r = Spot.Watch(turns(150, GREEN), no, "green", 3000, t, out looks, out saw); Check("it sees that it is green: after " + Math.Round(saw - 150, 1) + " ms", r == "seen" && saw >= 149 && saw < 200, r + saw);
    t = Stopwatch.StartNew(); r = Spot.Watch(turns(100, BLUE), no, "change", 3000, t, out looks, out saw); Check("or that it has changed", r == "seen" && saw >= 99 && saw < 160, r + saw);
    t = Stopwatch.StartNew(); r = Spot.Watch(turns(0, GREEN), no, "green", 3000, t, out looks, out saw); Check("what is green already counts at once", r == "seen" && looks == 1, r + looks);
    t = Stopwatch.StartNew(); r = Spot.Watch(turns(9999, GREEN), no, "green", 200, t, out looks, out saw); Check("its time limit ends it", r == "late" && t.ElapsedMilliseconds < 300, r + t.ElapsedMilliseconds);
    t = Stopwatch.StartNew(); r = Spot.Watch(turns(9999, GREEN), () => t.ElapsedMilliseconds > 100 ? "stop" : "", "green", 3000, t, out looks, out saw); Check("a stop ends it, after " + (t.ElapsedMilliseconds - 100) + " ms", r == "stop" && t.ElapsedMilliseconds < 200, r + t.ElapsedMilliseconds);
    r = Spot.Watch(() => null, no, "green", 3000, t, out looks, out saw); Check("and so does a screen that can't be seen", r == "dark", r);

    var at = new Point(500, 400); Func<int, int, int, bool, string> hand = (x, y, after, held) => Spot.Hand(at, new Point(x, y), Point.Empty, true, after, held);
    Check("the pointer on its place is no reason to end", hand(500, 400, -20, false) == "" && hand(502, 401, 200, false) == "", ""); Check("your mouse is", hand(503, 402, 0, false) == "user", hand(503, 402, 0, false)); Check("and your keyboard", hand(500, 400, 400, false) == "user" && hand(500, 400, 0, true) == "user", "");
    Check("the corner is the stop", hand(1, 2, 0, false) == "corner" && hand(3, 1, 0, false) == "user", hand(1, 2, 0, false)); Check("also on a second screen", Spot.Hand(at, new Point(-1279, -199), second.Location, true, 0, false) == "corner", ""); Check("without sharing, only the pointer and a key that is held down count", Spot.Hand(at, at, Point.Empty, false, 9999, false) == "" && Spot.Hand(at, at, Point.Empty, false, 0, true) == "user" && Spot.Hand(at, new Point(900, 400), Point.Empty, false, 0, false) == "user", "");

    using (var p = new Spot.Piece(paper.dc, Spot.Dots(960, 600, 1.25, main))) { t = Stopwatch.StartNew(); for (int i = 0; i < 20000; i++) Spot.Fits(whole, p.Look(), "green"); Console.WriteLine("measured: copying the piece and comparing it takes " + Math.Round(t.Elapsed.TotalMilliseconds / 20, 1) + " microseconds, from a picture in memory. From the real screen, copying takes longer"); }
  }

  // ---- the pretend computer
  static readonly Paper screen = new Paper(1920, 1200, 0, 0); static readonly Rectangle GAME = new Rectangle(400, 300, 1000, 600); static readonly Stopwatch clock = Stopwatch.StartNew();
  static int x = 50, y = 700, colour = BLUE, wait = 300, front = 42, slow, game, asked, ahead, fresh; static bool paying; static uint input = (uint)Environment.TickCount - 60000; static bool held; static string name = "Game"; static double green; static readonly List<object> times = new List<object>(), did = new List<object>();
  static void Paint(int c) { colour = c; if (c == GREEN) green = clock.Elapsed.TotalMilliseconds; screen.Fill(c, GAME); }
  static void Later(int ms, Action what) { int mine = game; new Thread(delegate() { Thread.Sleep(ms); if (mine == game) what(); }) { IsBackground = true }.Start(); }   // not in the next game any more
  static void Yours(int nx, int ny) { x = nx; y = ny; input = (uint)Environment.TickCount; }
  static Dict Window() { return new Dict { { "app", "Google Chrome" }, { "pid", front }, { "title", "Human Benchmark" }, { "id", 7 }, { "at", new[] { 0, 0, 1920, 1200 } }, { "min", false } }; }
  static object At(string how) { if (slow > 0) Thread.Sleep(slow); if (how != "recent") fresh++; return new Dict { { "recent", how == "recent" }, { "chain", new[] { new Dict { { "role", "AXButton" }, { "name", name } } } }, { "pid", front }, { "window", "Human Benchmark" }, { "words", how != "recent" && paying ? "Checkout | Total due $240" : "The sale begins soon" } }; }
  static object Do(Dict q) {
    switch (Program.S(q, "do")) {
      case "screen": return new Dict { { "w", 1920 }, { "h", 1200 } }; case "front": case "under": return Window(); case "windows": return new Dict { { "windows", new[] { Window() } } };
      case "state": return State(); case "look": return new Dict { { "id", "look-1" }, { "look", Enumerable.Repeat(100, 2432).ToArray() } }; case "picture": return new Dict { { "data", "AAAA" } };
      case "names": return ((System.Collections.IEnumerable)q["args"]).Cast<object>().First().ToString() == "at" ? At("") : new Dict { { "role", "AXWebArea" }, { "name", "" }, { "window", "Human Benchmark" }, { "x", 5 }, { "y", 5 } };
      case "move": x = Program.I(q, "x"); y = Program.I(q, "y"); Own(); return new Dict();
      case "button":
        x = Program.I(q, "x"); y = Program.I(q, "y"); Own(); if (!Program.B(q, "down")) return new Dict(); did.Add(x + "," + y + (colour == GREEN ? " green" : colour == RED ? " red" : " blue"));
        if (colour == GREEN) { times.Add(Math.Round(clock.Elapsed.TotalMilliseconds - green, 1)); Paint(BLUE); } else if (colour == BLUE) { Paint(RED); Later(wait, delegate { Paint(GREEN); }); } return new Dict();
      case "game": {                                    // for the test: how it begins, and what happens after a while
        game++; wait = q.ContainsKey("wait") ? Program.I(q, "wait") : 300; front = 42; slow = 0; held = false; name = "Game"; paying = false; times.Clear(); did.Clear(); x = 50; y = 700; input = (uint)Environment.TickCount - 60000; Paint(Program.S(q, "begin") == "red" ? RED : BLUE); if (q.ContainsKey("green")) Later(Program.I(q, "green"), delegate { Paint(GREEN); });
        string what = Program.S(q, "what"), file = Program.S(q, "file"); if (what != "") Later(Program.I(q, "after"), delegate {
          switch (what) { case "corner": Yours(0, 0); break; case "mouse": Yours(x + 40, y); break; case "key": Yours(x, y); break; case "held": held = true; break; case "file": File.AppendAllText(file, "x\n"); break; case "front": front = 99; break; case "slow": slow = 700; break; case "name": name = "Delete"; break; case "pay": name = "Continue"; paying = true; break; case "next": name = "Continue"; break; case "other": name = "Click!"; paying = true; break; } }); return new Dict(); }
      case "did": return new Dict { { "did", did.ToArray() }, { "times", times.ToArray() }, { "asked", asked }, { "ahead", ahead }, { "fresh", fresh } };
      default: return Names.Error("the pretend computer doesn't know " + Program.S(q, "do"));
    }
  }
  static void Own() { Hands.LastOwn = input = (uint)Environment.TickCount; }
  static Dict State() { asked++; return new Dict { { "x", x }, { "y", y }, { "idle", (double)unchecked((uint)Environment.TickCount - input) / 1000 }, { "held", held ? new[] { 17 } : new int[0] } }; }
  static void Serve(string pipe, int pid) {
    Spot.Screen = delegate { return screen.dc; }; Spot.State = State; Spot.At = delegate(int px, int py, string how) { return At(how); }; Spot.Ahead = delegate { ahead++; }; Spot.Window = delegate { return new IntPtr(front); }; Spot.Owner = delegate(IntPtr h) { return h.ToInt32(); }; Program.Else = Do; Paint(BLUE);
    var only = new PipeSecurity(); only.AddAccessRule(new PipeAccessRule(WindowsIdentity.GetCurrent().User, PipeAccessRights.FullControl, AccessControlType.Allow));
    for (int i = 0; i < 4; i++) new Thread(delegate() { Program.Serve(pipe, only); }) { IsBackground = true }.Start(); try { Process.GetProcessById(pid).WaitForExit(); } catch { }
  }
}
