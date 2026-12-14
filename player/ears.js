// what you hear when. this listens to the game and tells the band what to play.
//
// the game has no idea. it's the same program as on the calculator, and it can't make a noise.
// but the emulator lets us look at every address before it runs what's there, and we know where
// every routine is. so when the processor gets to TryJump.jump, he's jumping, and we play the
// noise for that. we never change anything, we only look.
//
// the build checks that all the names in HEAR are still in the game, and puts the addresses into
// PLACES. if you rename a routine, it tells you.
'use strict';
const band = new Band(SONGS);

// a few numbers from src/constants.asm. if you change them there, change them here too.
const DEAD = 6, SHOT = 10, SALT = 11, BUBBLE = 12, TEAR = 13, WAVE = 14;
let calc = null, voice = 60, slaps = 0, silent = false, rolling = false, jolt = 0;
const peek = name => calc.rd(WATCH[name]);
// a byte of the enemy that the game's busy with. most of the time ix points at it.
const mine = (at, who = calc.ix) => calc.rd(who + at);
const TIMER = 2, HP = 14;

// the name of the routine, and what to do when the game gets there.
const HEAR = {
  // him
  'TryJump.jump': () => band.noise('jump'),
  'TryJump.hop': () => band.noise('hop'),
  'TryCharge.go': () => band.noise('charge'),
  'StartFlop': () => band.noise('flop'),
  'CheckFloor.thud': () => band.noise('thud'),
  'CheckFloor.drum': () => band.noise('drum'),
  'BounceOff': () => band.noise('boing'),
  'Bonk': () => band.noise('bonk'),
  // it starts out by checking if he can get hurt at all, and most of the time he can't.
  'HurtPlayer': () => { if (!peek('PlInvuln') && peek('PlState') !== DEAD) band.noise('ouch'); },
  'KillPlayer': () => { band.put(null); band.jingle('LOSE'); },

  // them
  'TouchHero.low': () => band.noise('boing'),
  'SlamInto': () => band.noise('slap'),
  'FlingWith': () => band.noise('fly', peek('PlCombo') || 1),
  // a = what's being put into the room
  'AddEntity': () => {
    const what = { [SHOT]: 'toss', [SALT]: 'salt', [BUBBLE]: 'blub', [TEAR]: 'drip', [WAVE]: 'stomp' }[calc.a];
    if (what) band.noise(what);
  },
  'PopEntity': () => { if (mine(0) !== TEAR) band.noise(mine(0) === SALT ? 'sting' : 'pop'); },   // it rains tears, and the drips are enough
  'BossStruck': () => {
    band.noise('wham');
    if (mine(HP) === 1) { silent = true; band.put(null); band.noise('gong'); }   // that was the last one
  },
  'SaltTheDuck.clonk': () => band.noise('clonk'),
  // it takes him 8 frames to get his beak open, and before that the salt doesn't go in
  'SaltTheDuck.open': () => { if (mine(TIMER, calc.iy) >= 8) band.noise('squeal'); },
  'UpdateBaby.cry': () => { if (mine(TIMER) % 45 === 0) band.noise('wah'); },
  'UpdateBaby.rush': () => { if (mine(TIMER) === 0) band.noise('rev'); },

  // things
  'AddCoins': () => band.noise('coin'),
  'UpdatePurse.fits': () => band.noise('purse'),
  'TouchTiles.food': () => band.noise('munch'),
  'BreakTile': () => band.noise('crunch'),
  'BreakStack': () => band.noise('poof'),

  // everything else
  'Curtain': () => band.noise('curtain'),
  'PauseMenu': () => { band.noise('tick'); band.hush(true); },
  'UpdatePlayer': () => { band.hush(false); rolling = false; },
  'RingTick.notmany': () => band.noise('clap'),
  'RingTick.boss': () => band.noise('gong'),
  'RingTick.norecord': () => band.jingle('BOUT'),
  'PracticePole.hand': () => { const n = peek('ShowCount'); if (n > slaps) band.noise(n & 1 ? 'slap' : 'bonk'); slaps = n; },
  'ShowCredits': () => { rolling = true; },
  'LoadRoom': () => { silent = false; },
  'Dialog': () => said(TALK[calc.a]),
  'Say.letter': () => { if (calc.a) band.noise('talk', voice + [0, 2, 0, 4][calc.a & 3]); },
};

// somebody opens their mouth. a lot of what happens in this game ends in a speech box, so this is
// also the best place for most of the jingles.
const SAYS = [
  [/^WIN/, 'WIN'], [/^(LEARN|LESSON)/, 'LEARN'], [/^STAR$/, 'STAR'], [/^TABLET$/, 'TABLET'], [/^(RING_CUP|BELT)$/, 'CUP'], [/^RING_MORE$/, 'WIN'],
  [/^(RING_RECORD|CLEAN|POLE_BEST|WISH_OK|LUCK[0-5]|PITY|RING_TEA)$/, 'GOOD'],
  [/^(LOCKED|SHOP_POOR|SHOP_OUT|STATUE_POOR|BOX_POOR|LUCK[67])$/, 'nope'], [/^(SHOP|STATUE)_YES$/, 'yen'], [/^CHARM$/, 'snap'],
];
// and everybody has their own voice. these are notes, 60 is the middle one on a piano. whoever
// isn't in here is the one who tells the story.
const VOICE = [
  [/^OKAMI/, 69], [/^CAT/, 79], [/^MASTER/, 48], [/^(SHOP|STATUE)/, 57], [/^HINT/, 64], [/^RING/, 64], [/^(WISH|DONE|BOSS1|YARD3)/, 52],
  [/^(BOSS2|YARD0)/, 76], [/^(BOSS3|YARD1)/, 55], [/^(BOSS4|YARD2)/, 72],
];
function said(name) {
  voice = VOICE.find(([who]) => who.test(name))?.[1] ?? 60;
  const what = SAYS.find(([which]) => which.test(name))?.[1];
  if (what) band[what in NOISES ? 'noise' : 'jingle'](what);
}

// PLACES turned around: for every address in the game, what to do there. nearly all of them are
// empty, and that has to be quick, because this gets asked before every single instruction.
const EARS = new Array(0x10000).fill(null);
for (const name in HEAR) EARS[PLACES[name]] = HEAR[name];
function listen(m) {
  calc = m.calc;
  m.calc.trap = pc => { const f = EARS[pc]; if (f !== null) f(); return false; };
}

// once per picture: what should be playing right now? and who's paying attention? `off` means the
// game is standing still, and then so does the band.
const PLACE = {};
for (const name in SONGS) for (const room of SONGS[name].rooms) PLACE[room] = name;
function hear(m, off) {
  if (m.calc !== calc) { listen(m); band.put(null); silent = rolling = false; slaps = 0; }
  band.rest(off);
  if (off) return;
  if (!m.inGame()) { band.put(null); return; }
  const room = ROOMS[peek('Room')];
  // the last bout in the ring is against a boss, and he brings his own music.
  const song = rolling ? 'CREDITS' : room === 'RING' && peek('BossHp') ? 'BOSS' : PLACE[room];
  // after a boss it's quiet until the next room. but the credits start right there, in the baby's
  // room, so they don't have to wait.
  if (rolling || peek('PlState') !== DEAD && !silent) band.put(song ?? null);
  // when something heavy lands the whole room shakes, and not all of those have a noise of their
  // own. 6 and up is heavy.
  const shake = peek('ShakeTimer');
  if (shake > jolt && shake >= 6 && !['thud', 'ouch', 'wham', 'stomp', 'squeal'].some(n => band.ctx?.currentTime - band.last[n] < .15)) band.noise('stomp');
  jolt = shake;
}
