/*
 * Copyright (c) 2026 Hirosh Dabui (KianV Angstroem), Tiny Tapeout B.V. (port)
 * SPDX-License-Identifier: Apache-2.0
 */
`default_nettype none
`include "variant.vh"

module tt_um_kianv_angstrom (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
`ifdef KA_CACHE_4K
  localparam integer CACHE_BYTES = 4096;
`elsif KA_CACHE_2K
  localparam integer CACHE_BYTES = 2048;
`else
  localparam integer CACHE_BYTES = 1024;
`endif
`ifdef KA_TLB_64
  localparam integer TLB_ENTRIES_PER_BANK = 32;
`else
  localparam integer TLB_ENTRIES_PER_BANK = 128;
`endif

  wire reboot_req;
  reg [2:0] release_pipe;
  always @(posedge clk)
    if (!rst_n || reboot_req) release_pipe <= 3'b0;
    else release_pipe <= {release_pipe[1:0], 1'b1};
  wire reset_n = &release_pipe;

  wire sclk_en;
  wire [3:0] select_n, dq_out, dq_oe;
  wire [3:0] dq_in = {uio_in[5:4], uio_in[2:1]};

  kianv_angstrom_soc #(
      .CLK_HZ(40_000_000),
      .CACHE_BYTES(CACHE_BYTES),
      .TLB_ENTRIES_PER_BANK(TLB_ENTRIES_PER_BANK)
  ) soc (
      .clk_i(clk),
      .reset_n_i(reset_n),
      .rx_i(ui_in[3]),
      .tx_o(uo_out[4]),
      .halted_o(uo_out[3]),
      .reboot_req_o(reboot_req),
      .sclk_en_o(sclk_en),
      .mtime_tap_o(uo_out[7]),
      .cs_n_o(select_n),
      .dq_i(dq_in),
      .dq_o(dq_out),
      .dq_oe_o(dq_oe),
      .config_miso_i(ui_in[0]),
      .config_cs_n_o(uo_out[0]),
      .config_sclk_o(uo_out[1]),
      .config_mosi_o(uo_out[2])
  );
  assign uo_out[6:5] = 2'b0;

  // Pad registers, as in boards/common/qspi_pads.sv
  reg [3:0] drive, value, cs_n;
  always @(posedge clk) begin
    drive <= dq_oe;
    value <= dq_out;
    cs_n  <= reset_n ? select_n : 4'hf;
  end
  wire sclk = ~clk & sclk_en;

  // QSPI Pmod: CS0 (flash), SD0, SD1, SCK, SD2, SD3, CS1 (RAM A), CS2 (RAM B)
  assign uio_out = {cs_n[1], cs_n[0], value[3:2], sclk, value[1:0], cs_n[2]};
  assign uio_oe  = {2'b11, drive[3:2], 1'b1, drive[1:0], 1'b1};

  wire _unused = &{ena, ui_in[7:4], ui_in[2:1], uio_in[7:6], uio_in[3], uio_in[0], cs_n[3], 1'b0};
endmodule
