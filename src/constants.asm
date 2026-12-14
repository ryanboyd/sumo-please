; ============================================================================
; constants.asm - every number and address that more than one file cares about
;
; we keep all of this in one place so there's exactly one spot to look when we wonder
; "where does that live in memory" or "how fast does he walk". nothing in here makes any
; code. it's all names for numbers, plus a list of our variables.
;
; if you only want to mess with how the game feels, scroll down to "tuning".
; ============================================================================

; ---- TI-OS -----------------------------------------------------------------
; these are entry points into the calculator's own operating system (TI-OS). we call them
; with the bcall macro further down. we only use a handful, because once the game is
; running we've pretty much shoved the OS out of the way.
_JForceCmdNoChar equ $4027          ; leave the app and go back to the home screen
_ChkFindSym      equ $42F1          ; look a variable up by name (carry = no such thing)
_InsertMem       equ $42F7          ; make a gap in user memory, moving everything after it up
_MemChk          equ $42E5          ; hl = how many bytes are free
_DelMem          equ $4357          ; close that gap again
_Mov9ToOP1       equ $417A          ; copy 9 bytes into OP1, which is how the OS wants names
_ClrLCDFull      equ $4540          ; wipe the screen
_HomeUp          equ $4558          ; text cursor to the top left
_PutS            equ $450A          ; print a string (it has to be in RAM, see main.asm)
_GetKey          equ $4972          ; wait for a key
_CreateAppVar    equ $4E6A          ; make a new appvar, hl = size. this is our save file
_DelVar          equ $4351          ; delete a variable that _ChkFindSym has just found
_Arc_Unarc       equ $4FD8          ; move a variable between RAM and the archive
_GrBufClr        equ $4BD0          ; clear the graph screen's buffer

; the OS keeps its flags here and expects iy to point at them. we use iy for our own
; things while we play, so we put this back before we talk to the OS again.
;
; the three "screen" buffers are 768 bytes each. the OS only uses them for things like the
; graph screen, so they're free real estate for as long as we're running.
osFlags          equ $89F0
graphFlags       equ 3              ; (iy+3) bit 0 set = graph needs redrawing
saveSScreen      equ $86EC          ; we run the sprite blitter from here
plotSScreen      equ $9340          ; holds our interrupt table
appBackUpScreen  equ $9872          ; holds our variables
userMem          equ $9D95          ; where the user's own programs and lists start

; how you call the OS: rst $28, then the address right behind it. the OS reads those two
; bytes, swaps in the right page, does the job and comes back after them.
macro bcall addr
    rst $28
    dw addr
endm

; ---- ports -----------------------------------------------------------------
; the z80 talks to the rest of the calculator through ports (`in` and `out`).
P_KEYPAD         equ $01            ; write which rows of keys we want, read which are down
P_MODEL          equ $02            ; bit 7: 1 = one of the newer ones, which can go faster
P_INTMASK        equ $03            ; which interrupts are switched on
P_TIMER          equ $04            ; how fast the timer interrupt fires
P_BANK           equ $06            ; which 16 KB page shows up at 4000h-7FFFh
P_LCDCMD         equ $10            ; commands to the screen (go to row, go to column...)
P_LCDDATA        equ $11            ; the actual pixels, 8 at a time
P_SPEED          equ $20            ; 0 = 6 MHz, 1 = 15 MHz. the plain TI-83+ doesn't have this

; ---- memory map ------------------------------------------------------------
; the calculator has 32 KB of RAM and we need most of it, so here's who lives where:
;
;   86ECh  sprite blitter (copied out of flash when we start)
;   9400h  interrupt table, 257 bytes, and at 9595h a jump to our interrupt routine
;   9872h  our variables
;   9D95h  doors, the list of what spawns, and a scratch buffer for text
;   A000h  the background rings, 8 KB
;   C000h  two frame buffers, 2 KB each
;   D000h  the map of the room we're in, 2 KB
;   D800h  from here on it's the user's stuff again, and then the stack
;
; everything from 9D95h to D800h belongs to the user. we borrow it from the OS with
; _InsertMem, which slides their variables up out of our way, and we give it back when we
; quit. that's where the "needs 15K" in the error message comes from.
RAMCODE          equ saveSScreen    ; has to be below C000h, the hardware won't run code above it
IM2_TABLE        equ $9400          ; why a table? see InitInterrupts in main.asm
IM2_VECTOR       equ $9595          ; both bytes of this address are the same, on purpose
VARS             equ appBackUpScreen  ; our variables
RINGS            equ $A000          ; 4 copies of the background, each shifted a bit, 2 planes each
BUF0             equ $C000          ; one buffer is on screen while we draw into the other.
BUF1             equ $C800          ; 16 columns of 64 rows. we see 2-13, the rest catches overhang
MAP              equ $D000          ; one byte per tile, 8 tiles per column, top to bottom
HEAP_END         equ $D800          ; first byte we don't own
HEAP_SIZE        equ HEAP_END-userMem  ; how much we borrow

; ---- tile attributes -------------------------------------------------------
; each tile picture in art/tiles.txt says what it does, using these names. a tile can be
; more than one thing at once (a bale is SOLID|BREAK_CHARGE), so each one gets its own
; bit. the B_ versions are the same thing as a bit number, because that's what the `bit`
; instruction wants.
SOLID            equ 1              ; can't walk into it from any side
ONEWAY           equ 2              ; can stand on it, but jump up through it
BREAK_CHARGE     equ 4              ; breaks if we charge it
BREAK_FLOP       equ 8              ; breaks if we belly flop it, or jump into it from below
HURT             equ 16             ; spikes, fire, hot water
PICKUP           equ 32             ; goes away when touched (coin, food, tablet, star)
BOUNCE           equ 64             ; a drum. just a label, the code looks for TILE_DRUM itself
SLICK            equ 128            ; wet floor
DOOR             equ 0              ; no bits. doors are found through the room's door list
B_SOLID          equ 0
B_ONEWAY         equ 1
B_BREAK_CHARGE   equ 2
B_BREAK_FLOP     equ 3
B_HURT           equ 4
B_PICKUP         equ 5
B_BOUNCE         equ 6
B_SLICK          equ 7

; ---- buttons ---------------------------------------------------------------
; bit numbers in KeyHeld and KeyPressed. eight buttons, one byte, very tidy.
K_LEFT           equ 0
K_RIGHT          equ 1
K_UP             equ 2
K_DOWN           equ 3
K_JUMP           equ 4              ; [2nd]
K_CHARGE         equ 5              ; [ALPHA]
K_SALT           equ 6              ; [X,T,theta,n]
K_PAUSE          equ 7              ; [MODE]

; ---- entity structure (the player uses the same one) -----------------------
; everything that moves is an "entity": a block of 20 bytes laid out like this. the hero
; uses the same layout, which means MoveX, MoveY and friends work on him too. we point ix
; at one of these blocks and then say (ix+E_X) and so on.
E_TYPE           equ 0              ; what it is (ET_ below). 0 = this slot is empty
E_STATE          equ 1              ; what it's busy doing. every type has its own list
E_TIMER          equ 2              ; counts frames for whatever the state needs
E_DIR            equ 3              ; 0 = facing right, 1 = left
E_XF             equ 4              ; the fraction part of x, in 1/256ths of a pixel
E_X              equ 5              ; x, low byte. rooms are wider than 256 pixels...
E_XH             equ 6              ; ...so there's a high byte too
E_YF             equ 7              ; fraction part of y
E_Y              equ 8              ; y, signed, because you can be above the screen
E_VX             equ 9              ; speed, 2 bytes: whole pixels per frame and 1/256ths
E_VY             equ 11             ; same, and downwards is positive
E_SPR            equ 13             ; which sprite to draw
E_HP             equ 14             ; energy. only bosses have more than one hit in them
E_SPAWN          equ 15             ; where it came from in the spawn list, $FF = nowhere
E_FLAGS          equ 16             ; the EF_ bits below
E_A              equ 17             ; spare, each type uses it for whatever it likes
E_B              equ 18             ; spare too, but it starts out as the height it spawned at
E_FLASH          equ 19             ; blinking after a hit, counts down to 0
E_SIZE           equ 20             ; total

EF_GROUND        equ 0              ; standing on something
EF_WALL          equ 1              ; not used right now
EF_MET           equ 2              ; boss has given its speech

; how many of everything we make room for. if there's no space left, the new thing just
; doesn't show up until there is.
MAX_ENTITIES     equ 12
MAX_PARTICLES    equ 6
MAX_SPAWNS       equ 48
MAX_DOORS        equ 6

; the kinds of entity. the numbers are also used in two other places, so if you add one,
; add it there as well: EntityDefs in entities.asm (same order!), and TYPES or BOSSES in
; tools/levels.py.
;
; 1 to 8 are the regular enemies. a few loops say "anything up to ET_DARUMA" when they
; mean "regular enemies only", so a new enemy needs a number in that group.
ET_NONE          equ 0
ET_ONIGIRI       equ 1
ET_SHAKER        equ 2
ET_ZABUTON       equ 3
ET_DUCK          equ 4
ET_SOAP          equ 5
ET_LEEK          equ 6
ET_GYOZA         equ 7
ET_DARUMA        equ 8
ET_NPC           equ 9
ET_SHOT          equ 10             ; salt thrown at us, and hot stuff off the crab's grill
ET_SALT          equ 11             ; salt thrown by us
ET_BUBBLE        equ 12             ; out of the big duck
ET_TEAR          equ 13             ; out of the baby
ET_WAVE          equ 14             ; shockwave along the floor
ET_SLAB          equ 15             ; a piece of the daruma tower that got knocked out
ET_TOWER         equ 16
ET_BIGDUCK       equ 17
ET_CRAB          equ 18
ET_BABY          equ 19
ET_POT           equ 20
ET_PURSE         equ 21             ; the bag of money he drops when he loses

; two states that work the same for every enemy. they start at $80 so they can't clash
; with an enemy's own states, which count up from 0.
ES_FLUNG         equ $80            ; got hit, is now airborne and no longer our problem
ES_STUN          equ $81            ; dazed by salt or a belly flop. harmless for a while
ES_DOWN          equ $82            ; on its back, because he slammed into it. also harmless

; what the hero is up to. the order matches the .states table in player.asm.
PS_NORMAL        equ 0              ; walking, standing, jumping, falling
PS_CHARGE        equ 1              ; tachiai!
PS_FLOP          equ 2              ; belly first, straight down
PS_SQUASH        equ 3              ; lying flat for a moment after a flop
PS_HURT          equ 4              ; knocked back
PS_BONK          equ 5              ; ran into something that didn't give
PS_DEAD          equ 6              ; falling off the screen

; ---- tuning (8.8 pixels per frame at 30 frames a second) -------------------
; this is where the game feel lives. speeds are in pixels per frame, written in hex with 2
; digits behind the point: $0200 is 2 pixels a frame, $0080 is half a pixel. accelerations
; are the same thing, but they get added to the speed every frame. we run at 30 frames a
; second, so $0200 is 60 pixels a second, and the screen is 96 wide.
;
; change one, run the build, play for a minute. repeat until it feels right.
WALK_MAX         equ $0200          ; top walking speed
WALK_ACC         equ $0058          ; how quickly he gets there (about 6 frames)
TURN_ACC         equ $0090          ; turning round is snappier, or he'd handle like a truck
GROUND_DRAG      equ $0060          ; how quickly he stops when we let go
SLICK_ACC        equ $0020          ; the same on a wet floor: everything takes ages...
SLICK_DRAG       equ $000C          ; ...and he basically doesn't stop
AIR_DRAG         equ $0018          ; slowing down in the air
GRAVITY          equ $0060          ; added to the falling speed every frame
FALL_MAX         equ $0500          ; 5 pixels a frame. much faster and he'd skip through floors
JUMP_SPEED       equ -$0490         ; negative = up
JUMP_CUT         equ -$0180         ; let go of jump early and we cap the speed to this
CHARGE_SPEED     equ $0480          ; more than twice his walking speed
CHARGE_FRAMES    equ 13             ; a regular charge, a bit under half a second
CHARGE_HOT       equ 24             ; the longest a hot sauce charge can go
CHARGE_COOLDOWN  equ 6              ; frames before he can charge again
FLOP_SPEED       equ $0600          ; straight down, faster than falling
DOWN_FRAMES      equ 90             ; how long they stay on their backs, 3 seconds
DOWN_HURRY       equ 24             ; and for the last bit of that they kick faster
DOWN_SAFE        equ 8              ; one slam can't hit the same one twice, so it waits this long
BOUNCE_LOW       equ -$0340         ; bouncing off somebody's head
BOUNCE_HIGH      equ -$04C0         ; same, but holding jump
DRUM_SPEED       equ -$0600         ; the big one
COYOTE_FRAMES    equ 4              ; he can still jump this long after walking off a ledge
BUFFER_FRAMES    equ 5              ; a jump pressed this early still counts when he lands
INVULN_FRAMES    equ 45             ; 1.5 seconds of mercy after getting hurt
MAX_HP           equ 6              ; the most rice balls the shop will let us have

; what the lost tablets teach him, and how many of them it takes. he can have all eight before
; the last boss, so there's still something left to use them on. what they do in detail is
; where they do it, look for TabletCount.
TABLETS_FLOP     equ 2              ; a belly flop dazes people twice as far away
TABLETS_SALT     equ 4              ; three handfuls of salt in the air, not two
TABLETS_DAZE     equ 6              ; whoever's dazed or on their back stays there twice as long
TABLETS_SLAM     equ 8              ; the first slam already sends them flying

; ---- variables (inside appBackUpScreen) ------------------------------------
; `ram` tells our assembler "don't output anything, just hand out addresses". so this is
; simply a list of names with a size each. InitScreen clears everything from FrontPage up
; to SaveData in one go, so keep new variables between those two.
ram VARS
SavedSP:      ds 2                  ; the OS's stack pointer, so we can quit from anywhere
FrontPage:    ds 1                  ; high byte of the buffer that's on screen
BackPage:     ds 1                  ; high byte of the one we're drawing (must follow FrontPage)
FlipReady:    ds 1                  ; 1 = done drawing, please swap them
RefreshCount: ds 1                  ; LCD refreshes since the last swap
TickPhase:    ds 1                  ; flips 0/1, we refresh on every second timer tick
GrayPhase:    ds 1                  ; 0-2, which of the three gray patterns is up
FrameCount:   ds 1                  ; counts game frames. most of the animation hangs off this
SlowFrames:   ds 2                  ; frames that came out late. we only use it for tuning
KeyHeld:      ds 1                  ; buttons that are down
KeyPressed:   ds 1                  ; buttons that went down just this frame (must follow KeyHeld)
RandSeed:     ds 2                  ; where the random numbers come from
ShakeTimer:   ds 1                  ; the screen shakes while this isn't 0
HitStop:      ds 1                  ; the world stands still while this isn't 0

CamX:         ds 2                  ; left edge of the screen in the room. always even, see engine.asm
CamMax:       ds 2                  ; furthest right it may go
RingPos:      ds 8                  ; first map column in each of the 4 rings

TilePtr:      ds 2                  ; map address of whatever TileAt looked at last
ClipY:        ds 1                  ; sprites get cut off at this row (64 = not at all)
BlitShift:    ds 1                  ; 0-3: how many pairs of pixels to shift right
BlitSP:       ds 2                  ; the real stack pointer while the blitter abuses sp

TextPage:     ds 1                  ; which buffer text goes into
TextX:        ds 1                  ; in letters. a letter is 4 pixels wide
TextY:        ds 1                  ; in pixels

; about the room we're in. RoomTheme to StartRow get copied straight out of the room's
; data in one go, so they have to stay in this order.
Room:         ds 1                  ; ROOM_ number
RoomTheme:    ds 1                  ; 1-4, which world it looks like
RoomWidth:    ds 1                  ; in tiles
StartCol:     ds 1                  ; where the hero starts if nobody says otherwise
StartRow:     ds 1                  ; (gets read along with StartCol)
SpawnCount:   ds 1                  ; how many things are on the spawn list
SpawnNext:    ds 1                  ; how far along that list we are
DoorCount:    ds 1                  ; how many doors
NextRoom:     ds 1                  ; go here next. $FF = we're fine where we are
NextCol:      ds 1                  ; and stand here. $FF = use StartCol and StartRow
NextRow:      ds 1                  ; (gets read along with NextCol)
QuitFlag:     ds 1                  ; 1 = the player has had enough
NearIcon:     ds 1                  ; the sprite over his head, arrow or bubble. 0 = none
EntryCol:     ds 1                  ; the column where he came into this room
CleanSoFar:   ds 1                  ; 1 = and he hasn't been hurt since
TalkNumber:   ds 2                  ; when there's a * in the dialogue, this is what gets printed

; for yard.asm. the first four start over whenever we load a room.
Bout:         ds 1                  ; bouts won so far
RingLive:     ds 1                  ; 1 = there's a bout going on, 0 = it's the break
RingRecord:   ds 1                  ; 1 = this is the furthest he's ever been
RingTimer:    ds 1                  ; frames left in the break
LossRoom:     ds 1                  ; the room where he lost the last time...
LossRow:      ds 1                  ; ...and how often in a row
TabletCount:  ds 1                  ; how many bits there are in Tablets, see CountTablets
ShowCount:    ds 1                  ; the practice pole counts slaps in here, the credits pages
ShowTimer:    ds 1                  ; and both of them count down frames in here
ActX:         ds 1                  ; the bosses move around in the credits. this is where he is...
ActY:         ds 1
ActPtr:       ds 2                  ; ...which step of his act he's doing...
ActLeft:      ds 1                  ; ...and for how many more frames

; the hero: a regular entity, then some extras only he needs. LoadRoom wipes the entity
; and the 9 bytes after it.
Player:       ds E_SIZE
PlCoyote:     ds 1                  ; frames left in which a ground jump is still okay
PlJumpBuf:    ds 1                  ; frames left in which we remember a jump press
PlInvuln:     ds 1                  ; frames left of not getting hurt
PlAnim:       ds 1                  ; $80 = thrown into the air, so letting go of jump does nothing
PlHp:         ds 1                  ; rice balls left
PlAirJump:    ds 1                  ; double jumps left until he lands
PlAirCharge:  ds 1                  ; charges left until he lands
PlCooldown:   ds 1                  ; frames until he can charge again
PlCombo:      ds 1                  ; how many he's sent flying in one go, for the coins
SafeX:        ds 2                  ; the last place he stood on solid ground...
SafeY:        ds 1                  ; ...which is where he goes after falling in a hole
PlFloor:      ds 1                  ; the tile he's standing on
MoveSide:     ds 1                  ; bit 7 = moving left this frame
MoveAny:      ds 1                  ; 0 = not moving sideways at all

BossHp:       ds 1                  ; for the bar at the top. 0 = there's no boss
BossPtr:      ds 2                  ; not used right now

; this bit is what goes into the save file, byte for byte. new things go at the end, then old
; saves still work (ReadSave explains why). if you change anything else about the order, old
; saves are garbage, and you have to change SAVE_MAGIC in main.asm.
SaveData:
SaveMagic:    ds 1                  ; if this isn't SAVE_MAGIC we don't trust the file
Progress:     ds 1                  ; bosses beaten, 0-4. also decides which moves he knows
Coins:        ds 2                  ; 0-999
MaxHp:        ds 1                  ; starts at 3, the shop sells more
Tablets:      ds 1                  ; one bit for each of the 8 hidden tablets
Intro:        ds 1                  ; 1 = already sat through the opening
Wins:         ds 2                  ; bosses and bouts in the ring, 0-999
Losses:       ds 2                  ; same for the other kind
Cups:         ds 1                  ; tournaments won, 0-9
BestBout:     ds 1                  ; the most bouts he's won in one tournament
Slaps:        ds 1                  ; his record on the practice pole
BestCombo:    ds 1                  ; the most enemies he's bowled over in one go
CleanRun:     ds 1                  ; 1 = he's crossed a whole level without a scratch
Wish:         ds 1                  ; how many of daruma's wishes have come true
Luck:         ds 1                  ; what the fortune box gave him, LUCK_ in yard.asm
Statue:       ds 1                  ; 1 = he's bought the statue. of himself
PurseCoins:   ds 2                  ; how much is in the bag he dropped. 0 = there isn't one
PurseRoom:    ds 1                  ; and where it is
PurseX:       ds 2
PurseY:       ds 1
PurseTold:    ds 1                  ; 1 = we've explained the bag
Stars:        ds 1                  ; one bit for each of the 8 gold stars
SAVE_SIZE     equ $-SaveData
StarCount:    ds 1                  ; how many bits there are in Stars, for the menu. not saved

; dust, stars and coins floating off. 8 bytes each: frames left, sprite, x (2 bytes), y,
; and 3 spare. LoadRoom clears these and the entities in one sweep, so they stay together.
Particles:    ds MAX_PARTICLES*8    ; see AddParticle
Entities:     ds MAX_ENTITIES*E_SIZE
EntitiesEnd:
; if this ever complains, we've run out of the 768 bytes. time to move something.
assert EntitiesEnd <= VARS+768

; the start of the memory we borrow. these three get filled from the room's data.
ram userMem
Doors:        ds MAX_DOORS*5        ; column, row, then where it goes: room, column, row
Spawns:       ds MAX_SPAWNS*5       ; state, column, row, type, extra (which friend it is, say)
TEXT_MAX      equ 340               ; the build complains if some dialogue is longer than this
TextBuf:      ds TEXT_MAX           ; unpacked dialogue, and room details while loading
assert TextBuf+TEXT_MAX <= RINGS

; shortcuts, so we can say (PlX) and not (Player+E_X) all day.
PlX           equ Player+E_X
PlY           equ Player+E_Y
PlVx          equ Player+E_VX
PlVy          equ Player+E_VY
PlState       equ Player+E_STATE
PlTimer       equ Player+E_TIMER
PlDir         equ Player+E_DIR
PlFlags       equ Player+E_FLAGS
