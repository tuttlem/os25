; ---------------------------------------------------------
; boot/boot.asm — Stage 1 (MBR) bootstrap (512 bytes)
; Loads Stage 2 via BIOS INT 13h extensions (AH=42h) to
;   real-mode physical 0x0000:0x8000, then far-jumps there.
; Serial: uses 16-bit UART helpers (serial16.asm) for logging
; Layout:
;   [text + serial16] [strings + DAP + data] [0xAA55]
; ---------------------------------------------------------

[BITS 16]
ORG  0x7C00

; -----------------------
; Constants / parameters
; -----------------------
%define STAGE2_SEG      0x0000          ; segment where Stage 2 is read
%define STAGE2_OFF      0x8000          ; offset  where Stage 2 is read (phys 0x00008000)
%define STAGE2_LBA      1               ; start LBA of Stage 2 (immediately after MBR)
%define STAGE2_SECTORS  16              ; sectors to read (8 KiB). Keep in sync with build.

; ---------------------------------------------------------
; Entry: BIOS loads us at 0000:7C00 with DL = boot drive
; ---------------------------------------------------------
main:
    cli

    ; -------------------------------
    ; Minimal stack below our code
    ; -------------------------------
    xor     ax, ax
    mov     ss, ax
    mov     bp, 0x7000
    mov     sp, bp                  ; SP = 0x7000 (grows down, stays clear of 7C00..7DFF)

    ; -------------------------------
    ; Data segments: DS=ES=0
    ; We assemble with ORG 0x7C00, so absolute labels work.
    ; lods/stos use DS; set DS=0 to keep addressing simple.
    ; -------------------------------
    mov     ds, ax
    mov     es, ax
    cld
    sti

    ; Remember boot drive (DL from BIOS)
    mov     [boot_drive], dl

    ; -------------------------------
    ; Serial init + “Booting …”
    ; -------------------------------
    call    serial_init
    mov     si, msg_boot
    call    serial_puts

    ; -----------------------------------------------------
    ; Build Disk Address Packet (DAP) for INT 13h AH=42h
    ;   Byte 0:  size (16)
    ;   Byte 1:  always 0
    ;   Word 2:  sector count
    ;   Word 4:  buffer offset
    ;   Word 6:  buffer segment
    ;   Qword 8: starting LBA
    ; -----------------------------------------------------
    mov     si, dap
    mov     byte  [si + 0], 16
    mov     byte  [si + 1], 0
    mov     word  [si + 2], STAGE2_SECTORS
    mov     word  [si + 4], STAGE2_OFF
    mov     word  [si + 6], STAGE2_SEG
    mov     dword [si + 8], STAGE2_LBA
    mov     dword [si + 12], 0

    ; -----------------------------------------------------
    ; Extended disk read: load Stage 2 to 0000:8000
    ;   On return: CF clear = success, CF set = error (AH=status)
    ; -----------------------------------------------------
    mov     dl, [boot_drive]
    mov     ax, STAGE2_SEG
    mov     es, ax
    mov     ah, 0x42
    mov     si, dap
    int     0x13
    jc      disk_error

    ; Confirm load and transfer control
    mov     si, msg_stage2
    call    serial_puts

    ; Far jump to Stage 2 load address. Stage 2 provides a
    ; tiny .entry stub that immediately jmp's to start2.
    jmp     STAGE2_SEG:STAGE2_OFF

; ---------------------------------------------------------
; Error path: print message and halt
; ---------------------------------------------------------
disk_error:
    mov     si, msg_derr
    call    serial_puts

.hang:
    hlt
    jmp     .hang


; ---------------------------------------------------------
; 16-bit serial helpers (COM1 0x3F8)
; Keep these within the 512-byte budget; otherwise
; consider a very small logger or fewer prints in Stage 1.
; ---------------------------------------------------------
%include "boot/serial16.asm"


; -------------------------
; Strings / small data
; -------------------------
msg_boot      db "Booting ...", 13, 10, 0
msg_stage2    db "Starting Stage2 ...", 13, 10, 0
msg_derr      db "Disk error!", 13, 10, 0

boot_drive    db 0

; Disk Address Packet (16 bytes). No special alignment is
; required by spec; ensure it stays in the first 64 KiB.
dap:          db 16, 0
              dw 0, 0, 0
              dd 0, 0

; ---------------------------------------------------------
; Boot signature (must be last two bytes of the 512-byte MBR)
; ---------------------------------------------------------
times 510-($-$$) db 0
dw 0xAA55

