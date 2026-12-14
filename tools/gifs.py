"""makes the animated gifs, for places like ticalc.org.

    build/gifs/title.gif         the title screen
    build/gifs/platforming.gif   running and jumping
    build/gifs/salt.gif          throwing salt at everybody
    build/gifs/boss.gif          the first boss

tools/build.py does this at the end, every time. so they always show the game as it is now.

the game has to run for this, and our emulator is made for a browser. so we start one that
you can't see, give it the same page you play on, and have it play a few scenes (they're in
gifs.js, next to this). it sends back the pictures, and the rest happens here.

no browser, no gifs. then we skip it and the rest still gets built.

they look like the ones wabbitemu records, because that's what people know. twice the size of
the screen, the same green, and every picture only has what's different from the one before.
"""
import base64
import json
import os
import shutil
import subprocess
import tempfile

W, H, SCALE = 96, 64, 2
# white, light, dark and black, the way wabbitemu mixes them: the color of the empty LCD, and
# black is a sixth of it. want them plain gray? it's 255, 170, 85 and 0, three times each.
LIGHT, SHADES = (0x9E, 0xAB, 0x88), 4
PALETTE = [tuple(round(c / 6 + (c - c / 6) * (1 - i / (SHADES - 1))) for c in LIGHT) for i in range(SHADES)]
SAME = SHADES  # one more color, and that one's see-through
# how long each picture stays, in hundredths of a second. gifs can't do 15 a second exactly, but
# on average this does.
DELAYS = (7, 7, 6)

BROWSERS = [
    r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
    r'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
    r'C:\Program Files\Google\Chrome\Application\chrome.exe',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
]


def find_browser():
    """edge, chrome or chromium, whichever we find first. firefox can't do the trick we need."""
    for name in ('google-chrome', 'chromium', 'chromium-browser', 'microsoft-edge'):
        if shutil.which(name):
            return shutil.which(name)
    return next((b for b in BROWSERS if os.path.exists(b)), None)


def film(browser, page, harness, scenes, symbols):
    """play all the scenes. gives back {name: (did it go well, [pictures])}, and a picture is
    one byte per pixel, 0 to 3.

    page is the finished play.html. we hang the tests and the scenes on the end, and when
    they're done they throw everything else off the page and leave a piece of JSON. with
    --dump-dom the browser waits for that, prints the page and quits.
    """
    html = page + f"""
<script>{harness}</script>
<script>T.sym = {json.dumps(symbols)};
{scenes}
let result; try {{ result = recordAll(); }} catch (e) {{ result = {{ error: String(e.stack || e) }}; }}
document.documentElement.innerHTML = '<body><pre id="gifs"></pre>';
document.getElementById('gifs').textContent = 'GIFS' + JSON.stringify(result) + 'DONE';
</script>"""
    tmp = tempfile.mkdtemp(prefix='sumopls-')
    try:
        file = os.path.join(tmp, 'film.html')
        with open(file, 'w', encoding='utf-8') as fh:
            fh.write(html)
        url = 'file:///' + file.replace(os.sep, '/').lstrip('/') + '#test'
        # its own profile, so it doesn't care whether you have the same browser open
        run = subprocess.run([browser, '--headless=new', '--disable-gpu', '--no-first-run', '--disable-extensions',
                              '--user-data-dir=' + os.path.join(tmp, 'profile'), '--dump-dom', url],
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=180)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    out = run.stdout.decode('utf-8', 'replace')
    if 'GIFS' not in out or 'DONE' not in out:
        raise ValueError('the browser came back with nothing')
    result = json.loads(out[out.index('GIFS') + 4:out.rindex('DONE')].replace('&lt;', '<').replace('&gt;', '>').replace('&amp;', '&'))
    if 'error' in result:
        raise ValueError(result['error'])
    split = [bytes((b >> 6, b >> 4 & 3, b >> 2 & 3, b & 3)) for b in range(256)]
    movies = {}
    for name, movie in result.items():
        data = b''.join(split[b] for b in base64.b64decode(movie['data']))
        movies[name] = movie['good'], [data[i:i + W * H] for i in range(0, len(data), W * H)]
    return movies


def lzw(pixels, bits):
    """squash the pixels the way gif wants it (LZW).

    the idea: whenever we see a run of pixels that's new, it gets a number, and the next time
    we only write the number. whoever reads it makes up the same numbers in the same order, so
    we never have to send the list. the numbers get longer as there are more of them, and at
    4096 we forget everything and start again.
    """
    clear, stop = 1 << bits, (1 << bits) + 1
    out, acc, filled = bytearray(), 0, 0

    def fresh():
        return {bytes((i,)): i for i in range(clear)}, bits + 1
    known, size = fresh()
    acc, filled = clear, size
    run = b''
    for p in pixels:
        more = run + bytes((p,))
        if more in known:
            run = more
            continue
        acc |= known[run] << filled
        filled += size
        number = len(known) + 2                 # the 2 are clear and stop, which aren't in known
        if number < 4096:
            known[more] = number
            if number == 1 << size:
                size += 1
        else:
            acc |= clear << filled
            filled += size
            known, size = fresh()
        while filled >= 8:
            out.append(acc & 255)
            acc, filled = acc >> 8, filled - 8
        run = bytes((p,))
    acc |= known[run] << filled
    filled += size
    # whoever reads this is one number behind us, and may have moved on to longer ones by now
    if len(known) + 2 == 1 << size and size < 12:
        size += 1
    acc |= stop << filled
    filled += size
    while filled > 0:
        out.append(acc & 255)
        acc, filled = acc >> 8, filled - 8
    return bytes(out)


def number(n):
    """two bytes, the small one first. gif does it like the z80."""
    return n.to_bytes(2, 'little')


def make_gif(frames):
    """a list of pictures -> the bytes of a gif that plays forever."""
    out = bytearray(b'GIF89a' + number(W * SCALE) + number(H * SCALE) + bytes((0xF2, 0, 0)))  # F2 = 8 colors
    for i in range(8):
        out += bytes(PALETTE[i] if i < SHADES else PALETTE[0])
    out += b'\x21\xFF\x0BNETSCAPE2.0\x03\x01\0\0\0'  # "start over at the end". netscape came up with that

    # if nothing moved, the picture before just stays longer
    shown, when = [], 0
    for i, f in enumerate(frames):
        if not shown or f != shown[-1][0]:
            shown.append([f, 0])
        shown[-1][1] += DELAYS[i % 3]

    before = None
    for f, delay in shown:
        left, top, right, bottom = 0, 0, W - 1, H - 1
        if before:
            # only the box around everything that changed, and in there only the pixels that did
            spots = [i for i in range(W * H) if f[i] != before[i]]
            left, right = min(i % W for i in spots), max(i % W for i in spots)
            top, bottom = spots[0] // W, spots[-1] // W
        big = bytearray()
        for y in range(top, bottom + 1):
            row = bytearray()
            for x in range(left, right + 1):
                i = y * W + x
                row += bytes((SAME if before and f[i] == before[i] else f[i],)) * SCALE
            big += row * SCALE
        out += b'\x21\xF9\x04' + bytes((5 if before else 4,)) + number(delay) + bytes((SAME, 0))
        out += b'\x2C' + b''.join(number(n * SCALE) for n in (left, top, right - left + 1, bottom - top + 1)) + b'\0'
        data = lzw(big, 3)
        out.append(3)
        for i in range(0, len(data), 255):
            out += bytes((len(data[i:i + 255]),)) + data[i:i + 255]
        out.append(0)
        before = f
    return bytes(out) + b'\x3B'
