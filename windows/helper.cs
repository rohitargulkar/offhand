// Offhand's hands and eyes on Windows: mouse, keys, windows, the names of buttons, pictures, and the words in them.
// It stays while Offhand runs and answers one question per line, both in JSON, over a pipe that only this user can open:
//   helper.exe PIPE_NAME [PID]     ends when the pipe closes, or when the process PID (the launcher) is gone
// windows/compile.js builds it with the compiler that every Windows has (C# 5, .NET Framework), so nothing needs installing.
// All positions are real pixels of the screen. The answers about buttons have the same form as those of lib/elements.swift on the Mac.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.IO.Pipes;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Automation;
using Dict = System.Collections.Generic.Dictionary<string, object>;

static class Native {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx, dy; public int data; public uint flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort vk, scan; public uint flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Explicit)] public struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
  [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public UNION u; }
  [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint size, time; }
  [StructLayout(LayoutKind.Sequential)] public struct CURSORINFO { public int size, flags; public IntPtr cursor; public POINT at; }
  [StructLayout(LayoutKind.Sequential)] public struct ICONINFO { public bool icon; public int x, y; public IntPtr mask, color; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr c);
  [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint n, INPUT[] i, int size);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO i);
  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
  [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetLastActivePopup(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint f);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint f);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtr")] public static extern IntPtr GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT v, int size);
  [DllImport("user32.dll")] public static extern bool GetCursorInfo(ref CURSORINFO c);
  [DllImport("user32.dll")] public static extern bool GetIconInfo(IntPtr h, out ICONINFO i);
  [DllImport("user32.dll")] public static extern bool DrawIconEx(IntPtr dc, int x, int y, IntPtr icon, int w, int h, int step, IntPtr brush, int flags);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr h);
  [DllImport("user32.dll", SetLastError = true)] public static extern bool OpenClipboard(IntPtr h);
  [DllImport("user32.dll")] public static extern bool CloseClipboard();
  [DllImport("user32.dll")] public static extern bool EmptyClipboard();
  [DllImport("user32.dll")] public static extern uint EnumClipboardFormats(uint f);
  [DllImport("user32.dll")] public static extern IntPtr GetClipboardData(uint f);
  [DllImport("user32.dll")] public static extern IntPtr SetClipboardData(uint f, IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetClipboardOwner();
  [DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern uint RegisterClipboardFormat(string s);
  [DllImport("kernel32.dll")] public static extern IntPtr GlobalAlloc(uint f, UIntPtr n);
  [DllImport("kernel32.dll")] public static extern IntPtr GlobalLock(IntPtr h);
  [DllImport("kernel32.dll")] public static extern bool GlobalUnlock(IntPtr h);
  [DllImport("kernel32.dll")] public static extern UIntPtr GlobalSize(IntPtr h);
  [DllImport("kernel32.dll")] public static extern IntPtr GlobalFree(IntPtr h);
}

// ---------------------------------------------------------------- windows

class Win {
  public IntPtr h; public string app, title; public int pid; public Rectangle at; public bool min;
  static readonly Dictionary<int, KeyValuePair<DateTime, string>> names = new Dictionary<int, KeyValuePair<DateTime, string>>();
  static readonly Dictionary<string, string> CALLED = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) {
    { "explorer", "File Explorer" }, { "WindowsTerminal", "Windows Terminal" }, { "powershell", "PowerShell" }, { "pwsh", "PowerShell" }, { "cmd", "Command Prompt" }, { "conhost", "Command Prompt" },
    { "msedge", "Microsoft Edge" }, { "chrome", "Google Chrome" }, { "firefox", "Firefox" }, { "SystemSettings", "Settings" }, { "Notepad", "Notepad" }, { "CalculatorApp", "Calculator" }, { "olk", "Outlook" },
    { "WINWORD", "Word" }, { "EXCEL", "Excel" }, { "POWERPNT", "PowerPoint" }, { "Code", "Visual Studio Code" }, { "mspaint", "Paint" }, { "Taskmgr", "Task Manager" } };
  public static string Text(IntPtr h) { var s = new StringBuilder(600); Native.GetWindowText(h, s, 600); return s.ToString(); }
  public static string Class(IntPtr h) { var s = new StringBuilder(260); Native.GetClassName(h, s, 260); return s.ToString(); }
  public static int Pid(IntPtr h) { uint p; Native.GetWindowThreadProcessId(h, out p); return (int)p; }
  // What a person would call the program: "Google Chrome", not "chrome".
  public static string Name(int pid) {
    KeyValuePair<DateTime, string> known; DateTime began = DateTime.MinValue; string name = "";
    try {
      using (var p = Process.GetProcessById(pid)) {
        try { began = p.StartTime; } catch { }
        if (names.TryGetValue(pid, out known) && known.Key == began) return known.Value;
        if (!CALLED.TryGetValue(p.ProcessName, out name)) {
          name = "";
          try { var v = p.MainModule.FileVersionInfo; name = (v.FileDescription ?? "").Trim(); if (name == "" || name.Length > 40) name = (v.ProductName ?? "").Trim(); } catch { }
          if (name == "" || name.Length > 60) name = p.ProcessName;
          name = Regex.Replace(name, @"\.exe$", "", RegexOptions.IgnoreCase);
        }
      }
    } catch { return "unknown"; }
    names[pid] = new KeyValuePair<DateTime, string>(began, name); return name;
  }
  static bool Cloaked(IntPtr h) { int v; return Native.DwmGetWindowAttribute(h, 14, out v, 4) == 0 && v != 0; }   // a Store app that sleeps, or a window on another desktop
  public static Rectangle Frame(IntPtr h) {   // without the invisible border for resizing
    Native.RECT r; if (Native.DwmGetWindowAttribute(h, 9, out r, 16) != 0) Native.GetWindowRect(h, out r);
    return Rectangle.FromLTRB(r.L, r.T, r.R, r.B);
  }
  public static Win Of(IntPtr h) {
    var w = new Win { h = h, pid = Pid(h), title = Text(h), at = Frame(h), min = Native.IsIconic(h) }; w.app = Name(w.pid);
    if (Class(h) == "ApplicationFrameWindow") {   // the frame of a Store app belongs to somebody else: the app itself is inside
      Native.EnumChildWindows(h, delegate(IntPtr c, IntPtr l) { int p = Pid(c); if (p == w.pid) return true; w.pid = p; w.app = Name(p); return false; }, IntPtr.Zero);
      if (w.app == "Application Frame Host" && w.title != "") w.app = w.title;
    }
    return w;
  }
  // The normal windows, the frontmost first. all: also the small helpers that other programs draw on top, and the taskbar.
  public static List<Win> List(bool all) {
    var out_ = new List<Win>(); IntPtr front = Native.GetForegroundWindow();
    Native.EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!Native.IsWindowVisible(h) || Cloaked(h)) return true;
      long ex = Native.GetWindowLong(h, -20).ToInt64(); string c = Class(h);
      bool shell = c == "Progman" || c == "WorkerW" || c == "Shell_TrayWnd" || c == "Shell_SecondaryTrayWnd", through = (ex & 0x20) != 0;
      if (through) return true;
      var r = Frame(h); bool tool = (ex & 0x80) != 0 && (ex & 0x40000) == 0;
      if (!all && h != front && (shell || tool || Text(h) == "" && Native.GetWindow(h, 4) == IntPtr.Zero)) return true;
      if (!Native.IsIconic(h) && (r.Width < 2 || r.Height < 2)) return true;
      out_.Add(Of(h)); return true;
    }, IntPtr.Zero);
    if (!all) { int i = out_.FindIndex(w => w.h == front); if (i > 0) { var f = out_[i]; out_.RemoveAt(i); out_.Insert(0, f); } }   // something may float above the one in use
    return out_;
  }
  public Dict Say() { return new Dict { { "app", app }, { "pid", pid }, { "title", title }, { "id", h.ToInt64() }, { "at", new[] { at.X, at.Y, at.Width, at.Height } }, { "min", min } }; }
  public static bool Front(IntPtr h) {
    if (Native.IsIconic(h)) Native.ShowWindow(h, 9);
    var box = Native.GetLastActivePopup(h); if (box != IntPtr.Zero && Native.IsWindowVisible(box)) h = box;   // a question in front of it: the window behind takes no input until that is answered
    for (int i = 0; i < 4; i++) {
      if (Native.GetForegroundWindow() == h) return true;
      uint a, me = Native.GetCurrentThreadId(), other = Native.GetWindowThreadProcessId(Native.GetForegroundWindow(), out a);
      if (i > 0) Hands.Key(0xE8, true, true);            // Windows only lets a program do this that has just had some input. This key means nothing
      bool tied = other != 0 && other != me && Native.AttachThreadInput(me, other, true);
      Native.BringWindowToTop(h); Native.SetForegroundWindow(h);
      if (tied) Native.AttachThreadInput(me, other, false);
      for (int k = 0; k < 10 && Native.GetForegroundWindow() != h; k++) Thread.Sleep(15);
    }
    return Native.GetForegroundWindow() == h;
  }
}

// ---------------------------------------------------------------- mouse and keyboard

static class Hands {
  public static uint LastOwn;                          // when this program has sent something, by the clock of GetLastInputInfo
  static void Send(params Native.INPUT[] all) {
    if (Native.SendInput((uint)all.Length, all, Marshal.SizeOf(typeof(Native.INPUT))) != all.Length) throw new Exception("Windows refused it. The window in front may belong to an administrator, and Offhand can't use those.");
    LastOwn = (uint)Environment.TickCount;
  }
  static Native.INPUT Mouse(uint flags, int x, int y, int data) {
    int l = Native.GetSystemMetrics(76), t = Native.GetSystemMetrics(77), w = Native.GetSystemMetrics(78), h = Native.GetSystemMetrics(79);
    var i = new Native.INPUT { type = 0 };
    i.u.mi = new Native.MOUSEINPUT { dx = (int)(((x - l) * 65536L + w / 2) / w), dy = (int)(((y - t) * 65536L + h / 2) / h), data = data, flags = flags | 0x8000 | 0x4000 | 0x0001 };
    return i;
  }
  public static void Move(int x, int y) { Send(Mouse(0, x, y, 0)); }
  public static void Button(string which, bool down, int x, int y) {
    uint f = which == "right" ? (down ? 0x8u : 0x10u) : which == "middle" ? (down ? 0x20u : 0x40u) : (down ? 0x2u : 0x4u);
    Send(Mouse(f, x, y, 0));
  }
  public static void Wheel(int dx, int dy) {
    if (dy != 0) { var i = new Native.INPUT { type = 0 }; i.u.mi = new Native.MOUSEINPUT { data = dy, flags = 0x800 }; Send(i); }
    if (dx != 0) { var i = new Native.INPUT { type = 0 }; i.u.mi = new Native.MOUSEINPUT { data = dx, flags = 0x1000 }; Send(i); }
  }
  static readonly HashSet<int> FAR = new HashSet<int> { 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2D, 0x2E, 0x5B, 0x5C, 0x5D, 0xA3, 0xA5 };   // the keys that a keyboard has twice
  static Native.INPUT KeyOf(int vk, bool down) {
    var i = new Native.INPUT { type = 1 };
    i.u.ki = new Native.KEYBDINPUT { vk = (ushort)vk, scan = (ushort)Native.MapVirtualKey((uint)vk, 0), flags = (down ? 0u : 2u) | (FAR.Contains(vk) ? 1u : 0u) };
    return i;
  }
  public static void Key(int vk, bool down, bool both) { if (both) Send(KeyOf(vk, true), KeyOf(vk, false)); else Send(KeyOf(vk, down)); }
  public static void Type(string s) {
    var all = new List<Native.INPUT>();
    foreach (char c in s) {
      if (c == '\r') continue;
      if (c == '\n') { all.Add(KeyOf(0x0D, true)); all.Add(KeyOf(0x0D, false)); continue; }
      foreach (uint up in new uint[] { 0, 2 }) { var i = new Native.INPUT { type = 1 }; i.u.ki = new Native.KEYBDINPUT { vk = 0, scan = c, flags = 4 | up }; all.Add(i); }
    }
    if (all.Count > 0) Send(all.ToArray());
  }
  public static Dict State() {
    var l = new Native.LASTINPUTINFO { size = 8 }; Native.GetLastInputInfo(ref l); Native.POINT p; Native.GetCursorPos(out p);
    var held = new[] { 0x10, 0x11, 0x12, 0x5B, 0x5C }.Where(k => (Native.GetAsyncKeyState(k) & 0x8000) != 0).ToArray();
    return new Dict { { "x", p.X }, { "y", p.Y }, { "idle", (double)unchecked((uint)Environment.TickCount - l.time) / 1000 }, { "held", held } };
  }
}

// Hold Esc for half a second: everything stops, whatever the AI is doing just then.
static class Esc {
  public static volatile string StopFile = "";
  public static void Watch() {
    int since = 0;
    for (;; Thread.Sleep(25)) {
      if ((Native.GetAsyncKeyState(0x1B) & 0x8000) == 0) { since = 0; continue; }
      if (since == 0) { since = Environment.TickCount | 1; continue; }
      if (unchecked(Environment.TickCount - since) < 500 || StopFile == "") continue;
      try { if (!File.Exists(StopFile)) File.WriteAllText(StopFile, "Esc held down"); } catch { }
    }
  }
}

// ---------------------------------------------------------------- pictures

static class Eyes {
  static readonly Dictionary<string, Bitmap> kept = new Dictionary<string, Bitmap>(); static readonly Queue<string> order = new Queue<string>(); static int n;
  public static Rectangle Main { get { return new Rectangle(0, 0, Native.GetSystemMetrics(0), Native.GetSystemMetrics(1)); } }
  static Bitmap Take(Rectangle r, bool pointer) {
    var b = new Bitmap(r.Width, r.Height, PixelFormat.Format32bppRgb);
    using (var g = Graphics.FromImage(b)) {
      g.CopyFromScreen(r.Location, Point.Empty, r.Size, CopyPixelOperation.SourceCopy);
      if (pointer) {
        var c = new Native.CURSORINFO { size = Marshal.SizeOf(typeof(Native.CURSORINFO)) }; Native.ICONINFO i;
        if (Native.GetCursorInfo(ref c) && (c.flags & 1) != 0 && Native.GetIconInfo(c.cursor, out i)) {
          IntPtr dc = g.GetHdc(); Native.DrawIconEx(dc, c.at.X - i.x - r.X, c.at.Y - i.y - r.Y, c.cursor, 0, 0, 0, IntPtr.Zero, 3); g.ReleaseHdc(dc);
          if (i.mask != IntPtr.Zero) Native.DeleteObject(i.mask); if (i.color != IntPtr.Zero) Native.DeleteObject(i.color);
        }
      }
    }
    return b;
  }
  static Bitmap Small(Bitmap b, int w, int h, bool fine) {
    if (b.Width == w && b.Height == h) return b;
    var s = new Bitmap(w, h, PixelFormat.Format24bppRgb);
    using (var g = Graphics.FromImage(s)) using (var a = new ImageAttributes()) {
      g.InterpolationMode = fine ? InterpolationMode.HighQualityBicubic : InterpolationMode.HighQualityBilinear; g.PixelOffsetMode = PixelOffsetMode.HighQuality; a.SetWrapMode(WrapMode.TileFlipXY);
      g.DrawImage(b, new Rectangle(0, 0, w, h), 0, 0, b.Width, b.Height, GraphicsUnit.Pixel, a);
    }
    return s;
  }
  static byte[] Bytes(Bitmap b, PixelFormat f, out int stride) {
    var d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, f); stride = d.Stride;
    try { var a = new byte[d.Stride * b.Height]; Marshal.Copy(d.Scan0, a, 0, a.Length); return a; } finally { b.UnlockBits(d); }
  }
  static int[] Look(Bitmap b) {                        // 64 x 40 squares in grey, without the two rows at the top: as greys() in lib/mac-mcp.js
    const int W = 64, H = 40; int stride; var a = Bytes(b, PixelFormat.Format32bppRgb, out stride); var out_ = new int[W * (H - 2)];
    for (int y = 2; y < H; y++) for (int x = 0; x < W; x++) {
      int x0 = x * b.Width / W, x1 = Math.Max(x0 + 1, (x + 1) * b.Width / W), y0 = y * b.Height / H, y1 = Math.Max(y0 + 1, (y + 1) * b.Height / H); long sum = 0, k = 0;
      for (int v = y0; v < y1; v += 2) for (int u = x0; u < x1; u += 2) { int i = v * stride + u * 4; sum += a[i] * 114 + a[i + 1] * 587 + a[i + 2] * 299; k += 1000; }
      out_[(y - 2) * W + x] = (int)(sum / k);
    }
    return out_;
  }
  static string Jpeg(Bitmap b, long quality) {
    using (var m = new MemoryStream()) using (var p = new EncoderParameters(1)) {
      p.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);
      b.Save(m, ImageCodecInfo.GetImageEncoders().First(c => c.MimeType == "image/jpeg"), p); return Convert.ToBase64String(m.ToArray());
    }
  }
  public static Dict Glance(bool pointer) {            // looks, and keeps the picture for a moment under a name
    var b = Take(Main, pointer); string id = "look-" + (++n); kept[id] = b; order.Enqueue(id);
    while (order.Count > 4) { var old = order.Dequeue(); kept[old].Dispose(); kept.Remove(old); }
    return new Dict { { "id", id }, { "look", Look(b) } };
  }
  static Bitmap Get(string id) { Bitmap b; if (!kept.TryGetValue(id, out b)) throw new Exception("that picture is gone"); return b; }
  public static Dict Picture(string id, int[] region, int w, int h) {
    Bitmap b = region == null ? Get(id) : Take(new Rectangle(region[0], region[1], region[2], region[3]), false), s = Small(b, w, h, true);
    try { return new Dict { { "data", Jpeg(s, 75) } }; } finally { if (s != b) s.Dispose(); if (region != null) b.Dispose(); }
  }
  public static int[] Colour(int x, int y) { using (var b = Take(new Rectangle(x, y, 1, 1), false)) { var c = b.GetPixel(0, 0); return new[] { (int)c.R, c.G, c.B }; } }

  static Windows.Media.Ocr.OcrEngine reader; static bool tried;
  // By hand, and not with AsTask() and AsBuffer(): the compiler that comes with Windows can't match those with the parts of Windows itself.
  static T Wait<T>(Windows.Foundation.IAsyncOperation<T> o) {
    for (int i = 0; o.Status == Windows.Foundation.AsyncStatus.Started; i++) { if (i > 4000) { o.Cancel(); throw new Exception("reading took too long"); } Thread.Sleep(2); }
    if (o.Status != Windows.Foundation.AsyncStatus.Completed) throw new Exception("the words can't be read"); return o.GetResults();
  }
  static Windows.Storage.Streams.IBuffer Buffer(byte[] a) { using (var w = new Windows.Storage.Streams.DataWriter()) { w.WriteBytes(a); return w.DetachBuffer(); } }
  public static Dict Words(string id, int way) {       // Windows reads the words itself, on this computer. way 1: colours turned round, 2: twice the size
    if (!tried) { tried = true; reader = Windows.Media.Ocr.OcrEngine.TryCreateFromUserProfileLanguages(); }
    if (reader == null) return new Dict { { "error", "no language" } };
    Bitmap b = Get(id), use = b; double k = 1; int most = (int)Windows.Media.Ocr.OcrEngine.MaxImageDimension;
    if (way == 2) k = Math.Min(2, (double)most / Math.Max(b.Width, b.Height)); else if (Math.Max(b.Width, b.Height) > most) k = (double)most / Math.Max(b.Width, b.Height);
    if (Math.Abs(k - 1) > 0.01) use = Small(b, (int)(b.Width * k), (int)(b.Height * k), true);
    try {
      int stride; var a = Bytes(use, PixelFormat.Format32bppRgb, out stride);
      for (int i = 0; i < a.Length; i++) if (i % 4 == 3) a[i] = 255; else if (way == 1) a[i] = (byte)(255 - a[i]);
      using (var soft = Windows.Graphics.Imaging.SoftwareBitmap.CreateCopyFromBuffer(Buffer(a), Windows.Graphics.Imaging.BitmapPixelFormat.Bgra8, use.Width, use.Height)) {
        var lines = new List<object>();
        foreach (var l in Wait(reader.RecognizeAsync(soft)).Lines) {
          double x0 = 1e9, y0 = 1e9, x1 = 0, y1 = 0;
          foreach (var w in l.Words) { var r = w.BoundingRect; x0 = Math.Min(x0, r.X); y0 = Math.Min(y0, r.Y); x1 = Math.Max(x1, r.X + r.Width); y1 = Math.Max(y1, r.Y + r.Height); }
          lines.Add(new Dict { { "text", l.Text }, { "x", x0 / k }, { "y", y0 / k }, { "w", (x1 - x0) / k }, { "h", (y1 - y0) / k } });
        }
        return new Dict { { "lines", lines } };
      }
    } finally { if (use != b) use.Dispose(); }
  }
}

// ---------------------------------------------------------------- the clipboard is only lent
// The text is put there as a promise: Windows asks for it at the moment when an app pastes. So it is known when the app has taken it, and what the user had
// copied is back right after that. The history of the clipboard is told to leave it alone.

class Lender : System.Windows.Forms.NativeWindow {
  static Lender me; static readonly AutoResetEvent done = new AutoResetEvent(false); static Action job; static System.Windows.Forms.Control ui;
  static string text; static volatile bool taken; static uint number; static Dictionary<uint, byte[]> saved;
  public static void Start() {
    var ready = new ManualResetEvent(false);
    var t = new Thread(delegate() {
      ui = new System.Windows.Forms.Control(); var h = ui.Handle; me = new Lender(); me.CreateHandle(new System.Windows.Forms.CreateParams { Parent = new IntPtr(-3) });
      ready.Set(); System.Windows.Forms.Application.Run();
    });
    t.SetApartmentState(ApartmentState.STA); t.IsBackground = true; t.Start(); ready.WaitOne();
  }
  static bool Open() { for (int i = 0; i < 40; i++) { if (Native.OpenClipboard(me.Handle)) return true; Thread.Sleep(10); } return false; }
  static IntPtr Memory(byte[] b) { IntPtr h = Native.GlobalAlloc(2, new UIntPtr((uint)Math.Max(1, b.Length))), p = Native.GlobalLock(h); Marshal.Copy(b, 0, p, b.Length); Native.GlobalUnlock(h); return h; }
  static byte[] Copy(uint f) {
    IntPtr h = Native.GetClipboardData(f); if (h == IntPtr.Zero) return null; int n = (int)Native.GlobalSize(h).ToUInt32(); if (n <= 0 || n > 200000000) return null;
    IntPtr p = Native.GlobalLock(h); if (p == IntPtr.Zero) return null; var b = new byte[n]; Marshal.Copy(p, b, 0, n); Native.GlobalUnlock(h); return b;
  }
  protected override void WndProc(ref System.Windows.Forms.Message m) {
    if (m.Msg == 0x305 && text != null) {             // WM_RENDERFORMAT: an app wants it now
      if ((uint)m.WParam.ToInt64() == 13) { Native.SetClipboardData(13, Memory(Encoding.Unicode.GetBytes(text + "\0"))); taken = true; }
      return;
    }
    base.WndProc(ref m);
  }
  public static string Lend(string s) {
    return (string)ui.Invoke(new Func<string>(delegate() {
      if (!Open()) return "busy";
      try {
        saved = new Dictionary<uint, byte[]>();
        for (uint f = Native.EnumClipboardFormats(0); f != 0; f = Native.EnumClipboardFormats(f)) {
          if (f == 2 || f == 3 || f == 9 || f == 14 || f >= 0x80 && f <= 0x8E || f >= 0x300 && f <= 0x3FF) continue;   // these aren't plain memory. A picture is there as CF_DIB as well
          var b = Copy(f); if (b != null) saved[f] = b;
        }
        text = s; taken = false; Native.EmptyClipboard();
        foreach (var no in new[] { "ExcludeClipboardContentFromMonitorProcessing", "CanIncludeInClipboardHistory", "CanUploadToCloudClipboard" }) Native.SetClipboardData(Native.RegisterClipboardFormat(no), Memory(new byte[4]));
        Native.SetClipboardData(13, IntPtr.Zero);
      } finally { Native.CloseClipboard(); }
      number = Native.GetClipboardSequenceNumber(); return "ready";
    }));
  }
  public static bool Ours() { return text != null && Native.GetClipboardOwner() == me.Handle; }
  public static string Back(int wait) {                // gives the clipboard back, once the text has been taken or the time is over
    for (int i = 0; i < wait / 10 && !taken && Ours(); i++) Thread.Sleep(10);
    if (taken) Thread.Sleep(60);                       // some apps ask twice
    return (string)ui.Invoke(new Func<string>(delegate() {
      bool ours = Ours(), was = taken; text = null;
      if (!ours) return was ? "taken" : "replaced";    // what the user has copied meanwhile stays
      if (Open()) try { Native.EmptyClipboard(); foreach (var f in saved) { var h = Memory(f.Value); if (Native.SetClipboardData(f.Key, h) == IntPtr.Zero) Native.GlobalFree(h); } } finally { Native.CloseClipboard(); }
      saved = null; return was ? "taken" : "untouched";
    }));
  }
}

// ---------------------------------------------------------------- the names of buttons (UI Automation)

static class Names {
  static readonly AutomationProperty[] WANTED = { AutomationElement.NameProperty, AutomationElement.ControlTypeProperty, AutomationElement.BoundingRectangleProperty, AutomationElement.IsEnabledProperty, AutomationElement.IsPasswordProperty,
    AutomationElement.IsOffscreenProperty, AutomationElement.HelpTextProperty, AutomationElement.IsKeyboardFocusableProperty, AutomationElement.IsValuePatternAvailableProperty, AutomationElement.IsTogglePatternAvailableProperty, AutomationElement.ClassNameProperty };
  static CacheRequest Ask(bool tree) {
    var c = new CacheRequest { AutomationElementMode = AutomationElementMode.Full, TreeScope = tree ? TreeScope.Element | TreeScope.Children : TreeScope.Element }; foreach (var p in WANTED) c.Add(p); return c;
  }
  static string Clean(string s) { return Regex.Replace(s ?? "", @"[\s\uFFFC\u200B\u200E\u200F]+", " ").Trim(); }
  static string Cut(string s, int n) { return s.Length > n ? s.Substring(0, n) : s; }
  static string Name(AutomationElement e) { try { return Cut(Clean(e.Cached.Name), 200); } catch { return ""; } }
  static string Value(AutomationElement e) { object p; try { return e.TryGetCurrentPattern(ValuePattern.Pattern, out p) ? ((ValuePattern)p).Current.Value ?? "" : ""; } catch { return ""; } }
  static string Written(AutomationElement e) { var v = Value(e); object t; if (v == "") try { if (e.TryGetCurrentPattern(TextPattern.Pattern, out t)) v = ((TextPattern)t).DocumentRange.GetText(200000); } catch { } return v ?? ""; }   // a large text often has no "value"
  static bool IsPage(AutomationElement e) { if (e.Cached.ControlType != ControlType.Document) return false; var c = e.Cached.ClassName ?? ""; return !Regex.IsMatch(c, "RichEdit|Scintilla|_WwG|Edit", RegexOptions.IgnoreCase); }
  // The names of the kinds are those of the Mac, because all the rules in lib/mac-mcp.js go by them.
  static string Role(AutomationElement e) {
    var t = e.Cached.ControlType;
    if (t == ControlType.Button) return (bool)e.GetCachedPropertyValue(AutomationElement.IsTogglePatternAvailableProperty) ? "AXSwitch" : "AXButton"; if (t == ControlType.CheckBox) return "AXCheckBox"; if (t == ControlType.RadioButton) return "AXRadioButton"; if (t == ControlType.Hyperlink) return "AXLink";
    if (t == ControlType.MenuItem) return "AXMenuItem"; if (t == ControlType.TabItem) return "AXTab"; if (t == ControlType.SplitButton) return "AXMenuButton"; if (t == ControlType.Edit) return "AXTextField";
    if (t == ControlType.ComboBox) return (bool)e.GetCachedPropertyValue(AutomationElement.IsValuePatternAvailableProperty) && e.Cached.IsKeyboardFocusable && Editable(e) ? "AXComboBox" : "AXPopUpButton";
    if (t == ControlType.ListItem || t == ControlType.TreeItem || t == ControlType.DataItem) return "AXRow"; if (t == ControlType.Document) return IsPage(e) ? "AXWebArea" : "AXTextArea";
    if (t == ControlType.Text) return "AXStaticText"; if (t == ControlType.Image) return "AXImage"; if (t == ControlType.Window) return "AXWindow"; if (t == ControlType.Slider) return "AXSlider"; if (t == ControlType.Header || t == ControlType.HeaderItem) return "AXHeading";
    return "AXGroup";
  }
  static bool Editable(AutomationElement e) { object p; try { return e.TryGetCurrentPattern(ValuePattern.Pattern, out p) && !((ValuePattern)p).Current.IsReadOnly; } catch { return false; } }
  static bool Field(string r) { return r == "AXTextField" || r == "AXTextArea" || r == "AXComboBox"; }
  static bool Press(string r) { return Regex.IsMatch(r, "^AX(Button|Switch|CheckBox|RadioButton|MenuItem|MenuButton|PopUpButton|Link|Tab|Row)$"); }
  static bool Seen(System.Windows.Rect r) { return !r.IsEmpty && r.Width > 0 && r.Height > 0 && !double.IsInfinity(r.X); }

  // The window that belongs to this program and is in use, then menus and lists that it has opened.
  static List<IntPtr> Of(int pid) { return Win.List(true).Where(w => w.pid == pid && !w.min).Select(w => w.h).ToList(); }
  static IntPtr Main(int pid) {
    var f = Native.GetForegroundWindow(); if (f != IntPtr.Zero && Win.Of(f).pid == pid) return f;
    var w = Win.List(false).FirstOrDefault(x => x.pid == pid && !x.min); return w == null ? IntPtr.Zero : w.h;
  }
  static AutomationElement From(IntPtr h) { using (Ask(false).Activate()) return AutomationElement.FromHandle(h); }
  static List<AutomationElement> Children(AutomationElement e) {
    try { using (Ask(false).Activate()) return e.FindAll(TreeScope.Children, Condition.TrueCondition).Cast<AutomationElement>().ToList(); } catch { return new List<AutomationElement>(); }
  }
  static List<AutomationElement> All(IntPtr h, bool pagesToo) {
    using (Ask(false).Activate()) try { return AutomationElement.FromHandle(h).FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.IsControlElementProperty, true)).Cast<AutomationElement>().ToList(); } catch { return new List<AutomationElement>(); }
  }
  static Dict Say(AutomationElement e, string role, string name) {
    var r = e.Cached.BoundingRectangle; var d = new Dict { { "role", role }, { "name", name }, { "x", r.X + r.Width / 2 }, { "y", r.Y + r.Height / 2 }, { "w", r.Width }, { "h", r.Height }, { "enabled", e.Cached.IsEnabled } };
    if (e.Cached.IsPassword) d["secure"] = true;
    else if (Field(role) || role == "AXPopUpButton") { var v = Clean(Value(e)); if (v != "" && v != name) d["value"] = Cut(v, 60); }
    else if (role == "AXCheckBox" || role == "AXRadioButton" || role == "AXSwitch") { object p; try { if (e.TryGetCurrentPattern(TogglePattern.Pattern, out p)) d["value"] = ((TogglePattern)p).Current.ToggleState == ToggleState.On ? "1" : "0"; } catch { } }
    return d;
  }
  static List<KeyValuePair<AutomationElement, Dict>> Found(int pid, out string title, out bool cut) {
    var out_ = new List<KeyValuePair<AutomationElement, Dict>>(); cut = false; title = ""; var main = Main(pid); if (main == IntPtr.Zero) return out_;
    title = Win.Text(main); var hs = new List<IntPtr> { main }; hs.AddRange(Of(pid).Where(h => h != main && Regex.IsMatch(Win.Class(h), "#32768|Popup|DropDown|Chrome_WidgetWin|#32770|Flyout")));
    foreach (var h in hs.Distinct()) {
      var area = Win.Frame(h); if (h != main && !Overlaps(h, main)) continue;
      foreach (var e in All(h, true)) {
        if (out_.Count >= 300) { cut = true; return out_; }
        try {
          var r = e.Cached.BoundingRectangle; if (!Seen(r) || e.Cached.IsOffscreen) continue;
          string role = Role(e); if (!Field(role) && !Press(role)) continue;
          if (!area.Contains((int)(r.X + r.Width / 2), (int)(r.Y + r.Height / 2))) continue;
          string name = Name(e); if (name == "" && !Field(role)) { name = Cut(Clean(e.Cached.HelpText), 200); if (name == "" && Press(role)) name = Cut(string.Join(" ", Texts(e, 6)), 200); }
          if (name == "" && !Field(role)) continue;
          out_.Add(new KeyValuePair<AutomationElement, Dict>(e, Say(e, role, name)));
        } catch { }
      }
    }
    return out_;
  }
  static bool Overlaps(IntPtr h, IntPtr main) { return Native.GetWindow(h, 4) == main || Win.Class(h) == "#32768" || Win.Frame(h).IntersectsWith(Win.Frame(main)) && Win.Text(h) == ""; }
  static List<string> Texts(AutomationElement top, int most) {
    var out_ = new List<string>();
    try { using (Ask(false).Activate()) foreach (AutomationElement e in top.FindAll(TreeScope.Descendants, new OrCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Text), new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Image)))) { var s = Name(e); if (s != "") out_.Add(s); if (out_.Count >= most) break; } } catch { }
    return out_;
  }
  static AutomationElement Page(IntPtr h) {
    try { using (Ask(false).Activate()) return AutomationElement.FromHandle(h).FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Document)).Cast<AutomationElement>().Where(d => IsPage(d) && Seen(d.Cached.BoundingRectangle)).OrderByDescending(d => d.Cached.BoundingRectangle.Width * d.Cached.BoundingRectangle.Height * (Value(d) == "" ? 0.01 : 1)).FirstOrDefault(); } catch { return null; }
  }
  static void About(Dict d, IntPtr h, List<AutomationElement> way) {
    if (h == IntPtr.Zero) return; d["window"] = Cut(Win.Text(h), 200); AutomationElement page = way == null ? Page(h) : way.FirstOrDefault(IsPage), sheet = null;
    if (way != null) sheet = way.FirstOrDefault(e => e.Cached.ControlType == ControlType.Window && e.Cached.ClassName == "#32770" || Regex.IsMatch(e.Cached.ClassName ?? "", "Dialog"));
    if (sheet == null && Win.Class(h) == "#32770") sheet = From(h);
    if (page != null) { string url = Value(page); d["page"] = Cut(Name(page) + " " + url, 400); d["url"] = Cut(url, 2000); }
    d["dialog"] = sheet != null; d["words"] = Cut(string.Join(" | ", Texts(sheet ?? page ?? From(h), 40)), 1500);
  }
  static List<AutomationElement> Way(AutomationElement e) {
    var out_ = new List<AutomationElement>(); var walk = TreeWalker.ControlViewWalker;
    using (Ask(false).Activate()) for (int i = 0; i < 40 && e != null; i++) { var u = e.GetUpdatedCache(CacheRequest.Current); out_.Add(u); if (u.Cached.ControlType == ControlType.Window && walk.GetParent(e) == AutomationElement.RootElement) break; e = walk.GetParent(e); if (e == AutomationElement.RootElement) break; }
    return out_;
  }
  static AutomationElement Focused(int pid) {
    try { using (Ask(false).Activate()) { var f = AutomationElement.FocusedElement; if (f == null) return null; var front = Native.GetForegroundWindow(); return front != IntPtr.Zero && Win.Of(front).pid == pid ? f : null; } } catch { return null; }
  }

  public static object Answer(string[] a) {
    int pid = 0; if (a.Length > 1) int.TryParse(a[1], out pid); string title; bool cut;
    switch (a[0]) {
      case "at": {
        var p = new Native.POINT { X = (int)double.Parse(a[2]), Y = (int)double.Parse(a[3]) }; var h = Native.GetAncestor(Native.WindowFromPoint(p), 2); AutomationElement hit;
        using (Ask(false).Activate()) hit = AutomationElement.FromPoint(new System.Windows.Point(p.X, p.Y)); if (hit == null) return Error("nothing there");
        var way = Way(hit); var chain = new List<object>();
        for (int i = 0; i < way.Count && i < 6; i++) {
          string r = Role(way[i]), n = Name(way[i]); if (i > 0 && !Press(r) && !Field(r)) continue;
          if (n == "" && !Field(r) && r != "AXWindow" && (Press(r) || i == 0)) n = Cut(string.Join(" ", Texts(way[i], 6)), 200); chain.Add(new Dict { { "role", r }, { "name", n }, { "secure", way[i].Cached.IsPassword } });
        }
        var d = new Dict { { "chain", chain }, { "pid", pid == 0 ? Win.Of(h).pid : pid } }; About(d, h, way); return d;
      }
      case "focus": {
        var d = new Dict(); var f = Focused(pid); var h = Main(pid);
        if (f != null) { string r = Role(f); d["role"] = r; d["name"] = Name(f); d["secure"] = f.Cached.IsPassword; About(d, h, Way(f)); if (!d.ContainsKey("url")) { var p = Page(h); if (p != null) { d["url"] = Cut(Value(p), 2000); d["page"] = Cut(Name(p) + " " + Value(p), 400); } } } else About(d, h, null);
        if (h == IntPtr.Zero && f == null) return Error("nothing"); return d;
      }
      case "cursor": {
        var f = Focused(pid); if (f == null) return Error("nothing"); var r = f.Cached.BoundingRectangle; if (!Seen(r)) r = new System.Windows.Rect(0, 0, 0, 0);
        return new Dict { { "role", Role(f) }, { "name", Name(f) }, { "window", Win.Text(Native.GetForegroundWindow()) }, { "x", r.X + r.Width / 2 }, { "y", r.Y + r.Height / 2 } };
      }
      case "list": { var all = Found(pid, out title, out cut); if (title == "" && all.Count == 0 && Main(pid) == IntPtr.Zero) return Error("no window"); return new Dict { { "window", title }, { "items", all.Select(x => x.Value).ToList() }, { "cut", cut } }; }
      case "press": {                                   // is it still there, under this name? Then where to click. The mouse does it, as a person would
        double x = double.Parse(a[4]), y = double.Parse(a[5]);
        var same = Found(pid, out title, out cut).Where(k => (string)k.Value["role"] == a[2] && (string)k.Value["name"] == a[3]).OrderBy(k => Math.Abs((double)k.Value["x"] - x) + Math.Abs((double)k.Value["y"] - y)).FirstOrDefault();
        if (same.Value == null || Math.Abs((double)same.Value["x"] - x) > 40 || Math.Abs((double)same.Value["y"] - y) > 40) return Error("changed");
        if (!(bool)same.Value["enabled"]) return Error("disabled"); double cx = (double)same.Value["x"], cy = (double)same.Value["y"]; System.Windows.Point c;
        var top = Native.GetAncestor(Native.WindowFromPoint(new Native.POINT { X = (int)cx, Y = (int)cy }), 2); if (Win.Of(top).pid != pid) return Error("covered");
        try { if ((string)same.Value["role"] == "AXLink" && same.Key.TryGetClickablePoint(out c)) { cx = c.X; cy = c.Y; } } catch { }   // a link over two lines has nothing in its middle
        return new Dict { { "click", true }, { "x", cx }, { "y", cy } };
      }
      case "front": { var h = Main(pid); if (h == IntPtr.Zero) { var w = Win.List(false).FirstOrDefault(k => k.pid == pid); if (w == null) return Error("gone"); h = w.h; } return new Dict { { "done", Win.Front(h) ? "front" : "asked" } }; }
      case "apps": return new Dict { { "apps", Win.List(false).Where(w => w.app != "unknown" && w.pid != Process.GetCurrentProcess().Id).GroupBy(w => w.pid).Select(g => new Dict { { "name", g.First().app }, { "pid", g.Key }, { "front", g.Any(w => w.h == Native.GetForegroundWindow()) } }).ToList() } };
      case "quit": {
        var pids = a.Skip(1).Select(int.Parse).ToList(); foreach (var w in Win.List(false).Where(w => pids.Contains(w.pid)).ToList()) Native.PostMessage(w.h, 0x10, IntPtr.Zero, IntPtr.Zero);   // as a click on the X
        for (int i = 0; i < 60 && Win.List(false).Any(w => pids.Contains(w.pid)); i++) Thread.Sleep(50);
        return new Dict { { "left", Win.List(false).Where(w => pids.Contains(w.pid)).Select(w => w.pid).Distinct().ToList() } };
      }
      case "tabs": { var t = Tabs(pid); return new Dict { { "tabs", t.Select(Name).ToList() }, { "selected", t.Where(IsOn).Select(Name).FirstOrDefault() ?? "" } }; }
      case "closetabs": {
        var closed = new List<string>();
        foreach (var want in a.Skip(2)) {
          var t = Tabs(pid); int before = t.Count; var hit = t.FirstOrDefault(k => Name(k) == want); if (hit == null) continue;
          var x = Children(hit).FirstOrDefault(b => b.Cached.ControlType == ControlType.Button); object p; if (x == null || !x.TryGetCurrentPattern(InvokePattern.Pattern, out p)) return new Dict { { "error", "no close button" }, { "closed", closed } };
          ((InvokePattern)p).Invoke(); for (int i = 0; i < 40; i++) { if (Tabs(pid).Count < before) { closed.Add(want); break; } Thread.Sleep(50); }
        }
        return new Dict { { "closed", closed }, { "tabs", Tabs(pid).Select(Name).ToList() } };
      }
      case "page": {
        var h = Main(pid); var p = h == IntPtr.Zero ? null : Page(h); if (p == null) return Error("no page"); var d = new Dict { { "url", Cut(Value(p), 2000) }, { "title", Name(p) } };
        try { using (Ask(false).Activate()) { var b = AutomationElement.FromHandle(h).FindFirst(TreeScope.Descendants, new OrCondition(new PropertyCondition(AutomationElement.NameProperty, "Reload"), new PropertyCondition(AutomationElement.NameProperty, "Refresh"), new PropertyCondition(AutomationElement.NameProperty, "Stop"))); if (b != null) d["loaded"] = Name(b) != "Stop"; } } catch { }
        return d;
      }
      case "text": return Text(pid, a.Length > 2 ? a[2] : "all", a.Length > 3 && a[3] == "end", a.Length > 4 ? int.Parse(a[4]) : 10000, Which(pid, a, 5));
      case "field": {
        var h = Which(pid, a, 3); if (h == IntPtr.Zero) return Error("no window"); var f = Found(pid, out title, out cut).Where(k => Field((string)k.Value["role"]) && Side(h, a.Length > 2 ? a[2] : "all", (double)k.Value["x"])).OrderByDescending(k => (double)k.Value["y"]).FirstOrDefault();
        return f.Value ?? Error("none");
      }
      default: return Error("usage");
    }
  }
  static bool IsOn(AutomationElement e) { object p; try { return e.TryGetCurrentPattern(SelectionItemPattern.Pattern, out p) && ((SelectionItemPattern)p).Current.IsSelected; } catch { return false; } }
  static List<AutomationElement> Tabs(int pid) {
    var h = Main(pid); if (h == IntPtr.Zero) return new List<AutomationElement>(); var top = Win.Frame(h); var page = Page(h); double line = page == null ? top.Bottom : page.Cached.BoundingRectangle.Top;
    return All(h, false).Where(e => e.Cached.ControlType == ControlType.TabItem && Seen(e.Cached.BoundingRectangle) && e.Cached.BoundingRectangle.Bottom <= line + 2).ToList();   // not what a page calls tabs
  }
  static IntPtr Which(int pid, string[] a, int from) {   // the window with this frame, or the one in use
    if (a.Length < from + 4) return Main(pid); var n = a.Skip(from).Take(4).Select(s => double.Parse(s)).ToArray();
    var w = Win.List(false).Where(k => k.pid == pid && !k.min).OrderBy(k => Math.Abs(k.at.X - n[0]) + Math.Abs(k.at.Y - n[1]) + Math.Abs(k.at.Width - n[2]) + Math.Abs(k.at.Height - n[3])).FirstOrDefault(); return w == null ? Main(pid) : w.h;
  }
  static bool Side(IntPtr h, string side, double x) { if (side != "left" && side != "right") return true; var r = Win.Frame(h); return side == "left" == x < r.X + r.Width / 2.0; }
  static object Text(int pid, string side, bool end, int most, IntPtr which) {
    var h = which; if (h == IntPtr.Zero) return Error("no window"); var lines = new List<string>(); double y = double.MinValue, bottom = 0; bool stop = false; var now = new StringBuilder(); object t;
    var page = Page(h); var whole = side == "all" && page != null ? page : null; var b = new StringBuilder();
    if (side == "all" && page == null) {                // an editor: its whole text, also what is scrolled out of sight
      using (Ask(false).Activate()) { var d = AutomationElement.FromHandle(h).FindFirst(TreeScope.Descendants, new OrCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Document), new AndCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Edit), new PropertyCondition(AutomationElement.IsPasswordProperty, false))));
        if (d != null && !d.Cached.IsPassword && d.Cached.BoundingRectangle.Height > Win.Frame(h).Height * 0.4 && d.TryGetCurrentPattern(TextPattern.Pattern, out t)) b.Append(((TextPattern)t).DocumentRange.GetText(200000)); }
    }
    for (int round = 0; round < 2 && b.Length < 2; round++) {   // some apps have an empty page around the real one: then the whole window
      if (round == 1) { if (whole == null) break; whole = null; lines.Clear(); now.Clear(); b.Clear(); y = double.MinValue; }
      List<AutomationElement> all; using (Ask(false).Activate()) all = (whole ?? AutomationElement.FromHandle(h)).FindAll(TreeScope.Descendants, new PropertyCondition(AutomationElement.IsControlElementProperty, true)).Cast<AutomationElement>().ToList();
      foreach (var e in all) try {
        string role = Role(e), n = Name(e); var r = e.Cached.BoundingRectangle; if (Seen(r) && !Side(h, side, r.X + r.Width / 2)) continue; if (role == "AXButton" && e.Cached.IsEnabled && Regex.IsMatch(n, @"^(stop|interrupt)\b(?! (sharing|recording|watching|following))", RegexOptions.IgnoreCase)) stop = true;
        string long_ = Field(role) && !e.Cached.IsPassword ? Written(e) : ""; if (long_.Length > 200) { if (now.Length > 0) { lines.Add(now.ToString()); now.Clear(); } lines.Add(long_); continue; }   // a text, and not a field in a form
        string s = role == "AXStaticText" ? n : Field(role) ? "[field" + (n == "" ? "" : " \"" + Cut(n, 80) + "\"") + (e.Cached.IsPassword ? "" : Clean(long_) == "" || Clean(long_) == n ? "" : ": " + Clean(long_)) + "]" : role == "AXButton" && n != "" && whole != null ? "[" + Cut(n, 160) + "]" : ""; if (s == "") continue;
        if (now.Length > 0 && (!Seen(r) || r.Y > y + Math.Max(4, bottom * 0.6) || r.Y < y - 4)) { lines.Add(now.ToString()); now.Clear(); } if (now.Length > 0) now.Append(' '); now.Append(s); if (Seen(r)) { y = r.Y; bottom = r.Height; }
      } catch { }
      if (now.Length > 0) lines.Add(now.ToString()); b.Append(string.Join("\n", lines));
    }
    string text = Regex.Replace(b.ToString().Replace("\r\n", "\n").Replace('\r', '\n'), "\n{3,}", "\n\n").Trim(); bool more = text.Length > most; if (more) text = end ? text.Substring(text.Length - most) : text.Substring(0, most);
    var out_ = new Dict { { "text", text }, { "more", more }, { "stop", stop }, { "window", Win.Text(h) } }; if (page != null) out_["url"] = Cut(Value(page), 2000); return out_;
  }
  public static Dict Error(string why) { return new Dict { { "error", why } }; }
}

// ---------------------------------------------------------------- opening things

static class Opener {
  static List<string[]> start; static DateTime at;    // the names in the Start menu, and what Windows calls them: programs and Store apps alike
  static List<string[]> Start() {
    if (start != null && (DateTime.Now - at).TotalMinutes < 10) return start; var l = new List<string[]>();
    var t = new Thread(delegate() { try { dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")); foreach (dynamic i in shell.NameSpace("shell:AppsFolder").Items()) l.Add(new[] { (string)i.Name, (string)i.Path }); } catch { } });
    t.SetApartmentState(ApartmentState.STA); t.Start(); t.Join(8000); at = DateTime.Now; return start = l;
  }
  static string Plain(string s) { return Regex.Replace((s ?? "").ToLowerInvariant(), @"[^\p{L}\p{N}+#]+", " ").Trim(); }
  static bool Within(string a, string b) { return b != "" && (" " + a + " ").Contains(" " + b + " "); }
  static readonly Dictionary<string, string> ALSO = new Dictionary<string, string> { { "explorer", "file explorer" }, { "files", "file explorer" }, { "finder", "file explorer" }, { "terminal", "terminal" }, { "chrome", "google chrome" }, { "edge", "microsoft edge" }, { "system settings", "settings" }, { "vs code", "visual studio code" }, { "cmd", "command prompt" }, { "powershell", "windows powershell" } };
  public static string[] Find(string name) {
    string w = Plain(name), other; if (ALSO.TryGetValue(w, out other)) w = other; var all = Start().Where(i => !Regex.IsMatch(i[0], @"\b(uninstall|readme|help|website|documentation)\b", RegexOptions.IgnoreCase)).ToList();
    return all.FirstOrDefault(i => Plain(i[0]) == w) ?? all.Where(i => Within(Plain(i[0]), w)).OrderBy(i => i[0].Length).FirstOrDefault() ?? all.Where(i => Within(w, Plain(i[0]))).OrderByDescending(i => i[0].Length).FirstOrDefault();
  }
  public static Win Running(string name) {
    string w = Plain(name), other; if (ALSO.TryGetValue(w, out other)) w = other;
    var all = Win.List(false).Where(k => k.h != IntPtr.Zero && Win.Class(k.h) != "Progman" && Win.Class(k.h) != "WorkerW" && Win.Class(k.h) != "Shell_TrayWnd").ToList();
    return all.FirstOrDefault(k => Plain(k.app) == w) ?? all.FirstOrDefault(k => Within(Plain(k.app), w) || Within(w, Plain(k.app)));
  }
  public static Dict App(string name, bool front) {
    var run = Running(name); if (run != null) { if (front) Win.Front(run.h); return new Dict { { "done", "front" }, { "app", run.app } }; }
    var hit = Find(name); if (hit == null) return Names.Error("There is no app with that name in the Start menu.");
    Process.Start(new ProcessStartInfo("explorer.exe", "\"shell:AppsFolder\\" + hit[1] + "\"") { UseShellExecute = false }); return new Dict { { "done", "started" }, { "app", hit[0] } };
  }
  public static Dict Open(string what) { using (Process.Start(new ProcessStartInfo(what) { UseShellExecute = true })) { } return new Dict { { "done", true } }; }
  [DllImport("shlwapi.dll", CharSet = CharSet.Unicode)] static extern int AssocQueryString(int flags, int str, string assoc, string extra, StringBuilder o, ref int n);
  public static string For(string assoc) { var s = new StringBuilder(400); int n = 400; string exe = AssocQueryString(0, 2, assoc, null, s, ref n) == 0 ? Path.GetFileNameWithoutExtension(s.ToString()) : ""; n = 400; s = new StringBuilder(400); if (exe == "msedge") return "Microsoft Edge"; if (exe == "chrome") return "Google Chrome"; return AssocQueryString(0, 4, assoc, null, s, ref n) == 0 ? s.ToString() : exe; }
}

// ---------------------------------------------------------------- the pipe

static class Program {
  static readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 50 };
  static int I(Dict d, string k) { return Convert.ToInt32(d[k]); }
  static string S(Dict d, string k) { object v; return d.TryGetValue(k, out v) && v != null ? v.ToString() : ""; }
  static bool B(Dict d, string k) { object v; return d.TryGetValue(k, out v) && v is bool && (bool)v; }
  static object Do(Dict q) {
    switch (S(q, "do")) {
      case "state": return Hands.State();
      case "screen": { var m = Eyes.Main; return new Dict { { "w", m.Width }, { "h", m.Height } }; }
      case "windows": return new Dict { { "windows", Win.List(B(q, "all")).Select(w => w.Say()).ToList() } };
      case "under": { var h = Native.GetAncestor(Native.WindowFromPoint(new Native.POINT { X = I(q, "x"), Y = I(q, "y") }), 2); return h == IntPtr.Zero ? Names.Error("nothing") : Win.Of(h).Say(); }
      case "front": { var h = Native.GetForegroundWindow(); return h == IntPtr.Zero ? Names.Error("nothing") : Win.Of(h).Say(); }
      case "move": Hands.Move(I(q, "x"), I(q, "y")); return Done();
      case "button": Hands.Button(S(q, "which"), B(q, "down"), I(q, "x"), I(q, "y")); return Done();
      case "wheel": Hands.Wheel(I(q, "dx"), I(q, "dy")); return Done();
      case "key": Hands.Key(I(q, "vk"), B(q, "down"), false); return Done();
      case "type": Hands.Type(S(q, "text")); return Done();
      case "look": return Eyes.Glance(B(q, "pointer"));
      case "picture": { object r; q.TryGetValue("region", out r); return Eyes.Picture(S(q, "id"), r == null ? null : ((System.Collections.IEnumerable)r).Cast<object>().Select(Convert.ToInt32).ToArray(), I(q, "w"), I(q, "h")); }
      case "words": return Eyes.Words(S(q, "id"), I(q, "way"));
      case "colour": return new Dict { { "rgb", Eyes.Colour(I(q, "x"), I(q, "y")) } };
      case "names": return Names.Answer(((System.Collections.IEnumerable)q["args"]).Cast<object>().Select(x => x.ToString()).ToArray());
      case "lend": return new Dict { { "said", Lender.Lend(S(q, "text")) } };
      case "ours": return new Dict { { "said", Lender.Ours() } };
      case "back": return new Dict { { "said", Lender.Back(I(q, "wait")) } };
      case "open_app": return Opener.App(S(q, "name"), !B(q, "behind"));
      case "find_app": { var f = Opener.Find(S(q, "name")); var r = Opener.Running(S(q, "name")); return new Dict { { "installed", f != null || r != null }, { "running", r != null } }; }
      case "open": return Opener.Open(S(q, "what"));
      case "opens": return new Dict { { "app", Opener.For(S(q, "what")) } };
      case "folder": return new Dict { { "path", Folder(S(q, "name")) } };
      case "stop_file": Esc.StopFile = S(q, "path"); return Done();
      case "ping": return Done();
      default: return Names.Error("unknown");
    }
  }
  static string Folder(string n) {
    switch (n) { case "Desktop": return Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory); case "Documents": return Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments); case "Pictures": return Environment.GetFolderPath(Environment.SpecialFolder.MyPictures); case "Music": return Environment.GetFolderPath(Environment.SpecialFolder.MyMusic); case "Videos": return Environment.GetFolderPath(Environment.SpecialFolder.MyVideos); }
    return "";
  }
  static Dict Done() { return new Dict { { "done", true } }; }
  static void Main(string[] a) {
    Native.SetProcessDpiAwarenessContext(new IntPtr(-4)); System.Threading.Thread.CurrentThread.CurrentCulture = System.Globalization.CultureInfo.InvariantCulture;   // real pixels, on every screen
    if (a.Length > 1) { int pid = int.Parse(a[1]); new Thread(delegate() { try { Process.GetProcessById(pid).WaitForExit(); } catch { } Environment.Exit(0); }) { IsBackground = true }.Start(); }
    Lender.Start(); new Thread(Esc.Watch) { IsBackground = true }.Start();
    var only = new PipeSecurity(); only.AddAccessRule(new PipeAccessRule(WindowsIdentity.GetCurrent().User, PipeAccessRights.FullControl, AccessControlType.Allow));
    for (int i = 0; i < 4; i++) { var t = new Thread(delegate() { Serve(a[0], only); }); t.IsBackground = i > 0; t.Start(); }   // the launcher and the tools may ask at the same time
  }
  static readonly object turn = new object();
  static void Serve(string name, PipeSecurity only) {
    System.Threading.Thread.CurrentThread.CurrentCulture = System.Globalization.CultureInfo.InvariantCulture;
    for (;;) using (var pipe = new NamedPipeServerStream(name, PipeDirection.InOut, 4, PipeTransmissionMode.Byte, PipeOptions.None, 65536, 65536, only)) {
      try {
        pipe.WaitForConnection(); var r = new StreamReader(pipe, new UTF8Encoding(false)); string line;
        while ((line = r.ReadLine()) != null) {
          object said; try { lock (turn) said = Do(json.Deserialize<Dict>(line)); } catch (Exception e) { said = new Dict { { "error", (e.InnerException ?? e).Message } }; }
          var b = Encoding.UTF8.GetBytes(json.Serialize(said) + "\n"); pipe.Write(b, 0, b.Length); pipe.Flush();
        }
      } catch (IOException) { }
    }
  }
}
