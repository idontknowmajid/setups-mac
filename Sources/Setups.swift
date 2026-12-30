// Setups: a visual front end for restore.js and save.js in ~/Library/Application Support/Work Setup. Works without Claude.
// The look follows the "Mac workspace launcher storyboard" (8 frames).
import SwiftUI
import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine
import ServiceManagement

let dir = ProcessInfo.processInfo.environment["SETUPS_DIR"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Work Setup") // SETUPS_DIR: another data folder, for example the sample one
let args = CommandLine.arguments
func arg(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

// MARK: saved setups
struct Win: Codable, Equatable {
  var name, app: String?; var monitor: String; var desktop: Int?; var profile: String?
  var dx, dy, width, height: Double; var activeTab: Int?; var tabs: [String]?; var reuse: Bool?; var chat: String? // chat: an extra Claude window with this chat
  var urls: [String] { tabs ?? [] }
  var front: Int { max(0, min(urls.count - 1, (activeTab ?? 1) - 1)) }
  mutating func move(_ a: Int, _ b: Int) { guard var t = tabs, t.indices.contains(a), t.indices.contains(b), a != b else { return }
    let f = front; t.insert(t.remove(at: a), at: b); tabs = t
    activeTab = 1 + (f == a ? b : f - (f > a ? 1 : 0) + (f - (f > a ? 1 : 0) >= b ? 1 : 0)) }
  mutating func drop(_ i: Int) { guard var t = tabs, t.count > 1, t.indices.contains(i) else { return }; let f = front; t.remove(at: i); tabs = t; activeTab = max(1, min(t.count, f + 1 - (i < f ? 1 : 0))) }
}
struct Note: Codable, Equatable { var kind: String; var title, url, was, place: String? } // one difference between a snapshot and the setup it was compared with
struct Setup: Codable, Equatable {
  var base: String?; var changed: [Note]?; var closed: [String]? // only in snapshots
  var title, icon: String?; var savedAt: String; var desktops: [String: Int]; var profiles: [String: String]; var windows: [Win]; var apps: [Win]?
  var all: [Win] { windows + (apps ?? []) }
  var tabCount: Int { windows.reduce(0) { $0 + $1.urls.count } }
  var monitor: String { desktops.keys.first ?? "External display" }
  var count: String { plural(all.count, "window") + ", " + plural(tabCount, "tab") }
  mutating func edit(_ i: Int, _ f: (inout Win) -> Void) { if i < windows.count { f(&windows[i]) } else if apps != nil, i - windows.count < apps!.count { f(&apps![i - windows.count]) } }
}
struct Saved: Equatable { var file: URL; var setup: Setup; var main: Bool { file.lastPathComponent == "setup.json" }; var name: String { setup.title ?? "Work" }; var snap: Bool { file.deletingLastPathComponent().lastPathComponent == "snapshots" }
  static func list() -> [Saved] { all() + snaps() } // setups first, then snapshots, newest first
  static func snaps() -> [Saved] { ((try? FileManager.default.contentsOfDirectory(at: dir.appendingPathComponent("snapshots"), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }.compactMap { f in read(f).map { Saved(file: f, setup: $0) } } }
  static func read(_ f: URL) -> Setup? { (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode(Setup.self, from: $0) } }
  static func all() -> [Saved] { // setup.json is Work; setups made with New setup are setup-<name>.json with a title inside
    let first = dir.appendingPathComponent("setup.json"), fs = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }
    let more = fs.filter { $0.lastPathComponent.hasPrefix("setup-") && $0.pathExtension == "json" && $0.lastPathComponent != "setup-new.json" }
    return (read(first).map { [Saved(file: first, setup: $0)] } ?? []) + more.compactMap { f in read(f).flatMap { $0.title == nil ? nil : Saved(file: f, setup: $0) } }
  }
}
func plural(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }
struct Change: Decodable { var i: Int; var kind: String; var url, was, title: String?; var dx, dy, width, height: Double? }
struct Step { var state = 0, tabs = 0 } // 0 waiting, 1 opening, 2 in place, 3 needs a look

// MARK: names, icons and colours
extension Color { init(_ h: UInt32) { self.init(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) } }
let ink = Color(0x1D1D1F), gray = Color(0x33353F), blue = Color(0x0066E0), soft = Color(0xF4F4F6)
struct Look { var name: String, icon: String, a: UInt32, b: UInt32 }
let siteTable: [(String, Look)] = {
  let sky: (UInt32, UInt32) = (0x5CB8FF, 0x1D74E8), blu: (UInt32, UInt32) = (0x3BA4FF, 0x0A62D8), red: (UInt32, UInt32) = (0xFF8178, 0xDB3A30), yel: (UInt32, UInt32) = (0xFFD65A, 0xE9A800),
      grn: (UInt32, UInt32) = (0x5BD97A, 0x1E9E46), drk: (UInt32, UInt32) = (0x55565C, 0x1E1F23), pur: (UInt32, UInt32) = (0x7D8BFF, 0x3D45D6), org: (UInt32, UInt32) = (0xFFA76B, 0xDF5B26), tea: (UInt32, UInt32) = (0x5FD6D0, 0x12908F), pnk: (UInt32, UInt32) = (0xFF8CC0, 0xD63A84)
  func l(_ h: String, _ n: String, _ i: String, _ c: (UInt32, UInt32)) -> (String, Look) { (h, Look(name: n, icon: i, a: c.0, b: c.1)) }
  return [l("stripe.com", "Stripe", "creditcard", pur), l("chatgpt.com", "ChatGPT", "bubble.left", drk), l("claude.ai", "Claude", "sparkle", org), l("salesiq.zoho", "SalesIQ", "bubble.left.and.bubble.right", grn),
    l("desk.zoho", "Zoho Desk", "tray.full", sky), l("mail.google", "Gmail", "envelope", red), l("outlook", "Outlook", "envelope", sky), l("slack.com", "Slack", "number", pnk),
    l("telegram", "Telegram", "paperplane", sky), l("whatsapp", "WhatsApp", "phone", grn), l("music.youtube", "YouTube Music", "music.note", red), l("youtube.com", "YouTube", "play.rectangle", red), l("spotify", "Spotify", "music.note", grn),
    l("atlassian", "Jira", "checklist", blu), l("translate.google", "Translate", "character.bubble", blu), l("docs.google", "Google Docs", "doc.text", blu),
    l("instagram", "Instagram", "camera", pnk), l("linkedin", "LinkedIn", "person.2", blu), l("amazon", "Amazon", "cart", yel)]
}()
func site(_ u: String) -> Look {
  if u.hasPrefix("file:") {
    let f = (URL(string: u)?.deletingPathExtension().lastPathComponent ?? "Page").replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
    return Look(name: f.prefix(1).uppercased() + f.dropFirst(), icon: "doc.on.doc", a: 0xFFD65A, b: 0xE9A800) }
  let host = URL(string: u)?.host ?? u
  return siteTable.first { host.contains($0.0) }?.1 ?? Look(name: host.replacingOccurrences(of: "www.", with: ""), icon: "safari", a: 0x3BA4FF, b: 0x0A62D8)
}
func look(_ w: Win) -> Look {
  if let a = w.app { return Look(name: w.chat == nil ? a : w.name ?? a, icon: w.chat == nil ? "sparkle" : "bubble.left.and.text.bubble.right", a: 0xFFA76B, b: 0xDF5B26) }
  var l = site(w.urls.isEmpty ? "" : w.urls[w.front])
  if w.urls.first?.hasPrefix("file:") == true, w.urls.count == 1, let n = w.name { l.name = n.replacingOccurrences(of: #"^(Desktop \d+|Built-in): "#, with: "", options: .regularExpression) }
  return l
}
func place(_ w: Win) -> String { w.desktop.map { "Desktop \($0)" } ?? "MacBook display" }
let setupIcons = ["briefcase", "pencil", "book", "moon", "star", "house", "gamecontroller", "airplane", "leaf"]

// MARK: which desktop is showing (same macOS call the scripts use)
@_silgen_name("CGSMainConnectionID") func CGSMainConnectionID() -> Int32
@_silgen_name("CGSCopyManagedDisplaySpaces") func CGSCopyManagedDisplaySpaces(_ c: Int32) -> Unmanaged<CFArray>?
func screen(_ name: String) -> NSScreen? { NSScreen.screens.first { $0.localizedName == name } }
func showingDesktop(_ monitor: String) -> Int? {
  guard let n = screen(monitor)?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32, let id = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue(),
        let all = CGSCopyManagedDisplaySpaces(CGSMainConnectionID())?.takeRetainedValue() as? [[String: Any]] else { return nil }
  let uuid = CFUUIDCreateString(nil, id) as String
  guard let m = all.first(where: { $0["Display Identifier"] as? String == uuid }), let cur = (m["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int else { return nil }
  let desks = (m["Spaces"] as? [[String: Any]] ?? []).filter { $0["type"] as? Int == 0 }.compactMap { $0["ManagedSpaceID"] as? Int }
  return desks.firstIndex(of: cur).map { $0 + 1 }
}
// MARK: permissions (macOS shows the questions, only the user can answer them)
func mayControl(_ id: String, ask: Bool) -> Bool {
  var t = AEAddressDesc(); let d = Array(id.utf8)
  guard AECreateDesc(typeApplicationBundleID, d, d.count, &t) == noErr else { return false }; defer { AEDisposeDesc(&t) }
  return AEDeterminePermissionToAutomateTarget(&t, typeWildCard, typeWildCard, ask) == noErr
}
let controlled = ["com.google.Chrome", "com.apple.systemevents"]

// MARK: state
enum Phase: Equatable { case idle, away, checking, ready(Int, [String]), opening, askSave, saving, review, confirm, looking, wrap, closing, snapping, clearing, trouble(String), locked }
final class Model: ObservableObject {
  @Published var phase: Phase = .idle
  @Published var saved = Saved.list()
  @Published var pick = 0
  @Published var here = false              // the saved monitor is not connected, use this screen
  @Published var draft: Setup?            // edits that are not saved yet
  @Published var editing: Int?            // window whose tabs are being edited
  @Published var fresh: Setup?; @Published var ticks: Set<Int> = []; @Published var newName = ""; @Published var updating = false
  @Published var notes: [String] = []; @Published var live: Int?; @Published var steps: [Step] = []; @Published var stage = ""
  @Published var changes: [Change] = []; @Published var openIDs: [String] = []; @Published var otherWindows = 0
  @Published var searching = false; @Published var search = ""; @Published var link = ""; @Published var openTabs: [(String, String)] = []; @Published var showOpenTabs = false
  @Published var canPlace = AXIsProcessTrusted(); @Published var canBrowse = false
  @Published var weekdays = UserDefaults.standard.bool(forKey: "weekdays") { didSet { UserDefaults.standard.set(weekdays, forKey: "weekdays"); UserDefaults.standard.set(day(), forKey: "lastDay") } }
  var child: Process?, timer: Timer?, stopped = false
  var onBusy: (Bool) -> Void = { _ in }, banner: (String, String) -> Void = { _, _ in }, needAccess: () -> Void = {}
  var busy: Bool { [.checking, .opening, .saving, .looking, .closing, .snapping, .clearing].contains(phase) }
  var setups: [Saved] { saved.filter { !$0.snap } }; var snaps: [Saved] { saved.filter(\.snap) }
  var current: Saved? { saved.indices.contains(pick) ? saved[pick] : nil }
  var name: String { current?.name ?? "Work" }
  var monitor: String { here ? NSScreen.screens.first?.localizedName ?? "" : current?.setup.monitor ?? "" } // where windows go this time
  var shown: Setup? { draft ?? current?.setup }
  func day() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }

  func edit(_ f: (inout Setup) -> Void) { guard var s = shown else { return }; f(&s); draft = s == current?.setup ? nil : s }
  func allowed() -> Bool { canPlace = AXIsProcessTrusted(); if canPlace { return true }; phase = .idle; needAccess(); return false }

  // Runs one script. STEP and STAGE lines are shown while it works, everything else is returned at the end.
  private func work(_ script: String, _ a: [String], done: @escaping ([String]) -> Void) {
    let mon = script == "restore.js" ? monitor : current?.setup.monitor ?? ""
    onBusy(true); notes = []; stage = ""; stopped = false; timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in let d = showingDesktop(mon); if let self, d != self.live { self.live = d } }
    let p = Process(), pipe = Pipe(); var lines: [String] = [], rest = ""
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-l", "JavaScript", dir.appendingPathComponent(script).path] + a
    p.standardOutput = pipe; p.standardError = pipe; child = p
    func take(_ l: String) { let w = l.split(separator: " ").map(String.init)
      if l.hasPrefix("STAGE ") { stage = String(l.dropFirst(6)) }
      else if l.hasPrefix("STEP "), w.count > 2, let i = Int(w[1]), steps.indices.contains(i) { steps[i] = Step(state: ["open": 1, "done": 2][w[2]] ?? 3, tabs: w.count > 3 ? Int(w[3]) ?? 0 : 0) }
      else if !l.isEmpty { lines.append(l) } }
    func finish() { take(rest); try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("last-run.txt"), atomically: true, encoding: .utf8)
      timer?.invalidate(); live = nil; child = nil; onBusy(false); done(lines) }
    do { try p.run() } catch { lines = ["FAILED: \(error.localizedDescription)"]; finish(); return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 300) { if p.isRunning { p.terminate() } }
    DispatchQueue.global().async {
      while case let d = pipe.fileHandleForReading.availableData, !d.isEmpty { let s = String(decoding: d, as: UTF8.self)
        DispatchQueue.main.async { rest += s; let parts = rest.components(separatedBy: "\n"); rest = parts.last!; parts.dropLast().forEach(take) } }
      p.waitUntilExit()
      DispatchQueue.main.async { if p.terminationReason == .uncaughtSignal { take(rest); rest = ""; lines.append("FAILED: stopped before it finished") }; finish() }
    }
  }
  private func problems(_ l: [String]) -> [String] {
    l.filter { !$0.hasPrefix("EXTRA") && !$0.hasPrefix("CLOSING") && $0.range(of: "SKIPPED|STOPPED|FAILED|NOT in place|NOT SAVED|NOT CLOSED|STILL OPEN|CHECK PROFILE|WRONG DESKTOP|WARNING|unmatched|error", options: [.regularExpression, .caseInsensitive]) != nil }.map { String($0.prefix(220)) } }
  private func ran(_ l: [String]) -> Bool { l.contains { $0.hasPrefix("took ") } }
  private func fail(_ t: String, _ l: [String]) { if notes.isEmpty { notes = Array(l.prefix(4)) }
    if l.contains(where: { $0.contains("monitor") && $0.contains("not connected") }) { notes = ["Connect your \(current?.setup.monitor ?? "") monitor and try again. Nothing was changed."] }; phase = .trouble(t) }

  func check(_ i: Int) { // looks first: what would be closed? Changes nothing.
    guard !busy, phase == .idle || { if case .trouble = phase { return true }; return false }(), saved.indices.contains(i), draft == nil || i == pick, allowed() else { return }
    pick = i; here = false
    if screen(saved[i].setup.monitor) == nil { phase = .away } else { look() } // monitor unplugged: ask first
  }
  func useThisMac() { guard phase == .away else { return }; here = true; look() }
  private func look() {
    guard let s = current else { return }
    steps = s.setup.all.map { _ in Step() }; phase = .checking
    work("restore.js", [s.file.path, "--dry-run", "--close-others"] + (here ? ["--here"] : [])) { l in
      if self.stopped { self.phase = .idle; return }
      guard self.ran(l) else { self.fail("Couldn't open \(self.name)", l); return }
      let tabs = l.first { $0.hasPrefix("CLOSING TABS ") }.flatMap { Int($0.dropFirst(13)) } ?? 0, apps = l.filter { $0.hasPrefix("CLOSING APP ") }.map { String($0.dropFirst(12)) }
      if tabs > 0 || !apps.isEmpty || args.contains("--test") { self.phase = .ready(tabs, apps) } else { self.open() }
    }
  }
  func open() {
    guard let s = current, allowed() else { return }
    steps = s.setup.all.map { _ in Step() }; phase = .opening
    work("restore.js", [s.file.path, "--close-others", "--progress"] + (here ? ["--here"] : [])) { l in
      if self.stopped { self.phase = .idle; self.banner("Stopped", "What already opened stays open"); return }
      self.notes = self.problems(l)
      if self.ran(l) && self.notes.isEmpty { self.phase = .idle; self.banner("\(self.name) is ready", s.setup.count.replacingOccurrences(of: ", ", with: " and ") + " open") }
      else { self.fail(self.ran(l) ? "\(self.name) is open, check this" : "Couldn't open \(self.name)", l) }
    }
  }
  func placed() -> [Win] { // where each window lands this time (same sums as fitHere in restore.js)
    guard let s = current?.setup else { return [] }; guard here, let v = NSScreen.screens.first else { return s.all }
    let f = v.frame, u = v.visibleFrame, a = s.all.filter { $0.monitor == s.monitor }, kx = u.width / (a.map { $0.dx + $0.width }.max() ?? 1), ky = u.height / (a.map { $0.dy + $0.height }.max() ?? 1)
    return s.all.map { w in guard w.monitor == s.monitor else { return w }; var w = w; let wd = min(u.width, max(500, (w.width * kx).rounded()))
      w.dx = max(0, min((w.dx * kx).rounded(), u.width - wd)) + u.minX - f.minX; w.dy = (w.dy * ky).rounded() + f.maxY - u.maxY; w.width = wd; w.height = (w.height * ky).rounded(); w.desktop = w.desktop ?? 1; return w } }
  func stop() { stopped = true; child?.terminate() }

  func askSave(update: Bool) { guard phase == .idle, draft == nil else { return }; updating = update; phase = .askSave }
  func save() {
    guard phase == .askSave, allowed() else { return }
    let new = dir.appendingPathComponent("setup-new.json"); try? FileManager.default.removeItem(at: new)
    phase = .saving
    work("save.js", [dir.path, new.path]) { l in
      self.notes = self.problems(l); self.fresh = Saved.read(new)
      if self.stopped { self.discard(); return }
      if let f = self.fresh, !f.windows.isEmpty { self.ticks = Set(f.all.indices); self.newName = self.updating ? self.name : ""; self.phase = .review }
      else { let n = self.notes; self.discard(); self.notes = n; self.fail("Nothing was saved", l) }
    }
  }
  func discard() { try? FileManager.default.removeItem(at: dir.appendingPathComponent("setup-new.json")); fresh = nil; notes = []; phase = .idle }
  var chosen: Setup? { guard var f = fresh else { return nil }; let n = f.windows.count
    f.apps = (f.apps ?? []).enumerated().filter { ticks.contains(n + $0.offset) }.map(\.element); f.windows = f.windows.enumerated().filter { ticks.contains($0.offset) }.map(\.element); return f }
  func keep() { // New setup: adds a file, never touches the ones already saved
    guard phase == .review, !updating, var s = chosen else { return }
    let t = newName.trimmingCharacters(in: .whitespaces); guard !t.isEmpty, !s.windows.isEmpty else { return }
    s.title = t; s.icon = setupIcons[setups.count % setupIcons.count]
    let slug = t.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
    var f = dir.appendingPathComponent("setup-\(slug).json"), k = 2
    while slug == "new" && k == 2 || FileManager.default.fileExists(atPath: f.path) { f = dir.appendingPathComponent("setup-\(slug)-\(k).json"); k += 1 }
    if write(s, to: f) { discard(); saved = Saved.list(); pick = saved.firstIndex { $0.file.lastPathComponent == f.lastPathComponent } ?? 0; banner("\(t) is saved", s.count) }
  }
  func replace() { // only after both confirmations
    guard phase == .confirm, updating, var s = chosen, let c = current, !s.windows.isEmpty else { return }
    s.title = c.setup.title; s.icon = c.setup.icon; s.base = nil; s.changed = nil; s.closed = nil
    if write(s, to: c.file) { discard(); reload(); banner("\(name) is updated", s.count) }
  }
  // Every write keeps the earlier version in archive/ first, and stops if that copy fails.
  @discardableResult func write(_ s: Setup, to f: URL) -> Bool {
    let fm = FileManager.default, d = DateFormatter(); d.dateFormat = "yyyy-MM-dd-HHmmss-SSS"
    let arc = dir.appendingPathComponent("archive"), tmp = dir.appendingPathComponent(".writing.json"), e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    do {
      try fm.createDirectory(at: arc, withIntermediateDirectories: true)
      if fm.fileExists(atPath: f.path) { try fm.copyItem(at: f, to: arc.appendingPathComponent(f.deletingPathExtension().lastPathComponent + "-\(d.string(from: Date())).json")) }
      try? fm.removeItem(at: tmp); try e.encode(s).write(to: tmp); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
      if fm.fileExists(atPath: f.path) { _ = try fm.replaceItemAt(f, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: f) }
      return true
    } catch { notes = [error.localizedDescription]; phase = .trouble("Couldn't save"); return false }
  }
  func reload() { let f = current?.file.path; saved = Saved.list(); pick = saved.firstIndex { $0.file.path == f } ?? 0; draft = nil }
  func saveDraft() { if let d = draft, let c = current, write(d, to: c.file) { reload() } }
  func rename(_ t: String) { guard var s = current?.setup, let f = current?.file, !t.isEmpty else { return }; s.title = t; if write(s, to: f) { reload() } }
  func remove() { guard let c = current, !c.main else { return } // goes to archive/, not deleted
    let d = DateFormatter(); d.dateFormat = "yyyy-MM-dd-HHmmss"
    do { try FileManager.default.moveItem(at: c.file, to: dir.appendingPathComponent("archive/" + c.file.deletingPathExtension().lastPathComponent + "-removed-\(d.string(from: Date())).json")); pick = 0; reload() } catch { notes = [error.localizedDescription]; phase = .trouble("Couldn't remove it") } }

  func wrap(_ i: Int) { // end of the day: what is different from the saved setup? Changes nothing.
    guard phase == .idle, saved.indices.contains(i), draft == nil, allowed() else { return }
    pick = i; phase = .looking
    work("restore.js", [saved[i].file.path, "--changes"]) { l in
      if self.stopped { self.phase = .idle; return }
      guard self.ran(l) else { self.fail("Couldn't look at your windows", l); return }
      self.changes = l.filter { $0.hasPrefix("CHANGE ") }.compactMap { try? JSONDecoder().decode(Change.self, from: Data($0.dropFirst(7).utf8)) }
      self.openIDs = l.filter { $0.hasPrefix("OPEN ") }.map { String($0.dropFirst(5)) }
      self.otherWindows = l.first { $0.hasPrefix("OTHER WINDOWS ") }.flatMap { Int($0.dropFirst(14)) } ?? 0
      self.ticks = []; self.phase = .wrap
    }
  }
  func applied(_ s: Setup) -> Setup { var s = s
    for (n, c) in changes.enumerated() where ticks.contains(n) { s.edit(c.i) { w in
      switch c.kind {
      case "new": if let u = c.url { w.tabs = w.urls + [u] }
      case "changed": if let k = w.urls.firstIndex(of: c.was ?? ""), let u = c.url { w.tabs![k] = u }
      case "gone": if let k = w.urls.firstIndex(of: c.url ?? "") { w.drop(k) }
      default: if let a = c.dx, let b = c.dy, let x = c.width, let y = c.height { w.dx = a; w.dy = b; w.width = x; w.height = y } } } }
    return s }
  func finishDay(update: Bool) {
    guard phase == .wrap, let c = current else { return }
    if update && !ticks.isEmpty { guard write(applied(c.setup), to: c.file) else { return }; reload() }
    guard !openIDs.isEmpty else { phase = .idle; return }
    phase = .closing
    work("restore.js", [c.file.path, "--close-windows", openIDs.joined(separator: ",")]) { l in
      self.notes = self.problems(l)
      if self.ran(l) && self.notes.isEmpty { self.phase = .idle; self.banner("\(self.name) is closed", "See you next time") } else { self.fail("Some windows stayed open", l) }
    }
  }
  // Close everything: a snapshot first, and only when that is safely on disk does anything close. Stop works during both.
  func closeAll() {
    guard phase == .idle, draft == nil, !setups.isEmpty, allowed() else { return }
    if current?.snap != false { pick = 0 }; here = false; editing = nil
    let base = current!, d = DateFormatter(); d.dateFormat = "yyyy-MM-dd-HHmmss"; let out = dir.appendingPathComponent("snapshots/snapshot-\(d.string(from: Date())).json"), t0 = Date()
    do { try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) } catch { fail("Nothing was closed", [error.localizedDescription]); return }
    phase = .snapping
    work("snapshot.js", ["take", dir.path, base.file.path, out.path]) { l in
      if self.stopped { self.halted(); return }
      let kept = Saved.read(out), none = l.contains("NOTHING OPEN")
      guard self.ran(l), none || kept?.windows.isEmpty == false else { self.fail("Nothing was closed", ["The snapshot could not be saved, so everything was left open."] + l); return }
      DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 3 - Date().timeIntervalSince(t0))) { // always a moment to press Stop after a stray click
        if self.stopped { self.halted(); return }
        if args.contains("--test") { self.reload(); self.phase = .idle; return }
        self.phase = .clearing
        self.work("snapshot.js", ["close", dir.path, base.file.path]) { l in
          self.reload(); if self.stopped { self.halted(); return }
          self.notes = self.problems(l); let n = kept?.changed?.count ?? 0
          if self.ran(l) && self.notes.isEmpty { self.phase = .idle; self.banner("Everything is closed", none ? "No Chrome windows were open" : n == 0 ? "Snapshot saved, no changes" : "Snapshot saved, " + plural(n, "change")) } else { self.fail("Some things stayed open", l) } } } }
  }
  private func halted() { reload(); phase = .idle; banner("Stopped", "What was still open stays open") }
  func adopt() { // a snapshot becomes the setup: same list to tick and same second confirmation as Update
    guard phase == .idle, draft == nil, let c = current, c.snap else { return }
    pick = saved.firstIndex { !$0.snap && $0.file.lastPathComponent == c.setup.base } ?? 0; fresh = c.setup; ticks = Set(c.setup.all.indices); updating = true; notes = []; phase = .review }
  func dismiss() { switch phase { case .review, .confirm: discard(); case .idle: break; default: if !busy { notes = []; phase = .idle } } }

  func addLink(_ t: String) { // only real web or file addresses
    var u = t.trimmingCharacters(in: .whitespacesAndNewlines); if !u.contains("://") { u = "https://" + u }
    guard let i = editing, let x = URL(string: u), ["http", "https", "file"].contains(x.scheme?.lowercased() ?? ""), x.scheme == "file" || (x.host ?? "").contains(".") || x.host == "localhost" else { NSSound.beep(); return }
    edit { $0.edit(i) { $0.tabs = $0.urls + [x.absoluteString] } }; link = "" }
  @Published var copied: String? // shows a tick for a moment
  var board = NSPasteboard.general
  func copy(_ u: String) { let b = board; b.clearContents(); b.setString(u, forType: .string); copied = u
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in if self?.copied == u { self?.copied = nil } } }
  func loadOpenTabs() { DispatchQueue.global().async {
    let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-l", "JavaScript", "-e", "JSON.stringify([].concat(...Application('Google Chrome').windows().map(w=>{const u=w.tabs.url();return w.tabs.title().map((t,i)=>[t,u[i]])})))"]; p.standardOutput = pipe
    guard (try? p.run()) != nil else { return }
    let d = pipe.fileHandleForReading.readDataToEndOfFile(), a = (try? JSONDecoder().decode([[String]].self, from: d)) ?? []
    DispatchQueue.main.async { self.openTabs = a.filter { $0.count == 2 && $0[1].range(of: "^(https?|file):", options: .regularExpression) != nil }.map { ($0[0], $0[1]) }; self.showOpenTabs = true } } }
  func askBrowse() { DispatchQueue.global().async {
    for id in controlled { if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
      let c = NSWorkspace.OpenConfiguration(); c.activates = false; NSWorkspace.shared.openApplication(at: u, configuration: c); Thread.sleep(forTimeInterval: 2) } }
    let r = controlled.map { mayControl($0, ask: true) }
    DispatchQueue.main.async { self.canBrowse = !r.contains(false); if !self.canBrowse { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) } } } }
}

// MARK: building blocks
final class Drag: ObservableObject { @Published var i: Int?; @Published var by = CGSize.zero; var at = 0 }
struct Glyph: Shape { // the two overlapping windows of the storyboard, drawn on a 24 grid
  func path(in r: CGRect) -> Path { var p = Path()
    p.addRoundedRect(in: CGRect(x: 3, y: 4, width: 12, height: 9), cornerSize: CGSize(width: 2.5, height: 2.5))
    p.move(to: CGPoint(x: 18, y: 8.5)); p.addArc(tangent1End: CGPoint(x: 21, y: 8.5), tangent2End: CGPoint(x: 21, y: 11.5), radius: 3); p.addArc(tangent1End: CGPoint(x: 21, y: 20), tangent2End: CGPoint(x: 18, y: 20), radius: 3)
    p.addArc(tangent1End: CGPoint(x: 8, y: 20), tangent2End: CGPoint(x: 8, y: 17), radius: 3); p.addLine(to: CGPoint(x: 8, y: 17))
    return p.applying(CGAffineTransform(scaleX: r.width / 24, y: r.height / 24)) }
}
struct Badge: View { // coloured app tile
  let a: UInt32, b: UInt32, size: CGFloat; var icon: String? = nil
  init(_ l: Look, _ s: CGFloat) { a = l.a; b = l.b; size = s; icon = l.icon }
  init(_ s: CGFloat) { a = 0x7D8BFF; b = 0x3D45D6; size = s }
  var body: some View {
    RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(LinearGradient(colors: [Color(a), Color(b)], startPoint: .top, endPoint: .bottom))
      .overlay(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
      .overlay { if let icon { Image(systemName: icon).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white) } else { Glyph().stroke(.white, style: StrokeStyle(lineWidth: size * 0.64 * 1.9 / 24, lineCap: .round, lineJoin: .round)).frame(width: size * 0.64, height: size * 0.64) } }
      .frame(width: size, height: size).shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
  }
}
// Glass is only for the sidebar of the main window. Everything that floats over other windows is solid, so that it is always readable
let haze = 0.3
struct OnPopup: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var onPopup: Bool { get { self[OnPopup.self] } set { self[OnPopup.self] = newValue } } }
extension View {
  func tile(_ r: CGFloat) -> some View { glassEffect(Glass.clear.tint(.white.opacity(haze)), in: .rect(cornerRadius: r, style: .continuous)) }
  func solid(_ r: CGFloat, _ c: Color = .white) -> some View { background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(c).shadow(color: .black.opacity(0.28), radius: 8, y: 3)).overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(.black.opacity(0.1), lineWidth: 1).allowsHitTesting(false)) } // popups: nothing shows through
  func floating(_ r: CGFloat) -> some View { environment(\.onPopup, true).solid(r).padding(glassPad) }
}
let glassPad: CGFloat = 16 // room around popups for their shadow
struct Pill: ButtonStyle { var on = false, h: CGFloat = 34
  func makeBody(configuration c: Configuration) -> some View { Inner(c: c, on: on, h: h) }
  struct Inner: View { let c: Configuration, on: Bool, h: CGFloat; @Environment(\.isEnabled) var ok; @Environment(\.onPopup) var glass
    var body: some View { c.label.font(.system(size: 14, weight: on ? .semibold : .medium)).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(height: h).foregroundStyle(on ? .white : ink)
      .modifier(PillBack(on: on, glass: glass)).overlay(Capsule().fill(.black.opacity(c.isPressed ? 0.12 : 0))).opacity(ok ? 1 : 0.4).contentShape(Capsule()) } }
  struct PillBack: ViewModifier { let on: Bool, glass: Bool // buttons on a popup are plain fills
    func body(content: Content) -> some View { if glass { content.background(Capsule().fill(on ? blue : .black.opacity(0.07))) } else { content.background(Capsule().fill(on ? blue : .clear)).glassEffect(on ? .clear.interactive() : .regular.interactive(), in: .capsule) } } }
}
struct Round: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.modifier(RoundLook()).opacity(c.isPressed ? 0.7 : 1) } }
struct RoundLook: ViewModifier { func body(content: Content) -> some View { content.font(.system(size: 14, weight: .medium)).foregroundStyle(ink).frame(width: 36, height: 36).glassEffect(.regular.interactive(), in: .circle).contentShape(Circle()) } }
struct Check: View { let on: Bool; var body: some View { RoundedRectangle(cornerRadius: 5, style: .continuous).fill(on ? blue : .white).overlay { if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) } else { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color(0xA9A9B0)) } }.frame(width: 18, height: 18) } }
struct Switch: View { @Binding var on: Bool; let label: String
  var body: some View { Button { on.toggle() } label: { Capsule().fill(on ? blue : Color(0xC9C9CE)).frame(width: 42, height: 24).overlay(alignment: on ? .trailing : .leading) { Capsule().fill(.white).frame(width: 24, height: 20).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1).padding(2) } }.buttonStyle(.plain).animation(.easeOut(duration: 0.15), value: on).accessibilityLabel(label).accessibilityValue(on ? "On" : "Off") } }
func t(_ s: String, _ size: CGFloat, _ w: Font.Weight = .regular, _ c: Color = ink) -> Text { Text(s).font(.system(size: size, weight: w)).foregroundStyle(c) }
struct Hair: View { var body: some View { Rectangle().fill(Color.black.opacity(0.07)).frame(height: 1) } }
struct Card<Row: View>: View { // grey rounded list with thin lines
  let n: Int; @ViewBuilder let row: (Int) -> Row
  var body: some View { VStack(spacing: 0) { ForEach(0..<n, id: \.self) { i in if i > 0 { Hair() }; row(i).padding(.horizontal, 14).padding(.vertical, 10) } }.background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(soft)) }
}
struct Hug<Content: View>: View { // as tall as its content, scrolls beyond the limit
  let rows: Int, each: CGFloat, limit: CGFloat; @ViewBuilder let content: Content
  var body: some View { let h = CGFloat(rows) * each; if h <= limit { content } else { ScrollView { content }.frame(height: limit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) } }
}

// MARK: 1 Welcome
struct Welcome: View { @ObservedObject var m: Model; let go: () -> Void
  var body: some View {
    VStack(spacing: 12) {
      Badge(92); t("Welcome to Setups", 32, .bold).tracking(-0.6).padding(.top, 6)
      t("Save the windows and browser tabs you work with. Open them all again in one click.", 16, .regular, gray).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      Card(n: 2) { i in HStack(spacing: 14) {
        Image(systemName: i == 0 ? "macwindow" : "safari").font(.system(size: 20)).foregroundStyle(blue).frame(width: 24)
        VStack(alignment: .leading, spacing: 2) { t(i == 0 ? "Window positions" : "Browser tabs", 15, .semibold); t(i == 0 ? "Uses Accessibility access" : "Works with Chrome", 13, .regular, gray) }
        Spacer()
        if i == 0 ? m.canPlace : m.canBrowse { Label("Allowed", systemImage: "checkmark").font(.system(size: 14, weight: .medium)).foregroundStyle(ink).padding(.horizontal, 16).frame(height: 30).background(Capsule().fill(.black.opacity(0.07))) }
        else { Button("Allow") { if i == 0 { _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) } else { m.askBrowse() } }.buttonStyle(Pill(h: 30)) }
      } }.padding(.top, 12)
      Button(action: go) { Text("Continue").font(.system(size: 15, weight: .semibold)).frame(width: 188) }.buttonStyle(Pill(on: true, h: 40)).padding(.top, 14).keyboardShortcut(.defaultAction)
    }.padding(.horizontal, 56).padding(.top, 44).padding(.bottom, 28).frame(width: 580, height: 516).background(.white)
  }
}

// MARK: 3 Your setup at a glance, 4 Choose your browser tabs
struct MainView: View { @ObservedObject var m: Model
  var body: some View {
    HStack(spacing: 0) { side; Group { if let i = m.editing, let s = m.shown, s.windows.indices.contains(i) { TabEditor(m: m, i: i, w: s.windows[i], s: s) } else if let s = m.shown { glance(s) } else { empty } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
      .background(alignment: .leading) { ZStack(alignment: .leading) { Color.white; LinearGradient(colors: [Color(0xA9CDF8), Color(0xC9D3FF), .white], startPoint: .topLeading, endPoint: .bottomTrailing).frame(width: 236).mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .leading, endPoint: .trailing)) } }.ignoresSafeArea()
  }
  func entry(_ i: Int, _ s: Saved) -> some View { let on = i == m.pick, n = s.setup.changed?.count ?? 0
    return Button { m.pick = i; m.editing = nil; m.search = "" } label: { HStack(spacing: 10) { Image(systemName: s.setup.icon ?? "briefcase").font(.system(size: 14, weight: .medium)).frame(width: 18).foregroundStyle(on ? .white : blue)
      VStack(alignment: .leading, spacing: 1) { t(s.name, 14, .medium, on ? .white : ink).lineLimit(1); if s.snap { t(n == 0 ? "No changes" : plural(n, "change"), 12, .regular, on ? .white : gray) } }; Spacer(minLength: 0) }
      .padding(.horizontal, 10).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? blue : .clear)).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(m.draft != nil && !on) }
  var baseName: String { m.setups.first { $0.file.lastPathComponent == m.current?.setup.base }?.name ?? "Work" }
  func diff(_ n: Note) -> some View { let l = n.url == nil && n.title != nil ? Look(name: "Claude", icon: "sparkle", a: 0xFFA76B, b: 0xDF5B26) : site(n.url ?? "")
    return HStack(spacing: 12) { Badge(l, 24); t(n.title.flatMap { $0.isEmpty ? nil : $0 } ?? l.name, 14, .medium).lineLimit(1); Spacer(minLength: 8)
      t((["new": "New tab", "gone": "Tab was closed", "changed": "Different page", "moved": "Window moved", "window": "New window", "closed": "Window was closed"][n.kind] ?? "") + "  ·  " + (n.place ?? ""), 13, .regular, gray).fixedSize() }.help(n.url ?? "") }
  var side: some View {
    VStack(alignment: .leading, spacing: 2) {
      t("My setups", 12, .semibold, gray).padding(.leading, 10).padding(.top, 34).padding(.bottom, 6)
      ForEach(Array(m.setups.enumerated()), id: \.offset) { i, s in entry(i, s) }
      if !m.snaps.isEmpty { t("Snapshots", 12, .semibold, gray).padding(.leading, 10).padding(.top, 18).padding(.bottom, 6)
        ScrollView { VStack(spacing: 2) { ForEach(Array(m.snaps.enumerated()), id: \.offset) { i, s in entry(m.setups.count + i, s) } } } }
      Spacer()
      Button { m.askSave(update: false) } label: { HStack(spacing: 10) { Image(systemName: "plus").font(.system(size: 14, weight: .medium)).frame(width: 18); Text("New setup").font(.system(size: 14, weight: .medium)); Spacer() }.foregroundStyle(gray).padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(m.draft != nil).help("Adds another setup. The saved ones stay as they are.")
    }.padding(.horizontal, 10).padding(.vertical, 14).frame(width: 216).frame(maxHeight: .infinity)
      .tile(18).padding([.leading, .vertical], 8)
  }
  var empty: some View { VStack(spacing: 14) { Spacer(); Badge(64); t("No setup yet", 22, .bold); t("Arrange your windows, then choose New setup.", 14, .regular, gray); Spacer() } }
  func glance(_ s: Setup) -> some View {
    let q = m.search.lowercased(), rows = s.all.enumerated().filter { q.isEmpty || (look($0.element).name + " " + $0.element.urls.map { site($0).name + " " + $0 }.joined(separator: " ")).lowercased().contains(q) }.map(\.offset)
    return VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 10) {
        t(m.name, 26, .bold).tracking(-0.5).lineLimit(1); Spacer()
        if m.draft != nil { Button("Undo changes") { m.draft = nil }.buttonStyle(Pill(h: 36)); Button("Save changes") { m.saveDraft() }.buttonStyle(Pill(on: true, h: 36)) }
        else {
          if m.searching { TextField("Search windows and tabs", text: $m.search).textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(ink).padding(.horizontal, 14).frame(width: 210, height: 36).background(Capsule().fill(soft)).onExitCommand { m.search = ""; m.searching = false } }
          options
          if m.current?.snap == true { Button("Use as \(baseName)…") { m.adopt() }.buttonStyle(Pill(h: 36)) }
          else { Button("Close everything") { m.closeAll() }.buttonStyle(Pill(h: 36)).disabled(m.busy).help("Saves a snapshot, then closes Chrome windows, other apps and extra Claude chat windows. The main Claude window stays. Empty desktops are removed and come back when you open the setup.") }
          Button { m.searching.toggle(); m.search = "" } label: { Image(systemName: m.searching ? "xmark" : "magnifyingglass") }.buttonStyle(Round()).accessibilityLabel("Search")
          Button { m.check(m.pick) } label: { HStack(spacing: 6) { Image(systemName: "play.fill").font(.system(size: 11)); Text("Open") } }.buttonStyle(Pill(on: true, h: 36)).disabled(m.busy)
        }
      }
      MapView(m: m, s: s)
      ScrollView { VStack(alignment: .leading, spacing: 12) {
      if m.current?.snap == true, q.isEmpty { let c = s.changed ?? []
        t(c.isEmpty ? "Same as \(baseName)" : "Different from \(baseName)", 14, .semibold, gray); if !c.isEmpty { Card(n: c.count) { diff(c[$0]) } }
        if let o = s.closed, !o.isEmpty { t("Also open then: " + o.joined(separator: ", "), 13, .regular, gray).fixedSize(horizontal: false, vertical: true) } }
      t("Opens with this " + (m.current?.snap == true ? "snapshot" : "setup"), 14, .semibold, gray)
      Card(n: rows.count) { k in let i = rows[k], w = s.all[i], l = look(w), names = w.urls.map { site($0).name }
        Button { if w.app == nil { m.editing = i } } label: { HStack(spacing: 12) { Badge(l, 24); t(l.name, 14, .medium).lineLimit(1)
          if names.count > 1 { t(names.joined(separator: ", "), 13, .regular, gray).lineLimit(1) }
          Spacer(minLength: 8); t(place(w) + (w.app == nil ? "  ·  " + plural(w.urls.count, "tab") : ""), 13, .regular, gray).fixedSize()
          Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(w.app == nil ? Color(0xA0A0A8) : .clear) }.contentShape(Rectangle()) }.buttonStyle(.plain)
      } } }
    }.padding(.horizontal, 26).padding(.top, 16).padding(.bottom, 22)
  }
  var options: some View { // Update is kept here on purpose, away from everyday buttons, and asks twice
    Menu {
      if m.current?.snap != true { Button("Close \(m.name) only…") { m.wrap(m.pick) } }
      Button("Rename…") { let a = NSAlert(), f = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24)); f.stringValue = m.name; a.messageText = "Rename this setup"; a.accessoryView = f; a.addButton(withTitle: "Rename"); a.addButton(withTitle: "Cancel"); a.window.initialFirstResponder = f; if a.runModal() == .alertFirstButtonReturn { m.rename(f.stringValue.trimmingCharacters(in: .whitespaces)) } }
      Divider()
      if m.current?.snap != true { Button("Update \(m.name) from open windows…") { m.askSave(update: true) } }
      if m.current?.main == false { Button(m.current?.snap == true ? "Remove this snapshot…" : "Remove this setup…") { let a = NSAlert(); a.messageText = "Remove \(m.name)?"; a.informativeText = "A copy stays in the archive folder."; a.addButton(withTitle: "Cancel"); a.addButton(withTitle: "Remove"); if a.runModal() == .alertSecondButtonReturn { m.remove() } } }
      Divider()
      Toggle("Start at login", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { m.notes = [error.localizedDescription]; m.phase = .trouble("Couldn't change that") } }))
    } label: { Image(systemName: "slider.horizontal.3").modifier(RoundLook()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Setup options").help("Setup options")
  }
}
struct MapView: View { // every desktop of the setup in miniature; drag a window to move it
  @ObservedObject var m: Model; let s: Setup; @StateObject var d = Drag()
  func size(_ k: Int) -> CGSize { let r = k == 0 ? (NSScreen.screens.first { $0.localizedName != s.monitor }?.frame.size ?? CGSize(width: 1512, height: 982)) : (screen(s.monitor)?.frame.size ?? CGSize(width: 2560, height: 1440)); return r }
  var body: some View {
    let used = Set(s.all.map { $0.desktop ?? 0 }).sorted { ($0 == 0 ? 99 : $0) < ($1 == 0 ? 99 : $1) }, gap: CGFloat = 24, room: CGFloat = 736
    let w = min(350, (room - gap * CGFloat(max(0, used.count - 1))) / CGFloat(max(1, used.count)))
    HStack(alignment: .bottom, spacing: gap) {
      ForEach(Array(used.enumerated()), id: \.element) { col, desk in
        let real = size(desk), k = w / real.width
        VStack(spacing: 12) {
          ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(LinearGradient(colors: [Color(0x8FBDF3), Color(0x3158BE)], startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)))
            ForEach(Array(s.all.enumerated()).filter { ($0.element.desktop ?? 0) == desk }, id: \.offset) { i, x in
              tile(x, max(14, x.width * k - 5), max(14, x.height * k - 5)).offset(x: x.dx * k + 2.5 + (d.i == i ? d.by.width : 0), y: x.dy * k + 2.5 + (d.i == i ? d.by.height : 0)).zIndex(d.i == i ? 1 : 0)
                .gesture(DragGesture(minimumDistance: 5).onChanged { d.i = i; d.by = $0.translation }.onEnded { g in drop(i, x, g.translation, k, real, col, used, w + gap); d.i = nil; d.by = .zero })
                .onTapGesture { if x.app == nil { m.editing = i } }
                .accessibilityElement().accessibilityLabel("\(look(x).name), \(place(x))")
            }
          }.frame(width: w, height: w * real.height / real.width).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(0x1E1F23)).padding(-4))
          t(desk == 0 ? "MacBook display" : "Desktop \(desk)", 12, .medium, gray)
        }.zIndex(d.i.map { s.all.indices.contains($0) && (s.all[$0].desktop ?? 0) == desk } == true ? 1 : 0)
      }
    }.frame(maxWidth: .infinity).padding(.top, 20).padding(.bottom, 12).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(soft))
  }
  func tile(_ x: Win, _ w: CGFloat, _ h: CGFloat) -> some View { let l = look(x)
    return RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.93)).shadow(color: .black.opacity(0.22), radius: 3, y: 1.5)
      .overlay { VStack(spacing: 4) { Badge(l, max(10, min(26, w - 10))); if w >= 52 { t(l.name, w > 120 ? 12 : 9.5, .medium).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 3) } } }.frame(width: w, height: h).help(l.name) }
  func drop(_ i: Int, _ x: Win, _ by: CGSize, _ k: CGFloat, _ real: CGSize, _ col: Int, _ used: [Int], _ step: CGFloat) { // lands on the desktop under it, snaps to edges and neighbours
    let cx = CGFloat(col) * step + (x.dx + x.width / 2) * k + by.width, to = max(0, min(used.count - 1, Int(floor(cx / step)))), desk = (used[to] == 0) == (used[col] == 0) ? used[to] : used[col], c = used.firstIndex(of: desk)!
    var nx = x.dx + (by.width - CGFloat(c - col) * step) / k, ny = x.dy + by.height / k
    let near = s.all.enumerated().filter { $0.offset != i && ($0.element.desktop ?? 0) == desk }.map(\.element)
    func snap(_ v: Double, _ len: Double, _ marks: [Double]) -> Double { let all = marks + marks.map { $0 - len }; let b = all.min { abs($0 - v) < abs($1 - v) } ?? v; return abs(b - v) < 70 ? b : v }
    nx = snap(nx, x.width, [0, real.width] + near.flatMap { [$0.dx, $0.dx + $0.width] }); ny = snap(ny, x.height, [0, real.height] + near.flatMap { [$0.dy, $0.dy + $0.height] })
    nx = max(0, min(max(0, real.width - x.width), nx)).rounded(); ny = max(0, min(max(0, real.height - x.height), ny)).rounded()
    m.edit { $0.edit(i) { $0.dx = nx; $0.dy = ny; if desk != 0 { $0.desktop = desk } } }
  }
}
struct TabEditor: View { @ObservedObject var m: Model; let i: Int, w: Win, s: Setup; @StateObject var d = Drag()
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 10) {
        Button { m.editing = nil } label: { Image(systemName: "chevron.left") }.buttonStyle(Round()).accessibilityLabel("Back to \(m.name)")
        t(look(w).name, 22, .bold).tracking(-0.4).lineLimit(1); Spacer()
        Button { m.loadOpenTabs() } label: { HStack(spacing: 6) { Image(systemName: "plus").font(.system(size: 12, weight: .semibold)); Text("Add open tabs") } }.buttonStyle(Pill(h: 36)).popover(isPresented: $m.showOpenTabs, arrowEdge: .bottom) { picker }
        Button("Done") { m.editing = nil }.buttonStyle(Pill(on: true, h: 36))
      }
      Card(n: 3) { r in HStack { t(["Browser", "Profile", "Reuse tabs that are already open"][r], 14, .medium); Spacer()
        if r == 0 { t("Chrome", 14, .regular, gray) }
        else if r == 1 { Menu { ForEach(s.profiles.keys.sorted(), id: \.self) { p in Button(p) { m.edit { $0.edit(i) { $0.profile = p } } } } } label: { t(w.profile ?? "", 14, .regular, gray) }.menuStyle(.button).buttonStyle(.plain).fixedSize() }
        else { Switch(on: Binding(get: { w.reuse ?? true }, set: { on in m.edit { $0.edit(i) { $0.reuse = on ? nil : false } } }), label: "Reuse tabs that are already open") } }.frame(minHeight: 20) }
      t("Tabs", 14, .semibold, gray)
      ScrollView { Card(n: w.urls.count + 1) { k in if k < w.urls.count { row(k) } else { add } } }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onDrop(of: [.url, .text], isTargeted: nil) { ps in ps.forEach { _ = $0.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { m.addLink(u.absoluteString) } } } }; return !ps.isEmpty }
    }.padding(.horizontal, 26).padding(.top, 16).padding(.bottom, 22)
  }
  func row(_ k: Int) -> some View { let u = w.urls[k], l = site(u), short = u.hasPrefix("file:") ? "Saved page on this Mac" : u.replacingOccurrences(of: #"^https?://(www\.)?"#, with: "", options: .regularExpression)
    return HStack(spacing: 12) {
      VStack(spacing: 4) { ForEach(0..<2, id: \.self) { _ in Capsule().fill(Color(0x77777F)).frame(width: 12, height: 1.5) } }.frame(width: 20, height: 22).contentShape(Rectangle()).help("Drag to reorder")
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { g in if d.i == nil { d.i = k; d.at = k }; let to = max(0, min(w.urls.count - 1, d.i! + Int((g.translation.height / 43).rounded()))); if to != d.at { let from = d.at; m.edit { $0.edit(i) { $0.move(from, to) } }; d.at = to } }.onEnded { _ in d.i = nil })
      Badge(l, 20); t(l.name, 14, .medium).lineLimit(1).frame(width: 150, alignment: .leading); t(short, 13, .regular, gray).lineLimit(1).truncationMode(.middle).help(u); Spacer(minLength: 4)
      if k == w.front { t("In front", 13, .medium, blue).fixedSize() } else { Button("Put in front") { m.edit { $0.edit(i) { $0.activeTab = k + 1 } } }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Color(0x8A8A92)).fixedSize() }
      Button { m.copy(u) } label: { Image(systemName: m.copied == u ? "checkmark" : "link").font(.system(size: 12, weight: .semibold)).foregroundStyle(m.copied == u ? Color(0x0F5A28) : blue).frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).help("Copy link").accessibilityLabel("Copy link to \(l.name)")
      Button { m.edit { $0.edit(i) { $0.drop(k) } } } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(gray).frame(width: 18, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(w.urls.count == 1).opacity(w.urls.count == 1 ? 0.3 : 1).accessibilityLabel("Remove \(l.name)")
    } }
  var add: some View { HStack(spacing: 12) { Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(blue).frame(width: 20); TextField("", text: $m.link, prompt: Text("Paste a link or drag a tab here").foregroundStyle(gray)).textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(ink).onSubmit { m.addLink(m.link) } }.frame(height: 22) }
  var picker: some View { ScrollView { VStack(alignment: .leading, spacing: 0) {
    if m.openTabs.isEmpty { t("No Chrome tabs found", 13, .regular, gray).padding(12) }
    ForEach(Array(m.openTabs.enumerated()), id: \.offset) { _, x in let has = w.urls.contains(x.1)
      Button { m.addLink(x.1) } label: { HStack(spacing: 10) { Badge(site(x.1), 20); VStack(alignment: .leading) { t(x.0, 13, .medium).lineLimit(1); t(site(x.1).name, 11, .regular, gray).lineLimit(1) }; Spacer(); if has { Image(systemName: "checkmark").foregroundStyle(blue) } }.padding(.horizontal, 12).padding(.vertical, 6).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(has) } }.padding(.vertical, 6) }.frame(width: 340, height: 320).background(.white) }
}

// MARK: 5 Menu bar panel
struct MenuPanel: View { @ObservedObject var m: Model; let window: () -> Void, hide: () -> Void; @StateObject var h = Drag() // separate tiles, like Control Center
  var body: some View {
    VStack(spacing: 10) {
      ForEach(Array(m.setups.prefix(9).enumerated()), id: \.offset) { i, s in let on = (h.i ?? 0) == i
        Button { hide(); m.check(i) } label: { HStack(spacing: 12) {
          Circle().fill(on ? .white : blue).frame(width: 38, height: 38).overlay(Image(systemName: s.setup.icon ?? "briefcase").font(.system(size: 17, weight: .medium)).foregroundStyle(on ? blue : .white))
          VStack(alignment: .leading, spacing: 0) { t(s.name, 15, .semibold, on ? .white : ink).lineLimit(1); t(s.setup.count, 13, .regular, on ? .white : gray) }; Spacer(); t("⌃⌥\(i + 1)", 13, .medium, on ? .white : gray)
        }.padding(.horizontal, 14).padding(.vertical, 12).contentShape(Rectangle()).solid(24, on ? blue : .white) }.buttonStyle(.plain).onHover { if $0 { h.i = i } }.accessibilityLabel("Open \(s.name)")
      }
      if m.setups.isEmpty { t("No setup yet", 14).frame(maxWidth: .infinity).padding(16).solid(24) }
      if let f = m.setups.first { HStack(spacing: 10) {
        Button { m.weekdays.toggle() } label: { square("clock", "Weekdays at 9:00", m.weekdays ? "Opens \(f.name)" : "Off", on: m.weekdays) }.buttonStyle(.plain).accessibilityLabel("Open \(f.name) on weekdays at 9:00").accessibilityValue(m.weekdays ? "On" : "Off").help("Works while Setups is running. It still asks before closing anything.")
        Button { hide(); m.closeAll() } label: { square("moon", "Close everything", "Saves a snapshot first", on: false) }.buttonStyle(.plain)
      } }
      Button { hide(); window() } label: { HStack(spacing: 10) { Image(systemName: "macwindow").font(.system(size: 15, weight: .medium)); t("Show all setups", 14, .medium); Spacer() }.foregroundStyle(ink).padding(.horizontal, 16).frame(height: 44).contentShape(Rectangle()).solid(22) }.buttonStyle(.plain)
    }.padding(glassPad).frame(width: 340 + 2 * glassPad)
  }
  func square(_ i: String, _ a: String, _ b: String, on: Bool) -> some View { VStack(alignment: .leading, spacing: 10) {
    Circle().fill(on ? blue : .black.opacity(0.07)).frame(width: 34, height: 34).overlay(Image(systemName: i).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? .white : ink))
    VStack(alignment: .leading, spacing: 1) { t(a, 14, .semibold).lineLimit(1); t(b, 12, .regular, gray).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading).padding(14).contentShape(Rectangle()).solid(24) }
}

// MARK: 2 Save, 6 Progress, 8 Wrap up, and the questions in between
struct CardView: View { @ObservedObject var m: Model
  var body: some View {
    Group { switch m.phase {
      case .checking, .opening: progress
      case .saving: working("Looking at your windows", m.live.map { "Desktop \($0). Leave the mouse and keyboard alone for a moment." } ?? "Leave the mouse and keyboard alone for a moment.")
      case .looking: working("Closing \(m.name)", "Checking what changed since you saved it")
      case .closing: working("Closing \(m.name)", "Pages with unsaved work still ask before they close")
      case .snapping: working("Saving a snapshot first", "Nothing closes until it is saved. Press Stop to keep everything open.")
      case .clearing: working("Closing everything", "Apps with unsaved work still ask before they close")
      case .away: dialog("Your \(m.current?.setup.monitor ?? "monitor") isn’t connected", "\(m.name) can open on this Mac instead. Each desktop gets its own desktop here, with the windows made smaller to fit. Your saved \(m.name) stays the same.") {}
        buttons: { Button("Cancel") { m.dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction); Spacer(); Button("Open on this Mac") { m.useThisMac() }.buttonStyle(Pill(on: true)).keyboardShortcut(.defaultAction) }
      case .ready(let n, let a): dialog("Open \(m.name) and close the rest?", "These are open now but not part of \(m.name).") { Hug(rows: a.count + (n > 0 ? 1 : 0), each: 44, limit: 240) { Card(n: a.count + (n > 0 ? 1 : 0)) { i in let k = i - (n > 0 ? 1 : 0); HStack(spacing: 12) { closeIcon(k < 0 ? nil : a[k]); t(k < 0 ? "\(plural(n, "other Chrome tab"))" : a[k], 14, .semibold); Spacer() }.frame(minHeight: 22) } } }
        buttons: { Button("Cancel") { m.dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction); Spacer(); Button("Close and open") { m.open() }.buttonStyle(Pill(on: true)) }
      case .askSave: dialog(m.updating ? "Update \(m.name) from what is open?" : "New setup from this Mac", "Setups visits each desktop to find your windows. That takes a few seconds, and nothing is saved until you say so.") {}
        buttons: { Button("Cancel") { m.dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction); Spacer(); Button("Find my windows") { m.save() }.buttonStyle(Pill(on: true)) }
      case .review: review
      case .confirm: dialog("Replace your saved \(m.name)?", "The \(m.name) you open every day will change to these \(plural(m.ticks.count, "window")). The old one is kept in the archive folder.") {}
        buttons: { Button("Yes, replace it") { m.replace() }.buttonStyle(Pill()); Spacer(); Button("Keep my old \(m.name)") { m.discard() }.buttonStyle(Pill(on: true)).keyboardShortcut(.defaultAction) }
      case .wrap: wrap
      case .trouble(let s): dialog(s, "") { VStack(alignment: .leading, spacing: 6) { ForEach(Array(m.notes.prefix(6).enumerated()), id: \.offset) { _, n in t(n, 13, .regular, gray).fixedSize(horizontal: false, vertical: true) } }.textSelection(.enabled) } buttons: { Spacer(); Button("OK") { m.dismiss() }.buttonStyle(Pill(on: true)).keyboardShortcut(.defaultAction) }
      default: EmptyView() } }.fixedSize(horizontal: false, vertical: true).floating(28)
  }
  @ViewBuilder func closeIcon(_ app: String?) -> some View { if let app, let i = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == app })?.icon { Image(nsImage: i).resizable().frame(width: 24, height: 24) } else { Image(systemName: app == nil ? "macwindow" : "app.dashed").font(.system(size: 16)).foregroundStyle(blue).frame(width: 24) } }
  func dialog<C: View, B: View>(_ a: String, _ b: String, @ViewBuilder _ c: () -> C, @ViewBuilder buttons: () -> B) -> some View {
    VStack(alignment: .leading, spacing: 16) { Badge(56); VStack(alignment: .leading, spacing: 4) { t(a, 21, .bold).fixedSize(horizontal: false, vertical: true); if !b.isEmpty { t(b, 15, .regular, gray).fixedSize(horizontal: false, vertical: true) } }; c(); HStack(spacing: 8) { buttons() }.padding(.top, 8) }.padding(28).frame(width: 500, alignment: .leading) }
  func bar(_ f: Double?) -> some View { GeometryReader { g in Capsule().fill(Color.black.opacity(0.16)).overlay(alignment: .leading) { if let f { Capsule().fill(blue).frame(width: max(6, g.size.width * f)).animation(.easeOut(duration: 0.3), value: f) } } }.frame(height: 6) }
  func working(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: 12) { HStack { t(a, 18, .bold); Spacer(); if m.phase != .closing { Button("Stop") { m.stop() }.buttonStyle(Pill(h: 30)) } }; HStack(spacing: 10) { ProgressView().controlSize(.small); t(b, 14, .regular, gray).fixedSize(horizontal: false, vertical: true) } }.padding(.horizontal, 22).padding(.vertical, 20).frame(width: 420) }
  var progress: some View { let all = m.current?.setup.all ?? [], done = m.steps.filter { $0.state > 1 }.count
    return VStack(alignment: .leading, spacing: 0) {
      HStack { t("Opening \(m.name)", 18, .bold); Spacer(); Button("Stop") { m.stop() }.buttonStyle(Pill(h: 30)) }
      bar(m.phase == .checking ? 0.02 : 0.05 + 0.85 * Double(done) / Double(max(1, all.count)) + (m.stage.isEmpty ? 0 : 0.05)).padding(.top, 12).padding(.bottom, 10)
      VStack(spacing: 9) { ForEach(Array(all.enumerated()), id: \.offset) { i, w in let l = look(w), x = m.steps.indices.contains(i) ? m.steps[i] : Step()
        HStack(spacing: 12) { Badge(l, 28); t(l.name, 14, .medium).lineLimit(1); Spacer()
          t([0: "Waiting", 1: "Opening", 3: "Needs a look"][x.state] ?? (w.app == nil ? "\(x.tabs) of \(plural(w.urls.count, "tab"))" : "Ready"), 13, .regular, gray)
          Image(systemName: x.state == 2 ? "checkmark" : x.state == 3 ? "exclamationmark" : "clock").font(.system(size: 14, weight: x.state > 1 ? .bold : .regular)).foregroundStyle(x.state == 2 ? Color(0x0F5A28) : x.state == 3 ? .orange : gray).frame(width: 18) } } }
      t(m.phase == .checking ? "Checking what is open" : m.stage.isEmpty ? "Leave the mouse and keyboard alone for a moment" : m.stage, 13, .regular, gray).padding(.top, 14)
    }.padding(.horizontal, 22).padding(.vertical, 20).frame(width: 420) }
  var review: some View { let all = m.fresh?.all ?? []
    return VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 14) { Badge(44); VStack(alignment: .leading, spacing: 2) { t(m.updating ? "Update \(m.name)" : "New setup from this Mac", 20, .bold); t(plural(all.count, "window") + " and " + plural(m.fresh?.tabCount ?? 0, "tab") + " found", 14, .regular, gray) } }
      if !m.updating { HStack(spacing: 12) { t("Name", 14, .medium); TextField("", text: $m.newName, prompt: Text("Evening, Study, Travel").foregroundStyle(Color(0x8A8A92))).textFieldStyle(.plain).font(.system(size: 15)).foregroundStyle(ink).padding(.horizontal, 12).frame(height: 36).overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(blue, lineWidth: 2)) } }
      Hug(rows: all.count, each: 59, limit: 360) { Card(n: all.count) { i in let w = all[i], l = look(w)
        Button { m.ticks.formSymmetricDifference([i]) } label: { HStack(spacing: 12) { Check(on: m.ticks.contains(i)); Badge(l, 30); VStack(alignment: .leading, spacing: 2) { t(l.name, 14, .semibold).lineLimit(1); t(w.app != nil ? "App window" : w.urls.map { site($0).name }.joined(separator: ", "), 13, .regular, gray).lineLimit(1) }; Spacer(); t(place(w), 13, .regular, gray) }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(m.ticks.contains(i) ? .isSelected : [])
      } }
      if !m.notes.isEmpty { t(m.notes.prefix(3).joined(separator: "\n"), 12, .regular, gray).lineLimit(4) }
      HStack(spacing: 10) { Spacer(); Button("Cancel") { m.discard() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction)
        if m.updating { Button("Update \(m.name)…") { m.phase = .confirm }.buttonStyle(Pill()).disabled(m.chosen?.windows.isEmpty != false) } else { Button("Save setup") { m.keep() }.buttonStyle(Pill(on: true)).disabled(m.newName.trimmingCharacters(in: .whitespaces).isEmpty || m.chosen?.windows.isEmpty != false) } }
    }.padding(.horizontal, 28).padding(.vertical, 26).frame(width: 580) }
  var wrap: some View { let n = m.changes.count, s = m.current?.setup
    return dialog(n == 0 ? "Close \(m.name)?" : "Update \(m.name) before closing?", m.openIDs.isEmpty ? "None of its windows are open." : n == 0 ? "Nothing is different from what you saved." : "\(n == 1 ? "One thing is" : "\(n) things are") different. Tick what to keep for next time.") {
      if n > 0 { Hug(rows: n, each: 59, limit: 300) { Card(n: n) { k in let c = m.changes[k], w = s.flatMap { $0.windows.indices.contains(c.i) ? $0.windows[c.i] : nil }, inW = w.map { look($0).name + ", " + place($0) } ?? ""
        Button { m.ticks.formSymmetricDifference([k]) } label: { HStack(spacing: 12) { Check(on: m.ticks.contains(k)); Image(systemName: ["new": "plus", "gone": "minus", "changed": "arrow.triangle.2.circlepath"][c.kind] ?? "macwindow").font(.system(size: 15, weight: .medium)).foregroundStyle(blue).frame(width: 20)
          VStack(alignment: .leading, spacing: 2) { t(c.kind == "moved" ? (w.map { look($0).name } ?? "") : c.title.flatMap { $0.isEmpty ? nil : $0 } ?? site(c.url ?? "").name, 14, .semibold).lineLimit(1); t(["new": "New tab in ", "gone": "Closed tab in ", "changed": "Different page in "][c.kind].map { $0 + inW } ?? "Window moved or resized, " + (w.map(place) ?? ""), 13, .regular, gray).lineLimit(1) }; Spacer(minLength: 0) }.contentShape(Rectangle()) }.buttonStyle(.plain)
      } } }
      t("Closes " + plural(m.openIDs.count, "Chrome window") + ". Claude" + (m.otherWindows > 0 ? " and " + plural(m.otherWindows, "other Chrome window") + " stay open." : " stays open."), 13, .regular, gray)
    } buttons: { Button("Cancel") { m.dismiss() }.buttonStyle(Pill()).keyboardShortcut(.cancelAction); Spacer()
      if n > 0 { Button("Just close") { m.finishDay(update: false) }.buttonStyle(Pill()).disabled(m.openIDs.isEmpty); Button("Update and close") { m.finishDay(update: true) }.buttonStyle(Pill(on: true)).disabled(m.ticks.isEmpty) } else { Button("Close \(m.name)") { m.finishDay(update: false) }.buttonStyle(Pill(on: true)).disabled(m.openIDs.isEmpty) } } }
}
struct Outlines: View { @ObservedObject var m: Model // where the next windows on this desktop will land; dims the screen behind questions
  var body: some View { let all = m.placed()
    ZStack(alignment: .topLeading) {
      if m.phase == .opening { ForEach(Array(all.enumerated()), id: \.offset) { i, w in if w.desktop != nil, w.desktop == m.live, m.steps.indices.contains(i), m.steps[i].state < 2 {
        RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.3)).overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.75), lineWidth: 2)).overlay(Badge(look(w), 64)).frame(width: max(0, w.width - 16), height: max(0, w.height - 16)).offset(x: w.dx + 8, y: w.dy + 8).transition(.opacity) } } }
      else if !m.busy && m.phase != .idle { Color(red: 12 / 255, green: 22 / 255, blue: 56 / 255).opacity(0.28) }
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).animation(.easeOut(duration: 0.25), value: m.steps.filter { $0.state > 1 }.count) }
}
// MARK: 7 Ready
struct Banner: View { let a: String, b: String
  var body: some View { HStack(spacing: 12) { Badge(42); VStack(alignment: .leading, spacing: 2) { t(a, 15, .semibold).lineLimit(1); t(b, 14, .regular, gray).lineLimit(1) }; Spacer(minLength: 0) }.padding(.horizontal, 16).frame(width: 332, height: 74).floating(24) } }

// MARK: app
var onHotKey: (Int) -> Void = { _ in }
final class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  init(_ v: NSView, level: NSWindow.Level, radius: CGFloat, clicks: Bool = true) {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isOpaque = false; backgroundColor = .clear; hasShadow = false // popups draw their own shadow and edge
    self.level = level; hidesOnDeactivate = false; isReleasedWhenClosed = false; ignoresMouseEvents = !clicks
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; appearance = NSAppearance(named: .aqua)
    let box = NSView(); box.wantsLayer = true; box.layer?.masksToBounds = false
    v.translatesAutoresizingMaskIntoConstraints = false; box.addSubview(v); contentView = box
    NSLayoutConstraint.activate([v.topAnchor.constraint(equalTo: box.topAnchor), v.leadingAnchor.constraint(equalTo: box.leadingAnchor)])
    if radius == 0 { NSLayoutConstraint.activate([v.bottomAnchor.constraint(equalTo: box.bottomAnchor), v.trailingAnchor.constraint(equalTo: box.trailingAnchor)]) }
  }
}
func placeLights(_ w: NSWindow) { // red, yellow and green sit inside the sidebar, as in the storyboard
  for (i, b) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() { if let b = w.standardWindowButton(b), let s = b.superview { let y = s.isFlipped ? 15 : s.bounds.height - 15 - b.frame.height; b.setFrameOrigin(NSPoint(x: 24 + CGFloat(i) * 22, y: max(0, y))) } } }
func makeWindow(_ v: NSView, _ size: NSSize, resizable: Bool) -> NSWindow {
  var mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]; if resizable { mask.insert(.resizable) }
  let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: mask, backing: .buffered, defer: false)
  w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.title = "Setups"; w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .aqua); w.contentView = v; w.backgroundColor = .white; w.setContentSize(size)
  if resizable { w.contentMinSize = NSSize(width: 1040, height: 560) }; w.collectionBehavior = [.moveToActiveSpace]; return w
}
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let m = Model(); var item: NSStatusItem!, sink: AnyCancellable?, bannerTimer: Timer?, clock: Timer?, keys: [EventHotKeyRef?] = []
  lazy var menuHost: NSHostingView<MenuPanel> = NSHostingView(rootView: MenuPanel(m: m, window: { [weak self] in self?.showMain() }, hide: { [weak self] in self?.menu.orderOut(nil) }))
  lazy var menu: Panel = Panel(menuHost, level: .statusBar, radius: 26)
  lazy var cardHost: NSHostingView<CardView> = NSHostingView(rootView: CardView(m: m)); lazy var card: Panel = Panel(cardHost, level: .statusBar, radius: 24)
  lazy var shade: Panel = Panel(NSHostingView(rootView: Outlines(m: m)), level: NSWindow.Level(NSWindow.Level.statusBar.rawValue - 1), radius: 0, clicks: false)
  lazy var note: Panel = Panel(NSHostingView(rootView: Banner(a: "", b: "")), level: .statusBar, radius: 22, clicks: false)
  lazy var mainWin: NSWindow = makeWindow(NSHostingView(rootView: MainView(m: m)), NSSize(width: 1060, height: 640), resizable: true)
  lazy var welcome: NSWindow = makeWindow(NSHostingView(rootView: Welcome(m: m) { [weak self] in self?.welcome.orderOut(nil); UserDefaults.standard.set(true, forKey: "welcomed"); self?.showMain() }), NSSize(width: 580, height: 516), resizable: false)

  func applicationDidFinishLaunching(_ n: Notification) {
    NSApp.appearance = NSAppearance(named: .aqua); buildMenu(); mainWin.delegate = self; welcome.delegate = self
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); item.button?.image = statusIcon(); item.button?.target = self; item.button?.action = #selector(toggle)
    m.onBusy = { [weak self] b in if b { self?.menu.orderOut(nil); self?.note.orderOut(nil) } }
    m.banner = { [weak self] a, b in self?.showBanner(a, b) }
    m.needAccess = { [weak self] in self?.showWelcome() }
    sink = m.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in DispatchQueue.main.async { self?.sync() } }
    NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.menu.orderOut(nil) }
    if let t = arg("--test") { test(t); return }
    hotKeys(); clock = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.tick() }
    if !AXIsProcessTrusted() || !UserDefaults.standard.bool(forKey: "welcomed") { showWelcome() } else if NSApp.isActive { showMain() }
  }
  func statusIcon() -> NSImage { let i = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { r in NSColor.black.setStroke(); let p = NSBezierPath(cgPath: Glyph().path(in: r).cgPath); p.lineWidth = 1.4; p.lineCapStyle = .round; p.stroke(); return true }; i.isTemplate = true; i.accessibilityDescription = "Setups"; return i }
  func buildMenu() { // Edit is needed so that pasting a link works
    let bar = NSMenu(); func add(_ t: String, _ a: [(String, Selector?, String)]) { let i = NSMenuItem(), s = NSMenu(title: t); a.forEach { $0.0 == "-" ? s.addItem(.separator()) : s.addItem(NSMenuItem(title: $0.0, action: $0.1, keyEquivalent: $0.2)) }; i.submenu = s; bar.addItem(i) }
    add("Setups", [("Permissions…", #selector(showWelcome), ""), ("-", nil, ""), ("Hide Setups", #selector(NSApplication.hide(_:)), "h"), ("Quit Setups", #selector(NSApplication.terminate(_:)), "q")])
    add("File", [("Close Window", #selector(NSWindow.performClose(_:)), "w")])
    add("Edit", [("Undo", Selector(("undo:")), "z"), ("-", nil, ""), ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
    add("Window", [("Show Setups", #selector(showMain), "0"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")]); NSApp.mainMenu = bar }
  func hotKeys() { var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)) // Control-Option-1 to 9
    onHotKey = { [weak self] i in if let m = self?.m, i < m.setups.count { m.check(i) } }
    InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in var id = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id); let n = Int(id.id); DispatchQueue.main.async { onHotKey(n) }; return noErr }, 1, &spec, nil, nil)
    for (i, k) in [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].enumerated() { var r: EventHotKeyRef?; RegisterEventHotKey(UInt32(k), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x53455455, id: UInt32(i)), GetApplicationEventTarget(), 0, &r); keys.append(r) } }
  func tick() { let c = Calendar.current.dateComponents([.weekday, .hour, .minute], from: Date()), now = c.hour! * 60 + c.minute!
    guard m.weekdays, (2...6).contains(c.weekday!), now >= 540, now < 570, UserDefaults.standard.string(forKey: "lastDay") != m.day(), m.phase == .idle, m.draft == nil else { return }
    UserDefaults.standard.set(m.day(), forKey: "lastDay"); m.check(0) }
  // windows
  func windowDidResize(_ n: Notification) { if let w = n.object as? NSWindow { placeLights(w) } }
  func windowDidResignKey(_ n: Notification) { if let w = n.object as? NSWindow { placeLights(w) } }
  func windowDidBecomeKey(_ n: Notification) { if let w = n.object as? NSWindow { placeLights(w) };  if n.object as? NSWindow === welcome { poll() } }
  func windowWillClose(_ n: Notification) { DispatchQueue.main.async { if !self.mainWin.isVisible && !self.welcome.isVisible { NSApp.setActivationPolicy(.accessory) } } }
  func front(_ w: NSWindow) { menu.orderOut(nil); NSApp.setActivationPolicy(.regular); if !w.isVisible { w.center() }; w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); placeLights(w); DispatchQueue.main.async { placeLights(w) } }
  @objc func showMain() { if !m.busy && m.draft == nil { m.reload() }; front(mainWin) }
  var pollTimer: Timer?
  @objc func showWelcome() { front(welcome); poll() }
  func poll() { pollTimer?.invalidate(); pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] t in guard let self, self.welcome.isVisible else { t.invalidate(); return }
    let p = AXIsProcessTrusted(); if p != self.m.canPlace { self.m.canPlace = p }
    if !self.m.canBrowse { DispatchQueue.global().async { let r = !controlled.map { mayControl($0, ask: false) }.contains(false); if r { DispatchQueue.main.async { self.m.canBrowse = true } } } } }; pollTimer?.fire() }
  func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { if !welcome.isVisible { showMain() }; return false }
  func applicationWillTerminate(_ n: Notification) { m.child?.terminate() }
  @objc func toggle() {
    if m.phase != .idle { sync(); return }; if menu.isVisible { menu.orderOut(nil); return }
    if m.draft == nil { m.reload() }
    let b = item.button?.window?.frame, s = item.button?.window?.screen ?? NSScreen.main!, v = s.visibleFrame, z = menuHost.fittingSize
    menu.setFrame(NSRect(x: max(v.minX + 8 - glassPad, min((b?.midX ?? v.maxX) - z.width / 2, v.maxX - z.width - 8 + glassPad)), y: v.maxY - z.height - 8 + glassPad, width: z.width, height: z.height), display: true); menu.makeKeyAndOrderFront(nil); menu.invalidateShadow() }
  var cardScreen: NSScreen?
  func sync() { // shows, sizes or hides the card and the layer behind it
    if menu.isVisible { let z = menuHost.fittingSize; if z != menu.frame.size { menu.setFrame(NSRect(x: menu.frame.minX, y: menu.frame.maxY - z.height, width: z.width, height: z.height), display: true) } }
    guard m.phase != .idle && m.phase != .locked else { card.orderOut(nil); shade.orderOut(nil); cardScreen = nil; return }
    let mouse = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
    let s = m.phase == .opening || m.phase == .checking ? screen(m.monitor) ?? NSScreen.main! : cardScreen ?? mouse ?? NSScreen.main!; cardScreen = s
    let z = cardHost.fittingSize, f = NSRect(x: (s.frame.midX - z.width / 2).rounded(), y: (s.frame.midY - z.height / 2 + 20).rounded(), width: z.width, height: z.height)
    if m.phase == .opening || !m.busy { if shade.frame != s.frame { shade.setFrame(s.frame, display: true) }; if !shade.isVisible { shade.orderFrontRegardless() } } else { shade.orderOut(nil) }
    if card.frame != f { card.setFrame(f, display: true); card.invalidateShadow() }
    if !card.isVisible { card.orderFrontRegardless(); card.invalidateShadow() }; if !m.busy && !card.isKeyWindow { card.makeKey() }
  }
  func showBanner(_ a: String, _ b: String) { note.contentView?.subviews.first.flatMap { $0 as? NSHostingView<Banner> }?.rootView = Banner(a: a, b: b)
    let v = (screen(m.monitor) ?? NSScreen.main!).visibleFrame; note.setFrame(NSRect(x: v.maxX - 348 - glassPad, y: v.maxY - 84 - glassPad, width: 332 + 2 * glassPad, height: 74 + 2 * glassPad), display: true); note.alphaValue = 1; note.orderFrontRegardless(); note.invalidateShadow()
    bannerTimer?.invalidate(); bannerTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in NSAnimationContext.runAnimationGroup { $0.duration = 0.4; self?.note.animator().alphaValue = 0 } completionHandler: { if self?.note.alphaValue == 0 { self?.note.orderOut(nil) } } } }
  func test(_ t: String) { // runs the looking part only, prints what happened, never opens, closes or replaces anything
    var seen: [Int] = []; if t == "save" { m.askSave(update: true); m.save() } else if t == "wrap" { m.wrap(0) } else if t == "snap" { m.closeAll() } else { m.check(0); if m.phase == .away { print("asked: open on this Mac?"); m.useThisMac() } }
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in if let l = self.m.live, seen.last != l { seen.append(l) }
      if !self.m.busy { print("phase:", self.m.phase, "| desktops:", seen, "| found:", self.m.fresh?.windows.count ?? 0, "| changes:", self.m.changes.count, "| open:", self.m.openIDs.count, "| notes:", self.m.notes); self.m.discard(); NSApp.terminate(nil) } } }
}
// MARK: checks (nothing on screen, nothing saved)
func snapshots(_ d: String) {
  let m = Model(); m.canPlace = true; let s = m.saved[0].setup
  func shot(_ n: String, _ v: some View, _ z: NSSize? = nil, _ p: Phase = .idle) { m.phase = p
    let h = NSHostingView(rootView: v), size = z ?? h.fittingSize, w = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: .aqua); w.isReleasedWhenClosed = false; w.contentView = h; h.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.35))
    if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(d)/\(n).png")) } }
  let big = NSSize(width: 1060, height: 640)
  shot("1-welcome", Welcome(m: m) {}); shot("3-glance", MainView(m: m), big)
  m.editing = s.windows.firstIndex { $0.urls.count == 3 }; shot("4-tabs", MainView(m: m), big); m.editing = nil
  m.draft = s; m.draft!.windows[0].desktop = 2; shot("3b-moved", MainView(m: m), big); m.draft = nil
  shot("5-menu", MenuPanel(m: m, window: {}, hide: {}))
  m.steps = s.all.indices.map { Step(state: $0 < 5 ? 2 : $0 == 5 ? 1 : 0, tabs: s.all[$0].urls.count) }; m.live = 2; shot("6-progress", CardView(m: m), nil, .opening); shot("6b-outlines", Outlines(m: m).background(.blue), NSSize(width: 2560, height: 1440), .opening)
  shot("6d-away", CardView(m: m), nil, .away); m.here = true; m.live = 1; m.steps = s.all.map { _ in Step() }; shot("6e-here", Outlines(m: m).background(.blue), NSSize(width: 1440, height: 900), .opening); m.here = false
  shot("10-snapping", CardView(m: m), nil, .snapping)
  if let i = m.saved.firstIndex(where: \.snap) { m.pick = i; shot("11-snapshot", MainView(m: m), big); m.pick = 0 }
  shot("6c-close", CardView(m: m), nil, .ready(4, ["Notes", "Preview"])); shot("7-ready", Banner(a: "Work is ready", b: "11 windows and 18 tabs open"))
  m.fresh = s; m.ticks = Set(s.all.indices).subtracting([3]); shot("2-save", CardView(m: m), nil, .review); shot("2a-ask", CardView(m: m), nil, .askSave); m.updating = true; shot("2b-confirm", CardView(m: m), nil, .confirm)
  m.changes = [Change(i: 0, kind: "new", url: "https://example.com/plan", title: "Plan"), Change(i: 1, kind: "changed", url: "https://dashboard.stripe.com/x", was: s.windows[1].urls[1], title: "Payments"), Change(i: 4, kind: "moved", dx: 0, dy: 0, width: 900, height: 900)]; m.ticks = [0, 2]; m.openIDs = ["1", "2"]; shot("8-wrap", CardView(m: m), nil, .wrap)
  m.notes = ["STILL OPEN: Notes, it may be asking about unsaved work"]; shot("9-trouble", CardView(m: m), nil, .trouble("Work is open, check this")); m.notes = []
}
func selfTest() { // pure logic, in a throwaway copy of the data
  func ok(_ n: String, _ b: Bool) { print(b ? "ok  " : "FAIL", n) }
  var w = Win(monitor: "x", dx: 0, dy: 0, width: 1, height: 1, activeTab: 2, tabs: ["a", "b", "c", "d"])
  let names = ["a", "b", "c", "d"]; var good = true
  for f in 0..<4 { for a in 0..<4 { for b in 0..<4 { var x = w; x.activeTab = f + 1; x.move(a, b); if x.urls[x.front] != names[f] || x.urls.count != 4 { good = false } }; if a != f { var y = w; y.activeTab = f + 1; y.drop(a); if y.urls[y.front] != names[f] { good = false } } } }
  ok("moving and removing tabs keeps the front tab", good); w.tabs = ["a"]; w.drop(0); ok("last tab cannot be removed", w.urls.count == 1)
  let m = Model(), s = m.saved[0].setup, raw = try! Data(contentsOf: m.saved[0].file), back = try! JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(s))
  ok("reading and writing a setup loses nothing", back == s && s.windows.count == ((try! JSONSerialization.jsonObject(with: raw) as! [String: Any])["windows"] as! [Any]).count)
  m.changes = [Change(i: 0, kind: "new", url: "https://n.example"), Change(i: 0, kind: "gone", url: s.windows[0].urls[0]), Change(i: 1, kind: "changed", url: "https://c.example", was: s.windows[1].urls[0]), Change(i: 2, kind: "moved", dx: 5, dy: 6, width: 7, height: 8)]
  m.ticks = [0, 1, 2]; let r = m.applied(s); ok("wrap up keeps only ticked changes", r.windows[0].urls == Array(s.windows[0].urls.dropFirst()) + ["https://n.example"] && r.windows[1].urls[0] == "https://c.example" && r.windows[2] == s.windows[2])
  m.editing = 0; m.addLink("--load-extension=/tmp/x"); m.addLink("javascript://x.y/"); ok("unsafe links are refused", m.draft == nil); m.addLink("example.com/a"); ok("plain links get https", m.draft?.windows[0].urls.last == "https://example.com/a"); m.draft = nil
  let pb = NSPasteboard.withUniqueName(); m.board = pb; m.copy(s.windows[0].urls[0]); ok("copy link gives the exact saved address", pb.string(forType: .string) == s.windows[0].urls[0] && m.draft == nil); m.copied = nil
  m.phase = .review; m.updating = true; m.fresh = s; m.ticks = Set(s.all.indices); m.replace(); m.keep(); ok("no replace without the second confirmation", try! Data(contentsOf: m.saved[0].file) == raw && m.phase == .review)
  m.ticks = [0]; ok("unticked windows are left out", m.chosen?.windows.count == 1 && m.chosen?.apps?.isEmpty == true)
  m.phase = .idle; var sn = s; sn.title = "28 Dec, 18:02"; sn.base = "setup.json"; sn.changed = [Note(kind: "new", title: "x")]; m.saved.append(Saved(file: dir.appendingPathComponent("snapshots/none.json"), setup: sn)); m.pick = m.saved.count - 1
  m.adopt(); m.replace(); let same = try! Data(contentsOf: m.saved[0].file) == raw; ok("a snapshot cannot replace Work without the second confirmation", same && m.phase == .review && m.current?.main == true); ok("snapshots stay out of the menu and shortcuts", !m.setups.contains { $0.snap }); m.reload()
  let t = dir.appendingPathComponent("setup-selftest.json"); var c = s; c.title = "Selftest"; ok("write", m.write(c, to: t)); ok("a new setup is listed after Work", Saved.all().first?.main == true && Saved.all().contains { $0.name == "Selftest" }); try? FileManager.default.removeItem(at: t); ok("Work file unchanged", try! Data(contentsOf: m.saved[0].file) == raw)
  // do clicks reach the buttons that sit in the title bar area?
  let win = makeWindow(NSHostingView(rootView: MainView(m: { m.phase = .idle; m.editing = nil; m.fresh = nil; return m }())), NSSize(width: 1060, height: 640), resizable: true); win.center(); win.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); win.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.4))
  placeLights(win); if let o = arg("--frame"), let v = win.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: o)) }
  if let b = win.standardWindowButton(.closeButton) { let p = b.convert(NSPoint(x: 7, y: 7), to: nil), h = win.contentView!.superview!.hitTest(p); ok("the red button can be clicked", h === b || h?.isDescendant(of: b) == true) }
  func click(_ x: CGFloat, _ y: CGFloat) { let p = NSPoint(x: x, y: win.frame.height - y); for (k, ty) in [NSEvent.EventType.leftMouseDown, .leftMouseUp].enumerated() { win.sendEvent(NSEvent.mouseEvent(with: ty, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + Double(k) * 0.05, windowNumber: win.windowNumber, context: nil, eventNumber: k, clickCount: 1, pressure: 1)!); RunLoop.main.run(until: Date().addingTimeInterval(0.15)) } }
  let e = s.windows.firstIndex { $0.urls.count > 1 } ?? 0; m.editing = e; pb.clearContents(); RunLoop.main.run(until: Date().addingTimeInterval(0.4)); click(979, 264); ok("clicking the copy button copies that tab", pb.string(forType: .string) == s.windows[e].urls[0] && m.draft == nil); pb.releaseGlobally(); m.board = .general; m.editing = nil; RunLoop.main.run(until: Date().addingTimeInterval(0.3))
  let before = m.searching; for y in stride(from: 22.0, through: 46, by: 8) { m.searching = before; click(919, y); print("    click on Search at y \(y):", m.searching != before ? "works" : "no effect", String(describing: win.contentView!.superview!.hitTest(NSPoint(x: 919, y: win.frame.height - y)).map { type(of: $0) })) }
}
func ownWindows(_ w: [NSWindow], _ file: String) { // a picture of this app's own windows only, which needs no screen recording access
  typealias F = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
  guard let h = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { print("no window pictures"); return }
  var ids: [UnsafeRawPointer?] = w.reversed().map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
  guard let list = CFArrayCreate(nil, &ids, ids.count, nil), let i = unsafeBitCast(h, to: F.self)(.null, list, 0)?.takeRetainedValue() else { print("no picture"); return }
  try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
}
func glassTest(_ out: String) { // real glass only draws on screen: shows the panels for a moment over a bright, a colourful and a dark backdrop of its own
  let m = Model(), f = NSScreen.main!.frame, s = m.saved[0].setup; m.canPlace = true; m.steps = s.all.indices.map { Step(state: $0 < 5 ? 2 : $0 == 5 ? 1 : 0, tabs: s.all[$0].urls.count) }
  struct Back: View { let k: Int; var body: some View { ZStack { [Color.white, Color(0x5B8DEF), Color(0x16171C)][k]; if k == 1 { LinearGradient(colors: [Color(0xFFC9A3), Color(0x4CC3D9), Color(0x4A78D8)], startPoint: .topTrailing, endPoint: .bottomLeading) }
    Text(String(repeating: "Some text behind the glass, to check that it stays readable. ", count: 260)).font(.system(size: 14)).foregroundStyle(k == 2 ? .white.opacity(0.8) : .black.opacity(0.75)) } } }
  func put(_ v: NSView, _ x: CGFloat, _ top: CGFloat) -> Panel { let p = Panel(v, level: .statusBar, radius: 24), z = v.fittingSize; p.setFrame(NSRect(x: f.minX + x, y: f.maxY - top - z.height, width: z.width, height: z.height), display: true); p.orderFrontRegardless(); return p }
  for k in 0..<3 { let b = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false); b.isReleasedWhenClosed = false; b.level = .floating; b.contentView = NSHostingView(rootView: Back(k: k)); b.orderFrontRegardless()
    m.phase = .opening; let a = put(NSHostingView(rootView: MenuPanel(m: m, window: {}, hide: {})), 1040, 130), n = put(NSHostingView(rootView: Banner(a: "Work is ready", b: "12 windows and 18 tabs open")), 1040, 30), c = put(NSHostingView(rootView: CardView(m: m)), 20, 30)
    let m2 = Model(); m2.phase = .ready(4, ["Notes", "Preview"]); let d = put(NSHostingView(rootView: CardView(m: m2)), 490, 30)
    RunLoop.main.run(until: Date().addingTimeInterval(1.2)); ownWindows([b, c, d, n, a], "\(out)/glass-\(k).png"); [a, n, c, d].forEach { $0.orderOut(nil) }; b.orderOut(nil) }
  m.phase = .idle; let w = makeWindow(NSHostingView(rootView: MainView(m: m)), NSSize(width: 1060, height: 640), resizable: true); w.center(); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); placeLights(w); RunLoop.main.run(until: Date().addingTimeInterval(1)); placeLights(w); ownWindows([w], "\(out)/glass-main.png"); m.editing = s.windows.firstIndex { $0.urls.count > 1 } ?? 0; m.copied = s.windows[m.editing!].urls[0]; RunLoop.main.run(until: Date().addingTimeInterval(0.6)); placeLights(w); ownWindows([w], "\(out)/glass-tabs.png"); w.orderOut(nil)
}
struct IconView: View { var body: some View { Badge(824).padding(100) } }
@main struct Main { static func main() {
  let a = NSApplication.shared; a.appearance = NSAppearance(named: .aqua)
  if let d = arg("--snapshots") { a.setActivationPolicy(.prohibited); snapshots(d); return }
  if let d = arg("--glass") { a.setActivationPolicy(.accessory); glassTest(d); return }
  if args.contains("--selftest") { a.setActivationPolicy(.accessory); selfTest(); return }
  if let p = arg("--icon") { MainActor.assumeIsolated { let r = ImageRenderer(content: IconView()); if let i = r.cgImage { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: p)) } }; return }
  let d = Delegate(); a.setActivationPolicy(.accessory); a.delegate = d; a.run() } }
