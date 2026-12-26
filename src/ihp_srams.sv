// SPDX-License-Identifier: Apache-2.0
// Thin wrappers around the IHP single-port SRAM macros (BIST tied off) and
// their black-box declarations. All macros are 236.8 um wide with identical
// Metal4 power columns, so they can be stacked under the same tile stripes.
`default_nettype none
`include "variant.vh"

`ifndef SIM
`define BB(NAME, AW, DW) \
(* blackbox *) module NAME ( \
    input wire A_CLK, A_MEN, A_WEN, A_REN, A_DLY, \
    input wire [AW-1:0] A_ADDR, input wire [DW-1:0] A_DIN, A_BM, \
    output wire [DW-1:0] A_DOUT, \
    input wire A_BIST_CLK, A_BIST_EN, A_BIST_MEN, A_BIST_WEN, A_BIST_REN, \
    input wire [AW-1:0] A_BIST_ADDR, input wire [DW-1:0] A_BIST_DIN, A_BIST_BM); \
endmodule
/* verilator lint_off UNDRIVEN */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off DECLFILENAME */
`BB(RM_IHPSG13_1P_1024x16_c2_bm_bist, 10, 16)
`BB(RM_IHPSG13_1P_512x16_c2_bm_bist, 9, 16)
`BB(RM_IHPSG13_1P_256x16_c2_bm_bist, 8, 16)
`BB(RM_IHPSG13_1P_256x8_c3_bm_bist, 8, 8)
(* blackbox *) module RM_IHPSG13_1P_64x16_c2 (
    input wire A_CLK, A_MEN, A_WEN, A_REN, A_DLY,
    input wire [5:0] A_ADDR, input wire [15:0] A_DIN, output wire [15:0] A_DOUT);
endmodule
/* verilator lint_on DECLFILENAME */
/* verilator lint_on UNUSEDSIGNAL */
/* verilator lint_on UNDRIVEN */
`endif

`define PORTS(AW, DW) \
      .A_CLK(clk_i), .A_MEN(1'b1), .A_WEN(write_i), .A_REN(!write_i), .A_DLY(1'b1), \
      .A_ADDR(addr_i), .A_DIN(wdata_i), .A_DOUT(rdata_o), .A_BM(mask_i), \
      .A_BIST_CLK(1'b0), .A_BIST_EN(1'b0), .A_BIST_MEN(1'b0), .A_BIST_WEN(1'b0), .A_BIST_REN(1'b0), \
      .A_BIST_ADDR({AW{1'b0}}), .A_BIST_DIN({DW{1'b0}}), .A_BIST_BM({DW{1'b0}})

// Half of the cache data array: 16 bits wide, nibble writes
module ka_data_sram #(parameter integer AW = 8) (
    input wire clk_i, input wire write_i, input wire [AW-1:0] addr_i,
    input wire [15:0] mask_i, input wire [15:0] wdata_i, output wire [15:0] rdata_o);
`ifdef KA_CACHE_4K
  RM_IHPSG13_1P_1024x16_c2_bm_bist ram (`PORTS(10, 16));
`elsif KA_CACHE_2K
  RM_IHPSG13_1P_512x16_c2_bm_bist ram (`PORTS(9, 16));
`else
  RM_IHPSG13_1P_256x16_c2_bm_bist ram (`PORTS(8, 16));
`endif
endmodule

// Half of the TLB: 16 bits wide, whole-word writes
module ka_tlb_sram #(parameter integer AW = 8) (
    input wire clk_i, input wire write_i, input wire [AW-1:0] addr_i,
    input wire [15:0] wdata_i, output wire [15:0] rdata_o);
`ifdef KA_TLB_64
  RM_IHPSG13_1P_64x16_c2 ram (
      .A_CLK(clk_i), .A_MEN(1'b1), .A_WEN(write_i), .A_REN(!write_i), .A_DLY(1'b1),
      .A_ADDR(addr_i), .A_DIN(wdata_i), .A_DOUT(rdata_o));
`else
  wire [15:0] mask_i = 16'hffff;
  RM_IHPSG13_1P_256x16_c2_bm_bist ram (`PORTS(8, 16));
`endif
endmodule

// Half of the register file and of the cache tags
module ka_reg_sram (
    input wire clk_i, input wire write_i, input wire [7:0] addr_i,
    input wire [7:0] wdata_i, output wire [7:0] rdata_o);
  wire [7:0] mask_i = 8'hff;
  RM_IHPSG13_1P_256x8_c3_bm_bist ram (`PORTS(8, 8));
endmodule
`default_nettype wire
