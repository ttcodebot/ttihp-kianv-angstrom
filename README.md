# KianV Angstroem on Tiny Tapeout: how many tiles?

Area experiment on IHP SG13CMOS5L, based on [splinedrive/kianv-angstrom](https://github.com/splinedrive/kianv-angstrom) (commit 1c3c71f, Apache-2.0, Hirosh Dabui). Not a tapeout submission.

| Branch  | Tiles    | Cache | TLB entries |
| ------- | -------- | ----- | ----------- |
| `12t`   | 12 (3x4) | 4 KB  | 256         |
| `8t-2k` | 8 (4x2)  | 2 KB  | 64          |
| `8t-1k` | 8 (4x2)  | 1 KB  | 256         |

Changes to the original RTL (`src/ka`): single-port SRAMs, cache tags moved into the unused half of the register file SRAM, TLB entries packed into 32 bits, timer RAM replaced by a shift register.
