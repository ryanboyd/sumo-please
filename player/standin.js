// what we use when there's no ROM. this stands in for the calculator's operating system.
//
// we can't put TI's ROM on the internet, it's theirs. but the game hardly uses it. it draws
// everything itself, it has its own letters, it reads the keys itself and it brings its own
// interrupt routine. all it ever asks the OS for is a bit of memory, a save file, and a way
// out. so that's what's in here, and that's all that's in here. it can't do math, and it can't
// run anybody else's programs.
//
// nothing of TI's is in this file. we only know what the calls are supposed to do, because
// that's what everybody who writes programs for these has to know, and we do the same thing
// our own way.
//
// the game doesn't notice. it's the same code as on the calculator, byte for byte, and it
// still says `rst $28` when it wants something. address 28h is empty on our calculator, so
// when it gets there, the emulator asks us instead (look for `os` in ti83plus.js).
'use strict';

// the OS keeps the name of whatever it's working on here. 9 bytes: the type, then 8 letters.
const OP1 = 0x8478;
// our one and only file. the real OS has a whole list of them and moves them around all the
// time. we have one, so it can stay where it is, above everything the game borrows. first the
// name (9 bytes, all 0 if there's no file), then the size (2 bytes), then what's in it.
const FILE = 0xE000, FILE_SIZE = FILE + 9;
// the first 128 bytes of the app are the header, and the game starts right behind it.
const APP_PAGE = 0x15, APP_START = 0x4080;

// what the game may ask for. the numbers are the ones from src/constants.asm.
//
// three of the calls in there are missing, because they can't happen: with this much memory it
// never has to say that there isn't enough (_PutS and _GetKey), and our file is never in the
// archive (_Arc_Unarc).
const CALLS = {
  // _MemChk: how much is free? about as much as on a calculator that has nothing on it.
  0x42E5: c => { c.hl = 24000; },
  // _InsertMem and _DelMem: make room and close it again. nobody else lives here, so there's
  // nothing to push out of the way.
  0x42F7: () => {},
  0x4357: () => {},
  // _Mov9ToOP1: remember this name.
  0x417A: c => { for (let i = 0; i < 9; i++) c.wr(OP1 + i, c.rd(c.hl + i)); },
  // _ChkFindSym: is there a file with that name? carry = no. if there is, de is where it is, and
  // b = 0 means it's in RAM.
  0x42F1: c => {
    let same = true;
    for (let i = 0; i < 9; i++) if (c.rd(FILE + i) !== c.rd(OP1 + i)) same = false;
    c.f = same ? c.f & ~1 : c.f | 1;
    if (same) { c.b = 0; c.de = FILE_SIZE; }
  },
  // _CreateAppVar: make one, hl bytes long.
  0x4E6A: c => {
    for (let i = 0; i < 9; i++) c.wr(FILE + i, c.rd(OP1 + i));
    c.wr16(FILE_SIZE, c.hl);
    c.de = FILE_SIZE;
  },
  // _DelVar: and throw it away.
  0x4351: c => { for (let i = 0; i < 9; i++) c.wr(FILE + i, 0); },
  // _GrBufClr, _ClrLCDFull and _HomeUp: wipe the graph screen, wipe the LCD, and put the text
  // cursor in the corner. we don't have a text cursor.
  0x4BD0: c => { for (let i = 0; i < 768; i++) c.wr(0x9340 + i, 0); },
  0x4540: c => { c.lcd.ram.fill(0); },
  0x4558: () => {},
  // _JForceCmdNoChar: we're done, back to the home screen. there's no home screen, so we turn
  // everything off and wait for somebody to press a key on the page.
  0x4027: c => { c.iff = 0; c.halted = true; },
};

// the emulator calls this before it runs anything in the first 64 bytes, and we say if we took
// care of it.
function standIn(c) {
  if (c.pc === 0x28) {                    // the game wants something. which call it is comes right after
    const back = c.pop(), call = CALLS[c.rd16(back)];
    if (!call) throw new Error(`nobody's standing in for call ${c.rd16(back).toString(16)}h`);
    c.pc = (back + 2) & 0xFFFF;
    c.cycles += 1000;                     // it's not free on the real one either
    call(c);
    return true;
  }
  if (c.pc === 0x38) {                    // the timer, while the game isn't using it. nothing to do
    c.pc = c.pop(); c.intPending = 0; c.iff = 1;
    return true;
  }
  return false;
}

// a calculator with nothing on it but our game. the flash is empty, and empty flash is all FF.
function bareCalculator(app) {
  const flash = new Uint8Array(0x80000).fill(0xFF);
  installApp(flash, app);
  const c = new Calculator(flash);
  c.os = standIn;
  return c;
}

// start the app, the way the OS does it when you pick something from the APPS menu. the memory
// stays as it is, because that's where the save file is.
function startApp(c) {
  c.out(0x04, 6); c.out(0x06, APP_PAGE); c.out(0x07, 0x41); // slowest timer, our first page, and RAM behind it
  c.out(0x03, 0x0B); c.intPending = 0;
  c.lcd.on = true; c.lcd.wide = true; c.lcd.z = 0;
  c.iy = 0x89F0; c.sp = 0xFFC0; c.pc = APP_START;           // the OS's flags, its stack, and go
  c.im = 1; c.iff = 1; c.halted = false;
}
