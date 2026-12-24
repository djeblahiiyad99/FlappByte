; Flappy Bird - x86 (32-bit) Windows, pure NASM, hand-written PE, no linker, no C runtime
; build:  python pack.py   (only if assets change)
;         nasm -f bin flappy.asm -o FlappyBird.exe
bits 32
[map symbols m.map]
%include "const.inc"

IMAGEBASE equ 0x400000
VA        equ 0x401000
BSS       equ 0x420000
W         equ 288
H         equ 512
GROUND    equ 400
GAP       equ 100
SPACING   equ 172
RATE      equ 22050

; ------------------------------------------------------------------ PE header
section .hdr start=0 vstart=0
    db 'MZ'
    times 0x3c-($-$$) db 0
    dd 0x40
    db 'PE',0,0
    dw 0x14c, 1
    dd 0,0,0
    dw 0xE0, 0x0103                 ; no relocs, executable, 32-bit
    dw 0x10B
    db 0,0
    dd 0,0,0
    dd start-VA+0x1000              ; entry
    dd 0x1000, 0
    dd IMAGEBASE, 0x1000, 0x200
    dw 5,1, 0,0, 5,1
    dd 0
    dd 0x200000                     ; SizeOfImage (code + bss)
    dd 0x200, 0
    dw 2, 0                         ; GUI
    dd 0x100000,0x1000, 0x100000,0x1000
    dd 0, 16
    dd 0,0
    dd imports-VA+0x1000, imports_end-imports
    dd rsrc-VA+0x1000, rsrc_end-rsrc
    times 13 dq 0
    db '.flappy',0
    dd 0x1FF000, 0x1000             ; virtual size covers bss
    dd RAWSIZE, 0x200
    dd 0,0,0
    dd 0xE0000060
    times 0x200-($-$$) db 0

; ------------------------------------------------------------------ code
section .text start=0x200 vstart=VA
%define RVA(x) ((x)-VA+0x1000)
%define V(x)   [ebp+(x)-BSS]
%macro api 1
    call [%1]
%endmacro

start:
    cld
    mov ebp, BSS
    call decode_all
    call make_palette
    call make_sounds
    call load_best
    push 1
    api timeBeginPeriod
    api timeGetTime
    mov V(seed), eax

    ; integer zoom that fits the screen
    push 1
    api GetSystemMetrics
    cdq
    mov ecx, 560
    div ecx
    test eax, eax
    jnz .z
    inc eax
.z: imul ecx, eax, W
    mov V(dw_), ecx
    imul ecx, eax, H
    mov V(dh_), ecx

    xor ebx, ebx
    lea edi, V(rect)
    mov eax, V(dw_)
    mov [edi+8], eax
    mov eax, V(dh_)
    mov [edi+12], eax
    push ebx
    push STYLE
    push edi
    api AdjustWindowRect
    push ebx
    push ebx
    push ebx
    push ebx
    mov eax, [edi+12]
    sub eax, [edi+4]
    push eax
    mov eax, [edi+8]
    sub eax, [edi]
    push eax
    push 0x80000000
    push 0x80000000
    push STYLE
    push title
    push classname
    push ebx
    api CreateWindowExA
    mov V(hwnd), eax
    push 1                          ; window + taskbar icon
    push IMAGEBASE
    api LoadIconA
    mov esi, eax
    xor edi, edi
.ic:push esi
    push edi
    push 0x80                       ; WM_SETICON
    push dword V(hwnd)
    api SendMessageA
    inc edi
    cmp edi, 2
    jb .ic
    mov eax, V(hwnd)
    push eax
    api GetDC
    mov V(hdc), eax

    call reset
    call now3
    mov V(next), eax

; -------------------------------------------------------------- main loop
mainloop:
.msg:
    push 1
    push 0
    push 0
    push 0
    lea eax, V(msg)
    push eax
    api PeekMessageA
    test eax, eax
    jz .nomsg
    mov eax, V(msg+4)
    cmp eax, 0x201                  ; click
    je .flap
    cmp eax, 0x203                  ; fast second click
    je .flap
    cmp eax, 0x100                  ; key down
    jne .disp
    mov eax, V(msg+8)
    cmp al, 27
    je quit
    test byte V(msg+15), 0x40       ; ignore auto-repeat
    jnz .disp
    cmp al, ' '
    je .flap
    cmp al, 0x26
    jne .disp
.flap:
    mov byte V(tap), 1
.disp:
    lea eax, V(msg)
    push eax
    api DispatchMessageA
    jmp .msg
.nomsg:
    push dword V(hwnd)
    api IsWindow
    test eax, eax
    jz quit

    call update
    call render

    add dword V(next), 50           ; 60 fps, in 1/3 ms units
.wait:
    call now3
    sub eax, V(next)
    jns .late
    push 1
    api Sleep
    jmp .wait
.late:
    cmp eax, 600
    jl mainloop
    add V(next), eax
    jmp mainloop

quit:
    push 0
    api ExitProcess

now3:
    api timeGetTime
    lea eax, [eax+eax*2]
    ret

; -------------------------------------------------------------- game logic
reset:
    xor eax, eax
    mov V(state), eax
    mov V(score), eax
    mov V(vel), eax
    mov V(timer), eax
    mov dword V(bird), 230<<8
    xor esi, esi
    mov edi, 420
.p: mov V(pipes+esi*8), edi
    call newgap
    add edi, SPACING
    inc esi
    cmp esi, 3
    jb .p
    ret

newgap:                             ; esi = pipe index
    imul eax, V(seed), 214013
    add eax, 2531011
    mov V(seed), eax
    shr eax, 16
    xor edx, edx
    mov ecx, 201
    div ecx
    add edx, 50
    mov V(pipes+esi*8+4), edx
    ret

sfx:                                ; eax = sound number
    push 7                          ; async | nodefault | memory
    push 0
    push dword V(wavptr+eax*4)
    api PlaySoundA
    ret

update:
    inc dword V(frame)
    inc dword V(timer)
    xor eax, eax
    xchg al, V(tap)
    mov ebx, eax                    ; ebx = tapped
    mov eax, V(state)
    cmp eax, 2
    je .dead
    add dword V(scroll), 2
    cmp dword V(scroll), 24
    jb .s
    mov dword V(scroll), 0
.s: test eax, eax
    jnz .play
    ; get-ready: bob up and down
    mov eax, V(frame)
    and eax, 63
    sub eax, 32
    jns .a
    neg eax
.a: shl eax, 6
    add eax, 224<<8
    mov V(bird), eax
    test ebx, ebx
    jz .ret
    inc dword V(state)
.play:
    test ebx, ebx
    jz .grav
    cmp dword V(bird), 0
    jl .grav
    mov dword V(vel), -1150
    xor eax, eax
    call sfx
.grav:
    call gravity
    xor esi, esi
.pl:
    sub dword V(pipes+esi*8), 2
    mov eax, V(pipes+esi*8)
    cmp eax, -52
    jg .nw
    add eax, 3*SPACING
    mov V(pipes+esi*8), eax
    push eax
    call newgap
    pop eax
.nw:
    cmp eax, 6                      ; pipe passed the bird
    jne .np
    inc dword V(score)
    mov eax, 1
    call sfx
    mov eax, V(pipes+esi*8)
.np:
    ; collision: bird box x 62..92
    cmp eax, 92
    jge .no
    cmp eax, 62-52
    jle .no
    mov eax, V(bird)
    sar eax, 8
    mov edx, V(pipes+esi*8+4)
    lea ecx, [eax+2]
    cmp ecx, edx
    jl .die
    add eax, 22
    add edx, GAP
    cmp eax, edx
    jg .die
.no:
    inc esi
    cmp esi, 3
    jb .pl
    cmp dword V(bird), (GROUND-22)<<8
    jl .ret
.die:
    mov dword V(state), 2
    mov dword V(timer), 0
    mov dword V(vel), 0
    mov eax, 2
    call sfx
    mov eax, V(score)
    cmp eax, V(best)
    jbe .ret
    mov V(best), eax
    jmp save_best
.dead:
    cmp dword V(bird), (GROUND-22)<<8
    jge .grounded
    call gravity
    cmp dword V(timer), 24          ; falling: play "die" after "hit"
    jne .grounded
    mov eax, 3
    call sfx
.grounded:
    test ebx, ebx
    jz .ret
    cmp dword V(timer), 40
    jb .ret
    call reset
    mov eax, 4
    call sfx
.ret:
    ret

gravity:
    mov eax, V(vel)
    add eax, 64
    cmp eax, 2100
    jle .v
    mov eax, 2100
.v: mov V(vel), eax
    add eax, V(bird)
    cmp eax, (GROUND-22)<<8
    jle .y
    mov eax, (GROUND-22)<<8
.y: mov V(bird), eax
    ret

; -------------------------------------------------------------- rendering
; blit: eax=image, ecx=x, edx=y, ebx: bit0 = flip vertically, bits 8.. = tilt
blit:
    pushad
    mov esi, V(imgptr+eax*4)
    movzx edi, word [dims+eax*4]
    movzx eax, word [dims+eax*4+2]
    mov V(img_w), edi
    mov V(img_h), eax
    mov V(img_x), ecx
    mov V(img_y), edx
    xor edx, edx                    ; row
.row:
    xor ecx, ecx                    ; column
.col:
    movzx eax, byte [esi]
    inc esi
    test eax, eax
    jz .skip
    push edx
    push ecx
    mov edi, edx
    test bl, 1
    jz .nf
    mov edi, V(img_h)
    dec edi
    sub edi, edx
.nf:
    mov edx, ebx                    ; shear tilt = (col-17)*t/32
    sar edx, 8
    sub ecx, 17
    imul edx, ecx
    sar edx, 5
    add ecx, 17
    add edi, edx
    add edi, V(img_y)
    add ecx, V(img_x)
    cmp ecx, W
    jae .out
    cmp edi, H
    jae .out
    imul edi, edi, W
    add edi, ecx
    mov eax, [palette+eax*4]
    mov [fb+edi*4], eax
.out:
    pop ecx
    pop edx
.skip:
    inc ecx
    cmp ecx, V(img_w)
    jb .col
    inc edx
    cmp edx, V(img_h)
    jb .row
    popad
    ret

; draw number eax centred, top = edx
number:
    pushad
    mov edi, edx
    lea esi, V(digits+16)
    xor ebx, ebx                    ; total width
    mov ecx, 10
.d: xor edx, edx
    div ecx
    dec esi
    mov [esi], dl
    movzx edx, word [dims+(IMG_DIGIT*4)+edx*4]
    add ebx, edx
    test eax, eax
    jnz .d
    mov ecx, W
    sub ecx, ebx
    shr ecx, 1
    xor ebx, ebx
    mov edx, edi
.e: movzx eax, byte [esi]
    add eax, IMG_DIGIT
    call blit
    movzx eax, word [dims+eax*4]
    add ecx, eax
    inc esi
    lea eax, V(digits+16)
    cmp esi, eax
    jb .e
    popad
    ret

render:
    xor ebx, ebx
    xor ecx, ecx
    xor edx, edx
    mov eax, IMG_BG
    call blit
    xor esi, esi
.p: mov ecx, V(pipes+esi*8)
    mov edx, V(pipes+esi*8+4)
    mov eax, IMG_PIPE
    sub edx, 320
    mov bl, 1
    call blit
    add edx, 320+GAP
    mov bl, 0
    call blit
    inc esi
    cmp esi, 3
    jb .p
    mov ecx, V(scroll)
    neg ecx
    mov edx, GROUND
    mov eax, IMG_BASE
    call blit
    ; bird: wing animation + tilt
    mov eax, V(frame)
    shr eax, 3
    and eax, 3
    cmp eax, 3
    jne .w
    mov al, 1
.w: add eax, IMG_BIRD
    cmp dword V(state), 2
    jne .t
    mov eax, IMG_BIRD+1
.t: mov ebx, V(vel)
    sar ebx, 7                      ; -9 .. 16
    shl ebx, 8
    mov edx, V(bird)
    sar edx, 8
    mov ecx, 60
    call blit
    xor ebx, ebx
    cmp dword V(state), 0
    jne .n0
    mov eax, IMG_MSG
    mov ecx, (W-184)/2
    mov edx, 70
    call blit
    jmp .show
.n0:
    mov eax, V(score)
    mov edx, 40
    cmp dword V(state), 2
    jne .sc
    mov eax, IMG_OVER
    mov ecx, (W-192)/2
    mov edx, 120
    call blit
    mov eax, V(best)
    mov edx, 250
    call number
    mov eax, V(score)
    mov edx, 190
.sc:
    call number
.show:
    push 0x00CC0020
    push 0
    push bmi
    push fb
    push H
    push W
    push 0
    push 0
    push dword V(dh_)
    push dword V(dw_)
    push 0
    push 0
    push dword V(hdc)
    api StretchDIBits
    ret

; -------------------------------------------------------------- best score file
open_file:                          ; ecx=access, edx=disposition
    push 0
    push 0x80
    push edx
    push 0
    push 1
    push ecx
    push savename
    api CreateFileA
    mov esi, eax
    ret
load_best:
    mov ecx, 0x80000000
    mov edx, 3
    call open_file
    push 0
    lea eax, V(tmp)
    push eax
    push 4
    lea eax, V(best)
    push eax
    push esi
    api ReadFile
    jmp close
save_best:
    mov ecx, 0x40000000
    mov edx, 2
    call open_file
    push 0
    lea eax, V(tmp)
    push eax
    push 4
    lea eax, V(best)
    push eax
    push esi
    api WriteFile
close:
    push esi
    api CloseHandle
    ret

; -------------------------------------------------------------- decompressor
; binary arithmetic decoder + 2D context model
; in: ecx = context   out: eax = bit
bit_:
    push edx
    push edi
    mov eax, V(x2)
    sub eax, V(x1)
    movsx edx, word [model+ecx*4]
    add edx, 32768
    push edx
    mul edx
    shrd eax, edx, 16
    add eax, V(x1)
    pop edi                         ; p
    cmp V(x), eax
    ja .zero
    mov V(x2), eax
    mov eax, 65535
    push 1
    jmp .upd
.zero:
    inc eax
    mov V(x1), eax
    xor eax, eax
    push 0
.upd:
    sub eax, edi
    add eax, eax
    cdq
    movzx edi, word [model+ecx*4+2]
    cmp edi, 15
    adc word [model+ecx*4+2], 0
    lea edi, [edi*2+3]
    idiv edi
    add [model+ecx*4], ax
.shift:
    mov eax, V(x1)
    xor eax, V(x2)
    shr eax, 24
    jnz .done
    shl dword V(x1), 8
    shl dword V(x2), 8
    mov byte V(x2), 255
    call nextbyte
    jmp .shift
.done:
    pop eax
    pop edi
    pop edx
    ret

nextbyte:
    mov eax, V(src)
    inc dword V(src)
    movzx eax, byte [eax]
    shl dword V(x), 8
    mov V(x), al
    ret

; eax = pixel at (col+ecx, row+edx) of current image, 0 outside.  edi = write pointer
pix:
    add ecx, V(img_x)
    add edx, V(img_y)
    xor eax, eax
    cmp ecx, V(img_w)
    jae .o
    test edx, edx
    js .o
    sub edx, V(img_y)
    imul edx, V(img_w)
    add edx, ecx
    sub edx, V(img_x)
    movzx eax, byte [edi+edx]
.o: ret

decode_all:
    mov dword V(x2), -1
    mov dword V(src), data
    mov ecx, 4
.i: push ecx
    call nextbyte
    pop ecx
    loop .i
    mov edi, heap
    xor esi, esi                    ; image number
.img:
    mov V(imgptr+esi*4), edi
    movzx eax, word [dims+esi*4]
    mov V(img_w), eax
    movzx eax, word [dims+esi*4+2]
    mov V(img_h), eax
    and dword V(img_y), 0
.y: and dword V(img_x), 0
.x:
    xor ebx, ebx                    ; 7-bit "shape" of the neighbourhood
    ; L N NE NW WW NN NE2
    mov esi, neigh
.n: movsx ecx, byte [esi]
    movsx edx, byte [esi+1]
    call pix
    mov ecx, esi
    sub ecx, neigh
    shr ecx, 1
    mov [nb+ecx], al
    add esi, 2
    cmp esi, neigh+14
    jb .n
    mov esi, pairs
.c: movzx eax, byte [esi]
    movzx edx, byte [esi+1]
    mov al, [nb+eax]
    cmp al, [nb+edx]
    sete al
    lea ebx, [ebx*2]
    or bl, al
    add esi, 2
    cmp esi, pairs+14
    jb .c
    mov ecx, ebx
    call bit_
    test eax, eax
    mov al, [nb]                    ; left
    jnz .put
    mov al, [nb]
    cmp al, [nb+1]
    je .lit
    lea ecx, [ebx+128]
    call bit_
    test eax, eax
    mov al, [nb+1]                  ; above
    jnz .put
.lit:
    movzx ebx, byte [nb+1]
    shl ebx, 8
    mov edx, 1
.l: lea ecx, [ebx+edx+256]
    call bit_
    lea edx, [edx*2+eax]
    test dh, dh
    jz .l
    mov al, dl
.put:
    stosb
    mov eax, V(img_x)
    inc eax
    mov V(img_x), eax
    cmp eax, V(img_w)
    jb .x
    mov eax, V(img_y)
    inc eax
    mov V(img_y), eax
    cmp eax, V(img_h)
    jb .y
    ; find this image's number again from its pointer
    xor esi, esi
.f: inc esi
    cmp dword V(imgptr+esi*4), 0
    jne .f
    cmp esi, NIMG
    jb .img
    ret

; image 0 holds the palette as per-channel deltas
make_palette:
    mov esi, heap
    mov edi, palette
    xor ecx, ecx                    ; channel
.c: push edi
    xor eax, eax
    mov edx, 255
.i: add al, [esi]
    inc esi
    mov [edi+ecx+4], al
    add edi, 4
    dec edx
    jnz .i
    pop edi
    inc ecx
    cmp ecx, 3
    jb .c
    ret

; -------------------------------------------------------------- sound synthesis
; segment: dw samples, step, slope ; db volume, flags (1 noise, 2 decay, 4 last)
make_sounds:
    mov esi, sounds
    mov edi, wavheap
    xor ebx, ebx
.snd:
    mov V(wavptr+ebx*4), edi
    push ebx
    push edi
    push esi
    mov esi, wavhdr                 ; 44-byte WAV header
    mov ecx, 11
    rep movsd
    pop esi
    xor ebx, ebx                    ; phase
.seg:
    movzx ecx, word [esi]           ; sample count
    mov V(len), ecx
    movzx eax, word [esi+2]
    mov V(step), eax
.smp:
    movsx eax, word [esi+4]
    ; frequency slide every 64 samples
    test cl, 63
    jnz .ns
    add V(step), eax
.ns:
    add ebx, V(step)
    test byte [esi+7], 1
    jz .tri
    imul eax, V(seed), 214013       ; low-passed noise
    add eax, 2531011
    mov V(seed), eax
    sar eax, 24
    add eax, V(lp)
    sar eax, 1
    mov V(lp), eax
    jmp .amp
.tri:
    movsx eax, bx                   ; triangle wave -64..63
    cdq
    xor eax, edx
    shr eax, 8
    sub eax, 64
.amp:
    movzx edx, byte [esi+6]
    imul eax, edx
    test byte [esi+7], 2
    jz .flat
    imul eax, ecx                   ; linear fade-out
    cdq
    idiv dword V(len)
.flat:
    sar eax, 6
    add al, 128
    stosb
    loop .smp
    add esi, 8
    test byte [esi-1], 4
    jz .seg
    pop edx                         ; wav start
    mov eax, edi
    sub eax, edx
    sub eax, 8
    mov [edx+4], eax
    sub eax, 36
    mov [edx+40], eax
    pop ebx
    inc ebx
    cmp ebx, 5
    jb .snd
    ret

; -------------------------------------------------------------- data
%define HZ(f) ((f)*65536/RATE)
%define MS(t) ((t)*RATE/1000)
%macro seg_ 6                        ; ms, hz, slope, vol, flags, unused
    dw MS(%1), HZ(%2), %3
    db %4, %5
%endmacro
sounds:
    seg_ 35, 380, 0, 55,1, 0         ; wing
    seg_ 65, 420, 4, 70,2|4, 0
    seg_ 110,1660, 0, 45,0, 0        ; point
    seg_ 500,2100, 0, 45,2|4, 0
    seg_ 90, 120, 0,110,1, 0         ; hit
    seg_ 220,2200,-8, 50,2|4, 0
    seg_ 550, 750,-5, 75,2|4, 0      ; die
    seg_ 90, 100, 0, 60,1, 0         ; swoosh
    seg_ 260,100, 0,120,1|2|4, 0

wavhdr:
    db 'RIFF'
    dd 0
    db 'WAVEfmt '
    dd 16
    dw 1,1
    dd RATE, RATE
    dw 1,8
    db 'data'
    dd 0

neigh:  db -1,0, 0,-1, 1,-1, -1,-1, -2,0, 0,-2, 2,-1   ; L N NE NW WW NN NE2
pairs:  db 0,1, 1,2, 1,3, 0,4, 1,5, 2,6, 0,3

bmi:    dd 40, W, -H
        dw 1, 32
        times 6 dd 0

STYLE     equ 0x10CA0100            ; caption|sysmenu|minimize|visible|SS_NOTIFY
classname db 'STATIC',0
title     db 'Flappy Bird',0
savename  db 'flappy.sav',0

; ------------------------------------------------------------------ imports
imports:
    dd 0,0,0, RVA(n_k), RVA(iat_k)
    dd 0,0,0, RVA(n_u), RVA(iat_u)
    dd 0,0,0, RVA(n_g), RVA(iat_g)
    dd 0,0,0, RVA(n_m), RVA(iat_m)
    times 5 dd 0
imports_end:
%macro imp 1
%1: dd RVA(h_%1)
%endmacro
%macro nm 1
h_%1: dw 0
      db %str(%1),0
%endmacro
iat_k:
    imp ExitProcess
    imp Sleep
    imp CreateFileA
    imp ReadFile
    imp WriteFile
    imp CloseHandle
    dd 0
iat_u:
    imp GetSystemMetrics
    imp AdjustWindowRect
    imp CreateWindowExA
    imp GetDC
    imp PeekMessageA
    imp DispatchMessageA
    imp IsWindow
    imp LoadIconA
    imp SendMessageA
    dd 0
iat_g:
    imp StretchDIBits
    dd 0
iat_m:
    imp timeBeginPeriod
    imp timeGetTime
    imp PlaySoundA
    dd 0
n_k db 'kernel32',0
n_u db 'user32',0
n_g db 'gdi32',0
n_m db 'winmm',0
    nm ExitProcess
    nm Sleep
    nm CreateFileA
    nm ReadFile
    nm WriteFile
    nm CloseHandle
    nm GetSystemMetrics
    nm AdjustWindowRect
    nm CreateWindowExA
    nm GetDC
    nm PeekMessageA
    nm DispatchMessageA
    nm IsWindow
    nm LoadIconA
    nm SendMessageA
    nm StretchDIBits
    nm timeBeginPeriod
    nm timeGetTime
    nm PlaySoundA

; ------------------------------------------------------------------ icon resource
%macro dir 1                        ; directory with %1 numbered entries
    dd 0,0,0
    dw 0,%1
%endmacro
%define SUB(x) (0x80000000 + (x)-rsrc)
align 4, db 0
rsrc:
    dir 2
    dd 3,  SUB(t_icon)              ; RT_ICON
    dd 14, SUB(t_group)             ; RT_GROUP_ICON
t_icon:  dir 1
    dd 1, SUB(n_icon)
t_group: dir 1
    dd 1, SUB(n_group)
n_icon:  dir 1
    dd 0x409, d_icon-rsrc
n_group: dir 1
    dd 0x409, d_group-rsrc
d_icon:  dd RVA(icon), icon_end-icon, 0, 0
d_group: dd RVA(group), group_end-group, 0, 0
group:
    dw 0,1,1
    db 32,32,16,0
    dw 1,4
    dd icon_end-icon
    dw 1
group_end:
align 4, db 0
icon:   incbin "icon.bin"
icon_end:
rsrc_end:

%include "dims.inc"
data:   incbin "data.bin"
    times 4 db 0
RAWSIZE equ (($-$$)+511) & ~511
    times RAWSIZE-($-$$) db 0

; ------------------------------------------------------------------ bss
absolute BSS
x1: resd 1
x2: resd 1
x:  resd 1
src: resd 1
img_w: resd 1
img_h: resd 1
img_x: resd 1
img_y: resd 1
nb: resb 8
seed: resd 1
dw_: resd 1
dh_: resd 1
hwnd: resd 1
hdc: resd 1
next: resd 1
rect: resd 4
msg: resd 8
tap: resd 1
state: resd 1
score: resd 1
best: resd 1
vel: resd 1
bird: resd 1
timer: resd 1
frame: resd 1
scroll: resd 1
tmp: resd 1
len: resd 1
step: resd 1
lp: resd 1
pipes: resd 6
digits: resb 16
imgptr: resd NIMG+1
wavptr: resd 5
alignb 16
palette: resd 256
model: resd 256+65536
fb: resd W*H
heap: resb HEAP
wavheap: resb 100000
bss_end:
