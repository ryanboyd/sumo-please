; ============================================================================
; bosses.asm - the four big ones
;
; every boss is a little puzzle: most of the time you can't hurt them, and you have to
; figure out when you can.
;   daruma tower   charge the slabs out from under it, like the toy. then go for the head
;   big duck       throw salt in his beak when it's open, then hit him while he's flat
;   chef kani      he sees a jump coming, so hop again in the air and land on his hat
;   the baby       while he's crying or dizzy, charge him and don't let go of the button
;
; from the second one on you need the move that the one before taught you. so whatever you've
; just learned, the next world makes you practice it, and then somebody big checks if you did.
;
; each one has a routine that gets called every frame, like any other entity. it looks at
; E_STATE to see what the boss is doing, does a bit of it, and then checks if the hero's
; touching him. what a touch means is in a little table at the end of each boss, one entry
; for each answer BossContact can give. if you want to change the rules of a fight, that's
; where to look.
;
; they get harder by getting hurt: a lot of the timers are calculated from how much energy
; is left.
; ============================================================================
; this state means "lost, on his way out" for all of them.
BS_BEATEN        equ 9
FLOOR_Y          equ 56             ; every arena has its floor at the same height

; ---------------------------------------------------------------- shared parts
; call this at the start of every boss routine. the first time, it sets his energy (a),
; shows the bar and has him say his piece (b = which dialogue). after that it does
; nothing.
BossMeet:
    bit EF_MET,(ix+E_FLAGS)
    ret nz
    set EF_MET,(ix+E_FLAGS)
    ld (ix+E_HP),a
    ld (BossHp),a
    ld a,b
    push ix
    call Dialog
    pop ix
    xor a
    ret

; what's the hero doing to this boss right now? b = how far across counts as touching, c =
; how far down.
;
;   a = 0   nothing, they're not touching (or the boss is still blinking from the last hit)
;   a = 1   just bumping into him
;   a = 2   charging him
;   a = 3   coming down on him from above
; the numbers go straight into a jump table, which is why they're numbers.
BossContact:
    ld a,(PlState)
    cp PS_DEAD
    jr z,.none
    ld a,(ix+E_FLASH)
    or a
    jr nz,.none
    ld l,(ix+E_X)                   ; distance between the two middles
    ld h,(ix+E_XH)
    ld de,8                         ; a boss is 32 wide and his x is the left one, so + 16 is
    add hl,de                       ; his middle. the hero's middle is + 8. the difference is 8
    ld de,(PlX)
    or a
    sbc hl,de
    jr nc,.right
    call NegHL
.right:
    ld a,h
    or a
    jr nz,.none
    ld a,l
    cp b
    jr nc,.none
    ld a,(PlY)
    add a,14                        ; his feet, more or less
    sub (ix+E_Y)
    cp c
    jr nc,.none
    ld b,a                          ; how deep his feet are
    ld a,(PlState)
    cp PS_CHARGE                    ; charging always counts as charging, even in the air
    ld a,2
    ret z
    ld a,(PlState)
    cp PS_FLOP
    ld a,3
    ret z
    ld a,(PlFlags)
    bit EF_GROUND,a
    jr nz,.plain
    ld a,(PlVy+1)
    rla
    jr c,.plain
    ld a,b
    cp 12                           ; falling, and only his feet are in there: on top
    ld a,3
    ret c
.plain:
    ld a,1
    ret
.none:
    xor a
    ret

; got him! everything that makes a hit feel good is in here: the world stops for 7 frames,
; the screen shakes, there's a star, and the hero gets thrown back so he can't just stand
; there and keep hitting.
;
; if that was the last of his energy he goes into BS_BEATEN and leaves the ring in a nice
; big arc.
BossStruck:
    ld (ix+E_FLASH),24
    ld a,7
    ld (HitStop),a
    ld a,12
    ld (ShakeTimer),a
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld hl,8
    add hl,de
    ex de,hl
    ld c,(ix+E_Y)
    ld a,SPR_STAR
    ld b,14
    call AddParticle
    ld hl,BOUNCE_LOW
    call Launch
    ld hl,-$0200
    ld a,(PlDir)
    call NegIf
    ld (PlVx),hl
    ld a,15                         ; we can't get hurt for half a second either. it's only fair
    ld (PlInvuln),a
    dec (ix+E_HP)
    ld a,(ix+E_HP)
    ld (BossHp),a
    ret nz
    ld (ix+E_STATE),BS_BEATEN       ; out of energy: off he goes
    ld (ix+E_TIMER),60
    ld hl,$0180
    ld a,(PlDir)
    call NegIf
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    ld (ix+E_VY),$80
    ld (ix+E_VY+1),-5 & 255
    ret

; bounces off the top and nothing happens. that's how the game tells you "not now".
BounceOff:
    ld hl,BOUNCE_LOW
    jp Launch

; keep the boss between the ropes. carry = he's touching them (the baby wants to know).
BossClamp:
    ld l,(ix+E_X)
    ld h,(ix+E_XH)
    ld de,8
    bit 7,h
    jr nz,.set
    call CompareHlDe
    jr c,.set
    ld a,(RoomWidth)
    sub 5
    ld e,a
    ld d,0
    ex de,hl
    add hl,hl
    add hl,hl
    add hl,hl
    ex de,hl
    call CompareHlDe
    ccf
    ret nc
.set:
    ld (ix+E_X),e
    ld (ix+E_XH),d
    scf
    ret

; jump at the hero: hl = speed up, de = speed across. he picks the direction when he takes
; off and doesn't change it, so you can run out from under him.
BossLeap:
    ld (ix+E_VY),l
    ld (ix+E_VY+1),h
    push de
    push ix
    pop iy
    ld hl,(PlX)                     ; compare middles
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    or a
    sbc hl,de
    ld de,8
    sbc hl,de
    ld a,h
    rlca
    and 1
    ld (ix+E_DIR),a
    pop de
    jp SetWalk

; a boss in the air, for one frame. a = how tall he is. carry = he just landed, and then
; the screen shakes, because they're all very large.
BossFly:
    push af
    call Gravity
    call MoveX
    call BossClamp
    call MoveY
    pop af
    ld b,a
    bit 7,(ix+E_VY+1)
    jr nz,.air
    ld a,FLOOR_Y
    sub b
    ld b,a
    ld a,(ix+E_Y)
    or a
    jp m,.air
    cp b
    jr c,.air
    ld (ix+E_Y),b
    ld (ix+E_YF),0
    ld a,8
    ld (ShakeTimer),a
    scf
    ret
.air:
    or a
    ret

; send a shockwave along the floor, one to each side.
TwoWaves:
    ld hl,$0200
    call .one
    ld hl,-$0200
.one:
    push hl
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld hl,8
    add hl,de
    ex de,hl
    ld c,FLOOR_Y-8
    ld a,ET_WAVE
    call AddEntity
    pop hl
    ret c
    ld (iy+E_VX),l
    ld (iy+E_VX+1),h
    ret

; he lost, and he's flying out of the ring. once the timer's up, we continue with BossWon.
; a = which world.
BossBeaten:
    push af
    call Gravity
    call MoveX
    ld a,(ix+E_Y)
    or a
    jp m,.fly
    cp 80
    jr nc,.gone
.fly:
    call MoveY
.gone:
    pop af
    dec (ix+E_TIMER)
    ret nz
; fall through

; the bout is over. strike a pose, announce the winning technique, learn a new move, get
; 25 yen and a full belly, go home.
;
; you can fight a boss again if you like, but then there's no new move, just the coins.
BossWon:
    ld b,a
    ld a,(Room)                     ; in the ring it's just another bout. RingTick notices that
    cp ROOM_RING                    ; he's gone and does the rest
    ld a,b
    jr nz,.real
    ld (ix+E_TYPE),0
    ret
.real:
    cp 4                            ; the baby stays, fast asleep
    jr z,.stays
    ld (ix+E_TYPE),0
.stays:
    push af
    ld a,SPR_P_WIN
    ld (Player+E_SPR),a
    pop af
    push af
    add a,TXT_WIN1-1
    call Dialog
    pop af
    ld hl,Progress
    cp (hl)                         ; did we beat him before?
    jr z,.known
    jr c,.known
    ld (hl),a
    push af
    add a,TXT_LEARN1-1
    call Dialog
    pop af
    cp 4                            ; that was the last one. roll the credits
    call z,ShowCredits
.known:
    ld hl,Wins
    call Tally
    ld a,25
    call AddYen
    ld a,(MaxHp)
    ld (PlHp),a
    jp GoHome

; ---------------------------------------------------------------- 1: the tower
; five hits: three slabs and then two on the head.
TOWER_HP         equ 5
; world 1, the daruma tower. it's a real toy, daruma-otoshi: a stack of wooden slabs with
; a head on top, and you knock the slabs out from the side with a hammer. ours has a
; wrestler.
;
; it hops after you. every charge knocks out the bottom slab, the rest drops down, and it
; hops more often the shorter it gets. once the slabs are gone the head's fair game, from
; the side or from above. when it has fewer than 4 hits left, every landing makes waves as
; well.
UpdateTower:
    bit EF_MET,(ix+E_FLAGS)
    jr nz,.met
    ld (ix+E_Y),FLOOR_Y-44          ; standing properly while it's giving its speech
.met:
    ld a,TOWER_HP
    ld b,TXT_BOSS1
    call BossMeet
    ld a,(ix+E_STATE)
    cp BS_BEATEN
    ld a,1
    jp z,BossBeaten
    ld a,(ix+E_STATE)
    or a
    jr nz,.air
    call TowerHeight
    neg
    add a,FLOOR_Y
    ld (ix+E_Y),a
    ld a,(ix+E_HP)                  ; time between hops: 8 frames for each hit it has left, + 16
    add a,a
    add a,a
    add a,a
    add a,16                        ; but always time for one charge
    ld b,a
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp b
    jr c,.touch
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),1
    ld hl,-$0400                    ; hop!
    ld de,$0100
    call BossLeap
    jr .touch
.air:
    call TowerHeight
    call BossFly
    jr nc,.touch
    ld (ix+E_STATE),0
    ld a,(ix+E_HP)
    cp 4
    call c,TwoWaves                 ; waves when it lands, but not at the beginning
.touch:
    call TowerHeight
    add a,12
    ld c,a
    ld b,21
    call BossContact
    ld hl,.table
    jp JumpTable
.table:
    dw UpdateNothing,HurtPlayer,.charged,.ontop
; charged from the side. with slabs left, the bottom one shoots out (it's only for show,
; it can't hurt anybody) and the rest of the tower falls down into the gap.
.charged:
    ld a,(ix+E_HP)
    cp 3
    jr c,BossStruck2
    ld e,(ix+E_X)                   ; out goes the bottom slab
    ld d,(ix+E_XH)
    ld c,FLOOR_Y-8
    ld a,ET_SLAB
    call AddEntity
    jr c,.noslab
    ld hl,$0500
    ld a,(PlDir)
    call NegIf
    ld (iy+E_VX),l
    ld (iy+E_VX+1),h
    ld (iy+E_VY+1),-2 & 255
.noslab:
    ld (ix+E_STATE),1               ; the rest drops down
    ld (ix+E_VX),0
    ld (ix+E_VX+1),0
    ld (ix+E_VY),0
    ld (ix+E_VY+1),0
    jp BossStruck
; from above only counts when there's nothing but head left.
.ontop:
    ld a,(ix+E_HP)                  ; the head only counts once it is bare
    cp 3
    jp nc,BounceOff
; only here because BossStruck is too far away for a `jr`.
BossStruck2:
    jp BossStruck

; how tall is it? 20 for the head and 8 for every slab. the first 2 of its energy are the
; head.
TowerHeight:
    ld a,(ix+E_HP)
    sub 2
    jr nc,.ok
    xor a
.ok:
    add a,a
    add a,a
    add a,a
    add a,20
    ret

; the only one that isn't just one picture: a head, and below it however many slabs there
; are.
DrawTower:
    ld a,SPR_TOWER_HEAD
    call .part
    ld a,(ix+E_HP)
    sub 2
    ret z
    ret c
    ld b,a
    ld c,20
.slab:
    push bc
    ld a,(ix+E_Y)
    add a,c
    ld e,a
    ld a,SPR_TOWER_SLAB
    call .at
    pop bc
    ld a,c
    add a,8
    ld c,a
    djnz .slab
    ret
.part:
    ld e,(ix+E_Y)
.at:
    ld l,(ix+E_X)
    ld h,(ix+E_XH)
    ld d,0
    jp DrawWide

; a slab that got knocked out. slides away and falls off the bottom.
UpdateSlab:
    call Gravity
    call MoveX
    call MoveY
    ld a,(ix+E_Y)
    cp 64
    ret c
    jp PopEntity

; ---------------------------------------------------------------- 2: the duck
; world 2, his squeakiness. bounces three times, then sits there with his beak open and blows
; three bubbles at you, and then it starts again. he can do that all day. he used to get tired
; by himself, but then you only had to wait.
;
; what stops him is salt, right in the beak (SaltTheDuck). if it's shut, salt makes him open it.
; if it's open, that lets the air out, and he lies there flat for a while, and that's when you
; can hit him. while he's flat you can touch him without getting hurt, so you don't have to be
; careful, just quick.
;
; E_A counts the bounces.
UpdateBigDuck:
    ld a,3                          ; only three, since you get one hit per round
    ld b,TXT_BOSS2
    call BossMeet
    ld a,(ix+E_STATE)
    cp BS_BEATEN
    ld a,2
    jp z,BossBeaten
    ld hl,.touch
    push hl
    ld a,(ix+E_STATE)
    ld hl,.states
    jp JumpTable
.states:
    dw .sit,.fly,.flat,.spit
; sitting. catches his breath for a moment, then jumps again, or opens his beak if that was
; the third.
.sit:
    ld (ix+E_Y),FLOOR_Y-24
    ld (ix+E_SPR),SPR_BIGDUCK
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 18
    ret c
    ld (ix+E_TIMER),0
    ld a,(ix+E_A)
    cp 3
    jr nc,.open
    inc (ix+E_A)
    ld (ix+E_STATE),1
    ld hl,-$04C0
    ld de,$0160
    jp BossLeap
.open:
    ld (ix+E_A),0
    ld (ix+E_STATE),3
    jp FaceHero
; in the air, until he comes down.
.fly:
    ld a,24
    call BossFly
    ret nc
    ld (ix+E_STATE),0
    ret
; flat. two and a half seconds.
.flat:
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 75
    ret c
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),0
    ret
; three bubbles, at frame 16, 36 and 56. the beak stays open the whole time.
.spit:
    ld (ix+E_SPR),SPR_BIGDUCK_OPEN
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 16
    jr z,.bubble
    cp 36
    jr z,.bubble
    cp 56
    jr z,.bubble
    cp 90                           ; and a bit longer after the last one, for slow throwers
    ret c
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),0
    ret
.bubble:
    ld hl,$0140
    ld de,0
    ld a,ET_BUBBLE
    jp ThrowShot
; he counts as 17 pixels to each side here. it used to be 20, but that made him the
; hardest of the four by far, and he's only the second one.
.touch:
    ld a,(ix+E_STATE)
    cp 2
    jr z,.soft
    ld bc,$1120
    call BossContact
    ld hl,.table
    jp JumpTable
.table:
    dw UpdateNothing,HurtPlayer,Bonk,BounceOff
.soft:
    ld bc,$1822                     ; flat out: anything goes, and touching is safe
    call BossContact
    cp 2
    ret c
    ld (ix+E_STATE),0
    ld (ix+E_TIMER),0
    jp BossStruck

; our salt (ix) is in the air. did it hit the duck (iy)? if his beak's open it goes right in, and
; the air goes out of him.
;
; if it's shut it bounces off, but he doesn't let you get away with that. he skips the rest of
; his jumps and opens it to blow bubbles at you, and that's your chance. so every handful that
; hits him does something. it used to fly right through him, and since his beak's shut most of
; the time, people threw a ton of it and thought it didn't work.
;
; he gets at least one jump in every round though, and while he's still blinking from the last
; hit nothing works. or you could keep throwing and he'd never get up again.
SaltTheDuck:
    ld a,(ix+E_X)                   ; his arena's small, the low bytes are enough
    sub (iy+E_X)
    add a,9                         ; from 9 to the left of him to 25 to the right. he's 32 wide
    cp 34                           ; and the salt 16
    ret nc
    ld a,(ix+E_Y)                   ; over his head doesn't count, and neither does under his feet
    sub (iy+E_Y)                    ; when he's in the air. from -12 to 23
    add a,12
    cp 36
    ret nc
    ld a,(iy+E_FLASH)
    or a
    jp nz,PopEntity
    ld a,(iy+E_STATE)
    cp 3
    jr z,.open
    cp 2                            ; flat already, or beaten
    ret nc
    ld a,(iy+E_A)                   ; how often has he jumped?
    or a
    jp z,PopEntity
    ld (iy+E_A),3                   ; that's all his jumps, so next he opens his beak...
    ld a,(iy+E_STATE)
    or a
    jr nz,.clonk
    ld (iy+E_TIMER),17              ; ...and if he's sitting there he does it now
.clonk:
    ld a,4
    ld (ShakeTimer),a
    jp PopEntity
.open:
    ld a,(iy+E_TIMER)               ; it takes him a moment to get it open. without this the next
    cp 8                            ; handful went in before you even saw it
    jp c,PopEntity
    ld (iy+E_STATE),2
    ld (iy+E_TIMER),0
    ld (iy+E_SPR),SPR_BIGDUCK_SQUASH
    ld a,10
    ld (ShakeTimer),a
    jp PopEntity

; ---------------------------------------------------------------- 3: the crab
; world 3, chef kani. runs from side to side like crabs do, then stops, puts his claws up
; and throws hot things all over the kitchen.
;
; from the side the claws are always in the way. from above there's his hat, but he's watching
; you, and he has an answer to a jump. he doesn't have one to a second jump in the air. so hop
; on your way, and come down on his hat while he's running. that makes him dizzy, and then you
; get another hit for free if you hurry, from wherever you like.
;
; if he shakes you off, you're in the air and still have your hop. use it and you'll land on
; him again, and this time it counts. we hope that's how people find out.
UpdateCrab:
    ld a,6
    ld b,TXT_BOSS3
    call BossMeet
    ld a,(ix+E_STATE)
    cp BS_BEATEN
    ld a,3
    jp z,BossBeaten
    ld (ix+E_Y),FLOOR_Y-24
    ld hl,.touch
    push hl
    ld a,(ix+E_STATE)
    ld hl,.states
    jp JumpTable
.states:
    dw .scuttle,.throw,.dizzy
; running. turns around at the ropes. below 4 energy he gets a lot faster.
.scuttle:
    ld (ix+E_SPR),SPR_CRAB
    ld a,(ix+E_HP)                  ; the angrier the faster
    cp 4
    ld de,$0120
    jr nc,.slow
    ld de,$01D0
.slow:
    call SetWalk
    call MoveX
    call BossClamp
    jr nc,.noturn
    ld a,(ix+E_DIR)
    xor 1
    ld (ix+E_DIR),a
.noturn:
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 70
    ret c
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),1
    ret
; throwing. something comes flying every 16 frames, with a random direction, so just keep
; an eye on it.
.throw:
    ld (ix+E_SPR),SPR_CRAB_UP
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 60
    jr nc,.down
    and 15
    cp 12
    ret nz
    call Random
    and $7F
    ld l,a
    ld h,0
    add hl,hl
    add hl,hl                       ; up to 2 pixels a frame either way
    ld de,-$0100
    add hl,de
    ex de,hl
    push de
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld hl,8
    add hl,de
    ex de,hl
    ld c,FLOOR_Y-32
    ld a,ET_SHOT
    call AddEntity
    pop hl
    ret c
    ld (iy+E_VX),l
    ld (iy+E_VX+1),h
    ld (iy+E_VY+1),-4 & 255
    ret
.down:
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),0
    ret
; seeing stars, a bit more than a second.
.dizzy:
    ld (ix+E_SPR),SPR_CRAB_DIZZY
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 36
    jr nc,.down
    ret
; one table for each of his three states.
.touch:
    ld a,(ix+E_STATE)
    cp BS_BEATEN
    ret z
    ld bc,$1422
    call BossContact
    ld c,a
    ld a,(ix+E_STATE)
    ld hl,.down_table
    or a
    jr z,.go
    ld hl,.up_table
    dec a
    jr z,.go
    ld hl,.dizzy_table
.go:
    ld a,c
    jp JumpTable
.down_table:
    dw UpdateNothing,HurtPlayer,Bonk,.ontop
.up_table:
    dw UpdateNothing,HurtPlayer,Bonk,HurtPlayer
.dizzy_table:
    dw UpdateNothing,UpdateNothing,.hit,.hit
; on his hat. did he hop in the air on the way? he gets one each time he lands, or 200 with the
; golden belt, so if it's neither of those he's used one.
.ontop:
    ld a,(PlAirJump)
    cp 1
    jp z,BounceOff
    cp 200
    jp z,BounceOff
    ld (ix+E_STATE),2
    ld (ix+E_TIMER),0
    jp BossStruck
; the free one. after that he's had enough and starts throwing things.
.hit:
    ld (ix+E_STATE),1
    ld (ix+E_TIMER),0
    jp BossStruck

; ---------------------------------------------------------------- 4: the baby
; world 4, the baby. he took the pot because he was hungry, and he hasn't had his nap. he
; has three things he does, one after the other, and sits still for a moment in between:
;   rushes at you, hits the ropes and is dizzy for a while
;   cries. it rains tears, but he's not paying attention
;   jumps. there are waves when he lands, and you can't do anything but dodge
; in the first two you can get him, but he's really heavy. a normal charge does nothing. you
; have to keep the button down and push him until the hot sauce runs out. it's called oshidashi
; and it's how a lot of real bouts end.
;
; E_A remembers which one's next.
UpdateBaby:
    ld a,6
    ld b,TXT_BOSS4
    call BossMeet
    ld a,(ix+E_STATE)
    cp BS_BEATEN
    jp z,.asleep
    ld hl,.touch
    push hl
    ld a,(ix+E_STATE)
    ld hl,.states
    jp JumpTable
.states:
    dw .sit,.cry,.rush,.dizzy,.fly
; sitting. the less energy he has the less he waits.
.sit:
    ld (ix+E_Y),FLOOR_Y-32
    ld (ix+E_SPR),SPR_BABY
    ld a,(ix+E_HP)                  ; less patience as it goes on
    add a,a
    add a,a
    add a,16
    ld b,a
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp b
    ret c
    ld (ix+E_TIMER),0
    ld a,(ix+E_A)                   ; rush, cry, jump, and again
    inc a
    cp 3
    jr c,.pick
    xor a
.pick:
    ld (ix+E_A),a
    or a
    jr z,.startjump
    dec a
    jr z,.startrush
    ld (ix+E_STATE),1
    ret
.startjump:
    ld (ix+E_STATE),4
    ld hl,-$0480
    ld de,$0140
    jp BossLeap
.startrush:
    ld (ix+E_STATE),2
    ld hl,0
    ld de,$0300
    jp BossLeap                     ; only for the direction and speed
; crying: for 3 seconds, a tear comes down every 8 frames, somewhere on the screen.
.cry:
    ld (ix+E_SPR),SPR_BABY_CRY
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 90
    jr nc,.calm
    and 7
    ret nz
    call Random                     ; it is raining tears
    and 127
    cp 96
    jr c,.inside
    sub 48
.inside:
    ld e,a
    ld d,0
    ld hl,(CamX)
    add hl,de
    ex de,hl
    ld c,0
    ld a,ET_TEAR
    jp AddEntity
.calm:
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),0
    ret
; he wiggles for 14 frames first, so you know what's coming.
.rush:
    ld a,(ix+E_TIMER)               ; wiggles before he goes
    inc (ix+E_TIMER)
    cp 14
    jr nc,.run
    and 2
    dec a
    add a,FLOOR_Y-33
    ld (ix+E_Y),a
    ret
.run:
    ld (ix+E_Y),FLOOR_Y-32
    call MoveX
    call BossClamp
    ret nc
    ld a,12                         ; straight into the ropes
    ld (ShakeTimer),a
    ld (ix+E_TIMER),0
    ld (ix+E_STATE),3
    ld (ix+E_SPR),SPR_BABY_DIZZY
    ret
; ran into the ropes. two and a half seconds, because pushing him takes nearly one.
.dizzy:
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 75
    jp nc,.calm
    ret
; in the air. waves when he lands.
.fly:
    ld a,32
    call BossFly
    ret nc
    ld (ix+E_STATE),0
    ld (ix+E_TIMER),0
    jp TwoWaves
; again, one table for each way he can feel about it.
.touch:
    ld bc,$152A
    call BossContact
    ld c,a
    ld a,(ix+E_STATE)
    ld hl,.dizzy_table
    cp 3
    jr z,.go
    ld hl,.cry_table
    cp 1
    jr z,.go
    ld hl,.angry_table
.go:
    ld a,c
    jp JumpTable
.angry_table:
    dw UpdateNothing,HurtPlayer,Bonk,BounceOff
.cry_table:
    dw UpdateNothing,HurtPlayer,.push,BounceOff
.dizzy_table:
    dw UpdateNothing,UpdateNothing,.push,BounceOff
; pushing. he moves, but only a little, and the hero gets held back so that he doesn't run right
; through him. once the charge is nearly used up, that's a hit. a hot one starts at 24, so if
; you let go early it stops at 11 and never gets there.
.push:
    ld hl,$0180
    ld a,(PlDir)
    call NegIf
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    call MoveX
    call BossClamp
    ld hl,3                         ; he did 4.5 this frame. take 3 back
    ld a,(PlDir)
    xor 1
    call NegIf
    ld de,(PlX)
    add hl,de
    ld (PlX),hl
    ld a,3
    ld (ShakeTimer),a
    ld a,25                         ; if you do let go you're standing right in front of him, so
    ld (PlInvuln),a                 ; here's a moment to get away
    ld a,(PlTimer)
    cp 4
    ret nc
    ld (ix+E_STATE),0
    ld (ix+E_TIMER),0
    jp BossStruck
; he doesn't fly out of the ring like the others. he's a baby. he sits down and goes to
; sleep, and we share the pot with him.
.asleep:
    ld (ix+E_SPR),SPR_BABY
    ld (ix+E_Y),FLOOR_Y-32
    dec (ix+E_TIMER)
    ret nz
    ld a,4
    jp BossWon

; not a boss at all. it's the pot, back home in the stable, but only once we've won it
; back. until then it quietly removes itself as soon as the room loads.
UpdatePot:
    ld (ix+E_A),5                   ; 5 = "friend number 5", so up means looking in the pot
    ld a,(Progress)
    cp 4
    ret nc
    ld a,2                          ; not won back yet
    jp RemoveEntity
