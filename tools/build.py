"""builds the game. run this, get everything.

    python tools/build.py

what happens, in order:
  1. gfx.py turns the pictures in art/ into tables of bytes
  2. levels.py does the same with the rooms, text.py with the dialogue, and music.py with the
     tunes for the web page
  3. all of that gets written to build/ as .asm files, next to lists of constants, so the
     code can say SPR_CAT and ROOM_HUB and doesn't need to know any numbers
  4. asm.py puts src/main.asm and everything it includes together, into three pages
  5. sign.py signs it, so a real calculator accepts it
  6. we wrap it up as an app for the calculator, and as two pages you can play in
  7. the app, its readme and the source go into a zip for ticalc.org
  8. gifs.py plays a few scenes on that page and makes animated gifs of them

what you get:
  build/sumopls.8xk   the app, signed and ready to send to a calculator
  build/sumopls.bin   the same three pages without any wrapping
  build/symbols.txt   where everything ended up in memory. the tests need this
  build/web/          the page for everybody, ready to upload: index.html, the app to
                      download, and the license. there's nothing of TI's in it, so it doesn't need a ROM
  build/play.html     our own page, with the real OS, but only if ti83plus.rom is there
  ticalc/sumopls.zip  for uploading to ticalc.org: the app, the readme and the source
  build/gifs/         four gifs to show around. they need play.html, and edge or chrome
"""
import base64
import glob
import json
import os
import re
import subprocess
import sys
import zipfile

# find everything from where this file is, so it doesn't matter where you run it from.
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import gfx        # noqa: E402
import gifs       # noqa: E402
import levels     # noqa: E402
import music      # noqa: E402
import sign       # noqa: E402
import text       # noqa: E402
from asm import AsmError, Assembler  # noqa: E402

BUILD = os.path.join(ROOT, 'build')
PAGE = 0x4000  # 16 KB, one page of flash
NAME = 'SUMOPLS'  # what the calculator calls us. 8 letters at most
LOGO_H = 32    # the logo's height. LOGO_ROWS in src/story.asm is the same number


def path(*parts):
    """a path inside the project."""
    return os.path.join(ROOT, *parts)


def write(name, content):
    """put a file in build/. always with unix line endings, so it comes out the same on windows
    and on everything else.
    """
    mode, kw = ('wb', {}) if isinstance(content, (bytes, bytearray)) else ('w', {'encoding': 'utf-8', 'newline': '\n'})
    with open(os.path.join(BUILD, name), mode, **kw) as fh:
        fh.write(content if mode == 'wb' else content + '\n')


def make_logo(glyphs, codes):
    """make the title logo out of our own little font.

    we take the 3x5 letters and blow them up: every pixel of SUMO becomes a 5x3 block, and
    PLEASE! is smaller and goes below. every other letter sits a bit lower, so they look like
    they're jumping around. then each pixel of the logo becomes one of these:
      part of a letter    white at the top, light gray in the middle, dark at the bottom
      next to a letter    black, that's the outline, and a bit more to the left for a shadow
      anything else       see-through
    DrawLogo in src/story.asm reads this. it wants it in columns: mask, heavy, weak, then
    the next column.
    """
    W, H = 96, LOGO_H
    # first just the shape. 0 = nothing here, otherwise which row of the letter it is, from 1.
    ink = [[0] * W for _ in range(H)]

    def word(letters, left, top, pitch, wide, tall):
        """put a word in. pitch = how far it is from one letter to the next."""
        for n, ch in enumerate(letters):
            g = glyphs[codes[ch]]
            for y in range(5):
                for x in range(3):
                    if g[y] >> (3 - x) & 1:
                        for dy in range(tall):
                            for dx in range(wide):
                                ink[top + n % 2 + y * tall + dy][left + n * pitch + x * wide + dx] = y + 1
    word('SUMO', 8, 1, 18, 5, 3)
    word(',', 79, 8, 0, 3, 2)
    word('PLEASE!', 10, 19, 11, 3, 2)

    def near(x, y, pts):
        """is there any letter close to this spot? pts says where to look."""
        return any(0 <= y + b < H and 0 <= x + a < W and ink[y + b][x + a] for a, b in pts)
    around = [(a, b) for a in (-1, 0, 1) for b in (-1, 0, 1)]
    out = bytearray()
    for col in range(W // 8):
        mask, heavy, weak = bytearray(), bytearray(), bytearray()
        for y in range(H):
            m = h = w = 0
            for x in range(col * 8, col * 8 + 8):
                if ink[y][x]:                      # letters: white to dark, top to bottom
                    shade = (0, 0) if ink[y][x] < 3 else (0, 1) if ink[y][x] < 5 else (1, 0)
                    keep = 0
                elif near(x, y, around) or near(x, y, [(-1, -2), (-2, -2), (0, -2), (-2, -1)]):
                    shade, keep = (1, 1), 0
                else:
                    shade, keep = (0, 0), 1
                m, h, w = m << 1 | keep, h << 1 | shade[0], w << 1 | shade[1]
            mask.append(m), heavy.append(h), weak.append(w)
        out += mask + heavy + weak
    return bytes(out)


# the few bits of text that aren't dialogue: title screen and menu.
STRINGS = {
    'StrPress': 'PRESS 2ND', 'StrHeist': 'THE GREAT CHANKO HEIST', 'StrAuthor': 'BY RYAN BOYD',
    'StrWon': 'WON ', 'StrLost': 'LOST ', 'StrTablets': 'TABLETS ', 'StrStars': 'STARS ', 'StrCups': 'CUPS ',
    'StrWishes': 'WISHES ', 'StrBest': 'BEST ', 'StrBout': 'BOUT ', 'StrSlaps': 'SLAPS ', 'StrTime': 'TIME ',
    'StrMenu1': '2ND: BACK TO IT', 'StrMenu2': 'ALPHA: GO HOME', 'StrMenu3': 'X,T: SAVE AND QUIT',
}
# real sumo ranks (we skipped a few), one for every boss you've beaten. the last one's made up,
# and you only get it for doing absolutely everything.
RANKS = ['JONOKUCHI', 'MAKUSHITA', 'KOMUSUBI', 'OZEKI', 'YOKOZUNA!', 'LIVING LEGEND!']


def generate():
    """turn art, rooms and text into .asm files in build/."""
    ids, equ, tiles, attrs = gfx.build_tiles(gfx.load(path('art', 'tiles.txt')))
    write('tile_gfx.asm', tiles)
    write('tile_attrs.asm', attrs)
    spr_equ, spr = gfx.build_sprites(gfx.load(path('art', 'sprites.txt')) + gfx.load(path('art', 'bosses.txt')))
    write('sprite_gfx.asm', spr)
    codes, glyphs = text.load_font(path('art', 'font.txt'))
    write('gfx_equates.asm', f'{equ}\n{spr_equ}\nFONT_0 equ {codes["0"]}\nPAIR_FIRST equ {len(glyphs)}')

    lines = ['Font:', gfx.db(bytes(b for g in glyphs for b in g), 5)]
    for name, s in STRINGS.items():
        lines.append(f'{name}:\n{gfx.db(bytes(text.encode(codes, s) + [text.END]), 32)}')
    lines.append('RankNames:\n    dw ' + ','.join(f'Rank{i}' for i in range(len(RANKS))))
    for i, s in enumerate(RANKS):
        lines.append(f'Rank{i}:\n{gfx.db(bytes(text.encode(codes, s) + [text.END]), 32)}')

    room_equ, room_data, room_tables, stats, _ = levels.build(sorted(glob.glob(path('levels', '*.txt'))), ids, gfx.db)
    write('level_equates.asm', room_equ)
    write('levels.asm', room_data)

    talk, pairs = text.squash(text.load_dialogue(path('text', 'dialogue.txt'), codes), len(glyphs))
    write('strings.asm', '\n'.join(lines) + '\n' + room_tables + 'Pairs:\n' + gfx.db(pairs))
    for name, data in talk:
        if len(data) > 340:
            raise ValueError(f'dialogue {name} is {len(data)} bytes; the most is 340')
    write('text_equates.asm', '\n'.join(f'TXT_{n} equ {i}' for i, (n, _) in enumerate(talk)))
    out = ['TextTable:'] + [f'    dw text_{i}' for i in range(len(talk))]
    out += [f'text_{i}:\n{gfx.db(levels.pack(d))}' for i, (_, d) in enumerate(talk)]
    out += ['LogoPacked:', gfx.db(levels.pack(make_logo(glyphs, codes)))]
    write('text.asm', '\n'.join(out))
    return stats


def intel_hex(app):
    """write the app as "intel hex", an ancient way to put bytes in a text file, which is
    what TI's files use inside. every line has a length, an address, the bytes, and a
    checksum.
    """
    def record(addr, kind, data):
        """one line of it."""
        raw = bytes((len(data), addr >> 8, addr & 255, kind)) + data
        return ':' + raw.hex().upper() + f'{-sum(raw) & 255:02X}\r\n'
    out = []
    for n, page in enumerate(app[i:i + PAGE] for i in range(0, len(app), PAGE)):
        out.append(record(0, 2, bytes((0, n))))
        for i in range(0, len(page), 32):
            out.append(record(PAGE + i, 0, bytes(page[i:i + 32])))
    return ''.join(out) + ':00000001FF'


def make_8xk(app, name):
    """wrap the app in TI's file format: a header that says "this is an app called sumopls",
    then the hex.
    """
    body = intel_hex(app).encode('ascii')
    # version 1.1, then "it's hex inside", and the date, month first. the 23 and the 24 are
    # unused space that has to be there. 73h is a TI-83+ and 24h means it's an app.
    head = b'**TIFL**' + bytes((1, 1, 0x01, 0x88)) + bytes((0x12, 0x13, 0x20, 0x26))
    head += bytes((len(name),)) + name.encode().ljust(8, b'\0') + bytes(23) + bytes((0x73, 0x24)) + bytes(24)
    return head + len(body).to_bytes(4, 'little') + body


def fill_in(template, parts, symbols):
    """take one of the pages in player/ and paste things into it. parts says what goes where, and
    the emulator and the script that both pages share are always in there. so is where the game
    keeps its career, because the pages save that.

    the marks look like /*CORE*/. if one's missing in the page, something's been renamed and we
    say so, instead of making a page that doesn't work.
    """
    def read(name):
        return open(path('player', name), encoding='utf-8').read()
    html = read(template)
    career = ', '.join(str(symbols[n]) for n in ('SaveData', 'SAVE_SIZE', 'SAVE_MAGIC'))
    for mark, value in {'CORE': read('ti83plus.js'), 'PLAY': read('play.js'), 'CAREER': career, **parts}.items():
        if f'/*{mark}*/' not in html:
            raise ValueError(f'there is no /*{mark}*/ in player/{template}')
        html = html.replace(f'/*{mark}*/', value)
    return html


def make_player(app, symbols):
    """make build/play.html, the page with the real OS. one file, nothing to load, works when you
    double click it. the ROM and the app go in as base64.

    no ROM, no player. in that case we just skip it. otherwise you get the page back, because the
    gifs need it as well.
    """
    rom_path = path('ti83plus.rom')
    if not os.path.exists(rom_path):
        return None
    rom = open(rom_path, 'rb').read()
    html = fill_in('template.html', {'ROM': base64.b64encode(rom).decode(), 'APP': base64.b64encode(app).decode()}, symbols)
    write('play.html', html)
    return html


# who's in the crowd on the web page, and which numbers in the calculator's memory it looks at.
CROWD = ('P_STAND', 'P_WIN', 'GYOJI', 'ONIGIRI1', 'DUCK1', 'CAT', 'DARUMA1', 'ZABUTON1')
WATCH = ('ShakeTimer', 'PlCombo', 'Progress', 'Wins', 'Losses', 'Coins', 'Tablets', 'Stars', 'Cups', 'Wish',
         'Room', 'BossHp', 'PlInvuln', 'PlState', 'ShowCount')


def make_music(symbols):
    """everything the page needs to make some noise: the two scripts, the tunes, the names of all
    rooms and speech boxes, and where in the game the routines are that player/ears.js listens to.

    that file has a list of them, one per line, with the name in quotes. if one of them isn't in
    the game any more, somebody's renamed it, and we'd rather hear about it now than wonder later
    why he doesn't make a noise when he jumps.
    """
    ears = open(path('player', 'ears.js'), encoding='utf-8').read()
    heard = re.findall(r"^  '([\w.]+)': \(\) =>", ears, re.M)
    gone = [n for n in heard if n not in symbols]
    if gone:
        raise ValueError(f'player/ears.js listens to {gone[0]}, but there is no such thing in the game')
    rooms = {v: n[5:] for n, v in symbols.items() if n.startswith('ROOM_')}
    talk = {v: n[4:] for n, v in symbols.items() if n.startswith('TXT_')}
    songs = music.load_songs(path('music', 'songs.txt'), rooms.values())
    short = {'separators': (',', ':')}
    return {'BAND': open(path('player', 'band.js'), encoding='utf-8').read(), 'EARS': ears, 'SONGS': json.dumps(songs, **short),
            'PLACES': json.dumps({n: symbols[n] & 0xFFFF for n in heard}, **short), 'ROOMS': json.dumps(rooms, **short),
            'TALK': json.dumps(talk, **short)}


def make_web(pages, app_file, symbols):
    """make build/web/, the page for everybody. there's no ROM in it, player/standin.js does what
    the OS would do.

    the game in there is the same, down to the byte, except for two things it doesn't need. the
    header is only for the OS, and it has a signature by TI in it. our own signature isn't in
    there either, nobody's going to check.

    the page also gets our letters, a few people from the game to sit around the ring, and a band.
    """
    app = bytearray(b''.join(bytes(p).ljust(PAGE, b'\xFF') for p in pages))
    app[:128] = bytes(128)
    codes, glyphs = text.load_font(path('art', 'font.txt'))
    pics = {p.name: p.finish().rows for p in gfx.load(path('art', 'sprites.txt')) if p.name in CROWD}
    art = {'font': {ch: glyphs[n] for ch, n in codes.items()}, 'who': pics}
    terms = open(path('LICENSE'), encoding='utf-8').read()
    html = fill_in('web.html', {
        'STANDIN': open(path('player', 'standin.js'), encoding='utf-8').read(), 'LICENSE': terms.strip(),
        'APP': base64.b64encode(app).decode(), 'ART': json.dumps(art, separators=(',', ':')),
        'WATCH': json.dumps({n: symbols[n] & 0xFFFF for n in WATCH}), 'RANKS': json.dumps(RANKS), **make_music(symbols)}, symbols)
    os.makedirs(os.path.join(BUILD, 'web'), exist_ok=True)
    write(os.path.join('web', 'index.html'), html)
    write(os.path.join('web', 'sumopls.8xk'), app_file)
    write(os.path.join('web', 'LICENSE.txt'), terms.strip())  # has to come along wherever the game goes
    return html


# what goes into the zip as source. we only take folders we know and kinds of files we know, so
# a ROM, an emulator or whatever your editor leaves behind can't sneak in and end up on ticalc.
SOURCE_FILES = ['LICENSE', 'README.md', 'build.bat']
SOURCE_FOLDERS = ['art', 'docs', 'levels', 'music', 'player', 'src', 'tests', 'text', 'ticalc', 'tools']
SOURCE_KINDS = ('.asm', '.bat', '.html', '.js', '.md', '.py', '.txt')


def make_zip(app_file):
    """the zip for ticalc.org. the app and the readme are right at the top, so nobody has to look
    for them, and everything you need to build it yourself is in source/.

    it always has the same name. ticalc wants that when you upload a newer version.
    """
    files = list(SOURCE_FILES)
    for folder in SOURCE_FOLDERS:
        for where, _, names in os.walk(path(folder)):
            files += [os.path.relpath(os.path.join(where, n), ROOT) for n in names if n.endswith(SOURCE_KINDS)]
    out = path('ticalc', 'sumopls.zip')
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        z.writestr('sumopls.8xk', app_file)
        z.write(path('ticalc', 'readme.txt'), 'readme.txt')
        for name in sorted(files):
            z.write(path(name), 'source/' + name.replace(os.sep, '/'))
    return f'ticalc/sumopls.zip, {os.path.getsize(out) // 1024} KB, {len(files)} source files'


def make_gifs(page, symbols):
    """make the four gifs in build/gifs/, and say how that went. if there's something wrong with
    one of them you still get the game, it's only pictures.
    """
    browser = gifs.find_browser()
    if not page or not browser:
        return 'skipped (' + ('no edge or chrome' if page else 'no ti83plus.rom') + ')'
    harness = open(path('tests', 'harness.js'), encoding='utf-8').read()
    scenes = open(path('tools', 'gifs.js'), encoding='utf-8').read()
    try:
        movies = gifs.film(browser, page, harness, scenes, {k: v & 0xFFFF for k, v in symbols.items() if '.' not in k})
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        return f'failed. {exc}'
    os.makedirs(os.path.join(BUILD, 'gifs'), exist_ok=True)
    said = []
    for name, (good, frames) in movies.items():
        data = gifs.make_gif(frames)
        write(os.path.join('gifs', name + '.gif'), data)
        said.append(f'{name} {len(data) // 1024} KB' + ('' if good else " (went wrong! he needs new buttons, see tools/gifs.js)"))
    return ', '.join(said)


def main():
    """do all of it, in the order from the top of this file, and say how full the pages are."""
    os.makedirs(BUILD, exist_ok=True)
    stats = generate()
    asm = Assembler()
    pages = asm.assemble(path('src', 'main.asm'))
    used = [len(pages[n]) for n in sorted(pages)]
    used[-1] += sign.ROOM                           # the signature goes at the end of the last page
    signed = sign.sign([pages[n] for n in sorted(pages)])
    app = signed.ljust(len(pages) * PAGE, b'\xFF')  # all of the last page, the way it'll be in flash
    write('sumopls.bin', app)
    app_file = make_8xk(signed, NAME)
    write('sumopls.8xk', app_file)
    write('symbols.txt', '\n'.join(f'{v & 0xFFFF:04X} {k}' for k, v in sorted(asm.symbols.items(), key=lambda kv: kv[1])
                                   if '.' not in k))
    for n, size in enumerate(used):
        print(f'page {n}: {size:5d} bytes used, {PAGE - size:5d} free')
    print('rooms:', ', '.join(f'{n} {w}' for n, w, _ in stats))
    print('signed: yes, with key 0104')
    web = make_web([pages[n] for n in sorted(pages)], app_file, asm.symbols)
    print('web page: build/web/index.html,', len(web) // 1024, 'KB')
    page = make_player(app, asm.symbols)
    print('player:', 'build/play.html' if page else 'skipped (no ti83plus.rom)')
    print('ticalc:', make_zip(app_file))
    print('gifs:', make_gifs(page, asm.symbols))


if __name__ == '__main__':
    try:
        main()
    except (AsmError, ValueError) as exc:
        sys.exit(f'error: {exc}')
