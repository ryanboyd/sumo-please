# Writing music

All the music is in `songs.txt`. Only the web page plays it. A calculator has no speaker, and it wouldn't have any time left for music anyway.

It's plain text, like the rooms. Here's a small tune:

    @LUNCH speed=120 rooms=HUB,YARD
    play A A B
    [A]
    reed   c5 - e5 g5 . g5 e5 - | d5 - - - . . . .
    tuba   c3 . g2 . c3 . g2 . | g2 . d2 . g2 . . .
    drums  K.t.K.tt
    [B]
    reed   a4 - c5 - e5 - - -

`@NAME` starts a tune. After the name you can put a few settings.

`speed` is how many beats there are in a minute. 90 is a stroll, 160 is a boss.

`beats` is how many beats a bar has. It's 4 if you don't say anything, and 3 is a waltz.

`swing` is how late the second half of every beat comes. 50 is straight, and 60 to 66 makes it bounce.

`rooms` says where it plays. These are the names from `levels/rooms.txt`. A room without a tune is silent.

`once` is for jingles. They play one time, and the music waits for them. When they play is decided in `player/ears.js`.

## The parts

A tune is made of parts, and the line with `play` says in which order they go. After the last one it starts over. `B+2` plays part B two half steps higher, and `B-3` three lower.

Every line in a part is one instrument. `|` goes between two bars. If a line gets too long, go on in the next one and start that with a `|`.

If one instrument has fewer bars than the others, it starts over until they're done. So you only have to write one or two bars of drums.

## The notes

`c4` is the C in the middle of a piano, and `c5` is the one above it. `c#4` is a half step higher, and `bb4` is a B flat. `c4+e4` is both at once.

`-` holds the note before it. `.` is silence.

All the steps in a bar are the same length. With 8 steps in a bar of 4 beats, each one is half a beat. You can also use 1, 2, 4, or 16, and every bar can be different.

## Who can play

    reed    the loud one, for melodies
    flute   the soft one, also for melodies
    shami   a shamisen, thin and twangy
    koto    softer strings, for the background
    bell    high and sparkly
    tuba    the bass
    drums   see below

Drums don't have notes, they have letters. They don't need spaces between them:

    K   the big taiko
    k   the small one
    t   the tight one
    c   two pieces of wood
    h   something metal
    s   a snare

The instruments are at the top of `player/band.js`, with a few numbers each. You can change those too.

## If something's wrong

The build checks every bar. If one has the wrong number of steps, or there's a note that doesn't exist, it tells you which tune, which part, and which bar.

It can't tell you if it sounds good. You'll have to listen to it.
