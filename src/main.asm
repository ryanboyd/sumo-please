; ============================================================================
; Sumo, Please! The Great Chanko Heist - a sumo platform game for the TI-83+ and TI-84+
;
; main.asm - where it all starts. the app header, getting set up, the main loop, and
; putting everything back when we leave.
;
; flash on these calculators is cut into 16 KB pages, and our app has three of them:
;   page 0  all the code, the tiles and the font. this one's visible while we run
;   page 1  sprites. the blitter swaps it in for a moment when it needs it
;   page 2  rooms and dialogue, squashed. we unpack them to RAM when we need them
;
; the code only ever sees one of those pages at a time (at 4000h), which is the reason for
; most of the weirdness in blit.asm.
;
; the files in build/ are made by tools/build.py out of art/, levels/ and text/. don't
; edit those, they get overwritten every time.
; ============================================================================
include "constants.asm"
include "../build/gfx_equates.asm"
include "../build/level_equates.asm"
include "../build/text_equates.asm"

; how many pages we take up. the OS wants to know.
APP_PAGES        equ 3

page 0
; ---- app header ------------------------------------------------------------
    ; the OS reads this to find out what we are. it's a list of fields: two bytes of type and
    ; length, then the value. the whole thing is padded to 128 bytes, like every
    ; other app does it. real calculators are picky about this part, so we don't get creative.
    db $80,$0F,0,0,0,0              ; how long we are. build.py fills this in
    db $80,$12,$01,$04              ; which key signs it. 0104 is the freeware one
    db $80,$21,1                    ; version...
    db $80,$31,1                    ; ...and build number
    db $80,$48,"SUMOPLS "           ; our name in the APPS menu, always 8 letters
    db $80,$81,APP_PAGES            ; how many pages
    db $80,$90                      ; no TI splash screen, thanks
    db $03,$26,$09,$04,$04,$6F,$1B,$80  ; a date stamp. it's the same in every free app,
    db $02,$0D,$40                  ; because it comes with its own signature, by TI, and
    db $A1,$6B,$99,$F6,$59,$BC,$67,$F5,$85,$9C,$09,$6C,$0F,$B4,$03,$9B  ; nobody else can make
    db $C9,$03,$32,$2C,$E0,$03,$20,$E3,$2C,$F4,$2D,$73,$B4,$27,$C4,$A0  ; a new one
    db $72,$54,$B9,$EA,$7C,$3B,$AA,$16,$F6,$77,$83,$7A,$EE,$1A,$D4,$42
    db $4C,$6B,$8B,$13,$1F,$BB,$93,$8B,$FC,$19,$1C,$3C,$EC,$4D,$E5,$75
    db $80,$7F,0,0,0,0              ; that's the end of the header, the game starts here
    ds 16,0                         ; and 16 times "do nothing", to get to 128

; ---- start -----------------------------------------------------------------
; the OS jumps here when somebody picks us from the menu.
;
; first thing: do we even fit? we ask for a bit more than we need, so the OS has some room
; left to breathe (and to make our save file later).
Start:
    bcall _MemChk
    ld de,HEAP_SIZE+64
    or a
    sbc hl,de
    jp c,NotEnoughRam               ; carry = less free than we want

    ld hl,SaveData                  ; start from a blank career...
    ld de,SaveData+1
    ld bc,SAVE_SIZE-1
    ld (hl),0
    ldir
    ld a,SAVE_MAGIC                 ; ...with three rice balls...
    ld (SaveMagic),a
    ld a,3
    ld (MaxHp),a
    call ReadSave                   ; ...and then load the real one over it, if there is one

    ; borrow the memory. this moves all the user's variables up by HEAP_SIZE bytes. from here
    ; on we absolutely have to get to Quit, or they don't get it back.
    ld hl,HEAP_SIZE
    ld de,userMem
    bcall _InsertMem

    ; no interrupts while we rearrange the furniture. we remember where the stack was, so
    ; quitting works no matter how deep we are in calls. then the sprite blitter gets copied
    ; to RAM, since it can't run from flash (it swaps out the very page it would be on).
    di
    in a,(P_SPEED)                  ; how fast are we going? Quit puts that back
    push af
    xor a                           ; and then 6 MHz, whatever it was
    call SetSpeed
    ld (SavedSP),sp
    ld hl,BlitCode
    ld de,RAMCODE
    ld bc,BLIT_SIZE
    ldir
    call InitScreen
    call InitInterrupts

    call TitleScreen                ; comes back when somebody presses 2nd, or MODE to quit
    ld a,(QuitFlag)
    or a
    jr nz,Quit
    ld a,(MaxHp)                    ; start with a full belly
    ld (PlHp),a
    call Curtain
    call GoHome                     ; this only sets NextRoom, LoadRoom does the work
    call LoadRoom
    ld a,(Intro)                    ; the opening scene, but only once per career
    or a
    jr nz,MainLoop
    inc a
    ld (Intro),a
    call UpdateEntities             ; whoever shouldn't be here yet leaves on their first update.
    ld a,TXT_INTRO                  ; without this the pot's in the picture while she says it's gone
    call Dialog

; ---- main loop: 30 frames a second -----------------------------------------
; one time through here is one frame. Present waits for the screen, so this settles at 30
; a second by itself and we don't need any other timing.
;
; first everything moves, then everything gets drawn, then we show it. that order gives us
; the shortest delay between pressing a button and seeing something happen.
MainLoop:
    call ReadKeys                   ; what's being pressed?
    ld a,(KeyPressed)
    bit K_PAUSE,a                   ; MODE opens the menu, right in the middle of things
    call nz,PauseMenu
    ld hl,HitStop                   ; on a big hit we freeze everybody for a few frames. it's an
    ld a,(hl)                       ; old trick, and it makes hits feel much heavier than they are
    or a
    jr z,.move
    dec (hl)                        ; frozen: count down, draw, and skip all the moving
    jr .draw
.move:
    call UpdatePlayer               ; him first
    call UpdateEntities             ; then everybody else, including who touched whom
    call UpdateParticles            ; dust and stars
    call SpawnNearby                ; bring in whoever is about to scroll into view
    call RingTick                   ; and if there's a tournament on, see how that's going
    call UpdateCamera               ; last, so it follows where he ended up
.draw:
    call RenderFrame
    call Present
    ld a,(QuitFlag)
    or a
    jr nz,Quit
    ld a,(NextRoom)                 ; did somebody go through a door?
    inc a                           ; $FF + 1 = 0 = no
    jr z,MainLoop
    call Curtain                    ; yes. curtain down, change the set, carry on
    call LoadRoom
    jr MainLoop

; draws a whole frame into the back buffer. we go from back to front, and nothing gets
; erased first: the background covers the entire old picture anyway.
RenderFrame:
    call UpdateRings                ; draw the bits of background that scrolled into view
    call CopyBackground             ; paste the background
    call DrawEntities               ; foes, friends and bosses
    call DrawPlayer                 ; him
    call DrawParticles              ; dust on top
    call DrawHud                    ; rice balls and coins on top of everything
    jp DrawBanner                   ; "BOUT 7", but only in the ring

; ---- stop: put TI-OS back the way it was -----------------------------------
; leaving. we have to be good guests here: the interrupts, the stack, the flags pointer,
; the screen and the user's memory all go back to how we found them, otherwise the
; calculator crashes a little later and it looks like somebody else's fault.
;
; but first we wait until every key is up. X,T is still down at this point, and the OS
; would see it and type an X on the home screen. very rude.
Quit:
    halt                            ; let go of the keys first, or TI-OS would
    call ReadKeys                   ; type them on the home screen
    ld a,(KeyHeld)
    or a
    jr nz,Quit
    di
    im 1                            ; back to the OS's own interrupt routine
    ld sp,(SavedSP)                 ; forget about any calls we were in the middle of
    ld iy,osFlags                   ; the OS gets really upset if iy points anywhere else
    ld a,$40                        ; top row back to 0, in case we quit during a screen shake
    out (P_LCDCMD),a
    pop af                          ; as fast as before. this is the push from Start
    call SetSpeed
    ld a,%00001011                  ; ON key and timer interrupts on, the way the OS likes them
    out (P_INTMASK),a
    ei
    ld hl,userMem                   ; give the memory back. hl = where, de = how much
    ld de,HEAP_SIZE
    bcall _DelMem
    call WriteSave                  ; only now is there room for a save file
    bcall _GrBufClr                 ; our interrupt table was in the graph buffer, so clear that
    set 0,(iy+graphFlags)           ; junk and tell the OS to redraw the graph when it needs it
    bcall _ClrLCDFull
    bcall _HomeUp
    bcall _JForceCmdNoChar          ; bye!

; go at speed a (0 = 6 MHz, 1 = 15).
;
; the silver edition and the 84s can do 15 MHz. sounds great, but how fast we send bytes to the
; LCD is counted out for 6, and at 15 it can't keep up. the plain TI-83+ only has the one
; speed and no port for it, so there we don't touch anything.
SetSpeed:
    ld b,a
    in a,(P_MODEL)
    rla                             ; bit 7 into carry
    ret nc
    ld a,b
    and 3                           ; the rest of the port isn't ours
    out (P_SPEED),a
    ret

; we never got started, so there's nothing to put back. say what's wrong, wait for a key
; and leave.
;
; the string gets copied to RAM first. _PutS lives on another flash page, and once that
; page is swapped in, ours is gone, our string included.
NotEnoughRam:
    bcall _ClrLCDFull
    bcall _HomeUp
    ld hl,StrNoRam
    ld de,TextScratch
    ld bc,StrNoRamEnd-StrNoRam      ; the OS cannot read strings from an App
    ldir
    ld hl,TextScratch
    bcall _PutS
    bcall _GetKey
    bcall _JForceCmdNoChar
; a place for things the OS has to be able to read.
TextScratch      equ saveSScreen
; the screen is 16 letters wide, so the extra spaces push the second half to a new line.
StrNoRam:
    db "SUMOPLS NEEDS   15K OF FREE RAM.",0
StrNoRamEnd:

; get the screen and our variables into a known state.
InitScreen:
    ld hl,BUF0                      ; wipe both frame buffers. the usual trick: write one 0,
    ld de,BUF0+1                    ; then have ldir copy it over the rest
    ld bc,$0FFF
    ld (hl),0
    ldir
    ld hl,FrontPage                 ; wipe the variables, but stop before the save data,
    ld de,FrontPage+1               ; because we only just loaded that
    ld bc,SaveData-FrontPage-1      ; all variables up to the saved game
    ld (hl),0
    ldir
    ld hl,(BUF1&$FF00)|(BUF0>>8)    ; front = buffer 0, back = buffer 1
    ld (FrontPage),hl
    ld a,64                         ; don't cut off any sprites
    ld (ClipY),a
    ld a,r                          ; r changes all the time, so it makes a decent first seed
    ld (RandSeed),a
    ld a,$05                        ; tell the LCD to move down one row after every byte. that's
    out (P_LCDCMD),a                ; why all our buffers are stored column by column
    ret

; take over the timer interrupt. in mode 2 the z80 reads the address of our routine out of
; a table, at (i * 256 + whatever happens to be on the bus). on this calculator that
; second part could be anything. so we fill the whole table with the same byte, and then
; every possible read gives us the same address: $9595. we put a jump to the real routine
; there.
;
; it has to be 257 bytes, not 256, because a read at the very last one needs a neighbor.
InitInterrupts:
    ld hl,IM2_TABLE                 ; 257 times the same byte, because the bus
    ld de,IM2_TABLE+1               ; value during an interrupt is unknown
    ld bc,256
    ld (hl),IM2_VECTOR>>8
    ldir
    ld a,$C3                        ; $C3 is the opcode for jp
    ld (IM2_VECTOR),a
    ld hl,InterruptHandler
    ld (IM2_VECTOR+1),hl            ; ...and this is where to
    ld a,IM2_TABLE>>8               ; i = high byte of the table
    ld i,a
    im 2
    ld a,%00000110                  ; slowest timer, 118 ticks a second, and the normal memory map
    out (P_TIMER),a
    xor a                           ; everything off for a moment, which throws away anything
    out (P_INTMASK),a               ; that was still waiting
    ld a,%00001010                  ; then only timer 1 on. the ON key stays off, we don't
    out (P_INTMASK),a               ; want it interrupting us
    ei
    ret

; ---------------------------------------------------------------- saved game
; the save is a small appvar called SUMOPLS. it holds exactly the SAVE_SIZE bytes that
; start at SaveData, nothing fancy. an appvar can be archived too, in which case it
; survives a RAM reset. we bring it back out when we need it.
SAVE_MAGIC       equ $5E            ; first byte of a real save. change it if the layout changes
AppVarObj        equ $15            ; the OS's number for "appvar"
; what our save file is called, the way the OS wants it: the kind of variable, then the name.
SaveName:
    db AppVarObj,"SUMOPLS",0

; find the save file. carry = there isn't one. otherwise de points at it.
;
; the name goes to RAM before we ask, for the same reason as the string up there: the OS
; can't see our page. if the file is in the archive (b isn't 0) we bring it back to RAM,
; and then have to look it up all over again because it moved.
FindSave:
    ld hl,SaveName
    ld de,TextScratch               ; the OS cannot see this page either
    ld bc,9
    ldir
    ld hl,TextScratch
    bcall _Mov9ToOP1
    bcall _ChkFindSym
    ret c
    ld a,b
    or a
    ret z
    bcall _Arc_Unarc                ; archived: bring it back to RAM
    ld hl,TextScratch
    bcall _Mov9ToOP1
    bcall _ChkFindSym
    ret

; load the save over our fresh one, if there is one and it looks like ours.
;
; it may be shorter than what we'd write today. we only ever add things at the end, so then we
; take what's there, and the new things stay at 0. that way nobody has to start over because we
; had another idea.
ReadSave:
    call FindSave
    ret c
    ld a,(de)                       ; the OS puts a 2 byte size in front of the data
    ld c,a
    dec a
    cp SAVE_SIZE                    ; empty, or longer than ours? we don't know what that is
    ret nc
    inc de
    inc de
    ld a,(de)
    cp SAVE_MAGIC
    ret nz                          ; not ours, or too old. leave it alone
    ex de,hl
    ld de,SaveData
    ld b,0
    ldir
    ret

; write the save back, making the file first if this is the first time.
;
; if there's a file but it has the wrong size, it's from another version of the game. then it
; has to go, because if ours is bigger we'd be writing over whatever the OS keeps behind it.
WriteSave:
    call FindSave
    jr c,.make
    ld a,(de)                       ; the size is in the first two bytes
    cp SAVE_SIZE
    jr z,.write
    bcall _DelVar
.make:
    ld hl,TextScratch
    bcall _Mov9ToOP1
    ld hl,SAVE_SIZE
    bcall _CreateAppVar
.write:
    inc de
    inc de
    ld hl,SaveData
    ld bc,SAVE_SIZE
    ldir
    ret

; the rest of the code. the order doesn't matter much, with one exception: the tables
; below want to start on a 256 byte boundary and go last.
include "engine.asm"
include "ui.asm"
include "room.asm"
include "player.asm"
include "physics.asm"
include "entities.asm"
include "bosses.asm"
include "story.asm"
include "yard.asm"
include "blit.asm"
include "../build/strings.asm"

; ---- tables that want to start on a page boundary ---------------------------
    ; we look things up in these all the time, and if a table starts on a round address we can
    ; just put the index in l and the table's page in h. no adding needed. so we pad.
    ds (256-($&255))&255,$FF
TileAttr:
include "../build/tile_attrs.asm"
    ds (256-($&255))&255,$FF
TileGfx:
include "../build/tile_gfx.asm"

page 1
include "../build/sprite_gfx.asm"

page 2
include "../build/levels.asm"
include "../build/text.asm"
