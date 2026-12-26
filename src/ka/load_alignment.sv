// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module load_alignment #(
    parameter int WIDTH = 8,
    localparam int SLICES = kianv_angstrom_pkg::XLEN / WIDTH,
    localparam int SLICE_INDEX_WIDTH = SLICES == 1 ? 1 : $clog2(SLICES)
) (
    input logic [31:0] insn_i,
    input logic [SLICE_INDEX_WIDTH-1:0] slice_index_i,
    input logic [1:0] offset_i,
    input logic [1:0] byte_index_i,
    input kianv_angstrom_pkg::mem_format_t format_i,
    input logic loading_i,
    input logic extend_i,
    input logic sign_i,
    output logic [WIDTH-1:0] load_slice_o,
    output logic [WIDTH-1:0] insn_slice_o,
    output logic sign_o
);

  localparam int BYTE_BITS = kianv_angstrom_pkg::BYTE_BITS;
  localparam int HALF_BITS = 2 * BYTE_BITS;

  if (WIDTH <= BYTE_BITS) begin : narrow_load
    localparam int SLICES_PER_BYTE = BYTE_BITS / WIDTH;
    logic [SLICE_INDEX_WIDTH-1:0] first_slice;
    logic [SLICE_INDEX_WIDTH-1:0] index;
    assign first_slice  = SLICE_INDEX_WIDTH'(offset_i * SLICES_PER_BYTE);
    assign index        = loading_i ? first_slice + slice_index_i : slice_index_i;
    assign insn_slice_o = insn_i[index*WIDTH+:WIDTH];
    assign sign_o       = insn_slice_o[WIDTH-1];
    assign load_slice_o = extend_i ? {WIDTH{sign_i}} : insn_slice_o;
  end else begin : wide_load

    logic [1:0] index;
    assign index = loading_i ? offset_i + byte_index_i : byte_index_i;
    assign insn_slice_o = WIDTH'(insn_i >> (index * BYTE_BITS));

    logic [BYTE_BITS-1:0] byte_data;
    logic [HALF_BITS-1:0] half_data;
    assign byte_data = insn_slice_o[BYTE_BITS-1:0];
    assign half_data = insn_slice_o[HALF_BITS-1:0];
    assign sign_o = format_i.halfword_access ? half_data[HALF_BITS-1] : byte_data[BYTE_BITS-1];
    logic fill;
    assign fill = sign_o && !format_i.zero_extend;

    always_comb begin
      if (extend_i) load_slice_o = {WIDTH{sign_i}};
      else if (format_i.word_access) load_slice_o = insn_slice_o;
      else if (format_i.halfword_access) load_slice_o = WIDTH'($signed({fill, half_data}));
      else load_slice_o = WIDTH'($signed({fill, byte_data}));
    end
  end

endmodule
