// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module soc_address_map #(
    parameter logic [31:0] UART_BASE     = 32'h1000_0000, // 32 B aligned
    parameter logic [31:0] MTIMECMP_BASE = 32'h0200_4000, // 8 B aligned
    parameter logic [31:0] MTIME_BASE    = 32'h0200_bff8, // 8 B aligned
    parameter logic [31:0] RAM_BASE      = 32'h8000_0000, // 16 MiB aligned
    parameter logic [31:0] NOR_BASE      = 32'h2000_0000  // 16 MiB aligned
) (
    input logic valid_i,
    input logic machine_mode_i,
    input logic fetch_i,
    input logic write_i,
    input logic [31:0] paddr_i,
    output logic uart_select_o,
    output logic timer_select_o,
    output logic cache_select_o,
    output logic nor_select_o,
    output logic io_select_o,
    output logic access_fault_o,
    output logic [24:0] chip_addr_o
);
  if (UART_BASE[4:0] != 0 || MTIME_BASE[2:0] != 0 || MTIMECMP_BASE[2:0] != 0 ||
      RAM_BASE[23:0] != 0 || NOR_BASE[23:0] != 0) begin : invalid_alignment
    initial $fatal(1, "Address decoder bases must be aligned to their windows");
  end
  if (MTIME_BASE[15:3] == MTIMECMP_BASE[15:3]) begin : ambiguous_timer_offsets
    initial $fatal(1, "MTIME and MTIMECMP need distinct 16-bit timer offsets");
  end

  wire machine_access = valid_i && machine_mode_i && !fetch_i;
  assign uart_select_o = machine_access && paddr_i[31:5] == UART_BASE[31:5];
  assign timer_select_o = machine_access &&
      (paddr_i[31:3] == MTIMECMP_BASE[31:3] || paddr_i[31:3] == MTIME_BASE[31:3]);

  wire ram_window = paddr_i[31:24] == RAM_BASE[31:24];
  wire xip_overlay = !machine_mode_i && ram_window && paddr_i[23:20] == 0;
  wire in_nor_range = paddr_i[31:24] == NOR_BASE[31:24];
  // GPIO and SPI: open to every mode, the page tables decide who gets them
  assign io_select_o = valid_i && !fetch_i &&
      (paddr_i[31:20] == 12'h105 || paddr_i[31:20] == 12'h106);

  wire romfs_data_access = !fetch_i && (paddr_i[23] || (paddr_i[22] && !(&paddr_i[21:20])));
  wire nor_window = in_nor_range && (machine_mode_i || romfs_data_access);
  assign nor_select_o = !write_i && (xip_overlay || nor_window);

  // Only cache-selected addresses reach QSPI. When the apertures are in
  // opposite halves of the address space, one bit identifies the chip.
  wire nor_chip = (NOR_BASE[31] != RAM_BASE[31])
      ? (paddr_i[31] == NOR_BASE[31]) : in_nor_range;
  assign chip_addr_o = {xip_overlay || nor_chip, paddr_i[23:0]};
  wire mapped_memory = nor_select_o || (ram_window && !xip_overlay);
  assign cache_select_o = valid_i && mapped_memory;
  assign access_fault_o = valid_i && !(mapped_memory || uart_select_o || timer_select_o || io_select_o);
endmodule
