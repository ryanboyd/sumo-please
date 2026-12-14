// plays the scenes for the gifs, and hands the pictures to tools/gifs.py.
//
// this runs at the very end of build/play.html, in a browser that has no window, right after
// tests/harness.js. so we can use everything from there: T.goto, T.hold, T.frames and so on.
//
// the calculator does exactly the same thing every time if you press the same buttons in the
// same frames. so a scene is only a list of buttons, and as long as the game doesn't change,
// the gif doesn't either.
//
// if the game does change, he may run into something he used to jump over. that's what `good`
// is for. it looks at how the scene ended, and if it doesn't like it, the build tells you.
// then you need new buttons, and nobody wants to work those out by hand, so there's T.film at
// the bottom.
'use strict';

// the buttons are written like this: R8 means hold right for 8 frames, RJ12 is right and jump
// for 12, and 4 is nothing at all for 4. it goes at 30 frames a second.
const BUTTONS = { L: 'left', R: 'right', U: 'up', D: 'down', J: 'second', C: 'alpha', S: 'xt' };
const press = text => text.trim().split(/\s+/).filter(Boolean).map(t => {
  const [, keys, n] = t.match(/^([LRUDJCS]*)(\d+)$/);
  return [[...keys].map(k => BUTTONS[k]), +n];
});

// go to a room and wait until the curtain's open. `at` is a column and a row, and bosses is how
// many he's beaten, so that's what decides which moves he has.
T.stage = ({ room, at = [255, 6], bosses = 0, hearts = 3, seed = 1, wait = 0 }) => {
  T.put(T.base);
  T.poke('Progress', bosses); T.poke('MaxHp', hearts); T.poke('PlHp', hearts); T.pokew('RandSeed', seed);
  T.poke('FrameCount', 4);                     // or it'd depend on how long the title screen was up
  T.goto(room, ...at); T.skipTalk(); T.hold(); T.frames(wait);
};
const alive = () => { const s = T.state(); return s.hp > 0 && s.hp < 10 && s.st !== 6; };

// ---- the scenes ------------------------------------------------------------
// each one gets everything ready, and then calls frame() once for every frame of the gif. at
// the end it says if it went well.
const SCENES = {
  // the village slides past and a rice ball walks through. nobody has to press anything.
  title: frame => { T.fresh(); for (let i = 0; i < 240; i++) frame(); return true; },

  platforming: frame => play(frame, PLATFORMING),
  salt: frame => play(frame, SALT),

  // the tower of soup. this one isn't a list of buttons, the tests already know how to fight
  // him. stays on for a bit at the end, because he falls over so nicely.
  boss: frame => {
    T.stage({ room: 'TOWERS', bosses: 0, hearts: 3, wait: 4 });                         // doesn't go well every time, so this is one where it does
    const width = T.b('RoomWidth') * 8;
    for (let n = 0, after = 0; n < 450 && after < 60; n++) {
      const b = T.foes().find(f => f.t === 16), s = T.state();
      if (!b || s.boss === 0) { after++; T.hold(); } else T.hold(...T.tactic(b, s, n, width));
      if (!frame()) break;
    }
    return T.b('BossHp') === 0 && alive();
  },
};

// a scene that's a list of buttons: where it starts, and what to press.
const PLATFORMING = {
  room: 'W1B', at: [28, 6], bosses: 0,
  buttons: `R1 RJ7 J8 R1 RJ7 R8 J8 R1 RJ7 RJ8 J8 R1 RC7 R8 J8 R8 R8 J8 R8 J8 R8 R8 J8 R1 RC7 D8 R8 R1 RC7 D8 R1 RJ7 RJ8 J8
    R8 R8 J8 R8 R1 RJ7 J8 R8 R1 RJ7 J8 R8 R8 J8 R8 R1 RJ7 J8 R8 R8 J8`,
};
const SALT = {
  room: 'W1A', at: [74, 6], bosses: 1,
  buttons: `RS2 R6 S2 6 R1 RC7 R8 S2 6 RS2 R6 R1 RJ7 J8 R8 J8 R1 RJ7 J8 R8 R1 RJ7 J8 R8 R1 RJ7 J8 R8 R1 RJ7 S2 6 RS2
    R6 RS2 R6 R1 RC7 L8 S2 6 S2 6 R1 RJ7 R8 J8 R8 R1 RJ7 S2 6 S2 6 R1 RJ7 R8 J8 D8 D8 R8 20`,
};
const play = (frame, scene) => {
  T.stage(scene);
  for (const [keys, n] of press(scene.buttons)) {
    T.hold(...keys);
    for (let i = 0; i < n; i++) if (!frame()) return false;
  }
  return alive() && T.b('PlHp') === (scene.hearts || 3);
};

// the picture that's on the screen right now, one number per pixel, 0 is white and 3 is black.
//
// the tests look at the LCD for this, and add up its last three refreshes. but the game sends
// a new picture after two, so whenever something moves you get a bit of both. on a calculator
// that's just right. in a gif it looks like everybody has a ghost. so here we take it from the
// buffer it's sent from: 64 bytes per column, starting with the third one, and the second plane
// 400h further on (ShowScreen in src/engine.asm does the same). top is the row the LCD starts
// with, and that's how the screen shakes.
const pixels = () => {
  const { lcd } = T.m.calc, from = T.b('FrontPage') * 256 + 128, top = lcd.z, out = new Uint8Array(96 * 64);
  for (let y = 0; y < 64; y++) for (let col = 0; col < 12; col++) {
    const a = from + col * 64 + (y + top & 63), heavy = T.m.calc.rd(a), weak = T.m.calc.rd(a + 0x400);
    for (let x = 0; x < 8; x++) out[y * 96 + col * 8 + x] = (heavy >> 7 - x & 1) * 2 + (weak >> 7 - x & 1);
  }
  return out;
};

// play them all, and leave the pictures on the page as text, where gifs.py can read them. a
// picture is 1536 bytes, 4 pixels in each.
//
// we only take every second frame. that's 15 a second, and it makes the files half as big.
const EVERY = 2;
const recordAll = () => {
  T.startGame();
  const out = {};
  for (const name in SCENES) {
    let data = '', n = 0;
    const frame = () => {
      if (n++ % EVERY === 0) {
        const p = pixels();
        for (let i = 0; i < p.length; i += 4) data += String.fromCharCode(p[i] << 6 | p[i + 1] << 4 | p[i + 2] << 2 | p[i + 3]);
      }
      return T.frames(1) === 1;
    };
    const good = SCENES[name](frame);
    out[name] = { good, data: btoa(data) };
  }
  return out;
};

// ---- finding new buttons ---------------------------------------------------
// makes up a scene. we keep the best 30 ways to play it so far, try every move on each of
// them, keep the best 30 of those, and so on, until it's long enough. best means he got far,
// picked up coins, threw people around and broke things, didn't charge all the time, and above
// all didn't get hurt.
//
// it's for the browser's console (docs/changing-things.md says how to get it in there):
//
//   await T.film({ room: 'W1B', at: [28, 6], bosses: 0 }, 45)
//
// with { salt: 100, hurry: .3 } at the end he takes his time and throws a lot of salt.
//
// takes a minute or so, and what comes back goes into the scene above.
const MOVES = ['R8', 'R1 RJ7', 'RJ8', 'R1 RC7', 'D8', 'L1 LJ7', 'L8', 'J8', '8'];
T.film = async (scene, steps, { salt = 0, hurry = 1, keep = 30 } = {}) => {
  T.stage(scene);
  const moves = salt ? [...MOVES, 'S2 6', 'RS2 R6'] : MOVES, hearts = T.b('PlHp');
  const things = () => { let n = 0; for (const t of ['TILE_CRATE', 'TILE_BALE', 'TILE_IRON'].map(k => T.sym[k])) for (let a = 0xD000; a < 0xD000 + 2048; a++) if (T.m.calc.rd(a) === t) n++; return n; };
  let best = [{ at: T.take(), text: [], score: 0, coins: T.w('Coins'), things: things(), far: T.w('PlX'), down: new Set(), dazed: new Set() }];
  for (let i = 0; i < steps; i++) {
    const next = new Map();
    for (const from of best) for (const move of moves) {
      T.put(from.at);
      const me = T.state(), target = T.foes().some(f => f.t < 9 && f.s < 128 && (me.dir ? me.x - f.x : f.x - me.x) > 10 && Math.abs(f.x - me.x) < 60 && Math.abs(f.y - me.y) < 24);
      const onBack = T.foes().some(f => f.s === 130 && Math.abs(f.x - me.x) < 50);
      let ok = true; const down = new Set(from.down), dazed = new Set(from.dazed); let extra = 0;
      for (const [keys, n] of press(move)) { T.hold(...keys); if (T.frames(n) < n) { ok = false; break; } }
      if (!ok || !alive() || T.b('PlHp') < hearts) continue;
      for (let k = 0; k < 12; k++) {
        const a = T.sym.Entities + k * 20, t = T.m.calc.rd(a), st = T.m.calc.rd(a + 1), id = T.m.calc.rd(a + 15);
        if (!t || t > 8 || id === 255) continue;
        if (st === 128 && !down.has(id)) { down.add(id); extra += 60 + (dazed.has(id) ? Math.max(salt, 120) : 0); }
        if (st > 128 && !dazed.has(id)) { dazed.add(id); extra += st === 130 ? 60 : salt; }
      }
      const s = T.state(), coins = T.w('Coins'), left = things(), far = Math.max(from.far, s.x);
      extra += (far - from.far) * hurry + (coins - from.coins) * 12 + (from.things - left) * 12 - (move === '8' ? 12 : 0) - (/^L/.test(move) && hurry > .5 ? 6 : 0);
      // charging is the fastest way to get anywhere, so if it's free he does nothing else. this
      // way he walks and jumps, and saves it for when it's worth it. going after somebody who's
      // already on his back is always worth it.
      if (/C/.test(move) && !onBack) extra -= 50 + (from.text.slice(-10).some(m => /C/.test(m)) ? 100 : 0);
      // walking into a wall looks silly, and just holding right is boring to watch. so is doing
      // the same thing over and over.
      const steps = from.text.slice(-2);
      if (/[LR]/.test(move) && Math.abs(s.x - me.x) < 4) extra -= 60;
      if (steps.length > 1 && [...steps, move].every(m => /^R/.test(m))) extra -= 25;
      if (steps.length > 1 && steps.every(m => m === move)) extra -= 30;
      if (/S/.test(move)) extra += target ? salt * .4 : -20;                           // only if there's somebody to throw it at
      const e = { at: T.take(), text: [...from.text, move], score: from.score + extra, coins, things: left, far, down, dazed };
      const key = [s.x >> 2, s.y >> 2, s.st, down.size, dazed.size].join(), old = next.get(key);
      if (!old || old.score < e.score) next.set(key, e);
    }
    if (!next.size) break;
    best = [...next.values()].sort((a, b) => b.score - a.score).slice(0, keep);
    T.filming = `${i + 1} of ${steps}, ${Math.round(best[0].score)} points`;
    await new Promise(r => setTimeout(r));
  }
  return { buttons: best[0].text.join(' '), score: best[0].score, down: best[0].down.size, dazed: best[0].dazed.size, frames: best[0].text.length * 8, x: best[0].far };
};
