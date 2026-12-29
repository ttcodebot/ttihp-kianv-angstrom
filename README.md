# KianV Angstroem on Tiny Tapeout: how many tiles?

Area experiment on IHP SG13CMOS5L, based on [splinedrive/kianv-angstrom](https://github.com/splinedrive/kianv-angstrom) (commit 1c3c71f, Apache-2.0, Hirosh Dabui). Not a tapeout submission.

| Branch     | Tiles    | Cache | TLB entries | Result                             |
| ---------- | -------- | ----- | ----------- | ---------------------------------- |
| `12t`      | 12 (3x4) | 4 KB  | 256         | Hardens at 40 MHz, precheck passes |
| `12t-plus` | 12 (3x4) | 4 KB  | 256         | Hardens at 40 MHz, precheck passes |
| `8t-min`   | 8 (4x2)  | 1 KB  | 64          | Hardens at 40 MHz, precheck passes |

`12t-plus` adds hardware multiply / divide and atomics (RV32IMA), 16 MB of flash, GPIO and SPI that Linux can map, and a programmable UART divider. The unmodified Linux image runs in 25% fewer cycles than on `12t`.

- `sw/firmware-devices.patch`: lets Linux map the devices and the upper flash. Applies to the upstream firmware.
- `sw/linux-device-test.c`: uses them from Linux. Needs a kernel with `CONFIG_DEVMEM=y`.
- `sw/micropython`: MicroPython 1.28 without Linux, directly on the chip (`link.ld`) or on the firmware (`link_fw.ld`, `-DKV_SBI`). Experimental; the Makefile has local paths.
- `test/muldiv_amo_io.py`: generates a self-checking flash image for the new instructions and devices.

Open: 40 MHz is met inside the tile only (the QSPI round trip through the mux, pads and Pmod is not constrained), a few antenna, slew and capacitance violations, no gate-level simulation of `12t-plus`, a 40 MHz firmware profile and device tree are needed, and the SRAM power scheme is not proven in silicon.

Changes to the original RTL (`src/ka`): single-port SRAMs, cache tags moved into the unused half of the register file SRAM, TLB entries packed into 32 bits, timer RAM replaced by a shift register.
