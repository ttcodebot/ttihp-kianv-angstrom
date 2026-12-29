// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module instruction_decoder (
    input logic [31:0] insn_i,
    output kianv_angstrom_pkg::imm_src_t imm_src_o,
    output logic legal_o,
    output kianv_angstrom_pkg::decode_t decoded_o
);

  localparam logic [6:0] ALT_FUNCT7 = 7'h20;
  localparam logic [2:0] CSRRW = 3'b001, CSRRS = 3'b010;

  logic [6:0] opcode;
  logic [2:0] funct3;
  logic [6:0] funct7;
  logic base_op;
  logic alternate;
  logic su_gpr_window;
  assign opcode = insn_i[6:0];
  assign funct3 = insn_i[14:12];
  assign funct7 = insn_i[31:25];
  assign base_op = funct7 == 0;
  logic muldiv;
  assign muldiv = opcode == kianv_angstrom_pkg::OP && funct7 == 7'h01;
  logic [4:0] funct5;
  assign funct5 = insn_i[31:27];
  assign alternate = funct7 == ALT_FUNCT7;
  assign su_gpr_window = opcode == kianv_angstrom_pkg::SYSTEM &&
                              funct7 == kianv_angstrom_pkg::SU_GPR_CSR_PREFIX;

  logic valid_load, valid_store;
  logic alternate_op;
  assign alternate_op = funct3 == kianv_angstrom_pkg::ADD_SUB ||
                        funct3 == kianv_angstrom_pkg::SRL_SRA;
  assign valid_store = funct3 <= kianv_angstrom_pkg::MEM_WORD;
  assign valid_load = valid_store || funct3 == kianv_angstrom_pkg::MEM_BYTE_U ||
                    funct3 == kianv_angstrom_pkg::MEM_HALF_U;

  always_comb begin
    case (funct3)
      kianv_angstrom_pkg::MEM_BYTE:    decoded_o.store_mask = 4'b0001;
      kianv_angstrom_pkg::MEM_HALF:    decoded_o.store_mask = 4'b0011;
      default: decoded_o.store_mask = 4'b1111;
    endcase
    decoded_o.branch = opcode == kianv_angstrom_pkg::BRANCH;
    decoded_o.jal = opcode == kianv_angstrom_pkg::JAL;
    decoded_o.jalr = opcode == kianv_angstrom_pkg::JALR;
    decoded_o.load = opcode == kianv_angstrom_pkg::LOAD;
    decoded_o.store = opcode == kianv_angstrom_pkg::STORE;
    decoded_o.lui = opcode == kianv_angstrom_pkg::LUI;
    decoded_o.auipc = opcode == kianv_angstrom_pkg::AUIPC;
    decoded_o.fence = opcode == kianv_angstrom_pkg::FENCE;
    decoded_o.muldiv = muldiv;
    decoded_o.amo = opcode == kianv_angstrom_pkg::AMO;
    decoded_o.load_reserved = decoded_o.amo && funct5 == 5'h02;
    decoded_o.store_conditional = decoded_o.amo && funct5 == 5'h03;
    decoded_o.reg_op = opcode == kianv_angstrom_pkg::OP && !muldiv;
    decoded_o.arithmetic = decoded_o.reg_op || opcode == kianv_angstrom_pkg::OP_IMM;

    decoded_o.shift = decoded_o.arithmetic && funct3[1:0] == kianv_angstrom_pkg::SLL[1:0];
    decoded_o.slt = decoded_o.arithmetic && funct3[2:1] == kianv_angstrom_pkg::SLT[2:1];
    decoded_o.subtract = decoded_o.branch || decoded_o.slt ||
                       (decoded_o.reg_op && funct3 == kianv_angstrom_pkg::ADD_SUB && insn_i[30]);
    decoded_o.mret = insn_i == kianv_angstrom_pkg::MRET;
    decoded_o.read_su_gpr = su_gpr_window && funct3 == CSRRS && insn_i[19:15] == 0;
    decoded_o.write_su_gpr = su_gpr_window && funct3 == CSRRW && insn_i[11:7] == 0;
  end

  always_comb begin
    case (insn_i[6:2])
      kianv_angstrom_pkg::LUI[6:2], kianv_angstrom_pkg::AUIPC[6:2]:
      imm_src_o = kianv_angstrom_pkg::IMM_U;
      kianv_angstrom_pkg::JAL[6:2]: imm_src_o = kianv_angstrom_pkg::IMM_J;
      kianv_angstrom_pkg::BRANCH[6:2]: imm_src_o = kianv_angstrom_pkg::IMM_B;
      kianv_angstrom_pkg::STORE[6:2]: imm_src_o = kianv_angstrom_pkg::IMM_S;
      default: imm_src_o = kianv_angstrom_pkg::IMM_I;
    endcase
  end

  always_comb begin
    legal_o = insn_i[1:0] == 2'b11;
    case (insn_i[6:2])
      kianv_angstrom_pkg::LUI[6:2], kianv_angstrom_pkg::AUIPC[6:2], kianv_angstrom_pkg::JAL[6:2]: ;
      kianv_angstrom_pkg::JALR[6:2]: legal_o = legal_o && funct3 == 0;
      kianv_angstrom_pkg::BRANCH[6:2]: begin

        legal_o = legal_o && funct3[2:1] != 2'b01;
      end
      kianv_angstrom_pkg::LOAD[6:2]: legal_o = legal_o && valid_load;
      kianv_angstrom_pkg::STORE[6:2]: legal_o = legal_o && valid_store;
      kianv_angstrom_pkg::OP_IMM[6:2]: begin
        if (funct3 == kianv_angstrom_pkg::SLL) legal_o = legal_o && base_op;
        if (funct3 == kianv_angstrom_pkg::SRL_SRA) legal_o = legal_o && (base_op || alternate);
      end
      kianv_angstrom_pkg::OP[6:2]: begin
        legal_o = legal_o && (base_op || muldiv || (alternate && alternate_op));
      end
      kianv_angstrom_pkg::FENCE[6:2]: legal_o = legal_o && funct3 <= 1;
      kianv_angstrom_pkg::AMO[6:2]:
      legal_o = legal_o && funct3 == kianv_angstrom_pkg::MEM_WORD &&
          (funct5[1:0] == 0 || (funct5[4:2] == 0 && (funct5 != 5'h02 || insn_i[24:20] == 0)));
      default: legal_o = 0;
    endcase
  end

endmodule
