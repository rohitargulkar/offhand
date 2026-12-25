// Reads the names of the buttons, links and fields in an app, and presses one by its name, through macOS's
// Accessibility interface. lib/mac-mcp.js runs it, once for each question; it needs the same permission as clicking.
//   elements at PID X Y                     what is at this point of the screen, and in what kind of window (PID 0: whatever is on top)
//   elements focus PID                      what has the keyboard, and which button Return would press
//   elements cursor PID                     only the first part of that, quickly: what has the keyboard, and where it is
//   elements list PID                       everything in the front window that can be pressed or typed into
//   elements press PID ROLE NAME X Y        press that one, if it is still there under this name, within 40 points of X, Y
//   elements front PID                      bring the app to the front again (after a question)
// It prints one line of JSON; "error" is there if something went wrong. A password is never read.
// The idea of pressing by name, and of checking the element again right before, comes from Open Skydive (see THIRD-PARTY.md).
import AppKit
import ApplicationServices

let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox"]
let pressRoles: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXMenuButton", "AXPopUpButton", "AXLink",
                               "AXDisclosureTriangle", "AXMenuBarItem", "AXTab", "AXSwitch"]
let started = Date()
func late(_ seconds: Double) -> Bool { Date().timeIntervalSince(started) > seconds }   // a slow app must not hold everything up

var sent = false   // has the press gone out?
func stopped() -> Bool {   // the emergency stop, as in lib/mac-mcp.js
  guard let file = ProcessInfo.processInfo.environment["OFFHAND_STOP_FILE"], !file.isEmpty else { return false }
  return FileManager.default.fileExists(atPath: file)
}

struct Node {
  let ref: AXUIElement
  func get(_ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(ref, name as CFString, &v) == .success ? v : nil
  }
  func text(_ name: String) -> String {
    guard let v = get(name) else { return "" }
    let s = (v as? String) ?? (v as? URL)?.absoluteString ?? (v as? NSNumber)?.stringValue ?? ""
    return s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
  }
  func node(_ name: String) -> Node? {
    guard let v = get(name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return Node(ref: v as! AXUIElement)
  }
  func nodes(_ name: String) -> [Node] { ((get(name) as? [AXUIElement]) ?? []).map(Node.init) }
  var role: String { text(kAXRoleAttribute) }
  var children: [Node] { nodes(kAXChildrenAttribute) }
  var parent: Node? { node(kAXParentAttribute) }
  var secure: Bool { text(kAXSubroleAttribute) == "AXSecureTextField" }
  var enabled: Bool { (get(kAXEnabledAttribute) as? Bool) ?? true }
  var frame: CGRect? {
    guard let p = get(kAXPositionAttribute), let s = get(kAXSizeAttribute),
          CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var o = CGPoint.zero, z = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &o); AXValueGetValue(s as! AXValue, .cgSize, &z)
    return CGRect(origin: o, size: z)
  }
  var actions: [String] {
    var names: CFArray?
    return AXUIElementCopyActionNames(ref, &names) == .success ? (names as? [String] ?? []) : []
  }
  var pressable: Bool { pressRoles.contains(role) }
  // What a person would call it. Web buttons often have only the text inside them.
  var name: String {
    for a in [kAXTitleAttribute, kAXDescriptionAttribute, "AXPlaceholderValue"] { let s = text(a); if !s.isEmpty { return String(s.prefix(200)) } }
    if let t = node(kAXTitleUIElementAttribute) { let s = t.text(kAXValueAttribute); if !s.isEmpty { return String(s.prefix(200)) } }
    if role == "AXStaticText" { return String(text(kAXValueAttribute).prefix(200)) }
    return textRoles.contains(role) ? text(kAXHelpAttribute) : String(texts(of: self, most: 6).joined(separator: " ").prefix(200))
  }
}

func texts(of top: Node, most: Int) -> [String] {   // the written words inside it
  var out: [String] = [], stack = [top], seen = 0
  while let n = stack.popLast(), out.count < most, seen < 400, !late(1.2) {
    seen += 1
    if n.role == "AXStaticText" { let s = n.text(kAXValueAttribute); if !s.isEmpty { out.append(String(s.prefix(200))) } }
    else if n.role == "AXImage" { let s = n.text(kAXDescriptionAttribute); if !s.isEmpty { out.append(String(s.prefix(80))) } }
    stack.append(contentsOf: n.children.reversed())
  }
  return out
}

func windows(_ app: Node) -> [Node] {   // the one in use first, then dialogs and open menus
  var out: [Node] = []
  func add(_ n: Node?) { if let n = n, !out.contains(where: { CFEqual($0.ref, n.ref) }) { out.append(n) } }
  add(app.node(kAXFocusedWindowAttribute) ?? app.node(kAXMainWindowAttribute) ?? app.nodes(kAXWindowsAttribute).first)
  for w in app.nodes(kAXWindowsAttribute) where w.text(kAXSubroleAttribute).hasSuffix("Dialog") { add(w) }
  for m in app.children where m.role == "AXMenu" { add(m) }
  if let bar = app.node(kAXMenuBarAttribute) {
    for item in bar.children where (item.get(kAXSelectedAttribute) as? Bool) == true { for m in item.children { add(m) } }
  }
  return out
}

// Where this happens: the window's title, the web page's title and address, and the words of a dialog, or the first ones of the window.
func about(_ window: Node?, near: Node?) -> [String: Any] {
  guard let window = window else { return [:] }
  var out: [String: Any] = ["window": String(window.text(kAXTitleAttribute).prefix(200))]
  var page: Node?, sheet: Node?, n = near
  for _ in 0..<40 {
    guard let m = n, !late(2) else { break }
    let r = m.role
    if r == "AXWebArea" { page = page ?? m }
    if r == "AXSheet" || m.text(kAXSubroleAttribute).hasSuffix("Dialog") { sheet = sheet ?? m }
    if r == "AXWindow" { break }
    n = m.parent
  }
  if let p = page { out["page"] = String((p.text(kAXTitleAttribute) + " " + p.text(kAXURLAttribute)).prefix(400)) }
  out["dialog"] = sheet != nil
  out["words"] = String(texts(of: sheet ?? page ?? window, most: 40).joined(separator: " | ").prefix(1500))
  return out
}

struct Found { let node: Node; let role: String; let name: String; let frame: CGRect }
func everything(_ app: Node) -> (found: [Found], window: Node?, cut: Bool) {
  let all = windows(app)
  var out: [Found] = [], seen = 0
  for w in all {
    let area = w.role == "AXMenu" ? nil : w.frame
    var stack = [w]
    while let n = stack.popLast() {
      seen += 1
      if seen > 4000 || out.count >= 300 || late(2.5) { return (out, all.first, true) }
      let role = n.role, frame = n.frame
      if let f = frame, let a = area, f.width > 0, f.height > 0, !f.intersects(a) { continue }   // scrolled out of sight
      if textRoles.contains(role) || pressRoles.contains(role), let f = frame, f.width > 0, f.height > 0,
         area?.contains(CGPoint(x: f.midX, y: f.midY)) ?? true {
        let name = n.name
        if !name.isEmpty || textRoles.contains(role) { out.append(Found(node: n, role: role, name: name, frame: f)) }
        if role != "AXPopUpButton" && role != "AXMenuItem" { continue }   // what is inside a button belongs to it
      }
      stack.append(contentsOf: n.children.reversed())
    }
  }
  return (out, all.first, false)
}
func describe(_ f: Found) -> [String: Any] {
  var d: [String: Any] = ["role": f.role, "name": f.name, "x": f.frame.midX, "y": f.frame.midY, "w": f.frame.width, "h": f.frame.height, "enabled": f.node.enabled]
  if f.node.secure { d["secure"] = true }
  else if textRoles.contains(f.role) || f.role == "AXCheckBox" || f.role == "AXRadioButton" || f.role == "AXPopUpButton" {
    let v = f.node.text(kAXValueAttribute); if !v.isEmpty { d["value"] = String(v.prefix(60)) }
  }
  return d
}

func answer(_ args: [String]) -> [String: Any] {
  guard args.count >= 2, let pid = Int32(args[1]) else { return ["error": "usage"] }
  var app = Node(ref: pid == 0 ? AXUIElementCreateSystemWide() : AXUIElementCreateApplication(pid))
  AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.7)   // for everything this program asks
  if args[0] != "front" {
    guard AXIsProcessTrusted() || pid == getpid() else { return ["error": "permission"] }
    AXUIElementSetAttributeValue(app.ref, "AXManualAccessibility" as CFString, kCFBooleanTrue)   // apps made with Electron only then have names
  }
  switch args[0] {
  case "at":
    guard args.count == 4, let x = Float(args[2]), let y = Float(args[3]) else { return ["error": "usage"] }
    var hit: AXUIElement?
    guard AXUIElementCopyElementAtPosition(app.ref, x, y, &hit) == .success, let ref = hit else { return ["error": "nothing there"] }
    var chain: [[String: Any]] = [], n: Node? = Node(ref: ref), window: Node?
    let first = n
    var owner: pid_t = 0
    if pid == 0, AXUIElementGetPid(ref, &owner) == .success { app = Node(ref: AXUIElementCreateApplication(owner)) }
    for i in 0..<40 {   // a click on the words of a button is a click on the button
      guard let m = n, !late(1.5) else { break }
      let role = m.role
      if role == "AXWindow" { window = m; break }
      if i < 6 && (i == 0 || m.pressable || textRoles.contains(role)) { chain.append(["role": role, "name": m.name, "secure": m.secure]) }
      n = m.parent
    }
    return about(window ?? windows(app).first, near: first).merging(["chain": chain]) { a, _ in a }
  case "focus":
    let f = app.node(kAXFocusedUIElementAttribute), w = windows(app).first
    var out = about(w, near: f)
    if let f = f { out["role"] = f.role; out["name"] = f.name; out["secure"] = f.secure }
    let sheet = w?.children.first { $0.role == "AXSheet" }
    if let b = sheet?.node(kAXDefaultButtonAttribute) ?? w?.node(kAXDefaultButtonAttribute) { out["button"] = b.name }
    return out
  case "cursor":
    guard let f = app.node(kAXFocusedUIElementAttribute) else { return ["error": "nothing"] }
    var out: [String: Any] = ["role": f.role, "name": textRoles.contains(f.role) || pressRoles.contains(f.role) ? f.name : ""]
    out["window"] = (app.node(kAXFocusedWindowAttribute) ?? app.node(kAXMainWindowAttribute))?.text(kAXTitleAttribute) ?? ""
    if let r = f.frame { out["x"] = Int(r.midX); out["y"] = Int(r.midY) }
    return out
  case "list":
    let all = everything(app)
    return ["window": all.window?.text(kAXTitleAttribute) ?? "", "items": all.found.map(describe), "cut": all.cut]
  case "press":
    guard args.count == 6, let x = Double(args[4]), let y = Double(args[5]) else { return ["error": "usage"] }
    func away(_ f: Found) -> Double { hypot(f.frame.midX - x, f.frame.midY - y) }
    let same = everything(app).found.filter { $0.role == args[2] && $0.name == args[3] && away($0) <= 40 }.min { away($0) < away($1) }
    guard let f = same else { return ["error": "changed"] }
    guard f.node.enabled else { return ["error": "disabled"] }
    if textRoles.contains(f.role) {
      return AXUIElementSetAttributeValue(f.node.ref, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success ? ["done": "focus"]
        : ["click": true, "x": f.frame.midX, "y": f.frame.midY]
    }
    guard f.node.actions.contains(kAXPressAction) else { return ["click": true, "x": f.frame.midX, "y": f.frame.midY] }
    if stopped() { return ["error": "stopped"] }   // finding it may have taken a moment
    sent = true
    // Once the press has been sent, only these answers prove that nothing happened. Any other error, such as no answer
    // in time because a dialog opened, may come after the press has worked. It must never lead to a second one.
    let result = AXUIElementPerformAction(f.node.ref, kAXPressAction as CFString)
    switch result {
    case .success: return ["done": "press"]
    case .actionUnsupported, .notImplemented: return ["click": true, "x": f.frame.midX, "y": f.frame.midY]
    default: return ["done": "unsure", "code": Int(result.rawValue)]
    }
  case "front":
    guard let a = NSRunningApplication(processIdentifier: pid) else { return ["error": "gone"] }
    return ["done": a.activate() ? "front" : "asked"]
  default: return ["error": "usage"]
  }
}
func json(_ d: [String: Any]) -> String {
  (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{\"error\":\"json\"}"
}

#if !FIXTURE
@main struct Main { static func main() {
  DispatchQueue.global().asyncAfter(deadline: .now() + 4) { print(sent ? "{\"done\":\"unsure\"}" : "{\"error\":\"too slow\"}"); fflush(stdout); exit(1) }   // never hold everything up
  print(json(answer(Array(CommandLine.arguments.dropFirst())))) } }
#endif
