// everything both pages have in common: the machine, the glass, the keys, and saving.
//
// there are two. template.html has a ROM in it and is for us, web.html has none and is for
// everybody. each one sets up two things before this file gets its turn:
//   PARTS   the game, the ROM if there is one, and where the game keeps its career
//   PAGE    what else should happen on this page. it can be empty
// and it needs a few elements in it: glass, stack, gaps, lcd, shadow, status, and the buttons
// pause, tint and restart.
'use strict';
// base64 back to bytes. the ROM and the game are in the page as very long strings.
const unpack = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));
const ROM = PARTS.rom && unpack(PARTS.rom), APP = unpack(PARTS.app);

// ---- the glass -------------------------------------------------------------
// the LCD only knows black and white, and the gray comes from switching pixels quickly. on a
// real calculator two things turn that into a calm picture, and a monitor doesn't do either
// of them, so we have to.
//
// your eyes are the first. every pixel gets its turns in a pattern that takes three refreshes,
// so we take the average of the last three. that gives us the four shades, and it's perfectly
// still as long as nothing on the screen moves.
//
// the second is the liquid in there, which is slow. when a pixel should change, it doesn't
// jump, it creeps over there. that's why everything on these screens leaves a bit of a trail.
// we used to leave this out, and then the edges of everything that moved were crawling.
//
// time is in clock cycles of the calculator, not in pictures. so it fades the same way on a
// 60 Hz monitor and on a 144 Hz one, and it also stands still when you pause.
const FADE = CPU_HZ * .025;  // after 25 ms about two thirds of the way are done. more = more trail
class Glass {
  // goal is where a pixel wants to be and level is where it was at `time`. 0 is clear, 1 is black.
  constructor() {
    this.goal = new Float32Array(96 * 64); this.level = new Float32Array(96 * 64); this.time = 0;
  }
  // let everything creep towards its goal until now.
  settle(now) {
    const { goal, level } = this, k = 1 - Math.exp(-Math.max(0, now - this.time) / FADE);
    for (let i = 0; i < level.length; i++) level[i] += (goal[i] - level[i]) * k;
    this.time = now;
    return level;
  }
  // there's a new picture on the LCD. shades = how many of the last three each pixel was on in.
  aim(shades, now) {
    this.settle(now);
    for (let i = 0; i < shades.length; i++) this.goal[i] = shades[i] / 3;
  }
}

// ---- the calculator --------------------------------------------------------
// the emulator with our game installed, and the last three pictures it sent to the LCD.
class Machine {
  // we put the game into a copy, so `start over` really starts over. without a ROM we get an
  // empty one, and standin.js does what the OS would.
  constructor() {
    if (ROM) {
      const rom = ROM.slice();
      installApp(rom, APP);
      this.calc = new Calculator(rom);
    } else this.calc = bareCalculator(APP);
    this.frames = [new Uint8Array(768), new Uint8Array(768), new Uint8Array(768)];
    this.next = 0; this.lastWrites = 0; this.idle = 0;
    this.gray = new Uint8Array(96 * 64); this.glass = new Glass();
  }
  // let it run for a while, and take a picture every time the game has finished sending one.
  // 768 bytes is a whole screen, and then it has to be quiet for a moment, so we don't catch
  // it halfway. if nothing's been sent for a long time (the OS doesn't redraw unless it has
  // to) we take one anyway.
  run(cycles) {
    const c = this.calc, step = 4000;
    for (let left = cycles; left > 0; left -= step) {
      const before = c.lcd.writes;
      c.run(Math.min(step, left));
      this.idle = c.lcd.writes === before ? this.idle + 1 : 0;
      if ((c.lcd.writes - this.lastWrites >= 768 && this.idle) || this.idle > 60) {
        this.lastWrites = c.lcd.writes;
        this.sample();
        this.glass.aim(this.picture(), c.cycles);
      }
    }
  }
  // copy what's on the LCD right now. z is the row that's at the top, for the screen shake.
  sample() {
    const { ram, on, z } = this.calc.lcd, out = this.frames[this.next];
    this.next = (this.next + 1) % 3;
    for (let y = 0; y < 64; y++) for (let x = 0; x < 12; x++) out[y * 12 + x] = on ? ram[((y + z) & 63) * 16 + x] : 0;
  }
  // add up the last three: 0 = white, 3 = black, and the two grays in between. this is what the
  // tests look at, because it's sharp. on the page you see it through the glass.
  picture() {
    const [a, b, c] = this.frames, g = this.gray;
    for (let i = 0; i < 768; i++) for (let k = 0; k < 8; k++)
      g[i * 8 + k] = (a[i] >> (7 - k) & 1) + (b[i] >> (7 - k) & 1) + (c[i] >> (7 - k) & 1);
    return g;
  }
  // run for some seconds of calculator time. tap presses a key like a finger would.
  seconds(s) { this.run(Math.round(CPU_HZ * s)); }
  tap(key, hold = .12, rest = .25) { this.calc.setKey(key, true); this.seconds(hold); this.calc.setKey(key, false); this.seconds(rest); }

  // start the game the way you'd do it by hand: ON, CLEAR, APPS, and then try what's in the
  // menu. we don't know where in the list we are (that depends on what else is in your ROM),
  // so we start them one by one, and quit again if it wasn't us.
  //
  // without a ROM there's no menu, and nobody else who could be in it.
  boot() {
    if (!ROM) { startApp(this.calc); this.seconds(.3); return this.inGame(); }
    this.seconds(2.5);
    this.tap('on'); this.seconds(.6);
    this.tap('clear'); this.tap('clear');
    this.tap('apps', .12, .6);
    for (let i = 0; i < 12 && !this.inGame(); i++) {
      this.tap('enter', .12, 1.2);
      if (this.inGame()) break;
      this.tap('second', .12, .1); this.tap('mode', .12, .4); // quit whatever that was
      this.tap('clear');
      this.tap('apps', .12, .6);
      for (let d = 0; d <= i; d++) this.tap('down', .1, .12);
    }
    return this.inGame();
  }
  // nobody but us uses interrupt mode 2, so that's how we can tell.
  inGame() { return this.calc.im === 2; }

  // the whole calculator as text, for the browser's storage. it's not the game's own save
  // file, it's everything, so you come back to the exact moment you left. flash isn't in
  // here, we have that already.
  save() {
    const c = this.calc, o = {};
    for (const k of Object.keys(c)) if (typeof c[k] === 'number' || typeof c[k] === 'boolean') o[k] = c[k];
    const l = {};
    for (const k of Object.keys(c.lcd)) if (typeof c.lcd[k] !== 'object') l[k] = c.lcd[k];
    const enc = a => { let s = ''; for (const b of a) s += String.fromCharCode(b); return btoa(s); };
    return JSON.stringify({ o, l, ram: enc(c.ram), lcd: enc(c.lcd.ram) });
  }
  // and back. we let go of all the keys, or he'd keep running from last time.
  load(text) {
    const { o, l, ram, lcd } = JSON.parse(text), c = this.calc;
    Object.assign(c, o); Object.assign(c.lcd, l);
    c.ram.set(unpack(ram)); c.lcd.ram.set(unpack(lcd));
    c.keys.fill(0); this.lastWrites = c.lcd.writes; this.glass.time = c.cycles; c.map();
  }
}

// ---- screen ----------------------------------------------------------------
// what it looks like. ink is the color of a pixel that's all the way on, and off is how much you
// still see of one that isn't, because on these screens you always do.
//
// the pixels float a little above the backing, and in good light you can see their shadow next
// to them. that's the same picture again, underneath, blurry and a bit to the side. the css at
// the top does that part.
const LOOKS = { lcd: { ink: [24, 31, 27], off: .035 }, gray: { ink: [0, 0, 0], off: 0 } };
let look = 'lcd';
const glass = document.getElementById('glass'), stack = document.getElementById('stack'), gaps = document.getElementById('gaps');
const canvas = document.getElementById('lcd'), ctx = canvas.getContext('2d'), image = ctx.createImageData(96, 64);
const shadow = document.getElementById('shadow').getContext('2d');
// every pixel has to be the same size, or it looks crooked. so we take the biggest whole number
// of real screen pixels that fits into the glass, and leave the rest as a border.
function fit() {
  const dpr = devicePixelRatio || 1, room = glass.clientWidth - parseFloat(getComputedStyle(glass).paddingLeft) * 2;
  const n = Math.max(1, Math.floor(room * dpr / 96)), px = n / dpr, line = Math.max(1, Math.round(n / 10)) / dpr;
  stack.style.width = `${96 * px}px`; stack.style.height = `${64 * px}px`;
  // the lines have the color of the backing, so you only see them where there's a pixel. if the
  // pixels are tiny there's no room for lines.
  const lines = way => `repeating-linear-gradient(${way}, #0000 0 ${px - line}px, #a3af908c ${px - line}px ${px}px)`;
  gaps.style.background = n < 4 ? 'none' : `${lines('to right')}, ${lines('to bottom')}`;
}
// put the picture on the page. the pixels are ink that's more or less see-through, and that
// makes the shades.
function show(m) {
  const level = m.glass.settle(m.calc.cycles), { ink, off } = LOOKS[look], d = image.data;
  for (let i = 0, j = 0; i < level.length; i++, j += 4) {
    d[j] = ink[0]; d[j + 1] = ink[1]; d[j + 2] = ink[2];
    d[j + 3] = (off + (1 - off) * level[i]) * 255;
  }
  ctx.putImageData(image, 0, 0);
  if (look === 'lcd') shadow.putImageData(image, 0, 0);
}

// ---- play ------------------------------------------------------------------
// which key on your keyboard is which button on the calculator.
const KEYMAP = { ArrowLeft: 'left', ArrowRight: 'right', ArrowUp: 'up', ArrowDown: 'down', KeyZ: 'second', Space: 'second',
  KeyX: 'alpha', KeyC: 'xt', Enter: 'mode', Escape: 'mode', Backspace: 'clear' };
// the save is from one version of the game and doesn't fit any other. so its name has a number
// in it that we work out from the game's bytes.
// the two pages don't share their saves. a calculator with an OS in it and one without don't
// get along.
const PREFIX = ROM ? 'sumopls-' : 'sumoweb-', OLD_SAVE = new RegExp(`^${PREFIX}\\d+$`);
const SAVE_KEY = PREFIX + APP.reduce((h, b) => (h * 31 + b) >>> 0, 7);
// but you shouldn't lose your bosses and your coins whenever we change something. so we also
// keep the few bytes that the game itself would save, and a new version gets those. the build
// fills in where they are: the address, how many, and the number they start with.
const CAREER_KEY = PREFIX + 'career', [CAREER_AT, CAREER_SIZE, CAREER_MAGIC] = PARTS.career;
const career = (m, size = CAREER_SIZE) => Array.from({ length: size }, (_, i) => m.calc.rd(CAREER_AT + i));
const isCareer = c => c && c[0] === CAREER_MAGIC && c[1] <= 4 && c[4] >= 3 && c[4] <= 6;
// look for one from before this version. the page didn't always write them down, so if there's
// none, we look into the big saves of older versions. the bytes were in the same place back
// then, but there were only 25. the big ones are no use after that, so out they go.
function oldCareer() {
  let best = null;
  try {
    best = JSON.parse(localStorage.getItem(CAREER_KEY));
    for (const key of Object.keys(localStorage).filter(k => OLD_SAVE.test(k) && k !== SAVE_KEY)) {
      if (!best) {
        const m = new Machine(); m.load(localStorage.getItem(key));
        const c = career(m, 25);
        if (m.inGame() && isCareer(c)) best = c;
      }
      localStorage.removeItem(key);
    }
  } catch { /* no storage, or something odd in it */ }
  return isCareer(best) && best.length <= CAREER_SIZE ? best : null;
}
const status = document.getElementById('status');
const QUIT = PAGE.quit ?? 'You quit the game. Press any key to go back in';
let machine = new Machine(), paused = false, last = 0;
fit(); new ResizeObserver(fit).observe(glass); // and again whenever the window changes

// start the calculator, from where we left off if we can.
function start(fresh) {
  let old = null;
  try { old = fresh ? null : localStorage.getItem(SAVE_KEY); } catch { /* no storage? then we just play */ }
  machine = new Machine();
  if (old) {
    machine.load(old);
    if (machine.inGame()) { status.textContent = 'Picked up where you left off'; return; }
  }
  const known = fresh ? null : oldCareer();
  launch();
  if (known && machine.inGame()) {
    machine.seconds(.5);                  // let it get to the title screen, it has read its own save by then
    known.forEach((b, i) => machine.calc.wr(CAREER_AT + i, b));
    status.textContent = 'The game was updated. Your progress is still here.';
  }
}
// open the app. also if you've quit the game, because then you're on the calculator's home
// screen, and the buttons you'd need to get back in aren't on this page. the game has its own
// save file on there, so nothing's lost.
function launch() {
  status.textContent = machine.boot() ? PAGE.hint || 'Ready' : 'The App did not start: open APPS and choose SUMOPLS';
}
// once for every frame your monitor draws: let the calculator run for as long as it's been.
// never more than 50 ms, or it'd try to catch up on the hour you had another tab open. if you've
// scrolled away from it, it waits.
let watching = true;
function tick(now) {
  const dt = Math.min(now - last, 50); last = now;
  readPads();
  if (!paused && watching) machine.run(Math.round(CPU_HZ * dt / 1000));
  releaseKeys();
  show(machine);
  if (!machine.inGame()) status.textContent = QUIT;
  if (PAGE.frame) PAGE.frame(machine);
  requestAnimationFrame(tick);
}

// the game looks at the keys 30 times a second. if you're quick, you can press and let go in
// between two looks, and then nothing happens and it feels broken. so we hold every key down
// for at least 70 ms, which is two frames.
//
// that's 70 ms for the calculator, not for you. now and then the browser is busy with something
// else, like waking up the band when you press your first key, and the game stands still for a
// moment. if we went by the clock on the wall, the key would be up again before it got to look.
const MIN_HOLD = CPU_HZ * .07, since = {}, letGo = new Set();
// somebody presses a button, on the keyboard or on the glass of a phone. if the game isn't
// running, any button starts it.
function keyDown(k) {
  if (paused) return;
  if (!machine.inGame()) { launch(); return; }
  if (status.textContent) status.textContent = '';  // they've found the keys, so that's enough of that
  since[k] = machine.calc.cycles; letGo.delete(k); machine.calc.setKey(k, true);
}
function keyUp(k) { if (k in since) letGo.add(k); }
// and once for every picture, we see who can really go up now. (the calculator's clock starts
// over when you start over, so a key from before that goes up right away.)
function releaseKeys() {
  const now = machine.calc.cycles;
  for (const k of letGo) if (now - since[k] >= MIN_HOLD || now < since[k]) { machine.calc.setKey(k, false); letGo.delete(k); delete since[k]; }
}
// controllers. the browser doesn't tell us when somebody presses a button on one, we have to go
// and look, so we do that once for every picture. it only lets us see a controller after the
// first button press, so a website can't find out what you have lying around.
//
// the numbers are the same for every controller the browser knows, and they go by where a
// button is, not by what's written on it: 0 is the bottom one, 1 the right, 2 the left and 3
// the top. 4 to 7 are the shoulders, 8 and 9 the small ones in the middle, and 12 to 15 the
// d-pad.
const PADMAP = { 0: 'second', 1: 'alpha', 2: 'alpha', 5: 'alpha', 7: 'alpha', 3: 'xt', 4: 'xt', 6: 'xt', 8: 'mode', 9: 'mode',
  12: 'up', 13: 'down', 14: 'left', 15: 'right' };
// how far you have to push the stick. they never quite go back to the middle, and old ones even
// less, so this is rather a lot.
const PUSH = .5;
let padHeld = new Set(), padThere = false;
function readPads() {
  const held = new Set(), pads = [...(navigator.getGamepads?.() || [])].filter(p => p && p.connected);
  for (const p of pads) {
    p.buttons.forEach((b, i) => { if (b.pressed && PADMAP[i]) held.add(PADMAP[i]); });
    // up and down only count if you really mean it. otherwise he'd belly flop out of every jump,
    // because nobody pushes a stick perfectly sideways.
    const [x = 0, y = 0] = p.axes;
    if (Math.abs(x) > PUSH) held.add(x < 0 ? 'left' : 'right');
    if (Math.abs(y) > PUSH && Math.abs(y) > Math.abs(x)) held.add(y < 0 ? 'up' : 'down');
  }
  if (!watching) held.clear();
  for (const k of padHeld) if (!held.has(k)) keyUp(k);
  // a button brings you back in after quitting, the stick doesn't. too easy to bump into.
  for (const k of held) if (!padHeld.has(k) && (machine.inGame() || !/up|down|left|right/.test(k))) keyDown(k);
  padHeld = held;
  if (padThere !== pads.length > 0) {
    padThere = !padThere;
    document.documentElement.classList.toggle('pad', padThere);  // the page can look different then
    status.textContent = padThere ? 'Controller connected' : 'Controller disconnected';
  }
}
// write down where we are.
function keep() {
  if (paused) return;
  try {
    const c = career(machine);
    if (machine.inGame() && isCareer(c)) localStorage.setItem(CAREER_KEY, JSON.stringify(c));
    localStorage.setItem(SAVE_KEY, machine.save());
  } catch { /* storage is full or switched off. nothing we can do */ }
}

if (location.hash !== '#test') {
  addEventListener('keydown', e => {
    const k = KEYMAP[e.code];
    if (!k || !watching || e.ctrlKey || e.metaKey || e.altKey) return;
    // enter and space on a button are for the button.
    if ((e.code === 'Enter' || e.code === 'Space') && e.target.closest?.('button, a, summary')) return;
    e.preventDefault();
    if (!e.repeat) keyDown(k);
  });
  addEventListener('keyup', e => { const k = KEYMAP[e.code]; if (k) keyUp(k); });
  // if you click somewhere else we never hear about the key coming up, so let go of everything.
  addEventListener('blur', () => { machine.calc.keys.fill(0); padHeld.clear(); });
  // can you see enough of the screen to play? if not, the arrow keys are for scrolling.
  new IntersectionObserver(([e]) => {
    watching = e.intersectionRatio >= .4;
    if (!watching) machine.calc.keys.fill(0);
  }, { threshold: [0, .4, 1] }).observe(glass);
  // the three buttons. blur() is there because space would press them again otherwise.
  document.getElementById('pause').onclick = e => { keep(); paused = !paused; e.target.textContent = paused ? 'Resume' : 'Pause'; e.target.blur(); };
  document.getElementById('tint').onclick = e => {
    look = look === 'lcd' ? 'gray' : 'lcd'; glass.classList.toggle('plain', look === 'gray');
    e.target.textContent = look === 'lcd' ? 'Plain gray' : 'Calculator look'; e.target.blur();
  };
  // this throws away everything, so it asks first.
  document.getElementById('restart').onclick = e => {
    e.target.blur();
    if (!confirm('Start over? Your bosses, your money and everything else will be gone.')) return;
    try { localStorage.removeItem(SAVE_KEY); localStorage.removeItem(CAREER_KEY); } catch {}
    start(true);
  };
  // save every 5 seconds, and when you leave.
  setInterval(keep, 5000);
  addEventListener('pagehide', keep);
  // starting up takes a moment, so we let the browser draw the page first.
  setTimeout(() => { start(false); requestAnimationFrame(t => { last = t; tick(t); }); }, 30);
}
