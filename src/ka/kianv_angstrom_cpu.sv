// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module kianv_angstrom_cpu #(
    parameter int DATAPATH_WIDTH = 8,
    parameter [31:0] RESET_PC = 32'h80000000,
    parameter [31:0] TRAP_VECTOR = 32'h80000040,
    parameter int TLB_ENTRIES_PER_BANK = 128
) (
    input logic clk_i,
    input logic reset_n_i,
    output logic valid_o,
    output logic fetch_o,
    output logic [31:0] paddr_o,
    output logic [31:0] wdata_o,
    output logic [3:0] wstrb_o,
    input logic ready_i,
    input logic access_fault_i,
    input logic timer_irq_i,
    input logic [31:0] rdata_i,
    output logic machine_mode_o,
    output logic halted_o,
    output logic reboot_req_o,
    input logic tag_write_i,
    input logic [6:0] tag_addr_i,
    input logic [15:0] tag_wdata_i,
    output logic [15:0] tag_rdata_o
);

  if (DATAPATH_WIDTH < 1 || DATAPATH_WIDTH > kianv_angstrom_pkg::XLEN ||
      (DATAPATH_WIDTH & (DATAPATH_WIDTH - 1)) != 0) begin : invalid_width
    initial $fatal(1, "DATAPATH_WIDTH must be 1, 2, 4, 8, 16 or 32");
  end

  kianv_angstrom_pkg::decode_t decoded;
  kianv_angstrom_pkg::cpu_control_t control;
  kianv_angstrom_pkg::cpu_status_t status;

  kianv_angstrom_pkg::xlen_t pc, immediate;
  logic [31:0] insn;
  logic [DATAPATH_WIDTH-1:0] read_slice, alu_result;
  kianv_angstrom_pkg::imm_src_t imm_src;
  logic legal;

  localparam logic [31:0] CONTROL_BASE = 32'h0300_0000;
  localparam logic [1:0] ACCESS_FETCH = 0, ACCESS_LOAD = 1, ACCESS_STORE = 2;
  logic request, complete, tlb_miss, timer_pending;
  logic [31:0] vaddr, read_data;
  logic [4:0] trap_cause;
  logic mmu_enable, timer_irq_enable, translation_ready;
  logic tlb_flush, tlb_stage_vpn, tlb_fill;
  logic [19:0] tlb_fill_vpn;
  logic [31:0] control_rdata;

  logic amo_capture, md_load_done, md_run_done;
  logic [31:0] md_hi_next;
  logic reservation_valid, reservation_match;
  logic [22:0] reservation;

  logic control_select;
  assign control_select = request && machine_mode_o && !fetch_o &&
                          vaddr[31:4] == CONTROL_BASE[31:4];
  assign valid_o = translation_ready && !tlb_miss && !control_select;
  assign complete = ready_i || control_select || tlb_miss;
  assign read_data = control_select ? control_rdata : rdata_i;
  assign timer_pending = timer_irq_i && timer_irq_enable;

  fetch_unit #(
      .WIDTH(DATAPATH_WIDTH),
      .RESET_PC(RESET_PC),
      .TRAP_VECTOR(TRAP_VECTOR)
  ) fetch_path (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .halted_i(halted_o),
      .control_i(control),
      .jalr_i(decoded.jalr),
      .amo_i(decoded.amo),
      .md_hi_next_i(md_hi_next),
      .read_slice_i(read_slice),
      .alu_result_i(alu_result),
      .rdata_i(read_data),
      .pc_o(pc),
      .addr_o(vaddr),
      .insn_o(insn)
  );

  instruction_decoder decoder (
      .insn_i(insn),
      .imm_src_o(imm_src),
      .legal_o(legal),
      .decoded_o(decoded)
  );

  immediate_extend extend (
      .insn_i(insn[31:7]),
      .imm_src_i(imm_src),
      .imm_o(immediate)
  );

  control_unit #(
      .WIDTH(DATAPATH_WIDTH)
  ) controller (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .decoded_i(decoded),
      .legal_i(legal),
      .status_i(status),
      .ready_i(complete),
      .access_fault_i(access_fault_i),
      .tlb_miss_i(tlb_miss),
      .irq_i(timer_pending),
      .valid_o(request),
      .fetch_o(fetch_o),
      .control_o(control),
      .machine_mode_o(machine_mode_o),
      .halted_o(halted_o),
      .trap_cause_o(trap_cause),
      .md_load_done_i(md_load_done),
      .md_run_done_i(md_run_done),
      .sc_fails_i(decoded.store_conditional && !reservation_match),
      .amo_capture_o(amo_capture)
  );

  cpu_datapath #(
      .WIDTH(DATAPATH_WIDTH)
  ) datapath (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .halted_i(halted_o),
      .machine_mode_i(machine_mode_o),
      .trap_cause_i(trap_cause),
      .control_i(control),
      .decoded_i(decoded),
      .status_o(status),
      .immediate_i(decoded.amo ? '0 : immediate),
      .insn_i(insn),
      .pc_slice_i(pc[DATAPATH_WIDTH-1:0]),
      .addr_i(vaddr),
      .read_slice_o(read_slice),
      .alu_result_o(alu_result),
      .wdata_o(wdata_o),
      .wstrb_o(wstrb_o),
      .amo_capture_i(amo_capture),
      .rdata_i(read_data),
      .reservation_match_i(reservation_match),
      .md_hi_next_o(md_hi_next),
      .md_load_done_o(md_load_done),
      .md_run_done_o(md_run_done),
      .tag_write_i(tag_write_i),
      .tag_addr_i(tag_addr_i),
      .tag_wdata_i(tag_wdata_i),
      .tag_rdata_o(tag_rdata_o)
  );

  machine_mode_mmio m_mode_mmio (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .control_select_i(control_select),
      .machine_mode_i(machine_mode_o),
      .ready_i(complete),
      .access_fault_i(access_fault_i),
      .tlb_miss_i(tlb_miss),
      .reg_index_i(vaddr[3:2]),
      .wstrb_i(wstrb_o),
      .wdata_i(wdata_o),
      .trap_cause_i(trap_cause),
      .rdata_o(control_rdata),
      .reserve_i(amo_capture && decoded.load_reserved),
      .cancel_i(decoded.store_conditional && md_load_done &&
                control.state == kianv_angstrom_pkg::MD_LOAD),
      .reservation_valid_o(reservation_valid),
      .mmu_enable_o(mmu_enable),
      .timer_irq_enable_o(timer_irq_enable),
      .reboot_req_o(reboot_req_o),
      .tlb_flush_o(tlb_flush),
      .tlb_stage_vpn_o(tlb_stage_vpn),
      .tlb_fill_o(tlb_fill),
      .tlb_fill_vpn_o(tlb_fill_vpn)
  );

  logic [1:0] data_access;
  // An AMO needs write permission before its read
  assign data_access = (|wstrb_o) || (decoded.amo && !decoded.load_reserved)
      ? ACCESS_STORE : ACCESS_LOAD;

  wire [22:0] amo_word = {paddr_o[31], paddr_o[23:2]};
  always_ff @(posedge clk_i) begin
    if (amo_capture) begin
      if (decoded.load_reserved) reservation <= amo_word;
      reservation_match <= reservation_valid && reservation == amo_word;
    end
  end

  sv32_tlb #(
      .ENTRIES_PER_BANK(TLB_ENTRIES_PER_BANK)
  ) tlb (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .valid_i(request),
      .consume_i(complete),
      .translate_i(!machine_mode_o && mmu_enable),
      .vaddr_i(vaddr),
      .access_type_i(fetch_o ? ACCESS_FETCH : data_access),
      .ready_o(translation_ready),
      .miss_o(tlb_miss),
      .paddr_o(paddr_o),
      .flush_i(tlb_flush),
      .fill_i(tlb_fill),
      .fill_instruction_i(trap_cause == kianv_angstrom_pkg::FETCH_MISS),
      .stage_vpn_i(tlb_stage_vpn),
      .fill_vpn_i(tlb_fill_vpn),
      .fill_megapage_i(wdata_o[3]),
      .fill_ppn_i(wdata_o[31:12]),
      .fill_permissions_i(wdata_o[2:0])
  );

endmodule
