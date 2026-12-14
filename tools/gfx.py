"""turns the pictures in art/ into bytes.

we draw everything as text, because then you can change a sprite in any editor and see
what you did in a diff. one character is one pixel:
  space  see-through
  .      white
  -      light gray
  +      dark gray
  #      black

the calculator wants two black and white pictures for that: the heavy plane is on screen
two thirds of the time and the weak one the other third (src/engine.asm has the whole
story). HEAVY and WEAK below say which of the two each shade goes into.

run this file by itself and it draws sheets with all the pictures, as PNGs in build/, so
you can have a look at them.
"""
import os
import struct
import zlib

SHADES = ' .-+#'
HEAVY = {' ': 0, '.': 0, '-': 0, '+': 1, '#': 1}
WEAK = {' ': 0, '.': 0, '-': 1, '+': 0, '#': 1}


class Picture:
    """one picture: its name, the words behind the name, and the rows."""
    def __init__(self, name, opts):
        self.name, self.opts, self.rows = name, opts, []

    def finish(self, width=None):
        """called when we've read all the rows. `mirror` pictures only have the left half drawn, so
        we add the right one here. then we make all rows the same width and check that there's
        nothing strange in them.
        """
        if 'mirror' in self.opts:
            self.opts.remove('mirror')
            self.rows = [r + r[::-1] for r in self.rows]
        w = width or max((len(r) for r in self.rows), default=0)
        for r in self.rows:
            if len(r) > w:
                raise ValueError(f'{self.name}: row {r!r} is wider than {w}')
            if set(r) - set(SHADES):
                raise ValueError(f'{self.name}: unknown shade in {r!r}')
        self.rows = [r.ljust(w) for r in self.rows]
        self.w, self.h = w, len(self.rows)
        return self


def load(path):
    """read a file of pictures. `@NAME words...` starts a new one, lines with | around them are
    the rows, and ; is a comment. the | are there so you can see where the spaces end.

    `@NAME upside OTHER` has no rows. it's OTHER, standing on its head.
    """
    pics, cur = [], None
    with open(path, encoding='utf-8') as fh:
        for line in fh:
            line = line.rstrip('\n')
            if line.startswith('@'):
                name, *opts = line[1:].split()
                cur = Picture(name, opts)
                pics.append(cur)
            elif line.startswith(';'):
                continue
            elif cur is not None and line.startswith('|'):
                cur.rows.append(line[1:].split('|')[0])
    for p in pics:
        if p.opts[:1] == ['upside']:
            other = next((o for o in pics if o.name == p.opts[1]), None)
            if other is None or p.rows:
                raise ValueError(f'{p.name}: upside needs the name of another picture, and no rows')
            p.rows, p.opts = other.rows[::-1], other.opts[:]
    return pics


def bits(row, plane):
    """one row of pixels as a number, 1 bit for each, in one of the planes."""
    v = 0
    for ch in row:
        v = v << 1 | plane[ch]
    return v


def sprite_rows(rows):
    """a sprite the way the blitter wants it: for every row the mask, then mask xor heavy, then
    mask xor weak, 16 bits each, low byte first, because it reads them with `pop`.
    """
    out = bytearray()
    for r in rows:
        mask = sum((ch != ' ') << (15 - i) for i, ch in enumerate(r))
        for word in (mask, mask ^ bits(r, HEAVY), mask ^ bits(r, WEAK)):
            out += bytes((word & 255, word >> 8))
    return out


def db(data, per=16):
    """bytes as lines of `db`."""
    return '\n'.join('    db ' + ','.join(f'${b:02X}' for b in data[i:i + per])
                     for i in range(0, len(data), per))


def build_sprites(pics):
    """make all the sprites, and the table that says where they are.

    every sprite is in there twice, once facing right and once facing left. it costs memory,
    but flipping them while we draw would take too long. if both look the same we only store
    one. a picture that's 32 wide gets cut into two sprites with numbers right after each
    other, and DrawWide puts them back together.
    """
    equ, table, body, n = [], [], [], 0
    for p in pics:
        p.finish()
        p.finish(32 if p.w > 16 else 16)
        equ.append(f'SPR_{p.name} equ {n}')
        for part in range(p.w // 16):
            rows = [r[part * 16:part * 16 + 16] for r in p.rows]
            flipped = [r[::-1] for r in rows]
            body.append(f'sprite_{n}:\n{db(sprite_rows(rows))}')
            if flipped == rows:
                body.append(f'sprite_{n}f equ sprite_{n}')
            else:
                body.append(f'sprite_{n}f:\n{db(sprite_rows(flipped))}')
            table.append(f'    dw sprite_{n}, sprite_{n}f, {p.h}, 0')
            n += 1
    return '\n'.join(equ), 'SpriteTable:\n' + '\n'.join(table) + '\n' + '\n'.join(body)


def build_tiles(pics):
    """make all the tiles, 16 bytes each, and the table that says what they do.

    a picture can be bigger than one tile (fuji is 4x2). then it's cut up, left to right and
    top to bottom, and the pieces get numbers in a row. there can't be more than 128, the
    rest of the code counts on that.
    """
    ids, equ, gfx, attrs = {}, [], [], []
    for p in pics:
        p.finish()
        if p.w % 8 or p.h % 8:
            raise ValueError(f'tile {p.name} is {p.w}x{p.h}')
        ids[p.name] = (len(attrs), p.w // 8, p.h // 8)
        equ.append(f'TILE_{p.name} equ {len(attrs)}')
        attr = '|'.join(p.opts) if p.opts else '0'
        for ty in range(p.h // 8):
            for tx in range(p.w // 8):
                cell = [p.rows[ty * 8 + y][tx * 8:tx * 8 + 8] for y in range(8)]
                data = [bits(r, HEAVY) for r in cell] + [bits(r, WEAK) for r in cell]
                gfx.append(db(data))
                attrs.append(attr)
    if len(attrs) > 128:
        raise ValueError(f'too many tiles: {len(attrs)}')
    return ids, '\n'.join(equ), '\n'.join(gfx), '\n'.join(f'    db {a}' for a in attrs)


def sheet(pics, path, scale=6, per_row=8, backdrop=200):
    """draw all the pictures on one big sheet. we write the PNG by hand, it's only a few lines
    and saves us from needing a library.
    """
    level = {'.': 255, '-': 170, '+': 85, '#': 0, ' ': backdrop}
    cell_w = max(p.w for p in pics) + 2
    lines, row = [], []
    for start in range(0, len(pics), per_row):
        group = pics[start:start + per_row]
        for y in range(max(p.h for p in group) + 2):
            row = []
            for p in group:
                r = p.rows[y] if y < p.h else ''
                row += [level[c] for c in r.ljust(cell_w)]
            row += [backdrop] * (cell_w * per_row - len(row))
            lines.append(bytes(v for v in row for _ in range(scale)))
    raw = b''.join(b'\0' + l for l in lines for _ in range(scale))

    def chunk(tag, data):
        """a PNG is a list of these: length, name, contents, checksum."""
        body = tag + data
        return struct.pack('>I', len(data)) + body + struct.pack('>I', zlib.crc32(body))
    size = struct.pack('>IIBBBBB', len(lines[0]), len(lines) * scale, 8, 0, 0, 0, 0)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as fh:
        fh.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', size) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


if __name__ == '__main__':
    root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
    for name, per in (('sprites', 8), ('bosses', 4), ('tiles', 10)):
        src = os.path.join(root, 'art', name + '.txt')
        if os.path.exists(src):
            found = [p.finish() for p in load(src)]
            sheet(found, os.path.join(root, 'build', name + '.png'), per_row=per)
            print(name, len(found))
