// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module load_store_unit #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic halted_i,
    input kianv_angstrom_pkg::cpu_control_t control_i,
    input kianv_angstrom_pkg::decode_t decoded_i,
    input logic [31:0] insn_i,
    input logic [1:0] offset_i,
    input logic [WIDTH-1:0] read_slice_i,
    input logic md_shift_i,
    input logic [7:0] md_byte_i,
    output logic [31:0] wdata_o,
    output logic [3:0] wstrb_o,
    output logic [4:0] load_rd_o,
    output logic [WIDTH-1:0] load_slice_o,
    output logic [WIDTH-1:0] insn_slice_o,
    output logic misaligned_o
);

  localparam int SLICES_PER_WORD = kianv_angstrom_pkg::XLEN / WIDTH;
  localparam int SLICE_INDEX_WIDTH = SLICES_PER_WORD == 1 ? 1 : $clog2(SLICES_PER_WORD);
  localparam int BYTE_BITS = kianv_angstrom_pkg::BYTE_BITS;
  localparam int STORE_WIDTH = WIDTH < BYTE_BITS ? BYTE_BITS : WIDTH;

  kianv_angstrom_pkg::mem_format_t access_format;
  logic [SLICE_INDEX_WIDTH-1:0] slice_index;
  logic [1:0] byte_index;
  logic assembling;
  logic loading;
  logic memory_access;
  assign access_format = insn_i[14:12];
  assign slice_index   = control_i.slice_index[SLICE_INDEX_WIDTH-1:0];
  assign byte_index    = 2'((slice_index * WIDTH) / BYTE_BITS);
  assign assembling    = control_i.state == kianv_angstrom_pkg::STORE_DATA;
  assign loading       = control_i.state == kianv_angstrom_pkg::LOAD_DATA;
  assign memory_access = control_i.state == kianv_angstrom_pkg::MEMORY;

  logic word_misaligned;
  logic halfword_misaligned;
  assign word_misaligned     = access_format.word_access && |offset_i;
  assign halfword_misaligned = access_format.halfword_access && offset_i[0];
  assign misaligned_o        = word_misaligned || halfword_misaligned;

  logic [3:0] store_mask;
  assign wstrb_o = memory_access && decoded_i.store ? store_mask : '0;

  logic [STORE_WIDTH-1:0] store_data;
  logic byte_complete;

  if (WIDTH < BYTE_BITS) begin : sub_byte
    localparam int SLICE_IN_BYTE_BITS = $clog2(BYTE_BITS / WIDTH);
    assign byte_complete = &slice_index[SLICE_IN_BYTE_BITS-1:0];
  end else begin : whole_bytes
    assign byte_complete = 1;
  end

  store_alignment #(
      .WIDTH(WIDTH)
  ) align_store (
      .clk_i(clk_i),
      .assembling_i(assembling),
      .offset_i(offset_i),
      .mask_i(decoded_i.store_mask),
      .read_slice_i(read_slice_i),
      .store_data_o(store_data),
      .mask_o(store_mask)
  );

  always_ff @(posedge clk_i) begin
    if (md_shift_i) wdata_o <= {md_byte_i, wdata_o[31:8]};
    else if (assembling && byte_complete)
      wdata_o <= kianv_angstrom_pkg::XLEN'({store_data, wdata_o} >> STORE_WIDTH);
  end

  kianv_angstrom_pkg::mem_format_t load_format;
  logic extend, sign_bit;
  logic load_sign;

  load_alignment #(
      .WIDTH(WIDTH)
  ) align_load (
      .insn_i(insn_i),
      .slice_index_i(slice_index),
      .offset_i(offset_i),
      .byte_index_i(byte_index),
      .format_i(load_format),
      .loading_i(loading),
      .extend_i(extend),
      .sign_i(sign_bit),
      .load_slice_o(load_slice_o),
      .insn_slice_o(insn_slice_o),
      .sign_o(load_sign)
  );

  logic last_load_byte;
  logic finish_subword;
  assign last_load_byte = WIDTH > BYTE_BITS || byte_index == load_format[1:0];
  assign finish_subword = byte_complete && !load_format.word_access && last_load_byte;

  always_ff @(posedge clk_i) begin
    if (memory_access && control_i.capture_read) begin
      load_format <= access_format;
      load_rd_o <= insn_i[11:7];
      extend <= 0;
    end else if (reset_n_i && !halted_i && loading && finish_subword) begin
      extend   <= 1;
      sign_bit <= !load_format.zero_extend && load_sign;
    end
  end

endmodule
