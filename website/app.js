// Each window: name, colour, desktop, left and width inside it (0 to 1), then its messy spot on the floor.
const windows = [
  ['Mail', '#d9483b', 0, 0, .5, .02, .10],
  ['Team chat', '#b8428c', 0, .5, .5, .52, .42],
  ['Roadmap', '#2f73d8', 1, 0, .58, .22, .30],
  ['Research', '#30343d', 1, .58, .42, .70, .08],
  ['Payments', '#5a52d5', 2, 0, 1, .38, .05],
  ['Network', '#2a83c4', 3, 0, .5, .08, .46],
  ['Music', '#cf3d4f', 3, .5, .5, .82, .44],
  ['Calendar', '#c9703f', 4, 0, 1, .60, .22],
];
const stage = document.getElementById('stage');
const floor = document.getElementById('floor');
const screens = [...document.querySelectorAll('.screen')];
const button = document.getElementById('open');
const say = document.getElementById('say');
const calm = matchMedia('(prefers-reduced-motion:reduce)');
let placed = 0; // how many windows are on their desktop
let run = 0;

const wins = windows.map(([name, colour]) => {
  const el = document.createElement('div');
  el.className = 'win';
  el.style.setProperty('--c', colour);
  el.innerHTML = '<span></span>';
  el.firstChild.textContent = name;
  stage.append(el);
  return el;
});

function put(el, x, y, w, h) {
  el.style.width = w + 'px';
  el.style.height = h + 'px';
  el.style.transform = `translate(${x}px, ${y}px)`;
}
function layout() {
  const s = stage.getBoundingClientRect(), f = floor.getBoundingClientRect();
  windows.forEach(([, , desk, left, width, fx, fy], i) => {
    if (i < placed) {
      const r = screens[desk].getBoundingClientRect();
      const edge = screens[desk].clientLeft, W = r.width - 2 * edge, H = r.height - 2 * edge;
      put(wins[i], r.left - s.left + edge + left * W + 1, r.top - s.top + edge + 1, width * W - 2, H - 2);
    } else {
      const w = Math.min(150, f.width * .27), h = f.height * .46;
      put(wins[i], f.left - s.left + 8 + fx * (f.width - w - 16) / .82, f.top - s.top + 8 + fy * (f.height - h - 16) / .46, w, h);
    }
  });
}
const pause = (ms) => new Promise((r) => setTimeout(r, calm.matches ? 0 : ms));

button.addEventListener('click', async () => {
  const mine = ++run;
  if (placed) {
    placed = 0;
    layout();
    button.textContent = 'Open setup';
    say.textContent = 'Eight windows, all over the place.';
    return;
  }
  button.textContent = 'Start again';
  for (let i = 0; i < windows.length; i++) {
    placed = i + 1;
    say.textContent = `Moving ${windows[i][0]} to ${windows[i][2] < 4 ? `desktop ${windows[i][2] + 1}` : 'the MacBook screen'}`;
    layout();
    await pause(330);
    if (mine !== run) return;
  }
  await pause(500);
  if (mine === run) say.textContent = 'Everything is back where it belongs.';
});

layout();
new ResizeObserver(layout).observe(stage);

for (const copy of document.querySelectorAll('.copy')) {
  copy.addEventListener('click', async () => {
    const code = copy.parentElement.querySelector('code');
    try {
      await navigator.clipboard.writeText(code.textContent);
      copy.textContent = 'Copied';
    } catch {
      getSelection().selectAllChildren(code);
      copy.textContent = 'Selected';
    }
    setTimeout(() => (copy.textContent = 'Copy'), 1800);
  });
}
