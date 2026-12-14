"""turns levels/rooms.txt into bytes.

levels/README.md explains how to draw a room. every room becomes two pieces of data:
  details   the theme, the width, where you start, the doors, and who lives there
  map       one byte for every tile, column by column
LoadRoom in src/room.asm is the other side of this. if you change the order of something
here, change it there too.
"""
# letters that put somebody in the room, and their ET_ number from src/constants.asm.
TYPES = {'a': 1, 'b': 2, 'z': 3, 'd': 4, 's': 5, 'l': 6, 'g': 7, 'r': 8, 'n': 9, 'p': 20}
# X is the boss. which one depends on `boss=` in the room's first line.
BOSSES = {1: 16, 2: 17, 3: 18, 4: 19}
# letters that are a tile you can stand on, break, pick up or get hurt by. {t} is the
# theme, so a platform looks right in every world.
TILES = {'=': 'PLAT{t}', 'B': 'BALE', 'C': 'CRATE', 'I': 'IRON', 'O': 'DRUM', '<': 'BELT_L',
         '>': 'BELT_R', 'o': 'COIN', 'F': 'FOOD', 'T': 'TABLET', 'R': 'ROPE', 'S': 'SIGN',
         '*': 'STAR', 'G': 'GRUDGE', 'V': 'GATE'}
# letters that are only there to look nice. where there's two names, the second one goes
# below the first.
SCENERY = {'c': ['CLOUD'], 'M': ['FUJI'], 'h': ['ROOF', 'HOUSE'], 't': ['TORII'], 'i': ['LANTERN'],
           ',': ['GRASS'], 'y': ['BAMBOO'], '%': ['STEAM'], 'w': ['TILE_WALL'], 'u': ['BUCKET'],
           'k': ['PAN'], 'f': ['SHELF'], ':': ['PILLAR']}
# scenery that has to stand on something. the rest can hang wherever it wants.
STANDING = 'Mht,u'
MAX_SPAWNS, MAX_DOORS = 48, 6  # the game only has room for this many


class Room:
    """a room while we're still reading it."""
    def __init__(self, name, opts):
        """opts is what's behind the name, like theme=2 or needs=1. people are the numbers behind
        `people`, and links says where the doors go.
        """
        self.name = name
        self.theme = int(opts.get('theme', 1))
        self.needs = int(opts.get('needs', 0))
        self.tablet = int(opts.get('tablet', 0))
        self.star = int(opts.get('star', 0))
        self.move = int(opts.get('move', 0))
        self.boss = int(opts.get('boss', 0))
        self.numbers = int(opts.get('numbers', 0))
        self.blocks, self.links, self.people = [[]], {}, []

    def finish(self):
        """put the blocks next to each other, and find the marks (1 to 6 for doors, P for the
        start).
        """
        rows = [''] * 8
        for n, b in enumerate(b for b in self.blocks if b):
            if len(b) != 8:
                raise ValueError(f'{self.name}: block {n + 1} has {len(b)} rows')
            width = max(map(len, b))
            rows = [r + line.ljust(width) for r, line in zip(rows, b)]
        self.rows, self.width = rows, len(rows[0])
        if not 12 <= self.width <= 250:
            raise ValueError(f'{self.name}: {self.width} columns')
        self.marks = {ch: (x, y) for y, r in enumerate(rows) for x, ch in enumerate(r) if ch in '123456P'}


def load(path):
    """read the file. line by line, and the first character tells us what kind of line it is."""
    rooms = []
    for no, line in enumerate(open(path, encoding='utf-8').read().splitlines(), 1):
        if line.startswith(';'):
            continue
        if line.startswith('@'):
            name, *opts = line[1:].split()
            rooms.append(Room(name, dict(o.split('=') for o in opts)))
        elif line.startswith('|'):
            rooms[-1].blocks[-1].append(line[1:].split('|')[0])
        elif not line.strip():
            if rooms and rooms[-1].blocks[-1]:
                rooms[-1].blocks.append([])
        elif '>' in line:                         # 1 > ROOM:3
            mark, target = (s.strip() for s in line.split('>'))
            rooms[-1].links[mark] = target.split(':')
        elif line.startswith('people'):           # who the n's are, left to right
            rooms[-1].people = [int(v) for v in line.split()[1:]]
        else:
            raise ValueError(f'{path}:{no}: {line!r}')
    for r in rooms:
        r.finish()
    return rooms


def pack(data):
    """squash some bytes. Unpack in src/blit.asm undoes it.

    three or more of the same in a row become two bytes: how many (+ 125), and which.
    everything else is copied as it is, with the length in front. a 0 is the end. it's a
    very simple way to do it, but rooms are mostly sky, so it works really well.
    """
    out, i, lit = bytearray(), 0, bytearray()

    def flush():
        """write out what we've collected so far that didn't repeat."""
        while lit:
            n = min(127, len(lit))
            out.append(n)
            out.extend(lit[:n])
            del lit[:n]
    while i < len(data):
        n = 1
        while i + n < len(data) and data[i + n] == data[i] and n < 130:
            n += 1
        if n >= 3:
            flush()
            out += bytes((n + 125, data[i]))
            i += n
        else:
            lit.append(data[i])
            i += 1
    flush()
    return bytes(out + b'\0')


def check_overlaps(room, ids):
    """stop if something in this room covers something else.

    there's one tile per spot and no layers. so if a platform runs into a door, the door has a
    hole in it, and if there's grass in front of a house, there's a square missing from the
    house. it's easy to do by accident, because in the text file a door is one letter and not
    3x3. we had about a dozen of these before we let the computer look for them.
    """
    used = {}

    def take(what, x, y, w=1, h=1):
        """claim some tiles, or complain if somebody's there already."""
        for spot in ((x + dx, y + dy) for dy in range(h) for dx in range(w)):
            if not (0 <= spot[0] < room.width and 0 <= spot[1] < 8):
                raise ValueError(f'{room.name}: {what} at {x},{y} sticks out of the room')
            if spot in used:
                raise ValueError(f'{room.name}: {what} and {used[spot]} are both at {spot[0]},{spot[1]}')
            used[spot] = what

    for y, row in enumerate(room.rows):
        for x, ch in enumerate(row):
            if ch in SCENERY:
                yy = y
                for name in SCENERY[ch]:
                    _, w, h = ids[name]
                    take(name, x, yy, w, h)
                    yy += h
                if ch in STANDING and any(c not in '#=BCI' for c in room.rows[yy][x:x + w]):
                    raise ValueError(f'{room.name}: {name} at {x},{y} has nothing to stand on')
            elif ch in '123456':
                take('door ' + ch, x - 1, y - 2, 3, 3)
                if y < 3:
                    raise ValueError(f'{room.name}: door {ch} has its top behind the status bar')
            elif ch in TILES or ch in '#~^':
                take(repr(ch), x, y)
    # a friend is two tiles high and stands in the middle of his letter, so he reaches halfway
    # into the ones next to it. his head shouldn't be in a platform.
    for y, row in enumerate(room.rows):
        for x, ch in enumerate(row):
            if ch != 'n':
                continue
            for spot in ((x + dx, y - dy) for dy in (0, 1) for dx in (-1, 0, 1)):
                if used.get(spot, '')[:1] in ("'", 'd'):
                    raise ValueError(f'{room.name}: the friend at {x},{y} is stuck in {used[spot]}')


def compile_room(room, rooms, ids):
    """make the two pieces of data for a room.

    scenery goes in first, then the doors, then we go through the other letters one by one.
    nothing's allowed to cover anything else, check_overlaps makes sure of that. we check a lot of things on the
    way, like doors that go nowhere and letters we don't know, since it's a lot nicer to
    hear about it here than to find out in the game.
    """
    check_overlaps(room, ids)
    if sum(r.count('*') for r in room.rows) != (1 if room.star else 0):
        raise ValueError(f'{room.name}: the star and the star= do not match')
    W, rows = room.width, room.rows
    grid = [[0] * 8 for _ in range(W)]

    def at(x, y):
        """the letter at some spot, or a space if it's outside of the room."""
        return rows[y][x] if 0 <= x < W and 0 <= y < 8 else ' '

    def tile(name):
        """the number of a tile."""
        if name not in ids:
            raise ValueError(f'{room.name}: no tile {name}')
        return ids[name][0]

    for y in range(8):                             # scenery
        for x in range(W):
            names, yy = SCENERY.get(rows[y][x]), y
            for name in names or ():
                base, w, h = ids[name]
                for dy in range(h):
                    for dx in range(w):
                        if x + dx < W and yy + dy < 8:
                            grid[x + dx][yy + dy] = base + dy * w + dx
                yy += h
    # doors are scenery too, really. they're three tiles wide and three high, and the mark is
    # the one at the bottom in the middle.
    for mark, (x, y) in room.marks.items():
        if mark == 'P':
            continue
        for dy in range(3):
            for dx in range(3):
                grid[x - 1 + dx][y - 2 + dy] = tile('DOOR') + dy * 3 + dx
        # at home they have a number on the curtain. 5 and 6 have a picture, for the yard and
        # the ring
        if room.numbers or mark in '56':
            grid[x][y - 2] = tile('DOOR_' + mark)
    spawns, people = [], list(room.people)
    for x in range(W):
        for y in range(8):
            ch = rows[y][x]
            if ch in ' P123456' or ch in SCENERY:
                continue
            # ground looks different at the top than it does further down, so we check what's above it
            if ch == '#':
                grid[x][y] = tile(('FILL' if at(x, y - 1) == '#' else 'TOP') + str(room.theme))
            elif ch == '~':
                grid[x][y] = tile('DEEP' if at(x, y - 1) == '~' else 'WATER')
            # the same letter is fire in the kitchen and spikes everywhere else
            elif ch == '^':
                grid[x][y] = tile('FLAME' if room.theme == 3 else 'SPIKE')
            elif ch in TILES:
                grid[x][y] = tile(TILES[ch].format(t=room.theme))
            elif ch == 'X':
                spawns.append((x, y, BOSSES[room.boss], 0))
            elif ch in TYPES:
                who = people.pop(0) if ch == 'n' else 0
                spawns.append((x, y, TYPES[ch], who))
            else:
                raise ValueError(f'{room.name}: unknown {ch!r} at {x},{y}')
    if people:
        raise ValueError(f'{room.name}: {len(people)} people left over')
    doors = []
    names = [r.name for r in rooms]
    for mark in sorted(m for m in room.marks if m != 'P'):
        if mark not in room.links:
            raise ValueError(f'{room.name}: door {mark} goes nowhere')
        target, place = room.links[mark]
        dest = rooms[names.index(target)]
        doors.append((*room.marks[mark], names.index(target), *dest.marks[place]))
    if len(doors) > MAX_DOORS or len(spawns) > MAX_SPAWNS:
        raise ValueError(f'{room.name}: {len(doors)} doors, {len(spawns)} spawns')
    start = room.marks.get('P') or room.marks['1']
    info = [room.theme, W, *start, len(doors), *(v for d in doors for v in d),
            len(spawns), *(v for s in spawns for v in s)]
    return bytes(info), bytes(t for col in grid for t in col)


def build(paths, ids, db):
    """all the rooms, as assembler source: the ROOM_ numbers, the table of where they are, the
    rooms themselves, and a few little tables. RoomNeeds says how many bosses you have to beat to
    get in, RoomTablets which tablet is in there, and RoomStars which star. StarNeeds goes by
    star, and says how many bosses it takes until you know the move for it. those go on page 0
    with the code, because the game looks at them when you walk through a door.
    """
    rooms = [r for p in paths for r in load(p)]
    equ = [f'ROOM_{r.name} equ {i}' for i, r in enumerate(rooms)]
    table, body, stats = ['RoomTable:'], [], []
    for i, r in enumerate(rooms):
        info, tiles = compile_room(r, rooms, ids)
        a, b = pack(info), pack(tiles)
        stats.append((r.name, r.width, len(a) + len(b)))
        table.append(f'    dw room_{i}_info, room_{i}_map')
        body.append(f'room_{i}_info:\n{db(a)}\nroom_{i}_map:\n{db(b)}')
    tablets = [1 << (r.tablet - 1) if r.tablet else 0 for r in rooms]
    stars = [1 << (r.star - 1) if r.star else 0 for r in rooms]
    moves = {r.star: r.move for r in rooms if r.star}
    if sorted(moves) != list(range(1, 9)):
        raise ValueError(f'there should be one room for each star from 1 to 8, but we have {sorted(moves)}')
    tables = ''.join(f'{name}:\n{db(bytes(data))}\n' for name, data in (
        ('RoomNeeds', [r.needs for r in rooms]), ('RoomTablets', tablets), ('RoomStars', stars),
        ('StarNeeds', [moves[n] for n in range(1, 9)])))
    return '\n'.join(equ), '\n'.join(table + body), tables, stats, rooms
