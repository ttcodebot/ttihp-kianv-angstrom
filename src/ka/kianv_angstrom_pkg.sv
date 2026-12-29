// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

package kianv_angstrom_pkg;

  localparam int XLEN = 32;
  localparam int BIT_INDEX_WIDTH = $clog2(XLEN);
  localparam int GPRS_PER_BANK = 32;
  typedef logic [XLEN-1:0] xlen_t;
  typedef logic [BIT_INDEX_WIDTH-1:0] bit_index_t;

  localparam logic [6:0] LOAD   = 7'h03,
                         FENCE  = 7'h0f,
                         OP_IMM = 7'h13,
                         AUIPC  = 7'h17,
                         STORE  = 7'h23,
                         OP     = 7'h33,
                         LUI    = 7'h37,
                         BRANCH = 7'h63,
                         JALR   = 7'h67,
                         JAL    = 7'h6f,
                         SYSTEM = 7'h73,
                         AMO    = 7'h2f;

  localparam logic [2:0] ADD_SUB = 3'b000,
                         SLL     = 3'b001,
                         SLT     = 3'b010,
                         SLTU    = 3'b011,
                         XOR_OP  = 3'b100,
                         SRL_SRA = 3'b101,
                         OR_OP   = 3'b110,
                         AND_OP  = 3'b111;

  typedef struct packed {
    logic zero_extend;
    logic word_access;
    logic halfword_access;
  } mem_format_t;

  localparam logic [2:0] MEM_BYTE = 3'b000, MEM_HALF = 3'b001, MEM_WORD = 3'b010;
  localparam logic [2:0] MEM_BYTE_U = 3'b100, MEM_HALF_U = 3'b101;
  localparam int BYTE_BITS = 8;

  typedef enum logic [2:0] {
    IMM_I = 3'd0,
    IMM_S = 3'd1,
    IMM_B = 3'd2,
    IMM_U = 3'd3,
    IMM_J = 3'd4
  } imm_src_t;

  localparam logic [5:0] TRAP_PC_REG = {1'b1, 5'd30}, TRAP_TVAL_REG = {1'b1, 5'd31};
  localparam logic [31:0] MRET = 32'h3020_0073;
  localparam logic [6:0] SU_GPR_CSR_PREFIX = 7'h3e;

  localparam logic [4:0] FETCH_MISALIGNED = 0,
                         FETCH_FAULT      = 1,
                         ILLEGAL_INSN     = 2,
                         LOAD_MISALIGNED  = 4,
                         LOAD_FAULT       = 5,
                         STORE_MISALIGNED = 6,
                         STORE_FAULT      = 7,
                         FETCH_MISS       = 16,
                         LOAD_MISS        = 17,
                         STORE_MISS       = 18,
                         TIMER_IRQ        = 23;

  typedef struct packed {
    logic [3:0] store_mask;
    logic branch, jal, jalr, load, store;
    logic reg_op, arithmetic, shift, slt, subtract;
    logic lui, auipc, fence;
    logic mret, read_su_gpr, write_su_gpr;
    logic muldiv, amo, load_reserved, store_conditional;
  } decode_t;

  typedef enum logic [4:0] {
    FETCH,
    DECODE,
    READ_RS1,
    EXECUTE,
    ADVANCE_PC,
    DO_SHIFT,
    BRANCH_TARGET,
    CHECK_ADDRESS,
    STORE_PRIME,
    STORE_DATA,
    SHIFT_PRIME,
    MEMORY,
    LOAD_DATA,
    WRITE_SLT,
    SAVE_TVAL,
    SAVE_PC,
    TRAP_RETURN,
    STORE_READ,
    AMO_READ,
    MD_LOAD,
    MD_RUN,
    AMO_WRITE,
    MD_WRITE
  } cpu_state_t;

  typedef struct packed {
    cpu_state_t state;
    bit_index_t slice_index, next_slice_index;
    logic last_slice, read_shamt;
    logic pc_redirect, use_pc, capture_read;
    logic reg_pair_op, mret, read_su_gpr, write_su_gpr;
  } cpu_control_t;

  typedef struct packed {
    logic take_branch, shift_done;
    logic data_misaligned, target_misaligned;
  } cpu_status_t;
endpackage
