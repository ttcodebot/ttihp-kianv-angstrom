// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module machine_mode_mmio (
    input logic clk_i,
    input logic reset_n_i,
    input logic control_select_i,
    input logic machine_mode_i,
    input logic ready_i,
    input logic access_fault_i,
    input logic tlb_miss_i,
    input logic [1:0] reg_index_i,
    input logic [3:0] wstrb_i,
    input logic [31:0] wdata_i,
    input logic [4:0] trap_cause_i,
    output logic [31:0] rdata_o,
    input logic reserve_i,
    input logic cancel_i,
    output logic reservation_valid_o,
    output logic mmu_enable_o,
    output logic timer_irq_enable_o,
    output logic reboot_req_o,
    output logic tlb_flush_o,
    output logic tlb_stage_vpn_o,
    output logic tlb_fill_o,
    output logic [19:0] tlb_fill_vpn_o
);

  localparam logic [1:0] STATUS = 0, VPN = 1, DESCRIPTOR = 2, REBOOT = 3;
  localparam int ENABLE_MMU = 0, ENABLE_IRQ = 1, FLUSH_TLB = 2;
  localparam int SET_RESERVATION = 3, CLEAR_RESERVATION = 4;

  logic lr_reservation_valid;
  assign reservation_valid_o = lr_reservation_valid;
  logic [3:0] vpn_high;
  logic control_write;
  logic status_write;
  assign control_write = control_select_i && &wstrb_i;
  assign status_write = control_write && reg_index_i == STATUS;
  assign tlb_stage_vpn_o = control_write && reg_index_i == VPN;
  assign tlb_fill_o = control_write && reg_index_i == DESCRIPTOR;
  assign reboot_req_o = control_write && reg_index_i == REBOOT;
  assign tlb_flush_o = status_write && wdata_i[FLUSH_TLB];
  assign tlb_fill_vpn_o = {vpn_high, wdata_i[27:12]};

  assign rdata_o = reg_index_i[0] ? {31'b0, lr_reservation_valid} : {27'b0, trap_cause_i};

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      mmu_enable_o <= 0;
      timer_irq_enable_o <= 0;
      lr_reservation_valid <= 0;
    end else begin
      if (status_write) begin
        mmu_enable_o <= wdata_i[ENABLE_MMU];
        timer_irq_enable_o <= wdata_i[ENABLE_IRQ];
        if (wdata_i[SET_RESERVATION] || wdata_i[CLEAR_RESERVATION])
          lr_reservation_valid <= wdata_i[SET_RESERVATION];
      end
      if (tlb_stage_vpn_o) vpn_high <= wdata_i[31:28];

      if (ready_i && !machine_mode_i && (|wstrb_i) && !access_fault_i && !tlb_miss_i)
        lr_reservation_valid <= 0;
      if (cancel_i) lr_reservation_valid <= 0;
      if (reserve_i) lr_reservation_valid <= 1;
    end
  end

endmodule
