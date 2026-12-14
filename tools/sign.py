"""signs the app, so a real calculator takes it.

a TI-83+ only installs apps with a digital signature. for free apps TI gave everybody the
key, number 0104, it came with their developer kit in 2001. so this isn't a trick, it's how
it's supposed to work. there used to be separate programs for it (TI's own, and rabbitsign),
but it's only a bit of math and python is good with big numbers, so we do it ourselves.

the math is called a rabin signature, and it goes like this. we take the MD5 of the app, which
is one number that changes completely if a single byte of the app does. then we find another
number that gives the first one if you square it (modulo N). finding that square root is only
possible if you know P and Q, the two primes that make N. checking it is easy, you just square
it, and N is all you need for that. the calculator has N.
"""
import hashlib

# key 0104. the calculator writes numbers back to front, and so does TI's key file.
P = int.from_bytes(bytes.fromhex('5B2E54E9B5C1FE26CE93261478D3873F3FC41BFFF1F5F934D7A5793A43C1C21C'), 'little')
Q = int.from_bytes(bytes.fromhex('97F7707B94079B73858720BF6D4909AB3BEDA1BA9B93112B041340A16ED597B604'), 'little')
N = P * Q

PAGE = 0x4000
ROOM = 96  # how much we add to the end: the signature is 69 bytes at most, and the rest is FFs

# only a quarter of all numbers have a square root here. so there are four ways to change the
# number a little, exactly one of them always works, and we write down which one it was.
TWISTS = (-2, -1, 1, 2)


def number(app):
    """the number we're signing: the MD5 with a 1 stuck to the end, so it can't be zero."""
    return int.from_bytes(hashlib.md5(app).digest(), 'little') * 256 + 1


def signature(app):
    """work out the signature for these bytes, and wrap it up the way the OS wants it."""
    for twist, factor in enumerate(TWISTS):
        want = number(app) * factor % N
        # the square roots for P and for Q by themselves. there's a shortcut for primes like
        # these two, where you get 3 if you divide by 4.
        a, b = pow(want, (P + 1) // 4, P), pow(want, (Q + 1) // 4, Q)
        if (a * a - want) % P or (b * b - want) % Q:
            continue                                  # no root for this one, try the next twist
        root = ((a - b) * pow(Q, -1, P) % P) * Q + b  # and one number that's right for both
        size = (root.bit_length() + 7) // 8
        # a field of type 022D with the root in it, then the twist: how many bytes, and which
        return b'\x02\x2D' + bytes((size,)) + root.to_bytes(size, 'little') + (bytes((1, twist)) if twist else b'\0')
    raise ValueError('this can not be signed, and that can not happen')


def check(app):
    """is this app signed properly? it's what the calculator does before it lets you in.
    app is all of it, with the signature.
    """
    end = 6 + int.from_bytes(app[2:6], 'big')         # the header says where the signature starts
    if app[:2] != b'\x80\x0F' or app[end:end + 2] != b'\x02\x2D':
        return False
    size = app[end + 2]
    root = int.from_bytes(app[end + 3:end + 3 + size], 'little')
    twist = app[end + 4 + size] if app[end + 3 + size] else 0
    return twist < 4 and root * root % N == number(app[:end]) * TWISTS[twist] % N


def sign(pages):
    """take the pages from the assembler and give back the finished app in one piece: every
    page but the last filled up to 16 KB, the right length in the header, and signed.

    real calculators have a few quirks, so we look out for those as well.
    """
    app = bytearray(b''.join(bytes(p).ljust(PAGE, b'\xFF') for p in pages[:-1]) + bytes(pages[-1]))
    if len(app) % 64 == 55:                           # some of them get the MD5 wrong for this length
        app.append(0)
    if len(app) + ROOM > len(pages) * PAGE:           # the signature has to be on the last page, in one piece
        raise ValueError(f'the last page is too full, the signature needs {ROOM} bytes')
    for n in range(len(pages)):                       # the OS thinks a page that starts with FF is empty
        if app[n * PAGE] == 0xFF:
            raise ValueError(f'page {n} must not start with an FF')
    app[2:6] = (len(app) - 6).to_bytes(4, 'big')      # how long we are, without this field and the signature
    app += signature(app).ljust(ROOM, b'\xFF')
    if not check(app):
        raise ValueError('the signature came out wrong')
    return bytes(app)
