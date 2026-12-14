; ============================================================================
; yard.asm - everything there is to do besides saving the pot
;
; the story takes an evening. this file is for the evenings after that: the tournament in
; the ring out back, the practice pole, the fortune box, daruma's wishes, and the bag of
; money you drop when you lose. the credits are in here too.
;
; none of it is needed to finish the game, and all of it fits in the 48 KB we were taking
; up anyway. that was the rule: if it makes the app bigger, it doesn't go in.
; ============================================================================

; ---------------------------------------------------------------- small helpers
; one more win or one more loss. hl = which counter. it stops at 999, like the coins.
Tally:
    ld e,(hl)
    inc hl
    ld d,(hl)
    inc de
    push hl
    ld hl,999
    call CompareHlDe
    pop hl
    ret c                           ; 999 is less than what we'd get, so leave it
    ld (hl),d
    dec hl
    ld (hl),e
    ret

; ask something. a = the question. z = no. the dialogue ends when a button gets pressed, and
; that button is still in KeyPressed, so we know if it was 2nd (yes) or ALPHA (no).
AskYes:
    call Dialog
    ld a,(KeyPressed)
    bit K_JUMP,a
    ret

; has he got de yen? carry = no.
CanPay:
    ld hl,(Coins)
    jp CompareHlDe

; take de yen. ask CanPay first!
Pay:
    ld hl,(Coins)
    or a
    sbc hl,de
    ld (Coins),hl
    ret

; a full belly.
FillUp:
    ld a,(MaxHp)
    ld (PlHp),a
    ret

; ---------------------------------------------------------------- the tournament
; a real tournament is fifteen bouts, so ours is too. one belly of rice for all of them,
; with a tea break after five and after ten. every bout somebody else drops into the ring,
; more and more of them, and the last bout is a rematch with one of the bosses.
;
; you don't get to do all of it right away. after the first boss you're let in for five bouts,
; after the second for ten, and the whole thing opens after the third. that way there's always
; a reason to come back here between two worlds. it also pays a lot less than it used to, see
; the tanuki in story.asm for what money's worth.
;
; if you win all fifteen you get the cup. then you can come back and do it again, but for
; every cup you own (up to two) there's one more enemy in each bout. so it's never quite
; finished, and that's the idea.
BOUTS            equ 15
BOUT_PRIZE       equ 2              ; yen for every bout you win
NEW_BOUT_PRIZE   equ 5              ; and this much more if you've never been that far
CUP_PRIZE        equ 50
BOUT_BREAK       equ 50             ; frames between two bouts
BOUT_MOST        equ 6              ; never more enemies than this, it's a small ring
RING_LEFT        equ 8              ; as far as an enemy can go to either side
RING_RIGHT       equ 88

; called once a frame, and only does something if we're in the ring. is anybody left? then
; the bout's still on. if not, it's a win, and after a little break the next ones come in.
RingTick:
    ld a,(Room)
    cp ROOM_RING
    ret nz
    ld a,(PlState)
    cp PS_DEAD
    ret z
    ld ix,Entities
    ld de,E_SIZE
    ld bc,MAX_ENTITIES*256          ; b = slots to look at, c = 1 if there's somebody left
.look:
    ld a,(ix+E_TYPE)                ; regular enemies and bosses count. salt doesn't
    or a
    jr z,.next
    cp ET_DARUMA+1
    jr c,.foe
    cp ET_TOWER
    jr c,.next
    cp ET_POT
    jr nc,.next
    ld c,1
    jr .next
; the flying ones don't care about ropes. a gyoza once swooped out of the ring, stayed there,
; and that was a very long bout. so we put everybody back in, except if they're on their way
; out because he hit them.
.foe:
    ld c,1
    ld a,(ix+E_STATE)
    cp ES_FLUNG
    jr z,.next
    ld a,(ix+E_X)
    bit 7,(ix+E_XH)                 ; left of the room altogether?
    jr nz,.left
    cp RING_LEFT
    jr c,.left
    cp RING_RIGHT+1
    jr c,.next
    ld (ix+E_X),RING_RIGHT
    jr .next
.left:
    ld (ix+E_X),RING_LEFT
    ld (ix+E_XH),0
.next:
    add ix,de
    djnz .look
    dec c
    ret z                           ; still at it

    ld hl,RingLive
    ld a,(hl)
    or a
    jr z,.break
    ld (hl),0                       ; they were here a moment ago and now they're gone. a win!
    ld a,BOUT_BREAK
    ld (RingTimer),a
    ld hl,Bout
    inc (hl)
    ld hl,Wins
    call Tally
    ld a,BOUT_PRIZE
    call AddYen
    ld hl,BestBout
    ld a,(Bout)
    cp (hl)
    jr c,.norecord
    jr z,.norecord
    ld (hl),a
    ld a,1
    ld (RingRecord),a
    ld a,NEW_BOUT_PRIZE             ; further than ever before? that pays extra, but only once
    call AddYen
.norecord:
    ld a,(Progress)                 ; is that all he's allowed to do for now?
    cp 3
    jr nc,.anybody
    ld b,a
    add a,a
    add a,a
    add a,b                         ; 5 bouts for every boss
    ld hl,Bout
    cp (hl)
    jr z,.division
.anybody:
    ld a,(Bout)
    cp BOUTS
    jr z,.champion
    cp 5
    jr z,.tea
    cp 10
    ret nz
.tea:
    call FillUp
    ld a,TXT_RING_TEA
    jp Dialog
.division:
    ld (TalkNumber),a
    ld a,SPR_P_WIN
    ld (Player+E_SPR),a
    ld a,TXT_RING_MORE
    call Dialog
    jp LeaveRing
.champion:
    ld hl,Cups                      ; nine cups is all the shelf can hold
    ld a,(hl)
    cp 9
    jr nc,.full
    inc (hl)
.full:
    ld a,SPR_P_WIN
    ld (Player+E_SPR),a
    ld a,TXT_RING_CUP
    call Dialog
    ld a,CUP_PRIZE
    call AddYen
    jr LeaveRing
.break:
    ld hl,RingTimer
    dec (hl)
    ret nz

    ; next bout. the last one is a boss.
    ld a,1
    ld (RingLive),a
    ld a,(Bout)
    cp BOUTS-1
    jr z,.boss
    ; how many? one, one more for every three bouts he's won, and one more for each cup
    ld b,0
.third:
    inc b
    sub 3
    jr nc,.third
    ld a,(Cups)
    cp 3
    jr c,.cups
    ld a,2
.cups:
    add a,b
    cp BOUT_MOST+1
    jr c,.notmany
    ld a,BOUT_MOST
.notmany:
    ld b,a
    ; and who? it starts with two kinds, and there's a new one every other bout
    ld a,(Bout)
    srl a
    add a,2
    cp 9
    jr c,.kinds
    ld a,8
.kinds:
    ld c,a
.one:
    push bc
    call RingEnemy
    pop bc
    djnz .one
    ret

; a boss he's beaten before. roll until it's one of those.
.boss:
    call Random
    and 3
    ld hl,Progress
    cp (hl)
    jr nc,.boss
    ld e,a
    ld d,0
    ld hl,.heights
    add hl,de
    ld c,(hl)
    add a,ET_TOWER
    ld de,72
    jp AddEntity
.heights:
    db 24,32,32,24                  ; tower, duck, crab, baby: the same as in their own rooms

; out of the ring, through its own door. the first door on the list says where that goes.
LeaveRing:
    call FillUp
    ld hl,Doors+2
    ld de,NextRoom
    ldi
    ldi
    ldi
    ret

; one enemy for the ring. c = how many kinds to pick from, b = which one of this bout it is.
;
; most of them drop in from above, one after the other, so there's time to see them coming.
; and always on the side where he isn't, because getting hit by something you couldn't see
; is no fun.
RingEnemy:
    call Random
    and 7
    cp c
    jr nc,RingEnemy
    ld e,a
    ld d,0
    ld hl,.kinds
    add hl,de
    ld a,(hl)
    push af
    ld a,b                          ; the further back in line, the higher up it starts
    add a,a
    add a,a
    add a,a
    neg
    sub 8
    ld c,a
    pop af
    cp ET_LEEK                      ; leeks come out of the floor, and the two that fly
    jr nz,.notleek                  ; need a height to fly at
    ld c,40
.notleek:
    cp ET_ZABUTON
    jr nz,.notcushion
    ld c,20
.notcushion:
    cp ET_GYOZA
    jr nz,.notgyoza
    ld c,6
.notgyoza:
    push af
    call Random
    and 3
    add a,a
    add a,a
    add a,a                         ; 0, 8, 16 or 24
    ld e,a
    ld a,(PlX)
    cp 48                           ; which half is he in?
    ld a,12
    jr nc,.side
    ld a,60
.side:
    add a,e
    ld e,a
    ld d,0
    pop af
    call AddEntity
    ret c
    ld (iy+E_B),c
    ld a,(iy+E_X)                   ; and they look towards the middle
    cp 48
    ret c
    ld (iy+E_DIR),1
    ret
; easy ones first.
.kinds:
    db ET_ONIGIRI,ET_SOAP,ET_SHAKER,ET_DUCK,ET_GYOZA,ET_DARUMA,ET_ZABUTON,ET_LEEK

; lost in the ring. that doesn't cost any money, you only go back out into the yard with
; whatever you've won. StateDead sends us here.
RingLost:
    ld a,(Bout)
    ld (TalkNumber),a
    ld a,(RingRecord)
    or a
    ld a,TXT_RING_LOST
    jr z,.say
    ld a,TXT_RING_RECORD
.say:
    call Dialog
    jp LeaveRing

; "BOUT 7", in the break before it starts. RenderFrame calls this every frame.
DrawBanner:
    ld a,(Room)
    cp ROOM_RING
    ret nz
    ld a,(RingLive)
    or a
    ret nz
    ld a,(Bout)
    cp BOUTS                        ; just won the whole thing, so there's no next one
    ret z
    inc a
    ld hl,StrBout
    ld de,$0814
; fall through

; on the picture we're drawing right now: the words at hl, and then the number in a.
PutLabel:
    push af
    ld a,(BackPage)
    ld (TextPage),a
    call PutText
    pop af
    ld l,a
    ld h,0
    jp PutPlain

; ---------------------------------------------------------------- the practice pole
; every stable has one of these, it's called a teppo. you slap it, right, left, right, left,
; and you do that for years. we only do it for about eight seconds.
;
; it only counts when you press the side whose turn it is. holding both or mashing one of
; them gets you nowhere. and it only pays when you beat your own record, so nobody can get
; rich here.
POLE_FRAMES      equ 240
PracticePole:
    ld a,TXT_POLE
    call AskYes
    ret z
    xor a
    ld (ShowCount),a
    ld (NearIcon),a
    ld (PlDir),a
    ld a,POLE_FRAMES
    ld (ShowTimer),a
.loop:
    call ReadKeys
    ld a,(PlDir)                    ; facing right means it's the right hand's turn
    or a
    ld a,1<<K_RIGHT
    jr z,.hand
    ld a,1<<K_LEFT
.hand:
    ld hl,KeyPressed
    and (hl)
    jr z,.draw
    ld hl,ShowCount
    inc (hl)
    ld hl,PlDir
    ld a,(hl)
    xor 1
    ld (hl),a
    ld a,2
    ld (ShakeTimer),a
    ld de,(PlX)
    ld a,(PlY)
    add a,4
    ld c,a
    ld a,SPR_PUFF1
    ld b,5
    call AddParticle
.draw:
    ld a,SPR_P_CHARGE1
    ld (Player+E_SPR),a
    call UpdateParticles
    call RenderFrame
    ld hl,StrSlaps
    ld de,$010A
    ld a,(ShowCount)
    call PutLabel
    ld hl,StrTime                   ; a "second" here is 32 frames. close enough
    ld de,$110A
    ld a,(ShowTimer)
    rlca
    rlca
    rlca
    and 7
    call PutLabel
    call Present
    ld hl,ShowTimer
    dec (hl)
    jr nz,.loop
    ld a,(ShowCount)
    ld (TalkNumber),a
    ld hl,Slaps
    cp (hl)
    jr c,.same
    jr z,.same
    ld b,(hl)
    ld (hl),a
    sub b                           ; half a yen for every slap more than last time, rounded up.
    srl a                           ; only the difference, or you'd get paid for the whole lot
    adc a,0                         ; again every time you're one better
    call AddYen
    ld a,TXT_POLE_BEST
    jp Dialog
.same:
    ld a,TXT_POLE_OK
    jp Dialog

; ---------------------------------------------------------------- the fortune box
; toss in 10 yen and get a slip of paper. most of them do something, and that lasts until
; you lose a bout. then your luck's run out, and that's one of the reasons not to lose.
LUCK_NONE        equ 0
LUCK_GOLD        equ 1              ; every coin counts double
LUCK_CHARM       equ 2              ; saves you once, when you'd lose your last rice ball
LUCK_FEET        equ 3              ; jump a bit higher
FORTUNE_PRICE    equ 10
FortuneBox:
    ld de,FORTUNE_PRICE
    call CanPay
    ld a,TXT_BOX_POOR
    jp c,Dialog
    ld a,TXT_BOX
    call AskYes
    ret z
    ld de,FORTUNE_PRICE
    call Pay
    call Random
    and 7
    ld e,a
    ld d,0
    ld hl,.effects
    add hl,de
    ld b,(hl)
    ld hl,Luck
    ld (hl),b
    add a,TXT_LUCK0
    jp Dialog
; what LUCK0 to LUCK7 in text/dialogue.txt do, in that order.
.effects:
    db LUCK_GOLD,LUCK_CHARM,LUCK_FEET,LUCK_GOLD,LUCK_CHARM,LUCK_FEET,LUCK_NONE,LUCK_NONE

; ---------------------------------------------------------------- daruma's wishes
; you make a wish with a daruma by painting in one of his eyes, and when it comes true he
; gets the other one. really, that's what they're for. ours moves into the yard once you've
; knocked over his tower, and he has eight wishes, one after the other.
;
; if you come back with several of them done, he does one per visit. he used to go through all
; of them in a row, and since he said the same thing every time, it looked like he was stuck.
; and he has to say which one it was, every time. you can do a wish before he's even told you
; about it, and then all you'd know is that something came true.
;
; each wish is a number somewhere in memory that has to be high enough. that's all there is
; to it, so adding one is a line here, and a WISH and a DONE in text/dialogue.txt.
WISHES           equ 8
DarumaWish:
    ld a,(Wish)
    cp WISHES
    ld a,TXT_WISH_END
    jp nc,Dialog
    call .true
    jr c,.tell
    ld a,(Wish)                     ; "I wished for this, and you did it"
    add a,TXT_DONE0
    call Dialog
    ld hl,Wish
    inc (hl)
    ld a,(hl)
    ld (TalkNumber),a
    ld a,TXT_WISH_OK
    call Dialog
    ld a,20
    call AddYen
    ld a,(Wish)                     ; and what's next? if that one's done too, it can wait until
    cp WISHES                       ; the next time you talk to him, but he lets you know
    ret nc
    call .true
    ld a,TXT_WISH_MORE
    jp nc,Dialog
.tell:
    ld a,(Wish)
    add a,TXT_WISH0
    jp Dialog
; has the wish he's on come true? carry = not yet.
.true:
    ld a,(Wish)                     ; 3 bytes per wish
    ld e,a
    add a,a
    add a,e
    ld e,a
    ld d,0
    ld hl,.wishes
    add hl,de
    ld e,(hl)
    inc hl
    ld d,(hl)
    inc hl
    ld a,(de)
    cp (hl)
    ret
; where to look, and how much it has to be.
.wishes:
    dw Slaps
    db 40
    dw BestCombo
    db 4
    dw BestBout
    db 5
    dw CleanRun
    db 1
    dw TabletCount
    db 4
    dw Coins+1                      ; the high byte, so 1 means 256 yen. he likes round numbers
    db 1
    dw BestBout
    db 10
    dw Cups
    db 1

; on his way out through a door: did he cross a whole level without getting hurt? d = the
; column he's in. a level is at least 90 columns from one end to the other, and nothing else
; is. hl stays the way it is.
CheckClean:
    ld a,(CleanSoFar)
    or a
    ret z
    ld a,(EntryCol)
    sub d
    jr nc,.far
    neg
.far:
    cp 90
    ret c
    push hl
    ld a,1
    ld (CleanRun),a
    ld a,20
    call AddYen
    ld a,TXT_CLEAN
    call Dialog
    pop hl
    ret

; ---------------------------------------------------------------- losing
; he lost, so half his money stays behind. it doesn't go away though. it lies there in a
; little bag, on the last safe spot he stood on, and if he makes it back he can have it. but
; there's only one bag. if he loses again before he gets there, the old one's gone.
;
; first we had it take a quarter for good, and that was worse in both ways: you didn't care,
; and it was still annoying.
DropPurse:
    ld hl,(Coins)
    ld d,h
    ld e,l
    srl d                           ; half of it
    rr e
    ld a,d
    or e
    ret z                           ; broke. then the old bag stays where it is, too
    ld (PurseCoins),de
    or a
    sbc hl,de
    ld (Coins),hl
    ld a,(Room)
    ld (PurseRoom),a
    ld hl,(SafeX)
    ld (PurseX),hl
    ld a,(SafeY)
    add a,8                         ; the bag's only half as tall as he is
    ld (PurseY),a
    ld hl,PurseTold                 ; explain it once, then never again
    ld a,(hl)
    or a
    ret nz
    inc (hl)
    ld a,TXT_PURSE
    jp Dialog

; put the bag back when he comes into its room. LoadRoom calls this.
PlacePurse:
    ld hl,(PurseCoins)
    ld a,h
    or l
    ret z
    ld a,(PurseRoom)
    ld hl,Room
    cp (hl)
    ret nz
    ld de,(PurseX)
    ld a,(PurseY)
    ld c,a
    ld a,ET_PURSE
    jp AddEntity

; the bag just sits there until he touches it. we don't go through AddCoins, because it
; would double the money if he's lucky, and then losing on purpose would be a business.
UpdatePurse:
    push ix
    pop iy
    ld bc,$0C10
    call PlayerNear
    ret nc
    ld a,(PlState)
    cp PS_DEAD
    ret z
    ld hl,(Coins)
    ld de,(PurseCoins)
    add hl,de
    ld de,999
    call CompareHlDe
    jr c,.fits
    ex de,hl
.fits:
    ld (Coins),hl
    ld hl,0
    ld (PurseCoins),hl
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld c,(ix+E_Y)
    ld a,SPR_YEN
    ld b,20
    call AddParticle
    ld a,2
    jp RemoveEntity

; lost three times in a row in the same room? then somebody slips him a lucky charm. we'd
; rather have people get through than have them give up.
Pity:
    ld hl,LossRoom
    ld a,(Room)
    cp (hl)
    ld (hl),a
    ld hl,LossRow
    jr z,.again
    ld (hl),0
.again:
    inc (hl)
    ld a,(hl)
    cp 3
    ret c
    ld (hl),0
    ld a,LUCK_CHARM
    ld (Luck),a
    ld a,TXT_PITY
    jp Dialog

; ---------------------------------------------------------------- credits
; one page for everybody who was in it: their picture, and a few words. they go by on their
; own. 2nd skips to the next one, ALPHA skips the rest.
;
; they run after the last boss, and after that whenever you talk to the pot.
;
; the bosses get to show off a bit. each one has an act, a list of steps that starts over when
; it's done (see .tower and so on at the end). everybody else just stands there.
CAST_PAGES       equ 13
CAST_FRAMES      equ 100
ShowCredits:
    xor a
    ld (ShowCount),a
.page:
    ld a,(ShowCount)
    add a,TXT_CAST0
    call LoadText
    ld a,CAST_FRAMES
    ld (ShowTimer),a
    call .who                       ; if it's one with an act, get him ready. if it isn't, this is
    ld a,(de)                       ; nonsense, but then nobody looks at it
    ld (ActY),a
    ld a,32
    ld (ActX),a
    dec de                          ; one step before the first one, with one frame left
    dec de
    dec de
    ld (ActPtr),de
    ld a,1
    ld (ActLeft),a
.frame:
    call ReadKeys
    ld a,(BackPage)                 ; an empty white screen
    ld h,a
    ld l,0
    ld d,a
    ld e,1
    ld bc,2047
    ld (hl),0
    ldir
    call .who
    ld b,e
    ld e,d
    bit 2,c                         ; kind 4 has an act
    jr nz,.act
    ld a,(FrameCount)               ; kind 1 has two pictures and goes back and forth
    rrca
    rrca
    rrca
    and c
    and 1
    add a,b
    ld hl,(CamX)                    ; DrawInRoom takes the camera off, so we put it on first
    ld d,0
    bit 1,c                         ; kind 2 is one of the big ones
    ld bc,40
    jr z,.small
    ld bc,32
    add hl,bc
    call DrawWide
    jr .words
.small:
    add hl,bc
    call DrawInRoom
    jr .words
; somebody with an act. is he done with this step? then it's on to the next.
.act:
    ld hl,ActLeft
    dec (hl)
    ld hl,(ActPtr)
    jr nz,.same
    ld de,4
    add hl,de
    ld a,(hl)
    or a
    jr nz,.step
    inc hl                          ; 0 frames means go there instead
    ld a,(hl)
    inc hl
    ld h,(hl)
    ld l,a
    ld a,(hl)
.step:
    ld (ActPtr),hl
    ld (ActLeft),a
.same:
    inc hl
    ld b,(hl)                       ; the picture
    inc hl
    ld a,(ActX)
    add a,(hl)
    ld (ActX),a
    inc hl
    ld a,(ActY)
    add a,(hl)
    ld (ActY),a
    ld e,a
    ld a,b
    push af
    call .wide
    pop af
    cp SPR_TOWER_HEAD               ; the tower gets a slab wherever there's room below his head
    jr nz,.words
    ld e,CAST_FLOOR-8
    call .slab
    ld e,CAST_FLOOR-16
    call .slab
.words:
    ld a,(BackPage)
    ld (TextPage),a
    ld hl,TextBuf
    ld e,41
.line:
    push hl                         ; how long is this line? then we can put it in the middle
    ld d,24
.count:
    ld a,(hl)
    inc hl
    dec d
    cp $FD
    jr c,.count
    inc d
    srl d
    pop hl
    call SetCursor
.letter:
    ld a,(hl)
    inc hl
    cp $FD
    jr nc,.ended
    call PutChar
    jr .letter
.ended:
    inc a                           ; $FF = that was the last line
    jr z,.show
    ld a,(TextY)
    add a,7
    ld e,a
    jr .line
.show:
    call Present
    ld a,(KeyPressed)
    bit K_CHARGE,a
    ret nz
    bit K_JUMP,a
    jr nz,.turn
    ld hl,ShowTimer
    dec (hl)
    jp nz,.frame
.turn:
    ld hl,ShowCount
    inc (hl)
    ld a,(hl)
    cp CAST_PAGES
    jp c,.page
    ret
; a slab at height e, but only if the head is above it.
.slab:
    ld a,(ActY)
    add a,19
    cp e
    ret nc
    ld a,SPR_TOWER_SLAB
; one of the big ones, picture a, at ActX and height e.
.wide:
    ld hl,(ActX)
    ld h,0
    ld bc,(CamX)
    add hl,bc
    ld d,0
    jp DrawWide
; look up who's on this page. there's 3 bytes for each: sprite (e), height on the screen (d) and
; what kind (c). for the ones with an act, de is where that is.
.who:
    ld a,(ShowCount)
    ld e,a
    add a,a
    add a,e
    ld e,a
    ld d,0
    ld hl,.cast
    add hl,de
    ld e,(hl)
    inc hl
    ld d,(hl)
    inc hl
    ld c,(hl)
    ret
; in the order of CAST0, CAST1... in text/dialogue.txt.
.cast:
    db SPR_P_WIN,18,0
    db SPR_ONIGIRI1,18,1
    db SPR_SHAKER1,18,1
    db SPR_ZABUTON1,18,1
    dw .tower
    db 4
    dw .duck
    db 4
    dw .crab
    db 4
    dw .baby
    db 4
    db SPR_CAT,18,0
    db SPR_OKAMI,18,0
    db SPR_MASTER,18,0
    db SPR_POT,12,2
    db SPR_P_WIN,18,0
; the acts. first how high he starts, then the steps: how many frames, which picture, and how far
; he goes in each frame, sideways and down. 0 frames and an address means go on from there.
CAST_FLOOR       equ 38             ; this is where they all stand, right above the text
; hops, and a slab slides in under him. twice. then it all falls down again.
.tower:
    db CAST_FLOOR-20
.tower1:
    db 14,SPR_TOWER_HEAD,0,0
    db 4,SPR_TOWER_HEAD,0,-3
    db 2,SPR_TOWER_HEAD,0,2
    db 12,SPR_TOWER_HEAD,0,0
    db 4,SPR_TOWER_HEAD,0,-2
    db 22,SPR_TOWER_HEAD,0,0
    db 4,SPR_TOWER_HEAD,0,4
    db 0
    dw .tower1
; jumps, lands on his face, and has something to say.
.duck:
    db CAST_FLOOR-24
.duck1:
    db 12,SPR_BIGDUCK,0,0
    db 4,SPR_BIGDUCK,0,-3
    db 3,SPR_BIGDUCK,0,0
    db 4,SPR_BIGDUCK,0,3
    db 8,SPR_BIGDUCK_SQUASH,0,0
    db 8,SPR_BIGDUCK,0,0
    db 16,SPR_BIGDUCK_OPEN,0,0
    db 0
    dw .duck1
; left, right, and snap.
.crab:
    db CAST_FLOOR-24
.crab1:
    db 16,SPR_CRAB,1,0
    db 8,SPR_CRAB_UP,0,0
    db 32,SPR_CRAB,-1,0
    db 8,SPR_CRAB_UP,0,0
    db 16,SPR_CRAB,1,0
    db 0
    dw .crab1
; sits there for a moment, and then he doesn't want to anymore.
.baby:
    db CAST_FLOOR-32
    db 20,SPR_BABY,0,0
.baby1:
    db 3,SPR_BABY_CRY,1,-2
    db 3,SPR_BABY_CRY,1,2
    db 3,SPR_BABY_CRY,-1,-2
    db 3,SPR_BABY_CRY,-1,2
    db 0
    dw .baby1
