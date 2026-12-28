// Restores the saved Chrome windows. Usage: osascript -l JavaScript restore.js setup.json [--dry-run]
// More: --here opens everything on the MacBook, scaled to fit, when the saved monitor is not connected (one MacBook desktop per saved desktop).
// --progress prints a STEP line per window while it works, --changes lists what differs from the saved setup (changes nothing),
// --close-windows id,id asks exactly those Chrome windows to close.
// Reuses windows that are already open, only adds what is missing, and closes other tabs and apps only with --close-others.
ObjC.import("AppKit"); ObjC.import("CoreGraphics"); ObjC.import("Foundation");
const c = Application("Google Chrome"), se = Application("System Events");
const proc = () => se.processes.byName("Google Chrome");
const host = u => (u.match(/^[a-z-]+:\/\/([^\/?#]+)/i) || [, u])[1];
const key = u => u.replace(/\?[^#]*/, "");
function until(f, secs) { for (let i = 0; i < secs * 5; i++) { try { const r = f(); if (r) return r; } catch (e) {} delay(0.2); } return null; }
const ids = () => c.windows().map(w => String(w.id()));

// Apps that change address by themselves: any open page of the app counts as the saved tab. So does any page of a site saved by its home page.
const ROAMS = /^https:\/\/(mail\.google\.com|web\.telegram\.org|app\.slack\.com|web\.whatsapp\.com|salesiq\.zoho\.in|open\.spotify\.com|music\.youtube\.com)\//;
const roams = t => ROAMS.test(t) || /^https?:\/\/[^\/?#]+\/?$/.test(t);
function score(saved, urls) { // how well an open window fits (exact = 1, same page with other settings = 0.9, same site = 0.5) and which exact tabs it lacks
  const left = urls.map((u, k) => ({ u, k })), missing = [], kept = []; let s = 0, rest = saved.slice();
  const pass = (same, worth, found) => { rest = rest.filter(t => { const i = left.findIndex(x => same(x.u, t)); if (i < 0) return true;
    const x = left.splice(i, 1)[0]; s += worth; if (found(t)) kept.push(x.k); else missing.push(t); return false; }); };
  pass((u, t) => u === t, 1, () => true);
  pass((u, t) => key(u) === key(t), 0.9, roams);
  pass((u, t) => host(u) === host(t), 0.5, roams);
  const need = missing.concat(rest);
  return { ratio: s / saved.length, kept, missing: saved.filter(t => { const i = need.indexOf(t); if (i < 0) return false; need.splice(i, 1); return true; }) };
}
function onBig(mon) {
  const a = ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(17, 0)));
  return JSON.stringify(a.filter(w => w.kCGWindowLayer === 0).map(w => [w.kCGWindowNumber, w.kCGWindowBounds]));
}
function settle() { let p = "", n = 0; for (let i = 0; i < 25 && n < 4; i++) { const x = onBig(); n = x === p ? n + 1 : 0; p = x; delay(0.15); } }
ObjC.bindFunction("CGSMainConnectionID", ["int", []]);
ObjC.bindFunction("CGSCopyManagedDisplaySpaces", ["id", ["int"]]);
ObjC.bindFunction("CGSCopySpacesForWindows", ["id", ["int", "int", "id"]]);
ObjC.bindFunction("CGDisplayCreateUUIDFromDisplayID", ["id", ["unsigned int"]]);
ObjC.bindFunction("CFUUIDCreateString", ["id", ["void *", "id"]]);
function spaces(mon) { // what macOS says: all spaces of this monitor, the normal desktops among them, and the one showing
  const scr = $.NSScreen.screens.js.find(s => s.frame.origin.x === mon.x && s.frame.size.width === mon.w && s.frame.size.height === mon.h);
  const uuid = ObjC.unwrap($.CFUUIDCreateString(null, $.CGDisplayCreateUUIDFromDisplayID(ObjC.unwrap(scr.deviceDescription.objectForKey("NSScreenNumber")))));
  const all = ObjC.deepUnwrap($.CGSCopyManagedDisplaySpaces($.CGSMainConnectionID()));
  const m = all.find(d => d["Display Identifier"] === uuid);
  if (!m) throw new Error("macOS did not report the desktops of this monitor (is 'Displays have separate Spaces' on?)");
  const ids = m.Spaces.map(x => x.ManagedSpaceID), desks = m.Spaces.filter(x => x.type === 0).map(x => x.ManagedSpaceID);
  return { ids, desks, cur: m["Current Space"].ManagedSpaceID };
}
const deskCount = mon => spaces(mon).desks.length;
const deskNow = mon => { const x = spaces(mon); return x.desks.indexOf(x.cur) + 1; };
function goTo(desktop, mon) { // switch one step at a time and check with macOS after each step
  for (let tries = 0; tries < 20; tries++) {
    const x = spaces(mon), target = x.desks[desktop - 1];
    if (!target) throw new Error("desktop " + desktop + " does not exist");
    if (x.cur === target) { settle(); delay(0.2); if (spaces(mon).cur === target) return; continue; }
    $.CGWarpMouseCursorPosition({ x: mon.x + mon.w / 2, y: mon.top + mon.h / 2 }); delay(0.2);
    se.keyCode(x.ids.indexOf(x.cur) < x.ids.indexOf(target) ? 124 : 123, { using: "control down" });
    for (let i = 0; i < 15 && spaces(mon).cur === x.cur; i++) delay(0.1);
    delay(0.3);
  }
  throw new Error("could not switch to desktop " + desktop);
}
// Adding and removing desktops goes through Mission Control, which describes its buttons to Accessibility.
function missionControl(work) {
  const sh = Application.currentApplication(); sh.includeStandardAdditions = true;
  const idOf = e => { try { return e.attributes.byName("AXIdentifier").value(); } catch (x) { return ""; } };
  const shown = () => { for (const p of ["WindowManager", "Dock"]) { try { const g = se.processes.byName(p).groups().filter(e => idOf(e) === "mc.display"); if (g.length) return g; } catch (e) {} } return null; };
  sh.doShellScript("open -a 'Mission Control'"); const g = until(shown, 5); if (!g) throw new Error("Mission Control did not open");
  // The strip of desktops is looked up afresh each time and must match what macOS reports, because it animates after every change.
  const bar = mon => shown().find(e => { const [x, y] = e.position(); return Math.abs(x - mon.x) < 5 && Math.abs(y - mon.top) < 5; }).groups().find(e => idOf(e) === "mc.spaces");
  try { delay(0.8); return work({
    desks: mon => until(() => { const b = bar(mon).lists[0].buttons(); return b.length === spaces(mon).ids.length && b.every(x => x.role() === "AXButton") ? b : null; }, 5),
    add: mon => { const point = dy => $.CGEventPost(0, $.CGEventCreateMouseEvent(null, 5, { x: mon.x + mon.w / 2, y: mon.top + dy }, 0)); point(30); delay(0.1); point(2); // the add button works once the strip is expanded, which the pointer does at the top edge
      return until(() => { const b = bar(mon).buttons().find(e => idOf(e) === "mc.spaces.add"); return b && b.position()[1] > mon.top ? b : null; }, 4); } });
  } finally { if (shown()) se.keyCode(53); until(() => !shown(), 4); delay(0.5); }
}
function addDesktops(mon, want) { // returns how many there are afterwards
  if (deskCount(mon) < want) missionControl(strip => { for (let n = deskCount(mon); n < want; n++) { const b = strip.add(mon); if (!b) return; delay(0.5); b.actions.byName("AXPress").perform(); if (!until(() => deskCount(mon) > n, 4)) return; delay(0.3); } });
  return deskCount(mon);
}
function emptyDesktops(mon, look) { // the numbers of the desktops of this monitor without a window of any app
  const { desks, cur } = spaces(mon), unsure = {}, used = new Set();
  const real = w => { const b = w.kCGWindowBounds; return w.kCGWindowLayer === 0 && w.kCGWindowAlpha > 0 && b.Width >= 100 && b.Height >= 100 && !/^(Dock|WindowManager|Window Server|Setups)$/.test(w.kCGWindowOwnerName)
    && b.X + b.Width > mon.x && b.X < mon.x + mon.w && b.Y + b.Height > mon.top && b.Y < mon.top + mon.h; }; // not parked off screen
  const list = () => ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(0, 0))).filter(real), on = w => ObjC.deepUnwrap($.CGSCopySpacesForWindows($.CGSMainConnectionID(), 7, $([w.kCGWindowNumber]))) || [];
  list().forEach(w => { const o = on(w); if (o.length !== 1) return; if (w.kCGWindowOwnerName === "Claude") unsure[o[0]] = 1; else used.add(o[0]); }); // Claude keeps hidden spare windows, so those are looked at below
  desks.forEach((id, i) => { if (used.has(id) || !unsure[id]) return; if (id !== cur) { if (!look) return used.add(id); goTo(i + 1, mon); delay(0.4); }
    if (list().some(w => w.kCGWindowIsOnscreen && on(w).includes(id))) used.add(id); });
  const empty = desks.map((_, i) => i + 1).filter(n => !used.has(desks[n - 1])); return empty.length === desks.length ? empty.slice(1) : empty; // one always stays
}
function removeEmptyDesktops(mons) { // returns how many were removed
  const jobs = mons.map(mon => ({ mon, gone: emptyDesktops(mon, true).map(n => spaces(mon).desks[n - 1]) })).filter(j => j.gone.length); let count = 0;
  if (jobs.length) missionControl(strip => jobs.forEach(({ mon, gone }) => gone.reverse().forEach(id => { const { ids } = spaces(mon), all = strip.desks(mon); if (!all || ids.indexOf(id) < 0) return;
    all[ids.indexOf(id)].actions.byName("AXRemoveDesktop").perform(); if (until(() => !spaces(mon).ids.includes(id), 4)) count++; delay(0.4); })));
  return count;
}
const near = (g, b) => ["x", "y", "width", "height"].every(k => Math.abs(g[k] - b[k]) <= 2);
const q = x => "'" + x.replace(/'/g, "'\\''") + "'";
function openWindow(s, dir) { // Chrome opens one window, in the given profile, with all tabs
  const before = ids(), sh = Application.currentApplication(); sh.includeStandardAdditions = true;
  sh.doShellScript("open -g -na 'Google Chrome' --args --profile-directory=" + q(dir) + " --new-window " + s.tabs.map(q).join(" "));
  const id = until(() => ids().find(i => !before.includes(i)), 10);
  if (!id) throw new Error("Chrome did not open a window");
  const w = c.windows.byId(id);
  until(() => w.tabs.length >= s.tabs.length, 5);
  w.activeTabIndex = s.activeTab + Math.max(0, w.tabs.length - s.tabs.length); // Chrome may put pinned or startup tabs in front
  return w;
}
const plain = t => t.replace(/[\u200e\u200f\u202a-\u202e\u2066-\u2069]|🔊/gu, "").replace(/\s+/g, " ").trim(); // titles without the sound icon and hidden direction marks
const titled = (full, t) => { const [a, ...z] = plain(t).split("…"), f = plain(full), e = z.join("…"); return f.startsWith(a) && (!e || f.indexOf(e, a.length) >= 0); }; // Chrome shortens long titles in the middle with …
function profileOf(b, title) { // profile name of the visible window with these bounds (and title, if given)
  const x = proc().windows().find(v => { const [x, y] = v.position(), [w, h] = v.size(); return near({ x, y, width: w, height: h }, b) && (!title || titled(v.name(), title)); });
  return x ? x.name().split(" - Google Chrome - ").pop() : null;
}
const named = n => /(^|— )Claude$/.test(n);
// Claude has one main window (its title ends in "Claude") and can have extra ones, titled with just their chat. A saved extra window has the chat's id in "chat" and its title in "name".
const label = a => a.chat ? a.name + " (Claude window)" : a.app + " app";
const stdWins = app => { const p = se.processes.whose({ name: app })(); return p.length ? p[0].windows().filter(v => v.subrole() === "AXStandardWindow") : []; };
const chatOf = t => plain(t).replace(/(^| — )Claude$/, "");
let mainChat = null; // what the main Claude window showed when it was last seen (macOS only shows the windows of the current desktop)
const findWin = a => { const all = stdWins(a.app); if (a.app !== "Claude") return all[0]; const main = all.find(v => named(v.name())); if (main) mainChat = chatOf(main.name()); return all.find(v => a.chat ? !named(v.name()) && plain(v.name()) === plain(a.name) : named(v.name())); };
const claudeMenu = (menu, item) => se.processes.byName("Claude").menuBars[0].menuBarItems.byName(menu).menus[0].menuItems.byName(item);
function openChat(a) { // shows the chat in the main window, then moves it to a window of its own
  if (!/^local_[0-9a-f-]{36}$/.test(a.chat)) throw new Error("not a Claude chat id");
  const sh = Application.currentApplication(); sh.includeStandardAdditions = true;
  const chat = () => { const v = stdWins("Claude").find(v => named(v.name())); return v ? chatOf(v.name()) : null; };
  const before = chat() || mainChat; sh.doShellScript("open 'claude://claude.ai/epitaxy/" + a.chat + "'");
  const shown = until(() => findWin(a) || chat() === plain(a.name), 15);
  if (!shown) throw new Error("the chat " + a.name + " did not open (was it renamed or deleted?)");
  if (findWin(a)) return findWin(a);
  delay(0.5); claudeMenu("Window", "Move to New Window").click();
  if (!until(() => findWin(a), 8)) return null;
  if (before && before !== plain(a.name)) try { // the main window goes back to the chat it was showing
    for (let i = 0; i < 3 && chat() !== before; i++) { stdWins("Claude").find(v => named(v.name())).actions.byName("AXRaise").perform(); delay(0.4); claudeMenu("Go", "Back").click(); until(() => chat() === before, 2); }
  } catch (e) {}
  return findWin(a);
}
const boxOf = v => { const [x, y] = v.position(), [width, height] = v.size(); return { x, y, width, height }; };
const setBox = (v, b) => { v.position = [b.x, b.y]; delay(0.2); v.size = [b.width, b.height]; delay(0.2); v.position = [b.x, b.y]; delay(0.3); };
const fullScreen = app => { const pids = $.NSWorkspace.sharedWorkspace.runningApplications.js.filter(a => ObjC.unwrap(a.localizedName) === app).map(a => Number(a.processIdentifier)), all = ObjC.deepUnwrap($.CGSCopyManagedDisplaySpaces($.CGSMainConnectionID())) || []; // is this app in a full screen space of its own?
  return all.some(d => (d.Spaces || []).some(x => x.type !== 0 && ((x.TileLayoutManager || {}).TileSpaces || []).some(t => pids.includes(Number(t.pid))))); };
const isFull = v => { try { return v.attributes.byName("AXFullScreen").value() === true; } catch (e) { return false; } };
// With one screen a window changes desktop by being held at its title bar while the desktop is switched.
function carry(point, desktop, mon) {
  const ev = (type, p) => $.CGEventPost(0, $.CGEventCreateMouseEvent(null, type, p, 0));
  const target = spaces(mon).desks[desktop - 1]; let p = point;
  ev(5, p); delay(0.2); ev(1, p); delay(0.2);
  try {
    for (let i = 1; i <= 3; i++) { p = { x: point.x + i * 3, y: point.y + i * 2 }; ev(6, p); delay(0.05); }
    for (let tries = 0; tries < 16; tries++) {
      const x = spaces(mon); if (x.cur === target) break;
      se.keyCode(x.ids.indexOf(x.cur) < x.ids.indexOf(target) ? 124 : 123, { using: "control down" });
      for (let i = 0; i < 15 && spaces(mon).cur === x.cur; i++) delay(0.1);
      delay(0.4);
    }
  } finally { ev(2, p); }
  delay(0.4);
}
// The saved places, scaled from the big monitor to this screen. Same order from left to right; overlaps where the minimum width needs it.
const MIN = 500;
function fitHere(setup, every, big, name, have) {
  const v = $.NSScreen.screens.js.find(s => s.localizedName.js === name), f = v.frame, u = v.visibleFrame, off = f.origin.y + f.size.height - u.origin.y - u.size.height;
  const all = every.filter(w => w.monitor === big);
  const kx = u.size.width / Math.max(...all.map(w => w.dx + w.width)), ky = u.size.height / Math.max(...all.map(w => w.dy + w.height));
  all.forEach(w => { const width = Math.min(u.size.width, Math.max(MIN, Math.round(w.width * kx))), height = Math.round(w.height * ky);
    w.dx = Math.max(0, Math.min(Math.round(w.dx * kx), u.size.width - width)) + (u.origin.x - f.origin.x); w.dy = Math.round(w.dy * ky) + off;
    w.width = width; w.height = height; w.monitor = name; w.desktop = Math.min(w.desktop || 1, have); });
  setup.desktops = { [name]: have };
}
// A full screen window is in a space of its own. Go there, turn full screen off, and wait until macOS has put it back on a desktop.
function leaveFullScreen(app) {
  Application(app).activate(); delay(1.2);
  const v = until(() => se.processes.byName(app).windows().find(w => w.subrole() === "AXStandardWindow" && isFull(w)), 6);
  if (!v) return false;
  v.attributes.byName("AXFullScreen").value = false;
  const ok = until(() => !fullScreen(app), 8); delay(1.2); return !!ok;
}
// Puts another app's window (Claude) on its saved desktop and position. Opens the app if needed, never closes anything.
function placeApp(a, mon, n, side) {
  if (fullScreen(a.app) && !leaveFullScreen(a.app)) return "FAILED: it did not leave full screen";
  const b = { x: mon.x + a.dx, y: mon.top + a.dy, width: a.width, height: a.height };
  const look = () => { try { return findWin(a); } catch (e) { return null; } };
  const seenOn = lg => { for (const d of [a.desktop].concat(Array.from({ length: n }, (_, i) => i + 1).filter(i => i !== a.desktop))) {
    goTo(d, lg, n); delay(0.5); if (look()) return d; } return null; };
  const done = v => { if (!side) { const g = boxOf(v); if (g.width > b.width + 2) { b.width = g.width; b.x = Math.max(mon.x, Math.min(b.x, mon.x + mon.w - g.width)); setBox(v, b); } } // wider than asked: that is the app's minimum
    return near(boxOf(v), b) ? "in place" : "NOT in place: " + JSON.stringify(boxOf(v)); };
  const start = () => { if (a.chat) return openChat(a); const sh = Application.currentApplication(); sh.includeStandardAdditions = true;
    sh.doShellScript("open -a " + q(a.app)); const v = until(look, a.app === "Claude" ? 6 : 20); if (v || a.app !== "Claude") return v;
    try { claudeMenu("Window", "Show Main Window").click(); } catch (e) {} return until(look, 10); };
  if (!a.desktop) { const v = look() || start(); if (!v) return "FAILED: no window found"; if (isFull(v)) return "SKIPPED, it is full screen"; setBox(v, b); return done(v); }
  let d = seenOn(mon), v = look(), how = "already open";
  if (!d) { goTo(a.desktop, mon, n); v = start(); how = "opened"; delay(1); d = deskNow(mon) || a.desktop; } // macOS may have switched to where the window appeared
  if (!v) return "FAILED: no window found";
  if (isFull(v)) return "SKIPPED, it is full screen";
  if (d && d !== a.desktop) { // same trick as Chrome: via the built-in display, then back while the target desktop shows
    const o = boxOf(v), onSide = side && o.x + o.width / 2 >= side.x && o.x + o.width / 2 < side.x + side.w && o.y + o.height / 2 >= side.top && o.y + o.height / 2 < side.top + side.h;
    if (!side) { goTo(d, mon); Application(a.app).activate(); delay(0.3); v = look() || v; v.actions.byName("AXRaise").perform(); delay(0.3); setBox(v, { x: mon.x, y: mon.top + 40, width: mon.w, height: 600 }); const g = boxOf(v); carry({ x: g.x + g.width / 2, y: g.y + 6 }, a.desktop, mon); }
    else if (!onSide) setBox(v, { x: side.x + 50, y: side.top + 50, width: 900, height: 700 });
    goTo(a.desktop, mon, n); delay(0.3); v = look(); if (!v) return "FAILED: lost the window while moving it"; how = (how === "opened" ? "opened, " : "") + "moved from desktop " + d;
  }
  setBox(v, b);
  const now = seenOn(mon); v = look();
  if (!v) return "FAILED: no window found after moving";
  return how + ", " + (now === a.desktop ? "confirmed on desktop " + now : "WRONG DESKTOP, wanted " + a.desktop + ", seen on " + now) + ", " + done(v);
}
// Closing what is not part of the setup. Everything is asked to close normally, nothing is forced, so unsaved work can still be kept.
function closeChrome(list) { // [{ win, tabs: [ids] or null for the whole window }], returns what stayed open
  list.forEach(x => { try { const w = c.windows.byId(x.win); if (!x.tabs) w.close(); else x.tabs.forEach(t => { try { w.tabs.byId(t).close(); } catch (e) {} }); } catch (e) {} });
  delay(1);
  return list.filter(x => { if (!ids().includes(String(x.win))) return false; if (!x.tabs) return true; const now = c.windows.byId(x.win).tabs.id().map(String); return x.tabs.some(t => now.includes(String(t))); });
}
const KEEP = ["com.google.Chrome", "com.apple.finder", "com.apple.systemevents"];
function otherApps(keepNames) { // normal apps with a Dock icon that are not part of the setup
  return $.NSWorkspace.sharedWorkspace.runningApplications.js.filter(a => Number(a.activationPolicy) === 0)
    .map(a => ({ name: ObjC.unwrap(a.localizedName) || "", id: ObjC.unwrap(a.bundleIdentifier) || "", pid: Number(a.processIdentifier) }))
    .filter(a => !KEEP.includes(a.id) && !a.id.startsWith("local.worksetup.") && !keepNames.includes(a.name));
}
function quitApps(list) { // returns the ones still open, for example because they ask about unsaved work
  const sh = Application.currentApplication(); sh.includeStandardAdditions = true;
  const alive = a => sh.doShellScript("ps -p " + a.pid + " -o pid= || true").trim() !== "";
  list.forEach(a => { const r = $.NSRunningApplication.runningApplicationWithProcessIdentifier(a.pid); if (!r.isNil()) r.terminate; });
  for (let i = 0; i < 16 && list.some(alive); i++) delay(0.5);
  return list.filter(alive);
}
const canonical = u => u; // hook: map a login redirect back to the page it stands for
function matchUp(windows, live, obey) { // which open window is which saved one, best fit first
  const pairs = [], match = {}, used = {};
  windows.forEach((s, i) => live.forEach(l => { if (s.reuse === false && obey) return; const r = score(s.tabs, l.urls.map(canonical)); if (r.ratio >= 0.5) pairs.push({ i, l, r }); }));
  pairs.sort((a, b) => b.r.ratio - a.r.ratio).forEach(p => { if (!match[p.i] && !used[p.l.id]) { match[p.i] = p; used[p.l.id] = 1; } });
  return match;
}
function run(argv) {
  const dry = argv.includes("--dry-run"), t0 = Date.now(), late = () => Date.now() - t0 > 180000; // stop starting new work after 3 min
  const say = argv.includes("--progress") ? x => console.log(x) : () => {}, changes = argv.includes("--changes");
  if (argv.includes("--close-windows")) {
    const left = closeChrome(argv[argv.indexOf("--close-windows") + 1].split(",").filter(Boolean).map(win => ({ win, tabs: null })));
    return (left.length ? "STILL OPEN: Chrome kept " + left.length + " window(s) open, probably to ask you something\n" : "") + "took " + Math.round((Date.now() - t0) / 1000) + "s";
  }
  const setup = JSON.parse($.NSString.stringWithContentsOfFileEncodingError(argv[0], 4, null).js);
  // A saved local page that is gone is replaced by its backup copy in pages/.
  const fm = $.NSFileManager.defaultManager, dir = (argv[0].replace(/[^\/]*$/, "") || "./").replace(/snapshots\/$/, ""); // snapshots share the pages folder
  const backup = u => { if (!u.startsWith("file:///")) return u; const p = decodeURIComponent(u.slice(7).split(/[?#]/)[0]);
    const copy = dir + "pages/" + p.split("/").pop();
    return !fm.fileExistsAtPath(p) && copy.startsWith("/") && fm.fileExistsAtPath(copy) ? "file://" + encodeURI(copy) : u; };
  setup.windows.forEach(w => { w.tabs = w.tabs.map(backup); });
  const apps = setup.apps || [], appsOnly = argv.includes("--apps-only"); // --apps-only leaves Chrome alone
  const every = setup.windows.concat(apps); if (appsOnly) setup.windows = [];
  const log = [], primaryH = $.NSScreen.screens.js[0].frame.size.height;
  const screens = {}; $.NSScreen.screens.js.forEach(s => { const f = s.frame;
    screens[s.localizedName.js] = { x: f.origin.x, w: f.size.width, h: f.size.height, top: primaryH - f.origin.y - f.size.height }; });
  // Without the saved monitor: everything on this screen, if asked.
  const big = Object.keys(setup.desktops)[0], here = argv.includes("--here") && !screens[big];
  const main = here ? $.NSScreen.screens.js[0].localizedName.js : big, wanted = Math.max(0, ...every.filter(w => w.monitor === big).map(w => w.desktop || 0));
  if (screens[main] && !changes && !dry && deskCount(screens[main]) < wanted) { say("STAGE Adding desktops"); try { addDesktops(screens[main], wanted); } catch (e) { log.push("WARNING: could not add desktops: " + e.message); } say("STAGE "); }
  const desksThen = mon => dry ? Math.max(deskCount(mon), wanted) : deskCount(mon); // a look ahead counts the desktops that a real run adds
  if (here) fitHere(setup, every, big, main, desksThen(screens[main]));
  const side0 = here ? null : screens["Built-in Retina Display"];
  // Stop before touching any window if there are still too few desktops.
  const need = Math.max(0, ...setup.windows.concat(apps).map(w => w.desktop || 0));
  const bigName = Object.keys(setup.desktops)[0], have = screens[bigName] ? desksThen(screens[bigName]) : 0;
  if (!changes && need && !screens[bigName]) return "STOPPED, nothing changed: the monitor " + bigName + " is not connected.";
  if (!changes && have < need) return "STOPPED, nothing changed: the monitor has " + have + " desktops and this setup needs " + need + ". Add desktops in Mission Control, then run again.";
  Object.keys(setup.desktops).forEach(k => { setup.desktops[k] = have; });
  if (!appsOnly && !c.running()) { if (changes) return "took 0s"; if (dry) return "Chrome is closed; a real run would open every window."; c.launch(); delay(5); }
  const live = appsOnly ? [] : c.windows().map(w => ({ id: String(w.id()), urls: w.tabs.url(), tabIds: w.tabs.id() }));
  const match = matchUp(setup.windows, live, !changes), used = {}; Object.keys(match).forEach(i => { used[match[i].l.id] = 1; });
  if (changes) {
    setup.windows.forEach((s, i) => { const m = match[i]; if (!m) return;
      const w = c.windows.byId(m.l.id), titles = w.tabs.title(), o = w.bounds(), mon = screens[s.monitor], put = x => log.push("CHANGE " + JSON.stringify(Object.assign({ i }, x)));
      log.push("OPEN " + m.l.id);
      const gone = m.r.missing.slice();
      m.l.urls.forEach((url, k) => { if (m.r.kept.includes(k)) return;
        const g = gone.findIndex(t => host(t) === host(url)), was = g >= 0 ? gone.splice(g, 1)[0] : null;
        put(was ? { kind: "changed", url, was, title: titles[k] } : { kind: "new", url, title: titles[k] }); });
      gone.forEach(url => put({ kind: "gone", url }));
      if (!mon) return;
      const at = { dx: o.x - mon.x, dy: o.y - mon.top, width: o.width, height: o.height }, cx = at.dx + o.width / 2, cy = at.dy + o.height / 2;
      if (cx >= 0 && cx < mon.w && cy >= 0 && cy < mon.h && ["dx", "dy", "width", "height"].some(k => Math.abs(at[k] - s[k]) > 4)) put(Object.assign({ kind: "moved" }, at)); });
    log.push("OTHER WINDOWS " + live.filter(l => !used[l.id]).length);
    log.push("took " + Math.round((Date.now() - t0) / 1000) + "s");
    return log.join("\n");
  }
  const made = [];
  const plan = setup.windows.map((s, i) => ({ s, i, m: match[i], mon: screens[s.monitor] }))
    .sort((a, b) => (a.s.desktop || 0) - (b.s.desktop || 0));
  plan.forEach(({ s, i, m, mon }) => {
    const label = s.name + ": ";
    if (!mon) return log.push(label + "SKIPPED, monitor not connected: " + s.monitor);
    const b = { x: mon.x + s.dx, y: mon.top + s.dy, width: s.width, height: s.height };
    if (dry) return log.push(label + (m ? "already open, would add " + m.r.missing.length + " tab(s)" : "would open " + s.tabs.length + " tabs"));
    if (late()) return log.push(label + "SKIPPED, time limit reached; run again to continue");
    say("STEP " + i + " open");
    try {
      let w;
      if (m) { w = c.windows.byId(m.l.id); m.r.missing.forEach(u => w.tabs.push(c.Tab({ url: u })));
        const o = w.bounds(), cx = o.x + o.width / 2, cy = o.y + o.height / 2;
        const inside = cx >= mon.x && cx < mon.x + mon.w && cy >= mon.top && cy < mon.top + mon.h;
        // Coming from another monitor: show the target desktop first, so the window lands there.
        if (s.desktop && !inside) goTo(s.desktop, mon, setup.desktops[s.monitor]);
        if (s.desktop) made.push({ s, b, mon, label, w });
      }
      else {
        if (s.desktop) goTo(s.desktop, mon, setup.desktops[s.monitor]);
        w = openWindow(s, setup.profiles[s.profile]);
      }
      w.bounds = b; delay(0.3); const g = w.bounds();
      let line = m ? "already open, added " + m.r.missing.length + " tab(s)" : "opened " + w.tabs.length + " of " + s.tabs.length + " tabs, id " + w.id();
      line += near(g, b) ? ", in place" : ", NOT in place: " + JSON.stringify(g);
      if (!m) { const pr = until(() => profileOf(b), 2); if (pr && pr !== s.profile) line += ", CHECK PROFILE: " + pr; made.push({ s, b, mon, label, w }); }
      log.push(label + line); say("STEP " + i + " done " + s.tabs.length);
    } catch (e) { say("STEP " + i + " fail"); log.push(label + "FAILED: " + e.message); }
  });
  // Second look: walk every Desktop, note where each window really is, move misplaced ones, look again.
  const lg = made.filter(x => x.s.desktop);
  if (lg.length) {
    say("STAGE Checking every desktop");
    const mon = lg[0].mon, n = setup.desktops[lg[0].s.monitor], side = side0;
    const survey = () => { lg.forEach(x => { x.on = []; });
      for (let d = 1; d <= n; d++) { goTo(d, mon, n); delay(1.2);
        lg.forEach(x => { let pr = null; try { pr = profileOf(x.b, x.w.name()); } catch (e) {} if (pr) { x.on.push(d); x.pr = pr; } }); } };
    // Twin windows (same place, same tabs) are interchangeable: together they must cover the wanted desktops.
    const twins = x => lg.filter(p => near(p.b, x.b) && p.s.tabs.join() === x.s.tabs.join());
    const good = x => twins(x).length > 1 ? twins(x).map(p => p.s.desktop).sort().join() === x.on.slice().sort().join() : x.on.length === 1 && x.on[0] === x.s.desktop;
    survey();
    const wrong = lg.filter(x => !good(x) && x.on.length === 1);
    if (wrong.length && here && !late()) {
      wrong.forEach(x => { if (x.w.tabs.length > 4) return; // needs free room in the title bar next to the tabs
        goTo(x.on[0], mon); x.w.bounds = { x: mon.x, y: mon.top + 40, width: mon.w, height: 600 }; x.w.index = 1; c.activate(); delay(0.6);
        const g = x.w.bounds(); if (spaces(mon).cur !== spaces(mon).desks[x.on[0] - 1]) return; carry({ x: g.x + g.width - 190, y: g.y + 14 }, x.s.desktop, mon); x.w.bounds = x.b; delay(0.4); });
      log.push("moved " + wrong.length + " window(s) to another desktop"); survey();
    } else if (wrong.length && side && !late()) {
      // A window changes desktop by going to the built-in display and back while the target desktop is showing.
      wrong.slice().sort((p, q) => p.on[0] - q.on[0]).forEach(x => { goTo(x.on[0], mon, n); delay(0.3);
        x.w.bounds = { x: side.x + 50, y: side.top + 50, width: 900, height: 700 }; delay(0.6); });
      wrong.slice().sort((p, q) => p.s.desktop - q.s.desktop).forEach(x => { goTo(x.s.desktop, mon, n); delay(0.3);
        x.w.bounds = x.b; delay(0.6); if (!near(x.w.bounds(), x.b)) { x.w.bounds = x.b; delay(0.4); } });
      log.push("moved " + wrong.length + " window(s) to another desktop");
      survey();
    }
    lg.forEach(x => log.push(x.label + (good(x) ? "confirmed on desktop " + x.s.desktop + (x.pr === x.s.profile ? "" : ", CHECK PROFILE: " + x.pr)
      : "WRONG DESKTOP, wanted " + x.s.desktop + ", seen on " + (x.on.join(",") || "none")) + (near(x.w.bounds(), x.b) ? "" : ", NOT in place")));
  }
  apps.forEach((a, k) => { const n = setup.windows.length + k; const mon = screens[a.monitor], name = label(a) + ": ";
    if (!mon) return log.push(name + "SKIPPED, monitor not connected: " + a.monitor);
    if (dry) return log.push(name + "would place it on " + (a.desktop ? "Desktop " + a.desktop : a.monitor));
    if (late()) return log.push(name + "SKIPPED, time limit reached; run again to continue");
    say("STEP " + n + " open");
    try { const r = placeApp(a, mon, setup.desktops[a.monitor] || have, side0); log.push(name + r); say("STEP " + n + (/FAILED|SKIPPED|WRONG/.test(r) ? " fail" : " done 0")); } catch (e) { say("STEP " + n + " fail"); log.push(name + "FAILED: " + e.message); } });
  if (!dry) live.forEach(l => { let now = null; try { now = c.windows.byId(l.id).tabs.url(); } catch (e) {}
    const gone = now ? l.urls.filter(u => !now.includes(u)).length : l.urls.length;
    if (gone) log.push("WARNING: " + gone + " tab(s) that were open before changed during the run (window " + l.id + ")"); });
  // What is open beyond this setup: only tabs and windows that were already open before this run.
  const extra = []; let extraTabs = 0;
  live.forEach(l => { const i = Object.keys(match).find(k => match[k].l.id === l.id);
    if (i === undefined) { extra.push({ win: l.id, tabs: null }); extraTabs += l.urls.length; return log.push("EXTRA WINDOW id " + l.id + ": " + l.urls.map(host).join(", ")); }
    const t = l.tabIds.filter((_, k) => !match[i].r.kept.includes(k)); if (!t.length) return;
    extra.push({ win: l.id, tabs: t }); extraTabs += t.length;
    l.urls.forEach((u, k) => { if (!match[i].r.kept.includes(k)) log.push("EXTRA TAB in window " + l.id + ": " + u.slice(0, 120)); }); });
  if (argv.includes("--close-others") && !appsOnly) {
    const others = otherApps(apps.map(a => a.app)), trouble = log.some(l => /SKIPPED|FAILED|WRONG DESKTOP/.test(l));
    if (dry) { if (extraTabs) log.push("CLOSING TABS " + extraTabs); others.forEach(a => log.push("CLOSING APP " + a.name)); }
    else if (trouble) log.push("NOT CLOSED: other tabs and apps were left open because the setup did not open fully");
    else {
      say("STAGE Closing everything else");
      const left = closeChrome(extra);
      if (left.length) log.push("STILL OPEN: Chrome kept " + left.length + " window(s) or tab(s) open, probably to ask you something");
      setup.windows.forEach((w, i) => { if (!match[i]) return; try { const x = c.windows.byId(match[i].l.id), k = x.tabs.url().indexOf(w.tabs[w.activeTab - 1]); if (k >= 0) x.activeTabIndex = k + 1; } catch (e) {} });
      quitApps(others).forEach(a => log.push("STILL OPEN: " + a.name + ", it may be asking about unsaved work"));
    }
  }
  log.push("took " + Math.round((Date.now() - t0) / 1000) + "s");
  return log.join("\n");
}
