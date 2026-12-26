// Offhand's button: one small round button in the corner of the screen. Its emoji says what Offhand is doing, one line beside
// it appears only when there is something to read, and a click opens a slim field to type into.
//   button RUN_DIR LAUNCHER_PID                    the button; ends when Offhand does
//   button --render FILE.png RUN_DIR [dark] [open] [TEXT]     only draws it into a file: nothing appears on the screen
//   button --do stop|listen|deaf|send [WORDS] RUN_DIR     what a click does, for tests
// Tests compile it with -D RENDER_ONLY. The code that shows it isn't even in that program.
//
// It has no power and no state of its own: it reads the small files in RUN_DIR that the launcher, the listener and the printer
// write, and a click writes the same files as the shortcuts do. If it crashes, everything else goes on.
//   reads   busy, STOP, phase (thinking, working, typing, asking), sign (the listener's line), said (Offhand's words, one
//           piece after another, from bubble.js), hold, mark (a circle or an arrow to show you), question ("Can I ...?", see lib/asking.zsh)
//   writes  voice-task (a task), halted and STOP (stop), listen.request (hands-free), button (its process and place), marked (where you clicked), ../listening
import AppKit
import SwiftUI

// MARK: - What is going on

struct Files {
  let dir: String
  func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: dir + "/" + name) }
  func text(_ name: String) -> String { ((try? String(contentsOfFile: dir + "/" + name, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
  func write(_ name: String, _ text: String) { try? text.write(toFile: dir + "/" + name, atomically: true, encoding: .utf8) }
  func remove(_ name: String) { try? FileManager.default.removeItem(atPath: dir + "/" + name) }

  /// Like every stop: first the time, then a look for a running task. The launcher does it the other way round.
  func stop() {
    write("halted", "\(Int(Date().timeIntervalSince1970 * 1000)) you clicked Stop\n")
    remove("voice-task")
    if has("busy") { write("STOP", "you clicked Stop") }
  }
  /// On or off, and not "the other one": what the menu says may be a moment old.
  func listen(_ on: Bool) { write("listen.request", on ? "talk on\n" : "talk off\n") }
  /// False if words that you have said are still waiting there: then try again in a moment. The file says when you sent them (`at`), so that a stop
  /// after that still counts for them.
  func send(_ words: String, at: Date = Date()) -> Bool {
    if has("voice-task") { return false }
    write("voice-task.new", words)
    try? FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: dir + "/voice-task.new")
    do { try FileManager.default.moveItem(atPath: dir + "/voice-task.new", toPath: dir + "/voice-task"); return true } catch { remove("voice-task.new"); return false }
  }
  /// When everything was stopped last, by whatever: the button, the corner of the screen, Esc or your voice.
  var halted: Date { Date(timeIntervalSince1970: (text("halted").split(separator: " ").first.flatMap { Double($0) } ?? 0) / 1000) }
  /// What was waiting before that must not start after it.
  func stillWanted(_ waiting: [Waiting]) -> [Waiting] { let h = halted; return waiting.filter { $0.at > h } }
}

struct Waiting { let words: String, at: Date }     // typed into the button, and not yet handed over

enum Mood: String {
  case idle = "👋", listening = "👂", thinking = "🤔", working = "🛠️", typing = "✍️", showing = "👉", asking = "❓", paused = "⏸️", stopping = "🛑", trouble = "⚠️"
  var name: String {
    switch self {
    case .idle: "Offhand is ready"
    case .listening: "Listening"
    case .thinking: "Thinking"
    case .working: "Working"
    case .typing: "Answering"
    case .showing: "Showing you"
    case .asking: "Offhand has a question for you"
    case .paused: "Paused"
    case .stopping: "Stopping"
    case .trouble: "Something needs your attention"
    }
  }
}

/// A question that Offhand waits with, from the file "question" (see lib/asking.zsh): what "always" would mean, if it is possible, and the question.
struct Question: Equatable {
  var text = "", always = "", own = false
  init?(_ file: String) {
    let parts = file.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false), head = parts[0].split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2, ["check", "own", "careful"].contains(String(head[0])) else { return nil }
    text = String(parts[1]); always = head.count > 1 ? String(head[1]) : ""; own = head[0] == "own"
  }
}

struct Status: Equatable {
  var mood = Mood.idle, line = "", spoken = false, busy = false, listening = false, model = ""
  var question: Question?
  init() {}
  init(_ files: Files) {
    let sign = files.text("sign"), stop = files.text("STOP"), phase = files.text("phase")
    busy = files.has("busy")
    listening = !sign.isEmpty && !["🔇", "⚠️", "■"].contains { sign.hasPrefix($0) }
    var said = files.text("said")
    if said.hasPrefix("👋 On it…") { model = said.dropFirst(8).trimmingCharacters(in: .whitespaces); said = "" }   // the emoji says it already
    for mark in ["✅ ", "👋 "] { said = said.replacingOccurrences(of: mark, with: "") }

    if busy {
      if !stop.isEmpty && !["the user said", "getting a fresh start", "paused"].contains(where: { stop.hasPrefix($0) }) { mood = .stopping }
      else { mood = ["working": .working, "typing": .typing, "showing": .showing, "asking": .asking][phase] ?? .thinking }
    } else if stop.hasPrefix("paused") { mood = .paused }
    else if !said.isEmpty && !said.hasPrefix("■") { mood = .typing }   // its answer is still running
    else if listening { mood = .listening }
    if let mark = ["⚠️", "■", "🔇"].first(where: { sign.hasPrefix($0) }) { if mark == "⚠️" { mood = .trouble } }

    // The line: your words while you speak, and what you need to know. Never what the emoji says already.
    if let from = sign.firstIndex(of: "“"), !sign.contains("say “stop”"), !sign.contains("begin with “") {
      line = (sign.contains("next: “") ? "Next: " : "") + String(sign[from...]).trimmingCharacters(in: CharacterSet(charactersIn: "“”"))
      spoken = true
      if !busy { mood = .listening }
    } else if sign.contains("begin with “") { line = "Sound is playing. Begin with “Offhand”." }
    else if sign.hasPrefix("🎤 Listening") || sign.hasPrefix("💭") || sign.hasPrefix("🖱") { line = "" }
    else if let space = sign.firstIndex(of: " ") { line = String(sign[space...]).trimmingCharacters(in: .whitespaces) }
    if busy && mood != .stopping, let q = Question(files.text("question")) { question = q; mood = .asking; line = q.text; spoken = false }
    else if mood == .asking { line = "Please answer the question." }
    else if busy && files.has("hold") { mood = .paused; line = "Go ahead, I’ll wait." }     // you are using the mouse or the keyboard
    else if line.isEmpty { line = said }             // your own words come first
  }
}

/// Something to show you on the screen: a circle or an arrow, with a few words. The AI's tools write it (lib/mac-mcp.js).
struct Mark: Codable, Equatable {
  var id: String, shape: String, x: Double, y: Double, w: Double, h: Double, text: String, wait: Bool    // the middle, in points from the top left corner
  static func read(_ files: Files) -> Mark? { try? JSONDecoder().decode(Mark.self, from: Data(files.text("mark").utf8)) }
  /// The drawing goes around the thing, with a little air.
  var ring: CGRect { CGRect(x: x - w / 2 - 7, y: y - h / 2 - 7, width: w + 14, height: h + 14) }
}

// MARK: - How it looks

/// Everything that can change, in one place. (@State would need all of Xcode to compile.)
@MainActor final class Model: ObservableObject {
  @Published var status = Status()
  @Published var open = false
  @Published var draft = ""
  @Published var over = false
  @Published var breath = false
  @Published var right = false                       // the button is near the left edge: the text goes to its right
  @Published var top = false                         // and near the top edge: the text grows downwards
  var beside = CGSize.zero                           // not published: nothing is drawn because of it
  var press: () -> Void = {}, submit: () -> Void = {}, stop: () -> Void = {}, answer: (String) -> Void = { _ in }
}

enum Look {
  static let size = 44.0, field = 248.0, longest = 300.0
  static let surface = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.19, alpha: 0.97) : NSColor(white: 1, alpha: 0.97) })
  static let edge = Color.primary.opacity(0.10)
  static let room = 14.0                            // around it all, for the shadow
  static let stage = CGSize(width: longest + 8 + size + 2 * room, height: 220)   // the window. It never changes its size: see Corner.
}

struct Surface<S: Shape>: ViewModifier {
  let shape: S
  func body(content: Content) -> some View {
    content.background(Look.surface, in: shape).overlay(shape.stroke(Look.edge, lineWidth: 0.5))
      .shadow(color: .black.opacity(0.16), radius: 7, y: 2)
  }
}

struct Beside: PreferenceKey {                       // how large the text or the field beside the button is
  static let defaultValue = CGSize.zero
  static func reduce(value: inout CGSize, nextValue: () -> CGSize) { let n = nextValue(); if n != .zero { value = n } }
}

/// The button and the text beside it, in a corner of a window that always stays the same. Only the text changes, and the button
/// can't move with it: they are laid out one over the other, and not in one row.
struct Corner: View {
  @ObservedObject var model: Model
  var corner: Alignment { Alignment(horizontal: model.right ? .leading : .trailing, vertical: model.top ? .top : .bottom) }
  var status: Status { model.status }

  var body: some View {
    ZStack(alignment: corner) {
      text.padding(model.right ? .leading : .trailing, Look.size + 8)
      button
    }
    .padding(Look.room)
    .frame(width: Look.stage.width, height: Look.stage.height, alignment: corner)
    .onPreferenceChange(Beside.self) { size in MainActor.assumeIsolated { model.beside = size } }
  }

  /// One line is level with the middle of the button; more lines grow away from the edge of the screen.
  @ViewBuilder var text: some View {
    if let q = status.question { asking(q).padding(model.top ? .top : .bottom, 5).transition(.opacity) }
    else if model.open { field.padding(model.top ? .top : .bottom, 5).transition(.opacity) }
    else if !status.line.isEmpty { line.padding(model.top ? .top : .bottom, 6).transition(.opacity) }
  }

  var button: some View {
    Text(status.mood.rawValue).font(.system(size: 21))
      .id(status.mood).transition(.opacity)
      .frame(width: Look.size, height: Look.size)
      .modifier(Surface(shape: Circle()))
      .overlay { if status.mood == .listening { Circle().stroke(Color.accentColor.opacity(model.breath ? 0.15 : 0.7), lineWidth: 2) } }
      .scaleEffect(model.over ? 1.05 : 1)
      .contentShape(Circle())
      #if JITTER
      .background(GeometryReader { g -> Color in Spot.button = g.frame(in: .global); return Color.clear })
      #endif
      .onHover { model.over = $0 }
      .help(status.mood.name + (status.model.isEmpty ? "" : " · " + status.model))
      .accessibilityElement().accessibilityLabel("Offhand: \(status.mood.name)").accessibilityAddTraits(.isButton)
      .accessibilityAction { model.press() }
  }

  var line: some View {
    // Your own words: the end of them is what matters. A message is always shown whole, on two lines if need be.
    Text(status.line).font(.system(size: 13)).foregroundStyle(.primary)
      .lineLimit(status.spoken ? 1 : 7).truncationMode(status.spoken ? .head : .tail)
      .fixedSize(horizontal: false, vertical: true)
      .frame(width: min(Look.longest - 26, ceil((status.line as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width) + 2), alignment: .leading)
      .padding(.horizontal, 13).padding(.vertical, 8)
      .modifier(Surface(shape: RoundedRectangle(cornerRadius: 16)))
      .background(GeometryReader { g in Color.clear.preference(key: Beside.self, value: g.size) })
      .transaction { $0.animation = nil }              // new words are simply there: a text that slides or stretches can't be read
  }

  /// "Can I ...?", and the answers to click. Anything else is typed into the field, or said.
  func asking(_ q: Question) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(q.text).font(.system(size: 13)).foregroundStyle(.primary).lineLimit(6).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
      if model.open { typing("What should I do?") }
      else {
        HStack(spacing: 6) {
          chip(q.always.isEmpty ? "Yes" : "Just this time", true) { model.answer("yes") }
          if !q.always.isEmpty { chip("Always", false) { model.answer("always") }.help("Never asks again about \(q.always)") }
          chip("Other…", false, model.press)
        }
      }
    }
    .frame(width: Look.longest - 26, alignment: .leading)
    .padding(.horizontal, 13).padding(.vertical, 10)
    .modifier(Surface(shape: RoundedRectangle(cornerRadius: 16)))
    .background(GeometryReader { g in Color.clear.preference(key: Beside.self, value: g.size) })
    .transaction { $0.animation = nil }
  }
  func chip(_ name: String, _ first: Bool, _ action: @escaping () -> Void) -> some View {
    Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(first ? Color.white : .primary)
      .padding(.horizontal, 11).padding(.vertical, 5).background(first ? Color.accentColor : Color.primary.opacity(0.09), in: Capsule()).contentShape(Capsule())
      .onTapGesture(perform: action).accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isButton).accessibilityAction(.default, action)
  }

  var field: some View {
    typing(status.busy ? "Say something new" : "Ask Offhand")
    .padding(.leading, 14).padding(.trailing, 5).frame(width: Look.field, height: 34)
    .modifier(Surface(shape: Capsule()))
    .background(GeometryReader { g in Color.clear.preference(key: Beside.self, value: g.size) })
  }
  func typing(_ hint: String) -> some View {
    HStack(spacing: 6) {
      TextField(hint, text: $model.draft)
        .textFieldStyle(.plain).font(.system(size: 13)).onSubmit(model.submit)
      if status.busy && model.draft.isEmpty { round("stop.fill", "Stop", .red, model.stop) }
      else { round("arrow.up", "Send", model.draft.allSatisfy(\.isWhitespace) ? .gray.opacity(0.35) : .accentColor, model.submit) }
    }
  }

  func round(_ symbol: String, _ name: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
    Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
      .frame(width: 24, height: 24).background(color, in: Circle()).contentShape(Circle())
      .onTapGesture(perform: action).help(name).accessibilityLabel(name).accessibilityAddTraits(.isButton)
  }
}

// MARK: - Showing you something

final class Sketch: ObservableObject {
  @Published var mark: Mark?
  @Published var drawn = 0.0                         // 0 to 1: the line is drawn, like by hand
}

/// Draws the mark over the whole screen.
struct Drawing: View {
  @ObservedObject var sketch: Sketch
  static let color = Color(red: 1, green: 0.42, blue: 0.12)       // seen well on light and on dark

  var body: some View {
    GeometryReader { screen in
      if let m = sketch.mark {
        let place = Drawing.label(m, in: screen.size)
        ZStack(alignment: .topLeading) {
          Color.clear
          if m.shape == "arrow" {
            line(Drawing.arrow(m, from: place)); line(Drawing.head(m, from: place), after: 0.75)
          } else {
            line(Path(roundedRect: m.ring, cornerRadius: min(m.ring.height, m.ring.width) / 2.4, style: .continuous))
          }
          if !m.text.isEmpty {
            Text(m.text).font(.system(size: 14, weight: .medium)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
              .frame(width: Drawing.width(m.text), alignment: .leading)
              .padding(.horizontal, 13).padding(.vertical, 8)
              .modifier(Surface(shape: RoundedRectangle(cornerRadius: 16)))
              .offset(x: place.minX, y: place.minY).opacity(sketch.drawn)
          }
        }
      }
    }
  }
  func line(_ path: Path, after: Double = 0) -> some View {
    let part = after == 0 ? sketch.drawn : max(0, (sketch.drawn - after) / (1 - after))
    return ZStack(alignment: .topLeading) {
      path.trim(from: 0, to: part).stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 6.5, lineCap: .round, lineJoin: .round))
      path.trim(from: 0, to: part).stroke(Drawing.color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
    }.shadow(color: .black.opacity(0.2), radius: 3, y: 1)
  }

  static func width(_ text: String) -> Double { min(240, ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium)]).width) + 2) }
  /// Where the words go: below the mark if there is room, otherwise above it, and always whole on the screen.
  static func label(_ m: Mark, in screen: CGSize) -> CGRect {
    let w = width(m.text) + 26, h = ceil((m.text as NSString).boundingRect(with: CGSize(width: width(m.text), height: 1000), options: .usesLineFragmentOrigin, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium)]).height) + 16
    let gap = m.shape == "arrow" ? 54.0 : 10.0, below = m.ring.maxY + gap + h < screen.height - 90        // not over the Dock
    var x = m.shape == "arrow" ? (m.x + 40 + w < screen.width ? m.x + 30 : m.x - 30 - w) : m.x - w / 2
    x = min(max(x, 10), screen.width - w - 10)
    return CGRect(x: x, y: below ? m.ring.maxY + gap : max(34, m.ring.minY - gap - h), width: w, height: h)
  }
  /// From the words to the edge of the thing, in a gentle curve.
  static func ends(_ m: Mark, from label: CGRect) -> (CGPoint, CGPoint, CGPoint) {
    let below = label.minY > m.y, start = CGPoint(x: min(max(m.x, label.minX + 20), label.maxX - 20), y: below ? label.minY - 5 : label.maxY + 5)
    let end = CGPoint(x: m.x, y: below ? m.y + m.h / 2 + 5 : m.y - m.h / 2 - 5)
    return (start, CGPoint(x: end.x + (start.x - end.x) * 0.05, y: (start.y * 2 + end.y) / 3), end)
  }
  static func arrow(_ m: Mark, from label: CGRect) -> Path {
    let (start, bend, end) = ends(m, from: label)
    return Path { $0.move(to: start); $0.addQuadCurve(to: end, control: bend) }
  }
  static func head(_ m: Mark, from label: CGRect) -> Path {
    let (_, bend, end) = ends(m, from: label), angle = atan2(end.y - bend.y, end.x - bend.x)
    func wing(_ turn: Double) -> CGPoint { CGPoint(x: end.x - 13 * cos(angle + turn), y: end.y - 13 * sin(angle + turn)) }
    return Path { $0.move(to: wing(0.55)); $0.addLine(to: end); $0.addLine(to: wing(-0.55)) }
  }
}

#if !RENDER_ONLY
/// The see-through window for it. It lets every click through, and tells the AI's tools whether you have clicked the right place.
@MainActor final class Guide {
  let files: Files, sketch = Sketch(), panel: NSPanel
  var until = Date.distantFuture, seen = ""
  init(_ files: Files) {
    self.files = files
    panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.ignoresMouseEvents = true
    panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    panel.sharingType = ProcessInfo.processInfo.environment["OFFHAND_BUTTON_RECORDABLE"] == "1" ? .readOnly : .none
    panel.contentView = NSHostingView(rootView: Drawing(sketch: sketch))
    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { _ in MainActor.assumeIsolated { self.clicked(NSEvent.mouseLocation) } }
  }
  func look() {
    if let m = Mark.read(files) {
      if m.id != seen { seen = m.id; show(m) }
      if !m.wait && Date() > until { files.remove("mark") }
    } else if sketch.mark != nil { hide() }
  }
  func show(_ m: Mark) {
    guard let screen = NSScreen.screens.first else { return }
    if panel.frame != screen.frame { panel.setFrame(screen.frame, display: true) }
    until = Date().addingTimeInterval(30)
    sketch.drawn = 0; sketch.mark = m; panel.orderFrontRegardless()
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { sketch.drawn = 1 }
    else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { withAnimation(.easeInOut(duration: 0.45)) { self.sketch.drawn = 1 } } }
  }
  func hide() { sketch.mark = nil; panel.orderOut(nil) }
  func clicked(_ p: NSPoint) {
    guard let m = sketch.mark, let screen = NSScreen.screens.first else { return }
    let inside = m.ring.contains(CGPoint(x: p.x, y: screen.frame.maxY - p.y))
    files.write("marked", files.text("marked") + "\n\(m.id) \(inside ? "in" : "out") \(Int(Date().timeIntervalSince1970 * 1000))\n")
    if inside { hide(); if !m.wait { files.remove("mark") } }
  }
}
#endif

#if JITTER
@MainActor enum Spot { static var button: CGRect? }
#endif

// MARK: - The panel on the screen

#if !RENDER_ONLY
/// Was this click or key made by the AI's tools? Then it isn't yours, and mustn't press or type anything here.
func isFromTools(_ event: NSEvent) -> Bool {
  guard let pid = event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID), pid > 0 else { return false }
  var name = [CChar](repeating: 0, count: 256)
  proc_name(pid_t(pid), &name, UInt32(name.count))
  let who = String(cString: name)
  return who == "osascript" || who.hasPrefix("elements-") || who == "System Events"
}

final class Panel: NSPanel {
  /// Only while you type into the field. A click on "Yes" must not take the keyboard away from the app that the AI is about to type into: the text
  /// went nowhere then, and the same question came again and again (26 December).
  var takesKeys = false
  override var canBecomeKey: Bool { takesKeys }
  override func sendEvent(_ event: NSEvent) {
    if [.leftMouseDown, .rightMouseDown, .keyDown].contains(event.type) && isFromTools(event) { return }
    super.sendEvent(event)
  }
}

/// Sees clicks and drags on the round button before SwiftUI does: a press opens the field, a drag moves the button.
final class Stage: NSHostingView<Corner> {
  weak var keeper: Keeper?
  var from: NSPoint?, moved = false
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  func onButton(_ event: NSEvent) -> Bool {
    let p = event.locationInWindow, edge = Look.room + Look.size / 2, m = rootView.model     // counted from the bottom left corner
    return hypot(p.x - (m.right ? edge : bounds.width - edge), p.y - (m.top ? bounds.height - edge : edge)) <= Look.size / 2
  }
  override func hitTest(_ point: NSPoint) -> NSView? {
    if let event = NSApp.currentEvent, [.leftMouseDown, .rightMouseDown].contains(event.type), onButton(event) { return self }
    return super.hitTest(point)
  }
  override func mouseDown(with event: NSEvent) {
    guard onButton(event) else { return super.mouseDown(with: event) }
    from = NSEvent.mouseLocation; moved = false
  }
  override func mouseDragged(with event: NSEvent) {
    guard let from, let keeper else { return super.mouseDragged(with: event) }
    let now = NSEvent.mouseLocation
    if moved || hypot(now.x - from.x, now.y - from.y) > 4 {
      moved = true
      keeper.move(by: NSSize(width: now.x - from.x, height: now.y - from.y)); self.from = now
    }
  }
  override func mouseUp(with event: NSEvent) {
    guard from != nil else { return super.mouseUp(with: event) }
    from = nil
    if moved { keeper?.keepPlace() } else { keeper?.press() }
  }
  override func rightMouseDown(with event: NSEvent) { if let menu = keeper?.menu() { NSMenu.popUpContextMenu(menu, with: event, for: self) } }
}

@MainActor final class Keeper: NSObject, NSWindowDelegate {
  let files: Files, launcher: pid_t, model = Model(), panel: Panel, stage: Stage, guide: Guide
  var anchor = NSPoint.zero                          // the bottom right corner of the round button
  var waiting: [Waiting] = [], since = Date.distantPast, asideUntil = Date.distantPast, told = "", ticks = 0, focus = false
  let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

  init(_ files: Files, _ launcher: pid_t) {
    self.files = files; self.launcher = launcher; guide = Guide(files)
    panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    stage = Stage(rootView: Corner(model: model))
    super.init()
    stage.keeper = self; panel.delegate = self
    panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
    panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    panel.sharingType = ProcessInfo.processInfo.environment["OFFHAND_BUTTON_RECORDABLE"] == "1" ? .readOnly : .none   // not in the AI's pictures
    panel.contentView = stage
    model.press = { [unowned self] in press() }
    model.submit = { [unowned self] in submit() }
    model.stop = { [unowned self] in stop() }
    model.answer = { [unowned self] words in waiting.append(Waiting(words: words, at: Date())); close() }
    anchor = place(savedPlace())
    fit(); look()
    NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in MainActor.assumeIsolated { self.fit() } }   // so that a quick click arrives
    let timer = Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { self.look() } }
    RunLoop.main.add(timer, forMode: .common)
  }

  // Where it is. The place is kept as the distance from the bottom right corner of the main screen.
  var screen: NSRect { (NSScreen.screens.first ?? NSScreen.main!).visibleFrame }
  func savedPlace() -> NSPoint {
    let n = files.text("../button-place").split(separator: " ").compactMap { Double($0) }
    return n.count == 2 ? NSPoint(x: n[0], y: n[1]) : NSPoint(x: 20, y: 20)
  }
  func place(_ gap: NSPoint) -> NSPoint {            // always whole on the screen
    NSPoint(x: min(max(screen.maxX - gap.x, screen.minX + Look.size), screen.maxX - 4), y: min(max(screen.minY + gap.y, screen.minY + 4), screen.maxY - Look.size - 4))
  }
  func move(by d: NSSize) { anchor = place(NSPoint(x: screen.maxX - anchor.x - d.width, y: anchor.y + d.height - screen.minY)); fit() }
  func keepPlace() { files.write("../button-place", "\(Int(screen.maxX - anchor.x)) \(Int(anchor.y - screen.minY))\n") }
  func fit() {
    let right = anchor.x - Look.size - 8 - Look.longest < screen.minX, top = anchor.y + Look.stage.height > screen.maxY
    if model.right != right { model.right = right }
    if model.top != top { model.top = top }
    let frame = NSRect(x: right ? anchor.x - Look.size - Look.room : anchor.x + Look.room - Look.stage.width,
                       y: top ? anchor.y + Look.size + Look.room - Look.stage.height : anchor.y - Look.room, width: Look.stage.width, height: Look.stage.height)
    if panel.frame != frame { panel.setFrame(frame, display: true) }
    let empty = !filled.contains { $0.contains(NSEvent.mouseLocation) }
    if panel.ignoresMouseEvents != empty && from == nil { panel.ignoresMouseEvents = empty }   // the rest of the window is only air: clicks go through
    tellPlace()
  }
  /// What can be seen of the window: the button, and the text or field beside it. On the screen, from the bottom left corner.
  var filled: [NSRect] {
    let button = NSRect(x: anchor.x - Look.size, y: anchor.y, width: Look.size, height: Look.size), b = model.beside
    guard b != .zero, model.open || !model.status.line.isEmpty else { return [button] }
    let y = model.top ? button.maxY - 5 - b.height : button.minY + 5
    return [button, NSRect(x: model.right ? button.maxX + 8 : button.minX - 8 - b.width, y: y, width: b.width, height: b.height)]
  }
  var from: NSPoint? { stage.from }
  /// The AI's tools read this, so that a click there goes to what is underneath: x y width height, from the top left corner.
  func tellPlace() {
    let f = filled.dropFirst().reduce(filled[0]) { $0.union($1) }, top = NSScreen.screens.first?.frame.maxY ?? 0
    let now = panel.isVisible ? "\(getpid()) \(Int(f.minX)) \(Int(top - f.maxY)) \(Int(f.width)) \(Int(f.height))\n" : "\(getpid())\n"
    if now != told { told = now; files.write("button", now) }
  }

  func look() {
    ticks += 1; aim(); guide.look()
    let over = kill(launcher, 0) != 0 && !files.has("bye")          // "bye": a single task is done, and its last words stay for a moment
    if ticks % 10 == 0 && (over || ticks > 36000 && files.has("bye") || !FileManager.default.fileExists(atPath: files.dir)) { close(); exit(0) }
    // The AI wants to click right here: out of the way for a moment.
    if files.has("aside") { files.remove("aside"); asideUntil = Date().addingTimeInterval(1.5); close(); panel.orderOut(nil); tellPlace() }
    else if !panel.isVisible && Date() > asideUntil { panel.orderFrontRegardless(); tellPlace() }
    if !waiting.isEmpty { waiting = files.stillWanted(waiting) }
    if let next = waiting.first, files.send(next.words, at: next.at) { waiting.removeFirst() }
    // No flicker: thinking, working and answering take turns quickly, so each emoji stays for a moment. The text is never late.
    var next = Status(files)
    let calm = [Mood.thinking, .working, .typing], old = model.status
    if next.mood != old.mood && calm.contains(next.mood) && calm.contains(old.mood) && Date().timeIntervalSince(since) < 0.8 { next.mood = old.mood }
    if next != old {
      let appears = next.mood != old.mood || next.line.isEmpty != old.line.isEmpty
      if next.mood != old.mood { since = Date() }
      if appears && !still { withAnimation(.easeInOut(duration: 0.15)) { model.status = next } } else { model.status = next }
    }
    if model.status.mood == .listening && !still && ticks % 12 == 0 { withAnimation(.easeInOut(duration: 1.1)) { model.breath.toggle() } }
    fit()
  }

  // What you do with it.
  func press() { model.open ? close() : openField() }
  func openField() {
    model.open = true; fit()
    panel.takesKeys = true; panel.makeKeyAndOrderFront(nil)
    if !files.has("../listening") { files.write("../listening", "\(getpid())\n") }   // the AI's tools hold still while you type
    focus = true; aim()
  }
  /// The field is only there a moment after it was asked for, so this is tried until it works.
  func aim() {
    guard focus, model.open, let field = find(stage) else { return }
    focus = false; panel.makeFirstResponder(field)
    field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
  }
  func find(_ view: NSView) -> NSTextField? {
    if let f = view as? NSTextField, f.isEditable { return f }
    for v in view.subviews { if let f = find(v) { return f } }
    return nil
  }
  func close() {
    if files.text("../listening") == "\(getpid())" { files.remove("../listening") }
    panel.takesKeys = false
    guard model.open || panel.isKeyWindow else { return }
    model.open = false; fit()
    if panel.isKeyWindow { panel.orderOut(nil); if Date() > asideUntil { panel.orderFrontRegardless() } }   // gives the keyboard back
  }
  func submit() {
    let words = model.draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !words.isEmpty else { return }
    model.draft = ""; waiting.append(Waiting(words: words, at: Date())); close()
  }
  func stop() { waiting = []; files.stop(); close() }
  func windowDidResignKey(_ notification: Notification) { close() }     // you clicked somewhere else; what you typed is kept

  func menu() -> NSMenu {
    let menu = NSMenu(); menu.autoenablesItems = false
    func add(_ title: String, _ action: Selector, _ on: Bool = true) { let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self; i.isEnabled = on; menu.addItem(i) }
    if model.status.listening { add("Stop Listening", #selector(deaf)) } else { add("Listen Hands-Free", #selector(listen)) }
    add("Stop Task", #selector(stopTask), model.status.busy)
    add("New Conversation", #selector(fresh), !model.status.busy)
    menu.addItem(.separator())
    add("Restart Offhand", #selector(restart), !model.status.busy)
    add("Quit Offhand", #selector(quit), !model.status.busy)
    return menu
  }
  @objc func listen() { files.listen(true) }
  @objc func deaf() { files.listen(false) }
  @objc func stopTask() { stop() }
  @objc func fresh() { waiting.append(Waiting(words: "/new", at: Date())) }
  @objc func restart() { waiting.append(Waiting(words: "/restart", at: Date())) }
  @objc func quit() { waiting.append(Waiting(words: "/quit", at: Date())) }
}
#endif

// MARK: - Start

@main struct Main {
  @MainActor static func main() {
    let arguments = Array(CommandLine.arguments.dropFirst()), app = NSApplication.shared
    if arguments.first == "--do", let dir = arguments.last {
      let files = Files(dir: dir)
      switch arguments[1] {
      case "stop": files.stop()
      case "listen": files.listen(true)
      case "deaf": files.listen(false)
      case "wanted":                                   // seconds ago: what of this is still wanted?
        print(files.stillWanted(arguments[2].split(separator: " ").map { Waiting(words: String($0), at: Date().addingTimeInterval(-(Double($0) ?? 0))) }).map(\.words).joined(separator: " "))
      default: print(files.send(arguments[2]) ? "sent" : "waits")
      }
      return
    }
    if arguments.first == "--render" { app.setActivationPolicy(.prohibited); render(arguments); return }
    if arguments.first == "--sketch" { app.setActivationPolicy(.prohibited); sketch(arguments); return }
    #if RENDER_ONLY
    print("This build can't show the button."); exit(3)
    #else
    if !(ProcessInfo.processInfo.environment["OFFHAND_LISTEN_TEST"] ?? "").isEmpty { print("REFUSED: a test wanted to show the button"); exit(3) }
    guard arguments.count == 2, let launcher = pid_t(arguments[1]) else { print("usage: button RUN_DIR LAUNCHER_PID"); exit(2) }
    app.setActivationPolicy(.accessory)               // no icon in the Dock
    let menu = NSMenu(), edit = NSMenuItem(), items = NSMenu()      // so that Cmd+V and the like work in the field
    for (title, action, key) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] { items.addItem(withTitle: title, action: action, keyEquivalent: key) }
    edit.submenu = items; menu.addItem(edit); app.mainMenu = menu
    let keeper = Keeper(Files(dir: arguments[0]), launcher)
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      if event.keyCode == 53 { MainActor.assumeIsolated { keeper.close() }; return nil }     // Esc
      return event
    }
    #if JITTER                                        // only in a test build: does the button hold still while the text changes?
    var seen: [String: Int] = [:], order: [String] = [], began = Date(), step = 0
    let run = keeper.files
    let texts = ["Opening Safari", "I opened YouTube, and the first jazz video is playing.", "(1/2) In 1783, Louis-Sébastien Lenormand demonstrated a parachute by jumping from a tower in France. He wanted to help people escape from burning buildings.", "(2/2) Done.", "", "Yes."]
    Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in MainActor.assumeIsolated {
      let t = Date().timeIntervalSince(began)
      if t > 0.6 + Double(step) * 0.7 {
        if step >= 12 { print("places of the button: \(order.map { "\($0) (\(seen[$0]!))" }.joined(separator: ", "))"); exit(0) }
        run.write("busy", "1"); run.write("phase", ["working", "typing", "thinking"][step % 3]); run.write("said", texts[step % texts.count]); step += 1
      }
      if t > 0.5, let f = Spot.button {
        let at = "\(Int((keeper.panel.frame.minX + f.minX).rounded())),\(Int((keeper.panel.frame.maxY - f.maxY).rounded()))"
        if seen[at] == nil { order.append(at) }
        seen[at, default: 0] += 1
      }
    } }
    #endif
    #if PROBE                                         // only in a test build: opens the field, types, sends, and says how it went
    func front() -> String { NSWorkspace.shared.frontmostApplication?.localizedName ?? "?" }
    func after(_ s: Double, _ what: @escaping @MainActor () -> Void) { Timer.scheduledTimer(withTimeInterval: s, repeats: false) { _ in MainActor.assumeIsolated { what() } } }
    let before = front()
    after(1.0) { keeper.press() }
    after(1.4) {
      let editor = keeper.panel.firstResponder as? NSTextView
      editor?.insertText("open Notes", replacementRange: NSRange(location: NSNotFound, length: 0))
      print("keyboard: \(keeper.panel.isKeyWindow), field: \(editor != nil), text: \(keeper.model.draft), tools hold still: \(keeper.files.has("../listening")), front stays: \(front() == before)")
    }
    after(1.6) { keeper.submit() }
    after(2.1) { print("sent: \(keeper.files.text("voice-task")), closed: \(!keeper.model.open), keyboard back: \(!keeper.panel.isKeyWindow), tools go on: \(!keeper.files.has("../listening")), front stays: \(front() == before)"); exit(0) }
    #endif
    // Not app.run(): that would put this in front of the app you're in. The listening box does it the same way.
    while true {
      if let event = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.1), inMode: .default, dequeue: true) { app.sendEvent(event) }
      app.updateWindows()
    }
    #endif
  }

  /// Draws a mark over a made-up window, for tests:  button --sketch FILE.png RUN_DIR [dark]
  @MainActor static func sketch(_ arguments: [String]) {
    let dark = arguments.contains("dark"), s = Sketch(); s.mark = Mark.read(Files(dir: arguments[2])); s.drawn = 1
    let scene = ZStack(alignment: .topLeading) {
      dark ? Color(white: 0.10) : Color(red: 0.86, green: 0.89, blue: 0.94)
      RoundedRectangle(cornerRadius: 12).fill(dark ? Color(white: 0.17) : .white).frame(width: 470, height: 300).offset(x: 65, y: 34)
      ForEach(0..<4) { i in RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.28)).frame(width: 110, height: 26).offset(x: 85, y: 64 + Double(i) * 44) }
      RoundedRectangle(cornerRadius: 6).fill(Color.gray.opacity(0.16)).frame(width: 290, height: 210).offset(x: 225, y: 64)
      Drawing(sketch: s)
    }.frame(width: 600, height: 420)
    picture(scene, dark, to: arguments[1])
  }
  @MainActor static func picture<V: View>(_ scene: V, _ dark: Bool, to file: String) {
    let view = NSHostingView(rootView: scene)
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless], backing: .buffered, defer: true)   // never shown
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = view; view.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
    view.cacheDisplay(in: view.bounds, to: picture)
    try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
  }

  /// Draws it on a piece of a quiet desktop.
  @MainActor static func render(_ arguments: [String]) {
    let model = Model(), dark = arguments.contains("dark")
    model.status = Status(Files(dir: arguments[2])); model.open = arguments.contains("open"); model.right = arguments.contains("right"); model.top = arguments.contains("top")
    if arguments.count > 3, let words = arguments.dropFirst(3).last, !["dark", "open", "right", "top"].contains(words) { model.draft = words }
    let scene = Corner(model: model).frame(width: 400, height: 132, alignment: Alignment(horizontal: model.right ? .leading : .trailing, vertical: model.top ? .top : .bottom))
      .background(LinearGradient(colors: dark ? [Color(red: 0.16, green: 0.18, blue: 0.27), Color(red: 0.09, green: 0.10, blue: 0.15)] : [Color(red: 0.80, green: 0.86, blue: 0.94), Color(red: 0.90, green: 0.89, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
    picture(scene, dark, to: arguments[1])
  }
}
