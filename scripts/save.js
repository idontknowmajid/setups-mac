// Read-only: saves the current Chrome windows and the Claude window as a setup. Usage: osascript -l JavaScript save.js <skill folder> <output.json>
ObjC.import("Foundation");
function run(argv) {
  const read = f => $.NSString.stringWithContentsOfFileEncodingError(f, 4, null).js;
  const src = read(argv[0] + "/restore.js");
  const old = JSON.parse(read(argv[0] + "/setup.json"));
  const lib = (0, eval)("(function(){" + src.slice(0, src.indexOf("function run(argv)")) + "; return { c, proc, goTo, near, stdWins, plain, boxOf, isFull, deskCount, deskNow, titled, named }; })()");
  const { c, proc, goTo, near, stdWins, plain, boxOf, isFull, deskCount, deskNow, titled, named } = lib;
  const BIG = Object.keys(old.desktops)[0], H = $.NSScreen.screens.js[0].frame.size.height, scr = {};
  $.NSScreen.screens.js.forEach(s => { const f = s.frame;
    scr[s.localizedName.js] = { x: f.origin.x, w: f.size.width, h: f.size.height, top: H - f.origin.y - f.size.height }; });
  if (!scr[BIG]) return "FAILED: the " + BIG + " monitor is not connected";
  const count = deskCount(scr[BIG]), home = deskNow(scr[BIG]);
  const wins = c.windows().map(w => ({ id: String(w.id()), title: w.name(), min: w.minimized(), b: w.bounds(), activeTab: w.activeTabIndex(), tabs: w.tabs.url(), seen: [] }));
  const notes = [], claude = [];
  for (let d = 1; d <= count; d++) {
    goTo(d, scr[BIG], count); delay(0.6);
    stdWins("Claude").forEach(v => claude.push({ d, t: v.name(), b: boxOf(v), full: isFull(v) }));
    proc().windows().forEach(v => {
      const t = v.name(), [x, y] = v.position(), [w, h] = v.size();
      let m = wins.filter(k => near(k.b, { x, y, width: w, height: h }));
      if (m.length > 1) m = m.filter(k => titled(t, k.title));
      // Windows with the same place and the same tabs are interchangeable: take one not placed yet.
      if (m.length > 1 && m.every(k => k.tabs.join() === m[0].tabs.join())) m = m.filter(k => !k.seen.length).slice(0, 1);
      if (m.length === 1) { m[0].seen.push(d); m[0].profile = t.split(" - Google Chrome - ").pop(); }
      else notes.push("unmatched on desktop " + d + ": " + t);
    });
  }
  if (home) goTo(home, scr[BIG]); // back to the desktop that was showing
  const out = [];
  wins.forEach(w => {
    const cx = w.b.x + w.b.width / 2, cy = w.b.y + w.b.height / 2;
    const mon = Object.keys(scr).find(n => cx >= scr[n].x && cx < scr[n].x + scr[n].w && cy >= scr[n].top && cy < scr[n].top + scr[n].h);
    const desktop = mon === BIG ? w.seen[0] : null;
    if (w.min || !mon || !w.profile || (mon === BIG && w.seen.length !== 1) || !old.profiles[w.profile])
      return notes.push("NOT SAVED: " + JSON.stringify({ title: w.title, minimized: w.min, mon, profile: w.profile, seen: w.seen, tabs: w.tabs }));
    out.push({ name: (desktop ? "Desktop " + desktop : "Built-in") + ": " + w.title, monitor: mon, desktop, profile: w.profile,
      dx: w.b.x - scr[mon].x, dy: w.b.y - scr[mon].top, width: w.b.width, height: w.b.height, activeTab: w.activeTab, tabs: w.tabs });
  });
  // The main Claude window and each extra chat window are saved separately; one that is not open keeps its earlier place.
  const apps = [], want = (old.apps || []).filter(a => a.app === "Claude"); if (!want.length) want.push({ app: "Claude" });
  want.forEach(a => { const who = a.chat ? a.name + " (Claude window)" : "Claude app", hits = claude.filter(z => a.chat ? !named(z.t) && plain(z.t) === plain(a.name) : named(z.t)), k = hits[0];
    if (!k || k.full) { if (a.monitor) { apps.push(a); notes.push(who + (k ? " is full screen" : " is not open") + ", kept its earlier saved place"); } return; }
    const cx = k.b.x + k.b.width / 2, cy = k.b.y + k.b.height / 2, mon = Object.keys(scr).find(n => cx >= scr[n].x && cx < scr[n].x + scr[n].w && cy >= scr[n].top && cy < scr[n].top + scr[n].h);
    if (!mon) return notes.push("NOT SAVED: " + who + ", it is off screen");
    apps.push(Object.assign({ app: "Claude" }, a.chat ? { chat: a.chat, name: a.name } : {}, { monitor: mon, desktop: mon === BIG ? k.d : null, dx: k.b.x - scr[mon].x, dy: k.b.y - scr[mon].top, width: k.b.width, height: k.b.height })); });
  out.sort((a, b) => (a.desktop || 0) - (b.desktop || 0) || a.dx - b.dx);
  $(JSON.stringify({ savedAt: new Date().toISOString(), desktops: { [BIG]: count }, profiles: old.profiles, windows: out, apps }, null, 1))
    .writeToFileAtomicallyEncodingError(argv[1], true, 4, null);
  // Keep a copy of local pages that live in Claude's temporary session folders.
  const fm = $.NSFileManager.defaultManager;
  out.forEach(w => w.tabs.filter(u => u.startsWith("file:///") && u.includes("/scratch-workspaces/")).forEach(u => {
    const p = decodeURIComponent(u.slice(7).split(/[?#]/)[0]), to = argv[0] + "/pages/" + p.split("/").pop();
    if (!fm.fileExistsAtPath(p)) return;
    fm.createDirectoryAtPathWithIntermediateDirectoriesAttributesError(argv[0] + "/pages", true, $(), null);
    fm.removeItemAtPathError(to, null); fm.copyItemAtPathToPathError(p, to, null); }));
  return ["saved " + out.length + " of " + wins.length + " windows"].concat(notes).join("\n");
}
