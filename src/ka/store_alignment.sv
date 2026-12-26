// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module store_alignment #(
    parameter int WIDTH = 8,
    localparam int STORE_WIDTH = WIDTH < 8 ? 8 : WIDTH
) (
    input logic clk_i,
    input logic assembling_i,
    input logic [1:0] offset_i,
    input logic [3:0] mask_i,
    input logic [WIDTH-1:0] read_slice_i,
    output logic [STORE_WIDTH-1:0] store_data_o,
    output logic [3:0] mask_o
);

  localparam int STORE_BYTES = STORE_WIDTH / 8;
  assign mask_o = mask_i << offset_i;

  if (WIDTH < 8) begin : pack_byte
    localparam int PARTIAL_BITS = 8 - WIDTH;
    logic [PARTIAL_BITS-1:0] partial;

    always_ff @(posedge clk_i) begin
      if (assembling_i) partial <= PARTIAL_BITS'({read_slice_i, partial} >> WIDTH);
    end
    assign store_data_o = {read_slice_i, partial};
  end else begin : store_slice

    localparam logic [1:0] OFFSET_MASK = 2'(STORE_BYTES - 1);
    assign store_data_o = read_slice_i << {offset_i & OFFSET_MASK, 3'b000};
  end

endmodule
