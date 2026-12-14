# Drawing rooms

All the rooms are in `rooms.txt`, and they look like what they are. One letter is one tile, and a tile is 8 pixels. Every room is 8 tiles high, because that's how high the screen is.

Here's a small one:

    @EXAMPLE theme=1
    |              |
    |   c          |
    |              |
    |        oo    |
    |       ====   |
    |              |
    | 1   n a    2 |
    |##############|
    people 9
    1 > HUB:1
    2 > W1A:1

A room can be 12 to 250 tiles wide. Long ones would be annoying to edit in one piece, so you can draw them as several blocks with an empty line in between. We put the blocks next to each other, from left to right. The `|` are only there so you can see where a line ends.

Keep in mind that the bar with the rice balls covers the top row. Also, people and enemies stand on the bottom of their tile, so they go in the row right above the ground.

## The first line

`@NAME` starts a room. In the code it's called ROOM_NAME. After the name you can put a few settings.

`theme` is 1 to 4, and it decides which world the room looks like (village, bathhouse, kitchen, sky). Theme 2 also makes the ground slippery.

`needs` is how many bosses you have to beat before a door into this room opens. If you leave it out, it's always open. A door you can't use yet gets boards and a padlock. That happens by itself.

`numbers=1` puts the number of each door on its curtain. We only use that at home, and only for doors 1 to 4. Door 5 always has a little gate on it, and door 6 always has a cup, so keep those for the yard and the ring.

`tablet` is 1 to 8, if there's a tablet in the room. Each number is one bit in the save file, so never use the same one twice.

`star` is 1 to 8, if there's a gold star in the room. Never use the same one twice here either. The little stars over the doors at home use these numbers: 1 and 2 are over door 1, 3 and 4 are over door 2, and so on.

`move` goes with `star`. It's how many bosses you have to beat until you know the move that gets you to the star. 1 is salt, 2 is the bubble hop, 3 is hot sauce, and 4 is dignity.

`boss` is 1 to 4 and says who the X is.

## Below the blocks

`1 > ROOM:3` means that door 1 takes you to door 3 of that room. Every door needs a line like this. You want one on the other side too, or it's a one-way trip.

`people 0 1 9` says who the n's are, from left to right:

    0     Okami-san
    1     the cat
    2     the tanuki with the shop
    3     the master
    4     the practice pole
    6     the fortune box
    7     the daruma
    8-23  referees. 8 says HINT0, 9 says HINT1, and so on
    24    the duck
    25    the crab
    26    the baby
    27    the statue

The hints are in `text/dialogue.txt`. The daruma and the last four only show up once you've earned them. There's no 5 in the list, because that's the pot, and it has its own letter (p).

Lines that start with `;` are comments.

## The letters

    #   ground
    =   thin platform. You can jump up through it, and drop down with down + jump
    B   straw bale. Charge it
    C   crate. Belly flop it, or jump into it from below
    I   iron. Charge it, but only once you have hot sauce
    O   drum. Throws you way up
    <   conveyor belt going left, and > is one going right
    ^   spikes, or fire in theme 3
    ~   hot water
    R   ring rope. It's a wall
    G   a grudge. It's a wall until you throw salt at it, then the whole column goes
    V   a gate. It's a wall until you're a yokozuna, then it opens by itself

    o   coin
    F   food, gives back one rice ball
    T   the tablet
    *   the gold star

    a   onigiri, walks up and down
    b   salt shaker, hops and throws
    z   flying cushion
    d   rubber duck, hops after you
    s   soap, fast
    l   leek, hides in the ground
    g   gyoza, swoops down at you
    r   daruma, rolls, and can't be charged or bowled over
    n   a friend
    p   the pot. Only shows up at the end of the story
    X   the boss

    P   where you start, if you didn't come through a door
    1   to 6 are doors. A door is 3x3 tiles, and the number is the bottom middle one

If there's no P, you start at door 1.

Leave four tiles between a door and a friend. Up is the button for both, and if they're any closer, you can't tell which one you'll get. The top row is behind the status bar, so a door can't go higher than the fourth row from the top, or it would lose its curtain.

The rest is only there to look nice, and you walk right past it. The letter is the top left corner of the picture, and the rest goes to the right and down from there.

    c   cloud             i   lantern
    M   Mount Fuji        ,   grass
    h   house             y   bamboo
    t   torii gate        %   steam
    w   wall tiles        u   bucket
    k   pan               f   shelf
    :   pillar            S   a sign, which we ended up not using

S is the exception. It's a single tile, and it goes in with the real stuff.

Nothing can be in front of anything else. There's one tile per spot, so whatever comes second would cut a square hole into the first one. Watch out with the doors. They're one letter in here, but three tiles wide and three high.

Mountains, houses, gates, grass, and buckets need something to stand on. If you get any of this wrong, the build tells you what and where.

## How many of everything

A room can have up to 6 doors, and up to 48 people and enemies. The build complains if you go over that.

Only 12 things can be moving at the same time. That includes salt and everything else that gets thrown, so don't put ten enemies on one screen. The build doesn't check that one.

## Things that need a move

If something is supposed to wait until later, it has to be really impossible without the move. People are good at finding ways around things. We let the computer try, and this is what we learned.

Iron, grudges, and gates are easy, as long as there's no way over the top. Let them go up to the top of the room, or put a roof on.

Height is harder. A normal jump gets you 3 tiles up, and a jump right after a belly flop gets you 4. So if it should take the bubble hop, make it 5. Then look at what's close by. A drum, a platform, or somebody's head to bounce off is enough to spoil it. So is any high place nearby, because you can charge over from there. A charge in the air goes straight ahead and doesn't lose height. That's why the stars in the chimneys have walls that hang down on both sides.

Wide gaps don't work at all. If you jump out of a charge and then charge again in the air, you get over nearly everything.

## Is it too hard?

Normal jumps get you up about 3 tiles. A double jump, a drum, or a bounce off somebody's head gets you higher. But don't count tiles, just try it.

Or let the computer try it (see `tests/README.md`). It can find out if you can reach a door or a tablet with the moves you'd have by then. It did that for every room in here.
