; ============================================================================
; ui.asm - text, speech boxes, the bar at the top, the pause menu
;
; our letters are 3 pixels wide and 5 high, in a 4 pixel grid, so there's room for 22 of
; them in a speech box. there's upper case only. at this size, lower case is a rumor.
;
; text isn't stored as ascii but as positions in our font, which saves us from translating
; while we draw. 252 to 255 ($FC to $FF) are special, see Dialog.
; ============================================================================

; draw letter a at TextX/TextY, and move on to the next spot.
;
; two letters fit in one byte. the font has every letter sitting in the right half, so for
; a letter on the left we shift it over by 4. we `or` it into the picture, so it's black
; and leaves everything around it alone.
PutChar:
    push hl
    push de
    push bc
    push af
    ld l,a
    ld h,0
    ld d,h
    ld e,l
    add hl,hl
    add hl,hl
    add hl,de                       ; * 5, because a letter is 5 bytes, one per row
    ld de,Font
    add hl,de
    ex de,hl
    ld hl,TextX
    ld a,(hl)
    inc (hl)
    srl a                           ; carry = it goes in the right half
    push af
    add a,2                         ; skip the margin
    rrca
    rrca
    ld l,a
    and 3
    ld h,a
    ld a,(TextPage)
    add a,h
    ld h,a
    ld a,l
    and $C0
    ld l,a
    ld a,(TextY)
    add a,l
    ld l,a
    pop af                          ; carry = right half
    ld b,5
.row:
    push af
    ld a,(de)
    jr c,.right                     ; left half: swap it over
    rlca
    rlca
    rlca
    rlca
.right:
    ld c,a
    or (hl)
    ld (hl),a
    set 2,h                         ; both planes = black
    ld a,c
    or (hl)
    ld (hl),a
    res 2,h
    inc l
    inc de
    pop af
    djnz .row
    pop af
    pop bc
    pop de
    pop hl
    ret

; a whole string, from hl, at x = d (in letters) and y = e (in pixels). $FF is the end.
PutText:
    call SetCursor
.next:
    ld a,(hl)
    inc hl
    cp $FF
    ret z
    call PutChar
    jr .next

; the next letter goes to x = d, y = e.
SetCursor:
    ld a,d
    ld (TextX),a
    ld a,e
    ld (TextY),a
    ret

; a white box with a black edge, across the whole screen and c rows high. a = which
; buffer. for speech and for the menu.
;
; it goes column by column, like everything else. the edge on the left and right is one
; pixel in the first and the last column, that's the $80 and the $01.
DrawBox:
    ld h,a
    ld l,128                        ; skip the margin
    ld b,12
.col:
    push bc
    ld d,$80                        ; border pixels: left edge of the first
    ld a,b                          ; column, right edge of the last
    cp 12
    jr z,.side
    ld d,$01
    dec a
    jr z,.side
    ld d,0
.side:
    push hl
    call .strip
    pop hl
    push hl
    set 2,h
    call .strip
    pop hl
    ld de,64
    add hl,de
    pop bc
    djnz .col
    ret
; one column: black, then c - 2 rows of whatever's in d, then black.
.strip:
    ld b,c
    dec b
    dec b
    ld (hl),$FF
    inc l
.fill:
    ld (hl),d
    inc l
    djnz .fill
    ld (hl),$FF
    ret

; put tile a on the screen, at column b and row c. these don't move, so they're much
; quicker than sprites. we use them for everything in the bar at the top.
PutIcon:
    push bc
    push af
    ld a,b
    add a,2
    rrca
    rrca
    ld e,a
    and 3
    ld d,a
    ld a,(BackPage)
    add a,d
    ld d,a
    ld a,e
    and $C0
    add a,c
    ld e,a
    pop af
    call TileAddress
    rept 8
    ldi
    endr
    ld a,e
    sub 8
    ld e,a
    set 2,d
    rept 8
    ldi
    endr
    pop bc
    ret

; ---------------------------------------------------------------- status bar
; the bar at the top: rice balls on the left, coins on the right. in a boss fight his
; energy takes the place of the coins.
DrawHud:
    ld a,(MaxHp)
    ld d,a
    ld a,(PlHp)
    ld e,a
    ld bc,0
.rice:
    push de
    ld a,b
    cp e                            ; full up to PlHp, then empty up to MaxHp
    ld a,TILE_HUD_RICE
    jr c,.full
    ld a,TILE_HUD_EMPTY
.full:
    call PutIcon
    pop de
    inc b
    ld a,b
    cp d
    jr c,.rice
    ld a,(BossHp)
    or a
    jr z,.coins
    ld e,a                          ; boss energy grows from the right
    ld b,11
.boss:
    push de
    ld a,TILE_HUD_BOSS
    call PutIcon
    pop de
    dec b
    dec e
    jr nz,.boss
    ret
.coins:
    ld bc,$0900
    ld a,TILE_HUD_COIN
    call PutIcon
    ld bc,$0A00
    xor a
    call PutIcon
    ld bc,$0B00
    xor a
    call PutIcon
    ld a,(Luck)                     ; and if he's lucky, what kind of luck it is
    or a
    jr z,.noluck
    add a,TILE_HUD_LUCK-1
    ld bc,$0700
    call PutIcon
.noluck:
    ld a,(BackPage)
    ld (TextPage),a
    ld hl,(Coins)
    ld de,$1501                     ; half a tile away from the coin, or it looks like one more 0
; fall through

; print hl (0 to 999) at x = d, y = e, always three digits. we count how often 100 fits
; in, then 10, and what's left is the last one.
PutNumber:
    call SetCursor
    ld de,-100
    call .digit
    ld de,-10
    call .digit
    ld a,l
    add a,FONT_0
    jp PutChar
.digit:
    ld a,FONT_0-1
.sub:
    inc a
    add hl,de
    jr c,.sub
    or a
    sbc hl,de
    jp PutChar

; print hl (0 to 999) where the cursor is, without any zeros in front. c remembers if we've
; had a real digit yet.
PutPlain:
    ld c,0
    ld de,-100
    call .digit
    ld de,-10
    call .digit
    ld a,l
    add a,FONT_0
    jp PutChar
.digit:
    ld b,-1 & 255
.sub:
    inc b
    add hl,de
    jr c,.sub
    or a
    sbc hl,de
    ld a,b
    or c
    ret z                           ; a zero, and nothing before it
    ld c,1
    ld a,b
    add a,FONT_0
    jp PutChar

; a more coins, twice as many if the fortune box said so. this is for the ones he finds and
; knocks out of people. prizes go through AddYen, because if somebody promises 20 yen it should
; be 20. we used to double those too, and you could be rich in a minute.
AddCoins:
    ld l,a
    ld a,(Luck)
    cp LUCK_GOLD
    ld a,l
    jr nz,AddYen
    add a,a
; fall through

; a more yen, and stop at 999 because there's only room for three digits.
AddYen:
    ld hl,(Coins)
    add a,l
    ld l,a
    jr nc,.nc
    inc h
.nc:
    ld de,999
    push hl
    or a
    sbc hl,de
    pop hl
    jr c,.ok
    ex de,hl
.ok:
    ld (Coins),hl
    ret

; ---------------------------------------------------------------- speech
; somebody's talking! a = what they say. we stop the game, put a box at the top, and type
; it out letter by letter. doesn't come back until it's been read.
;
; the text has four special codes in it: $FE = new line, $FD = new box (after a button
; press), $FF = that's all, and $FC = print TalkNumber here (that's a * in the text file).
Dialog:
    call LoadText
    ld hl,TextBuf
.page:
    push hl
    call RenderFrame
    ld a,(BackPage)
    ld c,25
    call DrawBox
    call Present
    ld a,(FrontPage)                ; we type right onto the screen that's showing, so letters
    ld (TextPage),a                 ; turn up one at a time without drawing any new frames
    pop hl
    ld de,$0103
    call SetCursor
.next:
    ld a,(hl)
    inc hl
    cp $FC
    jr z,.number
    jr nc,.control
    push hl
    call Say
    pop hl
    jr .next
.number:
    push hl
    ld hl,(TalkNumber)
    call PutPlain
    pop hl
    jr .next
.control:
    cp $FD
    jr z,.newpage                   ; $FD = next box
    cp $FE
    jr nz,WaitButton                ; that was the last one, and WaitButton returns for us
    ld a,(TextY)                    ; $FE = next line
    add a,7                         ; 5 for the letter and 2 in between
    ld e,a
    ld d,1
    call SetCursor
    jr .next
.newpage:
    call WaitButton
    jr .page

; type one thing from the text: a letter, or a pair.
;
; there are 48 letters and 252 numbers we can use, so most of them would be free. we use those
; for pairs: each one stands for two others, and Pairs (the build makes it) says which. those
; two can be pairs again, so one byte can be "the " or even "yokozuna". it sounds complicated,
; but all it takes is calling ourselves, and the dialogue gets half as big.
Say:
    cp PAIR_FIRST
    jr c,.letter
    sub PAIR_FIRST
    ld l,a
    ld h,0
    add hl,hl
    ld de,Pairs
    add hl,de
    push hl
    ld a,(hl)                       ; the first half...
    call Say
    pop hl
    inc hl
    ld a,(hl)                       ; ...and then the second
    jr Say
.letter:
    call PutChar
    or a
    ret z                           ; don't wait for spaces, it sounds better. well, looks
    halt
    call ReadKeys
    ld a,(KeyHeld)
    and (1<<K_JUMP)|(1<<K_CHARGE)
    ret nz                          ; holding a button makes it go faster
    halt
    halt
    ret

; blink a little square in the corner until somebody presses 2nd or ALPHA. KeyPressed
; still has the button in it afterwards, and the shop uses that for yes and no.
WaitButton:
    push hl
    ld c,0
.loop:
    push bc
    halt
    call ReadKeys
    pop bc
    inc c
    ld a,c
    and 15
    jr nz,.keys
    ld a,(FrontPage)                ; bottom right corner of the speech box
    add a,((11+2)*64) >> 8
    ld h,a
    ld l,(((11+2)*64) & 255) + 19
    ld b,3
.square:
    ld a,(hl)
    xor %00011100
    ld (hl),a
    set 2,h
    ld a,(hl)
    xor %00011100
    ld (hl),a
    res 2,h
    inc l
    djnz .square
.keys:
    ld a,(KeyPressed)
    and (1<<K_JUMP)|(1<<K_CHARGE)
    jr z,.loop
    pop hl
    ret

; unpack dialogue number a into TextBuf.
LoadText:
    ld l,a
    ld h,0
    add hl,hl
    ld de,TextTable
    add hl,de
    call ReadWord
    ld de,TextBuf
    jp Unpack

; ---------------------------------------------------------------- pause
; the menu: your rank, how you're doing, and three things you can do. your rank goes up with
; every boss.
;
; the game just stops while we're in here. we aren't called again until it's closed, so
; there's nothing we need to pause.
PauseMenu:
    call RenderFrame
    ld a,(BackPage)
    ld c,60
    call DrawBox
    call Present
    ld a,(FrontPage)
    ld (TextPage),a
    ld a,(Wish)                     ; done with everything? wishes, tablets, stars? (the last
    cp WISHES                       ; wish is a cup, so that's covered)
    jr c,.mortal
    ld a,(Tablets)
    ld hl,Stars
    and (hl)                        ; $FF only if both of them are
    inc a
    ld a,5                          ; then there's one more rank that isn't a real one
    jr z,.rank
.mortal:
    ld a,(Progress)                 ; 0 = jonokuchi, 4 = yokozuna
.rank:
    add a,a
    ld e,a
    ld d,0
    ld hl,RankNames
    add hl,de
    ld a,(hl)
    inc hl
    ld h,(hl)
    ld l,a
    ld de,$0103
    call PutText
    call CountStars
    ld ix,.numbers                  ; then how he's doing, two numbers on every line
    ld b,7
.number:
    push bc
    ld l,(ix+0)                     ; the words
    ld h,(ix+1)
    ld e,(ix+2)                     ; where they go
    ld d,(ix+3)
    call PutText
    ld l,(ix+4)                     ; and which number comes after them
    ld h,(ix+5)
    ld e,(hl)
    ld d,0
    ld a,(ix+6)                     ; one byte or two?
    or a
    jr z,.byte
    inc hl
    ld d,(hl)
.byte:
    ex de,hl
    call PutPlain
    ld de,7
    add ix,de
    pop bc
    djnz .number
    ld hl,StrMenu1
    ld de,$0125
    call PutText
    ld hl,StrMenu2
    ld de,$012C
    call PutText
    ld hl,StrMenu3
    ld de,$0133
    call PutText
.loop:
    halt
    call ReadKeys
    ld a,(KeyPressed)
    and (1<<K_JUMP)|(1<<K_PAUSE)
    ret nz
    ld a,(KeyPressed)
    bit K_CHARGE,a                  ; ALPHA goes home. it costs nothing, so nobody gets stuck
    jr nz,.home
    bit K_SALT,a
    jr z,.loop
    ld a,1
    ld (QuitFlag),a                 ; the main loop does the rest
    ret
.home:
    ld a,(Room)
    cp ROOM_HUB                     ; we're home already
    ret z
    jp GoHome
; the words, where they go (x and y), the number, and 1 if it's a two byte one.
.numbers:
    dw StrWon,$010D,Wins
    db 1
    dw StrLost,$0C0D,Losses
    db 1
    dw StrTablets,$0114,TabletCount
    db 0
    dw StrCups,$0C14,Cups
    db 0
    dw StrWishes,$011B,Wish
    db 0
    dw StrBest,$0C1B,BestBout
    db 0
    dw StrStars,$1003,StarCount     ; this one's up there, next to his rank
    db 0

; how many gold stars does he have? it's in a, and in StarCount.
CountStars:
    ld a,(Stars)
    call CountBits
    ld a,b
    ld (StarCount),a
    ret

; the same for the tablets, into TabletCount. we do this when a room gets loaded and when he finds
; one, so it's always right, and everybody who wants to know can just look.
CountTablets:
    ld a,(Tablets)
    call CountBits
    ld a,b
    ld (TabletCount),a
    ret

; b = how many bits in a are 1. shift it left until there's nothing left, and count what
; falls out.
CountBits:
    ld b,0
.loop:
    or a
    ret z
    add a,a
    jr nc,.loop
    inc b
    jr .loop

; close the curtain: black columns from both sides until they meet in the middle. looks
; good, and more importantly, it hides the moment when we load the next room.
Curtain:
    ld b,6
.step:
    push bc
    ld a,6
    sub b
    push af
    call .column
    pop af
    ld b,a
    ld a,11
    sub b
    call .column
    halt
    halt
    halt
    pop bc
    djnz .step
    ret
; make one column black, right on the screen that's showing.
.column:
    add a,2
    rrca
    rrca
    ld l,a
    and 3
    ld h,a
    ld a,(FrontPage)
    add a,h
    ld h,a
    ld a,l
    and $C0
    ld l,a
    ld b,64
.fill:
    ld (hl),$FF
    set 2,h
    ld (hl),$FF
    res 2,h
    inc l
    djnz .fill
    ret
