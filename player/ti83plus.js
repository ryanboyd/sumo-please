// a TI-83+ in javascript. it's enough of one to start the real operating system and
// run our game.
//
// we wrote it so we can test the game, and so there's something to play it on. it's not
// trying to be the best emulator in the world. there's no link port and no sound (the
// calculator doesn't have any either), and a few things only do what we needed.
//
// what is taken seriously is timing. the game is built around how many clock cycles things
// take, so every instruction here counts its cycles, and the screen notices when
// somebody's going too fast for it.
//
// there are three parts: Lcd is the screen, Calculator is everything else, and at the
// bottom there's installApp, which puts an app into a ROM.
'use strict';

const CPU_HZ = 6000000;
// how many times a second the timer goes off. programs can pick one of these four.
const TIMER_HZ = [560, 248, 170, 118]; // selected by port 4 bits 1-2

// the keypad is a grid, and this is where every key sits: [group, bit]. the ON key isn't
// in here because it has its own wire.
const KEYS = {
  down: [0, 0], left: [0, 1], right: [0, 2], up: [0, 3],
  enter: [1, 0], plus: [1, 1], minus: [1, 2], mul: [1, 3], div: [1, 4], pow: [1, 5], clear: [1, 6],
  neg: [2, 0], n3: [2, 1], n6: [2, 2], n9: [2, 3], rpar: [2, 4], tan: [2, 5], vars: [2, 6],
  dot: [3, 0], n2: [3, 1], n5: [3, 2], n8: [3, 3], lpar: [3, 4], cos: [3, 5], prgm: [3, 6], stat: [3, 7],
  n0: [4, 0], n1: [4, 1], n4: [4, 2], n7: [4, 3], comma: [4, 4], sin: [4, 5], apps: [4, 6], xt: [4, 7],
  sto: [5, 1], ln: [5, 2], log: [5, 3], sq: [5, 4], inv: [5, 5], math: [5, 6], alpha: [5, 7],
  graph: [6, 0], trace: [6, 1], zoom: [6, 2], window: [6, 3], yequ: [6, 4], second: [6, 5], mode: [6, 6], del: [6, 7],
};

// the screen. a little computer of its own, with its own memory. you tell it a row and a
// column, and then send it bytes, and it moves on to the next spot by itself after every
// one.
const LCD_WAIT = 60;  // clock cycles it needs after every byte
class Lcd {
  // wide = 8 pixels per byte (there's also a mode with 6, which the OS uses for its text).
  // mode is which way to move after a byte. z is the row that shows at the top. tooFast
  // counts bytes that came too soon, and the game wants that to stay at 0.
  constructor() {
    this.ram = new Uint8Array(64 * 16);
    this.on = false; this.wide = true; this.mode = 5;
    this.row = 0; this.col = 0; this.z = 0; this.contrast = 32; this.latch = 0;
    this.writes = 0; this.tooFast = 0; this.lastAccess = -1e9;
  }
  // move to the next spot: up, down, left or right, depending on the mode.
  step() {
    const cols = this.wide ? 15 : 19;
    if (this.mode === 4) this.row = (this.row - 1) & 63;
    else if (this.mode === 5) this.row = (this.row + 1) & 63;
    else if (this.mode === 6) this.col = this.col === 0 ? cols - 1 : (this.col - 1) & 31;
    else this.col = this.col === cols - 1 ? 0 : (this.col + 1) & 31;
  }
  // the real one needs a moment between two bytes, about 60 clock cycles, and if you don't
  // wait, it ignores you. so do we, and we count it.
  //
  // we used to only count, and with 52 instead of 60. the game had one spot with 55, so in here
  // it looked perfect, and in wabbitemu the whole picture was slanted. being nice doesn't help
  // anybody in an emulator.
  ready(now) {
    if (now - this.lastAccess < LCD_WAIT) { this.tooFast++; return false; }
    this.lastAccess = now;
    return true;
  }
  // one byte tells it what to do, and the range it's in says which command it is.
  command(v, now) {
    if (!this.ready(now)) return;
    if (v === 2 || v === 3) this.on = v === 3;
    else if (v < 2) this.wide = v === 1;
    else if (v >= 4 && v < 8) this.mode = v;
    else if (v >= 0x20 && v < 0x40) this.col = v & 31;
    else if (v >= 0x40 && v < 0x80) this.z = v & 63;
    else if (v >= 0x80 && v < 0xC0) this.row = v & 63;
    else if (v >= 0xC0) this.contrast = v & 63;
  }
  // what the screen says if you ask it how it's doing. the top bit means "hang on, still busy".
  status(now) { return (now - this.lastAccess < LCD_WAIT ? 0x80 : 0) | (this.wide ? 0x40 : 0) | (this.on ? 0x20 : 0) | (this.mode & 3); }
  // the byte at the current spot. in the 6 pixel mode that can be spread over two bytes, so
  // we glue two together and cut out the part we need.
  peek() {
    if (this.wide) return this.ram[this.row * 16 + (this.col & 15)];
    const bit = this.col * 6, i = bit >> 3, r = this.row * 16;
    const pair = (this.ram[r + i] << 8) | this.ram[r + ((i + 1) & 15)];
    return (pair >> (10 - (bit & 7))) & 63;
  }
  // reading is weird on this thing. you always get the byte from the read before, so
  // programs read once for nothing.
  read(now) { if (!this.ready(now)) return this.latch; const v = this.latch; this.latch = this.peek(); this.step(); return v; }
  // put a byte on the screen, and count it, so whoever's watching knows when a picture is
  // complete.
  write(v, now) {
    if (!this.ready(now)) return;
    this.writes++;
    const r = this.row * 16;
    if (this.wide) this.ram[r + (this.col & 15)] = v;
    else {
      const bit = this.col * 6, i = bit >> 3, sh = 10 - (bit & 7), j = r + ((i + 1) & 15);
      let pair = (this.ram[r + i] << 8) | this.ram[j];
      pair = (pair & ~(63 << sh)) | ((v & 63) << sh);
      this.ram[r + i] = pair >> 8; this.ram[j] = pair & 255;
    }
    this.step();
  }
}

// everything that isn't the screen: the processor, the memory, the keys and the timers.
class Calculator {
  // rom is a full copy of the calculator's flash, all 512 KB of it (or 2 MB for the bigger
  // ones).
  constructor(rom) {
    this.flash = new Uint8Array(rom);
    this.ram = new Uint8Array(0x8000);
    this.pages = this.flash.length >> 14;
    this.reset();
  }

  // like pulling the batteries out.
  reset() {
    this.a = this.f = this.b = this.c = this.d = this.e = this.h = this.l = 0;
    this.af2 = this.bc2 = this.de2 = this.hl2 = 0;  // the spare set of registers, for exx and ex af,af'
    this.ix = this.iy = 0; this.sp = 0xFFFF; this.pc = 0; this.i = this.r = 0;
    this.iff = 0; this.im = 1; this.halted = false; this.eiDelay = false;  // iff = are interrupts on? im = which kind
    this.cycles = 0;  // clock cycles since we started. all our timing comes from this
    this.lcd = new Lcd();
    this.keys = new Uint8Array(8); this.keyMask = 0xFF; this.onKey = false;
    this.intMask = 0; this.intPending = 0; this.speed = 3;  // which interrupts are allowed, and which are waiting
    this.nextTimer = CPU_HZ / 118; this.timerPhase = 0;
    this.unlocked = false; this.flashState = 0; this.flashToggle = 0;  // whether flash can be written to, for the archive
    this.bankA = 0; this.bankB = 0; this.altMap = false;
    this.map();
    this.illegalExec = 0;  // how often code ran where the real thing wouldn't allow it
  }

  // the z80 can only see 64 KB, but there's a lot more than that in here. so its address
  // space is cut into four windows of 16 KB, and you choose what's behind them. the first
  // one always shows the start of flash, the rest can be switched around with ports 6 and 7.
  // bit 6 of the number means RAM, otherwise it's a page of flash.
  //
  // there's a second way to arrange things (altMap), which the OS uses for a moment when it
  // starts. without it, it never gets anywhere.
  map() {
    const sel = (v, slot) => {
      if (v & 0x40) { this.src[slot] = this.ram; this.off[slot] = (v & 1) << 14; this.isFlash[slot] = false; }
      else { this.src[slot] = this.flash; this.off[slot] = (v & (this.pages - 1)) << 14; this.isFlash[slot] = true; }
    };
    this.src = this.src || [null, null, null, null];
    this.off = this.off || [0, 0, 0, 0];
    this.isFlash = this.isFlash || [true, true, true, false];
    sel(0, 0);
    if (this.altMap) { sel(this.bankA & 0x7E, 1); sel(this.bankA | 1, 2); sel(this.bankB, 3); }
    else { sel(this.bankA, 1); sel(this.bankB, 2); sel(0x40, 3); }
  }

  // read a byte. find the window it's in, then look behind it. (nothing sets flashState to
  // 99 at the moment, so the part where flash says how it's doing never runs. the OS gets
  // along fine without it.)
  rd(a) {
    const s = a >> 14;
    if (this.flashState === 99 && this.isFlash[s]) return this.flashStatus();
    return this.src[s][this.off[s] + (a & 0x3FFF)];
  }
  // write a byte. in RAM it just goes in. flash doesn't work like that, see below.
  wr(a, v) {
    const s = a >> 14, p = this.off[s] + (a & 0x3FFF);
    if (!this.isFlash[s]) this.src[s][p] = v;
    else if (this.unlocked) this.flashWrite(p, v);
  }
  rd16(a) { return this.rd(a) | (this.rd((a + 1) & 0xFFFF) << 8); }
  wr16(a, v) { this.wr(a, v & 255); this.wr((a + 1) & 0xFFFF, v >> 8); }

  // flash can't simply be written to, so nobody ruins it by accident. you have to send it a
  // secret knock first: certain bytes to certain addresses, in the right order. flashState
  // counts how much of the knock we've heard. AA, 55, A0 and then a byte writes that byte,
  // and AA, 55, 80, AA, 55, 30 wipes a whole block.
  //
  // writing can only turn 1s into 0s, that's why it's &=. wiping makes everything 1 again.
  flashWrite(p, v) {
    const lo = p & 0xFFF;
    if (v === 0xF0 && this.flashState !== 3) { this.flashState = 0; return; }
    switch (this.flashState) {
      case 0: this.flashState = (lo === 0xAAA && v === 0xAA) ? 1 : 0; break;
      case 1: this.flashState = (lo === 0x555 && v === 0x55) ? 2 : 0; break;
      case 2: this.flashState = v === 0xA0 ? 3 : v === 0x80 ? 4 : 0; break;
      case 3: this.flash[p] &= v; this.flashState = 0; break;
      case 4: this.flashState = v === 0xAA ? 5 : 0; break;
      case 5: this.flashState = v === 0x55 ? 6 : 0; break;
      case 6:
        if (v === 0x30) {
          const n = this.flash.length;
          let base = p & ~0xFFFF, size = 0x10000;
          if (base === n - 0x10000) { // the top 64 KB is split 32/8/8/16
            const o = p & 0xFFFF;
            if (o < 0x8000) size = 0x8000;
            else if (o < 0xA000) { base += 0x8000; size = 0x2000; }
            else if (o < 0xC000) { base += 0xA000; size = 0x2000; }
            else { base += 0xC000; size = 0x4000; }
          }
          this.flash.fill(0xFF, base, base + size);
        }
        this.flashState = 0; break;
      default: this.flashState = 0;
    }
  }
  // see rd.
  flashStatus() { return 0x80; }

  // a program reads from a port. the numbers are the same as in src/constants.asm, plus a
  // few only the OS needs.
  in(port) {
    switch (port) {
      case 0x00: return 0x03;
      case 0x01: {
        let v = 0xFF;
        for (let g = 0; g < 7; g++) if (!(this.keyMask >> g & 1)) v &= ~this.keys[g];
        return v & 0xFF;
      }
      case 0x02: return 0x01 | 0x02 | (this.unlocked ? 4 : 0);
      case 0x03: return this.intMask;
      case 0x04: return (this.intPending & 7) | (this.onKey ? 0 : 8);
      case 0x05: return 0;
      case 0x06: return this.bankA;
      case 0x07: return this.bankB;
      case 0x10: case 0x12: return this.lcd.status(this.cycles);
      case 0x11: case 0x13: return this.lcd.read(this.cycles);
      default: return 0xFF;
    }
  }
  // a program writes to a port.
  out(port, v) {
    switch (port) {
      case 0x01: this.keyMask = v; break;
      case 0x03: this.intMask = v; this.intPending &= v; break;
      case 0x04: this.speed = v >> 1 & 3; this.altMap = !!(v & 1); this.map(); break;
      case 0x06: this.bankA = v & 0x7F; this.map(); break;
      case 0x07: this.bankB = v & 0x7F; this.map(); break;
      case 0x10: case 0x12: this.lcd.command(v, this.cycles); break;
      case 0x11: case 0x13: this.lcd.write(v, this.cycles); break;
      case 0x14: this.unlocked = !!(v & 1); break;
    }
  }

  // press a key or let go of it.
  setKey(name, down) {
    if (name === 'on') {
      if (down && !this.onKey && (this.intMask & 1)) this.intPending |= 1;
      this.onKey = down; return;
    }
    const k = KEYS[name];
    if (!k) return;
    if (down) this.keys[k[0]] |= 1 << k[1]; else this.keys[k[0]] &= ~(1 << k[1]);
  }

  // let the calculator run for a number of clock cycles. look whether the timer's due, deal
  // with an interrupt if there's one waiting, then do one instruction, and again.
  //
  // when the processor is sleeping (halt), we skip right ahead to the next timer tick.
  // that's what makes this so much faster than the real one when we run tests. `trap` is for
  // the tests too: if there's one, it gets to look at every address before we run it. `os` is
  // who answers when there's no ROM, see standin.js.
  run(tstates) {
    const end = this.cycles + tstates;
    while (this.cycles < end) {
      if (this.cycles >= this.nextTimer) {
        this.nextTimer += CPU_HZ / TIMER_HZ[this.speed];
        this.intPending |= this.intMask & 2;
        if (this.timerPhase ^= 1) this.intPending |= this.intMask & 4;
      }
      if (this.intPending && this.iff && !this.eiDelay) this.interrupt();
      this.eiDelay = false;
      if (this.halted) {
        this.cycles = Math.max(this.cycles + 4, Math.min(end, Math.ceil(this.nextTimer)));
        continue;
      }
      if (this.trap && this.trap(this.pc)) continue;
      if (this.os && this.pc < 0x40 && this.os(this)) continue;
      this.step();
    }
  }

  // drop everything and go to the interrupt routine. in mode 1 that's always address 38h. in
  // mode 2 it comes from a table, and the bus usually reads as FF.
  interrupt() {
    this.halted = false; this.iff = 0;
    this.push(this.pc);
    if (this.im === 2) { this.pc = this.rd16((this.i << 8) | 0xFF); this.cycles += 19; }
    else { this.pc = 0x38; this.cycles += 13; }
  }

  // the stack, and fetching the next byte or two of the program.
  push(v) { this.sp = (this.sp - 2) & 0xFFFF; this.wr16(this.sp, v); }
  pop() { const v = this.rd16(this.sp); this.sp = (this.sp + 2) & 0xFFFF; return v; }
  next() { const v = this.rd(this.pc); this.pc = (this.pc + 1) & 0xFFFF; return v; }
  next16() { const v = this.rd16(this.pc); this.pc = (this.pc + 2) & 0xFFFF; return v; }

  // the registers are single bytes, but most of the time you want two of them together.
  get hl() { return this.h << 8 | this.l; } set hl(v) { this.h = v >> 8 & 255; this.l = v & 255; }
  get bc() { return this.b << 8 | this.c; } set bc(v) { this.b = v >> 8 & 255; this.c = v & 255; }
  get de() { return this.d << 8 | this.e; } set de(v) { this.d = v >> 8 & 255; this.e = v & 255; }
  get af() { return this.a << 8 | this.f; } set af(v) { this.a = v >> 8 & 255; this.f = v & 255; }

  // hl, ix or iy, depending on whether there was a prefix: 0, 1 or 2.
  idx(x) { return x === 0 ? this.hl : x === 1 ? this.ix : this.iy; }
  setIdx(x, v) { v &= 0xFFFF; if (x === 0) this.hl = v; else if (x === 1) this.ix = v; else this.iy = v; }
  // the 8 bit registers by number, the way opcodes have them. with a DD or FD in front, h
  // and l turn into the halves of ix or iy. 6 is missing because that's (hl), and that's
  // memory, not a register.
  get8(n, x) {
    switch (n) {
      case 0: return this.b; case 1: return this.c; case 2: return this.d; case 3: return this.e;
      case 4: return x ? this.idx(x) >> 8 : this.h;
      case 5: return x ? this.idx(x) & 255 : this.l;
      case 7: return this.a;
    }
  }
  set8(n, v, x) {
    switch (n) {
      case 0: this.b = v; break; case 1: this.c = v; break; case 2: this.d = v; break; case 3: this.e = v; break;
      case 4: if (x) this.setIdx(x, v << 8 | this.idx(x) & 255); else this.h = v; break;
      case 5: if (x) this.setIdx(x, this.idx(x) & 0xFF00 | v); else this.l = v; break;
      case 7: this.a = v; break;
    }
  }
  // the 16 bit ones by number.
  rp(p, x) { return p === 0 ? this.bc : p === 1 ? this.de : p === 2 ? this.idx(x) : this.sp; }
  setRp(p, v, x) {
    v &= 0xFFFF;
    if (p === 0) this.bc = v; else if (p === 1) this.de = v; else if (p === 2) this.setIdx(x, v); else this.sp = v;
  }
  // conditions, as in `jp nz`. each one looks at a single flag.
  cond(y) {
    const f = this.f;
    switch (y) {
      case 0: return !(f & 64); case 1: return !!(f & 64); case 2: return !(f & 1); case 3: return !!(f & 1);
      case 4: return !(f & 4); case 5: return !!(f & 4); case 6: return !(f & 128); default: return !!(f & 128);
    }
  }
  // the address an instruction means when it says (hl) or (ix+5).
  mem(x) { // effective address of (hl) or (ix+d)
    if (!x) return this.hl;
    const d = this.next(); this.cycles += 8;
    return (this.idx(x) + (d < 128 ? d : d - 256)) & 0xFFFF;
  }

  // math on a: add, adc, sub, sbc, and, xor, or, cp. the results are the easy part. most of
  // this is working out the flags, and if you get one of those wrong, everything seems fine
  // until a screen full of math comes out slightly off.
  //
  // SZ and SZP are tables from the very bottom, with the flags every result would set.
  alu(op, v) {
    const a = this.a; let r;
    switch (op) {
      case 0: case 1: {
        const c = op === 1 ? this.f & 1 : 0; r = a + v + c; const q = r & 255;
        this.f = SZ[q] | (r > 255 ? 1 : 0) | ((a ^ v ^ q) & 16) | (((a ^ q) & (v ^ q) & 128) >> 5);
        this.a = q; return;
      }
      case 2: case 3: case 7: {
        const c = op === 3 ? this.f & 1 : 0; r = a - v - c; const q = r & 255;
        this.f = SZ[q] | 2 | (r < 0 ? 1 : 0) | ((a ^ v ^ q) & 16) | (((a ^ v) & (a ^ q) & 128) >> 5);
        if (op !== 7) this.a = q; return;
      }
      case 4: this.a = a & v; this.f = SZP[this.a] | 16; return;
      case 5: this.a = a ^ v; this.f = SZP[this.a]; return;
      case 6: this.a = a | v; this.f = SZP[this.a]; return;
    }
  }
  // inc and dec leave the carry alone, so they can't go through alu.
  inc8(v) { const r = (v + 1) & 255; this.f = this.f & 1 | SZ[r] | ((r & 15) === 0 ? 16 : 0) | (r === 128 ? 4 : 0); return r; }
  dec8(v) { const r = (v - 1) & 255; this.f = this.f & 1 | 2 | SZ[r] | ((r & 15) === 15 ? 16 : 0) | (r === 127 ? 4 : 0); return r; }
  // the eight ways to shift or rotate a byte.
  rot(op, v) {
    let r, c;
    switch (op) {
      case 0: c = v >> 7; r = v << 1 | c; break;
      case 1: c = v & 1; r = v >> 1 | c << 7; break;
      case 2: c = v >> 7; r = v << 1 | this.f & 1; break;
      case 3: c = v & 1; r = v >> 1 | (this.f & 1) << 7; break;
      case 4: c = v >> 7; r = v << 1; break;
      case 5: c = v & 1; r = v >> 1 | v & 128; break;
      case 6: c = v >> 7; r = v << 1 | 1; break;
      default: c = v & 1; r = v >> 1;
    }
    r &= 255; this.f = SZP[r] | c; return r;
  }

  // one instruction! we get the opcode, and cut it into pieces: the top two bits, then y
  // (three bits) and z (three bits). the z80's instructions follow a pattern, and if you go
  // along with it, you don't have to write 256 of them one by one.
  //
  // DD and FD aren't instructions, they mean "use ix (or iy) and not hl for the next one".
  // CB and ED start two more sets.
  step() {
    if (this.pc >= 0xC000) this.illegalExec++; // real hardware resets here
    let op = this.next(), x = 0;
    while (op === 0xDD || op === 0xFD) { x = op === 0xDD ? 1 : 2; this.cycles += 4; op = this.next(); }
    if (op === 0xCB) return this.stepCB(x);
    if (op === 0xED) return this.stepED();
    const y = op >> 3 & 7, z = op & 7;
    switch (op >> 6) {
      case 1:
        if (op === 0x76) { this.halted = true; this.cycles += 4; return; }
        if (z === 6) { this.cycles += 7; this.set8(y, this.rd(this.mem(x)), 0); return; }
        if (y === 6) { this.cycles += 7; const v = this.get8(z, 0); this.wr(this.mem(x), v); return; }
        this.cycles += 4; this.set8(y, this.get8(z, x), x); return;
      case 2:
        if (z === 6) { this.cycles += 7; this.alu(y, this.rd(this.mem(x))); return; }
        this.cycles += 4; this.alu(y, this.get8(z, x)); return;
      case 0: return this.step0(op, y, z, x);
      default: return this.step3(op, y, z, x);
    }
  }

  // opcodes 00 to 3F: short jumps, loading numbers, inc, dec and a few odd ones.
  step0(op, y, z, x) {
    const p = y >> 1, q = y & 1;
    switch (z) {
      case 0:
        if (y === 0) { this.cycles += 4; return; }
        if (y === 1) { const t = this.af; this.af = this.af2; this.af2 = t; this.cycles += 4; return; }
        {
          const d = this.next(), to = (this.pc + (d < 128 ? d : d - 256)) & 0xFFFF;
          if (y === 2) { this.b = (this.b - 1) & 255; this.cycles += 8; if (this.b) { this.pc = to; this.cycles += 5; } return; }
          this.cycles += 7;
          if (y === 3 || this.cond(y - 4)) { this.pc = to; this.cycles += 5; }
          return;
        }
      case 1:
        if (!q) { this.cycles += 10; this.setRp(p, this.next16(), x); return; }
        {
          this.cycles += 11; const a = this.idx(x), b = this.rp(p, x), r = a + b;
          this.f = this.f & 0xC4 | (r > 0xFFFF ? 1 : 0) | (((a ^ b ^ r) >> 8) & 16); this.setIdx(x, r); return;
        }
      case 2:
        switch (y) {
          case 0: this.wr(this.bc, this.a); this.cycles += 7; return;
          case 1: this.a = this.rd(this.bc); this.cycles += 7; return;
          case 2: this.wr(this.de, this.a); this.cycles += 7; return;
          case 3: this.a = this.rd(this.de); this.cycles += 7; return;
          case 4: this.wr16(this.next16(), this.idx(x)); this.cycles += 16; return;
          case 5: this.setIdx(x, this.rd16(this.next16())); this.cycles += 16; return;
          case 6: this.wr(this.next16(), this.a); this.cycles += 13; return;
          default: this.a = this.rd(this.next16()); this.cycles += 13; return;
        }
      case 3: this.cycles += 6; this.setRp(p, this.rp(p, x) + (q ? -1 : 1), x); return;
      case 4: case 5: {
        if (y === 6) {
          const a = this.mem(x), v = this.rd(a); this.cycles += 11;
          this.wr(a, z === 4 ? this.inc8(v) : this.dec8(v)); return;
        }
        this.cycles += 4; const v = this.get8(y, x); this.set8(y, z === 4 ? this.inc8(v) : this.dec8(v), x); return;
      }
      case 6:
        if (y === 6) { const a = this.mem(x); this.wr(a, this.next()); this.cycles += x ? 7 : 10; return; }
        this.cycles += 7; this.set8(y, this.next(), x); return;
      default: {
        this.cycles += 4; const a = this.a, keep = this.f & 0xC4;
        switch (y) {
          case 0: this.a = (a << 1 | a >> 7) & 255; this.f = keep | a >> 7; return;
          case 1: this.a = a >> 1 | (a & 1) << 7; this.f = keep | a & 1; return;
          case 2: this.a = (a << 1 | this.f & 1) & 255; this.f = keep | a >> 7; return;
          case 3: this.a = a >> 1 | (this.f & 1) << 7; this.f = keep | a & 1; return;
          case 4: {
            let adj = 0, c = this.f & 1; const n = this.f & 2, hf = this.f & 16;
            if (hf || (a & 15) > 9) adj = 6;
            if (c || a > 0x99) { adj |= 0x60; c = 1; }
            const r = (n ? a - adj : a + adj) & 255;
            this.f = SZP[r] | n | c | ((a ^ r) & 16); this.a = r; return;
          }
          case 5: this.a = a ^ 255; this.f |= 18; return;
          case 6: this.f = keep | 1; return;
          default: this.f = keep | (this.f & 1 ? 16 : 1); return;
        }
      }
    }
  }

  // opcodes C0 to FF: jumps, calls, the stack and ports.
  step3(op, y, z, x) {
    const p = y >> 1, q = y & 1;
    switch (z) {
      case 0: this.cycles += 5; if (this.cond(y)) { this.pc = this.pop(); this.cycles += 6; } return;
      case 1:
        if (!q) {
          const v = this.pop(); this.cycles += 10;
          if (p === 0) this.bc = v; else if (p === 1) this.de = v; else if (p === 2) this.setIdx(x, v); else this.af = v;
          return;
        }
        if (p === 0) { this.pc = this.pop(); this.cycles += 10; return; }
        if (p === 1) {
          let t = this.bc; this.bc = this.bc2; this.bc2 = t; t = this.de; this.de = this.de2; this.de2 = t;
          t = this.hl; this.hl = this.hl2; this.hl2 = t; this.cycles += 4; return;
        }
        if (p === 2) { this.pc = this.idx(x); this.cycles += 4; return; }
        this.sp = this.idx(x); this.cycles += 6; return;
      case 2: { const t = this.next16(); this.cycles += 10; if (this.cond(y)) this.pc = t; return; }
      case 3:
        switch (y) {
          case 0: this.pc = this.next16(); this.cycles += 10; return;
          case 2: this.cycles += 11; this.out(this.next(), this.a); return;
          case 3: this.cycles += 11; this.a = this.in(this.next()); return;
          case 4: { const t = this.rd16(this.sp); this.wr16(this.sp, this.idx(x)); this.setIdx(x, t); this.cycles += 19; return; }
          case 5: { const t = this.de; this.de = this.hl; this.hl = t; this.cycles += 4; return; }
          case 6: this.iff = 0; this.cycles += 4; return;
          case 7: this.iff = 1; this.eiDelay = true; this.cycles += 4; return;
        }
        return;
      case 4: { const t = this.next16(); this.cycles += 10; if (this.cond(y)) { this.push(this.pc); this.pc = t; this.cycles += 7; } return; }
      case 5:
        if (!q) { this.cycles += 11; this.push(p === 0 ? this.bc : p === 1 ? this.de : p === 2 ? this.idx(x) : this.af); return; }
        { const t = this.next16(); this.push(this.pc); this.pc = t; this.cycles += 17; return; }
      case 6: this.cycles += 7; this.alu(y, this.next()); return;
      default: this.cycles += 11; this.push(this.pc); this.pc = y << 3; return;
    }
  }

  // the CB ones: shifts, rotates and single bits. (ix+5) comes out different here, since the
  // number is in front of the opcode and not behind it.
  stepCB(x) {
    let a = 0, v;
    if (x) { a = this.mem(x); this.cycles += 4; }
    const op = this.next(), y = op >> 3 & 7, z = op & 7, g = op >> 6, isMem = x || z === 6;
    if (!x && isMem) a = this.hl;
    v = isMem ? this.rd(a) : this.get8(z, 0);
    this.cycles += isMem ? (g === 1 ? 12 : 15) - (x ? 4 : 0) : 8;
    if (g === 1) { const t = v & 1 << y; this.f = this.f & 1 | 16 | (t ? t & 128 : 68); return; }
    const r = g === 0 ? this.rot(y, v) : g === 2 ? v & ~(1 << y) : v | 1 << y;
    if (isMem) this.wr(a, r);
    if (!isMem || (x && z !== 6)) this.set8(z, r, 0);
  }

  // the ED ones: 16 bit math, the block copies like ldir, and everything else that didn't
  // fit.
  //
  // ldir is really `ldi` and then "do that again". it goes back to itself until bc is 0, so
  // an interrupt can come in the middle.
  stepED() {
    const op = this.next(), y = op >> 3 & 7, z = op & 7, p = y >> 1, q = y & 1;
    if (op >> 6 === 1) {
      switch (z) {
        case 0: { const v = this.in(this.c); this.f = this.f & 1 | SZP[v]; if (y !== 6) this.set8(y, v, 0); this.cycles += 12; return; }
        case 1: this.out(this.c, y === 6 ? 0 : this.get8(y, 0)); this.cycles += 12; return;
        case 2: {
          const a = this.hl, b = this.rp(p, 0), c = this.f & 1, r = q ? a + b + c : a - b - c, t = r & 0xFFFF;
          const ov = q ? (a ^ t) & (b ^ t) : (a ^ b) & (a ^ t);
          this.f = t >> 8 & 128 | (t ? 0 : 64) | (a ^ b ^ t) >> 8 & 16 | (ov & 0x8000 ? 4 : 0) | (q ? 0 : 2) | (r < 0 || r > 0xFFFF ? 1 : 0);
          this.hl = t; this.cycles += 15; return;
        }
        case 3: { const a = this.next16(); if (q) this.setRp(p, this.rd16(a), 0); else this.wr16(a, this.rp(p, 0)); this.cycles += 20; return; }
        case 4: { const v = this.a; this.a = 0; this.alu(2, v); this.cycles += 8; return; }
        case 5: this.pc = this.pop(); this.cycles += 14; if (y !== 1) this.iff = 1; return;
        case 6: this.im = [0, 0, 1, 2][y & 3]; this.cycles += 8; return;
        default:
          switch (y) {
            case 0: this.i = this.a; this.cycles += 9; return;
            case 1: this.r = this.a; this.cycles += 9; return;
            case 2: this.a = this.i; this.f = this.f & 1 | SZ[this.a] | (this.iff ? 4 : 0); this.cycles += 9; return;
            case 3: this.a = this.cycles * 37 >> 3 & 127; this.f = this.f & 1 | SZ[this.a] | (this.iff ? 4 : 0); this.cycles += 9; return;
            case 4: { const m = this.rd(this.hl); this.wr(this.hl, m >> 4 | (this.a & 15) << 4); this.a = this.a & 240 | m & 15; this.f = this.f & 1 | SZP[this.a]; this.cycles += 18; return; }
            case 5: { const m = this.rd(this.hl); this.wr(this.hl, (m << 4 | this.a & 15) & 255); this.a = this.a & 240 | m >> 4; this.f = this.f & 1 | SZP[this.a]; this.cycles += 18; return; }
          }
          this.cycles += 8; return;
      }
    }
    if (op >= 0xA0 && op < 0xC0 && z < 4) {
      const dir = y & 1 ? -1 : 1, repeat = y >= 6; this.cycles += 16; let again = false;
      if (z === 0) {
        this.wr(this.de, this.rd(this.hl)); this.hl += dir; this.de += dir; this.bc -= 1;
        this.f = this.f & 0xC1 | (this.bc ? 4 : 0); again = this.bc !== 0;
      } else if (z === 1) {
        const v = this.rd(this.hl), r = (this.a - v) & 255; this.hl += dir; this.bc -= 1;
        this.f = this.f & 1 | 2 | SZ[r] | (this.a ^ v ^ r) & 16 | (this.bc ? 4 : 0); again = this.bc !== 0 && r !== 0;
      } else {
        if (z === 2) this.wr(this.hl, this.in(this.c)); else this.out(this.c, this.rd(this.hl));
        this.hl += dir; this.b = (this.b - 1) & 255; this.f = this.f & 1 | 2 | SZ[this.b]; again = this.b !== 0;
      }
      if (repeat && again) { this.pc = (this.pc - 2) & 0xFFFF; this.cycles += 5; }
      return;
    }
    this.cycles += 8;
  }
}

// every byte has the same sign, zero and parity flags each time, so we work them out once
// at the start.
const SZ = new Uint8Array(256), SZP = new Uint8Array(256);
for (let i = 0; i < 256; i++) {
  let n = 0; for (let b = i; b; b >>= 1) n += b & 1;
  SZ[i] = i & 128 | (i ? 0 : 64); SZP[i] = SZ[i] | (n & 1 ? 0 : 4);
}

// put an app into a ROM. apps live near the end of flash and they're stored backwards: the
// first page is the highest one, the second page sits below it, and so on. that's why the
// game does `dec a` to get to its next page.
//
// this goes around the whole sending and signing business. it's our own emulator, it
// trusts us.
function installApp(rom, app) {
  const top = rom.length === 0x80000 ? 0x15 : 0x69;
  for (let i = 0; i * 0x4000 < app.length; i++) {
    const page = app.subarray(i * 0x4000, (i + 1) * 0x4000), at = (top - i) * 0x4000;
    rom.fill(0xFF, at, at + 0x4000);
    rom.set(page, at);
  }
  return top;
}

if (typeof module !== 'undefined') module.exports = { Calculator, KEYS, installApp };
