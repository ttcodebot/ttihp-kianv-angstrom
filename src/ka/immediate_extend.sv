// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module immediate_extend (
    input logic [31:7] insn_i,
    input kianv_angstrom_pkg::imm_src_t imm_src_i,
    output kianv_angstrom_pkg::xlen_t imm_o
);

  always_comb begin
    imm_o = {{20{insn_i[31]}}, insn_i[31:20]};
    case (imm_src_i)
      kianv_angstrom_pkg::IMM_S: imm_o[4:0] = insn_i[11:7];
      kianv_angstrom_pkg::IMM_B: begin
        imm_o = {{20{insn_i[31]}}, insn_i[7], insn_i[30:25], insn_i[11:8], 1'b0};
      end
      kianv_angstrom_pkg::IMM_U: imm_o = {insn_i[31:12], 12'b0};
      kianv_angstrom_pkg::IMM_J: begin
        imm_o = {{12{insn_i[31]}}, insn_i[19:12], insn_i[20], insn_i[30:21], 1'b0};
      end
      default: ;
    endcase
  end

endmodule
