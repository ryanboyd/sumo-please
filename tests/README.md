# Letting the game play itself

We don't want to play through the whole game every time we change a number, so `harness.js` does it for us. It runs the real game in the emulator, presses buttons, and looks into the calculator's memory to see how it went.

Build the game first. Then start a little web server in the project folder, because the browser won't let a page load other files without one:

    python -m http.server 8383 --bind 127.0.0.1

Open `http://localhost:8383/build/play.html#test`. The `#test` keeps the page from starting anything by itself. Then paste this into the browser's console:

    (0, eval)((await (await fetch('/tests/harness.js')).text()).replace('const T =', 'window.T ='));
    await T.init(); T.startGame();

After that, everything's in `T`.

If you've just built a new version, reload the page without the cache (Ctrl+F5), or you may be testing the old one.

## Can you get everywhere?

    await T.checkAll(); T.results

This is the important one. It tries to get to every exit, every secret door, and every tablet, using only the moves you'd have at that point. It takes a few minutes, and you can look at `T.results` while it's busy. Each line should start with ok.

It works by trial and error, and a lot of it. It copies the calculator, presses something, and looks if that got us closer. Then it keeps the copy or goes back to an older one. So if it says ok, it's really possible, because it did it. If it says FAIL, it may have just given up too early. Go and look before you change the level.

If you add a room, add its exits to `T.checks` in `harness.js`.

## And not too early?

    await T.checkAll(T.stars); T.results
    await T.checkAll(T.tooEarly); T.results

The first one gets all the gold stars, with the move you need for each. The second one tries the same thing without that move. It also tries to get past the walls and grudges at the start of each world. In the second one, every line has to say FAIL. If the computer finds a way, somebody else will too.

## Can you beat the bosses?

    await T.plan('POOL', 1, 3); T.duel

That's a fight against the duck, with one boss beaten so far and three rice balls. The rooms are TOWERS, POOL, GRILL, and NURSERY, and the number goes from 0 to 3. This player thinks ahead a little. There's some luck in it, so run it a few times.

    T.spar('POOL', 1, 6)

This one doesn't think at all, it just reacts. It's a bad player, so it doesn't mean much if it loses. But if it wins, the boss isn't too hard. What it knows about each boss is in `T.tactic`.

    T.spar('POOL', 1, 6, 3600, false)

This is the same player, but nobody told it about the trick, so it only jumps and charges. It should beat the tower and nobody else. It sometimes hits the crab anyway, when it happens to press jump twice. With `T.spar('GRILL', 1, 6, 3600, false)` it doesn't know the hop at all, and then the crab should still have all six at the end.

## And the tournament?

    await T.tournament(2, 0, 4)

That's with two bosses beaten, no cups yet, and four rice balls. This player walks up to the closest enemy and charges, over and over. That's all it knows.

The first number also decides how far it's allowed to go. It's five bouts per boss, and all fifteen from the third one on.

With one boss and four rice balls, it usually wins four or five bouts. With two and five it's around nine, and with three and six it's somewhere between eight and fourteen. If it does a lot better or worse after you've changed something, it's a different tournament now.

With 0 rice balls it can't lose. (Use 3 or 4 bosses for that, or it gets sent home early.) That's for checking that you can actually finish all fifteen bouts. Once there was a gyoza that flew out of the ring and didn't come back, and this is how we found it.

## Can you get out of there again?

    await T.pits(); T.results

Some pits have crates on top. You belly flop in, and then you want to get out. This drops him into each one from every pixel, and then somebody clumsy walks around and jumps until he's out. It should never say stuck.

It's here because I got stuck in one. The first test up there didn't notice, because it's happy to line him up to the exact pixel, and nobody plays like that.

If you put crates over a pit, add it to `T.crates`. And make sure the edge is at most three tiles above the bottom, because that's as high as he can jump.

## Does anybody pop up out of nowhere?

    T.pops('W3B').bad

This one runs around a level like a maniac and throws salt at everybody. It watches for enemies that are suddenly there, or suddenly somewhere else. The list should be empty.

The flying ones used to do both. They'd snap back into the air after the salt wore off. And sometimes a new one showed up in the middle of the screen, because the old one had drifted out of it.

If you leave off the `.bad`, you also see how many flying ones got dazed. If that's 0, we haven't learned much.

## Is the web page the same game?

The web page has no ROM, so there's nobody home when the game calls the OS. `player/standin.js` answers instead. This checks that the game can't tell:

    (0, eval)(await (await fetch('/tests/same.js')).text()); await T.same(); T.told

Do that on `build/web/index.html#test` first. It plays six parts of the game with random buttons and writes down what was in memory, 17,500 times. Then do the same on `build/play.html#test`, and it compares. Load `harness.js` first on both of them, like above. Every line has to start with ok. It takes about a minute for each page.

It compares everything: the variables, the pictures, the map, and even how many frames came late. There's one thing we hold still, and that's the z80's refresh register. The game uses it for its random numbers, and it's different every time you turn the thing on.

All the other tests run on the web page too.

## Looking at things

    T.look('W2A', 40, 6, 1); T.draw()

That's a picture of room W2A at column 40, row 6, with one boss beaten. You can do several `T.look` and then one `T.draw` to see them all at once.

`T.state()` is what's going on with the hero, and `T.foes()` is everybody else.

In the state there's `slow`, which counts the frames that came late. A few percent is normal when there's a lot going on.

`ill` and `fast` should always be 0. The first one means we ran code somewhere the real calculator wouldn't let us. The second one means we sent something to the screen too quickly. Our emulator drops those bytes, like Wabbitemu does, so you'd see it in the picture too.

The rest is explained in the comments in `harness.js`.
