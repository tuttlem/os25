/* boot/stage2.ld
 *
 * Link Stage 2 to execute at physical 0x00008000.
 * We emit ELF32, then objcopy -> flat binary.
 */

OUTPUT_FORMAT("elf32-i386")
OUTPUT_ARCH(i386)
ENTRY(_entry_stub)

/* Stage 2 physical load address. BIOS reads us to 0x00008000 */
PHYS_BASE = 0x00008000;

SECTIONS
{
  /* Start mapping at 0x8000 so DS=0 works with labels exactly as in your blog */
  . = PHYS_BASE;

  /* Put the fixed entry stub first so 0x8000 is always executable */
  .entry ALIGN(16) : {
    KEEP(*(.entry))
  }

  /* 16-bit real-mode part (prints, A20, lgdt, PE flip, far jump) */
  .text16 ALIGN(16) : {
    *(.text16*)
    *(.rodata16*)
    *(.data16*)
  }

  /* 32-bit protected-mode part (pm_entry, 32-bit serial, etc.) */
  .text32 ALIGN(16) : {
    *(.text32*)
    *(.rodata32*)
    *(.data32*)
  }

  .text64 ALIGN(16) : { 
    *(.text64*) 
    *(.rodata64*) 
    *(.data64*) 
  }

  /* Constant data (GDT, strings) */
  .rodata ALIGN(16) : {
    *(.rodata*)
  }

  /* Small mutable data (if any) */
  .data ALIGN(16) : {
    *(.data*)
  }

  /* Uninitialized memory: give ourselves a stack and paging tables here */
  .bss (NOLOAD) : ALIGN(0x1000)
  {
    /* regular .bss first */
    *(.bss*)
    *(COMMON)

    /* 4KiB-aligned page tables for Part 5 */
    . = ALIGN(0x1000);
    pml4 = .;   . += 4096;         /* 512 entries x 8 bytes (we’ll zero at runtime) */

    . = ALIGN(0x1000);
    pdpt = .;   . += 4096;

    . = ALIGN(0x1000);
    pd   = .;   . += 4096;

    /* Optional PT if you later want 4KiB pages instead of PS=1 2MiB pages */
    /* . = ALIGN(0x1000); */
    /* pt   = .;   . += 4096; */

    /* A simple 16 KiB kernel stack (grows downward) */
    . = ALIGN(16);
    _stack_bottom = .;
    . += 16 * 1024;
    _stack = .;                   /* exported top-of-stack symbol */
  }

  /DISCARD/ : {
    *(.comment) *(.note*) *(.eh_frame) *(.eh_frame_hdr)
    *(.rel*) *(.stab*) *(.gnu*) *(.got*) *(.got.plt*) *(.plt*)
  }
}

