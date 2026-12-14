; ============================================================================
; blit.asm - puts sprites on the screen. also does our unpacking
;
; this file is stored in flash like everything else, but we copy it to RAM when the game
; starts and run it there. it has to be that way: the sprites are on another flash page,
; to see them we swap that page in, and then our own page is gone. code sitting on the
; page it just swapped out doesn't get very far.
;
; so this code runs at a different address than where it's stored. that's what `phase` and
; `dephase` are for: they tell the assembler to work out the jumps for the place where
; it'll really be. our first version didn't do that. every jump went to where the code
; used to be, and the game crashed before the title screen.
;
; the other dirty trick: we read sprite data with the stack pointer. `pop` fetches two
; bytes and moves along in 10 cycles, and nothing else on a z80 comes close. the catch is
; that an interrupt pushes its return address onto the stack, and our stack is pointing at
; sprites. so interrupts stay off while we do it. it's only a few thousand cycles, and the
; timer's interrupt just waits and goes off right after.
;
; how a sprite is stored: three words (16 pixels each) for every row:
;   mask              1 = there's a pixel here, 0 = see-through
;   mask xor heavy
;   mask xor weak
; for every byte on screen we do (screen or mask) xor data. see-through pixels: or 0, xor
; 0, nothing happens. solid ones: the `or` makes it a 1 no matter what was there, and the
; xor turns that into exactly the bit we want. so we get all four shades, white included,
; for the same price as the usual and-then-or.
; ============================================================================

; draw one sprite. DrawSprite in engine.asm is the front door, please go through that.
;
; in: a = top row (signed), b = don't draw below this row, c = sprite number, d bit 0 =
; facing left, hl = address of row 0 in the first of the (up to) three columns it covers.
BlitCode:                           ; the address it's stored at, in flash
phase RAMCODE
BlitStart:                          ; the address it runs at, in RAM
    ex af,af'
    in a,(P_BANK)                   ; which page are we on? we write that into the code at
    ld (BlitHome+1),a               ; BlitHome, so it knows where home is
    dec a                           ; the pages of an app go downwards, so page 1 is one less
    out (P_BANK),a
    push hl
    ld l,c                          ; 8 bytes per sprite in the table: picture, the same one
    ld h,0                          ; facing left, the height, and a spare
    add hl,hl
    add hl,hl
    add hl,hl
    ld a,h
    add a,SpriteTable>>8
    ld h,a
    bit 0,d                         ; facing left? then take the second picture. we store both,
    jr z,.right                     ; because flipping bits around takes way too long
    inc l
    inc l
.right:
    ld e,(hl)
    inc l
    ld a,(hl)
    inc l
    bit 0,d
    jr nz,.height
    inc l
    inc l
.height:
    ld d,a                          ; de = the picture we want
    ld c,(hl)                       ; c = how tall it is
    ex af,af'
    or a                            ; sticking out of the top?
    jp p,.top
    ld l,a                          ; then skip the rows we can't see
    add a,c
    jr z,.none                      ; all of them? never mind then
    jp m,.none
    ld c,a
    xor a
    sub l
    ld l,a
    ld h,0
    push bc
    ld b,h
    ld c,l
    add hl,hl
    add hl,bc                       ; * 3 and then * 2: 6 bytes per row
    add hl,hl                       ; rows * 6
    pop bc
    add hl,de
    ex de,hl
    xor a
; now the bottom. b is the row where we have to stop. that's usually 64, the end of the
; screen, but leeks use it to hide the part of them that's still underground.
.top:
    ld l,a
    ld a,b
    sub l                           ; how many rows until we have to stop
    jr z,.none
    jr c,.none
    cp c                            ; more than we have? great, draw all of it
    jr nc,.fits
    ld c,a
.fits:
    ld a,l
    ld ixl,c                        ; ixl counts the rows. we're out of normal registers
    pop hl
    add a,l
    ld l,a
    ld (BlitSP),sp                  ; put the real stack away, and from here on sp is
    ex de,hl                        ; our picture
    ld sp,hl
    ex de,hl
    ld de,64                        ; de and bc hop one column right and left. bc' and de' will
    ld bc,-64                       ; hold the picture, so we're constantly swapping with exx
    ld a,(BlitShift)                ; one loop for each of the four shifts
    or a
    jr z,.go0
    dec a
    jr z,.go2
    dec a
    jp z,Blit4
    jp Blit6
.none:
    pop hl
    jr BlitLeave
.go0:
    jp Blit0
.go2:
    jp Blit2

; finished. the real stack comes back, then our page, then the interrupts, in that order.
BlitDone:
    ld sp,(BlitSP)
BlitLeave:
BlitHome:
    ld a,0                          ; this 0 got overwritten up there. code that edits itself!
    out (P_BANK),a
    ei
    ret

; one byte on screen: (screen or mask) xor data. mask and data are in the spare registers,
; the address is in the normal ones.
macro PLOT mask,data
    ld a,(hl)
    exx
    or mask
    xor data
    exx
    ld (hl),a
endm

; 16 pixels of sprite, moved over a bit, spill into a third byte. these macros do that.
;
; moving right by 2 is easy: two pixels to the right, and the spill ends up in a. moving
; right by 6 we do backwards. we pretend we've already gone 8 (that's just using other
; registers, so it's free) and move 2 back to the left. for 4 it doesn't matter which way,
; left is faster because `add hl,hl` shifts 16 bits in one go.
macro RIGHT2
    xor a
    srl h
    rr l
    rra
    srl h
    rr l
    rra
endm
; same idea, but to the left: the three bytes come out as a, h, l.
macro LEFT2
    xor a
    add hl,hl
    rla
    add hl,hl
    rla
endm
macro LEFT4
    xor a
    add hl,hl
    rla
    add hl,hl
    rla
    add hl,hl
    rla
    add hl,hl
    rla
endm
; depending on which way we shifted, the three bytes are in different registers. the next
; four just put them where PLOT expects them: pixels in e, h, l and the mask in b, c, d.
macro DATA_HLA                      ; into e, h, l
    ld e,h
    ld h,l
    ld l,a
endm
macro DATA_AHL
    ld e,a
endm
macro MASK_HLA                      ; into b, c, d
    ld b,h
    ld c,l
    ld d,a
endm
macro MASK_AHL
    ld b,a
    ld c,h
    ld d,l
endm

; one row of a shifted sprite, over and over. pop the mask and shift it, pop the heavy
; data and shift that, draw three bytes going right. then we hop to the weak plane, pop
; and shift its data, and draw three bytes going *left*, which puts us back where we
; started without any extra math. one row down, next.
macro BLITROWS self,shift,keepmask,keepdata
..row:
    exx
    pop hl
    shift
    keepmask
    pop hl
    shift
    keepdata
    exx
    PLOT b,e
    add hl,de
    PLOT c,h
    add hl,de
    PLOT d,l
    set 2,h                         ; over to the weak plane, and back leftwards
    exx
    pop hl
    shift
    keepdata
    exx
    PLOT d,l
    add hl,bc
    PLOT c,h
    add hl,bc
    PLOT b,e
    res 2,h
    inc l                           ; next row
    dec ixl                         ; any left?
    jp nz,self
    jp BlitDone
endm

; no shift at all (the sprite's x is a multiple of 8). then it only covers two columns and
; there's nothing to shift, so it gets its own loop, and it's a lot faster.
Blit0:                              ; byte-aligned: only two columns
    exx
    pop bc
    pop de
    exx
    PLOT b,d
    add hl,de
    PLOT c,e
    set 2,h
    exx
    pop de
    exx
    PLOT c,e
    add hl,bc
    PLOT b,d
    res 2,h
    inc l
    dec ixl
    jp nz,Blit0
    jp BlitDone
; the other three are the same loop with different shifting.
Blit2:
    BLITROWS Blit2,RIGHT2,MASK_HLA,DATA_HLA
Blit4:
    BLITROWS Blit4,LEFT4,MASK_AHL,DATA_AHL
Blit6:
    BLITROWS Blit6,LEFT2,MASK_AHL,DATA_AHL

; ---- unpack a resource from the App's third page into RAM -------------------
; hl = squashed data on page 2, de = where to put it.
;
; rooms are mostly long stretches of nothing, so we use about the simplest packing there
; is. we read a byte:
;   0          that's all
;   1 to 127   copy that many bytes as they are
;   128 up     take the next byte and repeat it (n - 125) times, so 3 to 130
; tools/levels.py does the squashing.
;
; this one's in RAM for the same reason as the blitter: it swaps our page out. the
; interrupt routine lives on that page, so interrupts have to wait here too.
Unpack:
    di
    in a,(P_BANK)
    push af
    sub 2                           ; page 2 of the app is two below page 0
    out (P_BANK),a
.next:
    ld a,(hl)
    inc hl
    or a
    jr z,.end
    jp m,.run
    ld c,a                          ; a plain stretch
    ld b,0
    ldir
    jr .next
.run:
    sub 125
    ld b,a
    ld a,(hl)
    inc hl
.fill:
    ld (de),a
    inc de
    djnz .fill
    jr .next
.end:
    pop af
    out (P_BANK),a
    ei
    ret

; hl = address of a 2 byte number on page 2, comes back as that number. page 2 starts its
; data with tables of addresses, and we can't look at them from here without this.
ReadWord:
    di
    in a,(P_BANK)
    push af
    sub 2
    out (P_BANK),a
    ld c,(hl)
    inc hl
    ld b,(hl)
    pop af
    out (P_BANK),a
    ld h,b
    ld l,c
    ei
    ret
BlitEnd:
dephase
BLIT_SIZE equ BlitEnd-BlitStart
; that's how much room there is in saveSScreen.
assert BLIT_SIZE <= 768
