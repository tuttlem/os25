; ---------------------------------------------------------
; boot/serial.asm: Basic serial communication routines
; ---------------------------------------------------------

%define COM1 0x3F8

; ---------------------------------------------------------
; serial_init: initialize the serial line
; ---------------------------------------------------------
serial_init:
  ; disable interrupts
  mov   dx, COM1 + 1
  xor   ax, ax
  out   dx, al

  ; DLAB=1
  mov   dx, COM1 + 3
  mov   al, 0x80
  out   dx, al

  ; divistor = 1 (115200 baud)
  mov   dx, COM1 + 0
  mov   al, 0x01
  out   dx, al
  mov   dx, COM1 + 1
  xor   al, al
  out   dx, al

  ; 8N1, DLAB=0
  mov   dx, COM1 + 3
  mov   al, 0x03
  out   dx, al

  ; FIFO enable/clear
  mov   dx, COM1 + 2
  mov   al, 0xC7
  out   dx, al

  ; RTS/DSR
  mov   dx, COM1 + 4
  mov   al, 0x0B
  out   dx, al

  ret

; ---------------------------------------------------------
; serial_wait: wait until the transmitter holding resiter
;              is empty
; ---------------------------------------------------------
serial_wait_tx:
  push  ax
  push  dx

  mov   dx, COM1 + 5
.wait:
  in    al, dx
  test  al, 0x20
  jz    .wait
  
  pop   dx
  pop   ax
  ret


; ---------------------------------------------------------
; serial_putc: write a single character to the serial
; in:
;   AL = character
; ---------------------------------------------------------
serial_putc:
  push  dx
  call  serial_wait_tx
  mov   dx, COM1
  out   dx, al
  pop   dx
  ret

; ---------------------------------------------------------
; serial_puts: write a zero-terminated string to the serial
; in:
;   DS:SI -> string
; ---------------------------------------------------------
serial_puts:
  push  ax
  push  si
.next:
  lodsb
  test  al, al
  jz    .done
  call  serial_putc
  jmp   .next
.done:
  pop   si
  pop   ax
  ret
