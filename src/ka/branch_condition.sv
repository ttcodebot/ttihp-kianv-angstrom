// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module branch_condition #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic enable_i,
    input kianv_angstrom_pkg::cpu_state_t state_i,
    input logic [2:0] funct3_i,
    input logic [WIDTH-1:0] a_i,
    input logic [WIDTH-1:0] b_i,
    input logic less_i,
    output logic take_o
);

  localparam int TEST_ORDER = 2, INVERT = 0;
  logic previous_slices_equal;
  logic equal;
  assign equal = previous_slices_equal && (a_i == b_i);

  always_ff @(posedge clk_i) begin
    if (enable_i) begin
      case (state_i)
        kianv_angstrom_pkg::DECODE: previous_slices_equal <= 1'b1;
        kianv_angstrom_pkg::EXECUTE, kianv_angstrom_pkg::BRANCH_TARGET: begin
          previous_slices_equal <= equal;
        end
        default: ;
      endcase
    end
  end

  logic condition;
  assign condition = funct3_i[TEST_ORDER] ? less_i : equal;
  assign take_o = condition ^ funct3_i[INVERT];

endmodule
