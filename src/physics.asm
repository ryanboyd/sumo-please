; ============================================================================
; physics.asm - moving things, and what the hero bumps into
;
; we never check whole shapes against each other. we just look at a few single points
; around the hero: three on the side he's moving to, two under his feet, two above his
; head, and five in the middle of him for spikes and coins. every point is one call to
; TileAt.
;
; his picture is 16x16, but for walls he's only 10 wide (from 3 to 12). that's on purpose:
; it lets him fit between things he looks too big for, and people never complain about
; that. they do complain about the opposite.
; ============================================================================

; x = x + speed, for whoever ix points at. x is a 24 bit number (two bytes of pixels, one
; of fractions) and the speed only 16, so if it's negative we have to carry the minus sign
; over.
MoveX:
    ld l,(ix+E_XF)
    ld h,(ix+E_X)
    ld c,(ix+E_XH)
    ld e,(ix+E_VX)
    ld d,(ix+E_VX+1)
    ld a,d
    rla
    sbc a,a                         ; turns the carry into 0 or $FF
    add hl,de
    adc a,c
    ld (ix+E_XF),l
    ld (ix+E_X),h
    ld (ix+E_XH),a
    ret

; the same for y, which is only 16 bits. rooms aren't that tall.
MoveY:
    ld l,(ix+E_YF)
    ld h,(ix+E_Y)
    ld e,(ix+E_VY)
    ld d,(ix+E_VY+1)
    add hl,de
    ld (ix+E_YF),l
    ld (ix+E_Y),h
    ret

; a spot on the hero: x + a and y + b, in de and c, ready for TileAt.
PlayerPoint:
    ld hl,(PlX)
    add a,l
    ld e,a
    ld a,h
    adc a,0
    ld d,a
    ld a,(PlY)
    add a,b
    ld c,a
    ret

; move him for one frame, and deal with whatever he runs into.
;
; first sideways, then up and down, one after the other. if you do both at once, you can't
; tell whether he hit the side of a block or landed on top of it, and he ends up hanging
; off corners.
PlayerMove:
    ld ix,Player
    ld hl,(PlVx)
    ld a,h
    ld (MoveSide),a                 ; write down which way he's going...
    or l
    ld (MoveAny),a                  ; ...and whether he's moving at all
    call RideBelt                   ; the sushi belt can push him as well
    call MoveX
    ld hl,(PlX)                     ; keep him inside the room
    bit 7,h
    jr z,.notlow
    ld hl,0
    ld (PlX),hl
.notlow:
    ex de,hl
    ld hl,(CamMax)
    ld bc,80                        ; the furthest right he can stand: the last screen + 80
    add hl,bc
    call CompareHlDe
    jr nc,.nothigh
    ld (PlX),hl
.nothigh:
    ld a,(MoveAny)
    or a
    call nz,CheckWalls
    call MoveY
    ld a,(PlVy+1)
    rla
    jp nc,CheckFloor                ; going down (or standing, which is falling but slowly)
    ld hl,PlFlags
    res EF_GROUND,(hl)
    call CheckCeiling               ; going up
    jp TouchTiles

; standing on a conveyor belt moves him one pixel per frame. he can walk against it.
RideBelt:
    ld a,(PlFlags)
    bit EF_GROUND,a
    ret z
    ld hl,(PlX)
    ld a,(PlFloor)
    cp TILE_BELT_R
    jr z,.right
    cp TILE_BELT_L
    ret nz
    dec hl
    ld a,$FF
    jr .set
.right:
    inc hl
    xor a
.set:
    ld (PlX),hl
    ld hl,MoveAny                   ; if he's standing still we have to say which way he's going
    inc (hl)                        ; now, so CheckWalls knows which side to check
    dec (hl)
    ret nz                          ; he is walking: his own direction counts
    inc (hl)
    ld (MoveSide),a
    ret

; did he walk into something? we try three points on the front of him: head, belly and
; feet. if he only had one point, he'd get half stuck in things.
CheckWalls:
    ld a,(MoveSide)
    rla
    ld a,12                         ; the front is at 12 when going right, and at 3 when left
    jr nc,.edge
    ld a,3
.edge:
    ld b,2
    call PlayerPoint
    call HitWall
    jr c,.blocked
    ld a,c
    add a,6
    ld c,a
    call HitWall
    jr c,.blocked
    ld a,c
    add a,6
    ld c,a
    call HitWall
    ret nc
; yep. put him right up against the wall, and stop. a charge into a wall ends in a bonk.
.blocked:
    ld a,e                          ; line him up with the face of the wall
    and $F8                         ; the left edge of the tile he's in
    ld e,a
    ld hl,-13
    ld a,(MoveSide)
    rla
    jr nc,.snap
    ld hl,5
.snap:
    add hl,de
    ld (PlX),hl
    xor a
    ld (Player+E_XF),a
    ld hl,0
    ld (PlVx),hl
    ld a,(PlState)
    cp PS_CHARGE
    ret nz
    jp Bonk

; is this spot (de, c) a wall? carry = yes.
;
; if he's charging and it's something that breaks, we break it and say "no wall here", and
; he goes right through without slowing down. that's the best part of the whole game.
HitWall:
    call TileAt
    rra                             ; SOLID is the lowest bit
    ret nc
    ld hl,(TilePtr)
    ld a,(hl)
    cp TILE_GATE
    jr z,.gate
    ld a,(PlState)
    cp PS_CHARGE
    scf
    ret nz
    ld hl,(TilePtr)
    ld a,(hl)
    cp TILE_IRON                    ; iron only breaks with hot sauce
    jr nz,.bale
    ld a,(Progress)
    cp 3
    ret c
    jr .smash
.bale:
    ld l,a
    ld h,TileAttr>>8
    bit B_BREAK_CHARGE,(hl)
    scf
    ret z
.smash:
    push bc
    push de
    call BreakTile
    ld a,3
    ld (ShakeTimer),a
    pop de
    pop bc
    or a                            ; carry off = nothing there (any more)
    ret
; a gate for important people. it has no handle, and charging it doesn't help. but if a
; yokozuna walks up to it, it just gets out of the way. that's what dignity is for.
.gate:
    ld a,(Progress)
    cp 4
    ret c
    push bc
    push de
    call BreakStack
    pop de
    pop bc
    or a
    ret

; bumping his head. two points at the top of him.
;
; a crate breaks when he jumps into it from below. it still stops him, so it takes one jump to
; break it and another one to get through. without this you could flop through a single crate
; into a pit and never get out again, because a hole of one tile is exactly as wide as his head
; and you'd have to stand on the right pixel. we always try both points, so he breaks two crates
; at once if he's under two.
CheckCeiling:
    ld a,(PlY)
    inc a
    ret m                           ; he's above the screen, there's nothing to bump into up there
    ld a,4
    ld b,1
    call PlayerPoint
    call .head
    push af
    ld a,11
    ld b,1
    call PlayerPoint
    call .head
    pop hl                          ; what the first point said. we need both, and neither of
    or h                            ; them may get lost
    ret z
    ld a,c
    or 7                            ; put his head right under the tile
    ld (PlY),a
    xor a
    ld (Player+E_YF),a
    ld hl,0
    ld (PlVy),hl
    ret
; is there something solid at this spot (de, c)? a = 0 means no. c comes back unharmed.
.head:
    call TileAt
    bit B_BREAK_FLOP,a
    jr z,.hard
    push bc
    call BreakTile
    pop bc
    ld a,SOLID                      ; it's gone, but he did hit it
.hard:
    and SOLID
    ret

; the most important one: is there anything under his feet? we look at two points, one for
; each foot, so he can stand on an edge with one of them hanging out.
CheckFloor:
    ld a,(PlY)
    add a,16
    jp m,.maybehigh
    cp 72+16                        ; way below the screen: he fell in a hole
    jp nc,FellDown
.look:
    ld a,4
    ld b,16
    call PlayerPoint
    call Floor
    jr c,.landed
    ld a,11
    ld b,16
    call PlayerPoint
    call Floor
    jr c,.landed
.air:
    ld hl,PlFlags
    res EF_GROUND,(hl)
    jp TouchTiles
.maybehigh:                         ; y + 16 is negative: far above the room
    jr .air
; he's standing on something. line him up with the top of it, stop falling, and hand back
; everything he used up in the air.
.landed:
    ld hl,(TilePtr)
    ld a,(hl)
    ld (PlFloor),a                  ; we want to know what it is: wet, a drum, a belt...
    ld a,c
    and $F8
    sub 16
    ld (PlY),a
    xor a
    ld (Player+E_YF),a
    ld (PlAnim),a
    ld hl,0
    ld (PlVy),hl
    ld hl,PlFlags
    set EF_GROUND,(hl)
    ld a,COYOTE_FRAMES              ; from now on it's okay to jump a bit late
    ld (PlCoyote),a
    ld a,1
    ld (PlAirCharge),a              ; air charge and double jump are ready again
    ld (PlAirJump),a
    ld a,(Stars)
    inc a                           ; all eight stars? ($FF + 1 = 0) then he's wearing the golden
    jr nz,.nobelt                   ; belt, and 200 hops are as good as no limit at all
    ld a,200
    ld (PlAirJump),a
.nobelt:
    ld a,(PlFloor)
    cp TILE_DRUM                    ; a drum? off he goes
    jr z,.drum
    ld a,(PlState)
    cp PS_FLOP                      ; did he come down belly first?
    jr z,.thud
    ld a,(FrameCount)               ; every 8 frames we remember where he is, in case he falls
    and 7                           ; in a hole later
    jp nz,TouchTiles
    ld a,(PlFloor)
    ld l,a
    ld h,TileAttr>>8
    bit B_SOLID,(hl)                ; only on real ground, thin platforms are too close to holes
    jp z,TouchTiles
    ld hl,(PlX)
    ld (SafeX),hl
    ld a,(PlY)
    ld (SafeY),a
    jp TouchTiles
; drums throw him higher than anything else, every time, whether he wants to or not.
.drum:
    ld hl,DRUM_SPEED
    call Launch
    ld a,4
    ld (ShakeTimer),a
    jp PlayerDust
; the belly flop lands. everything shakes, and everybody nearby gets to know about it.
.thud:
    ld a,PS_SQUASH
    ld (PlState),a
    ld a,9
    ld (PlTimer),a
    ld (ShakeTimer),a
    call PlayerDust
    call Shockwave
    ld ix,Player
    jp TouchTiles

; can he stand on this spot (de, c)? carry = yes.
;
; solid things: always, except for a crate when he's belly flopping, which breaks and lets
; him keep on falling. you can go through a whole stack like that.
;
; thin platforms: only if he's coming from above. we can tell from how deep his feet are
; in the tile. if it's further in than he falls in one frame, he must have come from the
; side or from below, so he's not standing on it.
Floor:
    call TileAt
    ret z                           ; nothing at all
    ld b,a
    rra                             ; bit 0: SOLID
    jr nc,.thin
    bit B_BREAK_FLOP,b
    scf
    ret z
    ld a,(PlState)
    cp PS_FLOP
    scf
    ret nz
    push bc                         ; a flop goes straight through crates
    push de
    call BreakTile
    pop de
    pop bc
    or a
    ret
.thin:
    rra                             ; bit 1: ONEWAY
    ret nc
    ld a,(PlVy+1)                   ; thin platforms: only from above
    add a,2
    ld b,a
    ld a,c
    and 7
    cp b                            ; carry = his feet went past the top edge just now
    ret

; fell in a hole. it costs a rice ball and puts him back where he last stood on solid
; ground. we don't send him back to the start of the room, falling down is punishment
; enough.
FellDown:
    ld hl,(SafeX)
    ld (PlX),hl
    ld a,(SafeY)
    ld (PlY),a
    xor a
    ld (PlInvuln),a                 ; no hiding behind the blinking, this one counts
    ld hl,0
    ld (PlVx),hl
    call HurtPlayer
    ld hl,0
    ld (PlVx),hl
    ret

; things that matter when he touches them, not when he stands on them. spikes get one
; point (down in the middle of him, so brushing past one is okay), things to pick up get
; four, because nobody ever got annoyed at picking up a coin too easily.
TouchTiles:
    ld a,8
    ld b,13
    call PlayerPoint
    call TileAt
    bit B_HURT,a
    jr z,.safe
    call HurtPlayer
    ld a,(PlState)
    cp PS_DEAD
    ret z
    ld hl,-$0440                    ; spikes make him hop, so he isn't stuck in there
    ld (PlVy),hl
    ret
.safe:
    ld a,3
    ld b,4
    call .pick
    ld a,12
    ld b,4
    call .pick
    ld a,3
    ld b,12
    call .pick
    ld a,12
    ld b,12
STAR_PRIZE       equ 40             ; yen for a gold star
; is there something to take at this spot? then take it off the map, and see what it was.
.pick:
    call PlayerPoint
    call TileAt
    bit B_PICKUP,a
    ret z
    ld hl,(TilePtr)
    ld a,(hl)
    push af
    push de
    push bc
    xor a
    call SetTile
    pop bc
    pop de
    ld a,e                          ; put a sparkle where it was
    and $F8
    sub 4
    ld e,a
    jr nc,.nb
    dec d
.nb:
    ld a,c
    and $F8
    ld c,a
    pop af
    cp TILE_FOOD                    ; not food and not a tablet? then it's a coin
    jr z,.food
    cp TILE_TABLET
    jr z,.tablet
    cp TILE_STAR
    jr z,.star
    ld a,SPR_YEN
    ld b,10
    call AddParticle
    ld a,1
    jp AddCoins
; one rice ball back, if he's missing any.
.food:
    ld hl,MaxHp
    ld a,(PlHp)
    cp (hl)
    jr nc,.full
    inc a
    ld (PlHp),a
.full:
    ld a,SPR_STAR
    ld b,14
    jp AddParticle
; a tablet! remember it forever, strike a pose, and say something about it.
.tablet:
    call TabletBit
    ld hl,Tablets
    or (hl)
    ld (hl),a
    ld a,SPR_P_WIN
    ld (Player+E_SPR),a
    call CountTablets
    ld (TalkNumber),a
    ld a,TXT_TABLET
    call Dialog
    ld a,(TabletCount)              ; every second one teaches him something
    srl a
    call nc,TabletLesson
    ld ix,Player
    ret
; a gold star! the same thing again, but it's worth some money, and every one of them comes with
; its own remark. STAR0 in the text is the one in the first level, and so on.
.star:
    call StarBit
    push af
    ld hl,Stars
    or (hl)
    ld (hl),a
    ld a,SPR_P_WIN
    ld (Player+E_SPR),a
    ld a,STAR_PRIZE
    call AddYen
    call CountStars
    ld (TalkNumber),a
    ld a,TXT_STAR
    call Dialog
    pop bc                          ; b = this one's bit. count how far it is to the right, and
    ld a,TXT_STAR0-1                ; that's its number
.which:
    inc a
    srl b
    jr nc,.which
    call Dialog
    ld a,(Stars)
    inc a
    ld a,TXT_BELT                   ; and that was all of them?
    call z,Dialog
    ld ix,Player
    ret

; what did he learn? a = half the number of tablets it took, 1 to 4.
TabletLesson:
    add a,TXT_LESSON1-1
    jp Dialog
