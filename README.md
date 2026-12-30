# KianV Angstroem on Tiny Tapeout: how many tiles?

Area experiment on IHP SG13CMOS5L, based on [splinedrive/kianv-angstrom](https://github.com/splinedrive/kianv-angstrom) (commit 1c3c71f, Apache-2.0, Hirosh Dabui). Not a tapeout submission.

| Branch      | Tiles    | Cache | TLB entries | Result                             |
| ----------- | -------- | ----- | ----------- | ---------------------------------- |
| `12t-final` | 12 (3x4) | 4 KB  | 256         | Hardens at 40 MHz, precheck passes |
| `12t-plus`  | 12 (3x4) | 4 KB  | 256         | Superseded by `12t-final`: up to 4 ns edges at the SRAM pins |
| `12t`       | 12 (3x4) | 4 KB  | 256         | Hardens at 40 MHz, precheck passes |
| `8t-min`    | 8 (4x2)  | 1 KB  | 64          | Hardens at 40 MHz, precheck passes |

`12t` is the original feature set. `12t-final` adds hardware multiply / divide and atomics (RV32IMA), 16 MB of flash, GPIO and SPI that Linux can map, a programmable UART divider and selectable QSPI read timing. The unmodified Linux image runs in 25% fewer cycles than on `12t`.

## QSPI read timing

Read data has to make the round trip clk -> SCK pin -> memory -> DQ pin -> register. `ui_in[1:0]`, sampled while `rst_n` is low, selects when it is taken. Round trips that work, from simulation with pin delays:

| Mode | Taken after | At 40 MHz    |
| ---- | ----------- | ------------ |
| 0    | 1 cycle     | up to 24 ns  |
| 1    | 1.5 cycles  | 18 to 37 ns  |
| 2    | 2 cycles    | 30 to 48 ns  |

About 19 ns is expected (10 ns estimated for the pads and mux, 6 to 7 ns for the memory, the rest for the board and the tile). No CMOS5L silicon has been measured. Mode 0 works for any round trip when the clock is slow enough.

## Software and tests

- `sw/firmware-devices.patch`: lets Linux map the devices and the upper flash. Applies to the upstream firmware.
- `sw/board-40mhz`: upstream board profile and device tree for 40 MHz.
- `sw/linux-device-test.c`: uses the devices from Linux. Needs a kernel with `CONFIG_DEVMEM=y`.
- `sw/micropython`: MicroPython 1.28 without Linux, directly on the chip (`link.ld`) or on the firmware (`link_fw.ld`, `-DKV_SBI`). Experimental; the Makefile has local paths.
- `test/muldiv_amo_io.py`: generates a self-checking flash image for the new instructions and devices.
- `test/gate-level`: the same on the final netlist, with pin delays and random power-up state. Local paths.

## Open

- The QSPI round trip needs to be measured, or simulated with the real mux and pads.
- A few edges at the SRAM pins are up to 1.1 ns, outside the 0.6 ns range of the SRAM timing model. One antenna and one capacitance violation.
- The gate-level simulation has no cell delays (timing is covered by STA only).
- The SRAM power scheme is not proven in silicon. The IR drop report is disabled.

Changes to the original RTL (`src/ka`): single-port SRAMs, cache tags moved into the unused half of the register file SRAM, TLB entries packed into 32 bits, timer RAM replaced by a shift register.
