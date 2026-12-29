// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 Tiny Tapeout B.V.
//
// RV32M and the arithmetic of RV32A on one shared adder.
// The operands come in and the result goes out one byte per cycle over the
// register file's 8-bit port; the iterations work on whole words.
//   mul*:      9 (load) + 33 + 4 (write) cycles
//   div*/rem*: 9 (load) + 35 + 4 (write) cycles

module muldiv_amo (
    input logic clk_i,
    input logic reset_n_i,
    input logic load_i,           // state MD_LOAD
    input logic run_i,            // state MD_RUN
    input logic amo_i,
    input logic store_conditional_i,
    input logic reservation_match_i,
    input logic [2:0] funct3_i,
    input logic [4:0] funct5_i,
    input logic [7:0] read_slice_i,
    input logic amo_capture_i,
    input logic [31:0] rdata_i,
    output logic [3:0] load_index_o,
    output logic load_done_o,
    output logic run_done_o,
    output logic [31:0] result_o, // rd
    output logic [31:0] store_o   // new memory word of an AMO
);
  localparam logic [5:0] NEGATE_A = 0, NEGATE_B = 1, FIRST = 2, LAST = 33, FINISH = 34;

  logic [31:0] a, b;
  logic signed [32:0] hi;
  logic [5:0] step;
  logic negate_quotient, negate_remainder;

  assign result_o = a;
  assign store_o = b;

  wire divide = funct3_i[2];
  wire divide_signed = !funct3_i[0];
  wire remainder = funct3_i[1];
  wire a_signed = funct3_i[1] ^ funct3_i[0];  // mulh, mulhsu
  wire b_signed = funct3_i[1:0] == 2'b01;     // mulh
  wire high = |funct3_i[1:0];

  assign load_done_o = load_index_o == 4'd8;
  assign run_done_o = step == FINISH;

  wire iterate = step >= FIRST && step <= LAST;
  wire [32:0] shifted = {hi[31:0], a[31]};
  wire [31:0] selected = remainder ? hi[31:0] : a;

  // One adder: x + y or x - y
  logic signed [33:0] x, y;
  logic subtract;
  always_comb begin
    x = '0;
    y = '0;
    subtract = 1'b1;
    if (amo_i) begin
      x = {2'b0, a};
      y = {2'b0, b};
      subtract = funct5_i[4];
    end else if (step == NEGATE_A) y = {2'b0, a};
    else if (step == NEGATE_B) y = {2'b0, b};
    else if (step == FINISH) y = {2'b0, selected};
    else if (divide) begin
      x = {1'b0, shifted};
      y = {2'b0, b};
    end else begin
      x = {hi[32], hi};
      y = a[0] ? {{2{b_signed && b[31]}}, b} : '0;
      subtract = a_signed && step == LAST;
    end
  end
  // The extra low bit feeds the carry in, so this stays a single adder
  wire [34:0] full_sum = {x, 1'b1} + {y ^ {34{subtract}}, subtract};
  wire [33:0] sum = full_sum[34:1];

  // AMO: a = memory word, b = rs2
  wire amo_unsigned = funct5_i[3];
  wire less = (a[31] != b[31]) ? (amo_unsigned ? b[31] : a[31]) : sum[33];
  wire take_old = less ^ funct5_i[2];  // min keeps the smaller, max the larger
  logic [31:0] amo_result;
  always_comb begin
    amo_result = b;
    case (funct5_i)
      5'h00: amo_result = sum[31:0];
      5'h04: amo_result = a ^ b;
      5'h08: amo_result = a | b;
      5'h0c: amo_result = a & b;
      5'h10, 5'h14, 5'h18, 5'h1c: amo_result = take_old ? a : b;
      default: ;
    endcase
  end

  always_ff @(posedge clk_i) begin
    if (!load_i) load_index_o <= amo_i ? 4'd4 : 4'd0;
    else load_index_o <= load_index_o + 1'b1;

    if (!run_i) step <= amo_i ? FINISH : divide ? NEGATE_A : FIRST;
    else step <= step + 1'b1;

    if (amo_capture_i) a <= rdata_i;
    if (load_i) begin
      hi <= '0;
      // The register file answers one cycle after load_index_o
      if (!amo_i && load_index_o >= 4'd1 && load_index_o <= 4'd4) a <= {read_slice_i, a[31:8]};
      if (load_index_o >= 4'd5) b <= {read_slice_i, b[31:8]};
    end
    if (run_i) begin
      if (amo_i) begin
        b <= amo_result;
        if (store_conditional_i) a <= 32'(!reservation_match_i);
      end else if (step == NEGATE_A) begin
        negate_quotient  <= divide_signed && (a[31] ^ b[31]) && |b;
        negate_remainder <= divide_signed && a[31];
        if (divide_signed && a[31]) a <= sum[31:0];
      end else if (step == NEGATE_B) begin
        if (divide_signed && b[31]) b <= sum[31:0];
      end else if (iterate) begin
        if (divide) begin
          hi <= sum[33] ? shifted : sum[32:0];
          a  <= {a[30:0], !sum[33]};
        end else {hi, a} <= {sum, a[31:1]};
      end else if (divide) begin
        a <= (remainder ? negate_remainder : negate_quotient) ? sum[31:0] : selected;
      end else if (high) a <= hi[31:0];
    end
  end

  wire _unused = &{reset_n_i, full_sum[0], 1'b0};
endmodule
