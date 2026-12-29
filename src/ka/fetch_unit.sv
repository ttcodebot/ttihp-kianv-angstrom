// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module fetch_unit #(
    parameter int WIDTH = 8,
    parameter logic [31:0] RESET_PC,
    parameter logic [31:0] TRAP_VECTOR
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic halted_i,
    input kianv_angstrom_pkg::cpu_control_t control_i,
    input logic jalr_i,
    input logic amo_i,
    input logic [31:0] md_hi_next_i,
    input logic [WIDTH-1:0] read_slice_i,
    input logic [WIDTH-1:0] alu_result_i,
    input logic [31:0] rdata_i,
    output kianv_angstrom_pkg::xlen_t pc_o,
    output kianv_angstrom_pkg::xlen_t addr_o,
    output logic [31:0] insn_o
);

  always_ff @(posedge clk_i) begin
    if (control_i.capture_read) insn_o <= rdata_i;
  end

  localparam int XLEN = kianv_angstrom_pkg::XLEN;

  function automatic logic [XLEN-1:0] insert_slice(input logic [XLEN-1:0] word,
                                                   input logic [WIDTH-1:0] data);
    insert_slice = XLEN'({data, word} >> WIDTH);
  endfunction

  localparam logic [XLEN-1:0] PC_MASK = 32'hffff_fffc;
  logic [WIDTH-1:0] next_pc_slice;
  assign next_pc_slice = control_i.pc_redirect ? addr_o[WIDTH-1:0] : alu_result_i;

  logic [WIDTH-1:0] return_slice;
  assign return_slice = read_slice_i & PC_MASK[control_i.slice_index*WIDTH+:WIDTH];
  logic [WIDTH-1:0] trap_slice;
  assign trap_slice = control_i.state == kianv_angstrom_pkg::SAVE_PC
      ? TRAP_VECTOR[control_i.slice_index * WIDTH +: WIDTH]
      : return_slice;

  logic clear_bit_zero;
  logic [WIDTH-1:0] address_slice;
  assign clear_bit_zero = jalr_i && control_i.slice_index == 0;
  assign address_slice  = alu_result_i & ~(WIDTH'(clear_bit_zero));

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      pc_o   <= RESET_PC;
      addr_o <= RESET_PC;
    end else if (!halted_i) begin
      case (control_i.state)
        kianv_angstrom_pkg::EXECUTE, kianv_angstrom_pkg::BRANCH_TARGET: begin
          if (control_i.use_pc) pc_o <= insert_slice(pc_o, pc_o[WIDTH-1:0]);
          addr_o <= insert_slice(addr_o, address_slice);
        end
        kianv_angstrom_pkg::ADVANCE_PC: begin
          pc_o   <= insert_slice(pc_o, next_pc_slice);
          addr_o <= insert_slice(addr_o, next_pc_slice);
        end
        kianv_angstrom_pkg::SAVE_TVAL: addr_o <= insert_slice(addr_o, addr_o[WIDTH-1:0]);
        kianv_angstrom_pkg::SAVE_PC, kianv_angstrom_pkg::TRAP_RETURN: begin
          pc_o   <= insert_slice(pc_o, trap_slice);
          addr_o <= insert_slice(addr_o, trap_slice);
        end
        // Upper product / remainder register of muldiv_amo
        kianv_angstrom_pkg::MD_LOAD: if (!amo_i) addr_o <= '0;
        kianv_angstrom_pkg::MD_RUN: addr_o <= md_hi_next_i;
        default: ;
      endcase
    end
  end

endmodule
