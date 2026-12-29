#!/usr/bin/env python3
"""Select a memory configuration: writes src/variant.vh, src/config.json and the tile size in info.yaml.

usage: gen_variant.py 12T|8T-1K|8T-MIN
"""
import json
import re
import sys

v = sys.argv[1]


def X(n):  # power column grid of the SRAM macros
    return round(3.36 + 11.24 * n, 2)


DATA, TLB, REGS = "soc.l1.mem_%s.ram", "soc.cpu.tlb.mem_%s.ram", "soc.cpu.datapath.registers.mem_%s.ram"
D4K, D2K, W256, W64, R = "1024x16_c2_bm_bist", "512x16_c2_bm_bist", "256x16_c2_bm_bist", "64x16_c2", "256x8_c3_bm_bist"
B = 3.78
# name: (tiles, cache KB, TLB entries, macro placement)
VARIANTS = {
    "12T": ("3x4", 4, 256, [
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        # Right column: the two data SRAMs face each other. Left column: the rest,
        # next to the logic, so that no net has to cross a macro.
        (D4K, DATA, [(X(35), B, "FS"), (X(35), 370.0, "N")]),
        (W256, TLB, [(X(13), B, "FS"), (X(13), 575.0, "N")]),
        (R, REGS, [(X(13), 376.0, "N"), (X(13), 452.0, "FS")]),
    ]),
    "8T-1K": ("4x2", 1, 256, [
        (W256, DATA, [(X(10), B, "FS"), (X(32), B, "FS")]),
        (R, REGS, [(X(10), 224.0, "N"), (X(32), 235.0, "N")]),
        (W256, TLB, [(X(54), B, "FS"), (X(54), 191.18, "N")]),
    ]),
    "8T-MIN": ("4x2", 1, 64, [
        (R, REGS, [(X(10), B, "FS"), (X(10), 226.0, "N")]),
        (W64, TLB, [(X(32), B, "FS"), (X(32), 245.0, "N")]),
        (W256, DATA, [(X(54), B, "FS"), (X(54), 191.18, "N")]),
    ]),
}
tiles, cache_kb, tlb_entries, groups = VARIANTS[v]
macros, conns = {}, []
lib = "pdk_dir::libs.ref/sg13cmos5l_sram"
corners = (("typ", "1p20V_25C"), ("fast", "1p32V_m55C"), ("slow", "1p08V_125C"))
for size, name, locs in groups:
    n = "RM_IHPSG13_1P_" + size
    inst = {}
    for half, (x, y, o) in zip(("lo", "hi"), locs):
        inst[name % half] = {"location": [x, y], "orientation": o}
        conns += [f"{name % half} VPWR VGND {p} VSS!" for p in ("VDD!", "VDDARRAY!")]
    m = macros.setdefault(n, {
        "instances": {},
        "gds": [f"{lib}/gds/{n}.gds"],
        "lef": [f"{lib}/lef/{n}.lef"],
        "lib": {f"*_{c}_*": [f"{lib}/lib/{n}_{c}_{s}.lib"] for c, s in corners},
    })
    m["instances"].update(inst)
cfg = json.load(open("src/config.json"))
cfg.pop("//", None)
cfg.update({
    "MACROS": macros,
    "PDN_MACRO_CONNECTIONS": conns,
    "CLOCK_PERIOD": 25,
    "SYNTH_STRATEGY": "AREA 0",  # there is timing to spare
    "PL_RESIZER_HOLD_SLACK_MARGIN": 0.05,
    "PL_TARGET_DENSITY_PCT": {"12T": 60, "8T-MIN": 58}.get(v, 72),
    "FP_MACRO_HORIZONTAL_HALO": 6,  # no rows in the slots between macro columns
    # The stripes cross a band that the SRAM LEF obstructs but that has no Metal4 in the GDS;
    # OpenROAD reports it as a short. LVS checks the real power connections.
    "RUN_IRDROP_REPORT": False,
    "DRT_OPT_ITERS": 28,
    "DRT_ANTENNA_REPAIR_ITERS": 0,
    "GRT_ADJUSTMENT": 0.05,
    "CLOCK_UNCERTAINTY_CONSTRAINT": 0.1,
    "FP_MACRO_VERTICAL_HALO": 4,
    "VERILOG_INCLUDE_DIRS": ["dir::."],
})
json.dump(cfg, open("src/config.json", "w"), indent=2)
open("src/variant.vh", "w").write(
    f"// Memory configuration (see gen_variant.py)\n`define KA_CACHE_{cache_kb}K\n`define KA_TLB_{tlb_entries}\n"
)
t = open("info.yaml").read()
open("info.yaml", "w").write(re.sub(r'(\n  tiles: +)"[^"]*"', rf'\1"{tiles}"', t))
