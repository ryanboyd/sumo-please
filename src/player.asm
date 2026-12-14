; ============================================================================
; player.asm - our hero
;
; he's always in exactly one state (PlState), and each state is a routine in this file. a
; frame goes like this: count down some timers, then run the routine for the state he's
; in. that routine decides on his speed and then calls PlayerMove (physics.asm), which
; does the moving and the bumping into things.
;
; all the speeds and times are in constants.asm, under "tuning".
; ============================================================================

; the timers first, then off to the right state.
;
; the jump timer is worth a word. if you press jump a moment before landing, most people
; would swear they pressed it on time. so we remember the press for a few frames
; (PlJumpBuf), and use it as soon as he touches the ground. there's a matching one for
; jumping a moment too late, after he's already walked off the edge (PlCoyote, named after
; the one who never looks down). between the two of them the controls feel fair, and
; nobody ever notices we're helping.
UpdatePlayer:
    ld ix,Player
    ld hl,PlInvuln
    call CountDown
    ld hl,PlCooldown
    call CountDown
    ld hl,PlJumpBuf
    call CountDown
    ld hl,PlCoyote
    call CountDown
    ld a,(KeyPressed)
    bit K_JUMP,a
    jr z,.nojump
    ld a,BUFFER_FRAMES              ; remember a press made just before landing
    ld (PlJumpBuf),a
.nojump:
    ld a,(PlState)
    ld hl,.states
    jp JumpTable
; same order as PS_NORMAL, PS_CHARGE... a bonk is just getting hurt without the hurting.
.states:
    dw StateNormal,StateCharge,StateFlop,StateSquash,StateHurt,StateHurt,StateDead

; a = which one, hl = a list of addresses. jumps to that one. we use it everywhere for "do
; something different depending on the state".
JumpTable:
    add a,a
    ld e,a
    ld d,0
    add hl,de
    ld a,(hl)
    inc hl
    ld h,(hl)
    ld l,a
    jp (hl)

; count (hl) down by one, but stop at 0.
CountDown:
    ld a,(hl)
    or a
    ret z
    dec (hl)
    ret

; ---------------------------------------------------------------- normal
; walking around, standing, jumping, falling. nearly everything starts from here.
StateNormal:
    call TryInteract                ; doors and people first
    ld a,(PlFlags)
    bit EF_GROUND,a                 ; in the air, down means belly flop
    jr nz,.grounded
    ld a,(KeyPressed)
    bit K_DOWN,a
    jp nz,StartFlop
.grounded:
    ld a,(KeyPressed)
    bit K_CHARGE,a
    jr z,.nocharge
    call TryCharge                  ; carry = yes, he's off, and we're done here
    ret c
.nocharge:
    ld a,(KeyPressed)
    bit K_SALT,a
    call nz,ThrowSalt               ; this does nothing until he's learned how
    ld ix,Player
    call Steer                      ; left and right
    call TryJump                    ; up
    call Fall                       ; and down
    call PlayerMove
    jp ChooseSprite                 ; and what does all that look like?

; left and right.
;
; we work with speeds and pushes here, so he has some weight to him: he takes a few frames
; to get going and slides a bit when he stops. to save ourselves from writing everything
; twice, we flip his speed around when he's going left (NegIf), do the math as if he's
; always going right, and flip it back at the end.
Steer:
    ld hl,(PlVx)
    ld a,(KeyHeld)
    and (1<<K_LEFT)|(1<<K_RIGHT)
    jr z,.coast                     ; neither
    cp (1<<K_LEFT)|(1<<K_RIGHT)     ; both? that's the same as neither
    jr z,.coast
    and 1<<K_LEFT                   ; a = 1 for left, 0 for right
    ld (PlDir),a
    call NegIf                      ; work as if always heading right
    ld de,TURN_ACC                  ; speed below 0 means he's still going the other way, so
    bit 7,h
    jr nz,.grip                     ; turning round gets a stronger push
    ld de,WALK_MAX+1
    call CompareHlDe
    jr nc,.fade                     ; faster than walking? that's from a charge. let it fade,
    ld de,WALK_ACC                  ; don't just cut it off
; on wet floor everything gets the weak push, turning included. that's what makes world 2
; world 2.
.grip:
    call OnSlick
    jr z,.speed
    ld de,SLICK_ACC
.speed:
    add hl,de
    bit 7,h                         ; still going the other way, so there's no limit to check
    jr nz,.done
    ld de,WALK_MAX                  ; don't go over the top speed
    call CompareHlDe
    jr c,.done
    ex de,hl
    jr .done
.fade:
    call SlowDown
.done:
    ld a,(PlDir)
    call NegIf
    ld (PlVx),hl
    ret
; no buttons: slow down until he stops.
.coast:
    ld a,h
    or l
    ret z
    ld a,h
    and $80                         ; which way is he sliding? remember that, make it positive
    push af
    call NegIf
    call SlowDown
    pop af
    call NegIf
    ld (PlVx),hl
    ret

; take some speed off hl (which is 0 or more), and stop at 0. how much depends on what
; he's standing on: lots on dry ground, less in the air, hardly any on wet floor.
SlowDown:
    ld de,AIR_DRAG
    ld a,(PlFlags)
    bit EF_GROUND,a
    jr z,.sub
    ld de,SLICK_DRAG
    call OnSlick
    jr nz,.sub
    ld de,GROUND_DRAG
.sub:
    or a
    sbc hl,de
    ret nc
    ld hl,0
    ret

; is hl smaller than de? carry = yes. keeps both of them, which the z80's own way doesn't.
CompareHlDe:
    push hl
    or a
    sbc hl,de
    pop hl
    ret

; hl = -hl, but only if a isn't 0. all our "if he's facing left" goes through this one.
NegIf:
    or a
    ret z
; hl = -hl, no questions asked.
NegHL:
    xor a
    sub l
    ld l,a
    sbc a,a
    sub h
    ld h,a
    ret

; is he standing on something slippery? nz = yes. in the air the answer's always no.
OnSlick:
    ld a,(PlFlags)
    bit EF_GROUND,a
    ret z
    push hl
    ld a,(PlFloor)
    ld l,a
    ld h,TileAttr>>8
    bit B_SLICK,(hl)
    pop hl
    ret

; jump, if somebody pressed it lately and he's able to.
TryJump:
    ld a,(PlJumpBuf)                ; did anybody press jump in the last few frames?
    or a
    ret z
    ld a,(PlCoyote)                 ; is he on the ground, or was he a moment ago?
    or a
    jr nz,.ground
    ld a,(KeyPressed)               ; no. then it's a double jump, and that one needs a fresh
    bit K_JUMP,a                    ; press, otherwise he'd use it up by accident
    ret z
    ld a,(Progress)
    cp 2                            ; the duck teaches him this one
    ret c
    ld hl,PlAirJump
    ld a,(hl)
    or a
    ret z
    ld a,(PlY)                      ; way above the screen already? that's high enough. his y is one
    or a                            ; byte, so with the golden belt he'd go up and up until it wraps
    jp p,.hop                       ; around, and then he's suddenly below the floor
    add a,60
    ret m
.hop:
    dec (hl)                        ; only one of these until he lands
    call PlayerDust
    ld hl,JUMP_SPEED+$60            ; a bit weaker than the real thing
    jr .go
.ground:
    ld a,(KeyHeld)                  ; down + jump on a thin platform: let him drop through
    bit K_DOWN,a
    jr z,.jump
    ld a,(PlFloor)
    ld l,a
    ld h,TileAttr>>8
    bit B_ONEWAY,(hl)
    jr z,.jump
    ld hl,PlY
    inc (hl)                        ; three pixels down, and the platform's top edge is
    inc (hl)                        ; behind him
    inc (hl)
    ld hl,$0080
    jr .go
.jump:
    ld hl,JUMP_SPEED
    ld a,(Luck)                     ; the fortune box can make him light on his feet
    cp LUCK_FEET
    jr nz,.go
    ld hl,JUMP_SPEED-$0080
.go:
    ld (PlVy),hl
    xor a
    ld (PlJumpBuf),a                ; used up
    ld (PlCoyote),a
    ld (PlAnim),a
    ld hl,PlFlags
    res EF_GROUND,(hl)
    ret

; gravity, every frame.
;
; this is also where short hops come from: if he's on his way up and nobody's holding jump
; any more, we cap his speed. tap for a hop, hold for the full thing. but if something
; threw him into the air (a drum, somebody's head) it shouldn't matter what the button's
; doing, so then we skip it.
Fall:
    ld hl,(PlVy)
    bit 7,h                         ; already going down? then just add gravity
    jr z,.gravity
    ld a,(KeyHeld)
    bit K_JUMP,a
    jr nz,.gravity
    ld a,(PlAnim)                   ; top bit = something threw him
    rla
    jr c,.gravity
    ld de,JUMP_CUT
    call CompareHlDe
    jr nc,.gravity                  ; already slower than the cut-off
    ex de,hl
.gravity:
    ld de,GRAVITY
    add hl,de
    bit 7,h
    jr nz,.ok
    ld de,FALL_MAX                  ; there's a limit to how fast he falls
    call CompareHlDe
    jr c,.ok
    ex de,hl
.ok:
    ld (PlVy),hl
    ret

; ---------------------------------------------------------------- tachiai!
; the charge! a tachiai is how every sumo bout starts, and also how he solves most of his
; problems. carry comes back set if he really went for it.
;
; on the ground he can do it whenever he's caught his breath. in the air he gets one, and
; then he has to land first.
TryCharge:
    ld a,(PlCooldown)
    or a
    ret nz
    ld a,(PlFlags)
    bit EF_GROUND,a
    jr nz,.go
    ld hl,PlAirCharge
    ld a,(hl)
    or a
    ret z
    dec (hl)
.go:
    ld a,(KeyHeld)                  ; if we're also pressing a direction, he goes that way
    ld hl,PlDir
    bit K_LEFT,a
    jr z,.notleft
    ld (hl),1
.notleft:
    bit K_RIGHT,a
    jr z,.notright
    ld (hl),0
.notright:
    ld a,(Progress)
    cp 3                            ; after the crab he has hot sauce and can keep going
    ld a,CHARGE_FRAMES
    jr c,.length
    ld a,CHARGE_HOT
.length:
    ld (PlTimer),a
    ld a,PS_CHARGE
    ld (PlState),a
    xor a
    ld (PlCombo),a                  ; start counting victims from 0
    call PlayerDust
    call StateCharge                ; start right now, not next frame. feels much better
    scf
    ret

; full speed ahead.
StateCharge:
    ld hl,CHARGE_SPEED
    ld a,(PlDir)
    call NegIf
    ld (PlVx),hl
    ld a,(PlFlags)
    bit EF_GROUND,a
    ld hl,GRAVITY                   ; on the ground we push him down a little, so he sticks to it
    jr nz,.vy
    ld hl,0                         ; in the air he goes perfectly straight
.vy:
    ld (PlVy),hl
    ld a,(FrameCount)
    and 3
    call z,PlayerDust               ; dust every 4th frame
    ld a,(Progress)                 ; and once the hot sauce kicks in, sparks in between, so you
    cp 3                            ; can see that holding the button does something
    jr c,.cold
    ld a,(PlTimer)
    cp CHARGE_HOT-CHARGE_FRAMES+1
    jr nc,.cold
    ld a,(FrameCount)
    and 1
    call nz,PlayerSparks
.cold:
    ld a,(PlJumpBuf)                ; jumping out of a charge keeps the speed. that's how you
    or a
    jr z,.nojump
    ld a,(PlCoyote)
    or a
    jr z,.nojump
    call TryJump                    ; get over the really wide gaps
    jr .end
.nojump:
    ld a,(KeyPressed)
    bit K_DOWN,a
    jr z,.noflop
    ld a,(PlFlags)
    bit EF_GROUND,a
    jp z,StartFlop                  ; and charge, then flop is allowed too
; how long does this go on? a regular charge counts down from 13 and that's it. with hot
; sauce it starts at 24, and once the first 13 are over he only keeps going while the
; button's down.
.noflop:
    ld hl,PlTimer
    dec (hl)
    jr z,.end
    ld a,(hl)                       ; the hot version lasts as long as it is held
    cp CHARGE_HOT-CHARGE_FRAMES     ; still in the first 13
    jr nc,.move
    ld a,(Progress)
    cp 3
    jr c,.move
    ld a,(KeyHeld)
    bit K_CHARGE,a
    jr nz,.move
.end:
    ld a,PS_NORMAL
    ld (PlState),a
    ld a,CHARGE_COOLDOWN
    ld (PlCooldown),a
.move:
    ld ix,Player
    call PlayerMove
    jp ChooseSprite

; ---------------------------------------------------------------- belly flop
; belly flop. he hangs in the air for 4 frames before he drops. that tiny pause is what
; makes it funny, and it gives everybody below a moment to think about their choices.
StartFlop:
    ld a,PS_FLOP
    ld (PlState),a
    ld a,4                          ; hang for a moment, then drop
    ld (PlTimer),a
    xor a
    ld (PlCombo),a
    ld hl,0
    ld (PlVx),hl
    ret

; straight down, no steering. what happens at the bottom is in CheckFloor (physics.asm).
StateFlop:
    ld hl,PlTimer
    ld a,(hl)
    or a
    jr z,.drop
    dec (hl)
    ld hl,-$0080                    ; drifting up a touch while he hangs there
    jr .go
.drop:
    ld hl,FLOP_SPEED
.go:
    ld (PlVy),hl
    call PlayerMove
    jp ChooseSprite

; flat on the floor for 9 frames. press jump during that and he bounces off his own belly,
; higher than a normal jump. the master tells you about it, if you talk to him.
StateSquash:
    ld a,(PlJumpBuf)                ; jumping off a flop goes higher
    or a
    jr z,.sit
    ld hl,JUMP_SPEED-$B0            ; more negative = higher
    call Launch
    jr .move
.sit:
    ld hl,PlTimer
    dec (hl)
    jr nz,.move
    xor a
    ld (PlState),a
.move:
    call Fall
    call PlayerMove
    jp ChooseSprite

; throw him into the air with speed hl. for drums, heads, and bouncing off bosses. we set
; the top bit of PlAnim so Fall knows it's not a normal jump and leaves it alone.
Launch:
    ld (PlVy),hl
    xor a
    ld (PlJumpBuf),a
    ld (PlCoyote),a
    ld (PlState),a
    ld hl,PlFlags
    res EF_GROUND,(hl)
    ld a,$80
    ld (PlAnim),a
    ret

; ---------------------------------------------------------------- mishaps
; knocked back. he can't do anything until the timer's up. bumping into a wall (PS_BONK)
; uses this too, it's just shorter and doesn't cost anything.
StateHurt:                          ; also the bonk off a wall
    ld a,$80
    ld (PlAnim),a
    call Fall
    call PlayerMove
    ld hl,PlTimer
    ld a,(PlState)                  ; he may have fallen in a hole meanwhile, and lost his last
    cp PS_DEAD                      ; rice ball. don't wake him up again in that case
    jp z,ChooseSprite
    dec (hl)
    jp nz,ChooseSprite
    xor a
    ld (PlState),a
    jp ChooseSprite

; the classic: a little hop, then off the bottom of the screen. no bumping into anything,
; he just falls through the world.
;
; then we announce the winning technique, like they would at a real tournament, and start
; the room over with a full belly. losing costs him three things: it goes on his record, his
; luck runs out, and half his money stays where he fell (DropPurse in yard.asm, he can go
; and get it). we never take progress.
StateDead:
    ld hl,(PlVy)
    ld de,GRAVITY
    add hl,de
    ld (PlVy),hl
    ld a,(PlY)
    cp 90                           ; far enough down. stop, or y wraps around and he comes back
    jr nc,.gone
    call MoveY
.gone:
    ld a,SPR_P_HURT
    ld (Player+E_SPR),a
    ld hl,PlTimer
    dec (hl)
    ret nz
    ld hl,Losses
    call Tally
    xor a                           ; whatever luck he had, that was it
    ld (Luck),a
    ld a,(Room)
    cp ROOM_RING                    ; the ring has its own way of throwing people out
    jp z,RingLost
    call Random                     ; announce the technique that beat him
    and 3
    add a,TXT_LOSE1                 ; one of four excuses
    call Dialog
    call DropPurse                  ; half his money stays here
    call Pity                       ; and if this keeps happening, he gets some help
    call FillUp
    ld a,(Room)                     ; same room again...
    ld (NextRoom),a
    ld a,$FF                        ; ...from the beginning
    ld (NextCol),a
    ret

; ow. costs one rice ball, unless he's still blinking from the last time. everything that
; hurts calls this, so it's the one place where we decide what getting hurt means.
HurtPlayer:
    ld a,(PlInvuln)
    or a
    ret nz
    ld a,(PlState)
    cp PS_DEAD
    ret z
    xor a
    ld (CleanSoFar),a               ; so much for not a scratch
    ld a,INVULN_FRAMES
    ld (PlInvuln),a
    ld a,4
    ld (HitStop),a                  ; freeze for a moment, shake the screen. it should sting
    ld a,8
    ld (ShakeTimer),a
    ld hl,-$0300
    ld (PlVy),hl
    ld hl,PlHp
    dec (hl)
    jr nz,.alive
    ld a,(Luck)                     ; that was the last one. unless he has a lucky charm, then
    cp LUCK_CHARM                   ; it breaks and he gets a full belly instead
    jr nz,KillPlayer
    xor a
    ld (Luck),a
    call FillUp
    ld de,(PlX)
    ld a,(PlY)
    ld c,a
    ld a,SPR_STAR
    ld b,20
    call AddParticle
    push ix                         ; and say so. it used to be only the star, and if you'd missed
    ld a,TXT_CHARM                  ; that you had a charm, it looked like the game had made a
    call Dialog                     ; mistake
    pop ix
.alive:
    ld a,PS_HURT
    ld b,12
; fall through: knocked back, in state A for B frames

; throw him backwards, in state a for b frames. (HurtPlayer falls into this on purpose.)
KnockBack:
    ld (PlState),a
    ld a,b
    ld (PlTimer),a
    ld hl,-$0180
    ld a,(PlDir)
    call NegIf
    ld (PlVx),hl
    ld hl,PlFlags
    res EF_GROUND,(hl)
    xor a
    ld (PlCoyote),a
    ret

; that was his last rice ball. up he goes, and then down, see StateDead.
KillPlayer:
    ld a,PS_DEAD
    ld (PlState),a
    ld a,40
    ld (PlTimer),a
    ld hl,-$0500
    ld (PlVy),hl
    ret

; he charged into something that didn't care. a wall, a tough enemy, the armored side of a
; boss. it shakes him off but it's free, so trying things out never costs you anything.
Bonk:
    ld a,5
    ld (ShakeTimer),a
    ld hl,PlFlags
    bit EF_GROUND,(hl)
    ld hl,-$0240                    ; a little hop, but only off the ground. it used to work in the
    jr nz,.hop                      ; air too, and then you could jump, charge a ledge just below the
    ld hl,0                         ; top, and the hop put you on it. no bubble needed
.hop:
    ld (PlVy),hl
    ld a,CHARGE_COOLDOWN
    ld (PlCooldown),a
    ld a,PS_BONK
    ld b,9
    jr KnockBack

; ---------------------------------------------------------------- doors and talking
; is he standing at a door or next to somebody? then show an arrow or a speech bubble, and
; if up gets pressed, go in or say hello. doors win if it's both, but better don't put
; people that close to a door. four tiles apart is enough.
TryInteract:
    xor a
    ld (NearIcon),a
    ld a,(PlFlags)
    bit EF_GROUND,a                 ; no chatting in mid-air
    ret z
    ld a,(DoorCount)
    or a
    jr z,.friends
    ld b,a
    ld hl,(PlX)                     ; column of his middle, row of his feet
    ld de,8
    add hl,de
    add hl,hl                       ; 5 times * 2 puts (x + 8) / 8 in h. a lot quicker than
    add hl,hl                       ; shifting it down 3 times, as it happens
    add hl,hl
    add hl,hl
    add hl,hl
    ld d,h
    ld a,(PlY)
    add a,12
    rrca
    rrca
    rrca
    and 7
    ld e,a                          ; d = his column, e = his row
    ld hl,Doors                     ; 5 bytes per door, and the first two say where it is
.door:
    ld a,(hl)
    inc hl
    sub d                           ; doors are three columns wide, so one off is fine too.
    inc a                           ; that's -1, 0 or 1, and with one added it's 0, 1 or 2
    cp 3
    jr nc,.nextdoor
    ld a,(hl)
    cp e
    jr z,.atdoor
.nextdoor:
    inc hl
    inc hl
    inc hl
    inc hl
    djnz .door
.friends:
    ld iy,Entities
    ld b,MAX_ENTITIES
.friend:
    ld a,(iy+E_TYPE)
    cp ET_NPC                       ; now the people. only friends and the pot talk back
    jr z,.near
    cp ET_POT
    jr nz,.nextfriend
.near:
    push bc
    ld bc,$1010                     ; within 16 pixels both ways
    call PlayerNear
    pop bc
    jr c,.atfriend
.nextfriend:
    ld de,E_SIZE
    add iy,de
    djnz .friend
    ret
.atfriend:
    ld a,SPR_SPEECH
    ld (NearIcon),a
    ld a,(KeyPressed)
    bit K_UP,a
    ret z
    ld a,(iy+E_A)
    jp Talk                         ; story.asm knows what they say
.atdoor:
    ld a,SPR_ARROW
    ld (NearIcon),a
    ld a,(KeyPressed)
    bit K_UP,a
    ret z
    inc hl
    ld a,(hl)                       ; where to?
    push de                         ; (d = his column, CheckClean wants it)
    push hl
    ld e,a
    ld d,0
    ld hl,RoomNeeds                 ; is he allowed in there yet?
    add hl,de
    ld a,(Progress)
    cp (hl)
    pop hl
    pop de
    ld a,TXT_LOCKED
    jp c,Dialog                     ; not enough bosses beaten: "come back when you are bigger"
    call CheckClean                 ; not a scratch on him? that's worth something
    ld de,NextRoom
    ldi                             ; copy room, column and row. the main loop does the rest
    ldi
    ldi
    ret

; ---------------------------------------------------------------- odds and ends
; a puff of dust at his feet.
PlayerDust:
    ld de,(PlX)
    ld a,(PlY)
    add a,8
    ld c,a
    ld a,SPR_PUFF1
    ld b,8
    jp AddParticle

; the same with a star.
PlayerSparks:
    ld de,(PlX)
    ld a,(PlY)
    add a,4
    ld c,a
    ld a,SPR_STAR
    ld b,5
    jp AddParticle

; the first move he learns. wrestlers throw salt before a bout to purify the ring, and it
; turns out that rice balls hate it.
ThrowSalt:
    ld a,(Progress)                 ; learned from the first boss
    or a
    ret z
    ld b,ET_SALT                    ; two handfuls in the air at most, or three with enough
    call CountType                  ; tablets
    ld c,a
    ld a,(TabletCount)
    cp TABLETS_SALT
    ld a,1
    jr c,.hands
    inc a
.hands:
    cp c
    ret c
    ld de,(PlX)
    ld a,(PlY)
    add a,3
    ld c,a
    ld a,ET_SALT
    call AddEntity
    ret c
    ld hl,$0340                     ; it flies faster than he walks, so he can't run into it
    ld a,(PlDir)
    call NegIf
    ld (iy+E_VX),l
    ld (iy+E_VX+1),h
    ld (iy+E_VY),$40
    ld (iy+E_VY+1),$FE
    ret

; the last step: which picture fits what he's doing? in the normal state we look at his
; feet and his speed, for everything else there's a little table.
ChooseSprite:
    ld a,(PlState)
    or a
    jr nz,.special
    ld a,(PlFlags)
    bit EF_GROUND,a
    jr z,.air
    ld hl,(PlVx)
    ld a,h
    or l
    ld a,SPR_P_STAND
    jr z,.set
    ld a,(FrameCount)               ; a new walking picture every 4 frames
    rrca
    rrca
    and 3
    ld hl,.walk
    jr .lookup
.air:
    ld a,(PlVy+1)                   ; in the air: going up or down?
    rla
    ld a,SPR_P_JUMP
    jr c,.set
    ld a,SPR_P_FALL
    jr .set
.special:
    ld hl,.looks-PS_FLOP            ; the table starts at the flop, so shift it over
    cp PS_CHARGE
    jr nz,.lookup
    ld a,(FrameCount)               ; the charge is two pictures going back and forth, quickly
    rrca
    and 1
    add a,SPR_P_CHARGE1
    jr .set
.lookup:
    ld e,a
    ld d,0
    add hl,de
    ld a,(hl)
.set:
    ld (Player+E_SPR),a
    ret
; step, stand, step with the other leg, stand
.walk:
    db SPR_P_WALK1,SPR_P_STAND,SPR_P_WALK2,SPR_P_STAND
.looks:                             ; flop, squash, hurt, bonk, dead
    db SPR_P_FLOP,SPR_P_SQUASH,SPR_P_HURT,SPR_P_HURT,SPR_P_HURT
