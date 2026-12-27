# KianV Angstroem on Tiny Tapeout: how many tiles?

Area experiment on IHP SG13CMOS5L, based on [splinedrive/kianv-angstrom](https://github.com/splinedrive/kianv-angstrom) (commit 1c3c71f, Apache-2.0, Hirosh Dabui). Not a tapeout submission.

| Branch   | Tiles    | Cache | TLB entries | Result                              |
| -------- | -------- | ----- | ----------- | ----------------------------------- |
| `12t`    | 12 (3x4) | 4 KB  | 256         | Hardens at 40 MHz, precheck passes  |
| `8t-min` | 8 (4x2)  | 1 KB  | 64          | Hardens at 40 MHz, precheck passes  |

Did not work: 8 tiles with a 256-entry TLB (routing does not converge), 8 tiles with a 2 KB cache (too full), 6 tiles (the cells do not fit).

Linux 7.4 boots to a small test `/init` on both in RTL simulation. `8t-min` takes 1.7x as many cycles to boot as `12t`, and 1.9x to 6.9x in the user-space tests (2.4x over the whole run).

Open: 40 MHz is met inside the tile only (the QSPI round trip through the mux, pads and Pmod is not constrained), a few antenna, slew and capacitance violations, a 40 MHz firmware profile and device tree are needed, and the SRAM power scheme is not proven in silicon.

Changes to the original RTL (`src/ka`): single-port SRAMs, cache tags moved into the unused half of the register file SRAM, TLB entries packed into 32 bits, timer RAM replaced by a shift register.
