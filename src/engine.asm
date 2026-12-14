; ============================================================================
; engine.asm - the machinery: grayscale, scrolling, sprites, keys
;
; this screen can do black and white. that's it, that's the hardware. we get gray by
; cheating: we redraw the whole screen 59 times a second, and a pixel that's on in only
; some of those redraws looks gray, because the LCD is slow and so are our eyes.
;
; we keep two pictures ("planes") for that. the heavy one is shown 2 out of 3 times and
; the weak one 1 out of 3. put a pixel in...
;   neither    white
;   weak       light gray
;   heavy      dark gray
;   both       black
;
; done naively, that flickers. so we don't switch the whole screen between planes at once,
; we give every pixel its own turn, in a little diagonal pattern that moves along with
; each refresh. the flicker's still there, but it's spread out so finely that it mostly
; disappears.
;
; the price is that the refreshing eats almost half of the processor. a frame is two
; refreshes, about 203,000 clock cycles, and only a bit over 100,000 of those are left for
; the actual game. that number is the reason for everything in here that looks overdone.
;
; all pictures in memory go down a column (64 bytes), then on to the next 8 pixels to the
; right. that's the order the LCD wants, and "one row down" is just `inc l`. the weak
; plane sits exactly 400h bytes after the heavy one, so `set 2,h` gets us from one to the
; other, and `res 2,h` gets us back.
; ============================================================================

; ---------------------------------------------------------------- interrupts
; the timer calls this 118 times a second, no matter what else is going on. we only
; refresh on every second call, because doing all 118 would leave no time to play.
;
; it also does the buffer swap. we only swap right before a refresh, never halfway through
; one, so the picture never tears.
InterruptHandler:
    push af
    ld a,%00001000                  ; switching the timer's bit off and on again is how you say
    out (P_INTMASK),a               ; "got it, thanks". skip this and it fires again right away
    ld a,%00001010                  ; timer 1 only (the ON key stays quiet)
    out (P_INTMASK),a
    ld a,(TickPhase)                ; 0, 1, 0, 1...
    xor 1
    ld (TickPhase),a
    jr z,.refresh
    pop af
    ei
    ret
.refresh:
    push bc
    push de
    push hl
    ld hl,RefreshCount              ; how many refreshes the current picture has had
    inc (hl)
    ld a,(FlipReady)                ; is there a new picture waiting?
    or a
    jr z,.show
    ld a,(hl)
    cp 2                            ; every picture gets at least two refreshes. that's what
    jr c,.show                      ; makes it a steady 30 a second and not "as fast as it can"
    ld (hl),0
    xor a
    ld (FlipReady),a
    ld hl,(FrontPage)               ; swap front and back: load both bytes, flip them, store them
    ld a,h
    ld h,l
    ld l,a
    ld (FrontPage),hl
.show:
    call ShowScreen
    pop hl
    pop de
    pop bc
    pop af
    ei
    ret

; one byte to the LCD. for each pixel, take the weak plane where the mask has a 1 and the
; heavy plane where it has a 0. the xor-and-xor is a classic: it merges two bytes through
; a mask without needing a spare register, which is great because we don't have one.
macro GRAYBYTE mask
    ld a,(de)
    xor (hl)
    and mask
    xor (hl)
    out (P_LCDDATA),a
    inc l
    inc e
endm

; one column, 64 rows: 21 times three rows, plus one more. the three masks take turns
; going down, which makes the diagonal pattern.
;
; the LCD controller is slow. it needs about 60 clock cycles between bytes, and if we go
; any faster it just ignores us and we get garbage. so the `jr $+2` and the nops in here
; aren't leftovers. they do nothing, on purpose, for exactly long enough.
;
; count every path if you change this, also the one out of the loop. a djnz that doesn't jump
; is 5 cycles faster than one that does, and because of that the last byte of every column used
; to come after 55. it got ignored, the next column started a row too low, and the whole game
; was slanted. now nothing in here is below 63.
macro GRAYCOLUMN m0,m1,m2
    ld a,c                          ; c = the LCD's "go to column" command, $20 and up
    out (P_LCDCMD),a
    inc c
    ld b,21
    nop                             ; it needs a moment after a command, too
    nop
    nop
    nop
..row:
    GRAYBYTE m0
    jr $+2
    nop
    GRAYBYTE m1
    jr $+2
    nop
    GRAYBYTE m2
    nop
    djnz ..row
    nop                             ; these two make up for the jump we didn't take
    nop
    GRAYBYTE m0
    ld a,l                          ; four columns fit in 256 bytes. l wrapped around to 0?
    or a
    jr nz,..same
    inc h                           ; then we're on to the next page, in both planes
    inc d
..same:
    ld a,c                          ; 12 columns and we're done
    cp $2C
    jp z,ShowDone
endm

; send the front buffer to the LCD. this runs inside the interrupt, so everything in here
; comes straight out of the game's time.
;
; the screen shake is a freebie: the LCD can be told which row of its memory is at the
; top, so we wiggle that number and the whole picture jumps up and down without us
; redrawing a thing.
ShowScreen:
    ld a,(ShakeTimer)               ; a screen shake moves the LCD's top row
    or a
    jr z,.still
    dec a
    ld (ShakeTimer),a
    and 3                           ; 0-3 pixels, counting down along with the timer
.still:
    or $40
    out (P_LCDCMD),a
    ld a,(FrontPage)
    ld h,a
    ld l,128                        ; skip the first two columns, they're margin (2 * 64)
    add a,4
    ld d,a
    ld e,l
    ld bc,$0020                     ; LCD column command in c
    ld a,$80                        ; LCD row 0
    out (P_LCDCMD),a
    ld a,(GrayPhase)                ; next pattern: 0, 1, 2, 0, 1, 2...
    inc a
    cp 3
    jr c,.phase
    xor a
.phase:
    ld (GrayPhase),a
    or a
    jr z,ShowA
    dec a
    jp z,ShowB
    jp ShowC
; the same column routine three times, each with its masks rotated by one. columns go A,
; B, C, A, B, C across the screen, and every refresh starts one further along. we write it
; out like this so we don't have to look up masks while we're racing the LCD. after 12
; columns the macro jumps to ShowDone.
ShowA:
    GRAYCOLUMN %10010010,%01001001,%00100100
ShowB:
    GRAYCOLUMN %01001001,%00100100,%10010010
ShowC:
    GRAYCOLUMN %00100100,%10010010,%01001001
    jp ShowA
ShowDone:
    ret

; the frame is finished: hand it over, then wait until it's really on screen.
;
; we don't swap the buffers ourselves, we raise a flag and the interrupt does it at the
; next good moment. `halt` sleeps until the next interrupt, so the waiting is easy on the
; battery. if two refreshes have already gone by we were too slow, and we count that, so
; we can see it while tuning.
Present:
    ld a,(RefreshCount)
    cp 2
    jr c,.ontime
    ld hl,(SlowFrames)
    inc hl
    ld (SlowFrames),hl
.ontime:
    ld a,1
    ld (FlipReady),a
.wait:
    halt
    ld a,(FlipReady)
    or a
    jr nz,.wait
    ld hl,FrameCount
    inc (hl)
    ret

; just sit there for b frames. we don't call this anywhere at the moment, but it's handy
; when you're trying something out.
WaitFrames:
    push bc
    ld b,4                          ; four timer ticks
.tick:
    halt
    djnz .tick
    pop bc
    djnz WaitFrames
    ret

; ---------------------------------------------------------------- keypad
; find out which buttons are down. the keypad is a grid: we switch on one group of keys by
; writing a byte with a single 0 in it, wait a tiny bit, and read back which ones are
; pressed. pressed is 0 as well, so everything's upside down here.
;
; we need four groups for our eight buttons. at the end we also work out which ones are
; *newly* down, since "holding jump" and "pressed jump just now" are very different things
; in a platformer.
ReadKeys:
    ld a,$FE                        ; group 0: the arrows
    out (P_KEYPAD),a
    ld b,0
    nop
    nop
    in a,(P_KEYPAD)
    cpl                             ; flip it, so 1 = pressed
    ld c,a
    xor a
    bit 1,c
    jr z,.l
    or 1<<K_LEFT
.l: bit 2,c
    jr z,.r
    or 1<<K_RIGHT
.r: bit 3,c
    jr z,.u
    or 1<<K_UP
.u: bit 0,c
    jr z,.d
    or 1<<K_DOWN
.d: ld b,a
    ld a,$BF                        ; group 6: 2nd and MODE
    out (P_KEYPAD),a
    nop
    nop
    nop
    in a,(P_KEYPAD)
    bit 5,a                         ; 2nd
    jr nz,.j
    set K_JUMP,b
.j: bit 6,a                         ; MODE
    jr nz,.m
    set K_PAUSE,b
.m: ld a,$DF                        ; group 5: ALPHA. it's the top bit, so rla moves it into carry
    out (P_KEYPAD),a
    nop
    nop
    nop
    in a,(P_KEYPAD)
    rla                             ; ALPHA
    jr c,.a
    set K_CHARGE,b
.a: ld a,$EF                        ; group 4: X,T. same trick
    out (P_KEYPAD),a
    nop
    nop
    nop
    in a,(P_KEYPAD)
    rla                             ; X,T,theta,n
    jr c,.x
    set K_SALT,b
.x: ld a,$FF                        ; no group selected
    out (P_KEYPAD),a
    ld hl,KeyHeld
    ld a,(hl)                       ; what was down last time
    cpl                             ; what was *not* down last time...
    and b                           ; ...and is now
    ld (hl),b
    inc hl
    ld (hl),a                       ; KeyPressed
    ret

; a = a random byte. leaves bc, de and hl alone.
;
; seed = seed * 5 + 1, with the z80's refresh register stirred in. r counts instructions,
; so it depends on everything that's happened so far, including how long the player
; dawdled at the title screen. this isn't cryptography, it decides whether a crate has a
; coin in it.
Random:
    push hl
    push de
    ld hl,(RandSeed)
    ld d,h
    ld e,l
    add hl,hl
    add hl,hl
    add hl,de                       ; seed * 5 + 1
    inc hl
    ld a,r
    xor l
    ld l,a
    ld (RandSeed),hl
    ld a,h
    xor l
    pop de
    pop hl
    ret

; ---------------------------------------------------------------- background
; scrolling is the expensive part on this machine, so here's how we dodge it.
;
; redrawing a full screen of tiles every frame would blow the whole budget. shifting the
; picture over by a few pixels would too. so we keep the background around four times,
; already shifted by 0, 2, 4 and 6 pixels. wherever the camera is, one of the four fits,
; and we copy it straight to the buffer.
;
; that's why the camera only stops on even pixels. going to every pixel would take eight
; copies, and we don't have the memory.
;
; each copy is a "ring" of 16 columns: map column n always sits in slot (n and 15). when
; the camera moves on, the new column simply overwrites the one that fell off the other
; side, and nothing else has to move. the screen is 12 columns wide, so there's some
; slack.
;
; this routine draws one map column (bc) into ring a (0-3), 8 cells from the top down.
DrawColumn:
    push bc
    ld e,a                          ; keep the ring number, RingAddress wants it in e
    ld h,b
    ld l,c
    add hl,hl                       ; column * 8 = where that column starts in the map
    add hl,hl
    add hl,hl
    ld a,h
    add a,MAP>>8
    ld h,a                          ; hl = map column
    push hl
    call RingAddress                ; de = destination
    pop hl
    ld b,8
.cell:
    push bc
    push hl
    push de
    call DrawCell
    pop hl                          ; destination down 8 rows
    ld bc,8
    add hl,bc
    ex de,hl
    pop hl
    inc hl
    pop bc
    djnz .cell
    pop bc
    ret

; ring e (0-3) and map column c in, address of that column in the ring out (de). it also
; puts the ring number in BlitShift, because that's exactly how far DrawCell has to shift.
RingAddress:
    ld a,e
    ld (BlitShift),a
    add a,a                         ; a ring is 2 KB, so 8 pages
    add a,a
    add a,a                         ; ring * 8 pages
    add a,RINGS>>8
    ld d,a
    ld a,c
    and 15                          ; which of the 16 slots
    rrca
    rrca                            ; column * 64
    ld e,a
    and 3
    add a,d
    ld d,a
    ld a,e
    and $C0
    ld e,a
    ret

; draw one 8x8 cell of a shifted background. hl = the tile in the map, de = where it goes.
;
; since the picture is shifted, a cell on screen usually shows the right part of one tile
; and the left part of the next one. so we fetch both, put them side by side as 16 pixels,
; shift that along and keep the 8 we need. most of the world is plain sky, so we check for
; "both blank" first and take the shortcut.
DrawCell:
    ld a,(hl)
    ld bc,8
    add hl,bc
    ld c,(hl)                       ; the tile to the right is 8 bytes further on
    ld b,a
    or c                            ; both 0 = both blank
    jp z,.blank
    push de
    exx                             ; we're short on registers, so the destination goes in
    pop hl                          ; the spare set
    exx
    ld a,b                          ; de = left tile's graphics
    call TileAddress
    push hl
    ld a,c
    call TileAddress
    ld b,h                          ; bc = right tile's graphics
    ld c,l
    pop de
    ld a,(BlitShift)                ; each shift has its own copy of the loop, so no counting
    or a
    jr z,.shift0
    dec a
    jp z,.shift2
    dec a
    jp z,.shift4
    jp .shift6
; not shifted at all, so just copy the left tile: 8 bytes into each plane. written out
; long because a loop would cost more than the copying.
.shift0:
    ex de,hl
    exx
    push hl
    exx
    pop de
    call .copy8
    ld a,e
    sub 8
    ld e,a
    ld a,d
    add a,4
    ld d,a
.copy8:
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ld a,(hl)
    ld (de),a
    inc l
    inc e
    ret

; the loop for the other three. it does 8 bytes for the heavy plane, hops 400h further and
; does 8 for the weak one. de = left tile, bc = right tile, hl' = destination. `shift` is
; one of the three little macros below, and leaves the byte we want in a.
macro CELLBYTES shift
    ld a,2
..plane:
    ex af,af'
    rept 8
    ld a,(de)
    inc e
    ld h,a
    ld a,(bc)
    inc c
    ld l,a
    shift
    exx
    ld (hl),a
    inc l
    exx
    endr
    exx
    ld a,l
    sub 8
    ld l,a
    ld a,h
    add a,4
    ld h,a
    exx
    ex af,af'
    dec a
    jp nz,..plane
    ret
endm
; left tile in h, right tile in l. shift the pair left and the byte we want ends up in h.
; for 6 it's quicker to go 2 to the right and take l.
macro SHIFTBY2
    add hl,hl
    add hl,hl
    ld a,h
endm
macro SHIFTBY4
    add hl,hl
    add hl,hl
    add hl,hl
    add hl,hl
    ld a,h
endm
macro SHIFTBY6
    srl h
    rr l
    srl h
    rr l
    ld a,l
endm
.shift2:
    CELLBYTES SHIFTBY2
.shift4:
    CELLBYTES SHIFTBY4
.shift6:
    CELLBYTES SHIFTBY6

.blank:                             ; nothing here but sky. 8 zeroes in each plane
    ex de,hl
    xor a
    ld b,8
.b1:
    ld (hl),a
    inc l
    djnz .b1
    ld a,l
    sub 8
    ld l,a
    ld a,h
    add a,4
    ld h,a
    xor a
    ld b,8
.b2:
    ld (hl),a
    inc l
    djnz .b2
    ret

; hl = where the pixels of tile a are. 16 bytes per tile: 8 heavy, 8 weak.
TileAddress:
    ld l,a
    ld h,0
    add hl,hl
    add hl,hl
    add hl,hl
    add hl,hl
    ld a,h
    add a,TileGfx>>8
    ld h,a
    ret

; draw all four rings from scratch, 12 columns each. that's slow, but we only do it when a
; room loads, and then the curtain's closed anyway.
DrawAllRings:
    xor a
.ring:
    push af
    call CameraColumn               ; bc = first column
    pop af
    push af
    call RingSlot
    ld (hl),c
    inc hl
    ld (hl),b
    ld e,12
.col:
    push de
    push af
    call DrawColumn
    pop af
    pop de
    inc bc
    dec e
    jr nz,.col
    pop af
    inc a
    cp 4
    jr c,.ring
    ret

; bc = the map column at the left edge of the screen. just CamX / 8.
CameraColumn:
    ld bc,(CamX)
    srl b
    rr c
    srl b
    rr c
    srl b
    rr c
    ret

; hl = the entry of ring a in RingPos. leaves a alone.
RingSlot:
    push af
    add a,a
    add a,RingPos & 255
    ld l,a
    ld a,RingPos >> 8
    adc a,0
    ld h,a
    pop af
    ret

; the camera moved, so the rings need a new column here and there.
;
; the ring we're about to show has to be right, so that one gets however many columns it
; needs. the other three can lag behind a bit. we let them catch up as long as we've drawn
; fewer than two columns this frame, and that spreads the work out evenly. before we did
; it like this, some frames drew a pile of columns and the next ones none, and more than a
; third of all frames came out late.
UpdateRings:
    ld a,(CamX)
    rrca
    and 3
    ld e,a                          ; e = ring
    ld d,0                          ; d = columns drawn
.current:
    push de
    ld a,e
    call StepRing
    pop de
    jr z,.rest
    inc d
    jr .current
.rest:
    ld b,3
.other:
    ld a,d
    cp 2
    ret nc
    ld a,e
    inc a
    and 3
    ld e,a
    push bc
    push de
    call StepRing
    pop de
    pop bc
    jr z,.next
    inc d
.next:
    djnz .other
    ret

; move ring a one column closer to where the camera is, and draw the column that comes
; into view. z = it was there already, nothing to do.
StepRing:
    call RingSlot
    push af
    call CameraColumn
    ld e,(hl)
    inc hl
    ld d,(hl)                       ; de = where the ring is, bc = where it should be
    ld a,c                          ; rooms are narrower than 256 columns, so the low bytes
    sub e                           ; tell us whether it's the same...
    ld e,a
    jr z,.there
    ld a,b
    sbc a,d                         ; ...and this tells us which way to go
    jr c,.left
    dec hl                          ; moving right: the 12th column comes into view
    ld c,(hl)
    ld b,0
    inc bc
    ld (hl),c
    ld hl,11
    add hl,bc
    ld b,h
    ld c,l
    jr .draw
; moving left: the new column is the first one.
.left:
    dec hl
    ld c,(hl)
    ld b,0
    dec bc
    ld (hl),c
.draw:
    pop af
    call DrawColumn
    or 1
    ret
.there:
    pop bc
    ret

; start the frame by copying the right ring into the back buffer: 12 columns, twice, once
; for each plane. because it's a ring, those 12 columns may run off the end and continue
; at the start, so sometimes it's two copies per plane.
CopyBackground:
    ld a,(CamX)
    rrca                            ; (CamX / 2) and 3 = which shift fits the camera
    and 3
    ld e,a
    call CameraColumn
    push bc
    call RingAddress
    pop bc
    ex de,hl                        ; hl = first column in the ring
    ld a,(BackPage)
    ld d,a
    ld e,128                        ; skip the 2 margin columns
    push hl
    push de
    push bc
    call .plane
    pop bc
    pop de
    pop hl
    ld a,h
    add a,4
    ld h,a
    ld a,d
    add a,4
    ld d,a
.plane:
    ld a,c
    and 15
    sub 16                          ; 16 - slot = columns left before the ring wraps
    neg                             ; columns before the ring wraps
    cp 12
    jr c,.wraps
    ld a,12
    jr CopyColumns
.wraps:
    ld b,a
    push bc
    call CopyColumns
    pop bc
    ld a,12
    sub b
    ld bc,-1024
    add hl,bc
; fall through

; copy a columns of 64 bytes from hl to de.
;
; this alone is about a quarter of the time we have for a frame, so it's unrolled: 64 ldi
; in a row. one ldi is 16 cycles where ldir would take 21, and over 1536 bytes that adds
; up. ldi clears the p/v flag once bc hits 0, which is what `jp pe` is looking at.
CopyColumns:
    ld b,a
    xor a                           ; bc = columns * 64
    srl b
    rra
    srl b
    rra
    ld c,a
.loop:
    rept 64
    ldi
    endr
    jp pe,.loop
    ret

; ---------------------------------------------------------------- sprites
; draw sprite a. hl = left edge on screen, e = top, both may be negative. bit 0 of d =
; draw it facing left.
;
; here we only work out where it goes, and throw it away if it's off screen. the real work
; happens in blit.asm, which runs from RAM. x gets rounded down to an even number, because
; the blitter knows the same four shifts as the background.
;
; we add 16 to x because the buffer has two margin columns on the left. a sprite that's
; half off the screen just draws into the margin, where nobody sees it, so we never have
; to cut off the left or right side of anything.
DrawSprite:
    ld c,a
    ld a,l                          ; t = x + 16. anything from 0 to 111 is at least partly visible
    add a,16
    ld l,a
    ld a,h
    adc a,0
    ret nz
    ld a,l
    cp 112
    ret nc
    ld h,0                          ; address = (t / 8) * 64
    rrca
    and 3                           ; the bits we divided away tell us the shift
    ld (BlitShift),a
    ld a,l
    and $F8
    ld l,a
    add hl,hl
    add hl,hl
    add hl,hl
    ld a,(BackPage)
    add a,h
    ld h,a
    ld a,(ClipY)
    ld b,a
    ld a,e
    di                              ; blit.asm explains why
    jp BlitStart                    ; the rest runs with the sprite page swapped in
