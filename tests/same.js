// does the game do the same thing with our own stand-in as it does with the real OS?
//
// the web page has no ROM in it, player/standin.js answers instead. it shouldn't make any
// difference. so this presses the same random buttons on both pages and adds up the game's
// memory every time it looks at the keys: all the variables, both pictures and the map. one
// wrong bit anywhere and the sums are different from there on.
//
// how to use it is in tests/README.md.
'use strict';

// what to play: seed for the buttons, how often the game looks at the keys, which room, and how
// many bosses he's beaten. no room means from the very beginning, opening scene and all.
T.parts = [[1, 3000, null, 0], [2, 3000, 'W1A', 1], [3, 3000, 'W2A', 2], [4, 3000, 'RING', 3], [5, 3000, 'W3B', 3], [6, 2500, 'YARD', 4]];

// play one part. what comes back is a sum for every look at the keys, and how it ended: room,
// coins, wins, late frames, and the two things that should be 0.
T.sums = async (seed, looks, room, progress) => {
  const any = () => (seed = (Math.imul(seed, 1103515245) + 12345) >>> 0) >>> 16;
  const m = new Machine(), c = m.calc, S = T.sym, sums = [];
  T.m = m;
  let n = 0, left = 0, keys = [], last = -1, h = 7, end = '';
  const add = (from, to) => { for (let a = from; a < to; a++) h = Math.imul(h ^ c.rd(a), 16777619) >>> 0; };
  c.trap = pc => {
    if (c.im !== 2) return false;
    // Random stirs in the refresh register, and that one's never the same twice. that's the
    // point of it, but not today. 13 bytes in, it has just been read.
    if (pc === S.Random + 13) { c.a = n * 37 & 127; return false; }
    if (pc !== S.ReadKeys || c.cycles === last || n >= looks) return false;
    last = c.cycles;
    if (n === 0) T.pokew('RandSeed', 1234);
    if (n === 200) {
      T.poke('Progress', progress); T.poke('MaxHp', 6); T.poke('PlHp', 6);
      if (room) { T.poke('NextCol', 255); T.poke('NextRow', 6); T.poke('NextRoom', S['ROOM_' + room]); }
    }
    if (left-- <= 0) {
      left = 2 + any() % 14; keys = [];
      const way = any() % 10;
      if (way < 6) keys.push('right'); else if (way < 8) keys.push('left');
      for (const [key, one] of [['second', 3], ['alpha', 5], ['xt', 6], ['down', 9], ['up', 14]]) if (any() % one === 0) keys.push(key);
    }
    c.keys.fill(0); keys.forEach(k => c.setKey(k, true));
    // not BlitSP, that's where the stack was, and the OS's isn't in the same place as ours
    add(S.FrontPage, S.BlitSP); add(S.BlitSP + 2, S.EntitiesEnd); add(0xC000, 0xD800);
    sums.push(h);
    if (++n === looks) end = [T.b('Room'), T.w('Coins'), T.b('Wins'), T.w('SlowFrames'), c.illegalExec, c.lcd.tooFast].join();
    return false;
  };
  m.boot();
  for (let i = 0; n < looks && i < 4000 && m.inGame(); i++) { m.seconds(.1); if (i % 10 === 0) await new Promise(r => setTimeout(r)); }
  return { sums, end };
};

// play everything. the first page you do this on writes its sums down in the browser's storage,
// and the second one compares.
T.same = async () => {
  T.told = [];
  const mine = [];
  for (const part of T.parts) { mine.push(await T.sums(...part)); T.told.push(`${mine.length} of ${T.parts.length} played`); }
  const other = JSON.parse(localStorage.getItem('sums') || 'null');
  if (!other || other.rom === !!ROM) {
    localStorage.setItem('sums', JSON.stringify({ rom: !!ROM, parts: mine }));
    T.told = ['written down. now the same on the other page'];
    return;
  }
  localStorage.removeItem('sums');
  T.told = mine.map((a, i) => {
    const b = other.parts[i], at = a.sums.findIndex((v, j) => v !== b.sums[j]), what = T.parts[i][2] || 'the beginning';
    return a.sums.length && at < 0 && a.sums.length === b.sums.length && a.end === b.end ? `ok   ${what}, ${a.sums.length} looks, ended with ${a.end}`
      : `FAIL ${what}: different from look ${at} on. ended with ${a.end} here and ${b.end} there`;
  });
};
