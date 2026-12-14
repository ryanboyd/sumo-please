"""a small z80 assembler. turns our .asm files into bytes.

there are plenty of good assemblers out there, but with this one you don't have to
install anything: if you have python, you can build the game. it does what we need and
not much more. the syntax is close to sjasmplus.

how it works: an assembler has a chicken-and-egg problem. to write `jp Foo` it has to
know where Foo is, but if Foo comes later in the file, it doesn't know yet. so we go
through everything several times. the first time we just guess, and write down where
every label ends up. then we do it again with better numbers, until nothing moves any
more. usually that's two or three rounds. then one last time for real, and only in that
one do we complain about mistakes.

what it understands:
  label:            a label everybody can see
  .label            a label that belongs to the last real label. so every routine can
                    have its own .loop and they don't get in each other's way
  name equ expr     a name for a number
  name = expr       the same, but it can change later
  db dw ds          bytes, words (2 bytes), and "this much space"
  org               skip ahead to an address
  include incbin    pull in another source file, or any file as plain bytes
  if/else/endif     leave parts out
  rept/endr         repeat something a number of times
  macro/endm        our own instructions. parameters get pasted in as text, and a label
                    like ..loop gets a new name every time, so you can use it twice
  assert            stop the build if this isn't true
  page N            start flash page N (16 KB, always at address 4000h)
  phase A/dephase   pretend we're at address A. for code that gets copied to RAM
  ram ADDR          only hand out addresses for variables, don't write any bytes

numbers can look like 123, 0FFh, $FF, 0xFF, %1010 or 'A'. a $ on its own is "right
here".
"""
import os
import re

# every register has a number, and the z80 packs those numbers right into its opcodes. so
# most of the encoding below is "start with this number, and put the register into those
# three bits".
R8 = {'b': 0, 'c': 1, 'd': 2, 'e': 3, 'h': 4, 'l': 5, '(hl)': 6, 'a': 7}
RP = {'bc': 0, 'de': 1, 'hl': 2, 'sp': 3}
RP_AF = {'bc': 0, 'de': 1, 'hl': 2, 'af': 3}
CC = {'nz': 0, 'z': 1, 'nc': 2, 'c': 3, 'po': 4, 'pe': 5, 'p': 6, 'm': 7}
# the eight things you can do to a, in the order the z80 numbers them.
ALU = {'add': 0, 'adc': 1, 'sub': 2, 'sbc': 3, 'and': 4, 'xor': 5, 'or': 6, 'cp': 7}
ROT = {'rlc': 0, 'rrc': 1, 'rl': 2, 'rr': 3, 'sla': 4, 'sra': 5, 'sll': 6, 'srl': 7}
# instructions with nothing behind them. we just look up the bytes.
SIMPLE = {
    'nop': [0], 'halt': [0x76], 'di': [0xF3], 'ei': [0xFB], 'exx': [0xD9],
    'rlca': [7], 'rrca': [0xF], 'rla': [0x17], 'rra': [0x1F], 'daa': [0x27],
    'cpl': [0x2F], 'scf': [0x37], 'ccf': [0x3F], 'neg': [0xED, 0x44],
    'ldi': [0xED, 0xA0], 'ldir': [0xED, 0xB0], 'ldd': [0xED, 0xA8], 'lddr': [0xED, 0xB8],
    'cpi': [0xED, 0xA1], 'cpir': [0xED, 0xB1], 'cpd': [0xED, 0xA9], 'cpdr': [0xED, 0xB9],
    'ini': [0xED, 0xA2], 'inir': [0xED, 0xB2], 'outi': [0xED, 0xA3], 'otir': [0xED, 0xB3],
    'reti': [0xED, 0x4D], 'retn': [0xED, 0x45], 'rld': [0xED, 0x6F], 'rrd': [0xED, 0x67],
}


class AsmError(Exception):
    """something's wrong with the source. has the file and the line in it, so you know where to
    look.
    """
    pass


def strip_comment(line):
    """cut off everything after a ; unless it's inside quotes. the bit with the f is for `ex
    af,af'`, where the ' isn't a quote.
    """
    out, quote = [], None
    for ch in line:
        if quote:
            if ch == quote:
                quote = None
        elif ch == '"' or (ch == "'" and not (out and out[-1].lower() == 'f')):
            quote = ch
        elif ch == ';':
            break
        out.append(ch)
    return ''.join(out).rstrip()


def split_args(text):
    """split "a,(ix+3),'x'" at the commas, but not at commas inside quotes or brackets."""
    args, depth, quote, cur = [], 0, None, ''
    for i, ch in enumerate(text):
        if quote:
            cur += ch
            if ch == quote:
                quote = None
            continue
        if ch == '"' or (ch == "'" and text[max(0, i - 2):i].lower() != 'af'):
            quote = ch
        elif ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
        elif ch == ',' and depth == 0:
            args.append(cur.strip())
            cur = ''
            continue
        cur += ch
    if cur.strip():
        args.append(cur.strip())
    return args


def is_mem(op):
    """is the whole thing in one pair of brackets? `(hl)` is, `(1+2)*(3+4)` isn't. it matters
    because `ld a,(5)` and `ld a,5` are very different instructions.
    """
    if not (op.startswith('(') and op.endswith(')')):
        return False
    depth = 0
    for i, ch in enumerate(op):
        depth += (ch == '(') - (ch == ')')
        if depth == 0:
            return i == len(op) - 1
    return False


# cuts a formula into pieces: numbers in all the ways we can write them, names and
# operators.
TOKEN = re.compile(r"""
    '(?P<chr>.)' | 0x(?P<hx>[0-9a-fA-F]+) | \$(?P<hd>[0-9a-fA-F]+)\b |
    (?P<hh>[0-9][0-9a-fA-F]*)[hH]\b | (?P<dec>[0-9]+)\b |
    (?P<pct>%[01]+)\b | (?P<name>\.?[A-Za-z_][\w.]*) | (?P<cur>\$) |
    (?P<op><<|>>|<=|>=|==|!=|[-+*/&|^~()<>%]) | (?P<ws>\s+)
""", re.X)


class Assembler:
    def __init__(self):
        """symbols has all the labels and constants, pages has the finished bytes for each flash
        page, and listing remembers which line made which address, in case you need it for
        hunting bugs.
        """
        self.symbols = {}
        self.macros = {}
        self.pages = {}
        self.listing = []

    # ---- expressions -------------------------------------------------------
    def eval(self, text):
        """work out a formula. we turn everything into plain python and let python do the math.

        a % is the tricky one, because %1010 is a binary number but 7 %10 is a remainder. if
        there was a value right before it, it's a remainder.
        """
        out, pos, prev_value = [], 0, False
        while pos < len(text):
            m = TOKEN.match(text, pos)
            if not m:
                raise AsmError(f'bad expression: {text!r}')
            kind = m.lastgroup
            tok = m.group(kind)
            if kind == 'pct' and prev_value:      # "a %10" is modulo, not binary
                out.append('%')
                pos += 1
                prev_value = False
                continue
            pos = m.end()
            if kind == 'ws':
                continue
            if kind == 'chr':
                out.append(str(ord(tok)))
            elif kind in ('hx', 'hd', 'hh'):
                out.append(str(int(tok, 16)))
            elif kind == 'dec':
                out.append(str(int(tok)))
            elif kind == 'pct':
                out.append(str(int(tok[1:], 2)))
            elif kind == 'cur':
                out.append(str(self.here))
            elif kind == 'name':
                out.append(f'({self.lookup(tok)})')
            else:
                out.append('//' if tok == '/' else tok)
            prev_value = kind != 'op' or tok == ')'
        try:
            return int(eval(''.join(out), {'__builtins__': {}}))
        except Exception as exc:
            raise AsmError(f'bad expression {text!r}: {exc}')

    def lookup(self, name):
        """what's the value of this name? in the early rounds we may not know yet. then we say
        "somewhere around here", and the next round will fix it.
        """
        key = self.scope + name if name.startswith('.') else name
        if key in self.symbols:
            return self.symbols[key]
        if self.final:
            raise AsmError(f'undefined symbol {name}')
        return self.here

    # ---- output ------------------------------------------------------------
    def emit(self, *data):
        """write some bytes to the current page."""
        if self.ram:
            raise AsmError('code or data inside a ram section')
        for b in data:
            self.out.append(b & 0xFF)
        self.pc += len(data)

    def byte(self, text):
        """work out a formula that has to fit in one byte. -128 to 255 is fine, anything else is a
        mistake.
        """
        v = self.eval(text)
        if self.final and not -128 <= v <= 255:
            raise AsmError(f'byte out of range: {text} = {v}')
        return v & 0xFF

    def word(self, text):
        """the same for two bytes, low one first, because that's how the z80 likes it."""
        v = self.eval(text) & 0xFFFF
        return [v & 0xFF, v >> 8]

    # ---- instructions ------------------------------------------------------
    def index(self, op):
        """is this something like (ix+5)? then we give back the prefix (DD for ix, FD for iy) and
        the number.
        """
        m = re.match(r'^\(\s*(ix|iy)\s*([-+].*)?\)$', op, re.I)
        if not m:
            return None
        d = self.eval(m.group(2).lstrip('+')) if m.group(2) else 0
        if self.final and not -128 <= d <= 127:
            raise AsmError(f'index out of range: {op}')
        return (0xDD if m.group(1).lower() == 'ix' else 0xFD), d & 0xFF

    def instr(self, mn, ops):
        """turn one instruction into bytes. mn is the name of it and ops is what comes after.

        this is long but it isn't deep, it's one `if` for every family of instructions. if we
        don't know how to write something, we stop. we'd rather not build at all than build
        something wrong.
        """
        low = [re.sub(r'\s+', '', o.lower()) for o in ops]
        n = len(ops)
        E = self.emit
        if mn in SIMPLE and n == 0:
            return E(*SIMPLE[mn])
        bad = AsmError(f'cannot encode: {mn} {", ".join(ops)}')

        # add, sub, and, or... either on a, or the 16 bit ones on hl, ix and iy
        if mn in ALU:
            if n == 2 and low[0] in ('hl', 'ix', 'iy'):
                pre = {'hl': [], 'ix': [0xDD], 'iy': [0xFD]}[low[0]]
                src = 'hl' if low[1] == low[0] else low[1]
                if src not in RP:
                    raise bad
                if mn == 'add':
                    return E(*pre, 0x09 | RP[src] << 4)
                if mn in ('adc', 'sbc') and not pre:
                    return E(0xED, (0x4A if mn == 'adc' else 0x42) | RP[src] << 4)
                raise bad
            if n == 2:
                if low[0] != 'a':
                    raise bad
                ops, low = ops[1:], low[1:]
            o = low[0]
            if o in R8:
                return E(0x80 | ALU[mn] << 3 | R8[o])
            if o in ('ixh', 'ixl', 'iyh', 'iyl'):
                return E(0xDD if o[1] == 'x' else 0xFD, 0x80 | ALU[mn] << 3 | (4 if o[2] == 'h' else 5))
            idx = self.index(ops[0])
            if idx:
                return E(idx[0], 0x86 | ALU[mn] << 3, idx[1])
            if is_mem(ops[0]):
                raise bad
            return E(0xC6 | ALU[mn] << 3, self.byte(ops[0]))

        # inc and dec, for everything that has one
        if mn in ('inc', 'dec') and n == 1:
            o, dec = low[0], mn == 'dec'
            if o in R8:
                return E(0x04 | dec | R8[o] << 3)
            if o in RP:
                return E((0x0B if dec else 0x03) | RP[o] << 4)
            if o in ('ix', 'iy'):
                return E(0xDD if o == 'ix' else 0xFD, 0x2B if dec else 0x23)
            if o in ('ixh', 'ixl', 'iyh', 'iyl'):
                return E(0xDD if o[1] == 'x' else 0xFD, 0x04 | dec | (4 if o[2] == 'h' else 5) << 3)
            idx = self.index(ops[0])
            if idx:
                return E(idx[0], 0x34 | dec, idx[1])
            raise bad

        # push and pop
        if mn in ('push', 'pop') and n == 1:
            base = 0xC5 if mn == 'push' else 0xC1
            if low[0] in RP_AF:
                return E(base | RP_AF[low[0]] << 4)
            if low[0] in ('ix', 'iy'):
                return E(0xDD if low[0] == 'ix' else 0xFD, base | 0x20)
            raise bad

        # shifting and rotating. these all start with CB
        if mn in ROT and n == 1:
            if low[0] in R8:
                return E(0xCB, ROT[mn] << 3 | R8[low[0]])
            idx = self.index(ops[0])
            if idx:
                return E(idx[0], 0xCB, idx[1], ROT[mn] << 3 | 6)
            raise bad

        # single bits: test, clear, set
        if mn in ('bit', 'res', 'set') and n == 2:
            base = {'bit': 0x40, 'res': 0x80, 'set': 0xC0}[mn]
            b = self.eval(ops[0])
            if self.final and not 0 <= b <= 7:
                raise AsmError(f'bit number out of range: {ops[0]}')
            b &= 7
            if low[1] in R8:
                return E(0xCB, base | b << 3 | R8[low[1]])
            idx = self.index(ops[1])
            if idx:
                return E(idx[0], 0xCB, idx[1], base | b << 3 | 6)
            raise bad

        # short jumps. they don't store the address but how far away it is, in one byte. so they
        # can only go about 128 bytes each way, and we say by how much you missed
        if mn in ('jr', 'djnz'):
            if mn == 'djnz':
                op, target = 0x10, ops[0]
            elif n == 2:
                if CC.get(low[0], 9) > 3:
                    raise bad
                op, target = 0x20 | CC[low[0]] << 3, ops[1]
            else:
                op, target = 0x18, ops[0]
            d = self.eval(target) - (self.pc + 2)
            if self.final and not -128 <= d <= 127:
                raise AsmError(f'{mn} out of range by {d}: {target}')
            return E(op, d)

        # long jumps and calls, the ones with a real address
        if mn in ('jp', 'call'):
            if n == 1 and low[0] in ('(hl)', 'hl') and mn == 'jp':
                return E(0xE9)
            if n == 1 and low[0] in ('(ix)', '(iy)') and mn == 'jp':
                return E(0xDD if low[0] == '(ix)' else 0xFD, 0xE9)
            if n == 2:
                return E((0xC2 if mn == 'jp' else 0xC4) | CC[low[0]] << 3, *self.word(ops[1]))
            return E(0xC3 if mn == 'jp' else 0xCD, *self.word(ops[0]))

        if mn == 'ret':
            return E(0xC9) if n == 0 else E(0xC0 | CC[low[0]] << 3)
        if mn == 'rst':
            return E(0xC7 | self.eval(ops[0]) & 0x38)
        if mn == 'im':
            return E(0xED, [0x46, 0x56, 0x5E][self.eval(ops[0])])
        if mn == 'ex':
            pair = tuple(low)
            table = {('de', 'hl'): [0xEB], ('af', "af'"): [0x08], ('(sp)', 'hl'): [0xE3],
                     ('(sp)', 'ix'): [0xDD, 0xE3], ('(sp)', 'iy'): [0xFD, 0xE3]}
            if pair in table:
                return E(*table[pair])
            raise bad
        if mn == 'in':
            if low[1] == '(c)':
                return E(0xED, 0x40 | R8[low[0]] << 3)
            return E(0xDB, self.byte(ops[1][1:-1]))
        if mn == 'out':
            if low[0] == '(c)':
                return E(0xED, 0x41 | R8[low[1]] << 3)
            return E(0xD3, self.byte(ops[0][1:-1]))
        if mn == 'ld' and n == 2:
            return self.load(ops, low, bad)
        raise bad

    def load(self, ops, low, bad):
        """`ld` gets its own routine, because the z80 has a ridiculous number of ways to load
        things. the order matters here: first the odd ones, then registers, then ix and iy, then
        memory, then plain numbers.
        """
        E = self.emit
        d, s = low
        special = {('a', 'i'): [0xED, 0x57], ('a', 'r'): [0xED, 0x5F], ('i', 'a'): [0xED, 0x47],
                   ('r', 'a'): [0xED, 0x4F], ('sp', 'hl'): [0xF9], ('sp', 'ix'): [0xDD, 0xF9],
                   ('sp', 'iy'): [0xFD, 0xF9], ('a', '(bc)'): [0x0A], ('a', '(de)'): [0x1A],
                   ('(bc)', 'a'): [0x02], ('(de)', 'a'): [0x12]}
        if (d, s) in special:
            return E(*special[d, s])
        if d in R8 and s in R8:
            if d == s == '(hl)':
                raise bad
            return E(0x40 | R8[d] << 3 | R8[s])
        # the two halves of ix and iy. officially these don't exist, but they work on every z80
        # there is.
        half = {'ixh': (0xDD, 4), 'ixl': (0xDD, 5), 'iyh': (0xFD, 4), 'iyl': (0xFD, 5)}
        if d in half and s in R8 and s not in ('h', 'l', '(hl)'):
            return E(half[d][0], 0x40 | half[d][1] << 3 | R8[s])
        if s in half and d in R8 and d not in ('h', 'l', '(hl)'):
            return E(half[s][0], 0x40 | R8[d] << 3 | half[s][1])
        if d in half and not is_mem(ops[1]):
            return E(half[d][0], 0x06 | half[d][1] << 3, self.byte(ops[1]))
        di, si = self.index(ops[0]), self.index(ops[1])
        if d in R8 and d != '(hl)' and si:
            return E(si[0], 0x46 | R8[d] << 3, si[1])
        if di and s in R8 and s != '(hl)':
            return E(di[0], 0x70 | R8[s], di[1])
        if di:
            if is_mem(ops[1]):
                raise bad
            return E(di[0], 0x36, di[1], self.byte(ops[1]))
        if is_mem(ops[1]):
            addr = ops[1][1:-1]
            if re.match(r'^\s*(hl|de|bc|sp|ix|iy)\b', addr, re.I):
                raise bad
            if d == 'a':
                return E(0x3A, *self.word(addr))
            if d == 'hl':
                return E(0x2A, *self.word(addr))
            if d in RP:
                return E(0xED, 0x4B | RP[d] << 4, *self.word(addr))
            if d in ('ix', 'iy'):
                return E(0xDD if d == 'ix' else 0xFD, 0x2A, *self.word(addr))
            raise bad
        if is_mem(ops[0]) and d != '(hl)':
            addr = ops[0][1:-1]
            if re.match(r'^\s*(hl|de|bc|sp|ix|iy)\b', addr, re.I):
                raise bad
            if s == 'a':
                return E(0x32, *self.word(addr))
            if s == 'hl':
                return E(0x22, *self.word(addr))
            if s in RP:
                return E(0xED, 0x43 | RP[s] << 4, *self.word(addr))
            if s in ('ix', 'iy'):
                return E(0xDD if s == 'ix' else 0xFD, 0x22, *self.word(addr))
            raise bad
        if s in R8 or s in RP or s in ('ix', 'iy', 'af', 'i', 'r'):
            raise bad
        if d in R8:
            return E(0x06 | R8[d] << 3, self.byte(ops[1]))
        if d in RP:
            return E(0x01 | RP[d] << 4, *self.word(ops[1]))
        if d in ('ix', 'iy'):
            return E(0xDD if d == 'ix' else 0xFD, 0x21, *self.word(ops[1]))
        raise bad

    # ---- source handling ---------------------------------------------------
    def read(self, path):
        """read a file and everything it includes, as one long list of (file, line number, text).
        that way we can still say where a mistake is, even three files deep.
        """
        with open(path, encoding='utf-8') as fh:
            lines = [(path, i + 1, strip_comment(l)) for i, l in enumerate(fh)]
        out = []
        for path_, no, text in lines:
            m = re.match(r'^\s*include\s+"([^"]+)"', text, re.I)
            if m:
                out += self.read(os.path.join(os.path.dirname(path), m.group(1)))
            elif text.strip():
                out.append((path_, no, text))
        return out

    def set_symbol(self, name, value, fixed=True):
        """give a name a value. if it's different from the last round, we make a note that we're
        not done yet.
        """
        key = self.scope + name if name.startswith('.') else name
        if fixed and key in self.defined:
            raise AsmError(f'duplicate symbol {name}')
        if fixed:
            self.defined.add(key)
        if self.symbols.get(key) != value:
            self.symbols[key] = value
            if fixed:
                self.changed = True

    def run(self, lines, depth=0):
        """go through a list of lines. if/else, macro and rept get handled right here, because they
        decide which lines count at all. everything else goes to line().
        """
        if depth > 20:
            raise AsmError('macro recursion too deep')
        i, stack = 0, []  # one true or false for every `if` we're inside of
        while i < len(lines):
            path, no, text = lines[i]
            i += 1
            try:
                word = text.split()[0].lower()
                active = all(stack)
                if word == 'if':
                    stack.append(bool(active and self.eval(text.split(None, 1)[1])))
                    continue
                if word == 'else':
                    stack[-1] = all(stack[:-1]) and not stack[-1]
                    continue
                if word == 'endif':
                    stack.pop()
                    continue
                if not active:
                    continue
                if word in ('macro', 'rept'):
                    end = {'macro': 'endm', 'rept': 'endr'}[word]
                    body, level = [], 1
                    while True:
                        w = lines[i][2].split()[0].lower()
                        level += (w == word) - (w == end)
                        i += 1
                        if level == 0:
                            break
                        body.append(lines[i - 1])
                    rest = text.split(None, 1)[1]
                    if word == 'macro':
                        name, _, params = rest.partition(' ')
                        self.macros[name.lower()] = ([p.strip() for p in params.split(',') if p.strip()], body)
                    else:
                        for _ in range(self.eval(rest)):
                            self.run(body, depth + 1)
                    continue
                self.line(text, path, no, depth)
            except AsmError as exc:
                if getattr(exc, 'located', False):
                    raise
                err = AsmError(f'{os.path.relpath(path)}:{no}: {exc}\n    {text.strip()}')
                err.located = True
                raise err

    def line(self, text, path, no, depth):
        """deal with one line: take the label off the front, see if it's a constant, a macro, or
        one of our commands, and if it's none of those it has to be an instruction.
        """
        m = re.match(r'^(\.?[A-Za-z_]\w*):(.*)$', text)
        if m:
            if not m.group(1).startswith('.'):
                self.scope = m.group(1)
            self.set_symbol(m.group(1), self.pc)
            text = m.group(2)
            if not text.strip():
                return
        self.here = self.pc        # what a $ means. it has to be up here, or `size equ $-start` is too short
        m = re.match(r'^\s*(\w+)\s+equ\s+(.*)$', text, re.I)
        if m:
            return self.set_symbol(m.group(1), self.eval(m.group(2)))
        m = re.match(r'^\s*(\w+)\s*=\s*(.*)$', text)
        if m:
            return self.set_symbol(m.group(1), self.eval(m.group(2)), fixed=False)
        parts = text.strip().split(None, 1)
        mn, rest = parts[0].lower(), parts[1] if len(parts) > 1 else ''
        if mn in self.macros:
            params, body = self.macros[mn]
            args = split_args(rest)
            if len(args) != len(params):
                raise AsmError(f'macro {mn} wants {len(params)} arguments')
            lines = []
            self.macro_id += 1
            for p, n, t in body:
                for name, val in zip(params, args):
                    t = re.sub(rf'(?<![\w.]){re.escape(name)}\b', lambda _: val, t)
                t = re.sub(r'\.\.(\w+)', rf'.m{self.macro_id}_\1', t)
                lines.append((p, n, t))
            return self.run(lines, depth + 1)
        if mn == 'db':
            for a in split_args(rest):
                if a[0] == '"':
                    self.emit(*a[1:-1].encode('latin-1'))
                else:
                    self.emit(self.byte(a))
            return
        if mn == 'dw':
            for a in split_args(rest):
                self.emit(*self.word(a))
            return
        if mn == 'ds':
            args = split_args(rest)
            count = self.eval(args[0])
            if self.ram:
                self.pc += count
            else:
                self.emit(*([self.byte(args[1]) if len(args) > 1 else 0] * count))
            return
        if mn == 'org':
            target = self.eval(rest)
            if not self.ram:
                if target < self.pc:
                    raise AsmError(f'org goes backwards ({self.pc:04X} -> {target:04X})')
                self.emit(*([0xFF] * (target - self.pc)))
            self.pc = target
            return
        if mn == 'page':
            self.ram, self.pc = False, 0x4000
            self.out = self.pages.setdefault(self.eval(rest), bytearray())
            if self.out:
                raise AsmError('page opened twice')
            return
        if mn == 'ram':
            self.ram, self.pc = True, self.eval(rest)
            return
        if mn == 'phase':                          # code that will run elsewhere
            self.shift = self.eval(rest) - self.pc
            self.pc += self.shift
            return
        if mn == 'dephase':
            self.pc -= self.shift
            self.shift = 0
            return
        if mn == 'incbin':
            with open(os.path.join(os.path.dirname(path), rest.strip('" ')), 'rb') as fh:
                self.emit(*fh.read())
            return
        if mn == 'assert':
            if self.final and not self.eval(rest):
                raise AsmError('assertion failed')
            return
        start = self.pc
        self.instr(mn, split_args(rest))
        if self.final:
            self.listing.append((start, path, no, text.strip()))

    def assemble(self, path):
        """do the whole thing. rounds until the labels stop moving, then the real one. we give up
        after 12 rounds, because then something is going back and forth and will never settle.
        """
        lines = self.read(path)
        self.final = False
        for attempt in range(12):
            self.changed = False
            self._pass(lines)
            if not self.changed:
                break
        else:
            raise AsmError('symbols never settled')
        self.final = True
        self._pass(lines)
        for n, data in self.pages.items():
            if len(data) > 0x4000:
                raise AsmError(f'page {n} is {len(data) - 0x4000} bytes too big')
        return self.pages

    def _pass(self, lines):
        """start from zero and go through everything once."""
        self.pages, self.macros, self.defined = {}, {}, set()
        self.out, self.ram, self.pc, self.here = bytearray(), True, 0, 0
        self.scope, self.macro_id, self.listing, self.shift = '', 0, [], 0
        self.run(lines)
