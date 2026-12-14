"""turns music/songs.txt into something the web page can play.

music/README.md explains how to write a tune. what comes out is one dictionary per tune, and
player/band.js plays it. time is counted in ticks, four for every beat.

most of this file is about noticing mistakes. a bar that's one note too long doesn't look
wrong, and then it takes you an hour to find out why everything sounds drunk.
"""
import re

TICKS = 4                     # per beat
NAMES = {'c': 0, 'd': 2, 'e': 4, 'f': 5, 'g': 7, 'a': 9, 'b': 11}
# the ones in player/band.js. drums don't have notes, they have letters.
VOICES = ('reed', 'flute', 'koto', 'shami', 'bell', 'tuba')
DRUMS = 'Kktchs'


def note(name):
    """c4 is 60, and every half step is one more. a # goes up one, and a b behind the letter goes
    down one, so bb4 is b flat.
    """
    m = re.fullmatch(r'([a-g])([#b]?)([1-7])', name)
    if not m:
        raise ValueError(f"{name!r} isn't a note")
    return NAMES[m[1]] + {'#': 1, 'b': -1, '': 0}[m[2]] + 12 * (int(m[3]) + 1)


def read_voice(voice, text, bar):
    """one line of a tune, as a list of [when, how long, notes], and how many ticks it has in all.
    bar = ticks in a bar.
    """
    out = []
    bars = [b.strip() for b in text.split('|')]
    for n, words in enumerate(bars):
        steps = list(words) if voice == 'drums' else words.split()
        if not steps or bar % len(steps):
            raise ValueError(f'bar {n + 1} of the {voice} has {len(steps)} steps, and that does not fit into {bar}')
        size = bar // len(steps)
        for i, s in enumerate(steps):
            at = n * bar + i * size
            if s == '.':
                continue
            if s == '-':
                if not out or out[-1][0] + out[-1][1] != at:
                    raise ValueError(f'bar {n + 1} of the {voice}: there is nothing to hold at step {i + 1}')
                out[-1][1] += size
            elif voice == 'drums':
                if s not in DRUMS:
                    raise ValueError(f'bar {n + 1}: no drum called {s!r}')
                out.append([at, size, s])
            else:
                out.append([at, size, [note(x) for x in s.split('+')]])
    return out, len(bars) * bar


def load_songs(path, rooms):
    """read the whole file. rooms = the names of all the rooms in the game, because every tune says
    where it plays.
    """
    songs, song, part, last = {}, None, None, None
    lines = {}                # (song, part) -> [[voice, text], ...], before we know how long a bar is
    for no, raw in enumerate(open(path, encoding='utf-8').read().splitlines(), 1):
        line = raw.split(';')[0].strip()
        if not line:
            continue
        if line[0] == '@':
            name, *rest = line[1:].split()
            opts = dict(o.split('=') if '=' in o else (o, 1) for o in rest)
            unknown = set(opts) - {'speed', 'beats', 'swing', 'rooms', 'once'}
            if unknown or name in songs:
                raise ValueError(f'songs.txt line {no}: ' + (f'what is {unknown.pop()}?' if unknown else f'there are two {name}'))
            song = songs[name] = {'speed': int(opts.get('speed', 120)), 'beats': int(opts.get('beats', 4)), 'swing': int(opts.get('swing', 50)),
                                  'once': bool(opts.get('once')), 'rooms': opts['rooms'].split(',') if 'rooms' in opts else [], 'play': [], 'parts': {}}
            for r in song['rooms']:
                if r not in rooms:
                    raise ValueError(f'songs.txt line {no}: there is no room called {r}')
            part = None
        elif song is None:
            raise ValueError(f'songs.txt line {no}: this is not part of any tune')
        elif line.startswith('play '):
            for p in line.split()[1:]:
                m = re.fullmatch(r'(\w+?)([+-]\d+)?', p)
                song['play'].append([m[1], int(m[2] or 0)])
        elif line[0] == '[':
            part, last = line.strip('[]'), None
            lines[name, part] = []
        elif part is None:
            raise ValueError(f'songs.txt line {no}: which part is this?')
        elif line[0] == '|':
            last[1] += ' ' + line
        else:
            voice, text = line.split(None, 1)
            if voice not in VOICES and voice != 'drums':
                raise ValueError(f'songs.txt line {no}: nobody here plays the {voice}')
            last = [voice, text]
            lines[name, part].append(last)

    for (name, part), voices in lines.items():
        bar = songs[name]['beats'] * TICKS
        try:
            read = [(v, *read_voice(v, t, bar)) for v, t in voices]
            size = max(n for _, _, n in read)
            # somebody who has less to play starts over until the others are done. that way you
            # only have to write two bars of drums.
            for v, _, n in read:
                if size % n:
                    raise ValueError(f'the {v} has {n // bar} bars, and that does not fit into {size // bar}')
        except ValueError as exc:
            raise ValueError(f'songs.txt, {name} part {part}: {exc}')
        songs[name]['parts'][part] = {'size': size, 'voices': [[v, n, notes] for v, notes, n in read]}
    for name, s in songs.items():
        missing = {p for p, _ in s['play']} - set(s['parts'])
        if missing or not s['play']:
            raise ValueError(f'songs.txt, {name}: ' + (f'there is no part {missing.pop()}' if missing else 'it never says what to play'))
    return songs
