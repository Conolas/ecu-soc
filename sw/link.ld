ENTRY(_start)

MEMORY {
  ROM (rx)  : ORIGIN = 0x00000000, LENGTH = 8K
  RAM (rwx) : ORIGIN = 0x20000000, LENGTH = 4K
}

SECTIONS {
  .vectors 0x00000000 : {
    KEEP(*(.vectors))
  } > ROM

  .text 0x00000080 : {
    KEEP(*(.text.start))
    *(.text*)
    *(.rodata*)
  } > ROM

  /DISCARD/ : { *(.eh_frame*) *(.comment) *(.riscv.attributes) }
}
