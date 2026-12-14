; ============================================================================
; entities.asm - everything that moves and isn't the hero
;
; enemies, friends, things that get thrown, and the dust. the bosses have their own file,
; but they're entities like any other and they go through here too.
;
; there are 12 slots in memory, 20 bytes each (the layout is in constants.asm). a room has
; a list of everything that lives in it, up to 48 things. when one of them is about to
; scroll into view it gets a slot, and when it's far enough away it loses it again. that
; way a room can have lots of enemies but we only ever have to move a few of them.
;
; most routines in here work on "the entity at ix". iy is for the other one, when there
; are two.
; ============================================================================

; ---- what each type is -----------------------------------------------------
; what the game needs to know about a type to handle it without looking any closer.
F_FOE            equ 1              ; hurts to touch, and we can knock it flying
F_SHOT           equ 2              ; something thrown: hurts too, but a charge pops it
F_TOUGH          equ 4              ; a charge bounces off. needs a belly flop
F_KEEP           equ 8              ; don't take its slot away when it's off screen

; four bytes per type, in the order of the ET_ numbers: the routine that moves it, the
; sprite it starts with, and the flags from up there. this is the first stop when you're
; adding somebody.
EntityDefs:
    dw UpdateNothing
    db 0,0
    dw UpdateOnigiri
    db SPR_ONIGIRI1,F_FOE
    dw UpdateShaker
    db SPR_SHAKER1,F_FOE
    dw UpdateZabuton
    db SPR_ZABUTON1,F_FOE
    dw UpdateDuck
    db SPR_DUCK1,F_FOE
    dw UpdateSoap
    db SPR_SOAP1,F_FOE
    dw UpdateLeek
    db SPR_LEEK1,F_FOE
    dw UpdateGyoza
    db SPR_GYOZA1,F_FOE
    dw UpdateDaruma
    db SPR_DARUMA1,F_FOE|F_TOUGH
    dw UpdateNpc
    db SPR_OKAMI,F_KEEP
    dw UpdateShot
    db SPR_SALT,F_SHOT
    dw UpdateSalt
    db SPR_SALT,0
    dw UpdateBubble
    db SPR_BUBBLE,F_SHOT
    dw UpdateShot
    db SPR_TEAR,F_SHOT
    dw UpdateWave
    db SPR_WAVE,F_SHOT
    dw UpdateSlab
    db SPR_TOWER_SLAB,F_KEEP
    dw UpdateTower
    db SPR_TOWER_HEAD,F_KEEP
    dw UpdateBigDuck
    db SPR_BIGDUCK,F_KEEP
    dw UpdateCrab
    db SPR_CRAB,F_KEEP
    dw UpdateBaby
    db SPR_BABY,F_KEEP
    dw UpdatePot
    db SPR_POT,F_KEEP
    dw UpdatePurse
    db SPR_PURSE,F_KEEP

; hl = the line in that table for type a.
EntityDef:
    ld l,a
    ld h,0
    add hl,hl
    add hl,hl
    ld de,EntityDefs
    add hl,de
    ret

; ---------------------------------------------------------------- creation
; make a new entity of type a, at x = de and y = c. iy points at it when we're done, so
; whoever called us can fill in the rest. carry = sorry, all 12 slots are taken.
AddEntity:
    ld iy,Entities
    ld b,MAX_ENTITIES
    push af
    push de
    ld de,E_SIZE
.find:
    ld a,(iy+E_TYPE)                ; type 0 = nobody's using this slot
    or a
    jr z,.free
    add iy,de
    djnz .find
    pop de
    pop af
    scf
    ret
.free:
    push iy                         ; wipe it
    pop hl
    ld b,E_SIZE
.wipe:
    ld (hl),0                       ; there might still be bits of the last one in there
    inc hl
    djnz .wipe
    pop de
    pop af
    ld (iy+E_TYPE),a
    ld (iy+E_X),e
    ld (iy+E_XH),d
    ld (iy+E_Y),c
    ld (iy+E_SPAWN),$FF             ; not from the room's list. SpawnNearby changes this
    call EntityDef
    inc hl
    inc hl
    ld a,(hl)
    ld (iy+E_SPR),a
    or a                            ; no carry
    ret

; a = how many of type b are around right now. we use it to limit how much salt is in the
; air.
CountType:
    ld iy,Entities
    ld de,E_SIZE
    ld c,0
    ld h,MAX_ENTITIES
.loop:
    ld a,(iy+E_TYPE)
    cp b
    jr nz,.next
    inc c
.next:
    add iy,de
    dec h
    jr nz,.loop
    ld a,c
    ret

; bring in whoever's about to show up on screen.
;
; going through a list of 48 every single frame is a waste, so we look at 8 per frame and
; pick up where we left off the next time. worst case it takes 6 frames to notice
; somebody, and they come in well outside the screen, so you never see it happen.
;
; each thing on the list has a state: 0 = waiting, 1 = out there right now, 2 = beaten,
; and that's for good (well, until you leave the room).
SpawnNearby:
    ld a,(SpawnCount)
    or a
    ret z
    ld b,8
.entry:
    push bc
    ld hl,SpawnNext                 ; next one on the list, and back to the start at the end
    ld a,(SpawnCount)
    ld c,a
    ld a,(hl)
    inc a
    cp c
    jr c,.inrange
    xor a
.inrange:
    ld (hl),a
    ld b,a                          ; b = index
    call SpawnEntry
    ld a,(hl)
    or a                            ; only if it's still waiting
    jr nz,.skip
    inc hl
    ld a,(hl)                       ; column -> x
    inc hl
    push hl
    ld l,a
    ld h,0
    add hl,hl
    add hl,hl
    add hl,hl
    ex de,hl                        ; de = x
    call CloseToScreen
    pop hl
    jr nc,.skip
    ld a,(hl)                       ; row his feet are in -> y
    inc hl
    add a,a
    add a,a
    add a,a
    sub 8                           ; row to y, feet on the bottom of the tile
    ld c,a
    ld a,(hl)
    inc hl
    push hl
    push bc
    call AddEntity
    pop bc
    pop hl
    jr c,.skip                      ; full: try again later
    ld a,(hl)
    ld (iy+E_A),a
    ld (iy+E_SPAWN),b
    ld (iy+E_DIR),1                 ; enemies start out facing left, towards us
    ld a,(iy+E_Y)
    ld (iy+E_B),a                   ; home height, for those who want it
    call SpawnEntry
    ld (hl),1                       ; write down that it's out there
.skip:
    pop bc
    djnz .entry
    ret

; is x = de on the screen, or about to be? carry = yes. keeps de and bc.
;
; the camera does 4 pixels a frame at most, and enemies are 16 wide, so 40 to the left and
; 24 to the right both leave us 24 pixels, which is the 6 frames SpawnNearby may need.
CloseToScreen:
    push de
    ld hl,(CamX)
    ex de,hl
    or a
    sbc hl,de                       ; how far is it from the left edge of the screen?
    ld de,40
    add hl,de
    pop de
    ld a,h
    or a
    ret nz                          ; way off. (`or` cleared the carry, so this says no)
    ld a,l
    cp 96+40+24
    ret

; hl = entry number b on the spawn list (5 bytes each).
SpawnEntry:
    ld l,b
    ld h,0
    ld d,h
    ld e,l
    add hl,hl
    add hl,hl
    add hl,de
    ld de,Spawns
    add hl,de
    ret

; take the entity at ix away. a says what happens to its place on the list: 0 = it's just
; out of sight and may come back, 2 = it's done for.
RemoveEntity:
    ld c,a
    ld (ix+E_TYPE),0
    ld b,(ix+E_SPAWN)
    ld a,b
    inc a
    ret z                           ; $FF: was never on the list, so we're done
    call SpawnEntry
    ld (hl),c
    ret

; ---------------------------------------------------------------- update
; let everybody have their turn, one slot after the other.
;
; before anybody gets to move, we check whether they're still close enough to bother. then
; come the two states that are the same for everybody (flying through the air, and dazed).
; only after that do we call the type's own routine.
UpdateEntities:
    ld ix,Entities
    ld b,MAX_ENTITIES
.loop:
    push bc
    ld a,(ix+E_TYPE)
    or a
    call nz,.one
    ld de,E_SIZE
    add ix,de
    pop bc
    djnz .loop
    ret
.one:
    ld hl,(CamX)                    ; far away: back to the waiting list
    ex de,hl
    ld l,(ix+E_X)
    ld h,(ix+E_XH)
    or a
    sbc hl,de
    ld de,64                        ; 64 pixels to the left of the screen is still fine...
    add hl,de
    ld a,h
    or a
    jr nz,.away
    ld a,l
    cp 96+64+64                     ; ...and so is 64 to the right
    jr c,.near
.away:
    ld a,(ix+E_TYPE)
    call EntityDef
    inc hl
    inc hl
    inc hl
    bit 3,(hl)                      ; F_KEEP
    jr nz,.near
    ld a,(ix+E_STATE)               ; gone. if he was flying when he left, he's beaten
    cp ES_FLUNG
    ld a,2
    jp z,RemoveEntity
    ld b,(ix+E_SPAWN)               ; not from the list: nobody's going to miss it
    inc b
    jr z,.remove
    dec b
    call SpawnEntry                 ; he just wandered off. then he goes back to waiting, but only
    inc hl                          ; if the place where he starts is out of sight too. otherwise
    ld l,(hl)                       ; SpawnNearby would put him right back there, and he'd pop up
    ld h,0                          ; out of nowhere in front of you. we did that for a while
    add hl,hl
    add hl,hl
    add hl,hl
    ex de,hl
    call CloseToScreen
    jr c,.near
.remove:
    xor a
    jp RemoveEntity
.near:
    ld a,(ix+E_FLASH)               ; the blinking after a hit
    or a
    jr z,.noflash
    dec (ix+E_FLASH)
.noflash:
    ld a,(ix+E_STATE)
    cp ES_FLUNG
    jp z,UpdateFlung
    cp ES_STUN
    jp z,UpdateStun
    cp ES_DOWN
    jp z,UpdateDown
    ld a,(ix+E_TYPE)
    call EntityDef
    ld e,(hl)
    inc hl
    ld d,(hl)
    push ix
    ld hl,.touch
    push hl                         ; the z80 can't call an address that's in a register, so we
    push de                         ; push where to come back to, push where to go, and `ret`.
    ret                             ; feels wrong, works great
.touch:
    pop ix
    ld a,(ix+E_TYPE)                ; it may have removed itself just now
    or a
    ret z
    ld a,(ix+E_STATE)
    cp ES_FLUNG
    ret nc
; fall through

; did the hero and this one run into each other? and if so, who's having the bad day?
;
; that depends on what he was doing:
;   belly flopping (or lying flat after one)   they go flying
;   charging                                   they end up on their backs, and if they already
;                                              were, they go flying. unless they're too round
;   landing on their head                      they go flying, and he bounces
;   anything else                              he gets hurt, unless they're dazed or down
; things that were thrown are simpler: charging or flopping pops them, otherwise it's an
; ow.
TouchHero:
    ld a,(ix+E_TYPE)
    call EntityDef
    inc hl
    inc hl
    inc hl
    ld a,(hl)
    and F_FOE|F_SHOT
    ret z
    ld e,a
    push hl
    push de
    push ix
    pop iy
    ld bc,$0C0D                     ; 12 pixels across, 13 down. a bit smaller than they look
    call PlayerNear
    pop de
    pop hl
    ret nc
    ld a,(PlState)
    cp PS_DEAD
    ret z
    bit 1,e                         ; F_SHOT
    jr nz,.shot
    cp PS_FLOP
    jr z,.flopped
    cp PS_SQUASH
    jr z,.flopped
    cp PS_CHARGE
    jr z,.charged
    ld a,(PlFlags)                  ; coming down on its head?
    bit EF_GROUND,a                 ; if he's on the ground he's not landing on anybody
    jr nz,.ouch
    ld a,(PlVy+1)
    rla
    jr c,.ouch                      ; neither is he on his way up
    ld a,(ix+E_Y)                   ; and his feet have to be near the top of it, or jumping
    ld b,a                          ; into somebody's side would count too
    ld a,(PlY)
    add a,6
    cp b
    jp p,.ouch
    ld hl,BOUNCE_LOW                ; hold jump to bounce higher
    ld a,(KeyHeld)
    bit K_JUMP,a
    jr z,.low
    ld hl,BOUNCE_HIGH
.low:
    push hl
    call Launch
    pop hl
    ld a,1
    ld (PlAirJump),a                ; you get your double jump and your charge back as well,
    ld (PlAirCharge),a              ; so you can keep going from head to head
    jp Fling
.ouch:
    ld a,(ix+E_STATE)
    cp ES_STUN                      ; dazed, or on its back
    ret nc
    jp HurtPlayer
.flopped:
    ld a,4
    ld (HitStop),a
    jp Fling
.charged:
    bit 2,(hl)                      ; F_TOUGH
    jr z,SlamInto
    ld hl,$0280                     ; shove it away and bounce off
    ld a,(PlDir)
    call NegIf
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    jp Bonk
.shot:
    cp PS_CHARGE
    jr z,.pop
    cp PS_FLOP
    jr z,.pop
    call HurtPlayer
.pop:
    ld a,(ix+E_TYPE)                ; a wave rolls on
    cp ET_WAVE
    ret z
; fall through

; poof, gone for good.
PopEntity:
    call EntityDust
    ld a,2
    jp RemoveEntity

; a puff of dust where it is.
EntityDust:
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld c,(ix+E_Y)
    ld a,SPR_PUFF1
    ld b,10
    jp AddParticle

; he charged into the one at ix. the first time it only lands on its back, and the second time
; it goes flying and takes the others with it. that's the good one, so you have to set it up.
;
; salt and a belly flop right next to them do the setting up for you. whoever's dazed goes
; flying the first time. and so do leeks, because there's no back to land on.
;
; it used to be one slam and they were gone, and then there was no reason to ever do anything
; else.
SlamInto:
    ld a,(ix+E_STATE)
    cp ES_STUN
    jr nc,Slam
    ld a,(TabletCount)              ; with all the tablets he doesn't bother with that
    cp TABLETS_SLAM
    jr nc,Slam
    ld e,(ix+E_TYPE)
    ld d,0
    ld hl,DownSprites-1             ; types start at 1
    add hl,de
    ld a,(hl)
    or a
    jr z,Slam
    ld (ix+E_SPR),a
    ld (ix+E_STATE),ES_DOWN
    ld a,DOWN_FRAMES
    call DazeTime
    ld (ix+E_TIMER),a
    ld (ix+E_A),DOWN_SAFE
    ld (ix+E_VY),0
    ld (ix+E_VY+1),-3 & 255         ; up, and over
    ld hl,$0160
    ld a,(PlDir)
    call NegIf
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    ld a,4
    ld (HitStop),a
    ld hl,-$0180                    ; he stops and bounces back a little. that's just enough room
    ld a,(PlDir)                    ; for another run-up, and he doesn't have to catch his breath
    call NegIf                      ; for it
    ld (PlVx),hl
    xor a
    ld (PlState),a
    ld (PlCooldown),a
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld c,(ix+E_Y)
    ld a,SPR_PUFF1
    ld b,8
    jp AddParticle

; how long does that last? a = the usual number of frames, and it comes back as the real one.
; this is for everybody who's dazed or on their back.
DazeTime:
    ld c,a
    ld a,(TabletCount)
    cp TABLETS_DAZE
    ld a,c
    ret c
    add a,a
    ret

; what they look like on their backs, in the order of the ET_ numbers. 0 = doesn't do that.
DownSprites:
    db SPR_ONIGIRI_DOWN,SPR_SHAKER_DOWN,SPR_ZABUTON_DOWN,SPR_DUCK_DOWN,SPR_SOAP_DOWN,0
    db SPR_GYOZA_DOWN

; send the entity at ix flying, away from the hero. Slam is the one where it bowls over
; everybody on the way, and it pays a coin more. E_A remembers which one it was.
;
; we count how many he's hit since his last charge or flop started, and everyone pays one
; coin more than the one before. it stops going up at 5 here, but the ones that get
; knocked over by other enemies count too. that's the bowling the master talks about.
Slam:
    ld a,1
    jr LetFly
Fling:
    xor a
LetFly:
    ld (ix+E_A),a
    ld hl,PlCombo
    ld a,(hl)
    cp 5
    jr nc,.max
    inc (hl)
.max:
    ld a,(HitStop)                  ; freeze for at least 3 frames
    cp 3
    jr nc,.stop
    ld a,3
    ld (HitStop),a
.stop:
    ld hl,$0480
    ld a,(PlDir)
; fall through

; the same, but with speed hl, and backwards if a isn't 0.
FlingWith:
    call NegIf
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    ld (ix+E_VY),0
    ld (ix+E_VY+1),-4 & 255         ; up he goes
    ld (ix+E_STATE),ES_FLUNG
    ld (ix+E_TIMER),0
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld c,(ix+E_Y)
    ld a,SPR_STAR
    ld b,8
    call AddParticle
    ld a,(PlCombo)
    or a
    jr nz,.coins
    inc a
.coins:
    ld hl,BestCombo                 ; daruma wants to know about the big ones
    cp (hl)
    jr c,.pay
    ld (hl),a
.pay:
    add a,(ix+E_A)                  ; a proper slam pays one more
    push af                         ; nobody brings money into the ring. it paid better than a
    ld a,(Room)                     ; whole world when they did
    cp ROOM_RING
    jr z,.broke
    pop af
    jp AddCoins
.broke:
    pop af
    ret

; somebody's flying through the air. they don't stop for walls or floors, they just sail
; out of the picture, flipping around as they go. and if it was a slam that sent them, anybody
; they hit on the way goes flying as well, and so on. a good slam into a group is the best
; thing in this game.
;
; except daruma. he's too round for that too, and only gets shoved, the same as when you
; charge him. he used to go flying with the others, and then he was the easiest one in the
; ring: you never had to sit on him, you just waited for him to roll into somebody else's
; accident.
UpdateFlung:
    call Gravity
    call MoveX
    call MoveY
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    bit 1,a                         ; turn around every other frame or so = spinning
    jr z,.nospin
    ld a,(ix+E_DIR)
    xor 1
    ld (ix+E_DIR),a
.nospin:
    ld a,(ix+E_Y)
    or a
    jp m,.up
    cp 70                           ; below the screen: we're done with him
    jr c,.up
    ld a,2
    jp RemoveEntity
.up:
    ld a,(ix+E_A)                   ; sat on, or jumped on? then that's it
    or a
    ret z
    ld iy,Entities
    ld b,MAX_ENTITIES
.other:
    ld a,(iy+E_TYPE)
    or a
    jr z,.next
    cp ET_DARUMA+1                  ; only regular enemies. no bowling over the landlady
    jr nc,.next
    ld a,(iy+E_STATE)
    cp ES_FLUNG                     ; already flying
    jr z,.next
    ld a,(ix+E_X)                   ; within 14 pixels both ways?
    sub (iy+E_X)                    ; is the difference between -14 and 14? adding 14 first
    add a,14                        ; means we only need one check for both sides
    cp 29
    jr nc,.next
    ld a,(ix+E_Y)
    sub (iy+E_Y)
    add a,14
    cp 29
    jr nc,.next
    push bc
    push ix
    ld a,(ix+E_VX+1)                ; the next one goes in the same direction as this one
    and $80
    push af
    ld a,(iy+E_TYPE)
    cp ET_DARUMA
    jr z,.shove
    push iy
    pop ix
    ld (ix+E_A),1                   ; this one can hit the next one
    ld hl,PlCombo
    inc (hl)                        ; one more for the combo
    ld a,2
    ld (HitStop),a
    ld hl,$0380                     ; a bit slower than a direct hit
    pop af
    call FlingWith
.hit:
    pop ix
    pop bc
.next:
    ld de,E_SIZE
    add iy,de
    djnz .other
    ret
.shove:
    pop af
    ld hl,$0280                     ; as hard as a charge does it
    call NegIf
    ld (iy+E_VX),l
    ld (iy+E_VX+1),h
    jr .hit

; dazed, from salt or from the shock of a belly flop. sits there, doesn't hurt anybody,
; and can be hit. after a while it remembers what it was doing.
UpdateStun:
    call Gravity
    call FallToFloor
    dec (ix+E_TIMER)
    jp nz,TouchHero
; fall through

; back to whatever it was doing.
WakeUp:
    ld (ix+E_VX),0
    ld (ix+E_VX+1),0
    ld a,(ix+E_TYPE)                ; the two that fly are on the floor now, and have to get back
    cp ET_ZABUTON                   ; up there first
    jr z,.flyer
    cp ET_GYOZA
    ld a,0
    jr nz,.awake
.flyer:
    ld a,ST_CLIMB
.awake:
    ld (ix+E_STATE),a
    ret

; on its back, kicking. it slides until it's landed, and if there's a hole on the way, bad
; luck. when the time's up it jumps back on its feet.
UpdateDown:
    call Gravity
    ld a,(ix+E_VX+1)                ; stop at walls. which side is it sliding to?
    rla
    ld a,14
    jr nc,.front
    ld a,1
.front:
    ld b,8
    call EntityPoint
    call TileAt
    rra
    jr c,.still
    call MoveX
    jr .fall
.still:
    ld (ix+E_VX),0
    ld (ix+E_VX+1),0
.fall:
    call FallToFloor
    jr z,.kick
    ld (ix+E_VX),0
    ld (ix+E_VX+1),0
.kick:
    ld a,(ix+E_TYPE)                ; it fell in a hole just now
    or a
    ret z
    ld a,(ix+E_TIMER)
    ld b,4
    cp DOWN_HURRY                   ; it's nearly up again, so hurry
    jr nc,.slow
    ld b,2
.slow:
    and b
    jr z,.side
    ld a,1
.side:
    ld (ix+E_DIR),a
    dec (ix+E_TIMER)
    jr z,.up
    ld a,(ix+E_A)                   ; still the same slam? leave it alone
    or a
    jp z,TouchHero
    dec (ix+E_A)
    ret
.up:
    ld (ix+E_VY),$80
    ld (ix+E_VY+1),-3 & 255
    jr WakeUp

; back up to where it belongs (E_B), one pixel a frame. that's slow enough to still get it
; on the way. the cushion and the gyoza both use this after they've been dazed.
ST_CLIMB         equ 2
ClimbBack:
    ld a,(ix+E_Y)
    cp (ix+E_B)
    jr z,.there
    jp m,.down                      ; or down, if it got dazed at the top of its wave
    dec (ix+E_Y)
    ret
.down:
    inc (ix+E_Y)
    ret
.there:
    ld (ix+E_STATE),0               ; and from here on it's as if it had just arrived
    ld (ix+E_TIMER),0
    ret

; the hero just landed on his belly. everybody on the ground nearby jumps in the air from
; fright and stays dazed for a bit.
;
; leeks are stuck in the ground and don't care, and whoever's flying doesn't notice.
Shockwave:
    ld ix,Entities
    ld b,MAX_ENTITIES
.loop:
    push bc
    ld a,(ix+E_TYPE)
    or a
    jr z,.next
    cp ET_NPC
    jr z,.friend
    cp ET_DARUMA+1
    jr nc,.next
    cp ET_LEEK                      ; rooted to the spot
    jr z,.next
    cp ET_ZABUTON                   ; up in the air
    jr z,.next
    cp ET_GYOZA
    jr z,.next
    ld a,(ix+E_STATE)
    cp ES_FLUNG
    jr nc,.next
    push ix
    pop iy
    ld bc,$2414                     ; 36 pixels to each side, 20 up or down
    ld a,(TabletCount)
    cp TABLETS_FLOP
    jr c,.near
    ld bc,$4820                     ; or 72, and 32. that's most of the screen
.near:
    call PlayerNear
    jr nc,.next
    ld (ix+E_STATE),ES_STUN
    ld a,50
    call DazeTime
    ld (ix+E_TIMER),a
    ld (ix+E_VY),$80
    ld (ix+E_VY+1),-3 & 255
.next:
    ld de,E_SIZE
    add ix,de
    pop bc
    djnz .loop
    ret
; friends jump too. it doesn't do anything, but how could we not.
.friend:
    bit EF_GROUND,(ix+E_FLAGS)
    jr z,.next
    push ix
    pop iy
    ld bc,$3014
    call PlayerNear
    jr nc,.next
    ld (ix+E_VY),0
    ld (ix+E_VY+1),-3 & 255
    jr .next

; ---------------------------------------------------------------- helpers
; is the hero close to the entity at iy? within b pixels across and c pixels down. carry =
; yes.
PlayerNear:
    ld l,(iy+E_X)
    ld h,(iy+E_XH)
    ld de,(PlX)
    or a
    sbc hl,de
    jr nc,.right
    call NegHL                      ; only the distance matters, not which side
.right:
    ld a,h
    or a
    ret nz                          ; 256 or more. (`or` cleared the carry, so this says no)
    ld a,l
    cp b
    ret nc
    ld a,(PlY)
    sub (iy+E_Y)
    jp p,.below
    neg
.below:
    cp c
    ret

; the same gravity as for the hero, for the entity at ix.
Gravity:
    ld l,(ix+E_VY)
    ld h,(ix+E_VY+1)
    ld de,GRAVITY
    add hl,de
    bit 7,h
    jr nz,.ok
    ld de,FALL_MAX
    call CompareHlDe
    jr c,.ok
    ex de,hl
.ok:
    ld (ix+E_VY),l
    ld (ix+E_VY+1),h
    ret

; a spot on the entity at ix: x + a and y + b, in de and c, ready for TileAt.
EntityPoint:
    add a,(ix+E_X)
    ld e,a
    ld a,(ix+E_XH)
    adc a,0
    ld d,a
    ld a,(ix+E_Y)
    add a,b
    ld c,a
    ret

; move it down, and let it land on whatever's there. EF_GROUND says if it's standing, and
; so do the flags: nz = it's on the ground.
;
; enemies only get one point under the middle of their feet. that's enough for them.
FallToFloor:
    call MoveY
    res EF_GROUND,(ix+E_FLAGS)
    bit 7,(ix+E_VY+1)
    jr nz,.air
    ld a,8
    ld b,16
    call EntityPoint
    call TileAt
    and SOLID|ONEWAY
    jr z,.air
    ld a,c                          ; how deep are its feet in the tile? at the very bottom
    and 7
    cp 7                            ; we don't count it
    jr nc,.air
    ld a,c
    and $F8
    sub 16
    ld (ix+E_Y),a
    xor a
    ld (ix+E_YF),a
    ld (ix+E_VY),a
    ld (ix+E_VY+1),a
    set EF_GROUND,(ix+E_FLAGS)
    or 1
    ret
.air:
    ld a,(ix+E_Y)                   ; fell out of the room
    or a
    jp m,.stay
    cp 72                           ; fell in a hole. good riddance
    jr c,.stay
    ld a,2
    call RemoveEntity
.stay:
    xor a
    ret

; walk at speed de, in the direction it's facing.
SetWalk:
    ex de,hl
    ld a,(ix+E_DIR)
    call NegIf
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    ret

; walk, and turn around at walls. carry = it turned around.
WalkWalls:
    call MoveX
    ld a,(ix+E_DIR)
    or a
    ld a,14                         ; look a little ahead of its front
    jr z,.front
    ld a,1
.front:
    ld b,10
    call EntityPoint
    call TileAt
    rra
    ret nc
; fall through

; other way!
TurnRound:
    ld a,(ix+E_DIR)
    xor 1
    ld (ix+E_DIR),a
    ld l,(ix+E_VX)
    ld h,(ix+E_VX+1)
    call NegHL
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    call MoveX
    scf
    ret

; walk, and turn around at walls and also at the end of a platform. we look at the floor
; just in front of its feet. if there isn't any, it changes its mind. enemies that walk
; off ledges look silly, and then they're gone and there's nothing to charge into.
WalkEdges:
    call WalkWalls
    ret c
    bit EF_GROUND,(ix+E_FLAGS)
    ret z
    ld a,(ix+E_DIR)
    or a
    ld a,12
    jr z,.front
    ld a,3
.front:
    ld b,18
    call EntityPoint
    call TileAt
    and SOLID|ONEWAY
    ret nz
    jr TurnRound

; turn towards the hero. comes back with the direction in a.
FaceHero:
    ld l,(ix+E_X)
    ld h,(ix+E_XH)
    ld de,(PlX)
    or a
    sbc hl,de
    ccf
    ld a,0
    rla
    ld (ix+E_DIR),a
    ret

; two pictures going back and forth. a = the first one (the second has to come right after
; it), b = which bit of the frame counter decides. 4 is a normal pace, 8 is slower.
Animate:
    ld c,a
    ld a,(FrameCount)
    and b
    ld a,c
    jr z,.first
    inc a
.first:
    ld (ix+E_SPR),a
    ret

; ---------------------------------------------------------------- the enemies
; for anything that doesn't need a routine. also comes in handy in tables for "ignore it".
UpdateNothing:
    ret

; onigiri: a rice ball in a bad mood. walks up and down, that's all it does. it's the
; first one you meet, so you can try things out on it.
UpdateOnigiri:
    ld de,$0090
    call SetWalk
    call Gravity
    call FallToFloor
    call WalkEdges
    ld a,SPR_ONIGIRI1
    ld b,4
    jr Animate

; soap: like the rice ball, but nearly three times as fast.
UpdateSoap:
    ld de,$0180
    call SetWalk
    call Gravity
    call FallToFloor
    call WalkEdges
    ld a,SPR_SOAP1
    ld b,4
    jr Animate

; salt shaker: turns towards you, ducks, hops, and throws salt at the top of the hop. the
; ducking is your warning. it counts to 54 and starts over:
;   40  ducks
;   45  hops
;   54  throws
UpdateShaker:
    call FaceHero
    call Gravity
    call FallToFloor
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 45
    jr z,.hop
    cp 54
    jr z,.throw
    cp 40
    ld a,SPR_SHAKER1
    jr c,.look
    inc a                           ; crouches before the hop
.look:
    ld (ix+E_SPR),a
    ret
.hop:
    ld (ix+E_VY),$40
    ld (ix+E_VY+1),-3 & 255
    ret
.throw:
    ld (ix+E_TIMER),0
    ld hl,$0180
    ld de,-$0300
    ld a,ET_SHOT
; fall through

; throw something: type a, with speed hl forwards and de down. it starts where the thrower
; is and goes the way he's facing.
ThrowShot:
    push de
    push hl
    ld e,(ix+E_X)
    ld d,(ix+E_XH)
    ld c,(ix+E_Y)
    call AddEntity
    pop hl
    pop de
    ret c
    ld a,(ix+E_DIR)
    call NegIf
    ld (iy+E_VX),l
    ld (iy+E_VX+1),h
    ld (iy+E_VY),e
    ld (iy+E_VY+1),d
    ret

; flying cushion. when a grand champion loses, the crowd throws their cushions into the
; ring. they really do that. these ones never came down.
;
; it floats back and forth and goes up and down on a wave. the wave comes from a table,
; because the z80 can't even multiply and we're not going to ask it for a sine.
UpdateZabuton:
    ld a,SPR_ZABUTON1
    ld b,8
    call Animate
    ld a,(ix+E_STATE)
    or a
    jp nz,ClimbBack
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    and 127
    call z,TurnRound                ; 128 frames one way, 128 back
    ld de,$00A0
    call SetWalk
    call MoveX
    ld a,(ix+E_TIMER)
    and 63
    ld hl,Wave64
    ld e,a
    ld d,0
    add hl,de
    ld a,(ix+E_B)                   ; E_B is the height it started at
    add a,(hl)
    ld (ix+E_Y),a
    ret

; one wave, 64 steps, 8 pixels up and 8 down.
Wave64:
    db 0,1,2,3,3,4,5,6,6,7,7,7,8,8,8,8,8,8,8,8,8,7,7,7,6,6,5,4,3,3,2,1
    db 0,-1,-2,-3,-3,-4,-5,-6,-6,-7,-7,-7,-8,-8,-8,-8,-8,-8,-8,-8,-8,-7,-7,-7,-6,-6,-5,-4,-3,-3,-2,-1

; rubber duck: sits still for half a second, then takes a big hop towards you.
UpdateDuck:
    call Gravity
    call FallToFloor
    jr z,.air
    ld (ix+E_SPR),SPR_DUCK1
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 14
    ret c
    ld (ix+E_TIMER),0
    call FaceHero
    ld (ix+E_VY),0
    ld (ix+E_VY+1),-4 & 255
    ld de,$0120
    jp SetWalk
.air:
    ld (ix+E_SPR),SPR_DUCK2
    jp WalkWalls

; leek: hides in the ground until you get close, shoots up, waves around, goes back down.
;
; it can't come up while it's recovering, so there's always time to get past. while it's
; partly in the ground we only draw the part that's above it (DrawEntities takes care of
; that).
UpdateLeek:
    ld a,(ix+E_STATE)
    ld hl,.states
    jp JumpTable
.states:
    dw .hidden,.rise,.stay,.sink
.hidden:
    ld a,(ix+E_B)                   ; 16 pixels too low = completely underground
    add a,16
    ld (ix+E_Y),a
    ld (ix+E_FLAGS),0
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 24                           ; give them a break between two visits
    ret c
    push ix
    pop iy
    ld bc,$2840                     ; 40 pixels to each side
    call PlayerNear
    ret nc
    call FaceHero
    ld (ix+E_STATE),1
    jp EntityDust
.rise:
    ld a,(ix+E_Y)
    sub 4
    ld (ix+E_Y),a
    cp (ix+E_B)
    ret nz
    ld (ix+E_STATE),2
    ld (ix+E_TIMER),0
    ret
.stay:
    ld a,SPR_LEEK1
    ld b,4
    call Animate
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 34
    ret c
    ld (ix+E_STATE),3
    ret
.sink:
    ld a,(ix+E_Y)
    add a,2
    ld (ix+E_Y),a
    sub 16
    cp (ix+E_B)
    ret nz
    ld (ix+E_STATE),0
    ld (ix+E_TIMER),0
    ret

; flying gyoza: hangs in the air, and if you get near it, swoops down at you and back up
; in one big curve.
;
; that curve is simpler than it looks. it starts off going down fast, and we push it up a
; little every frame. so it slows down, turns around and comes back up all by itself.
UpdateGyoza:
    ld a,SPR_GYOZA1
    ld b,4
    call Animate
    ld a,(ix+E_STATE)
    cp ST_CLIMB
    jp z,ClimbBack
    or a
    jr nz,.swoop
    call FaceHero
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)               ; bob in the air
    and 31
    add a,a
    ld hl,Wave64
    ld e,a
    ld d,0
    add hl,de
    ld a,(hl)
    sra a                           ; half the wave is plenty
    add a,(ix+E_B)
    ld (ix+E_Y),a
    ld a,(ix+E_TIMER)
    cp 30
    ret c
    ld (ix+E_TIMER),30
    push ix
    pop iy
    ld bc,$2C40
    call PlayerNear
    ret nc
    ld (ix+E_STATE),1
    ld (ix+E_VY),$80
    ld (ix+E_VY+1),3                ; down, 3.5 pixels a frame
    ld de,$0180
    jp SetWalk
.swoop:                             ; down and up again in one long curve
    ld l,(ix+E_VY)
    ld h,(ix+E_VY+1)
    ld de,-$0028                    ; that's the push
    add hl,de
    ld (ix+E_VY),l
    ld (ix+E_VY+1),h
    call MoveX
    call MoveY
    ld a,(ix+E_VY+1)
    rla
    ret nc
    ld a,(ix+E_Y)
    cp (ix+E_B)                     ; back at its old height? then back to hanging around
    jp p,.stillup
    ld a,(ix+E_B)
    ld (ix+E_Y),a
    ld (ix+E_STATE),0
    ld (ix+E_TIMER),0
.stillup:
    ret

; daruma: a round doll that rolls towards you. it speeds up slowly and has a hard time
; stopping, so you can make it roll right past you.
;
; they're too round to charge, so you have to sit on them. (real ones are made so they
; always get back up when you knock them over.)
UpdateDaruma:
    call Gravity
    call FallToFloor
    call FaceHero
    or a
    ld de,$0010                     ; push it a little in our direction, every frame
    jr z,.push
    ld de,-$0010
.push:
    ld l,(ix+E_VX)
    ld h,(ix+E_VX+1)
    add hl,de
    ld a,h                          ; not faster than 1.5 pixels a frame, either way
    bit 7,h
    jr nz,.neg
    cp 1
    jr c,.ok
    jr nz,.clamp
    ld a,l
    cp $80
    jr c,.ok
.clamp:
    ld de,-$0020                    ; too fast: ease off again
    jr .ease
.neg:
    cp -2 & 255
    jr c,.clampneg
    jr nz,.ok
    ld a,l
    cp $80
    jr nc,.ok
.clampneg:
    ld de,$0020
.ease:
    add hl,de
.ok:
    ld (ix+E_VX),l
    ld (ix+E_VX+1),h
    call MoveX
    ld a,(ix+E_VX+1)                ; bounce off walls
    rla
    ld a,14
    jr nc,.front
    ld a,1
.front:
    ld b,10
    call EntityPoint
    call TileAt
    rra
    call c,TurnRound
    ld a,SPR_DARUMA1
    ld b,4
    jp Animate

; ---------------------------------------------------------------- shots
; salt, tears and whatever the crab is frying: flies in an arc and pops when it hits
; something solid.
UpdateShot:
    call Gravity
    call MoveX
    call MoveY
    ld a,(ix+E_Y)
    or a
    ret m                           ; above the screen there's nothing to hit
    ld a,8
    ld b,5
    call EntityPoint
    call TileAt
    rra
    jr c,.hit
    ld a,(ix+E_Y)
    cp 64
    ret c
    xor a
    jp RemoveEntity

; it hit something. if that's a grudge, and it's our salt, the grudge is gone. other people's
; salt doesn't count, they don't mean it.
.hit:
    ld a,(ix+E_TYPE)
    cp ET_SALT
    jp nz,PopEntity
    ld hl,(TilePtr)
    ld a,(hl)
    cp TILE_GRUDGE
    jp nz,PopEntity
    push ix
    call BreakStack
    pop ix
    jp PopEntity

; our own salt. flies the same way, but it looks for enemies on the way. whoever gets hit
; is dazed for two seconds. except leeks. we don't know what it is with leeks and salt,
; but they go flying.
UpdateSalt:
    call UpdateShot
    ld a,(ix+E_TYPE)
    or a
    ret z
    ld iy,Entities
    ld b,MAX_ENTITIES
.other:
    ld a,(iy+E_TYPE)
    or a
    jr z,.next
    cp ET_BIGDUCK                   ; the big duck has his own rules
    jp z,SaltTheDuck
    cp ET_DARUMA+1
    jr nc,.next
    ld a,(iy+E_STATE)
    cp ES_FLUNG
    jr nc,.next
    ld a,(ix+E_X)
    sub (iy+E_X)
    add a,11
    cp 23
    jr nc,.next
    ld a,(ix+E_Y)
    sub (iy+E_Y)
    add a,7
    cp 23
    jr nc,.next
    ld a,(iy+E_TYPE)                ; leeks just hate it
    cp ET_LEEK
    jr z,.fling
    ld (iy+E_STATE),ES_STUN
    ld a,60
    call DazeTime
    ld (iy+E_TIMER),a
    ld (iy+E_VY),0
    ld (iy+E_VY+1),-3 & 255
    jp PopEntity
.fling:
    push ix
    push iy
    pop ix
    xor a
    ld (PlCombo),a
    call Fling
    pop ix
    jp PopEntity
.next:
    ld de,E_SIZE
    add iy,de
    djnz .other
    ret

; the big duck's bubbles: follow you up and down, but slowly, and pop by themselves after
; a while.
UpdateBubble:
    call MoveX
    inc (ix+E_TIMER)
    ld a,(ix+E_TIMER)
    cp 110
    jp nc,PopEntity
    and 1
    ret nz
    ld a,(PlY)
    add a,5
    cp (ix+E_Y)
    ret z
    jp m,.up
    inc (ix+E_Y)
    ret
.up:
    dec (ix+E_Y)
    ret

; the shockwave from something heavy landing. runs along the floor until it hits a wall.
; it's low, so jump over it.
UpdateWave:
    call MoveX
    ld a,(ix+E_VX+1)
    rlca
    and 1
    ld (ix+E_DIR),a
    ld a,8
    ld b,4
    call EntityPoint
    call TileAt
    rra
    ret nc
    jp PopEntity

; friends don't do much, they just look at you, and hop if you belly flop next to them. who
; it is (E_A) decides which picture we use.
;
; some of them aren't there from the start. the bosses move into the yard after you've
; beaten them, and the statue has to be paid for.
UpdateNpc:
    ld a,(ix+E_A)
    ld b,1
    cp 7                            ; daruma, after the first boss
    jr z,.boss
    cp 24
    jr c,.here                      ; everybody else below 24 lives here
    cp 27
    jr z,.statue
    sub 22                          ; 24 is the duck and comes after the second one, and so on
    ld b,a
.boss:
    ld a,(Progress)
    cp b
    jr nc,.here
.gone:
    ld a,2
    jp RemoveEntity
.statue:
    ld a,(Statue)
    or a
    jr z,.gone
.here:
    call Gravity
    call FallToFloor
    ld a,(ix+E_A)                   ; look depends on who it is
    ld hl,NpcLooks
    ld e,a
    ld d,0
    add hl,de
    ld a,(hl)
    ld (ix+E_SPR),a
    jp FaceHero

; ---------------------------------------------------------------- particles
; a little picture that hangs around for a moment and goes away: dust, stars, coins.
; nothing in the game depends on them, so if there's no room we just overwrite one.
; nobody's counting the dust.
;
; a = sprite, de = x, c = y, b = how many frames. bc and de come back unharmed.
AddParticle:
    push hl
    push bc
    push de
    push af
    ld hl,Particles
    ld de,8
    ld b,MAX_PARTICLES
.find:
    ld a,(hl)
    or a
    jr z,.free
    add hl,de
    djnz .find
    ld hl,Particles                 ; full: replace the first
.free:
    pop af
    pop de
    pop bc
    push bc
    ld (hl),b                       ; life
    inc hl
    ld (hl),a                       ; sprite
    inc hl
    ld (hl),e
    inc hl
    ld (hl),d
    inc hl
    ld (hl),c
    pop bc
    pop hl
    ret

; count them down. dust changes to a thinner picture for its last few frames, and coins
; float up.
UpdateParticles:
    ld hl,Particles
    ld b,MAX_PARTICLES
.loop:
    push hl
    ld a,(hl)
    or a
    jr z,.next
    dec (hl)
    inc hl
    ld a,(hl)
    cp SPR_PUFF1
    jr nz,.other
    dec hl
    ld a,(hl)
    inc hl
    cp 4
    jr nc,.next
    ld (hl),SPR_PUFF2               ; dust breaks up at the end
    jr .next
.other:
    cp SPR_YEN
    jr nz,.next
    inc hl                          ; coins float upwards
    inc hl
    inc hl
    dec (hl)
    dec (hl)
.next:
    pop hl
    ld de,8
    add hl,de
    djnz .loop
    ret

; ---------------------------------------------------------------- drawing
; draw sprite a at a place in the room (x = hl, y = e). we take the camera off and hand it
; to DrawSprite. d bit 0 = facing left.
DrawInRoom:
    push de
    ld de,(CamX)
    or a
    sbc hl,de
    pop de
    push ix
    call DrawSprite
    pop ix
    ret

; the same for the big guys. a sprite can only be 16 wide, so a boss is two of them side
; by side. facing left we have to swap the halves around as well, or he'd be looking at
; his own back.
DrawWide:
    bit 0,d
    jr z,.normal
    inc a                           ; mirrored: the halves change places
.normal:
    push af
    push hl
    push de
    call DrawInRoom
    pop de
    pop hl
    pop af
    inc a
    bit 0,d
    jr z,.second
    sub 2
.second:
    ld bc,16
    add hl,bc
    jr DrawInRoom

; draw everybody.
DrawEntities:
    ld ix,Entities
    ld b,MAX_ENTITIES
.loop:
    push bc
    ld a,(ix+E_TYPE)
    or a
    jr z,.next
    ld a,(ix+E_FLASH)               ; blink when hit
    and 2                           ; just got hit: skip him every other moment, so he blinks
    jr nz,.next
    ld a,(ix+E_TYPE)
    cp ET_LEEK
    jr nz,.noclip
    ld a,(ix+E_STATE)
    cp ES_FLUNG
    jr z,.noclip
    ld a,(ix+E_B)                   ; leeks get cut off at ground level
    add a,16
    ld (ClipY),a
.noclip:
    ld l,(ix+E_X)
    ld h,(ix+E_XH)
    ld e,(ix+E_Y)
    ld d,(ix+E_DIR)
    ld a,(ix+E_TYPE)
    cp ET_TOWER
    jr z,.tower
    cp ET_SLAB                      ; slabs and bosses are two sprites wide
    ld a,(ix+E_SPR)
    jr nc,.big
.narrow:
    call DrawInRoom
    jr .done
.big:
    ld b,a
    ld a,(ix+E_TYPE)
    cp ET_PURSE                     ; except the bag of money, which came later
    ld a,b
    jr z,.narrow
    call DrawWide
.done:
    ld a,64                         ; back to no cutting
    ld (ClipY),a
.next:
    ld de,E_SIZE
    add ix,de
    pop bc
    djnz .loop
    ret
.tower:
    call DrawTower
    jr .done

; draw the dust.
DrawParticles:
    ld hl,Particles
    ld b,MAX_PARTICLES
.loop:
    push bc
    push hl
    ld a,(hl)
    or a
    jr z,.next
    inc hl
    ld a,(hl)
    inc hl
    ld e,(hl)
    inc hl
    ld d,(hl)
    inc hl
    ld c,(hl)
    ex de,hl
    ld e,c
    ld d,0
    call DrawInRoom
.next:
    pop hl
    ld de,8
    add hl,de
    pop bc
    djnz .loop
    ret

; draw the hero. he blinks for a while after getting hurt, so you can see nothing can
; touch him. and over his head there's a little arrow bobbing if he's at a door, or a speech
; bubble if there's somebody to talk to.
DrawPlayer:
    ld a,(PlInvuln)                 ; blink after being hurt
    and 2
    jr z,.show
    ld a,(PlState)
    or a
    ret z
.show:
    ld hl,(PlX)
    ld a,(PlY)
    ld e,a
    ld a,(PlDir)
    ld d,a
    ld a,(Player+E_SPR)
    call DrawInRoom
    ld a,(NearIcon)                 ; arrow or bubble over his head?
    or a
    ret z
    ld hl,(PlX)
    ld a,(FrameCount)               ; one pixel up and down, every 8 frames
    rrca
    rrca
    rrca
    and 1
    ld b,a
    ld a,(PlY)
    sub 10
    sub b
    ld e,a
    ld d,0
    ld a,(NearIcon)
    jp DrawInRoom
