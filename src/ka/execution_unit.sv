// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module execution_unit #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic halted_i,
    input kianv_angstrom_pkg::cpu_control_t control_i,
    input kianv_angstrom_pkg::decode_t decoded_i,
    input kianv_angstrom_pkg::xlen_t immediate_i,
    input logic [2:0] funct3_i,
    input kianv_angstrom_pkg::bit_index_t shamt_i,
    input logic arithmetic_shift_i,
    input logic [WIDTH-1:0] pc_slice_i,
    input logic [WIDTH-1:0] read_slice_i,
    output logic [WIDTH-1:0] alu_result_o,
    output logic [WIDTH-1:0] immediate_slice_o,
    output logic [WIDTH-1:0] shift_slice_o,
    output logic take_branch_o,
    output logic shift_done_o,
    output logic repeat_shift_o,
    output logic slt_result_o
);

  localparam int SLICES_PER_WORD = kianv_angstrom_pkg::XLEN / WIDTH;
  localparam int SLICE_INDEX_WIDTH = SLICES_PER_WORD == 1 ? 1 : $clog2(SLICES_PER_WORD);
  localparam kianv_angstrom_pkg::xlen_t PC_INCREMENT = 32'd4;

  localparam int BRANCH_UNSIGNED = 1;
  localparam int SHIFT_RIGHT = 2;
  localparam logic [1:0] SLT_PREFIX = kianv_angstrom_pkg::SLT[2:1];

  logic [WIDTH-1:0] saved_slice;
  logic carry;

  logic [SLICE_INDEX_WIDTH-1:0] slice_index;
  logic advance_pc;
  logic compute_branch_target;
  logic execute;
  assign slice_index           = control_i.slice_index[SLICE_INDEX_WIDTH-1:0];
  assign advance_pc            = control_i.state == kianv_angstrom_pkg::ADVANCE_PC;
  assign compute_branch_target = control_i.state == kianv_angstrom_pkg::BRANCH_TARGET;
  assign execute               = control_i.state == kianv_angstrom_pkg::EXECUTE;

  logic [WIDTH-1:0] alu_a, alu_b;
  logic [2:0] alu_op;
  always_comb begin
    if (control_i.use_pc) alu_a = pc_slice_i;
    else if (control_i.reg_pair_op) alu_a = saved_slice;
    else alu_a = read_slice_i;

    if (advance_pc) alu_b = PC_INCREMENT[slice_index*WIDTH+:WIDTH];
    else if (control_i.reg_pair_op && !compute_branch_target) alu_b = read_slice_i;
    else alu_b = immediate_i[slice_index*WIDTH+:WIDTH];

    alu_op = kianv_angstrom_pkg::ADD_SUB;
    if (execute) begin
      if (decoded_i.branch) alu_op = {SLT_PREFIX, funct3_i[BRANCH_UNSIGNED]};
      else if (decoded_i.arithmetic) alu_op = funct3_i;
    end
  end

  logic subtract;
  logic carry_in;
  assign subtract = execute && decoded_i.subtract;
  assign carry_in = carry && (slice_index != 0 || execute);
  logic carry_out, less;
  alu #(
      .WIDTH(WIDTH)
  ) arithmetic (
      .a_i(alu_a),
      .b_i(alu_b),
      .op_i(alu_op),
      .subtract_i(subtract),
      .carry_in_i(carry_in),
      .result_o(alu_result_o),
      .carry_out_o(carry_out),
      .less_o(less)
  );

  assign immediate_slice_o = alu_b;

  logic running;
  assign running = reset_n_i && !halted_i;
  branch_condition #(
      .WIDTH(WIDTH)
  ) branch (
      .clk_i(clk_i),
      .enable_i(running),
      .state_i(control_i.state),
      .funct3_i(funct3_i),
      .a_i(alu_a),
      .b_i(alu_b),
      .less_i(less),
      .take_o(take_branch_o)
  );

  logic save_neighbor, shift_carry;
  iterative_shifter #(
      .WIDTH(WIDTH)
  ) shifter (
      .clk_i(clk_i),
      .enable_i(running),
      .control_i(control_i),
      .register_count_i(decoded_i.reg_op),
      .right_i(funct3_i[SHIFT_RIGHT]),
      .arithmetic_i(arithmetic_shift_i),
      .shamt_i(shamt_i),
      .read_slice_i(read_slice_i),
      .saved_slice_i(saved_slice),
      .carry_i(carry),
      .result_o(shift_slice_o),
      .done_o(shift_done_o),
      .repeat_o(repeat_shift_o),
      .save_neighbor_o(save_neighbor),
      .carry_o(shift_carry)
  );

  always_ff @(posedge clk_i) begin
    if (running) begin
      case (control_i.state)
        kianv_angstrom_pkg::DECODE: carry <= decoded_i.subtract;
        kianv_angstrom_pkg::READ_RS1: saved_slice <= read_slice_i;
        kianv_angstrom_pkg::EXECUTE: begin
          carry <= carry_out;
          if (control_i.last_slice && decoded_i.slt) slt_result_o <= less;
        end
        kianv_angstrom_pkg::BRANCH_TARGET, kianv_angstrom_pkg::ADVANCE_PC: carry <= carry_out;
        kianv_angstrom_pkg::DO_SHIFT: begin
          carry <= shift_carry;
          if (SLICES_PER_WORD == 1) saved_slice <= shift_slice_o;
          else if (save_neighbor) saved_slice <= read_slice_i;
        end
        default: ;
      endcase
    end
  end

endmodule
