ENTRY(kv_start)
SECTIONS {
 .text 0x80000000 : { *(.kvinit) *(.text*) *(.rodata*) *(.srodata*) . = ALIGN(4); }
 _sidata = LOADADDR(.data);
 .data 0x80100000 : AT(ADDR(.text)+SIZEOF(.text)) { _sdata = .; *(.data*) *(.sdata*) . = ALIGN(4); _edata = .; __global_pointer$ = . ; }
 .bss (NOLOAD) : { _sbss = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(4); _ebss = .; }
 _estack = 0x80200000;
 /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.eh_frame*) *(.note*) }
}
