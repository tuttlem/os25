; ---------------------------------------------------------
; boot/stage2.asm — Stage 2 bootstrap
; Loads in real mode at physical 0x0000:0x8000 (via Stage 1)
; Transitions: Real → Protected (32) → Long Mode (64)
; Requires: stage2.ld (exports pml4, pdpt, pd, _stack)
; Serial:   serial16.asm / serial32.asm / serial64.asm
; ---------------------------------------------------------

; -----------------------
; 16-bit real-mode block
; -----------------------
BITS 16
SECTION .entry
global  _entry_stub
_entry_stub:
  jmp   start2


SECTION .text16

global  start2
extern  _stack
extern  pml4, pdpt, pd

%define A20_GATE     0x92            ; Fast A20 gate (System Control Port A)
%define KBC_CMD      0x64            ; 8042 controller: command/status
%define KBC_DATA     0x60            ; 8042 controller: data
%define KBC_IBF      0x02            ; status bit 1: input buffer full
%define KBC_OBF      0x01            ; status bit 0: output buffer full

; ---------------------------------------------------------
; External 16-bit serial helpers
;   serial_init
;   serial_puts  (DS:SI -> ASCIIZ)
; ---------------------------------------------------------
%include "boot/serial16.asm"

start2:
  cli
  xor   ax, ax
  mov   ds, ax        ; ds = 0 so labels assembled with ORG work as absolute
  mov   es, ax
  cld                 ; count upwards
  sti

  call  serial_init

  mov   si, msg_stage2
  call  serial_puts

; ---------------------------------------------------------
; Enable A20 (fast)
; ---------------------------------------------------------
  in    al, A20_GATE          ; A20 fast
  or    al, 0x02
  and   al, 0xFE
  out   A20_GATE, al

  mov   si, msg_a20_ok
  call  serial_puts

; ---------------------------------------------------------
; Load GDT (flat model: 32-bit code/data + 64-bit code/data)
; ---------------------------------------------------------
  cli
  lgdt  [gdt_desc]

  mov   si, msg_gdt_ok
  call  serial_puts

; ---------------------------------------------------------
; Enter protected mode:
;   * DO NOT execute additional instructions after CR0.PE=1
;     before a far jump. Go straight to jmp far.
; ---------------------------------------------------------
  mov   eax, cr0
  or    eax, 1                   ; CR0.PE=1
  mov   cr0, eax

  ; selectors: 0x08 = code32, 0x10 = data32
  jmp   0x08:pm_entry            ; far jump to load 32-bit CS



BITS 32
SECTION .text32

%include "boot/serial32.asm"

%define PTE_P     (1 << 0)   ; present
%define PTE_RW    (1 << 1)   ; writable
%define PTE_PS    (1 << 7)   ; page size (1 = 2 MiB)
%define PTE_FLAGS (PTE_P | PTE_RW)

%define FEAT_PAE   (1 << 6)   ; CPUID.1:EDX[6]
%define FEAT_LM    (1 << 29)  ; Long mode probe: CPUID.80000001h:EDX[29] = LM


pm_entry:
  ; Load 32-bit data selectors
  mov   ax, 0x10                 ; 0x10 = data32
  mov   ds, ax
  mov   es, ax
  mov   ss, ax
  mov   fs, ax
  mov   gs, ax

  ; Use a proper, linked stack
  mov   esp, _stack

  mov   esi, msg_pm_ok
  call  serial_puts32

  ; -----------------------------------------------------
  ; Sanity checks: CPUID present, PAE + Long Mode support
  ; -----------------------------------------------------
  call    cpuid_supported
  jc      fatal_no_cpuid

  ; EAX=1 => PAE bit
  mov     eax, 1
  cpuid
  test    edx, FEAT_PAE
  jz      fatal_no_pae

  ; Extended functions?
  mov     eax, 0x80000000
  cpuid
  cmp     eax, 0x80000001
  jb      fatal_no_longmode

  ; EAX=80000001h => LM bit
  mov     eax, 0x80000001
  cpuid
  test    edx, FEAT_LM
  jz      fatal_no_longmode


  ; -----------------------------------------------------
  ; Build minimal 4-level paging (identity 0–4 MiB using 2 MiB PDEs)
  ; -----------------------------------------------------
  call  setup_paging

  mov   eax, pml4
  mov   cr3, eax           ; set root paging structure

  mov   eax, cr4
  or    eax, (1 << 5)      ; PAE = Physical Address Extension
  mov   cr4, eax

  mov   ecx, 0xC0000080    ; EFER MSR
  rdmsr
  or    eax, (1 << 8)      ; enable long mode (LME)
  wrmsr

  ; Enable paging (this + LME → processor enters long mode on next far jump)
  mov   eax, cr0
  or    eax, (1 << 31)     ; enable paging
  mov   cr0, eax

  mov   esi, msg_paging_ok
  call  serial_puts32

  ; Reload GDT 
  lgdt  [gdt_desc]            ; GDT that includes 0x18 (64-bit CS)
  jmp   0x18:long_entry       ; load CS with L=1 → CPU switches to 64-bit


; -----------------------------------------------------
; Zero one 4 KiB page at EDI
; -----------------------------------------------------
%macro ZERO_PAGE 1
  mov edi, %1
  xor eax, eax
  mov ecx, 4096/4
  rep stosd
%endmacro


setup_paging:
  ZERO_PAGE pml4
  ZERO_PAGE pdpt
  ZERO_PAGE pd

  ; PML4[0] -> PDPT
  mov   eax, pdpt
  or    eax, PTE_FLAGS
  mov   [pml4], eax
  mov   dword [pml4 + 4], 0      ; high dword = 0

  ; PDPT[0] -> PD
  mov   eax, pd
  or    eax, PTE_FLAGS
  mov   [pdpt], eax
  mov   dword [pdpt + 4], 0

  ; PD[0] -> 2 MiB page starting at 0x00000000
  mov   eax, 0x00000000 | PTE_FLAGS | PTE_PS
  mov   [pd], eax
  mov   dword [pd + 4], 0

  ; PD[1] -> 2 MiB page starting at 0x00200000
  mov   eax, 0x00200000 | PTE_FLAGS | PTE_PS
  mov   [pd + 8], eax
  mov   dword [pd + 8 + 4], 0

  ret

; Detect CPUID availability by toggling EFLAGS.ID (bit 21)
cpuid_supported:
  pushfd
  pop     eax
  mov     ecx, eax
  xor     eax, (1 << 21)
  push    eax
  popfd
  pushfd
  pop     eax
  xor     eax, ecx
  bt      eax, 21
  jc      .ok
  stc
  ret
.ok:
  clc
  ret



BITS 64
SECTION .text64

%include "boot/serial64.asm"
extern _stack        ; from your linker script

long_entry:
  mov     ax, 0x20         ; 64-bit data selector
  mov     ds, ax
  mov     es, ax
  mov     ss, ax
  mov     fs, ax
  mov     gs, ax

  mov     rsp, _stack      ; top of your stage2 stack from .ld

  lea     rsi, [rel msg_lm_ok]
  call    serial_puts64

.hang:
  hlt
  jmp     .hang


; -------------------------
; Read-only data / GDT
; -------------------------
SECTION .rodata
align 8


; ---------------------------------------------------
; Flat GDT:
;   0x00: null
;   0x08: 32-bit code (base=0, limit=4GiB, D=1, G=1)
;   0x10: 32-bit data (base=0, limit=4GiB, D=1, G=1)
;   0x18: 64-bit code (L=1, D=0)
;   0x20: 64-bit data (L ignored)
; ---------------------------------------------------
gdt:
  dq 0x0000000000000000          ; null
  dq 0x00CF9A000000FFFF          ; 32c: base=0, limit=4GiB, P,R,X,DPL0,D=1,G=1
  dq 0x00CF92000000FFFF          ; 32d: base=0, limit=4GiB, P,R/W,DPL0,D=1,G=1
  dq 0x00209A0000000000          ; 64c: P,R,X,L=1 (limit/base ignored in long mode)
  dq 0x0000920000000000          ; 64d: P,R/W

gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt
gdt_end:

; ---------------------------------------------------
; Messages
; ---------------------------------------------------

msg_stage2      db "Stage 2: start", 13,10,0
msg_a20_ok      db "A20: enabled", 13,10,0
msg_a20_fail    db "A20: failed to enable", 13,10,0
msg_gdt_ok      db "GDT: loaded", 13,10,0
msg_pm_ok       db "Protected Mode: enabled", 13,10,0
msg_paging_ok   db "Paging: enabled (PAE, 2MiB pages)", 13,10,0
msg_lm_ok       db "Long Mode: entered (64-bit)", 13,10,0

; -------------------------
; Fatal paths (32-bit text so we can print a reason)
; -------------------------
[BITS 32]
SECTION .text32

fatal_no_cpuid:
  mov     esi, msg_no_cpuid
  call    serial_puts32
  jmp     fatal_halt

fatal_no_pae:
  mov     esi, msg_no_pae
  call    serial_puts32
  jmp     fatal_halt

fatal_no_longmode:
  mov     esi, msg_no_lm
  call    serial_puts32
  jmp     fatal_halt

fatal_halt:
.h:
  cli
  hlt
  jmp     .h

SECTION .rodata
msg_no_cpuid    db "FATAL: CPUID not supported", 13,10,0
msg_no_pae      db "FATAL: CPU lacks PAE", 13,10,0
msg_no_lm       db "FATAL: CPU lacks Long Mode", 13,10,0


