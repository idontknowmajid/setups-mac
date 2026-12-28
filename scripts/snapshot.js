// Used by "Close everything" in Setups. Usage: osascript -l JavaScript snapshot.js take|close <data folder> <base setup.json> ...
// take <out.json>: writes what is open now, with what differs from the base setup. Changes nothing else, never touches the base setup.
// close [--dry-run] [--tidy] [--only-windows id,id] [--only-apps name,name] [--keep-claude]: closes Chrome windows, other apps and the setup's Claude window (Claude keeps running). Nothing is forced.
ObjC.import("Foundation");
function run(argv) {
  const t0 = Date.now(), [mode, dir, baseFile] = argv, opt = n => { const i = argv.indexOf(n); return i < 0 ? null : argv[i + 1].split(",").filter(Boolean); };
  const read = f => $.NSString.stringWithContentsOfFileEncodingError(f, 4, null).js, src = read(dir + "/restore.js");
  const { c, se, proc, goTo, spaces, deskNow, near, findWin, label, boxOf, titled, until, matchUp, fitHere, host, canonical, closeChrome, otherApps, quitApps, fullScreen, emptyDesktops, removeEmptyDesktops } = (0, eval)("(function(){" + src.slice(0, src.indexOf("function run(argv)"))
    + "; return { c, se, proc, goTo, spaces, deskNow, near, findWin, label, boxOf, titled, until, matchUp, fitHere, host, canonical, closeChrome, otherApps, quitApps, fullScreen, emptyDesktops, removeEmptyDesktops }; })()");
  const base = JSON.parse(read(baseFile)), log = [], H = $.NSScreen.screens.js[0].frame.size.height, scr = {};
  $.NSScreen.screens.js.forEach(s => { const f = s.frame; scr[s.localizedName.js] = { x: f.origin.x, w: f.size.width, h: f.size.height, top: H - f.origin.y - f.size.height }; });
  const big = Object.keys(base.desktops)[0], here = !scr[big], mainName = here ? $.NSScreen.screens.js[0].localizedName.js : big, mon = scr[mainName], desks = spaces(mon).desks, home = deskNow(mon);
  const monOf = b => { const x = b.x + b.width / 2, y = b.y + b.height / 2; return Object.keys(scr).find(n => x >= scr[n].x && x < scr[n].x + scr[n].w && y >= scr[n].top && y < scr[n].top + scr[n].h); };
  // Every window with the desktops it is on, without switching between them.
  const all = owner => ObjC.deepUnwrap(ObjC.castRefToObject($.CGWindowListCopyWindowInfo(0, 0))).filter(w => w.kCGWindowOwnerName === owner && w.kCGWindowLayer === 0 && w.kCGWindowAlpha > 0 && w.kCGWindowBounds.Height > 100)
    .map(w => { const b = w.kCGWindowBounds; return { b: { x: b.X, y: b.Y, width: b.Width, height: b.Height }, on: (ObjC.deepUnwrap($.CGSCopySpacesForWindows($.CGSMainConnectionID(), 7, $([w.kCGWindowNumber]))) || []).map(s => desks.indexOf(s) + 1).filter(d => d > 0) }; });
  const claudes = (base.apps || []).filter(a => a.app === "Claude");
  const running = n => $.NSWorkspace.sharedWorkspace.runningApplications.js.some(a => ObjC.unwrap(a.localizedName) === n);
  const claudeDesk = saved => { // leaves that desktop showing; the setup's own desktop is looked at first
    if (!running("Claude")) return null;
    const on = new Set([].concat(...all("Claude").filter(w => monOf(w.b)).map(w => w.on))), first = saved.desktop;
    for (const d of Array.from(on).sort((a, b) => (b === first) - (a === first) || a - b)) { goTo(d, mon); if (until(() => findWin(saved), 1.5)) return d; } return null; };

  if (mode === "close") {
    const dry = argv.includes("--dry-run"), onlyW = opt("--only-windows"), onlyA = opt("--only-apps");
    const wins = c.running() ? c.windows().map(w => String(w.id())).filter(i => !onlyW || onlyW.includes(i)) : [], apps = otherApps(["Claude"]).filter(a => !onlyA || onlyA.includes(a.name));
    if (dry) return ["CHROME WINDOWS " + wins.length].concat(apps.map(a => "APP " + a.name), claudes.filter(a => a.chat).map(a => "CLAUDE WINDOW " + a.name + ", the main window stays"), "EMPTY DESKTOPS NOW " + Object.keys(scr).map(k => emptyDesktops(scr[k]).length).join(", "), "took 0s").join("\n");
    const left = closeChrome(wins.map(win => ({ win, tabs: null }))); if (left.length) log.push("STILL OPEN: Chrome kept " + left.length + " window(s) open, probably to ask you something");
    quitApps(apps).forEach(a => log.push("STILL OPEN: " + a.name + ", it may be asking about unsaved work"));
    // Only the setup's extra Claude windows close. The main window with the other projects stays, and Claude keeps running.
    if (!argv.includes("--keep-claude")) claudes.filter(a => a.chat).forEach(a => { const d = claudeDesk(a), v = d && findWin(a); if (!v) return log.push("No window of " + a.name + " was open");
      v.buttons().find(x => x.subrole() === "AXCloseButton").click(); log.push(until(() => !findWin(a), 5) ? label(a) + " on desktop " + d + " closed" : "STILL OPEN: " + label(a)); });
    // Last, the desktops that are now empty. Opening the setup adds them again.
    if (argv.includes("--tidy") || (!onlyW && !onlyA)) { delay(1); try { const n = removeEmptyDesktops(Object.keys(scr).map(k => scr[k])); if (n) log.push("Removed " + n + " empty desktop" + (n > 1 ? "s" : "")); } catch (e) { log.push("Empty desktops were left: " + e.message); } }
    log.push("took " + Math.round((Date.now() - t0) / 1000) + "s"); return log.join("\n");
  }

  // Take the snapshot
  const others = otherApps(["Claude"]).map(a => a.name), chrome = c.running() ? c.windows() : [];
  const priv = chrome.filter(w => w.mode() === "incognito").length, live = chrome.filter(w => w.mode() !== "incognito").map(w => ({ w, id: String(w.id()), title: w.name(), min: w.minimized(), b: w.bounds(), active: w.activeTabIndex(), urls: w.tabs.url().map(canonical), titles: w.tabs.title() }));
  const fitted = JSON.parse(JSON.stringify(base)), whole = fitted.windows.concat(fitted.apps || []), orig = base.windows.concat(base.apps || []), fits = {};
  let back = b => b;
  if (here) { const v = $.NSScreen.screens.js[0], f = v.frame, u = v.visibleFrame, on = orig.filter(w => w.monitor === big), W = Math.max(...on.map(w => w.dx + w.width)), T = Math.max(...on.map(w => w.dy + w.height));
    const kx = u.size.width / W, ky = u.size.height / T, ox = u.origin.x - f.origin.x, oy = f.origin.y + f.size.height - u.origin.y - u.size.height;
    back = b => { const width = Math.min(W, Math.round(b.width / kx)), height = Math.min(T, Math.round(b.height / ky)); return { width, height, dx: Math.max(0, Math.min(W - width, Math.round((b.dx - ox) / kx))), dy: Math.max(0, Math.min(T - height, Math.round((b.dy - oy) / ky))) }; };
    fitHere(fitted, whole, big, mainName, desks.length); }
  // Place in the terms of the big monitor, so the snapshot opens the same way with and without it. Untouched windows keep their saved place exactly.
  const place = (b, desk, i) => { const at = monOf(b) || mainName, m = scr[at], r = { dx: b.x - m.x, dy: b.y - m.top, width: b.width, height: b.height }, f = i === undefined ? null : whole[i];
    const same = f && f.monitor === at && (at !== mainName || !desk || f.desktop === desk) && ["dx", "dy", "width", "height"].every(k => Math.abs(r[k] - f[k]) <= 4 || (here && f.app && k === "width" && r[k] > f[k] && r[k] <= 640)), o = same ? orig[i] : null;
    if (o) return { same, monitor: o.monitor, desktop: o.desktop, dx: o.dx, dy: o.dy, width: o.width, height: o.height };
    return Object.assign({ same: false, monitor: at === mainName ? big : at, desktop: at === mainName ? desk || (f && orig[i].desktop) || home || 1 : null }, at === mainName ? back(r) : r); };
  const match = matchUp(base.windows, live), found = {}; Object.keys(match).forEach(i => { found[match[i].l.id] = Number(i); });
  const cg = all("Google Chrome");
  live.forEach(l => { const i = found[l.id], on = Array.from(new Set([].concat(...cg.filter(w => near(w.b, l.b)).map(w => w.on)))); l.maybe = on; l.desk = on.length === 1 ? on[0] : null; if (i !== undefined) l.profile = base.windows[i].profile; });
  // Windows in the same place on different desktops: if together they cover exactly their saved desktops, each is on its own.
  live.forEach(l => { if (l.desk || l.maybe.length < 2) return; const group = live.filter(o => near(o.b, l.b) || l.maybe.join() === o.maybe.join()), want = group.map(o => found[o.id] === undefined ? 0 : whole[found[o.id]].desktop);
    if (want.slice().sort().join() === l.maybe.slice().sort().join()) l.sure = whole[found[l.id]].desktop; });
  live.forEach(l => { if (l.sure) l.desk = l.sure; });
  // Visit only the desktops where two windows share a place, or where a window is new and its Chrome profile is unknown.
  const open = l => !l.min && ((!l.desk && l.maybe.length > 0) || !l.profile), look = d => proc().windows().forEach(v => { const n = v.name(), b = boxOf(v);
    let m = live.filter(l => near(l.b, b) && titled(n, l.title)); if (m.length > 1) m = m.filter(l => !l.seen).slice(0, 1);
    if (m.length) { m[0].seen = true; if (d && m[0].maybe.includes(d)) m[0].desk = d; const p = n.split(" - Google Chrome - ").pop(); if (base.profiles[p]) m[0].profile = p; } });
  let went = false; const settleTwins = () => live.forEach(l => { if (l.desk || l.maybe.length < 2) return; // the last of several windows in one place is on the desktop that is left over
    const left = l.maybe.filter(d => !live.some(o => o !== l && o.desk === d && near(o.b, l.b))); if (left.length === 1) l.desk = left[0]; });
  if (live.some(l => open(l) && !l.maybe.length)) look(null);
  for (let done = new Set(), k = 0; k < desks.length; k++) { settleTwins(); // the desktop already showing comes first, then as few others as possible
    const next = [].concat(...live.filter(open).map(l => l.maybe)).filter(d => !done.has(d)).sort((a, b) => (b === home) - (a === home) || a - b)[0]; if (!next) break;
    done.add(next); if (next !== home || went) { goTo(next, mon); went = true; delay(0.6); } look(next); }
  const names = live.map(l => l.profile).filter(Boolean).concat(base.windows.map(w => w.profile)), usual = names.sort((a, b) => names.filter(x => x === b).length - names.filter(x => x === a).length)[0];
  const changed = [], windows = [], where = p => p.desktop ? "Desktop " + p.desktop : "MacBook display";
  live.forEach(l => { const i = found[l.id], p = place(l.min ? { x: mon.x, y: mon.top, width: mon.w, height: mon.h } : l.b, l.desk, i), sp = where(p), usable = l.urls.map((u, k) => ({ u, k })).filter(x => /^(https?|file):/.test(x.u));
    const put = x => changed.push(Object.assign({ place: sp }, x)); if (l.min && i !== undefined) Object.assign(p, { same: true }, (({ monitor, desktop, dx, dy, width, height }) => ({ monitor, desktop, dx, dy, width, height }))(orig[i]));
    if (!usable.length) return;
    if (i === undefined) put({ kind: "window", title: l.title, url: l.urls[l.active - 1] });
    else { const m = match[i], gone = m.r.missing.slice();
      l.urls.forEach((url, k) => { if (m.r.kept.includes(k) || !/^(https?|file):/.test(url)) return; const g = gone.findIndex(t => host(t) === host(url)), was = g >= 0 ? gone.splice(g, 1)[0] : null; put({ kind: was ? "changed" : "new", url, was: was || undefined, title: l.titles[k] }); });
      gone.forEach(url => put({ kind: "gone", url })); if (!p.same) put({ kind: "moved", title: l.title, url: l.urls[l.active - 1] }); }
    delete p.same; const prof = l.profile || usual; if (!l.profile) log.push("Chrome profile not known, used " + prof);
    windows.push(Object.assign({ name: (p.desktop ? "Desktop " + p.desktop : "Built-in") + ": " + l.title }, p, { profile: prof, activeTab: Math.max(1, usable.findIndex(x => x.k === l.active - 1) + 1), tabs: usable.map(x => x.u) })); });
  base.windows.forEach((w, i) => { if (!match[i]) changed.push({ kind: "closed", url: w.tabs[w.activeTab - 1], place: where(w) }); });
  const apps = [];
  claudes.forEach(a => { const i = orig.indexOf(a), w = whole[i], m = scr[w.monitor], title = a.name || a.app;
    const inPlace = m && all("Claude").some(x => near(x.b, { x: m.x + w.dx, y: m.top + w.dy, width: here && x.b.width > w.width && x.b.width <= 640 ? x.b.width : w.width, height: w.height }) && (!w.desktop || x.on.includes(w.desktop)));
    if (inPlace || (!a.chat && fullScreen("Claude"))) return apps.push(a);
    const d = claudeDesk(a); went = true; if (!d) return changed.push({ kind: "closed", title, place: where(a) });
    const p = place(boxOf(findWin(a)), d, i); if (!p.same) changed.push({ kind: "moved", title, place: where(p) }); delete p.same; apps.push(Object.assign({ app: a.app }, a.chat ? { chat: a.chat, name: a.name } : {}, p)); });
  if (went && home) goTo(home, mon);
  if (priv) others.push(priv + " private Chrome window" + (priv > 1 ? "s" : "") + " (not recorded)");
  if (!windows.length) return "NOTHING OPEN\ntook " + Math.round((Date.now() - t0) / 1000) + "s";
  windows.sort((a, b) => (a.desktop || 99) - (b.desktop || 99) || a.dx - b.dx);
  const f = $.NSDateFormatter.alloc.init; f.dateFormat = "d MMM, HH:mm";
  const need = Math.max(base.desktops[big], 1), fm = $.NSFileManager.defaultManager, out = argv[3];
  // Local pages that live in a temporary Claude folder are copied, unless a copy with that name is already kept.
  windows.forEach(w => w.tabs.filter(u => u.startsWith("file:///") && u.includes("/scratch-workspaces/")).forEach(u => { const p = decodeURIComponent(u.slice(7).split(/[?#]/)[0]), to = dir + "/pages/" + p.split("/").pop(); if (fm.fileExistsAtPath(p) && !fm.fileExistsAtPath(to)) fm.copyItemAtPathToPathError(p, to, null); }));
  $(JSON.stringify({ title: f.stringFromDate($.NSDate.date).js, icon: "clock", base: baseFile.split("/").pop(), savedAt: new Date().toISOString(), desktops: { [big]: need }, profiles: base.profiles, windows, apps, changed, closed: others }, null, 1)).writeToFileAtomicallyEncodingError(out, true, 4, null);
  fm.setAttributesOfItemAtPathError($({ NSFilePosixPermissions: 0o600 }), out, null);
  return log.concat("SNAPSHOT " + windows.length + " windows, " + changed.length + " changes", "took " + Math.round((Date.now() - t0) / 1000) + "s").join("\n");
}
