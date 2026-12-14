# Sumo, Please! The Great Chanko Heist

By Ryan Boyd

![The title screen](build/gifs/title.gif)

This is a sumo platformer for the TI-83+ and TI-84+. It's written in z80 assembly and has four shades of gray. Somebody took the chanko pot, and the men haven't eaten in nine minutes. Go and get it back.

You're the wrestler. You charge through straw, belly flop through crates, and knock rice balls into other rice balls. The first slam only flips enemies on their backs. The second one sends them flying, and whoever's in the way goes with them.

![Jumping around and slamming rice balls](build/gifs/platforming.gif) ![Throwing salt at everybody](build/gifs/salt.gif) ![The first boss, a tower of darumas](build/gifs/boss.gif)

## Play it online, with sound!

**[Play it right here, in your browser.](https://www.ryanboyd.io/software/sumo-please/)** You don't need a calculator, and there's nothing to install.

That's right, with sound! It's the year 2026, and technology has finally advanced far enough for games to make noise. There's music. There are jingles. When you slap a rice ball, you can *hear* it. Wow!

It gets better. **You can play with a controller, too.** Plug it in, press a button, and you're playing a calculator game on a gamepad, like the future always promised. And below the game, the page keeps track of your rank, your tablets, your stars, and your cups. The game already has a metagame, so this is the meta-metagame.

## What's in it

There are four worlds with a boss at the end of each one, and every boss teaches you a move. You'll need it. The next world has things in the way that only that move gets past, and so does the next boss.

There are also eight lost tablets, and some of them are hidden better than others. Every second one teaches you something. You can find all of them before the last boss, so they're worth looking for.

Every level has a gold star, too. You can see it the first time, but you can't get it yet, because it takes a move you learn later. So you go back. The little stars over the doors at home show you where to look. A black one means you have it, an outline means you could get it now, and a pale one has to wait. If you find all eight, you get the golden belt. I won't tell you what that does.

## After the story

I didn't want you to delete the game as soon as the story's over. So there's a yard behind the stable, with more to do.

There's a ring with a tournament: fifteen bouts, one belly of rice, and a boss at the end. After the first boss you can fight five bouts, after the second one ten, and after the third one all of them. If you win, you get the cup, and the next tournament is harder.

There's a practice pole to slap as fast as you can. There's a box that sells fortunes, and some of them even work. A daruma moves in after the first world, and he has eight wishes for you to make come true. The bosses you've beaten turn up too, and they're much nicer at home.

Losing costs you something, but not much. It goes on your record, your fortune runs out, and you drop half your money. The money stays where you fell, so you can go back for it, unless you lose again on the way. You don't lose any money in the ring. And if you lose three times in a row in the same room, somebody helps you out.

Press MODE to see how you're doing. If you find all the tablets and all the stars, and do all the wishes, there's one more rank.

## Playing it

The easiest way is [online](https://www.ryanboyd.io/software/sumo-please/). If you'd rather have your own copy, open `build/web/index.html` in a browser. It's a whole calculator in one page, with the game already on it, and a crowd. If the file isn't there, build it first (see below).

    Calculator        Keyboard        What it does
    Left, right       Left, right     Walk
    2nd               Z or space      Jump. Hold it to go higher
    ALPHA             X               Charge
    Down, in the air  Down            Belly flop
    Up                Up              Talk to people, go through doors
    X,T,θ,n           C               Throw salt, once you know how
    MODE              Enter or Esc    Menu. Go home from there, or save and quit

When somebody's talking, 2nd gets you to the next line.

To quit, press MODE and then X,T,θ,n. That saves your game and takes you back to the calculator. On the title screen, MODE is enough.

The page remembers where you were every few seconds, so you can just close it. If you build a new version, you start at the title screen again, but you keep your bosses, your money, and everything else. The game also has its own save file on the calculator. It gets written when you save and quit from the menu.

It works on a phone, too. There are buttons for your thumbs.

The page has music and sounds. They start when you press the first button, because browsers don't allow it any sooner. Each has its own button below the screen to turn it off. A calculator has no speaker, so there the game is silent.

You can also use a controller. Connect it, press a button, and off you go. Walk with the stick or the d-pad. The bottom button is 2nd, the left and right ones are ALPHA, the top one is X,T,θ,n, and Start is MODE.

## Putting it on the internet

Upload the three files in `build/web/`. `index.html` is the whole page, and the other two are the app and the license, for the links on it. There's nothing of TI's in that page. The emulator is mine. The game needs a few things from the calculator's operating system, so I wrote `player/standin.js` to do those.

There's a second page, `build/play.html`. Please don't put that one on the internet. It has a copy of the calculator's ROM inside, and that belongs to TI. It's only for testing, because it runs the game on the real OS. It looks a lot more boring, too. The two pages don't share their saves.

## Building it

On Windows, double-click `build.bat`. Everywhere else, run this:

    python tools/build.py

Both do the same thing. The batch file just finds Python for you, and keeps the window open so you can read what it says.

You need Python 3.8 or newer, and that's all. I wrote my own little assembler for this, so there's nothing else to install. It takes about five seconds and puts everything in `build/`.

You don't need a ROM for the app or the web page. You do need one for `play.html`. It has to come from your own TI-83+, and it goes in this folder as `ti83plus.rom`. Without it, the build skips that page and the GIFs, and you still get everything else.

If you have the ROM and Edge or Chrome, you also get four GIFs in `build/gifs/`: the title screen, some platforming, some salt, and the first boss. They look like the ones Wabbitemu makes. They're the ones at the top of this page, and they get recorded again with every build, so they're never out of date. There's nothing of TI's in them, so you can put those on the internet.

## Putting it on a calculator

The app is `build/sumopls.8xk`. Send it over with TI Connect, or whatever you use, and it shows up when you press APPS. It's signed with TI's key for free apps, so a real calculator should accept it.

I've only played it on emulators so far, as a TI-83+ and as a TI-84+. It should work on the Silver Editions as well, but I haven't tried those. If you're the first one to put it on a real calculator, back up your stuff first, and tell me how it went.

It takes up 48 KB of archive, because apps come in pages of 16 KB and it needs three of them. The `.8xk` file is more than twice as big, but that's only because TI's format writes every byte as two letters. It also needs about 15 KB of free RAM while it's running, and you get that back when you quit.

It won't run as a program with Asm(. Programs have to fit in RAM, and this is about three times too big for that.

## Finding your way around

If you want to know how it works, start with `docs/how-it-works.md`. It follows one frame from start to finish and explains the tricks on the way. If you want to change something, `docs/changing-things.md` has the steps for new rooms, enemies, pictures, and so on. The source files have a lot of comments, too.

`src/` is the game. It starts in `main.asm`, and `constants.asm` has all the numbers that are worth playing with. The drawing is in `engine.asm` and `blit.asm`. The hero is in `player.asm` and `physics.asm`, and everybody else is in `entities.asm` and `bosses.asm`. `room.asm` loads rooms and moves the camera, `ui.asm` does text and menus, and `story.asm` decides who says what. The yard is in `yard.asm`, along with everything else that isn't part of the story.

`art/`, `levels/`, `text/`, and `music/` are the pictures, the rooms, the dialogue, and the tunes for the web page. They're all plain text, so you can change a lot without touching any assembly. `levels/` and `music/` have their own readmes.

`tools/` turns all of that into an app. `player/` is the emulator and its two pages. `tests/` plays the game by itself, to check that I didn't break it. `ticalc/` has the readme and the description for ticalc.org, and the build puts the zip for it there.

`build/` gets made from scratch every time, so don't change anything in there. Only the GIFs in there are in git, because this page shows them. ROMs and emulators aren't in git either. Those belong to somebody else, so bring your own.

## License

This is under the [MIT license](LICENSE), and that goes for everything in here: the code, the art, the levels, the music, and the dialogue. You can play it, change it, and share it. Just keep my name and the license with it.

Two small things aren't mine to give away. The key that signs the app and the date stamp in its header come from TI.
