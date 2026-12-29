// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 Tiny Tapeout B.V.
//
// RV32M and the arithmetic of RV32A.
// The multiply / divide loop works on words, one bit per cycle. Everything
// else (operand and result signs, all AMO operations) is done byte by byte on
// one 8-bit adder while the operands stream in from the register file and the
// result streams back.
// Two of the three word registers are borrowed: b is the store data register
// (which an AMO needs loaded anyway), hi is the address register (idle, except
// in an AMO, which has no word loop).
//   mul*, div*, rem*: 10 (load) + 32 + 4 (write) cycles

module muldiv_amo (
    input logic clk_i,
    input logic load_i,           // state MD_LOAD
    input logic run_i,            // state MD_RUN
    input logic write_i,          // state MD_WRITE
    input logic [1:0] write_index_i,
    input logic amo_i,
    input logic store_conditional_i,
    input logic reservation_match_i,
    input logic [2:0] funct3_i,
    input logic [4:0] funct5_i,
    input logic [7:0] read_slice_i,
    input logic amo_capture_i,
    input logic [31:0] rdata_i,
    output logic read_rs2_o,
    output logic [1:0] read_index_o,
    output logic load_done_o,
    output logic run_done_o,
    output logic [7:0] result_o,  // rd, one byte
    input logic [31:0] b_i,       // store data register
    output logic b_shift_o,
    output logic [7:0] b_byte_o,
    input logic [31:0] hi_i,      // address register
    output logic [31:0] hi_next_o,
    output logic [31:0] old_o,    // memory word before an AMO
    output logic keep_old_o       // min / max: write it back unchanged
);
  logic [31:0] a;
  wire [31:0] b = b_i;
  wire [31:0] hi_low = hi_i;
  logic hi_sign;
  wire [32:0] hi = {hi_sign, hi_low};
  logic [3:0] index;  // 0: sign of rs1, 1-4: rs1, 5-8: rs2; data follows a cycle later
  logic [4:0] step;
  logic carry, negate_a, b_nonzero, keep_old;

  wire divide = funct3_i[2];
  wire divide_signed = divide && !funct3_i[0];
  wire a_signed = funct3_i[1] ^ funct3_i[0];  // mulh, mulhsu
  wire b_signed = divide ? divide_signed : funct3_i[1:0] == 2'b01;
  wire from_hi = divide ? funct3_i[1] : |funct3_i[1:0];

  assign read_rs2_o = index >= 4'd5;
  assign read_index_o = index == 0 ? 2'd3 : index[1:0] - 2'd1;
  assign load_done_o = index == 4'd9;
  assign run_done_o = &step;

  // 8-bit side
  wire amo_compare = amo_i && funct5_i[4];
  wire amo_add = amo_i && funct5_i == 5'h00;
  wire load_b = load_i && index >= 4'd6;
  wire [7:0] a_byte = a[{write_i ? write_index_i : index[1:0] + 2'd2, 3'b0}+:8];
  wire [7:0] hi_byte = hi_low[{write_index_i, 3'b0}+:8];
  wire negate_result = divide_signed && !amo_i &&
      (funct3_i[1] ? negate_a : (negate_a ^ b[31]) && b_nonzero);

  logic [7:0] p, q;
  logic invert, carry_in;
  always_comb begin
    p = (amo_add || amo_compare) && load_b ? a_byte : '0;
    q = write_i ? (from_hi && !amo_i ? hi_byte : a_byte) : read_slice_i;
    invert = write_i ? negate_result : load_b ? amo_compare : negate_a;
    carry_in = write_i && write_index_i == 0 ? negate_result : carry;
  end
  wire [8:0] byte_sum = {1'b0, p} + {1'b0, q ^ {8{invert}}} + 9'(carry_in);
  assign result_o = store_conditional_i ? {7'b0, write_index_i == 0 && !reservation_match_i}
                                        : byte_sum[7:0];

  logic [7:0] b_byte;
  always_comb begin
    b_byte = read_slice_i;
    if (amo_i)
      case (funct5_i)
        5'h00: b_byte = byte_sum[7:0];
        5'h04: b_byte = a_byte ^ read_slice_i;
        5'h08: b_byte = a_byte | read_slice_i;
        5'h0c: b_byte = a_byte & read_slice_i;
        default: ;
      endcase
  end
  // a < b, seen with the last byte of a - b
  wire less = a[31] != read_slice_i[7] ? (funct5_i[3] ? read_slice_i[7] : a[31]) : !byte_sum[8];
  assign old_o = a;
  assign keep_old_o = keep_old;
  assign b_shift_o = load_b;
  assign b_byte_o = b_byte;

  // Word loop
  wire b_sign = b_signed && b[31];
  wire [32:0] shifted = {hi_low, a[31]};
  wire [33:0] x = divide ? {1'b0, shifted} : {hi_sign, hi};
  wire [33:0] y = divide || a[0] ? {{2{b_sign}}, b} : '0;
  wire subtract = divide ? !b_sign : a_signed && &step;
  wire [34:0] full_sum = {x, 1'b1} + {y ^ {34{subtract}}, subtract};
  wire [33:0] sum = full_sum[34:1];

  wire [32:0] hi_next = !divide ? sum[33:1] : sum[33] ? shifted : sum[32:0];
  assign hi_next_o = hi_next[31:0];

  always_ff @(posedge clk_i) begin
    if (!load_i) index <= amo_i ? 4'd5 : 4'd0;
    else index <= index + 1'b1;
    if (!run_i) step <= '0;
    else step <= step + 1'b1;

    carry <= byte_sum[8];
    if (load_i) begin
      if (index == 4'd1) begin
        negate_a <= divide_signed && read_slice_i[7];
        carry <= divide_signed && read_slice_i[7];
      end
      if (index == 4'd5) begin
        carry <= amo_compare;
        b_nonzero <= 1'b0;
      end
      if (load_b) begin
        if (read_slice_i != 0) b_nonzero <= 1'b1;
        keep_old <= amo_compare && (less ^ funct5_i[2]);  // min keeps the smaller
      end
    end

    if (amo_capture_i) a <= rdata_i;
    else if (load_i && !amo_i && index >= 4'd2 && index <= 4'd5) a <= {byte_sum[7:0], a[31:8]};
    else if (run_i) a <= divide ? {a[30:0], !sum[33]} : {sum[0], a[31:1]};

    if (run_i) hi_sign <= hi_next[32];
    else if (load_i) hi_sign <= 1'b0;
  end

  wire _unused = &{full_sum[0], 1'b0};
endmodule
