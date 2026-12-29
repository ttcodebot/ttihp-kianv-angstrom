// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module cpu_datapath #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic halted_i,
    input logic machine_mode_i,
    input logic [4:0] trap_cause_i,
    input kianv_angstrom_pkg::cpu_control_t control_i,
    input kianv_angstrom_pkg::decode_t decoded_i,
    output kianv_angstrom_pkg::cpu_status_t status_o,
    input kianv_angstrom_pkg::xlen_t immediate_i,
    input logic [31:0] insn_i,
    input logic [WIDTH-1:0] pc_slice_i,
    input logic [31:0] addr_i,
    output logic [WIDTH-1:0] read_slice_o,
    output logic [WIDTH-1:0] alu_result_o,
    output logic [31:0] wdata_o,
    output logic [3:0] wstrb_o,
    input logic amo_capture_i,
    input logic [31:0] rdata_i,
    input logic reservation_match_i,
    output logic [31:0] md_hi_next_o,
    output logic md_load_done_o,
    output logic md_run_done_o,

    input logic tag_write_i,
    input logic [6:0] tag_addr_i,
    input logic [15:0] tag_wdata_i,
    output logic [15:0] tag_rdata_o
);

  localparam int BIT_INDEX_WIDTH = kianv_angstrom_pkg::BIT_INDEX_WIDTH;
  localparam int SHIFT_RIGHT = 2;
  localparam int BYTE_BITS = kianv_angstrom_pkg::BYTE_BITS;
  localparam int SLICES_PER_WORD = kianv_angstrom_pkg::XLEN / WIDTH;
  localparam int SLICE_INDEX_WIDTH = SLICES_PER_WORD == 1 ? 1 : $clog2(SLICES_PER_WORD);
  typedef logic [SLICE_INDEX_WIDTH-1:0] slice_index_t;
  typedef logic [5:0] banked_reg_t;

  logic [2:0] funct3;
  assign funct3 = insn_i[14:12];

  slice_index_t slice_index;
  slice_index_t next_slice_index;
  assign slice_index      = control_i.slice_index[SLICE_INDEX_WIDTH-1:0];
  assign next_slice_index = control_i.next_slice_index[SLICE_INDEX_WIDTH-1:0];
  logic repeat_shift, slt_result;
  logic [WIDTH-1:0] immediate_slice, shift_slice, load_slice, insn_slice;
  logic [4:0] load_rd;

  execution_unit #(
      .WIDTH(WIDTH)
  ) execution (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .halted_i(halted_i),
      .control_i(control_i),
      .decoded_i(decoded_i),
      .immediate_i(immediate_i),
      .funct3_i(funct3),
      .shamt_i(insn_i[24:20]),
      .arithmetic_shift_i(insn_i[30]),
      .pc_slice_i(pc_slice_i),
      .read_slice_i(read_slice_o),
      .alu_result_o(alu_result_o),
      .immediate_slice_o(immediate_slice),
      .shift_slice_o(shift_slice),
      .take_branch_o(status_o.take_branch),
      .shift_done_o(status_o.shift_done),
      .repeat_shift_o(repeat_shift),
      .slt_result_o(slt_result)
  );

  logic [31:0] store_wdata, md_old;
  logic md_shift, md_keep_old;
  logic [7:0] md_byte;
  logic [7:0] md_result;
  logic [3:0] store_wstrb;
  logic md_read_rs2;
  logic [1:0] md_read_index;
  wire amo_write = control_i.state == kianv_angstrom_pkg::AMO_WRITE;
  assign wdata_o = amo_write && md_keep_old ? md_old : store_wdata;
  assign wstrb_o = amo_write ? 4'hf : store_wstrb;

  muldiv_amo muldiv (
      .clk_i(clk_i),
      .load_i(control_i.state == kianv_angstrom_pkg::MD_LOAD),
      .run_i(control_i.state == kianv_angstrom_pkg::MD_RUN),
      .write_i(control_i.state == kianv_angstrom_pkg::MD_WRITE),
      .write_index_i(control_i.slice_index[1:0]),
      .amo_i(decoded_i.amo),
      .store_conditional_i(decoded_i.store_conditional),
      .reservation_match_i(reservation_match_i),
      .funct3_i(funct3),
      .funct5_i(insn_i[31:27]),
      .read_slice_i(read_slice_o),
      .amo_capture_i(amo_capture_i),
      .rdata_i(rdata_i),
      .read_rs2_o(md_read_rs2),
      .read_index_o(md_read_index),
      .load_done_o(md_load_done_o),
      .run_done_o(md_run_done_o),
      .result_o(md_result),
      .b_i(store_wdata),
      .b_shift_o(md_shift),
      .b_byte_o(md_byte),
      .hi_i(addr_i),
      .hi_next_o(md_hi_next_o),
      .old_o(md_old),
      .keep_old_o(md_keep_old)
  );

  load_store_unit #(
      .WIDTH(WIDTH)
  ) load_store (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .halted_i(halted_i),
      .control_i(control_i),
      .decoded_i(decoded_i),
      .insn_i(insn_i),
      .offset_i(addr_i[1:0]),
      .read_slice_i(read_slice_o),
      .md_shift_i(md_shift),
      .md_byte_i(md_byte),
      .wdata_o(store_wdata),
      .wstrb_o(store_wstrb),
      .load_rd_o(load_rd),
      .load_slice_o(load_slice),
      .insn_slice_o(insn_slice),
      .misaligned_o(status_o.data_misaligned)
  );
  assign status_o.target_misaligned = addr_i[1];

  banked_reg_t rs1;
  banked_reg_t rs2;
  banked_reg_t dest_reg;
  banked_reg_t su_reg;
  assign rs1         = {machine_mode_i, insn_i[19:15]};
  assign rs2         = {machine_mode_i, insn_i[24:20]};
  assign dest_reg    = {machine_mode_i, insn_i[11:7]};
  assign su_reg = {1'b0, insn_i[24:20]};

  slice_index_t store_slice_offset;
  logic prime_store;
  slice_index_t store_index;
  assign store_slice_offset = SLICE_INDEX_WIDTH'((addr_i[1:0] * BYTE_BITS) / WIDTH);
  assign prime_store = control_i.state == kianv_angstrom_pkg::STORE_PRIME;
  assign store_index = prime_store ? '0 : next_slice_index;

  slice_index_t shift_index_mask;
  slice_index_t shift_read_index;
  slice_index_t shift_write_index;
  logic read_shift_result;
  assign shift_index_mask  = funct3[SHIFT_RIGHT] ? SLICE_INDEX_WIDTH'(SLICES_PER_WORD - 1) : '0;
  assign shift_read_index  = next_slice_index ^ shift_index_mask;
  assign shift_write_index = slice_index ^ shift_index_mask;
  assign read_shift_result = control_i.last_slice || repeat_shift;

  banked_reg_t  read_reg;
  slice_index_t read_slice_index;
  always_comb begin
    read_reg = rs1;
    read_slice_index = next_slice_index;
    case (control_i.state)
      kianv_angstrom_pkg::DECODE: begin
        read_slice_index = 0;
        if (control_i.mret) read_reg = kianv_angstrom_pkg::TRAP_PC_REG;
        else if (control_i.read_su_gpr) read_reg = su_reg;
        else if (decoded_i.shift) read_reg = rs2;
      end
      kianv_angstrom_pkg::READ_RS1: begin
        read_reg = rs2;
        read_slice_index = slice_index;
      end
      kianv_angstrom_pkg::MD_LOAD: begin
        read_reg = md_read_rs2 ? rs2 : rs1;
        read_slice_index = md_read_index;
      end
      kianv_angstrom_pkg::TRAP_RETURN: read_reg = kianv_angstrom_pkg::TRAP_PC_REG;
      kianv_angstrom_pkg::SHIFT_PRIME: begin
        if (control_i.read_shamt) begin
          read_reg = rs2;
          read_slice_index = next_slice_index;
        end else read_slice_index = shift_index_mask;
      end
      kianv_angstrom_pkg::DO_SHIFT: begin

        if (read_shift_result) read_reg = dest_reg;
        read_slice_index = shift_read_index;
      end
      kianv_angstrom_pkg::STORE_PRIME, kianv_angstrom_pkg::STORE_DATA: begin
        read_reg = rs2;
        read_slice_index = store_index - store_slice_offset;
      end
      default: if (control_i.read_su_gpr) read_reg = su_reg;
    endcase
  end

  logic su_gpr_transfer;
  logic write_alu;
  logic write_link;
  assign su_gpr_transfer = control_i.write_su_gpr || control_i.read_su_gpr;
  assign write_alu        = decoded_i.arithmetic && !decoded_i.slt;
  assign write_link       = control_i.pc_redirect && (decoded_i.jal || decoded_i.jalr);

  banked_reg_t write_reg;
  logic write;
  always_comb begin
    write_reg = dest_reg;
    write = 1;
    case (control_i.state)
      kianv_angstrom_pkg::EXECUTE: begin
        write = write_alu || decoded_i.lui || decoded_i.auipc || su_gpr_transfer;
        if (control_i.write_su_gpr) write_reg = su_reg;
      end
      kianv_angstrom_pkg::ADVANCE_PC: write = write_link;
      kianv_angstrom_pkg::LOAD_DATA: write_reg = {machine_mode_i, load_rd};
      kianv_angstrom_pkg::SAVE_TVAL: write_reg = kianv_angstrom_pkg::TRAP_TVAL_REG;
      kianv_angstrom_pkg::SAVE_PC: write_reg = kianv_angstrom_pkg::TRAP_PC_REG;
      kianv_angstrom_pkg::DO_SHIFT, kianv_angstrom_pkg::WRITE_SLT, kianv_angstrom_pkg::MD_WRITE:
      write = 1;
      default: write = 0;
    endcase
  end

  logic [WIDTH-1:0] write_slice;

  always_comb begin
    case (control_i.state)
      kianv_angstrom_pkg::EXECUTE: begin
        if (decoded_i.lui) write_slice = immediate_slice;
        else if (su_gpr_transfer) write_slice = read_slice_o;
        else write_slice = alu_result_o;
      end
      kianv_angstrom_pkg::WRITE_SLT: write_slice = WIDTH'(slice_index == 0 && slt_result);
      kianv_angstrom_pkg::DO_SHIFT: write_slice = shift_slice;
      kianv_angstrom_pkg::MD_WRITE: write_slice = md_result;
      kianv_angstrom_pkg::LOAD_DATA: write_slice = load_slice;
      kianv_angstrom_pkg::SAVE_TVAL: begin
        case (trap_cause_i)
          kianv_angstrom_pkg::ILLEGAL_INSN: write_slice = insn_slice;
          kianv_angstrom_pkg::TIMER_IRQ: write_slice = 0;
          default: write_slice = addr_i[WIDTH-1:0];
        endcase
      end
      kianv_angstrom_pkg::SAVE_PC: write_slice = pc_slice_i;
      default: write_slice = alu_result_o;
    endcase
  end

  slice_index_t write_slice_index;
  kianv_angstrom_pkg::bit_index_t read_bit_offset, write_bit_offset;
  assign write_slice_index = control_i.state == kianv_angstrom_pkg::DO_SHIFT
      ? shift_write_index
      : slice_index;

  assign read_bit_offset = BIT_INDEX_WIDTH'(read_slice_index) << $clog2(WIDTH);
  assign write_bit_offset = BIT_INDEX_WIDTH'(write_slice_index) << $clog2(WIDTH);

  register_file #(
      .WIDTH(WIDTH)
  ) registers (
      .clk_i(clk_i),
      .rs_i(read_reg),
      .rd_i(write_reg),
      .read_bit_offset_i(read_bit_offset),
      .write_bit_offset_i(write_bit_offset),
      .write_i(write && reset_n_i && !halted_i),
      .wdata_i(write_slice),
      .rdata_o(read_slice_o),
      .tag_select_i(control_i.state == kianv_angstrom_pkg::FETCH ||
                    control_i.state == kianv_angstrom_pkg::MEMORY ||
                    control_i.state == kianv_angstrom_pkg::AMO_READ || amo_write),
      .tag_write_i(tag_write_i),
      .tag_addr_i(tag_addr_i),
      .tag_wdata_i(tag_wdata_i),
      .tag_rdata_o(tag_rdata_o)
  );

endmodule
