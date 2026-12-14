; ============================================================================
; story.asm - who says what, the shop, and the title screen
;
; the words themselves are in text/dialogue.txt. the build gives every piece of dialogue a
; number (TXT_INTRO and so on), and in here we only decide which one it's going to be.
; ============================================================================

; the picture for every friend. the numbers are what you write behind `people` in
; levels/rooms.txt:
;   0 okami-san   1 the cat   2 the tanuki (shop)   3 the master
;   4 the practice pole   5 the pot   6 the fortune box   7 daruma and his wishes
; 8 to 23 are referees, and the number says which piece of advice he has.
;   24 the duck   25 the crab   26 the baby   27 the statue
; the pole and the box aren't really people, but they stand around and you press up, so it
; works out.
NpcLooks:
    db SPR_OKAMI,SPR_CAT,SPR_TANUKI,SPR_MASTER,SPR_POLE,SPR_POT,SPR_BOX,SPR_DARUMA1
    rept 16
    db SPR_GYOJI
    endr
    db SPR_DUCK1,SPR_LITTLE_CRAB,SPR_LITTLE_BABY,SPR_P_WIN

; somebody pressed up next to friend a.
Talk:
    cp 8
    jr nc,.referee
    ld hl,.who
    jp JumpTable
; in the order of the numbers up there.
.who:
    dw .okami,.cat,.shop,.master,PracticePole,.pot,FortuneBox,DarumaWish
; referee 8 says HINT0, 9 says HINT1, and so on. from 24 it's the four from the yard.
.referee:
    cp 24
    jr c,.hint
    add a,TXT_YARD0-24
    jp Dialog
.hint:
    add a,TXT_HINT0-8
    jp Dialog
; okami-san runs the place. she and the master have something new to say after every boss,
; so it's just the first line plus how many we've beaten.
.okami:
    ld a,(Progress)
    add a,TXT_OKAMI0
    jp Dialog
.master:
    ld a,(Progress)
    add a,TXT_MASTER0
    call Dialog
    ld b,1                          ; and then he goes through everything the tablets taught you,
.lesson:                            ; in case you forgot
    ld a,(TabletCount)
    srl a
    cp b
    ret c
    ld a,b
    push bc
    call TabletLesson
    pop bc
    inc b
    jr .lesson
; the cat says whatever she likes.
.cat:
    call Random
    and 3
    add a,TXT_CAT0
    jp Dialog
; the pot's only there when the story's over. if you've found all eight tablets (inc a
; makes $FF into 0) it has something extra to say. either way you get the credits again.
.pot:
    ld a,(Tablets)                  ; the true ending wants every tablet
    inc a
    ld a,TXT_POT_ALL
    jr z,.credits
    ld a,TXT_POT
.credits:
    call Dialog
    jp ShowCredits

STATUE_PRICE     equ 500
; the tanuki sells extra rice balls. there are a few ways this can go: he's out of them,
; you're broke, you say no, or you pay up. once you have as many as you can carry, he tries to
; sell you a statue of yourself. it goes in the yard, it's completely useless, and it costs a
; fortune.
;
; one pass through a world is worth about 100 yen. each rice ball costs more than the last, and
; he only gets a new one in after you've beaten another boss. they used to be 50 each and all
; there from the start, and then you could empty the shop after the first world and had nothing
; left to look forward to.
.rice:
    db 60,120,200                   ; the first, second and third one
.shop:
    ld a,(MaxHp)
    cp MAX_HP
    jr nc,.statue
    sub 3                           ; how many has he bought already?
    ld e,a
    ld a,(Progress)
    cp e                            ; one to start with, and one more for every boss
    ld a,TXT_SHOP_OUT
    jp c,Dialog
    ld d,0
    ld hl,.rice
    add hl,de
    ld a,(hl)
    ld (TalkNumber),a               ; he says the price, and we keep it there until we need it
    call .price
    call CanPay
    ld a,TXT_SHOP_POOR
    jp c,Dialog
    ld a,TXT_SHOP
    call AskYes                     ; 2nd = yes, ALPHA = no
    ld a,TXT_SHOP_NO
    jp z,Dialog
    call .price
    call Pay
    ld hl,MaxHp
    inc (hl)
    call FillUp                     ; and it comes with a full belly
    ld a,TXT_SHOP_YES
    jp Dialog
.price:
    ld a,(TalkNumber)
    ld e,a
    ld d,0
    ret
.statue:
    ld a,(Statue)
    or a
    ld a,TXT_SHOP_DONE
    jp nz,Dialog
    ld de,STATUE_PRICE
    call CanPay
    ld a,TXT_STATUE_POOR
    jp c,Dialog
    ld a,TXT_STATUE
    call AskYes
    ld a,TXT_SHOP_NO
    jp z,Dialog
    ld de,STATUE_PRICE
    call Pay
    ld a,1
    ld (Statue),a
    ld a,TXT_STATUE_YES
    jp Dialog

; ---------------------------------------------------------------- title
; the title room is only 30 columns wide, that's 240 bytes of the map. the unpacked logo goes
; right behind it.
LOGO_RAM         equ MAP+256
LOGO_ROWS        equ 32             ; LOGO_H in tools/build.py is the same number

; the title screen is just a room. it has the village in the background and a rice ball
; walking around, we slide the camera back and forth, and put the logo on top.
TitleScreen:
    ld a,ROOM_TITLE
    ld (NextRoom),a
    ld a,$FF
    ld (NextCol),a
    call LoadRoom
    ld hl,LogoPacked
    ld de,LOGO_RAM
    call Unpack
.loop:
    call ReadKeys
    call Random                     ; stir the dice while we wait. how long the player takes
    ld hl,FrameCount
    ld a,(hl)
    and 3                           ; move the camera every 4th frame, it's a stroll
    jr nz,.still
    ld hl,(CamX)                    ; stroll through the village and back
    ld a,(Player+E_A)               ; there's no hero in here, so we borrow his spare byte to
    or a                            ; remember which way we're going
    ld de,2
    jr z,.pan
    ld de,-2
.pan:
    add hl,de
    ld (CamX),hl
    ld a,h
    or l
    jr z,.turn
    ld de,(CamMax)
    sbc hl,de
    jr nz,.still
.turn:
    ld a,(Player+E_A)
    xor 1
    ld (Player+E_A),a
.still:
    call UpdateRings
    call CopyBackground
    call UpdateEntities
    call DrawEntities
    call DrawLogo
    ld a,(BackPage)
    ld (TextPage),a
    ld hl,StrHeist                  ; which one this is. there may be more
    ld de,$0121
    call PutText
    call ClearStrip
    ld a,(FrameCount)               ; "press 2nd" and me, taking turns. there's nowhere else to put
    and 32                          ; my name, the rice ball needs the rest
    ld hl,StrPress
    ld de,$073A
    jr z,.bottom
    ld hl,StrAuthor
    ld de,$063A
.bottom:
    call PutText
    call Present
    ld a,(KeyPressed)
    bit K_PAUSE,a
    jr nz,.quit
    and (1<<K_JUMP)|(1<<K_CHARGE)
    jr z,.loop
    ret
.quit:
    ld a,1
    ld (QuitFlag),a
    ret

; make everything below the ground line white, the last 7 rows. that's where "press 2nd" goes.
; it used to be right above the ground, and everybody walked through it.
ClearStrip:
    ld a,(BackPage)
    ld h,a
    ld l,128+57                     ; first column you can see, row 57
    ld c,12
.col:
    ld b,7
    xor a
.row:
    ld (hl),a                       ; white means off in both planes
    set 2,h
    ld (hl),a
    res 2,h
    inc hl
    djnz .row
    ld de,64-7                      ; same row, next column
    add hl,de
    dec c
    jr nz,.col
    ret

; put the logo on the back buffer. it's too big for a sprite, so it has its own format:
; for every 8 pixel column there's 32 bytes of mask, 32 for the heavy plane and 32 for the
; weak one. here the mask is the other way around from the sprites: 1 = leave the
; background alone.
;
; tools/build.py makes it out of the game's own little font, blown up, with shading and a
; shadow.
DrawLogo:
    ld hl,LOGO_RAM
    ld a,(BackPage)
    ld d,a
    ld e,128
    ld b,12
.col:
    push bc
    push de
    push hl
    ld b,LOGO_ROWS
.row:
    push bc
    ld a,(hl)                       ; mask: 1 = keep the background
    ld b,a
    ld a,(de)
    and b
    ld c,a
    push hl
    push de
    ld de,LOGO_ROWS
    add hl,de
    pop de
    ld a,(hl)
    or c
    ld (de),a
    set 2,d
    ld a,(de)
    and b
    ld c,a
    push de
    ld de,LOGO_ROWS
    add hl,de
    pop de
    ld a,(hl)
    or c
    ld (de),a
    res 2,d
    pop hl
    inc hl
    inc e
    pop bc
    djnz .row
    pop hl
    ld de,LOGO_ROWS*3
    add hl,de
    pop de
    push hl
    ld hl,64
    add hl,de
    ex de,hl
    pop hl
    pop bc
    djnz .col
    ret
