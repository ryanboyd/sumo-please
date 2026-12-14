# changing things

whatever you change, you build it the same way:

    python tools/build.py

(or double click `build.bat` on windows, that does the same.)

then reload `build/play.html` (or `build/web/index.html`, it's the same for both). the page notices that it's a different version and starts the game again, but you keep your career: bosses, yen, stars, all of it. only the room you were standing in is forgotten. if something's wrong, the build stops and says what and where. at the end it prints how full the three pages are, and it's worth keeping an eye on that. right now there's about 250 bytes left on page 0 (code and tiles), and about 600 each on page 1 (sprites) and page 2 (rooms and text). for page 0 it only says 16, because the tables at the end have to start on a round address. there's a gap in front of them, and new code fills that up first. that already counts the signature, which has to fit on the end of page 2. a fourth page is possible, but it costs everybody another 16 KB, so we'd rather not.

we'll start with the easy things.

## how it feels

go to "tuning" in `src/constants.asm`. walking speed, jump height, gravity, how long a charge lasts, it's all there. speeds are in hex and $0100 is one pixel per frame, so $0200 is 60 pixels a second.

change one thing at a time. they depend on each other more than you'd think. if you change how high or how far he jumps, run the route check afterwards (`tests/README.md`), because some gaps may not work any more.

## what people say

that's all in `text/dialogue.txt`, and you can just change it. it wraps by itself. one piece of dialogue can be 340 bytes at most, after squashing, and that's a lot. the build tells you if it's too long.

to give somebody something new to say, add it with a new `@NAME`, and then use it in the code with `ld a,TXT_NAME` and `call Dialog`. referees are easier. add `@HINT11` right after HINT10, and in the room write `people 19`, because a referee's number is 8 plus his hint. there's room for up to HINT15.

a `*` in the text turns into a number. put the number in TalkNumber before you call Dialog.

## what things look like

pictures are text files in `art/`, with one character for each pixel. change it, build it, done. to see them all at once, run

    python tools/gfx.py

and have a look at `sprites.png`, `bosses.png` and `tiles.png` in `build/`.

for a new sprite, add it to `sprites.txt` and use it as SPR_NAME. a 16x16 one takes 200 bytes, because we store it in both directions, so there's room for about eight more. if it's the same on both sides, write `mirror` behind the name and only draw the left half, and it takes half as much. it can't be wider than 16, or 32 for a boss, but it can be as tall as you like.

for a new tile, add it to `tiles.txt` with the attributes it should have, and give it a letter in `tools/levels.py`. if it does something, it goes in TILES, and if it's just for looks, in SCENERY. write the letter down in `levels/README.md` too, or you'll have forgotten it by next week. there can be 128 tiles.

if a tile should do something nobody's thought of yet, you'll need some code. things that happen when he stands on it go in `CheckFloor`, and things that happen when he touches it in `TouchTiles`, both in `physics.asm`.

the font is in `art/font.txt`. every line is a letter and its 15 pixels, three for each row, from top to bottom. there's no way to put a comment in that file, since any character could be a letter, the `;` included.

## a new room

draw it in `levels/rooms.txt`. `levels/README.md` has all the letters. then put a door to it in some other room, and a door back.

rooms are numbered in the order they're in the file, but nobody uses the numbers directly, so you can put it wherever it makes sense. only TITLE and HUB are mentioned by name in the code.

to look at it without walking there, use the test page:

    T.look('MYROOM', 10, 6, 4); T.draw()

and when it's finished, add its exits to `T.checks` in `tests/harness.js`, so we know if we ever break it.

## a new enemy

this one takes a few steps, because there are a few lists that have to agree with each other.

start with the sprites. most enemies have two, called NAME1 and NAME2, right after each other.

then it needs a number in `constants.asm`, with the other ET_ ones. regular enemies have to be together at the start of the list, and daruma has to be the last one of them, because some loops go "everything up to ET_DARUMA". so the new one goes in front of daruma, and everything from daruma on moves up by one.

then add a line to `EntityDefs` in `entities.asm`, in the same place in the order. for a normal enemy the flag is F_FOE. if it shouldn't be possible to charge it, it's F_FOE|F_TOUGH.

there's a second list further down in the same file, `DownSprites`, and that's what it looks like on its back after it's been charged. you don't have to draw that. `@NAME_DOWN upside NAME1` in `art/sprites.txt` takes the first picture and turns it upside down. if you put a 0 in the list, it goes flying after one charge, like the leek.

then the letter, in TYPES in `tools/levels.py`. here the numbers are written out, so fix the ones that moved, and BOSSES as well. the tests use a few of the numbers too. look for `f.t` and `opening` in `tests/harness.js`.

and now the fun part, the routine. the best way is to take one that's close and change it. the onigiri is the simplest:

    UpdateOnigiri:
        ld de,$0090             ; how fast
        call SetWalk
        call Gravity
        call FallToFloor
        call WalkEdges          ; walk, and turn around at walls and edges
        ld a,SPR_ONIGIRI1       ; switch between this picture and the next one
        ld b,4
        jr Animate

ix points at your enemy the whole time. E_TIMER and E_A are yours to use for anything. E_B too, it starts out as the height the enemy was placed at. E_STATE as well, as long as you stay below $80. getting hit, being dazed, lying on its back and hurting the hero all work by themselves. only if it flies there's something to do: being dazed or flipped drops it on the floor, so add it to the two in `WakeUp`, and have its routine go to `ClimbBack` in state 2, or it's back in the air from one frame to the next.

if it throws something, look at `ThrowShot`. if it should react when you get close, look at what the leek does with `PlayerNear`.

## changing a boss

they're in `bosses.asm`, and each one has a comment that explains what he does. most of what makes a fight hard are the timers. the little tables at the end of each boss say what happens when you bump into him, charge him, or land on him, one entry for each, with "nothing" at the start.

afterwards, let `T.plan` fight him a few times with three rice balls. if it never wins, it's too hard. the duck was like that for a while.

from the second one on, each boss can only be beaten with the move from the one before. keep it that way if you change them. the places to look at are `SaltTheDuck`, `.ontop` in the crab and `.push` in the baby. and say something about it in his speech, because nobody reads manuals.

a fifth boss would be a lot more work. there's a place in the code for four of everything: the moves, the ranks, okami-san's lines, the doors at home.

## money

a world is worth about 100 yen if you play it once, with the boss. keep that in mind when you give something a price. the tanuki's rice balls are 60, 120 and 200 (`.rice` in `story.asm`), and he gets a new one in after each boss, so you can't buy them all at once. the statue's 500, for when you don't know what to do with your money any more.

what the ring pays is at the top of the tournament in `yard.asm`. be careful with that one. you can do it as often as you want, and at first it paid 300 yen a go and opened completely after the first boss. you could buy everything in the game before the second world, and then there wasn't much of a reason to pick up coins.

use AddCoins for coins you find, because the fortune box can double those, and AddYen for prizes.

## the yard

it's all in `yard.asm`. for another wish, add a line to `.wishes` (which number to look at, and how high it has to be), make WISHES one higher, and write a `@WISH8` right after WISH7 and a `@DONE8` right after DONE7. the first one is him wishing for it, the second one is him saying what came true, and it has to make sense to somebody who did it without ever hearing the wish. whatever the wish is about has to be saved, or it's forgotten when you quit.

fortunes work the same way. `.effects` says what each of the eight does. if you want a new kind of luck, give it the next LUCK_ number, draw a third of a picture for it at the end of HUD_LUCK in `tiles.txt`, and check for it wherever it should do something.

for the ring, BOUTS is how many bouts there are, `.kinds` is who comes in what order, and the number of enemies gets worked out right after "how many?". then let the computer play it a few times with `T.tournament`, see `tests/README.md`.

the credits are CAST0 and so on in the text file, plus a line for each in `.cast`. change CAST_PAGES if you add one. the bosses have an act there instead of a picture, and the acts are right below (`.tower` and so on). all the steps of one have to add up to zero, or he wanders off the screen a bit more every time it starts over.

## the web page

that's `player/web.html`. the colors are at the top of the css, and everybody who sits at the ring is in SEATS, with what they say when you click on them. if you want somebody else in there, add their sprite to CROWD in `tools/build.py` and give them four colors in COLORS, for white, light gray, dark gray and black. three on each side is about as many as fit.

if you change how the game starts or quits, or use a new `bcall`, look at `player/standin.js` too, and run `tests/same.js`. see `tests/README.md`.

## music and noises

the tunes are in `music/songs.txt`, and `music/README.md` explains how to write one. every tune says which rooms it's for, so if you make a new room, add it to one of them or it'll be silent in there.

for a new noise, add it to NOISES at the bottom of `player/band.js`. it's made of slides (a wave that goes from one pitch to another) and hisses. then find the routine in the game where it happens, and add that to HEAR in `player/ears.js`. a label with a dot works too, like `TryCharge.go`, and that's often better, because the routine itself may start out by checking if it should do anything at all. if you rename a routine that's in there, the build stops and tells you.

## saving something new

add a variable in `constants.asm` right in front of SAVE_SIZE, after all the others, and it gets saved. in an old save file it's missing, and then it starts out as 0, so make sure that 0 means something sensible.

if you change the order or the size of what's already there, old save files are garbage. in that case change SAVE_MAGIC in `main.asm` to some other number, and they get ignored. that means starting over for everybody, so we'd rather not.

## the gifs

every build plays four short scenes and makes gifs out of them. they're at the top of `tools/gifs.js`, and two of them are just a list of buttons: `R8` is right for 8 frames, `RJ7` is right and jump for 7, and `S2` throws salt.

if you change how he moves, or something in one of those rooms, he may run into an enemy he used to jump over. then the build says that one went wrong. you don't have to work out new buttons yourself, `T.film` does that. start the tests (see `tests/README.md`), load this file as well, and let it think for a minute:

    (0, eval)(await (await fetch('/tools/gifs.js')).text())
    await T.film({ room: 'W1B', at: [28, 6], bosses: 0 }, 38)

it gives you the buttons, and they go into the scene. it'll charge through everything if you let it, so charging costs it points, and so does walking into a wall or holding right the whole time. how many is up to you. `hurry` is how much it cares about getting far, so make that small if he should hang around and play with everybody.

the size, the colors and the speed are in `tools/gifs.py`.

## if it crashes

it happens, it's assembly. a few things that got us, so you can check them first:

iy has to point at the OS's flags before you call the OS, and we use it for something else in between. also, the OS can't see anything on our pages, so if you want to give it a string, copy it to RAM first.

anything in `blit.asm` runs from RAM at another address. if it jumps somewhere weird, look at `phase` and `dephase`.

if the picture is slanted or the bottom of it shows up at the top, the screen didn't get all of our bytes. it needs 60 clock cycles after each one, and whatever comes sooner is ignored. the comment above GRAYCOLUMN in `engine.asm` has the whole story. `T.state().fast` counts them.

if you change ix in an enemy's routine, put it back. and `jr` only reaches about 128 bytes. the assembler tells you when it's too far, then make it a `jp`.

in the test page, `T.state()` shows if something's off, and `T.at(T.m.calc.pc)` tells you which routine it's stuck in.
