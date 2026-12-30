// Alt + the Copilot key: starts Offhand, brings it to the front, or stops it while it is working or waits for something ("tell me when ..."). The Copilot key alone does what it did before.
//   offhand-key.exe STATE_FOLDER            stays in the background and waits for the key (windows/install.ps1 -Key)
//   offhand-key.exe STATE_FOLDER --press    does once what the key would do, for tests
// The Copilot key is no key of its own: it sends Win + Shift + F23. Windows gives that only to approved apps, so this looks at the keys before Windows does. It
// looks for F23 with Alt held down, and lets everything else through. It writes nothing down.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

static class Key {
  delegate IntPtr Hook(int code, IntPtr w, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] struct KBD { public uint vk, scan, flags, time; public IntPtr extra; }
  [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetWindowsHookEx(int id, Hook f, IntPtr module, uint thread);
  [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetModuleHandle(string n);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int n);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  const uint F23 = 0x86; const byte NOTHING = 0xE8;      // a key that means nothing to anybody
  static string state; static bool down; static Hook hook; static int busy;

  static void Nothing() { keybd_event(NOTHING, 0, 0, UIntPtr.Zero); keybd_event(NOTHING, 0, 2, UIntPtr.Zero); }
  static IntPtr Seen(int code, IntPtr w, IntPtr l) {
    if (code >= 0) {
      var k = (KBD)Marshal.PtrToStructure(l, typeof(KBD));
      if (k.vk == F23) {
        bool up = (k.flags & 0x80) != 0, alt = (k.flags & 0x20) != 0;
        if (up && down) { down = false; return new IntPtr(1); }
        if (!up && (alt || down)) {
          if (!down) {
            down = true;                               // it repeats as long as it is held
            // Alt, Win and Shift have gone through already. Without another key in between, letting go of them would open the Start menu or change the language of the keyboard.
            ThreadPool.QueueUserWorkItem(delegate { Nothing(); if (Interlocked.Exchange(ref busy, 1) == 0) try { Press(); } catch { } finally { busy = 0; } });
          }
          return new IntPtr(1);
        }
      }
    }
    return CallNextHookEx(IntPtr.Zero, code, w, l);
  }

  // The windows of Offhand that are open: one folder for each, see windows/offhand.js
  static List<string> Open() {
    return !Directory.Exists(state) ? new List<string>() : Directory.GetDirectories(state, "run-*").Where(d => { int pid; if (!int.TryParse(Path.GetFileName(d).Substring(4), out pid)) return false; try { using (var p = Process.GetProcessById(pid)) return p.ProcessName == "node"; } catch { return false; } }).OrderByDescending(Directory.GetLastWriteTimeUtc).ToList();
  }
  static IntPtr Window(string d) { long h; try { return long.TryParse(File.ReadAllText(Path.Combine(d, "window")).Trim(), out h) && IsWindow(new IntPtr(h)) ? new IntPtr(h) : IntPtr.Zero; } catch { return IntPtr.Zero; } }
  static bool Front(IntPtr h) {
    if (IsIconic(h)) ShowWindow(h, 9);
    for (int i = 0; i < 6 && GetForegroundWindow() != h; i++) {
      uint p, me = GetCurrentThreadId(), other = GetWindowThreadProcessId(GetForegroundWindow(), out p); Nothing(); bool tied = other != 0 && other != me && AttachThreadInput(me, other, true);
      BringWindowToTop(h); SetForegroundWindow(h); if (tied) AttachThreadInput(me, other, false); Thread.Sleep(60);
    }
    return GetForegroundWindow() == h;
  }
  static string Press() {
    var open = Open(); var works = open.Where(d => File.Exists(Path.Combine(d, "busy")) || File.Exists(Path.Combine(d, "watching"))).ToList();   // watching: "tell me when ...", see watching.js
    if (works.Count > 0) { foreach (var d in works) { var f = Path.Combine(d, "STOP"); if (!File.Exists(f)) File.WriteAllText(f, "you pressed Alt and the Copilot key"); } return "stopped"; }
    foreach (var d in open) { var h = Window(d); if (h != IntPtr.Zero) { Front(h); return "front"; } }
    string cmd = Environment.GetEnvironmentVariable("OFFHAND_KEY_START") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Microsoft\WindowsApps\offhand.cmd"); if (!File.Exists(cmd)) return "not installed";
    Process.Start(new ProcessStartInfo(Environment.GetEnvironmentVariable("ComSpec") ?? "cmd.exe", "/k \"" + cmd + "\"") { UseShellExecute = true, WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile) });
    for (int i = 0; i < 80; i++) { Thread.Sleep(100); foreach (var d in Open()) { var h = Window(d); if (h != IntPtr.Zero) { Front(h); return "started"; } } }   // a program from the background opens its window behind the others
    return "started, but its window isn't known";
  }

  [STAThread] static int Main(string[] a) {
    if (a.Length == 0) return 1; state = a[0];
    if (a.Length > 1 && a[1] == "--press") { Console.WriteLine(Press()); return 0; }
    bool first; using (var one = new Mutex(true, "Local\\offhand-copilot-key", out first)) {
      if (!first) return 0;                            // it is there already
      hook = Seen; IntPtr h = SetWindowsHookEx(13, hook, GetModuleHandle(null), 0); if (h == IntPtr.Zero) return 2;
      Application.Run(); GC.KeepAlive(hook); return 0;
    }
  }
}
