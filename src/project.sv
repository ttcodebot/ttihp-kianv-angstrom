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

  wire [7:0] soc_out, gpio_out, gpio_enable;
  wire config_cs_n, config_sclk, config_mosi, spi_cs_n, spi_sclk, spi_mosi;

  wire sclk_en;
  wire [3:0] select_n, dq_out, dq_oe;
  // Read data leaves the memory on a falling SCK (rising clk) and is taken
  //   mode 0: 1 clk cycle later    round trip < T            (always works at a slow clock)
  //   mode 1: 1.5 cycles later     0.5 T < round trip < 1.5 T
  //   mode 2: 2 cycles later       T < round trip < 2 T
  // where the round trip is clk -> SCK pin -> memory -> DQ pin -> register.
  // The mode is taken from ui_in[1:0] while rst_n is low.
  reg [1:0] read_mode;
  reg [3:0] dq_half;
  wire [3:0] dq_pins = {uio_in[5:4], uio_in[2:1]};
  always @(posedge clk) if (!rst_n) read_mode <= ui_in[1:0];
  always @(negedge clk) dq_half <= dq_pins;
  wire [3:0] dq_in = read_mode == 2'd1 ? dq_half : dq_pins;

  kianv_angstrom_soc #(
      .CLK_HZ(40_000_000),
      .CACHE_BYTES(CACHE_BYTES),
      .TLB_ENTRIES_PER_BANK(TLB_ENTRIES_PER_BANK)
  ) soc (
      .clk_i(clk),
      .reset_n_i(reset_n),
      .rx_i(ui_in[3]),
      .tx_o(soc_out[4]),
      .halted_o(soc_out[3]),
      .reboot_req_o(reboot_req),
      .sclk_en_o(sclk_en),
      .mtime_tap_o(soc_out[7]),
      .cs_n_o(select_n),
      .read_late_i(|read_mode),
      .dq_i(dq_in),
      .dq_o(dq_out),
      .dq_oe_o(dq_oe),
      .config_miso_i(ui_in[2]),
      .config_cs_n_o(config_cs_n),
      .config_sclk_o(config_sclk),
      .config_mosi_o(config_mosi),
      .pins_i(ui_in),
      .pins_o(gpio_out),
      .pins_enable_o(gpio_enable),
      .spi_cs_n_o(spi_cs_n),
      .spi_sclk_o(spi_sclk),
      .spi_mosi_o(spi_mosi)
  );
  // The firmware's bit-banged SPI and the SPI block share the pins
  assign soc_out[0] = config_cs_n && spi_cs_n;
  assign soc_out[1] = config_sclk || spi_sclk;
  assign soc_out[2] = spi_cs_n ? config_mosi : spi_mosi;
  assign soc_out[6:5] = 2'b0;
  assign uo_out = (gpio_out & gpio_enable) | (soc_out & ~gpio_enable);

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

  wire _unused = &{ena, uio_in[7:6], uio_in[3], uio_in[0], cs_n[3], 1'b0};
endmodule
