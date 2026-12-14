// the band. it plays music/songs.txt, and it makes every other noise as well. only the web page
// has one, a calculator has no speaker.
//
// there are no recordings in here. the browser can make simple waves by itself, and everything
// is built out of those: a wave, how quickly it starts, how quickly it dies away. it's more or
// less what a game boy does, and that fits, because that's what the game looks like.
//
// this file knows nothing about the game. what gets played when is in ears.js.
'use strict';

// ---- instruments -----------------------------------------------------------
// wave     a number is a pulse wave, and the number says how much of the time it's up. .5 sounds
//          round and hollow, .125 thin and nasal. or it's the name of one the browser has
// attack   seconds until it's at full volume
// decay    and how quickly it sinks from there down to...
// hold     ...this much of it, for as long as the note lasts
// fade     how quickly it's gone after that
// wobble   vibrato, in cents. it only starts when a note goes on for a bit, like a real flute
// bend     where it starts, in half steps. a plucked string is a bit too high for a moment
// loud     some of these are just annoying at full volume
const VOICES = {
  reed: { wave: .5, attack: .008, decay: .12, hold: .6, fade: .03, wobble: 14, loud: .15 },
  flute: { wave: 'triangle', attack: .035, decay: .2, hold: .8, fade: .06, wobble: 22, loud: .34 },
  koto: { wave: .25, attack: .003, decay: .16, hold: .08, fade: .1, bend: .15, loud: .105 },
  shami: { wave: .125, attack: .002, decay: .11, hold: .16, fade: .05, bend: .6, loud: .22 },
  bell: { wave: 'sine', attack: .002, decay: .3, hold: .1, fade: .25, ring: 3.01, loud: .22 },
  tuba: { wave: 'triangle', attack: .012, decay: .14, hold: .55, fade: .04, bend: -.5, loud: .5 },
};
// the drums. tone = a skin: from this pitch down to that one, in this many seconds. hiss = the
// rattle, through a filter at this pitch.
const DRUMS = {
  K: { tone: [150, 52, .28], hiss: [900, .03, .25], loud: .75 },   // the big one
  k: { tone: [230, 120, .13], hiss: [1600, .02, .2], loud: .42 },  // his little brother
  t: { tone: [420, 330, .06], hiss: [3200, .05, .7], loud: .25 },  // the tight one on a string
  c: { tone: [1250, 1180, .045], loud: .22 },                      // two pieces of wood
  h: { hiss: [8000, .035, 1], loud: .13 },                         // something metal
  s: { tone: [190, 140, .07], hiss: [2400, .12, 1], loud: .25 },
};
const pitch = n => 440 * 2 ** ((n - 69) / 12);
const AHEAD = .25;            // how far ahead we hand out notes, in seconds

class Band {
  // songs = what tools/music.py made. nothing can make a noise until somebody has pressed a
  // button, browsers don't allow it. so we don't even unpack the instruments before that, see wake.
  constructor(songs) {
    this.songs = {};
    for (const name in songs) this.songs[name] = this.lay(songs[name]);
    this.music = true; this.sounds = true;   // what you want to hear
    this.song = null; this.beat = 0;         // what's on, and how far we are, in ticks
    this.until = 0;                          // when the jingle that's on is over. 0 = there isn't one
    this.quiet = false;                      // play it softly, somebody's reading the menu
    this.last = {};                          // when every sound was last played
  }

  // put the parts of a song behind each other, in the order it says, and sort the notes by when
  // they start. after that playing it is just going through a list.
  lay(song) {
    const at = [];
    let size = 0;
    for (const [part, shift] of song.play) {
      const { size: len, voices } = song.parts[part];
      for (const [voice, own, notes] of voices) for (let lap = 0; lap < len; lap += own)
        for (const [when, long, what] of notes)
          (at[size + lap + when] ||= []).push([voice, long, voice === 'drums' ? what : what.map(n => n + shift)]);
      size += len;
    }
    return { ...song, at, size, tick: 60 / song.speed / 4 };
  }

  // somebody has pressed something, so now we may. it does nothing if we're awake already.
  //
  // everything goes through two faders, one for the music and one for the noises, and then
  // through a compressor, which turns it down by itself when too much happens at once.
  wake() {
    if (!this.ctx) {
      const Ctx = globalThis.AudioContext || globalThis.webkitAudioContext;
      if (!Ctx) return;
      this.plug(new Ctx({ latencyHint: 'interactive' }));
      setInterval(() => this.play(), 50);
    }
    this.rest(this.resting);
  }
  // connect everything. the tests use this with a context that writes into memory instead.
  plug(ctx) {
    this.ctx = ctx;
    const squeeze = ctx.createDynamicsCompressor(), soft = ctx.createBiquadFilter();
    squeeze.threshold.value = -16; squeeze.ratio.value = 5; squeeze.attack.value = .004; squeeze.release.value = .18;
    soft.type = 'lowpass'; soft.frequency.value = 9000;      // takes the edge off the pulse waves
    soft.connect(squeeze); squeeze.connect(ctx.destination);
    const fader = level => { const g = ctx.createGain(); g.gain.value = level; g.connect(soft); return g; };
    this.stage = fader(this.level()); this.noises = fader(1.8);
    // one second of noise for everything that hisses
    this.static = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate);
    const d = this.static.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    // a pulse wave isn't one of the browser's own, so we tell it which overtones are in there.
    this.waves = {};
    for (const { wave } of [...Object.values(VOICES), { wave: .5 }, { wave: .25 }, { wave: .125 }]) if (typeof wave === 'number' && !this.waves[wave]) {
      const a = new Float32Array(32), b = new Float32Array(32);
      for (let n = 1; n < 32; n++) a[n] = 2 / (n * Math.PI) * Math.sin(n * Math.PI * wave);
      this.waves[wave] = ctx.createPeriodicWave(a, b);
    }
  }
  // stop the clock, for when the game is paused or nobody's looking. it goes on from the same
  // spot afterwards, in the middle of a note if it has to.
  rest(yes) {
    this.resting = yes;
    if (!this.ctx) return;
    if (yes && this.ctx.state === 'running') this.ctx.suspend();
    if (!yes && this.ctx.state !== 'running') this.ctx.resume();
  }
  level() { return this.music ? (this.quiet ? .16 : .42) : 0; }
  hush(yes) {
    if (this.quiet === yes) return;
    this.quiet = yes; this.turn();
  }
  // somebody's touched a button, so set the music to where it should be now.
  turn() { this.stage?.gain.setTargetAtTime(this.level(), this.ctx.currentTime, .06); }

  // ---- music ---------------------------------------------------------------
  // put on another song. null is silence. if it's the same one it just goes on, unless you want it
  // from the top.
  put(name, again) {
    if (name === this.song && !again) return;
    this.song = name; this.beat = 0;
    if (!this.until) this.cut();               // if there's a jingle on, let it finish
  }
  // cut off whatever's already been handed out. every stretch of music has a little fader of
  // its own, so we can turn that one down without touching anything else.
  cut(how = .05) {
    if (!this.ctx) return;
    const old = this.strip, now = this.ctx.currentTime;
    this.strip = null;
    if (!old) return;
    old.gain.setTargetAtTime(0, now, how);
    setTimeout(() => old.disconnect(), 1500);
  }
  newStrip(to = this.stage, loud = 1) { const g = this.ctx.createGain(); g.gain.value = loud; g.connect(to); return g; }
  // when does this tick happen, in seconds after the first one? with swing the second half of
  // every beat comes a bit late.
  when(song, tick) {
    const s = song.swing / 100, inBeat = tick % 4;
    return (tick - inBeat + (inBeat <= 2 ? inBeat * s * 2 : 4 * s + (inBeat - 2) * 2 * (1 - s))) * song.tick;
  }
  // this gets called 20 times a second and hands out the notes for the next moment. the browser
  // plays those on time, no matter how busy we are.
  play() {
    const { ctx } = this;
    if (!ctx || ctx.state !== 'running') return;
    const now = ctx.currentTime, song = this.songs[this.song];
    if (this.until) {                          // a jingle's on. we wait
      if (now < this.until) return;
      this.until = 0; this.cut();
    }
    if (!song) return;
    if (!this.strip) {
      // (again) from the start of this bar, nobody likes to come in halfway
      this.beat -= this.beat % (song.beats * 4);
      this.strip = this.newStrip();
      this.zero = now + .06 - this.when(song, this.beat);
    }
    // if the browser was asleep for a while, don't play everything we've missed at once.
    const late = now - (this.zero + this.when(song, this.beat));
    if (late > .1) this.zero += late + .02;
    for (let t; (t = this.zero + this.when(song, this.beat)) < now + AHEAD;) {
      this.notes(song, this.beat, t, this.strip);
      if (++this.beat >= song.size) { this.beat = 0; this.zero += this.when(song, song.size); }
    }
  }
  // everything that starts at this tick.
  notes(song, tick, t, out) {
    for (const [voice, long, what] of song.at[tick] || [])
      if (voice === 'drums') this.drum(what, t, out);
      else for (const n of what) this.note(VOICES[voice], n, t, this.when(song, tick + long) - this.when(song, tick), out);
  }
  // a short tune that plays once. the music stops for it and comes back when it's done. a new
  // one throws out the old one. if you've turned off the music you still get these, they belong
  // to what's going on.
  jingle(name) {
    this.heard?.(name);
    const { ctx } = this;
    if (!ctx || !(this.music || this.sounds) || ctx.state !== 'running') return;
    this.cut(.02);
    const song = this.songs[name], t = ctx.currentTime + .03;
    this.strip = this.newStrip(...(this.music ? [this.stage, 1.8] : [this.noises, .42]));
    for (let i = 0; i < song.size; i++) this.notes(song, i, t + this.when(song, i), this.strip);
    this.until = t + this.when(song, song.size);
  }

  // ---- single notes --------------------------------------------------------
  note(v, n, t, long, out) {
    const { ctx } = this, o = ctx.createOscillator(), g = ctx.createGain(), f = pitch(n);
    if (typeof v.wave === 'number') o.setPeriodicWave(this.waves[v.wave]); else o.type = v.wave;
    o.frequency.setValueAtTime(f, t);
    if (v.bend) { o.detune.setValueAtTime(v.bend * 100, t); o.detune.setTargetAtTime(0, t, .015); }
    const end = t + Math.max(.04, long - .012), gone = end + v.fade * 6;
    g.gain.setValueAtTime(0, t);
    g.gain.linearRampToValueAtTime(v.loud, t + v.attack);
    g.gain.setTargetAtTime(v.loud * v.hold, t + v.attack, v.decay);
    g.gain.setTargetAtTime(0, end, v.fade);
    o.connect(g); g.connect(out); o.start(t); o.stop(gone);
    if (v.wobble && long > .3) {
      const w = ctx.createOscillator(), how = ctx.createGain();
      w.frequency.value = 5.5; how.gain.setValueAtTime(0, t + .18); how.gain.linearRampToValueAtTime(v.wobble, t + .4);
      w.connect(how); how.connect(o.detune); w.start(t + .18); w.stop(gone);
    }
    if (v.ring) {                              // a bell is never quite in tune with itself
      const r = ctx.createOscillator(), rg = ctx.createGain();
      r.frequency.value = f * v.ring; rg.gain.setValueAtTime(v.loud * .3, t); rg.gain.setTargetAtTime(0, t, .06);
      r.connect(rg); rg.connect(out); r.start(t); r.stop(t + .5);
    }
  }
  drum(letter, t, out) {
    const { tone, hiss, loud } = DRUMS[letter];
    if (tone) this.slide('sine', tone[0], tone[1], tone[2], loud, t, out);
    if (hiss) this.hiss(hiss[0], hiss[0], hiss[1], loud * hiss[2], t, out);
  }
  // the two things every noise is made of: a wave that goes from one pitch to another while it
  // dies away...
  slide(wave, from, to, long, loud, t = this.ctx.currentTime, out = this.noises) {
    const o = this.ctx.createOscillator(), g = this.ctx.createGain();
    if (typeof wave === 'number') o.setPeriodicWave(this.waves[wave]); else o.type = wave;
    o.frequency.setValueAtTime(from, t); o.frequency.exponentialRampToValueAtTime(to, t + long);
    g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(loud, t + .003); g.gain.exponentialRampToValueAtTime(.0008, t + long);
    o.connect(g); g.connect(out); o.start(t); o.stop(t + long + .01);
  }
  // ...and a hiss that does the same.
  hiss(from, to, long, loud, t = this.ctx.currentTime, out = this.noises) {
    const s = this.ctx.createBufferSource(), f = this.ctx.createBiquadFilter(), g = this.ctx.createGain();
    s.buffer = this.static; s.loop = true;
    f.type = 'bandpass'; f.Q.value = .8; f.frequency.setValueAtTime(from, t); f.frequency.exponentialRampToValueAtTime(to, t + long);
    g.gain.setValueAtTime(loud, t); g.gain.exponentialRampToValueAtTime(.0008, t + long);
    s.connect(f); f.connect(g); g.connect(out); s.start(t, Math.random() * .9); s.stop(t + long + .01);
  }

  // ---- noises --------------------------------------------------------------
  // make one of the noises from NOISES. when a whole wall of bales goes at once we only want to
  // hear it once, so the same one has to wait a moment before it can play again.
  noise(name, x) {
    this.heard?.(name, x);
    if (!this.ctx || !this.sounds || this.ctx.state !== 'running') return;
    const now = this.ctx.currentTime, [wait, make] = NOISES[name];
    if (now - (this.last[name] ?? -9) < wait) return;
    this.last[name] = now;
    make(this, now, x);
  }
}

// the first number is how long it has to wait, in seconds. b is the band and t is now. some of
// them get an x from ears.js, and what that is depends on the noise.
const NOISES = {
  jump: [.05, (b, t) => b.slide(.25, 230, 520, .13, .2, t)],
  hop: [.05, (b, t) => { b.slide('sine', 500, 1300, .12, .3, t); b.slide('sine', 900, 1900, .09, .18, t + .07); }],
  charge: [.05, (b, t) => { b.hiss(500, 2600, .26, .4, t); b.slide('triangle', 110, 190, .2, .35, t); }],
  flop: [.05, (b, t) => b.slide('triangle', 900, 260, .28, .22, t)],
  thud: [.05, (b, t) => { b.slide('sine', 130, 34, .42, .6, t); b.hiss(500, 160, .2, .4, t); }],
  stomp: [.08, (b, t) => { b.slide('sine', 100, 36, .3, .4, t); b.hiss(350, 140, .14, .25, t); }],
  drum: [.05, (b, t) => { b.slide('sine', 210, 70, .35, .5, t); b.slide(.5, 180, 620, .2, .1, t + .02); }],
  boing: [.05, (b, t) => { b.slide('triangle', 260, 560, .09, .3, t); b.slide('triangle', 520, 330, .12, .22, t + .08); }],
  bonk: [.08, (b, t) => { b.slide('triangle', 320, 120, .1, .5, t); b.slide(.125, 640, 300, .06, .12, t); }],
  slap: [.05, (b, t) => { b.hiss(1700, 900, .07, 1, t); b.slide('sine', 260, 110, .1, .5, t); }],
  // somebody goes flying. x = which one it is since his last charge, and every one of them is a
  // note higher than the one before, so a long row of them sounds like you've won something.
  fly: [.02, (b, t, x) => {
    const n = [60, 62, 64, 67, 69, 72, 74, 76, 79, 81, 84][Math.min(x, 11) - 1] ?? 60;
    b.slide(.25, pitch(n), pitch(n + 12), .2, .2, t); b.slide(.25, pitch(n + 7), pitch(n + 19), .16, .09, t + .05); b.hiss(1200, 500, .08, .5, t);
  }],
  coin: [.04, (b, t) => { b.slide(.5, pitch(83), pitch(83), .05, .09, t); b.slide(.5, pitch(88), pitch(88), .2, .1, t + .05); }],
  purse: [.1, (b, t) => [83, 86, 88, 90, 95].forEach((n, i) => b.slide(.5, pitch(n), pitch(n), .12, .1, t + i * .05))],
  munch: [.1, (b, t) => [0, .1, .2].forEach((d, i) => { b.hiss(900 + i * 250, 500, .06, .7, t + d); b.slide('triangle', 200 + i * 70, 150 + i * 90, .06, .25, t + d); })],
  crunch: [.06, (b, t) => { b.hiss(2200, 500, .2, .7, t); b.slide('triangle', 160, 60, .12, .4, t); }],
  poof: [.2, (b, t) => { b.hiss(700, 5000, .45, .35, t); [76, 81, 88].forEach((n, i) => b.slide('sine', pitch(n), pitch(n), .3, .14, t + i * .06)); }],
  salt: [.05, (b, t) => b.hiss(3500, 7000, .18, .6, t)],
  sting: [.05, (b, t) => { b.hiss(6000, 3000, .12, .35, t); b.slide(.25, 1100, 700, .08, .08, t); }],
  toss: [.05, (b, t) => b.slide('triangle', 420, 760, .12, .24, t)],
  blub: [.05, (b, t) => b.slide('sine', 280, 720, .13, .3, t)],
  drip: [.05, (b, t) => b.slide('sine', 1500, 900, .07, .1, t)],
  pop: [.04, (b, t) => b.slide('sine', 900, 1800, .07, .24, t)],
  clonk: [.1, (b, t) => { b.slide('sine', 880, 820, .16, .35, t); b.slide('sine', 1340, 1290, .1, .2, t); }],
  // all the air goes out of a very large rubber duck.
  squeal: [.3, (b, t) => { b.slide(.25, 1500, 330, .7, .16, t); b.slide(.125, 1560, 300, .7, .1, t); b.hiss(4000, 900, .6, .2, t); }],
  wah: [.4, (b, t) => [0, .42].forEach(d => { b.slide(.5, 470, 620, .14, .13, t + d); b.slide(.5, 620, 330, .3, .13, t + d + .12); })],
  rev: [.3, (b, t) => [0, .12, .24].forEach((d, i) => b.slide(.5, 90 + i * 25, 130 + i * 30, .1, .16, t + d))],
  ouch: [.1, (b, t) => { b.slide(.5, 440, 150, .2, .2, t); b.hiss(1400, 400, .12, .5, t); }],
  wham: [.1, (b, t) => { b.slide('sine', 190, 40, .4, .6, t); b.hiss(2600, 400, .22, .6, t); b.slide(.25, 700, 180, .18, .14, t); }],
  gong: [.5, (b, t) => [110, 163, 221, 297, 452].forEach((f, i) => b.slide('sine', f, f * .985, 2.4 - i * .35, .2 / (1 + i * .5), t))],
  // the two wooden clappers they have in a theater when the curtain moves. faster and faster.
  curtain: [.3, (b, t) => [0, .13, .23, .3, .35, .39].forEach((d, i) => b.slide('triangle', 1300, 1150, .05, .12 + i * .03, t + d))],
  clap: [.3, (b, t) => [0, .2].forEach(d => { b.slide('triangle', 1250, 1120, .07, .4, t + d); b.hiss(3000, 2000, .03, .4, t + d); })],
  tick: [.05, (b, t) => b.slide('triangle', 900, 900, .04, .22, t)],
  nope: [.2, (b, t) => [0, .13].forEach((d, i) => b.slide(.5, 190 - i * 35, 180 - i * 35, .12, .15, t + d))],
  yen: [.2, (b, t) => { b.hiss(5000, 3000, .05, .5, t); [84, 88, 91, 96].forEach((n, i) => b.slide(.5, pitch(n), pitch(n), .14, .09, t + .06 + i * .06)); }],
  snap: [.2, (b, t) => { b.hiss(4500, 1500, .07, 1, t); [72, 76, 79, 84, 88].forEach((n, i) => b.slide('sine', pitch(n), pitch(n), .35, .22, t + .12 + i * .07)); }],
  // one letter of somebody talking. x = how high their voice is.
  talk: [.045, (b, t, x) => b.slide(.25, pitch(x), pitch(x) * .94, .045, .1, t)],
};
