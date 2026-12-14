# how it works

this is the long version. the comments in the code tell you what each piece does, and this is about how the pieces fit together and why we did it like this. you don't need to know z80 assembly, but it helps.

## what we're working with

the TI-83+ has a z80 at 6 MHz, 32 KB of RAM, and a 96x64 screen that can do black and white. no gray, no sprites, no scrolling, no sound. (the web page has some, see the end.) the z80 can't multiply either.

at 30 frames a second, 6 MHz is about 203,000 clock cycles per frame. that sounds like a lot until you find out that copying a single byte takes 16 of them. nearly everything that looks strange in the code is there because of this number.

the silver edition and the TI-84+ can do 15 MHz, and you'd think that's good news. but the screen isn't any faster there, and we count cycles to send it bytes as quickly as it can take them. so we switch them down to 6 while we run (`SetSpeed` in `main.asm`) and put it back when you quit.

## three pages

the z80 can only see 64 KB at a time, so flash is cut into pages of 16 KB, and an app gets to see one of its own pages at once, at address 4000h. we have three:

    page 0    all the code, the tiles, the font
    page 1    the sprites
    page 2    rooms, dialogue and the logo, packed

page 0 is the one that's normally there. when we need something from the other two we swap that page in, take what we need, and swap back. the problem is that the code doing the swapping is on page 0 as well, so it would pull the rug out from under itself. that's why `blit.asm` gets copied to RAM when the game starts, and runs from there.

## where things are in RAM

the OS has a few screen buffers it doesn't need while we're running, so we put our small stuff there: the blitter at 86ECh, an interrupt table at 9400h, and our variables at 9872h.

the rest is too big for that. from 9D95h on, RAM belongs to the user, with their programs and lists and everything. there's an OS call that makes a gap in there by sliding all of it up, and we use that to borrow almost 15 KB:

    9D95h    doors, the list of who lives in the room, and a buffer for text
    A000h    the background, four times (8 KB)
    C000h    two frame buffers, 2 KB each
    D000h    the map of the room, 2 KB
    D800h    the end of our part

when we quit, the gap gets closed again and everything's back where it was. `Quit` in `main.asm` is careful about this, and it's also why there's only one way out of the game.

## gray

if you switch a pixel on and off really quickly, it looks gray. the LCD is slow to react, and so are our eyes.

so every picture we draw is really two pictures, which we call planes. we redraw the screen 59 times a second, and out of every three times, the "heavy" plane gets shown twice and the "weak" one once. a pixel that's only in the weak plane is on a third of the time, so it's light gray. only in the heavy one, dark gray. in both, black. in neither, white. four shades out of a screen that has two.

if you show one whole plane and then the other, it flickers like crazy. so we don't. every pixel takes its turn at a different time, in a diagonal pattern that moves on with each refresh. it still flickers, but one pixel here and one there, and you mostly don't see it any more.

a timer interrupt does all this, behind the game's back. it goes off 118 times a second and we use every other one. it costs us nearly half of the processor.

this is also how we get to 30 frames a second. the interrupt only switches to a new picture after the old one's been up for two refreshes. if we're done early, we wait. if we're late, the old picture stays a bit longer, and the game slows down for a moment. that happens now and then when there's a lot going on.

## one frame

the main loop is in `main.asm` and it's short enough to read. in order:

it looks at the keypad. MODE opens the menu right there, and the game stands still until you close it.

then it moves everybody. first the hero, then the enemies, then dust and coins. after that it checks if somebody new is about to come into view, and the camera moves last, so it knows where the hero ended up. on a big hit we skip all of this for a few frames, and the whole world freezes. it's an old trick and it makes hits feel a lot harder.

then it draws, from back to front: background, enemies, hero, dust, and the bar at the top. nothing gets erased first, since the background covers the whole old picture anyway.

then `Present` tells the interrupt there's a new picture, and waits until it's on the screen.

last, it checks if somebody walked through a door. if so, the curtain closes, the next room gets loaded, and we go around again.

## scrolling

this was the hard part. the camera moves a few pixels at a time, but the screen has 8 pixels in every byte. so most of the time, the background isn't lined up with the bytes, and somebody has to shift it. doing that for the whole screen, every frame, for both planes, is more than we can afford.

so we do it ahead of time. we keep the background in RAM four times, shifted by 0, 2, 4 and 6 pixels. wherever the camera is, one of them fits, and we only have to copy it. that takes about a quarter of the time the interrupt leaves us, and it's the same every frame. the camera can only stop at even positions, but you don't notice that.

each of the four is a ring. it's 16 columns wide, and the screen only shows 12. when the camera moves on, we draw one new column over the oldest one, and everything else stays where it is. the copy that's about to be shown has to be up to date. the other three can be a bit behind, and they catch up when there's time. we used to do all four at once, and then one frame had a ton of work and the next one had none, and a third of them came out late.

the downside is that when a tile changes (you break a crate, you take a coin), it has to change in all four copies. `SetTile` in `room.asm` takes care of it.

## sprites

a sprite is 16 pixels wide, and for each row we store three things: a mask that says where there's a pixel at all, and then the two planes. the planes are already mixed with the mask in a way that lets us draw with just an `or` and an `xor`. `blit.asm` explains why that works.

sprites only go to even positions too, so there are four versions of the drawing loop, one for each shift. and they're all stored twice, facing right and facing left, because flipping them while we draw would take too long.

to read a sprite we point the stack at it and use `pop`. it's the quickest way to get bytes out of memory on a z80. while we do that, no interrupt may happen, or it would write its return address right into the picture. or try to, since it's flash. either way it's bad, so we switch them off for a moment.

the frame buffers are 16 columns wide and you only see the middle 12. the two on each side are there so that a sprite can hang over the edge without us having to cut it off.

## rooms

a room is a map with one byte per tile, 8 tiles per column, one column after the other. we keep it like that because x / 8 * 8 + y / 8 is the address, and the dividing and multiplying cancel out, so finding a tile is almost free.

`TileAt` in `room.asm` is the question everything else is built on: what's at this spot? it gives you the tile's attributes, like "solid" or "hurts". those come from a table with one byte for each kind of tile.

when you go through a door, `LoadRoom` unpacks the map, copies the doors and the list of who lives there, puts boards and a padlock on the ones that aren't open yet (`ShutDoors`), puts the hero at the right door, and draws the background from scratch. that takes a moment, and that's what the curtain is for.

what you did in a room is forgotten when you leave. the crates are back, the coins are back, and so are the enemies. only the tablets and the gold stars stay gone.

for the stars there's a little table, `StarNeeds`, with how many bosses it takes until you know the right move. the game doesn't need it to stop you, the walls do that. it's only there so that `HangStars` can tell you at home which ones you could get by now.

## the hero

he's always in one state: normal, charging, flopping, lying flat, hurt, bonked or dead. each one is its own routine in `player.asm`, and `UpdatePlayer` calls the right one.

positions and speeds have 8 bits behind the point, so he can move 1.4 pixels in a frame if he feels like it. $0100 is one pixel.

there are a few little lies in there that make him feel better to play. you can still jump for 4 frames after walking off a ledge. if you press jump up to 5 frames before landing, we remember it. letting go of jump early gives you a shorter one. and he's narrower than he looks, so he fits where it seems like he wouldn't.

bumping into things is done with points. we look at a few spots around him (three on the front, two under his feet, two on his head) and ask TileAt about each one. sideways first, then up and down. `physics.asm` has all of it.

## everybody else

enemies, friends, bosses, salt, shockwaves: they're all entities, 20 bytes each, and there's room for 12. the hero uses the same 20 bytes, so a lot of the routines work on him as well.

a room can have up to 48 of them on its list. they get one of the 12 places when they're about to scroll into view, and lose it again when they're far enough away. and not only they, the place where they start has to be out of sight too, because that's where they'll come back. if you beat one, it's crossed off the list until you leave the room.

there's a table, `EntityDefs`, that has a line for each type: which routine moves it, which sprite it starts with, and a few flags. flags say things like "hurts when you touch it" or "too round to be charged". being hit, being dazed and lying on your back work the same for everybody, so that's handled before the enemy's own routine gets called. the simplest enemies are only about ten lines long because of that.

charging an enemy takes two goes. the first one only flips it on its back (`SlamInto`), and there it lies and kicks for three seconds (`UpdateDown`). it can't hurt you like that, so you can walk right through it, jump on it, or take a step back and slam it again. the second slam is the good one. it sends the enemy flying, and if it flies into another one, that one goes flying too, and so on. each one's worth a coin more than the last. if you land on somebody or belly flop on them they're gone right away, but they don't take anybody with them. that's the trade: jumping is quick, and slamming twice pays.

it used to be one charge for everybody, bowling included, and then there was no reason to ever do anything else. salt and the shock of a belly flop still save you the first slam, because somebody who's dazed goes flying right away, and takes the others along. `E_A` remembers if it was a slam or not.

the lost tablets change some of this. every second one is an upgrade, and the four numbers are in `constants.asm`, TABLETS_FLOP and so on: a belly flop that dazes people further away, a third handful of salt, a daze that lasts twice as long, and with all eight the first slam already sends them flying. `CountTablets` counts them when a room gets loaded and when you find one, and everybody else only looks at `TabletCount`. there's no list of upgrades anywhere, each one is a compare in the place where it matters. they used to do nothing at all except for one wish and a rank, and then why would you look for them?

two kinds of enemies never get flipped, tablets or not. a leek is stuck in the ground, so it has no back to land on, and one charge is enough. and daruma doesn't fall over at all. he gets shoved out of the way and rolls on, because otherwise you'd never have to sit on him.

## bosses

they're entities like everybody else, just with more to say. each one goes through a few states, and it's only open to some kinds of attack in some of them.

`BossContact` answers one question: what's the hero doing to this boss? nothing, bumping into him, charging him, or landing on him. each boss has little tables that say what happens for each of those four, and to make a fight easier or harder, you change a line in a table, or a timer.

from the duck on, each one has a place where it looks at how you did it and not only where you hit him. salt goes through `SaltTheDuck`, and it does something every time it hits him: if his beak's open it lets the air out, and if it's shut he gets mad, skips the rest of his jumps and opens it. the crab checks if you've used up your hop in the air, and the baby only counts a charge that went on until the hot sauce ran out.

they're all two sprites side by side, except the daruma tower, which is a head on top of as many slabs as it has left.

## the yard

all of this is in `yard.asm`, and it's small things that don't know much about each other.

`RingTick` runs the tournament. it gets called every frame, and if we're in the ring it counts who's left. nobody? then that was a win, there's a short break, and the next ones drop in from above. they're the same enemies as everywhere else and they don't know they're in a tournament. it also keeps them inside the ropes, because the flying ones don't care about walls, and with one of them out there the bout would never end.

the practice pole and the credits each have a little loop of their own. they don't go back to the main loop until they're done, just like the speech boxes.

the bosses do a little act in the credits. the real ones need a room with a floor and somebody to fight, so these are only pictures that move. an act is a list of steps: for so many frames, show this picture and move it by that much. when it's through, it starts over.

a fortune is one number, `Luck`, and the few places that care look at it: coins, jumping, and losing your last rice ball. daruma's wishes are a table with an address and a number for each one, and the wish comes true when what's at that address is high enough. you can do them before he asks, so he always says which one it was.

when you lose, `DropPurse` takes half your coins and remembers the room and the last safe spot you stood on. the next time you come into that room, `PlacePurse` puts a bag there. it's an entity like any other. there's only room to remember one bag, so if you lose again, the old one's gone. we could say that's a design decision, and it is, but it's also only six bytes this way.

## text

the font is 3x5 pixels, and dialogue is stored as positions in that font, not as ascii. there are 48 letters in the font, so most of the numbers a byte can be are free, and we use those for pairs. one number means "e and then a space", the next one means "t and h", and a pair can have another pair in it. the build finds the best ones by trying (`squash` in `tools/text.py`), and `Say` in `ui.asm` takes them apart again while it's typing. it's the biggest saving in the whole game, it made the dialogue half as big, and that's where the room for the stars came from.

while somebody's talking the game stands still. `Dialog` in `ui.asm` draws the box and types the text right onto the picture that's on screen, so it doesn't need any new frames.

## the save file

it's an appvar called SUMOPLS with 27 bytes in it. there's a magic number first, so we know it's ours, then how far you are, what you own, your records, and where you dropped your money. the list is at SaveData in `constants.asm`. the moves you know aren't in there, because they only depend on the bosses.

it's read when the game starts and written when you quit through the menu or from the title screen. the order matters there. we have to give back the borrowed memory before there's room to make a file.

## the tools

`tools/build.py` runs everything. the pictures, rooms and dialogue get turned into assembler source, and then our own assembler puts it all together. it goes over the source until all the addresses stop changing, which takes two or three rounds. there's a comment at the top of each tool that explains the rest.

`tools/gifs.py` makes the gifs. it starts a browser you can't see, has it play the scenes in `tools/gifs.js` in our emulator, and writes the gif files itself. it doesn't take the pictures from the LCD but from the buffer they come from, or everything that moves would have a ghost.

`tools/sign.py` signs the app. every app needs a signature or the calculator won't install it, and TI gave out a key for free ones. we tested it on an app that was signed by somebody else with the same key, and got the same signature down to the last byte. the top of that file explains how it works.

`player/ti83plus.js` is the emulator. it runs the calculator's real OS from your ROM, so the game goes through the same start and the same OS calls as it would on the real thing. it counts clock cycles for every instruction, and that's how we know where our time goes. there are two pages around it, and what they share is in `player/play.js`. that one has to fake the gray, because a monitor is too quick for the trick to work by itself. it takes the average of the last three pictures from the LCD, and then lets every pixel fade towards that instead of jumping there, because that's how slow the real thing is. `Glass` in that file does it, and FADE is how long it takes. the gaps between the pixels and the little shadows are layers on top of and below the picture.

## the page without a ROM

`player/template.html` is our own page, and it has the ROM in it. `player/web.html` is the one for everybody, and it can't have that, because the ROM belongs to TI.

it turns out we don't need it. look at how often the game says `bcall`: it asks for memory, for a save file, for a clean screen, and to be let out. that's all. so `player/standin.js` does those things itself. the game still does its `rst $28` like always, the emulator sees that it's about to run something at the bottom of memory where there's nothing, and asks the stand-in, which looks at the two bytes after the `rst` to see what we want. then it puts the answer in the registers where the OS would have put it.

we only wrote what our game uses. if you use a new call in the game, it has to go in there as well, and if you forget, it stops and tells you which one. `tests/same.js` plays the game on both pages and checks that everything in memory is the same. it is, to the byte.

the page itself looks into the calculator's memory after every frame, the same way the tests do. that's how the crowd knows what's going on. the list of what it looks at is WATCH in `tools/build.py`, and what it does about it is in `watch` in web.html. the sheet with the ranks gets its numbers from there too. controllers are in `readPads` in `play.js`, and PADMAP says which button does what. everybody in the crowd is a sprite from `art/sprites.txt`, with colors. if you change the picture there, they change on the page.

## the band

the calculator doesn't have a speaker. some games play sound through the link port, if you plug headphones into it with an adapter, but the processor has to wiggle the wire by hand, thousands of times a second. we don't have that much time left over. so the game is silent, and only the web page has a band.

the game doesn't know about it. the emulator can look at every address before it runs what's there (it's called `trap`, and we had it for the tests), and we know where all the routines are. when the processor gets to `TryJump.jump`, he's jumping, and the page plays the noise for that. `player/ears.js` is a list of those: a routine, and what to play. it only ever looks and never changes anything, so it's still the same game as on the calculator. most of the jingles hang off `Dialog`, because nearly everything important in this game ends in a speech box.

what music is on only depends on which room he's in, and the tunes say that themselves. there are three exceptions: the last bout in the ring gets the boss music, the credits have their own, and when he loses or beats a boss it stops and makes room for the jingle. after a boss it stays quiet until the next room, except that the last one goes straight into the credits.

`player/band.js` makes the sound. there are no recordings, it's all simple waves that start quickly and die away, the way a game boy does it. `tools/music.py` reads `music/songs.txt` and turns it into lists of notes. the band hands those to the browser a quarter of a second ahead, because the browser is on time and we aren't.
