// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module alu #(
    parameter int WIDTH = 8
) (
    input  logic [WIDTH-1:0] a_i,
    input  logic [WIDTH-1:0] b_i,
    input  logic [      2:0] op_i,
    input  logic             subtract_i,
    input  logic             carry_in_i,
    output logic [WIDTH-1:0] result_o,
    output logic             carry_out_o,
    output logic             less_o
);

  logic [WIDTH-1:0] sum;
  logic [WIDTH-1:0] addend;
  assign addend = b_i ^ {WIDTH{subtract_i}};
  assign {carry_out_o, sum} = {1'b0, a_i} + {1'b0, addend} + {{WIDTH{1'b0}}, carry_in_i};

  localparam int UNSIGNED_BIT = 0;
  logic compare_by_sign;
  assign compare_by_sign = !op_i[UNSIGNED_BIT] && (a_i[WIDTH-1] != b_i[WIDTH-1]);
  assign less_o = compare_by_sign ? a_i[WIDTH-1] : !carry_out_o;

  always_comb begin
    case (op_i)
      kianv_angstrom_pkg::XOR_OP: result_o = a_i ^ b_i;
      kianv_angstrom_pkg::OR_OP: result_o = a_i | b_i;
      kianv_angstrom_pkg::AND_OP: result_o = a_i & b_i;
      default: result_o = sum;
    endcase
  end

endmodule
