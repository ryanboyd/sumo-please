"""turns text/dialogue.txt and art/font.txt into bytes.

letters get stored as their place in our font, not as ascii. the game can draw them
right away then, and it doesn't need a table to translate.
"""
import os

# how much fits in a speech box.
WIDTH, LINES = 22, 3
# special codes in the text. Dialog in src/ui.asm knows what they mean.
NUMBER, PAGE, LINE, END = 0xFC, 0xFD, 0xFE, 0xFF
# the credits put every line in the middle of the screen, and for that the game has to count
# letters. so we leave those alone when we squash the text.
PLAIN = 'CAST'


def load_font(path):
    """read the font. every line is a letter and then its 15 pixels, 3 across and 5 down, all
    in a row. a space is number 0 and doesn't need to be drawn.
    """
    glyphs, codes = [[0] * 5], {' ': 0}
    for row in open(path, encoding='utf-8').read().splitlines():
        if not row.strip():
            continue
        codes[row[0]] = len(glyphs)
        glyphs.append([int(row[1 + i * 3:4 + i * 3].replace('.', '0').replace('#', '1'), 2) << 1 for i in range(5)])
    return codes, glyphs


def encode(codes, text):
    """text to font numbers. we only have upper case, so everything gets turned into that. if
    there's a letter we haven't drawn yet, we stop and say which one. a * isn't a letter, the
    game puts a number there.
    """
    try:
        return [NUMBER if c == '*' else codes[c] for c in text.upper()]
    except KeyError as exc:
        raise ValueError(f'no letter {exc} in the font (in {text!r})')


def wrap(paragraph):
    """break text into lines that fit. if there's a line break in the file we leave it, because
    sometimes you want one.
    """
    out = []
    for line in paragraph.split('\n'):
        cur = ''
        for word in line.split():
            # a * can turn into three digits, so we count it as three letters
            if cur and len((cur + ' ' + word).replace('*', '***')) > WIDTH:
                out.append(cur)
                cur = word
            else:
                cur = f'{cur} {word}'.strip()
        out.append(cur)
    return out


def load_dialogue(path, codes):
    """read all the dialogue. `@NAME` starts a new one, and an empty line starts a new box. if
    somebody has more to say than fits into three lines, it just goes on in another box.
    """
    entries, name, body = [], None, []

    def flush():
        """we've reached the end of one: cut it into boxes and lines, and turn it into bytes."""
        if name is None:
            return
        pages = []
        for para in '\n'.join(body).strip('\n').split('\n\n'):
            lines = wrap(para)
            pages += [lines[i:i + LINES] for i in range(0, len(lines), LINES)]
        data = []
        for p, page in enumerate(pages):
            if p:
                data.append(PAGE)
            for i, line in enumerate(page):
                if i:
                    data.append(LINE)
                data += encode(codes, line)
        entries.append((name, bytes(data + [END])))
    for line in open(path, encoding='utf-8').read().splitlines():
        if line.startswith(';'):
            continue
        if line.startswith('@'):
            flush()
            name, body = line[1:].strip(), []
        else:
            body.append(line)
    flush()
    return entries


def squash(entries, first):
    """make the dialogue smaller. we look for the two numbers that are next to each other the most
    often, and give that pair a number of its own. then again, and the new numbers can be in a
    pair as well. after a few rounds there's one for "the " and one for "you", and it goes on
    until we're out of numbers or it isn't worth it any more.

    first is the first number that isn't a letter. what comes back is the smaller dialogue, and
    the list of pairs. Say in src/ui.asm puts it back together.
    """
    texts = [(name, list(data)) for name, data in entries]
    work = [data for name, data in texts if not name.startswith(PLAIN)]
    pairs = []
    for code in range(first, NUMBER):
        count = {}
        for data in work:
            for pair in zip(data, data[1:]):
                if max(pair) < NUMBER:             # the special codes have to stay where they are
                    count[pair] = count.get(pair, 0) + 1
        # if there's a tie we take the smaller one. it doesn't matter which, but then it comes out
        # the same every time.
        best = min(count, key=lambda pair: (-count[pair], pair), default=None)
        if best is None or count[best] < 4:        # it costs 2 bytes to write a pair down
            break
        pairs.append(best)
        for data in work:
            i = 0
            while i < len(data) - 1:
                if (data[i], data[i + 1]) == best:
                    data[i:i + 2] = [code]
                i += 1
    return [(name, bytes(data)) for name, data in texts], bytes(half for pair in pairs for half in pair)
