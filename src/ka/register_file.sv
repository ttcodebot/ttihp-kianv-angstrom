// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0
// Modified for IHP SRAM: two single-port banks (even / odd byte of a register)
// replace the 1R1W RAM. The serial datapath always reads a byte of the other
// parity than the one it writes. The spare half of the banks holds the cache
// tags, which are only used while the CPU waits in FETCH or MEMORY.

module register_file #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic [5:0] rs_i,
    input logic [5:0] rd_i,
    input logic [kianv_angstrom_pkg::BIT_INDEX_WIDTH-1:0] read_bit_offset_i,
    input logic [kianv_angstrom_pkg::BIT_INDEX_WIDTH-1:0] write_bit_offset_i,
    input logic write_i,
    input logic [WIDTH-1:0] wdata_i,
    output logic [WIDTH-1:0] rdata_o,

    input logic tag_select_i,
    input logic tag_write_i,
    input logic [6:0] tag_addr_i,
    input logic [15:0] tag_wdata_i,
    output logic [15:0] tag_rdata_o
);
  if (WIDTH != 8) begin : invalid_width
    initial $fatal(1, "The banked register file needs an 8-bit datapath");
  end

  wire write = write_i && rd_i[4:0] != 0;
  wire [1:0] read_byte = read_bit_offset_i[4:3];
  wire [1:0] write_byte = write_bit_offset_i[4:3];

  wire write_lo = write && write_byte[0] == 1'd0;
  ka_reg_sram mem_lo (
      .clk_i(clk_i),
      .write_i(tag_select_i ? tag_write_i : write_lo),
      .addr_i(tag_select_i ? {1'b1, tag_addr_i}
              : write_lo ? {1'b0, rd_i, write_byte[1]} : {1'b0, rs_i, read_byte[1]}),
      .wdata_i(tag_select_i ? tag_wdata_i[0+:8] : wdata_i),
      .rdata_o(tag_rdata_o[0+:8])
  );
  wire write_hi = write && write_byte[0] == 1'd1;
  ka_reg_sram mem_hi (
      .clk_i(clk_i),
      .write_i(tag_select_i ? tag_write_i : write_hi),
      .addr_i(tag_select_i ? {1'b1, tag_addr_i}
              : write_hi ? {1'b0, rd_i, write_byte[1]} : {1'b0, rs_i, read_byte[1]}),
      .wdata_i(tag_select_i ? tag_wdata_i[8+:8] : wdata_i),
      .rdata_o(tag_rdata_o[8+:8])
  );

  logic read_zero, read_odd;
  always_ff @(posedge clk_i) begin
    read_zero <= rs_i[4:0] == 0;
    read_odd  <= read_byte[0];
  end
  assign rdata_o = read_zero ? '0 : read_odd ? tag_rdata_o[15:8] : tag_rdata_o[7:0];
endmodule
