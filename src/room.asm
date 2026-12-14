; ============================================================================
; room.asm - loading rooms, the camera, and looking things up in the map
;
; a room is 8 tiles high and up to 250 wide. the screen shows 12 tiles of it. in memory
; it's one byte per tile, column by column from the top, so a tile's address is MAP +
; column * 8 + row. that makes the math really cheap, and it's the whole reason rooms are
; 8 high and don't scroll up and down.
; ============================================================================

; back to the stable. this only says where we want to go, the main loop does the actual
; moving at the end of the frame.
GoHome:
    ld a,ROOM_HUB
    ld (NextRoom),a
    ld a,$FF                        ; use the room's own start position
    ld (NextCol),a
    ret

; load the room in NextRoom and put the hero at NextCol/NextRow.
;
; it's a long one but there's nothing clever in here: unpack the room, copy the doors and
; the spawn list, wipe everything that's left over from the last room, place the hero,
; draw the background, and bring in whoever's on the first screen.
LoadRoom:
    ld a,(NextRoom)
    ld (Room),a
    ld l,a
    ld h,0
    add hl,hl                       ; every room has two addresses in RoomTable: its details
    add hl,hl                       ; and its map. so 4 bytes per room
    ld de,RoomTable
    add hl,de
    push hl
    call ReadWord
    ld de,TextBuf
    call Unpack                     ; the details go to TextBuf, we sort them out below
    pop hl
    inc hl
    inc hl
    call ReadWord
    push hl
    ld hl,MAP                       ; clear the whole map, so there's nothing but sky to the
    ld de,MAP+1                     ; right of a short room
    ld bc,2047
    ld (hl),0
    ldir
    pop hl
    ld de,MAP
    call Unpack

    ; now the details. levels.py writes them in this order: theme, width, start column, start
    ; row, number of doors, the doors, number of spawns, the spawns.
    ld hl,TextBuf
    ld de,RoomTheme                 ; theme, width, start column, start row
    ld bc,4
    ldir
    ld a,(hl)
    inc hl
    ld (DoorCount),a
    or a
    jr z,.nodoors
    ld c,a                          ; 5 bytes per door, so * 5
    add a,a
    add a,a
    add a,c
    ld c,a
    ld b,0
    ld de,Doors
    ldir
.nodoors:
    ld a,(hl)
    inc hl
    ld (SpawnCount),a
    or a
    jr z,.nospawns
    ld b,a
    ld de,Spawns
.spawn:
    xor a                           ; each spawn gets a state in front: 0 = hasn't shown up yet
    ld (de),a
    inc de
    push bc
    ld bc,4                         ; then column, row, type and extra from the room's data
    ldir
    pop bc
    djnz .spawn
.nospawns:
    xor a
    ld (SpawnNext),a
    ld (BossHp),a
    ld (HitStop),a
    ld (ShakeTimer),a
    ld (NearIcon),a
    ld (Bout),a                     ; a tournament always starts from the first bout
    ld (RingLive),a
    ld (RingRecord),a
    ld a,BOUT_BREAK
    ld (RingTimer),a
    xor a
    ; wipe particles and entities. they're next to each other, so it's one sweep.
    ld hl,Particles
    ld de,Particles+1
    ld bc,MAX_PARTICLES*8+MAX_ENTITIES*E_SIZE-1
    ld (hl),a
    ldir

    call ShutDoors
    call HangStars
    call CountTablets
    call TabletBit                  ; did we already find the tablet in here?
    ld hl,Tablets
    and (hl)
    ld a,TILE_TABLET
    call nz,TakeAway
    call StarBit                    ; and the star?
    ld hl,Stars
    and (hl)
    ld a,TILE_STAR
    call nz,TakeAway

; the hero. we wipe everything about him except his rice balls.
    ld a,(PlHp)
    push af
    ld hl,Player                    ; his state and the counters after it
    ld de,Player+1
    ld bc,E_SIZE+9-1
    ld (hl),0
    ldir
    pop af
    ld (PlHp),a
    ld hl,NextCol                   ; did the door say where he should come out?
    ld a,(hl)
    cp $FF
    jr nz,.given
    ld hl,StartCol                  ; no? then the room's own starting point
.given:
    ld a,1                          ; a fresh start: nobody's hurt him in here yet
    ld (CleanSoFar),a
    ld a,(hl)
    ld (EntryCol),a
    inc hl
    ld c,(hl)                       ; the row his feet are in
    ld l,a
    ld h,0
    add hl,hl                       ; column * 8 - 4: his sprite is 16 wide and a tile is 8,
    add hl,hl
    add hl,hl
    ld de,-4                        ; so this puts his middle on the tile
    add hl,de
    bit 7,h
    jr z,.xok
    ld hl,0                         ; don't start outside the room
.xok:
    ld (PlX),hl
    ld (SafeX),hl                   ; this is a safe spot too, for now
    ld a,c                          ; y = (row + 1) * 8 - 16
    add a,a
    add a,a
    add a,a
    sub 8                           ; feet on the bottom of that tile, and he's 16 tall
    ld (PlY),a
    ld (SafeY),a
    ld a,$FF
    ld (NextRoom),a
    ld (Player+E_SPAWN),a
    ld a,SPR_P_STAND
    ld (Player+E_SPR),a

    ld a,(RoomWidth)                ; the camera stops when the last 12 columns are in view
    sub 12
    ld l,a
    ld h,0
    add hl,hl
    add hl,hl
    add hl,hl
    ld (CamMax),hl
    call CameraTarget
    ld (CamX),hl
    call DrawAllRings               ; slow, but the curtain's closed
    call PlacePurse                 ; did he drop his money in here?
    ld b,MAX_SPAWNS/8               ; SpawnNearby does 8 at a time, so call it often enough
.look:
    push bc
    call SpawnNearby
    pop bc
    djnz .look
    ret

; put boards and a padlock on every door he can't use yet, so you can see it from far away
; and don't have to try them all.
;
; the map has open doors in it. we look up how many bosses each one needs, and if he hasn't
; beaten that many, we swap the lower two rows of it for the shut ones. they're in the same
; order in art/tiles.txt, so it's one addition per tile.
ShutDoors:
    ld a,(DoorCount)
    or a
    ret z
    ld b,a
    ld hl,Doors
.door:
    push bc
    ld d,(hl)                       ; column
    inc hl
    ld e,(hl)                       ; row
    inc hl
    ld c,(hl)                       ; the room behind it
    inc hl
    inc hl                          ; (and where you come out, but that doesn't matter here)
    inc hl
    push hl
    ld b,0
    ld hl,RoomNeeds
    add hl,bc
    ld a,(Progress)
    cp (hl)
    jr nc,.next                     ; he's beaten enough, leave it open
    ld l,d                          ; start one to the left and one up from the mark. the
    dec l                           ; map goes column by column, 8 bytes each
    ld h,0
    add hl,hl
    add hl,hl
    add hl,hl
    ld d,h
    dec e
    ld a,l                          ; (l is a multiple of 8, so adding the row can't carry)
    or e
    ld l,a
    ld de,MAP
    add hl,de
    ld b,3                          ; three columns...
.column:
    ld c,2                          ; ...two tiles in each
.tile:
    ld a,(hl)
    sub TILE_DOOR+3                 ; is it really a piece of a door? something else may
    cp 6                            ; be standing in front of it
    jr nc,.skip
    add a,TILE_DOOR_SHUT
    ld (hl),a
.skip:
    inc hl
    dec c
    jr nz,.tile
    ld de,6                         ; on to the next column
    add hl,de
    djnz .column
.next:
    pop hl
    pop bc
    djnz .door
    ret

; look for tile a on the map, and take it away. there's only one of it.
TakeAway:
    ld hl,MAP
    ld bc,2048
    cpir                            ; (cpir searches for a byte. it's as close as a z80 gets
    ret nz                          ; to having a standard library)
    dec hl
    ld (hl),0
    ret

; every level has a gold star that you can only get with a move from later on. nobody's going to
; remember all that, so at home there are two little stars over each door, one for each level
; behind it. black = got it, outline = you could get it now, faint = you can't yet.
;
; doors 1 to 4 come first in the list, and stars 1 and 2 are behind door 1, and so on.
HangStars:
    ld a,(Room)
    cp ROOM_HUB
    ret nz
    ld hl,Doors
    ld de,StarNeeds                 ; how many bosses it takes before he knows the right move
    ld a,(Stars)
    ld c,a
    ld b,8
.star:
    push hl
    ld a,(hl)                       ; the door's column
    bit 0,b
    jr nz,.right
    sub 2                           ; the first star goes to the left of it, the second one to
.right:                             ; the right
    inc a
    ld l,a
    ld h,0
    add hl,hl
    add hl,hl
    add hl,hl
    push de
    ld de,MAP+3                     ; row 3, right above the door
    add hl,de
    pop de
    ld (hl),TILE_STAR_GOT
    srl c                           ; carry = he has this one
    jr c,.next
    ld a,(de)
    dec a
    push hl
    ld hl,Progress
    cp (hl)                         ; carry = beaten enough
    pop hl
    ld (hl),TILE_STAR_CAN
    jr c,.next
    ld (hl),TILE_STAR_NOT
.next:
    inc de
    pop hl
    bit 0,b                         ; done with this door? on to the next one
    jr z,.same
    ld a,5
    add a,l
    ld l,a
    jr nc,.same
    inc h
.same:
    djnz .star
    ret

; a = which bit in Stars belongs to this room. 0 = there's no star in here.
StarBit:
    ld de,RoomStars
    jr RoomBit
; the same for Tablets.
TabletBit:
    ld de,RoomTablets
RoomBit:
    ld a,(Room)
    ld l,a
    ld h,0
    add hl,de
    ld a,(hl)
    ret

; hl = where the camera would like to be.
;
; it doesn't put him in the middle. we show more of the side he's facing, since that's
; where the surprises come from. x - 30 when he looks right, x - 50 when he looks left.
; then we keep it inside the room and make it even (the background only comes in even
; positions).
CameraTarget:
    ld hl,(PlX)
    ld de,-30                       ; look ahead in the facing direction
    ld a,(PlDir)
    or a
    jr z,.right
    ld de,-50
.right:
    add hl,de
    bit 7,h
    jr z,.low
    ld hl,0                         ; not past the left end
.low:
    ld de,(CamMax)
    push hl                         ; and not past the right end
    or a
    sbc hl,de
    pop hl
    jr c,.high
    ex de,hl
.high:
    res 0,l                         ; even
    ret

; move the camera towards where it wants to be. we go a quarter of the remaining distance
; each frame, which gives us a nice soft stop for free, and never more than 4 pixels,
; because faster than that we can't draw the new columns in time.
;
; a charge goes 4.5 pixels a frame, so he does outrun the camera a little. that's fine. it
; feels fast, and he never gets far enough ahead to leave the screen.
UpdateCamera:
    call CameraTarget
    ld de,(CamX)
    or a
    sbc hl,de                       ; distance to go
    ret z
    sra h
    rr l
    sra h
    rr l                            ; a quarter of it
    ld a,h                          ; going right or left?
    or a
    jp m,.left
    jr nz,.fast
    ld a,l
    cp 4                            ; never more than 4...
    jr c,.right
.fast:
    ld a,4
.right:
    and $FE                         ; ...and always even. 1 pixel left to go rounds to "stay"
    ret z
    ld l,a
    ld h,0
    jr .move
.left:
    inc h                           ; same thing to the left, with negative numbers
    jr nz,.fastleft
    ld a,l
    cp -4 & 255
    jr nc,.slow
.fastleft:
    ld a,-4
.slow:
    inc a
    and $FE
    ret z
    ld l,a
    ld h,$FF
.move:
    add hl,de
    ld (CamX),hl
    ret

; ---------------------------------------------------------------- tiles
; the question we ask most often: what's at this spot? de = x, c = y in the room. a comes
; back with the tile's attributes (SOLID and so on), and the flags are already set for it,
; so `call TileAt` / `jr z` means "if there's nothing there".
;
; TilePtr remembers which tile it was, in case we want to break it, or pick it up. bc and
; de come back unharmed.
;
; above the screen we pretend it's the top row going on forever, so nobody can jump over a
; wall that reaches the top. below the screen there's nothing.
TileAt:
    ld a,c
    cp 64                           ; on the screen?
    jr c,.inside
    rla                             ; no: over it or under it?
    jr nc,.below
    xor a
    jr .row
.below:
    ld hl,BlankTile                 ; under. TilePtr still has to point at something
    ld (TilePtr),hl
    xor a
    ret
.inside:
    rrca                            ; y / 8 = row
    rrca
    rrca
    and 7
.row:
    ld l,a
    ld a,e
    and $F8                         ; x / 8 * 8 + row. the two cancel out, so we only mask
    or l
    ld l,a
    ld a,d
    and 7
    add a,MAP>>8                    ; and that's the tile's address in the map
    ld h,a
    ld (TilePtr),hl
    ld l,(hl)
    ld h,TileAttr>>8                ; the attribute table starts on a round address, so the
    ld a,(hl)                       ; tile number is the low byte
    or a
    ret

; a tile with nothing on it, for when somebody asks about a spot below the room.
BlankTile:
    db 0

; put tile a at map address hl, and redraw that spot right away.
;
; this is the annoying part about keeping four shifted copies of the background: when a
; crate breaks, all four have to hear about it. and because of the shifting, every tile
; shows up in two cells, its own and the one to the left of it. so that's up to 8 little
; cells to draw. nobody breaks crates often enough for it to matter.
SetTile:
    ld (hl),a
    ld a,l
    and 7
    ld d,a                          ; d = row
    ld a,h                          ; column * 8 + row
    sub MAP>>8
    ld b,a
    ld c,l
    srl b
    rr c
    srl b
    rr c
    srl b
    rr c                            ; c = column
    call .column                    ; this column, then the one to the left
    ld a,c
    or a
    ret z
    dec c
; redraw row d of column c, in every ring that has this column right now.
.column:
    xor a
.ring:
    push af
    call RingSlot
    ld e,a
    ld a,c                          ; is the column in this ring right now?
    sub (hl)                        ; how far is it from the ring's first column?
    cp 12                           ; not in there: skip. it'll get drawn when it scrolls in
    jr nc,.skip
    push bc
    push de
    ld b,d                          ; b = row
    call RingAddress                ; from ring e, column c
    ld a,b
    add a,a
    add a,a
    add a,a
    add a,e                         ; down to the right row
    ld e,a
    ld a,c                          ; back to the map address
    add a,a
    add a,a
    add a,a
    or b
    ld l,a
    ld a,c
    rlca
    rlca
    rlca
    and 7
    add a,MAP>>8
    ld h,a
    call DrawCell
    pop de
    pop bc
.skip:
    pop af
    inc a
    cp 4
    jr c,.ring
    ret

; smash the tile TilePtr points at. it's gone, there's dust, and once in a while there's a
; coin in there.
BreakTile:
    ld hl,(TilePtr)
    push hl
    xor a
    call SetTile
    pop hl
    ld a,l                          ; back from a map address to x and y, for the dust
    and 7
    add a,a
    add a,a
    add a,a
    ld c,a                          ; y
    ld a,l
    and $F8
    ld e,a
    ld a,h
    sub MAP>>8
    ld d,a                          ; de = x
    ld a,SPR_PUFF1
    ld b,10
    call AddParticle
    call Random
    and 3
    ret nz                          ; one in four hides a coin
    ld a,SPR_YEN
    ld b,16
    call AddParticle
    ld a,1
    jp AddCoins

; smash the tile TilePtr points at, and everything of the same kind above and below it. grudges
; and gates are several tiles high, and they go all at once.
BreakStack:
    ld hl,(TilePtr)
    ld c,(hl)
    ld a,l
    and $F8                         ; the top of this column
    ld l,a
    ld b,8
.tile:
    ld a,(hl)
    cp c
    jr nz,.next
    push bc
    push hl
    ld (TilePtr),hl
    call BreakTile
    pop hl
    pop bc
.next:
    inc l
    djnz .tile
    ret
