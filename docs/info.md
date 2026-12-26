## How it works

Area experiment: [KianV Angstroem](https://github.com/splinedrive/kianv-angstrom) by Hirosh Dabui, with its block RAMs mapped to IHP SRAM macros.
`gen_variant.py` selects the memory configuration.

## How to test

Not intended for tapeout as is. Connect a QSPI Pmod to the bidirectional pins and a UART to `ui[3]` / `uo[4]`.

## External hardware

Tiny Tapeout QSPI Pmod
