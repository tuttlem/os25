# Raw-boot: MBR + stage2 + 64-bit kernel
CC64 = x86_64-elf-gcc
LD64 = x86_64-elf-ld
OBJCOPY = x86_64-elf-objcopy
NASM = nasm

NASM_BIN_FLAGS  := -Wall -O0 -w-reloc-abs-word -w-reloc-abs-dword
NASM_ELF_FLAGS  := -f elf32 -g -F dwarf -Wall -O0 -w-reloc-abs-word -w-reloc-abs-dword -w-reloc-abs-qword

LD_FLAGS        := -m elf_i386 -nostdlib -z noseparate-code
OBJCOPY_FLAGS   := -O binary

BOOTDIR = boot
OBJDIR = build

all: os.img

$(OBJDIR):
	mkdir -p $(OBJDIR)

# --- Stage 1 (flat) ---
$(BOOTDIR)/boot.bin: $(BOOTDIR)/boot.asm | $(OBJDIR)
	$(NASM) $(NASM_BIN_FLAGS) -f bin $< -o $@

# --- Stage 2 (ELF -> BIN) ---
$(OBJDIR)/stage2.o: $(BOOTDIR)/stage2.asm $(BOOTDIR)/serial16.asm $(BOOTDIR)/serial32.asm $(BOOTDIR)/serial64.asm | $(OBJDIR)
	$(NASM) $(NASM_ELF_FLAGS) $< -o $@

$(OBJDIR)/stage2.elf: $(OBJDIR)/stage2.o $(BOOTDIR)/stage2.ld
	$(LD64) $(LD_FLAGS) -T $(BOOTDIR)/stage2.ld -o $@ $<

$(BOOTDIR)/stage2.bin: $(OBJDIR)/stage2.elf
	$(OBJCOPY) $(OBJCOPY_FLAGS) $< $@
	# pad to 16 sectors (8 KiB) so BIOS int13h read matches your DAP
	truncate -s 8192 $@
	
os.img: boot/boot.bin boot/stage2.bin
	rm -f $@
	dd if=boot/boot.bin   of=$@ bs=512 count=1 conv=notrunc
	dd if=boot/stage2.bin of=$@ bs=512 seek=1  conv=notrunc
	truncate -s $$((32*512)) $@
	#dd if=kernel.bin      of=$@ bs=512 seek=32 conv=notrunc

run: os.img
	qemu-system-x86_64 -drive file=os.img,format=raw,if=ide,media=disk -serial stdio -debugcon file:debug.log -global isa-debugcon.iobase=0xe9 -display none -no-reboot -no-shutdown -d guest_errors,cpu_reset -D qemu.log

clean:
	rm -rf build os.img kernel.bin boot/*.bin *.log
