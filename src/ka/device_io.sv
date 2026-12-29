// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 Tiny Tapeout B.V.
//
// Devices that Linux can map itself (any privilege mode, data accesses only).
//   0x10500000 SPI control  write [0]: 1 selects the chip; read [31]: busy, [0]: cs_n
//   0x10500004 SPI data     write starts a byte (mode 0, MSB first); read: last byte
//   0x10500010 SPI divider  SCK = clk / (2 * (divider + 1))
//   0x10600000 GPIO enable  1: GPIO drives this uo_out pin
//   0x10600004 GPIO output
//   0x10600008 GPIO input   ui_in

module device_io (
    input logic clk_i,
    input logic reset_n_i,
    input logic valid_i,
    input logic gpio_i,           // address bit 21
    input logic [2:0] word_i,     // address bits 4:2
    input logic [31:0] wdata_i,
    input logic [3:0] wstrb_i,
    output logic [31:0] rdata_o,
    input logic [7:0] pins_i,
    output logic [7:0] pins_o,
    output logic [7:0] pins_enable_o,
    input logic spi_miso_i,
    output logic spi_cs_n_o,
    output logic spi_sclk_o,
    output logic spi_mosi_o
);
  wire write = valid_i && wstrb_i[0];
  logic [7:0] pins_meta, pins_sync;
  logic [7:0] divider, count, shift;
  logic [3:0] bits_left;
  logic sample;
  wire busy = bits_left != 0;
  assign spi_mosi_o = shift[7];

  always_ff @(posedge clk_i) begin
    pins_meta <= pins_i;
    pins_sync <= pins_meta;
    if (!reset_n_i) begin
      pins_o <= '0;
      pins_enable_o <= '0;
      divider <= '0;
      count <= '0;
      shift <= '0;
      bits_left <= '0;
      sample <= 1'b0;
      spi_cs_n_o <= 1'b1;
      spi_sclk_o <= 1'b0;
    end else begin
      if (write && gpio_i && word_i == 0) pins_enable_o <= wdata_i[7:0];
      if (write && gpio_i && word_i == 1) pins_o <= wdata_i[7:0];
      if (write && !gpio_i && word_i == 0) spi_cs_n_o <= !wdata_i[0];
      if (write && !gpio_i && word_i == 4) divider <= wdata_i[7:0];
      if (busy) begin
        if (count != 0) count <= count - 1'b1;
        else begin
          count <= divider;
          spi_sclk_o <= !spi_sclk_o;
          if (!spi_sclk_o) sample <= spi_miso_i;
          else begin
            shift <= {shift[6:0], sample};
            bits_left <= bits_left - 1'b1;
          end
        end
      end else if (write && !gpio_i && word_i == 1) begin
        shift <= wdata_i[7:0];
        count <= divider;
        bits_left <= 4'd8;
      end
    end
  end

  always_comb begin
    rdata_o = '0;
    case ({gpio_i, word_i})
      4'b0_000: rdata_o = {busy, 30'b0, spi_cs_n_o};
      4'b0_001: rdata_o[7:0] = shift;
      4'b0_100: rdata_o[7:0] = divider;
      4'b1_000: rdata_o[7:0] = pins_enable_o;
      4'b1_001: rdata_o[7:0] = pins_o;
      4'b1_010: rdata_o[7:0] = pins_sync;
      default: ;
    endcase
  end
  wire _unused = &{wdata_i[31:8], wstrb_i[3:1], 1'b0};
endmodule
