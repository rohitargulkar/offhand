// Freefall's window (a draft): what Freefall is doing, its captions, the microphone, a stop button and the usage.
//   window RUN_DIR LAUNCHER_PID                  the window; ends when Freefall does
//   window --render FILE.png RUN_DIR [dark]      only draws it into a file: nothing appears on the screen
//   window --do stop|mic|send [WORDS] RUN_DIR    what the buttons do, for tests
// Tests compile it with -D RENDER_ONLY. The code that shows the window isn't even in that program.
// It keeps no state of its own. It reads the files in RUN_DIR that the launcher, the listener and the printer write, and
// its buttons write the same files as the shortcuts do. So everything also works without it.
import SwiftUI
import AppKit

struct Files {
  let dir: String
  func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: dir + "/" + name) }
  func text(_ name: String) -> String { (try? String(contentsOfFile: dir + "/" + name, encoding: .utf8)) ?? "" }
  func write(_ name: String, _ text: String) { try? text.write(toFile: dir + "/" + name, atomically: true, encoding: .utf8) }

  /// Like every stop: first the time, then a look for a running task. The launcher does it the other way round.
  func stop() {
    write("halted", "\(Int(Date().timeIntervalSince1970 * 1000)) Stop was clicked\n")
    try? FileManager.default.removeItem(atPath: dir + "/voice-task")
    if has("busy") { write("STOP", "Stop was clicked") }
  }
  func toggleMicrophone() { write("listen.request", "talk\n") }
  func send(_ words: String) {
    let words = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if !words.isEmpty { write("voice-task", words) }
  }
}

struct Status: Equatable {
  enum Kind { case ready, listening, thinking, acting, asking, paused, stopping }
  var kind = Kind.ready, title = "Ready", hint = "Type a task, or press Cmd+Comma to talk", caption = ""
  var microphone = false, talking = false, working = false, step = 0, allowed = 0, used = 0, most = 0, brain = ""

  init() {}
  init(_ files: Files) {
    let stop = files.text("STOP"), sign = files.text("sign").trimmingCharacters(in: .whitespacesAndNewlines)
    working = files.has("busy")
    talking = files.has("../listening")                  // the listening box is open: hold to talk, or typing in it
    microphone = !sign.isEmpty && !sign.hasPrefix("🔇") && !sign.hasPrefix("⚠️") && !sign.hasPrefix("■")
    let lines = files.text("caption").split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
    if lines.count == 2, lines[0] != "hide" { caption = String(lines[1]).trimmingCharacters(in: .whitespacesAndNewlines) }
    step = files.text("usage").split(separator: " ").first.flatMap { Int($0) } ?? 0
    let limits = files.text("limits").split(separator: "\n", omittingEmptySubsequences: false)      // allowed, used, most, brain
    func number(_ i: Int) -> Int { limits.count > i ? Int(limits[i]) ?? 0 : 0 }
    allowed = number(0); used = number(1); most = number(2); brain = limits.count > 3 ? String(limits[3]) : ""

    let last = files.text("actions.log").split(separator: "\n").last { $0.prefix(5).allSatisfy { $0.isNumber || $0 == "-" } }
    let did = last.map { $0.split(separator: " ") }.flatMap { $0.count > 1 ? String($0[1]) : nil } ?? ""
    if talking { kind = .listening; title = "Listening box is open"; hint = "Finish or cancel there" }
    else if working && !stop.isEmpty && !stop.hasPrefix("paused") { kind = .stopping; title = "Stopping"; hint = "" }
    else if working && did == "ASK" { kind = .asking; title = "Question for you"; hint = "Please click an answer in the dialog" }
    else if working && (did == "DO" || did == "DRY") { kind = .acting; title = "Working"; hint = "Using your mouse and keyboard" }
    else if working { kind = .thinking; title = "Thinking"; hint = microphone ? "Say “stop” to stop" : "Stop, or hold Esc, to stop" }
    else if stop.hasPrefix("paused") { kind = .paused; title = "Paused"; hint = "To save your AI usage. Type or say “continue”" }
    else if microphone {
      kind = .listening; title = "Listening"; hint = "Just talk, and pause to send"
      if let heard = sign.range(of: "“") { hint = String(sign[heard.lowerBound...]) }
      if sign.contains("sound is playing") { hint = "Sound is playing: begin with “Freefall”" }
    }
  }
  var symbol: String {
    switch kind {
    case .ready: "circle.dotted"
    case .listening: "waveform"
    case .thinking: "ellipsis"
    case .acting: "cursorarrow.motionlines"
    case .asking: "questionmark"
    case .paused: "pause.fill"
    case .stopping: "stop.fill"
    }
  }
  var color: Color {
    switch kind {
    case .ready: .secondary
    case .listening: .orange          // like the dot that macOS shows for the microphone
    case .thinking: .purple
    case .acting: .blue
    case .asking, .paused: .yellow
    case .stopping: .red
    }
  }
}

/// What is typed so far. (Not @State: Apple's Command Line Tools can't compile that without Xcode.)
final class Draft: ObservableObject { @Published var words = "" }

/// A button that keeps its color. macOS turns its own colored buttons grey in a window that isn't active, as this one mostly is.
struct Solid: ButtonStyle {
  let color: Color
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.padding(.horizontal, 10).padding(.vertical, 4)
      .foregroundStyle(enabled ? Color.white : .secondary)
      .background(enabled ? AnyShapeStyle(color.opacity(configuration.isPressed ? 0.7 : 1)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: RoundedRectangle(cornerRadius: 7))
  }
}

struct Panel: View {
  let status: Status, files: Files
  @ObservedObject var draft: Draft

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 11) {
        Image(systemName: status.symbol).font(.system(size: 16, weight: .semibold))
          .foregroundStyle(status.kind == .asking || status.kind == .paused ? Color.black : .white)
          .frame(width: 36, height: 36).background(status.color, in: Circle())
        VStack(alignment: .leading, spacing: 1) {
          Text(status.title).font(.headline)
          if !status.hint.isEmpty { Text(status.hint).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
        }
        Spacer(minLength: 0)
      }
      .accessibilityElement(children: .combine)

      Text(status.caption.isEmpty ? "What Freefall says appears here." : status.caption)
        .foregroundStyle(status.caption.isEmpty ? .tertiary : .primary)
        .lineLimit(5).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)
        .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))

      HStack(spacing: 8) {
        TextField(status.working ? "Say something new" : "What should I do?", text: $draft.words).textFieldStyle(.roundedBorder).onSubmit(send)
        Button("Send", action: send).disabled(draft.words.allSatisfy(\.isWhitespace))
      }

      HStack(spacing: 8) {
        Button { files.toggleMicrophone() } label: {
          // It names what the button switches, not the microphone: that may be on for the listening box or another app.
          Label(status.microphone ? "Hands-free is on" : "Hands-free is off", systemImage: status.microphone ? "mic.fill" : "mic.slash")
        }
        .foregroundStyle(status.microphone ? Color.orange : .primary).disabled(status.talking)
        .help(status.microphone ? "Stops listening, and stops the task" : "Starts listening: just talk, and pause to send")
        Spacer(minLength: 0)
        Button(role: .destructive) { files.stop() } label: { Label("Stop", systemImage: "stop.fill").padding(.horizontal, 6) }
          .buttonStyle(Solid(color: .red)).disabled(!status.working || status.kind == .stopping)
          .help("Stops the task at once, and hands-free listening too")
      }

      if !(usage + status.brain).isEmpty {
        VStack(alignment: .leading, spacing: 5) {
          if status.working && status.allowed > 0 {
            GeometryReader { place in
              Capsule().fill(.quaternary).overlay(alignment: .leading) {
                Capsule().fill(.blue).frame(width: place.size.width * min(1, Double(status.step) / Double(status.allowed)))
              }
            }.frame(height: 4).accessibilityLabel(usage)
          }
          HStack { Text(usage); Spacer(); Text(status.brain) }.font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    .padding(16).frame(width: 340)
  }
  var usage: String {
    if status.working && status.step > 0 { return status.allowed > 0 ? "Step \(status.step) of \(status.allowed)" : "Step \(status.step)" }
    return status.most > 0 ? "\(status.used) of \(status.most) steps used" : ""
  }
  func send() { files.send(draft.words); draft.words = "" }
}

#if !RENDER_ONLY
/// Looks at the files five times a second.
@MainActor final class Watcher: ObservableObject {
  @Published var status = Status()
  let files: Files, launcher: pid_t, draft = Draft()
  init(_ files: Files, _ launcher: pid_t) {
    self.files = files; self.launcher = launcher
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated { self.look() } }
  }
  func look() {
    if kill(launcher, 0) != 0 || !FileManager.default.fileExists(atPath: files.dir) { NSApp.terminate(nil) }
    let now = Status(files)
    if now != status { status = now }
  }
}
struct Live: View {
  @ObservedObject var watcher: Watcher
  var body: some View { Panel(status: watcher.status, files: watcher.files, draft: watcher.draft) }
}

#endif

@main struct Main {
  @MainActor static func main() {
    var arguments = Array(CommandLine.arguments.dropFirst())
    let app = NSApplication.shared
    if arguments.first == "--do" {
      let files = Files(dir: arguments.last!)
      switch arguments[1] {
      case "stop": files.stop()
      case "mic": files.toggleMicrophone()
      default: files.send(arguments[2])
      }
      return
    }
    if arguments.first == "--render" {
      let files = Files(dir: arguments[2]), view = NSHostingView(rootView: Panel(status: Status(files), files: files, draft: Draft()).background(Color(nsColor: .windowBackgroundColor)))
      app.setActivationPolicy(.prohibited)
      // A window that is never shown: controls only draw themselves properly inside one.
      let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless], backing: .buffered, defer: true)
      window.appearance = NSAppearance(named: arguments.contains("dark") ? .darkAqua : .aqua)
      window.contentView = view; view.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
      guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
      view.cacheDisplay(in: view.bounds, to: picture)
      try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[1]))
      return
    }
    #if RENDER_ONLY
    print("This build can't show a window."); exit(3)
    #else
    if !(ProcessInfo.processInfo.environment["FREEFALL_LISTEN_TEST"] ?? "").isEmpty { print("REFUSED: a test wanted to show the window"); exit(3) }
    guard arguments.count >= 2, let launcher = pid_t(arguments.removeLast()) else { print("window RUN_DIR LAUNCHER_PID"); exit(2) }
    app.setActivationPolicy(.accessory)                 // no icon in the Dock; Terminal stays the app that runs Freefall
    let watcher = Watcher(Files(dir: arguments[0]), launcher)
    // It never takes the keyboard from the app that you or the AI are working in, unless you click into its text field.
    let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow], backing: .buffered, defer: false)
    panel.title = "Freefall"; panel.level = .floating; panel.becomesKeyOnlyIfNeeded = true; panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.hidesOnDeactivate = false
    panel.sharingType = .none                           // the AI doesn't see it, so it can't click on it by mistake
    let view = NSHostingView(rootView: Live(watcher: watcher)); view.sizingOptions = [.preferredContentSize]
    panel.contentView = view; panel.setContentSize(view.fittingSize)
    if let screen = NSScreen.main?.visibleFrame { panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 16, y: screen.maxY - 16)) }
    panel.orderFrontRegardless()
    app.run()
    #endif
  }
}
