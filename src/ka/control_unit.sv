// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module control_unit #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic reset_n_i,
    input kianv_angstrom_pkg::decode_t decoded_i,
    input logic legal_i,
    input kianv_angstrom_pkg::cpu_status_t status_i,
    input logic ready_i,
    input logic access_fault_i,
    input logic tlb_miss_i,
    input logic irq_i,
    output logic valid_o,
    output logic fetch_o,
    output kianv_angstrom_pkg::cpu_control_t control_o,
    output logic machine_mode_o,
    output logic halted_o,
    output logic [4:0] trap_cause_o,

    input logic md_load_done_i,
    input logic md_run_done_i,
    input logic sc_fails_i,
    output logic amo_capture_o
);

  kianv_angstrom_pkg::cpu_state_t state, next_state;
  localparam int SLICES_PER_WORD = kianv_angstrom_pkg::XLEN / WIDTH;
  localparam int SLICE_INDEX_WIDTH = SLICES_PER_WORD == 1 ? 1 : $clog2(SLICES_PER_WORD);
  localparam int BIT_INDEX_WIDTH = kianv_angstrom_pkg::BIT_INDEX_WIDTH;
  localparam int SHAMT_SLICES = (BIT_INDEX_WIDTH + WIDTH - 1) / WIDTH;

  logic [SLICE_INDEX_WIDTH-1:0] slice_index;
  logic pc_redirect;
  logic advance_slice, restart_slices;
  logic trap_requested, invalid_state;
  logic [4:0] trap_reason;

  logic [SLICE_INDEX_WIDTH-1:0] next_slice_index;
  logic last_slice;
  assign next_slice_index = SLICES_PER_WORD == 1 ? '0 : slice_index + 1'b1;
  assign last_slice       = slice_index == SLICE_INDEX_WIDTH'(SLICES_PER_WORD - 1);

  logic compute_branch_target;
  logic reg_pair_op;
  assign compute_branch_target = state == kianv_angstrom_pkg::BRANCH_TARGET;
  assign reg_pair_op           = decoded_i.branch || decoded_i.reg_op;

  logic mret;
  logic read_su_gpr;
  logic write_su_gpr;
  logic timer_pending;
  assign mret              = machine_mode_o && decoded_i.mret;
  assign read_su_gpr  = machine_mode_o && decoded_i.read_su_gpr;
  assign write_su_gpr = machine_mode_o && decoded_i.write_su_gpr;
  assign timer_pending     = !machine_mode_o && irq_i;

  logic data_access;
  logic jump;
  logic compare_branch;
  logic read_operand_pair;
  logic su_gpr_transfer;
  logic check_target;
  logic save_pc_done;
  logic return_done;
  assign data_access       = decoded_i.load || decoded_i.store || decoded_i.amo;
  logic store_like;
  assign store_like        = decoded_i.store || (decoded_i.amo && !decoded_i.load_reserved);
  assign jump              = decoded_i.jal || decoded_i.jalr;
  assign compare_branch    = decoded_i.branch && !compute_branch_target;
  assign read_operand_pair = reg_pair_op && !compute_branch_target;
  assign su_gpr_transfer  = read_su_gpr || write_su_gpr;
  assign check_target      = state == kianv_angstrom_pkg::CHECK_ADDRESS && !data_access;
  assign save_pc_done      = last_slice && state == kianv_angstrom_pkg::SAVE_PC;
  assign return_done       = last_slice && state == kianv_angstrom_pkg::TRAP_RETURN;

  logic read_shamt;
  assign read_shamt = SHAMT_SLICES > 1 && decoded_i.reg_op &&
                    slice_index != SLICE_INDEX_WIDTH'(SHAMT_SLICES - 1);

  assign valid_o = reset_n_i && !halted_o &&
                   (state == kianv_angstrom_pkg::FETCH || state == kianv_angstrom_pkg::MEMORY ||
                    state == kianv_angstrom_pkg::AMO_READ || state == kianv_angstrom_pkg::AMO_WRITE);
  assign fetch_o = state == kianv_angstrom_pkg::FETCH;

  logic bus_success;
  assign bus_success = ready_i && !access_fault_i && !tlb_miss_i && valid_o;
  assign control_o.capture_read = bus_success && (fetch_o ? !timer_pending
      : state == kianv_angstrom_pkg::MEMORY && !decoded_i.store);
  assign amo_capture_o = bus_success && state == kianv_angstrom_pkg::AMO_READ;
  assign control_o.state = state;
  assign control_o.slice_index = BIT_INDEX_WIDTH'(slice_index);
  assign control_o.next_slice_index = BIT_INDEX_WIDTH'(next_slice_index);
  assign control_o.last_slice = last_slice;
  assign control_o.read_shamt = read_shamt;
  assign control_o.pc_redirect = pc_redirect;
  assign control_o.use_pc = state == kianv_angstrom_pkg::ADVANCE_PC ||
                            compute_branch_target || decoded_i.auipc || decoded_i.jal;
  assign control_o.reg_pair_op = reg_pair_op;
  assign control_o.mret = mret;
  assign control_o.read_su_gpr = read_su_gpr;
  assign control_o.write_su_gpr = write_su_gpr;

  logic memory_fault;
  assign memory_fault = tlb_miss_i || access_fault_i;

  always_comb begin
    trap_requested = 0;
    trap_reason = 0;
    case (state)
      kianv_angstrom_pkg::FETCH: begin
        trap_requested = ready_i && (timer_pending || memory_fault);
        if (timer_pending) trap_reason = kianv_angstrom_pkg::TIMER_IRQ;
        else if (tlb_miss_i) trap_reason = kianv_angstrom_pkg::FETCH_MISS;
        else trap_reason = kianv_angstrom_pkg::FETCH_FAULT;
      end
      kianv_angstrom_pkg::DECODE: begin
        trap_requested = !legal_i && !mret && !su_gpr_transfer;
        trap_reason = kianv_angstrom_pkg::ILLEGAL_INSN;
      end
      kianv_angstrom_pkg::CHECK_ADDRESS: begin
        trap_requested = data_access ? status_i.data_misaligned : status_i.target_misaligned;
        if (!data_access) trap_reason = kianv_angstrom_pkg::FETCH_MISALIGNED;
        else if (store_like) trap_reason = kianv_angstrom_pkg::STORE_MISALIGNED;
        else trap_reason = kianv_angstrom_pkg::LOAD_MISALIGNED;
      end
      kianv_angstrom_pkg::MEMORY, kianv_angstrom_pkg::AMO_READ, kianv_angstrom_pkg::AMO_WRITE: begin
        trap_requested = ready_i && memory_fault;
        if (store_like)
          trap_reason = tlb_miss_i ? kianv_angstrom_pkg::STORE_MISS : kianv_angstrom_pkg::STORE_FAULT;
        else
          trap_reason = tlb_miss_i ? kianv_angstrom_pkg::LOAD_MISS : kianv_angstrom_pkg::LOAD_FAULT;
      end
      default: ;
    endcase
  end

  kianv_angstrom_pkg::cpu_state_t after_execute;
  always_comb begin
    after_execute = kianv_angstrom_pkg::ADVANCE_PC;
    if (compare_branch) begin
      if (status_i.take_branch) after_execute = kianv_angstrom_pkg::BRANCH_TARGET;
    end else if (data_access || jump || compute_branch_target)
      after_execute = kianv_angstrom_pkg::CHECK_ADDRESS;
    else if (decoded_i.slt) after_execute = kianv_angstrom_pkg::WRITE_SLT;
  end

  always_comb begin
    next_state = state;
    advance_slice = 0;
    restart_slices = 0;
    invalid_state = 0;
    case (state)
      kianv_angstrom_pkg::FETCH: if (ready_i) next_state = kianv_angstrom_pkg::DECODE;
      kianv_angstrom_pkg::DECODE: begin
        if (mret) next_state = kianv_angstrom_pkg::TRAP_RETURN;
        else if (su_gpr_transfer) next_state = kianv_angstrom_pkg::EXECUTE;
        else if (decoded_i.fence) next_state = kianv_angstrom_pkg::ADVANCE_PC;
        else if (decoded_i.shift) next_state = kianv_angstrom_pkg::SHIFT_PRIME;
        else if (decoded_i.muldiv) next_state = kianv_angstrom_pkg::MD_LOAD;
        else if (reg_pair_op) next_state = kianv_angstrom_pkg::READ_RS1;
        else next_state = kianv_angstrom_pkg::EXECUTE;
      end
      kianv_angstrom_pkg::READ_RS1: next_state = kianv_angstrom_pkg::EXECUTE;

      kianv_angstrom_pkg::EXECUTE, kianv_angstrom_pkg::BRANCH_TARGET: begin
        advance_slice = 1;
        if (last_slice) next_state = after_execute;
        else if (read_operand_pair) next_state = kianv_angstrom_pkg::READ_RS1;
      end
      kianv_angstrom_pkg::CHECK_ADDRESS: begin
        if (decoded_i.amo) next_state = kianv_angstrom_pkg::AMO_READ;
        else if (decoded_i.store) next_state = kianv_angstrom_pkg::STORE_PRIME;
        else if (decoded_i.load) next_state = kianv_angstrom_pkg::MEMORY;
        else next_state = kianv_angstrom_pkg::ADVANCE_PC;
      end

      kianv_angstrom_pkg::SHIFT_PRIME: begin
        advance_slice  = read_shamt;
        restart_slices = !read_shamt && SHAMT_SLICES > 1;
        if (!read_shamt) next_state = kianv_angstrom_pkg::DO_SHIFT;
      end
      kianv_angstrom_pkg::DO_SHIFT: begin
        advance_slice = 1;
        if (last_slice && status_i.shift_done) next_state = kianv_angstrom_pkg::ADVANCE_PC;
      end

      kianv_angstrom_pkg::STORE_PRIME: next_state = kianv_angstrom_pkg::STORE_DATA;
      kianv_angstrom_pkg::STORE_DATA: begin
        advance_slice = 1;
        if (last_slice) next_state = kianv_angstrom_pkg::STORE_READ;
      end
      kianv_angstrom_pkg::STORE_READ:  next_state = kianv_angstrom_pkg::MEMORY;
      kianv_angstrom_pkg::MEMORY: begin
        if (ready_i) begin
          if (decoded_i.store) next_state = kianv_angstrom_pkg::ADVANCE_PC;
          else next_state = kianv_angstrom_pkg::LOAD_DATA;
        end
      end
      kianv_angstrom_pkg::AMO_READ:
      if (ready_i)
        next_state = decoded_i.load_reserved ? kianv_angstrom_pkg::MD_WRITE
                                             : kianv_angstrom_pkg::MD_LOAD;
      kianv_angstrom_pkg::MD_LOAD:
      if (md_load_done_i) begin
        if (!decoded_i.amo) next_state = kianv_angstrom_pkg::MD_RUN;
        else if (sc_fails_i) next_state = kianv_angstrom_pkg::MD_WRITE;
        else next_state = kianv_angstrom_pkg::AMO_WRITE;
      end
      kianv_angstrom_pkg::MD_RUN: if (md_run_done_i) next_state = kianv_angstrom_pkg::MD_WRITE;
      kianv_angstrom_pkg::AMO_WRITE: if (ready_i) next_state = kianv_angstrom_pkg::MD_WRITE;
      kianv_angstrom_pkg::WRITE_SLT, kianv_angstrom_pkg::LOAD_DATA, kianv_angstrom_pkg::MD_WRITE: begin
        advance_slice = 1;
        if (last_slice) next_state = kianv_angstrom_pkg::ADVANCE_PC;
      end

      kianv_angstrom_pkg::SAVE_TVAL: begin
        advance_slice = 1;
        if (last_slice) next_state = kianv_angstrom_pkg::SAVE_PC;
      end
      kianv_angstrom_pkg::ADVANCE_PC, kianv_angstrom_pkg::SAVE_PC,
      kianv_angstrom_pkg::TRAP_RETURN: begin
        advance_slice = 1;
        if (last_slice) next_state = kianv_angstrom_pkg::FETCH;
      end
      default: invalid_state = 1;
    endcase
  end

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      machine_mode_o <= 1;
      halted_o <= 0;
      state <= kianv_angstrom_pkg::FETCH;
      trap_cause_o <= 0;
      slice_index <= 0;
    end else if (!halted_o) begin
      if (state == kianv_angstrom_pkg::DECODE) pc_redirect <= 0;
      else if (check_target && !status_i.target_misaligned) pc_redirect <= 1;

      if (trap_requested) begin
        trap_cause_o <= trap_reason;
        if (machine_mode_o) halted_o <= 1;
        else begin
          machine_mode_o <= 1;
          slice_index <= 0;
          state <= kianv_angstrom_pkg::SAVE_TVAL;
        end
      end else begin
        state <= next_state;
        if (invalid_state) halted_o <= 1;
        if (restart_slices) slice_index <= 0;
        else if (advance_slice) slice_index <= next_slice_index;
        if (save_pc_done || return_done) machine_mode_o <= save_pc_done;
      end
    end
  end

endmodule
