// plays the game by itself, to see if it still works.
//
// this runs in the browser's console, on build/play.html#test (tests/README.md says how).
// it presses buttons like a person would, looks right into the calculator's memory to see
// what happened, and takes pictures. nothing in here is part of the game.
//
// everything hangs off T, so in the console it's T.startGame(), T.snap('hub') and so on.
'use strict';

// sym = all the addresses from the build, sheet = the pictures we've taken so far
const T = { sym: {}, sheet: [] };

// get the addresses. without this nothing else works, since we look up every variable by
// its name.
T.init = async () => {
  const text = await (await fetch('/build/symbols.txt', { cache: 'no-store' })).text();
  for (const l of text.trim().split('\n')) T.sym[l.slice(5)] = parseInt(l.slice(0, 4), 16);
};

// which routine is this address in? for when something's crashed and all you have is a
// number.
T.at = a => {
  let name = '?', best = -1;
  for (const k in T.sym) {
    const v = T.sym[k];
    if (v <= a && v > best && v >= 0x4000 && !/^(TXT|SPR|TILE|_|room_|sprite_|text_|ROOM)/.test(k)) { name = k; best = v; }
  }
  return name + '+' + (a - best);
};

// a new calculator, with the game started and showing the title screen.
T.fresh = () => { const m = new Machine(); if (!m.boot()) throw new Error('the App did not start'); m.seconds(1); T.m = m; return m; };
// look at a variable (one byte or two), or change it. T.b('Progress'), T.poke('PlHp', 6).
T.b = (name, o = 0) => T.m.calc.rd(T.sym[name] + o);
T.w = (name, o = 0) => T.m.calc.rd16(T.sym[name] + o);
T.poke = (name, v, o = 0) => T.m.calc.wr(T.sym[name] + o, v & 255);
T.pokew = (name, v) => { T.poke(name, v); T.poke(name, v >> 8, 1); };

// run the game for n frames. we look at FrameCount to see when one's over. if it doesn't
// move for too long, the game's waiting for something (a speech box, usually), and we
// stop. it gives back how many frames it got done, so you can tell.
T.frames = (n, each) => {
  const c = T.m.calc;
  for (let i = 0; i < n; i++) {
    const f = T.b('FrameCount');
    let guard = 0;
    while (T.b('FrameCount') === f) { T.m.run(4000); if (++guard > 400) return i; }
    if (each) each(i);
  }
  return n;
};
// hold these buttons and let go of all the others.
T.hold = (...keys) => { T.m.calc.keys.fill(0); keys.forEach(k => T.m.calc.setKey(k, true)); };
// press a button once, long enough that the game can't miss it.
T.tap = key => { T.m.calc.setKey(key, true); T.m.seconds(.07); T.m.calc.setKey(key, false); T.m.seconds(.05); };
// press 2nd until whoever's talking is finished.
T.skipTalk = () => { // hold 2nd in pulses until frames move again
  for (let i = 0; i < 600; i++) {
    T.hold(); if (T.frames(3) === 3) return i;
    T.tap('second');
  }
  return -1;
};
// start the game and skip the opening. it also keeps a copy of the whole machine in
// T.base, so later tests can go back to this moment and don't have to start over.
T.startGame = () => { T.fresh(); T.tap('second'); T.m.seconds(2); T.skipTalk(); T.hold(); T.base = T.take(); };
// go straight to a room. we put the number in NextRoom, just like a door would.
T.goto = (room, col = 255, row = 6) => { T.poke('NextCol', col); T.poke('NextRow', row); T.poke('NextRoom', T.sym['ROOM_' + room]); T.m.seconds(1); };
// the important things in one go. slow = how many frames came late, ill and fast should
// always be 0.
T.state = () => ({
  room: T.b('Room'), x: T.w('PlX'), y: T.b('PlY') << 24 >> 24, st: T.b('PlState'), hp: T.b('PlHp'), coins: T.w('Coins'),
  dir: T.b('PlDir'), prog: T.b('Progress'), boss: T.b('BossHp'), cam: T.w('CamX'), slow: T.w('SlowFrames'), ill: T.m.calc.illegalExec, fast: T.m.calc.lcd.tooFast, im: T.m.calc.im,
});
// everybody who's in the room right now.
T.foes = () => {
  const out = [];
  for (let i = 0; i < 12; i++) { const a = T.sym.Entities + i * 20, r = o => T.m.calc.rd(a + o); if (r(0)) out.push({ t: r(0), s: r(1), timer: r(2), x: r(5) | r(6) << 8, y: r(8) << 24 >> 24, hp: r(14) }); }
  return out;
};

// take a picture. it doesn't show anything yet, that's what T.draw is for.
T.snap = label => { T.m.seconds(.06); T.sheet.push([T.m.picture().slice(), label || '']); };
// put all the pictures on the page, with their names above them, and start a new sheet.
T.draw = (cols = 4, scale = 2) => {
  let cv = document.getElementById('sheet');
  if (!cv) {
    document.body.innerHTML = ''; document.body.style.cssText = 'padding:0;gap:0;display:block';
    cv = document.createElement('canvas'); cv.id = 'sheet'; cv.style.cssText = 'width:auto;aspect-ratio:auto;border-radius:0'; document.body.append(cv);
  }
  const rows = Math.ceil(T.sheet.length / cols), W = 96 * scale, H = 64 * scale, shade = [255, 170, 85, 0];
  cv.width = cols * (W + 6); cv.height = rows * (H + 16);
  const g = cv.getContext('2d'); g.fillStyle = '#345'; g.fillRect(0, 0, cv.width, cv.height); g.font = '11px sans-serif';
  T.sheet.forEach(([p, label], i) => {
    const ox = i % cols * (W + 6), oy = Math.floor(i / cols) * (H + 16), im = g.createImageData(W, H);
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const v = shade[p[Math.floor(y / scale) * 96 + Math.floor(x / scale)]]; im.data.set([v, v, v, 255], (y * W + x) * 4);
    }
    g.putImageData(im, ox, oy + 14); g.fillStyle = '#fff'; g.fillText(label, ox + 2, oy + 11);
  });
  T.sheet = [];
};

// ---- route finder: proves that a place can be reached with real inputs --------
// copy the whole machine, and put it back later. these two are what makes everything below
// possible: we can try something, look at how it went, and go back as if nothing happened.
T.take = () => {
  const c = T.m.calc, o = {}, l = {};
  for (const k of Object.keys(c)) { const t = typeof c[k]; if (t === 'number' || t === 'boolean') o[k] = c[k]; }
  for (const k of Object.keys(c.lcd)) { const t = typeof c.lcd[k]; if (t === 'number' || t === 'boolean') l[k] = c.lcd[k]; }
  return { o, l, ram: c.ram.slice() };
};
T.put = s => { const c = T.m.calc; Object.assign(c, s.o); Object.assign(c.lcd, s.l); c.ram.set(s.ram); c.keys.fill(0); c.map(); T.m.lastWrites = c.lcd.writes; };

// what our route finder can do. the keys for the first frame, the keys for the rest, and
// how many frames in all. the first frame is extra because a press only counts as new if
// the button was up before.
T.moves = {
  right: [['right'], ['right'], 6], left: [['left'], ['left'], 6], wait: [[], [], 6],
  jumpR: [['right'], ['right', 'second'], 9], jumpL: [['left'], ['left', 'second'], 9], jump: [[], ['second'], 9],
  hopR: [['right'], ['right', 'second'], 3], glideR: [['right', 'second'], ['right', 'second'], 6], glideL: [['left', 'second'], ['left', 'second'], 6],
  salt: [['xt'], [], 6],
  chargeR: [['right'], ['right', 'alpha'], 8], chargeL: [['left'], ['left', 'alpha'], 8], flop: [[], ['down'], 6],
};
// find a way to get somewhere, by trying.
//
// we start with one copy of the machine. we take the most promising one we have, try every
// move from it, and keep each result as a new copy. do that a few thousand times, and
// either we arrive or we run out of tries. places we've already been to (same spot, same
// speed) get skipped, or it would go on forever.
//
// goal says if we're there. score says how far we still have to go, and smaller is better.
// if it works, you know for sure that a player can get there, because all it did was press
// buttons. if it doesn't, it may just have been unlucky, so have a look yourself before
// you change the room.
T.route = async (goal, score, opt = {}) => {
  const { limit = 20000, hp = 1 } = opt;
  const open = [{ s: T.take(), path: [], v: score(T.state()) }], seen = new Set();
  let tries = 0, best = open[0], t0 = performance.now();
  while (open.length && tries < limit) {
    let bi = 0; for (let i = 1; i < open.length; i++) if (open[i].v < open[bi].v) bi = i;
    const node = open.splice(bi, 1)[0];
    if (node.v < best.v) best = node;
    for (const name in T.moves) {
      if (name === 'salt' && !opt.star && !opt.road) continue; // mostly you don't need it, and it takes time
      const [first, rest, n] = T.moves[name];
      T.put(node.s); T.hold(...first); let done = T.frames(1); T.hold(...rest); done += T.frames(n - 1); tries++;
      const st = T.state();
      if (goal(st)) return { ok: true, tries, frames: (node.path.length + 1) * 6, path: [...node.path, name], st };
      if (done < n || st.hp < hp || st.st === 6 || st.hp > 9) continue;
      const key = [st.x >> 2, st.y >> 2, st.st, T.w('PlVx') >> 8, T.w('PlVy') >> 9, T.foes().length, opt.key ? opt.key() : 0].join();
      if (seen.has(key)) continue;
      seen.add(key);
      open.push({ s: T.take(), path: [...node.path, name], v: score(st) + node.path.length * 1.5 });
    }
    if (tries % 240 === 0) await new Promise(r => setTimeout(r));
  }
  T.put(best.s);
  return { ok: false, tries, ms: Math.round(performance.now() - t0), best: { x: best.s && T.w('PlX'), y: T.b('PlY') }, path: best.path.slice(-12) };
};
// can you get from the entrance of a room to this column and row, with this many bosses
// beaten?
T.reach = async (room, col, row, progress, opt = {}) => {
  T.put(T.base); T.poke('Progress', progress); T.poke('Tablets', 0); T.poke('Stars', 0); T.poke('MaxHp', 3); T.poke('PlHp', 3);
  T.goto(room, opt.from ? opt.from[0] : 255, opt.from ? opt.from[1] : 6);
  const tx = col * 8 - 4, ty = row * 8 - 8, tab = opt.tablet, r0 = T.b('Room');
  const r = await T.route(
    s => opt.star ? T.b('Stars') !== 0 : tab ? T.b('Tablets') !== 0 : s.room === r0 && Math.abs(s.x - tx) < 8 && Math.abs(s.y - ty) < 5,
    s => Math.abs(s.x - tx) + Math.abs(s.y - ty) * .5 + (opt.star || opt.road ? T.walls(col) * 40 : 0),
    opt.star || opt.road ? { ...opt, key: () => T.walls(col) } : opt);
  return { room, ...r };
};

// how much iron, grudge and gate is left in the 20 columns on each side of column c. breaking
// those is a step in the right direction, and without this the route finder wouldn't know.
T.walls = c => {
  let n = 0; c = Math.max(c, 20); const kinds = [T.sym.TILE_IRON, T.sym.TILE_GRUDGE, T.sym.TILE_GATE];
  for (let a = Math.max(0, c - 20) * 8; a < (c + 20) * 8; a++) if (kinds.includes(T.m.calc.rd(0xD000 + a))) n++;
  return n / 2;
};

// every exit and every tablet, with only the moves you'd have by then. [room, column, row,
// bosses beaten, extras]
//
// road means there's something in the way that only the newest move gets past. those get checked
// the other way around as well, in T.tooEarly.
//
// the exit of W4A starts from the ledge with the secret door, which the next one checks. the
// exit's low and the route finder likes to go straight for it, so from the entrance it keeps
// jumping into the first pit, hoping for the best. W4B is in two halves for the same reason,
// with the last platform over the wide pit in the middle.
T.checks = [
  ['W1A', 150, 6, 0], ['W1B', 132, 6, 0], ['W1B', 100, 5, 0], ['W1B', 42, 1, 0, { tablet: 1 }], ['SECRET1', 13, 2, 3, { tablet: 1 }],
  ['W2A', 14, 6, 1, { road: 1 }], ['W2A', 193, 6, 1, { from: [14, 6] }], ['W2A', 142, 3, 2, { from: [14, 6] }],
  ['W2B', 107, 6, 1], ['W2B', 127, 6, 1, { road: 1, from: [107, 6] }], ['W2B', 33, 1, 1, { tablet: 1 }], ['SECRET2', 17, 1, 2, { tablet: 1 }],
  ['W3A', 15, 6, 2, { road: 1 }], ['W3A', 180, 6, 2, { from: [15, 6] }], ['W3A', 153, 4, 2, { from: [15, 6] }],
  ['W3B', 24, 6, 2, { road: 1 }], ['W3B', 172, 6, 2, { from: [24, 6] }], ['W3B', 68, 1, 2, { tablet: 1 }], ['SECRET3', 16, 2, 3, { tablet: 1 }],
  ['W4A', 12, 6, 3, { road: 1 }], ['W4A', 141, 3, 3, { from: [12, 6] }], ['W4A', 167, 6, 3, { from: [141, 3] }],
  ['W4B', 100, 3, 3], ['W4B', 130, 6, 3, { from: [100, 3] }], ['W4B', 156, 6, 3, { road: 1, from: [130, 6] }], ['W4B', 171, 6, 3, { from: [156, 6] }], ['W4B', 5, 6, 4, { road: 1 }], ['W4B', 57, 6, 3, { tablet: 1 }], ['SECRET4', 20, 1, 3, { tablet: 1 }],
];
// the gold stars. the number is how many bosses it takes until you know the right move. we start
// a bit in front of it, since the list above already shows that you can walk there. the last one
// aims next to the star, because right below it is a ledge and it would just stand there. early is
// where T.tooEarly starts, if it's somewhere else.
T.stars = [
  ['W1A', 68, 4, 1, { star: 1, from: [54, 6] }], ['W1B', 112, 1, 2, { star: 1, from: [106, 6] }],
  ['W2A', 108, 3, 3, { star: 1, from: [95, 3] }], ['W2B', 153, 1, 2, { star: 1, from: [140, 6] }],
  ['W3A', 124, 2, 3, { star: 1, from: [100, 6] }], ['W3B', 130, 5, 3, { star: 1, from: [108, 6] }],
  ['W4A', 110, 4, 4, { star: 1, from: [95, 6] }], ['W4B', 4, 1, 4, { star: 1, from: [5, 6], early: [29, 6] }],
];
// and the other way around: the same with one boss less, for the stars and for the road. these have
// to FAIL, all of them. if one says ok, you don't really need the move for it.
T.tooEarly = [...T.stars, ...T.checks.filter(c => c[4]?.road)].map(([room, col, row, p, opt]) => [room, col, row, p - 1, { ...opt, from: opt.early || opt.from, limit: 3000 }]);
// try them all. takes a few minutes, and the answers show up in T.results while it's
// running.
T.checkAll = async (list = T.checks) => {
  T.results = []; T.finished = false;
  for (const a of list) {
    const r = await T.reach(...a);
    T.results.push(`${r.ok ? 'ok  ' : 'FAIL'} ${a[0]} ${a[4]?.star ? 'star' : a[4]?.tablet ? 'tablet' : 'door'} ${a[1]},${a[2]} p${a[3]} tries ${r.tries} ` +
      (r.ok ? `${r.frames} frames, hp ${r.st.hp}, late ${r.st.slow}` : JSON.stringify(r.best)));
  }
  T.finished = true;
};

// how long does it take to get out from under the crates? we flop into every pit that has crates
// on top, from every pixel, because it matters a lot whether he hits one crate or two. [room, the
// columns of the two walls, the row that's 16 pixels below his head when he's out, bosses beaten].
//
// the route finder is no good for this. there's always a way out if you stand on exactly the right
// pixel, and it's happy to try a thousand times. so here it's somebody who walks left and right
// and jumps a lot, like you would. five tries from every pixel, and after 20 seconds we call it
// stuck. comes back with a line for each pit.
T.crates = [['W1B', 55, 61, 4, 0], ['W2A', 75, 78, 4, 1], ['W3B', 143, 150, 4, 2]];
T.pits = async (list = T.crates) => {
  T.results = []; T.finished = false;
  let seed = 1; const random = k => (seed = seed * 48271 % 2147483647) % k;
  for (const [room, a, b, row, progress] of list) {
    const times = []; let stuck = 0, fell = 0;
    for (let x = a * 8 - 8; x <= b * 8; x++) {
      T.put(T.base); T.poke('Progress', progress); T.goto(room, a, row - 2); T.hold();
      T.pokew('PlX', x); T.poke('PlY', row * 8 - 32); T.pokew('PlVx', 0); T.pokew('PlVy', 0);
      T.frames(1); T.hold('down'); T.frames(20); T.hold(); T.frames(20);
      if (T.state().y < row * 8) continue;                        // he's on the edge, not in the pit
      fell++;
      const pit = T.take();
      for (let go = 0; go < 5; go++) {
        T.put(pit); let n = 0, out = false;
        while (n < 600 && !out) {
          const way = [['left'], ['right'], []][random(3)], walk = random(8), jump = 12 + random(8);
          const step = keys => { T.poke('PlHp', 3); T.hold(...keys); T.frames(1); n++; const s = T.state(); out = T.b('PlFlags') & 1 && (s.y <= row * 8 - 16 || s.x + 8 < a * 8 || s.x > b * 8); };
          for (let i = 0; i < walk && !out; i++) step(way);
          for (let i = 0; i < jump && !out; i++) step([...way, 'second']);
          for (let i = 0; i < 10 && !out; i++) step(way);
        }
        if (out) times.push(n / 30); else stuck++;
      }
      await new Promise(r => setTimeout(r));
    }
    times.sort((p, q) => p - q);
    T.results.push(`${stuck ? 'FAIL' : 'ok  '} ${room} ${a}: fell in from ${fell} pixels, stuck ${stuck} of ${fell * 5}, usually out after ${(times[times.length >> 1] || 0).toFixed(1)} s, at worst ${(times.at(-1) || 0).toFixed(1)} s`);
  }
  T.finished = true;
};

// play a route again and count how many frames came late: [late, all]
T.replay = (room, progress, path) => {
  T.put(T.base); T.poke('Progress', progress); T.poke('PlHp', 3); T.goto(room); T.hold(); T.frames(3); T.pokew('SlowFrames', 0);
  let n = 0;
  for (const p of path) { const [first, rest, k] = T.moves[p]; T.hold(...first); T.frames(1); T.hold(...rest); T.frames(k - 1); n += k; }
  return [T.w('SlowFrames'), n];
};
// take a picture of a room at some column.
T.look = (room, col, row, progress, frames = 8) => {
  T.put(T.base); T.poke('Progress', progress); T.poke('MaxHp', 6); T.poke('PlHp', 6); T.goto(room, col, row); T.frames(frames); T.snap(room + ' ' + col);
};

// runs up and down a level, doing random things and throwing a lot of salt, and watches
// everybody on screen. nobody should show up out of nowhere, and nobody should be somewhere
// completely different one frame later (unless we just hit them, then they really are that
// fast). comes back with a line for each time it happened, so
// an empty list is what we want. stuns and climbs are how often the flying ones got dazed and
// went back up, because if those are 0 it hasn't tested much.
T.pops = (room, frames = 6000, progress = 4) => {
  T.put(T.base); T.poke('Progress', progress); T.goto(room); T.hold();
  const names = Object.keys(T.moves), right = names.filter(n => !/L$|left/.test(n)), left = names.filter(n => !/R$|right/.test(n));
  const out = [], slot = i => { const a = T.sym.Entities + i * 20, r = o => T.m.calc.rd(a + o); return { t: r(0), s: r(1), from: r(15), x: (r(5) | r(6) << 8) << 16 >> 16, y: r(8) << 24 >> 24 }; };
  const look = () => Array.from({ length: 12 }, (_, i) => slot(i));
  let before = look(), n = 0, next = 500, stuns = 0, climbs = 0, seed = 1;
  const width = T.b('RoomWidth');
  const random = k => (seed = seed * 48271 % 2147483647) % k;
  const step = keys => {
    T.poke('PlHp', 6); T.hold(...keys);
    if (T.frames(1) < 1 || T.b('Room') !== T.sym['ROOM_' + room]) return false;
    const now = look(), cam = T.w('CamX'); n++;
    now.forEach((e, i) => {
      const b = before[i], x = e.x - cam;
      if (!e.t || e.t > 8 || e.t === 6 || e.from === 255 || x <= -16 || x >= 96) return;
      if (b.t !== e.t || b.from !== e.from) out.push(`${room} frame ${n}: type ${e.t} showed up at ${x},${e.y}`);
      else if (e.s !== 128 && (Math.abs(b.y - e.y) > 10 || Math.abs(b.x - e.x) > 10)) out.push(`${room} frame ${n}: type ${e.t} jumped from ${b.x},${b.y} to ${e.x},${e.y}, state ${b.s} to ${e.s}`);
      if ((e.t === 3 || e.t === 7) && e.s !== b.s) { if (e.s === 129) stuns++; if (b.s === 2 && e.s === 0) climbs++; }
    });
    before = now; return true;
  };
  while (n < frames) {
    const way = Math.floor(n / 700) % 4 === 3 ? left : right;                         // three steps forward, one step back
    const [a, b, k] = T.moves[way[random(way.length)]];
    let ok = step(a); for (let i = 1; ok && i < k; i++) ok = step(b);
    if (ok && random(3) === 0) ok = step(['xt']) && step([]);
    if (!ok || n > next) {                                                             // got out, or been here for long enough: start somewhere else
      T.put(T.base); T.poke('Progress', progress); T.goto(room, 4 + random(width - 16), 2);
      before = look(); n++; next = n + 500;
    }
  }
  return { room, stuns, climbs, bad: out };
};

// fight a boss with the route finder, one hit at a time. works for the tower and the crab.
// it's hopeless against the duck, because there you have to wait and it doesn't see the
// point of waiting. that's why there are two more below.
T.fight = async (room, progress, limit = 5000) => {
  T.put(T.base); T.poke('Progress', progress); T.poke('MaxHp', 6); T.poke('PlHp', 6); T.goto(room); T.skipTalk(); T.hold();
  const boss = () => T.foes().find(f => f.t >= 16 && f.t < 20), log = [], first = T.b('FrameCount');
  let tries = 0, path = 0;
  for (let hit = 0; hit < 8; hit++) {
    const energy = T.state().boss;
    const r = await T.route(s => s.boss < energy, s => (6 - s.hp) * 80 + (boss() ? Math.abs(boss().x + 8 - s.x) / 4 : 0),
      { limit, key: () => { const b = boss(); return b ? [b.s, b.timer >> 3, b.x >> 3].join() : ''; } });
    tries += r.tries;
    if (!r.ok) { log.push(`stuck at ${energy}`); break; }
    path += r.path.length; log.push(`${r.st.boss}/${r.st.hp}`);
    if (r.st.boss === 0) break;
  }
  const won = T.state().boss === 0;
  if (won) { T.hold(); T.m.seconds(7); T.snap(room + ' won'); T.skipTalk(); T.hold(); T.m.seconds(1.5); T.skipTalk(); T.hold(); T.snap('home'); }
  return [room, won ? 'won' : 'LOST', tries, path * 7 + ' frames', log.join(' '), 'progress ' + T.b('Progress'), 'room ' + T.b('Room')].join(' | ');
};

// what to press against a boss, for the next frame. this is what a player has to find out: salt
// in the duck's open beak, a second jump for the crab's hat, and a long push for the baby. with
// skill = false it only knows how to charge and jump once, and then it shouldn't win against
// anybody but the tower.
T.tactic = (b, s, n, width, skill = true) => {
  const dx = b.x + 8 - s.x, far = Math.abs(dx), toward = dx > 0 ? 'right' : 'left', away = dx > 0 ? 'left' : 'right';
  const cornered = away === 'left' ? s.x < 20 : s.x > width - 36, tap = n % 4 === 0, air = !(T.b('PlFlags') & 1);
  const dodge = () => b.y < 6 && far < 50 ? [cornered ? toward : away] : far < 44 && cornered ? [toward, 'second'] : far < 60 && !cornered ? [away] : [];
  if (b.t === 16) return far < 52 && tap ? [toward, 'alpha'] : [toward];
  if (b.t === 17) {                                                                  // the duck
    if (b.s === 2) return far < 52 && tap ? [toward, 'alpha'] : [toward];
    if (b.s === 3 && skill) return far > 60 ? [toward] : s.dir === (dx > 0 ? 0 : 1) ? (tap ? ['xt'] : []) : [toward];
    if (skill && b.s === 0 && far < 56 && tap && s.dir === (dx > 0 ? 0 : 1)) return ['xt'];  // beak's shut: make him open it
    return dodge();
  }
  if (b.t === 18) {                                                                  // the crab
    if (b.s === 2) return far < 52 && tap ? [toward, 'alpha'] : [toward];
    if (b.s === 1 && !air) return far < 50 && !cornered ? [away] : [];
    const vy = T.w('PlVy') << 16 >> 16;
    if (!air) return far < 46 ? ['second', ...(far > 8 ? [toward] : [])] : [toward];
    if (skill && T.b('PlAirJump') === 1 && vy > -0x80 && vy < 0x180) return tap || n % 2 ? ['second', toward] : [toward];
    if (!skill && T.b('PlAnim') > 127) return far > 5 ? [toward] : [];                // thrown up by the hat. pressing 2nd now would be a hop
    return vy < 0 ? ['second', toward] : far > 5 ? [toward] : [];
  }
  if (b.s === 3 || b.s === 1) {                                                      // the baby
    if (s.st === 1) return skill ? [toward, 'alpha'] : [toward];
    return far < 60 && tap ? [toward, 'alpha'] : [toward];
  }
  return dodge();
};

// a simple opponent that just reacts: runs when something's coming down, charges when
// there's an opening. no second tries and no looking ahead. it isn't very good, so if it
// wins, the fight's not too hard. (the last argument takes its tricks away, see T.tactic)
T.spar = (room, progress, hp = 6, limit = 3600, skill = true, seed = 1) => {
  T.put(T.base); T.poke('Progress', progress); T.poke('MaxHp', hp); T.poke('PlHp', hp); T.pokew('RandSeed', seed * 7919); T.goto(room); T.skipTalk(); T.hold(); T.frames(seed);
  const width = T.b('RoomWidth') * 8, seen = new Set(); let n = 0;
  for (; n < limit; n++) {
    const b = T.foes().find(f => f.t >= 16 && f.t < 20), s = T.state();
    if (!b || s.boss === 0 || s.hp === 0 || s.hp > 9 || s.st === 6) break;
    seen.add(b.s);
    const keys = T.tactic(b, s, n, width, skill);
    const shot = T.foes().find(f => f.t >= 10 && f.t <= 14 && f.t !== 11 && Math.abs(f.x - s.x) < 22 && Math.abs(f.y - s.y) < 16);
    if (shot && n % 2 && s.st !== 1 && (skill || T.b('PlFlags') & 1)) keys.push('second');
    T.hold(...keys);
    if (T.frames(1) < 1) break;
  }
  T.hold(); const s = T.state(), won = s.boss === 0 && s.hp > 0;
  if (won) { T.m.seconds(7); T.snap(room + ' won'); T.skipTalk(); T.hold(); T.m.seconds(1.5); T.skipTalk(); T.hold(); T.snap('home'); }
  return [room, won ? 'won' : 'lost', `${Math.round(n / 30)}s`, `hero ${s.hp}/${hp}`, `boss ${s.boss}`, 'states ' + [...seen].sort().join(''), 'progress ' + T.b('Progress'), 'late ' + s.slow].join(' | ');
};

// a careful opponent: makes up a few short plans, tries them all, and goes with the one
// that worked best. if this one can win with three hearts, then you can too. the answer
// ends up in T.duel.
//
// one of the things it can put in a plan is 'trick', which is 8 frames of T.tactic. without that
// it never finds out that you have to lean on the baby for that long.
T.plan = async (room, progress, hp, tries = 14, depth = 6, decisions = 90) => {
  T.duel = 'running';
  T.put(T.base); T.poke('Progress', progress); T.poke('MaxHp', hp); T.poke('PlHp', hp); T.goto(room); T.skipTalk(); T.hold();
  const names = [...Object.keys(T.moves), 'trick', 'trick', 'trick'], width = T.b('RoomWidth') * 8, alive = s => s.hp > 0 && s.hp <= hp && s.st !== 6;
  const trick = () => {
    for (let i = 0; i < 8; i++) {
      const b = T.foes().find(f => f.t >= 16 && f.t < 20); if (!b) return true;
      T.hold(...T.tactic(b, T.state(), i, width, true)); if (T.frames(1) < 1) return false;
    }
    return true;
  };
  const step = name => { if (name === 'trick') return trick(); const [a, b, n] = T.moves[name]; T.hold(...a); let k = T.frames(1); T.hold(...b); k += T.frames(n - 1); return k === n; };
  let d = 0, s = T.state();
  for (; d < decisions && alive(s) && s.boss; d++) {
    const from = T.take(); let best = null;
    for (let i = 0; i < tries; i++) {
      T.put(from); const plan = []; let e = s;
      for (let j = 0; j < depth; j++) { const n = i ? names[Math.random() * names.length | 0] : 'trick'; plan.push(n); const ok = step(n); e = T.state(); if (!ok || !alive(e) || !e.boss) break; }
      const v = (alive(e) ? e.hp * 3 : -20) - e.boss * 2 + Math.random() * .1;
      if (!best || v > best.v) best = { v, plan };
    }
    T.put(from); for (const n of best.plan.slice(0, 3)) { step(n); s = T.state(); if (!alive(s) || !s.boss) break; }
    await new Promise(r => setTimeout(r));
  }
  T.duel = `${room} hearts ${hp}: ${s.boss === 0 && alive(s) ? 'won' : 'not won'}, hero ${s.hp}, boss ${s.boss}, ${d} decisions`;
};

// play a tournament: how many bosses beaten, how many cups, how many rice balls (0 = can't
// lose). it's not a clever player, it runs at whoever's closest and charges. what comes back
// is how many bouts it won, how long it took, and the usual things that should be 0.
T.tournament = async (progress, cups = 0, hp = 0, seed = Math.random() * 65536 | 0) => {
  T.put(T.base); T.poke('Progress', progress); T.poke('Cups', cups); T.poke('MaxHp', hp || 6); T.poke('PlHp', hp || 6); T.pokew('RandSeed', seed);
  T.goto('RING'); T.hold();
  let n = 0;
  for (; n < 15000; n++) {
    if (!hp) T.poke('PlHp', 6);
    const s = T.state();
    if (s.room !== T.sym.ROOM_RING) break;                                            // thrown out, or done
    const foes = T.foes().filter(f => f.t < 9 || f.t > 15 && f.t < 20), keys = [];
    if (foes.length) {
      const e = foes.sort((a, b) => Math.abs(a.x - s.x) - Math.abs(b.x - s.x))[0], dx = e.x + (e.t > 15 ? 8 : 0) - s.x;
      if (e.t > 15) keys.push(...T.tactic(e, s, n, 112));
      else keys.push(dx > 0 ? 'right' : 'left');
      if (e.t > 15) { /* that was it */ } else if ((e.t === 8 || e.y < s.y - 8) && Math.abs(dx) < 30) {                        // too round or too high: jump and flop
        if (n % 24 < 8) keys.push('second'); else if (n % 24 === 16) keys.push('down');
      } else if (n % 9 === 0 && Math.abs(dx) < 50) keys.push('alpha');
    }
    T.hold(...keys);
    if (T.frames(1) < 1) T.skipTalk();
    if (n % 300 === 0) await new Promise(r => setTimeout(r));
  }
  T.hold(); const s = T.state();
  return { bouts: T.b('BestBout'), cups: T.b('Cups'), seconds: Math.round(n / 30), coins: s.coins, ill: s.ill, fast: s.fast };
};
