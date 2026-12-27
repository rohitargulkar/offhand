// Part of elements-test.sh: a window of its own for lib/elements.swift to read. It is fully see-through, lets the mouse
// through and lies outside the screen, and this program can't come to the front or take the keyboard. A program may read its own windows without any permission.
import AppKit
final class Hits: NSObject { var names: [String] = []; @objc func hit(_ b: NSButton) { names.append(b.title) } }
// A row of browser tabs as macOS describes one: each tab has a close button of its own, except the narrow one. "Asks" doesn't go when it is asked to.
final class Part: NSAccessibilityElement { var press: () -> Void = {}; override func accessibilityPerformPress() -> Bool { press(); return true } }
final class Strip: NSView {
  var titles = ["Otters", "Jazz", "Jazz", "Asks", "Narrow", "Mail"], parts: [Part] = []
  func build() {
    parts = titles.enumerated().map { i, t in
      let tab = Part(); tab.setAccessibilityRole(.radioButton); tab.setAccessibilitySubrole(.tabButtonSubrole); tab.setAccessibilityLabel(t); tab.setAccessibilityParent(self); tab.setAccessibilityValue(i == 1 ? 1 : 0)
      let close = Part(); close.setAccessibilityRole(.button); close.setAccessibilityLabel("Close"); close.setAccessibilityParent(tab)
      close.press = { [weak self] in guard let self, t != "Asks" else { return }; self.titles.remove(at: i); self.build() }
      let mute = Part(); mute.setAccessibilityRole(.button); mute.setAccessibilityLabel("Mute tab"); mute.setAccessibilityParent(tab)
      tab.setAccessibilityChildren(t == "Narrow" ? [] : [mute, close]); return tab
    }
    setAccessibilityElement(true); setAccessibilityRole(.tabGroup); setAccessibilityChildren(parts)
  }
}
@main struct Fixture {
  static func main() {
    let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
    let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
    w.title = "Checkout"
    let done = Hits()
    // A menu bar as macOS describes one, with the Apple menu first
    func part(_ role: NSAccessibility.Role, _ title: String, _ inside: [Part] = [], _ on: Bool = true) -> Part {
      let p = Part(); p.setAccessibilityRole(role); p.setAccessibilityTitle(title); p.setAccessibilityEnabled(on); p.setAccessibilityChildren(inside); inside.forEach { $0.setAccessibilityParent(p) }
      p.press = { done.names.append(title) }; return p
    }
    func menu(_ role: NSAccessibility.Role, _ title: String, _ items: [Part]) -> Part { part(role, title, [part(.menu, "", items)]) }
    func command(_ t: String, _ on: Bool = true) -> Part { part(.menuItem, t, [], on) }
    let bar = part(.menuBar, "", [menu(.menuBarItem, "Apple", [command("Restart…")]), menu(.menuBarItem, "File", [command("New Note"), menu(.menuItem, "Export", [command("PDF…")]), command("Save", false), command("Twin"), command("Twin")])])
    let hits = Hits(), v = w.contentView!
    func add(_ x: NSView, _ y: CGFloat) { x.frame = NSRect(x: 20, y: y, width: 200, height: 24); v.addSubview(x) }
    for (i, t) in ["Search", "Pay now", "Search"].enumerated() { add(NSButton(title: t, target: hits, action: #selector(Hits.hit(_:))), CGFloat(300 - i * 60)) }
    let off = NSButton(title: "Disabled", target: hits, action: #selector(Hits.hit(_:))); off.isEnabled = false; add(off, 120)
    let field = NSTextField(string: "a@example.com"); field.setAccessibilityLabel("Email"); add(field, 80)
    let secret = NSSecureTextField(string: "hunter2"); secret.setAccessibilityLabel("Password"); add(secret, 40)
    add(NSTextField(labelWithString: "Total due: $42.00"), 10)
    let strip = Strip(); add(strip, 340); strip.build()
    let shelf = NSView(); add(shelf, 370); shelf.setAccessibilityElement(true); shelf.setAccessibilityRole(.group); shelf.setAccessibilityChildren([bar]); bar.setAccessibilityParent(shelf)
    w.alphaValue = 0; w.ignoresMouseEvents = true; w.setFrameOrigin(NSPoint(x: -3000, y: -3000)); w.orderBack(nil)
    let node = Node(ref: AXUIElementCreateApplication(getpid()))
    Thread.detachNewThread {
      func say(_ k: String, _ v: Any) { print(k + "\t" + "\(v)") }
      let me = String(getpid())
      say("windows", node.nodes(kAXWindowsAttribute).count)
      say("list", json(answer(["list", me])))
      let all = everything(node).found, search = all.filter { $0.name == "Search" }
      func press(_ f: Found?, _ name: String? = nil, _ dx: Double = 0) -> String {
        guard let f = f else { return "none" }
        return json(answer(["press", me, f.role, name ?? f.name, "\(Double(f.frame.midX) + dx)", "\(Double(f.frame.midY))"]))
      }
      setenv("OFFHAND_STOP_FILE", CommandLine.arguments[0], 1); say("stopped", press(search.last)); unsetenv("OFFHAND_STOP_FILE")
      say("press", press(search.last)); say("renamed", press(search.last, "Send")); say("moved", press(search.last, nil, 90))
      say("disabled", press(all.first { $0.name == "Disabled" }))
      if let p = all.first(where: { $0.name == "Pay now" }) { say("at", json(answer(["at", me, "\(Double(p.frame.midX))", "\(Double(p.frame.midY))"]))) }
      say("focus", json(answer(["focus", me])))
      say("tabs", json(answer(["tabs", me]))); setenv("OFFHAND_STOP_FILE", CommandLine.arguments[0], 1); say("tabstop", json(answer(["closetabs", me, "Mail"]))); unsetenv("OFFHAND_STOP_FILE")
      say("close", json(answer(["closetabs", me, "Otters", "Jazz", "Narrow", "Gone"]))); say("asks", json(answer(["closetabs", me, "Asks", "Mail"])))
      say("other", json(answer(["list", "1"])))
      func find(_ n: Node, _ deep: Int) -> Node? { if n.role == "AXMenuBar" { return n }; if deep > 0 { for c in n.children { if let f = find(c, deep - 1) { return f } } }; return nil }
      let shown = node.nodes(kAXWindowsAttribute).first.flatMap { find($0, 4) }
      say("apple", json(menuCommand(shown, "Apple > Restart", true)))
      say("menus", json(menuCommand(shown, "", false))); say("inmenu", json(menuCommand(shown, "file", false))); say("find", json(menuCommand(shown, "File > export > pdf", false)))
      say("grey", json(menuCommand(shown, "File > Save", true))); say("twin", json(menuCommand(shown, "File > Twin", true))); say("nothere", json(menuCommand(shown, "File > Burn", true)))
      setenv("OFFHAND_STOP_FILE", CommandLine.arguments[0], 1); say("menustop", json(menuCommand(shown, "File > New Note", true))); unsetenv("OFFHAND_STOP_FILE")
      say("choose", json(menuCommand(shown, "File > New Note", true)))
      DispatchQueue.main.async { say("chosen", done.names); say("hits", hits.names); say("visible", w.alphaValue > 0 || w.isKeyWindow || app.isActive); fflush(stdout); exit(0) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) { print("timeout"); exit(3) }
    app.run()
  }
}
