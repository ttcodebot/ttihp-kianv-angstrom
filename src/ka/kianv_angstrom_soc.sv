// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module kianv_angstrom_soc #(
    parameter integer CLK_HZ = 60_000_000,
    parameter integer DATAPATH_WIDTH = 8,
    parameter integer CACHE_BYTES = 4096,
    parameter integer TLB_ENTRIES_PER_BANK = 128,
    parameter integer UART_BAUD = 115200,
    parameter integer MTIME_TAP_BIT = 16,
    parameter logic [31:0] UART_BASE     = 32'h1000_0000,
    parameter logic [31:0] MTIMECMP_BASE = 32'h0200_4000,
    parameter logic [31:0] MTIME_BASE    = 32'h0200_bff8,
    parameter logic [31:0] RAM_BASE      = 32'h8000_0000,
    parameter logic [31:0] NOR_BASE      = 32'h2000_0000
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic rx_i,
    output logic tx_o,
    output logic halted_o,
    output logic sclk_en_o,
    output logic mtime_tap_o,
    output logic reboot_req_o,
    output logic [3:0] cs_n_o,
    input logic config_miso_i,
    output logic config_cs_n_o,
    output logic config_sclk_o,
    output logic config_mosi_o,
    input logic [7:0] pins_i,
    output logic [7:0] pins_o,
    output logic [7:0] pins_enable_o,
    output logic spi_cs_n_o,
    output logic spi_sclk_o,
    output logic spi_mosi_o,
    input logic read_late_i,
    input logic [3:0] dq_i,
    output logic [3:0] dq_o,
    output logic [3:0] dq_oe_o
);

  localparam logic [31:0] BOOT_PC = NOR_BASE + 32'h0072_0000;
  localparam logic [31:0] TRAP_VECTOR = RAM_BASE + 32'h0000_0040;

  logic valid, fetch, ready, access_fault, machine_mode;
  logic [31:0] paddr, wdata, rdata;
  logic [3:0] wstrb;
  logic timer_irq, startup_delay_done;
  logic uart_select, timer_select, cache_select, nor_select, io_select;
  logic [24:0] chip_addr;
  wire write = |wstrb;

  logic tag_write;
  logic [6:0] tag_addr;
  logic [15:0] tag_wdata, tag_rdata;

  kianv_angstrom_cpu #(
      .DATAPATH_WIDTH(DATAPATH_WIDTH),
      .RESET_PC(BOOT_PC),
      .TRAP_VECTOR(TRAP_VECTOR),
      .TLB_ENTRIES_PER_BANK(TLB_ENTRIES_PER_BANK)
  ) cpu (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .valid_o(valid),
      .fetch_o(fetch),
      .paddr_o(paddr),
      .wdata_o(wdata),
      .wstrb_o(wstrb),
      .ready_i(ready),
      .access_fault_i(access_fault),
      .timer_irq_i(timer_irq),
      .rdata_i(rdata),
      .machine_mode_o(machine_mode),
      .halted_o(halted_o),
      .reboot_req_o(reboot_req_o),
      .tag_write_i(tag_write),
      .tag_addr_i(tag_addr),
      .tag_wdata_i(tag_wdata),
      .tag_rdata_o(tag_rdata)
  );

  soc_address_map #(
      .UART_BASE(UART_BASE),
      .MTIMECMP_BASE(MTIMECMP_BASE),
      .MTIME_BASE(MTIME_BASE),
      .RAM_BASE(RAM_BASE),
      .NOR_BASE(NOR_BASE)
  ) decode_address (
      .valid_i(valid),
      .machine_mode_i(machine_mode),
      .fetch_i(fetch),
      .write_i(write),
      .paddr_i(paddr),
      .uart_select_o(uart_select),
      .timer_select_o(timer_select),
      .cache_select_o(cache_select),
      .nor_select_o(nor_select),
      .io_select_o(io_select),
      .access_fault_o(access_fault),
      .chip_addr_o(chip_addr)
  );

  logic [31:0] io_rdata;
  device_io devices (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .valid_i(io_select),
      .gpio_i(paddr[21]),
      .word_i(paddr[4:2]),
      .wdata_i(wdata),
      .wstrb_i(wstrb),
      .rdata_o(io_rdata),
      .pins_i(pins_i),
      .pins_o(pins_o),
      .pins_enable_o(pins_enable_o),
      .spi_miso_i(config_miso_i),
      .spi_cs_n_o(spi_cs_n_o),
      .spi_sclk_o(spi_sclk_o),
      .spi_mosi_o(spi_mosi_o)
  );

  logic [31:0] uart_rdata, timer_rdata, cache_rdata;
  logic timer_ready, cache_ready;
  console_uart #(
      .CLK_HZ(CLK_HZ),
      .BAUD  (UART_BAUD)
  ) console (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .valid_i(uart_select),
      .addr_i(paddr[15:0]),
      .wdata_i(wdata),
      .config_miso_i(config_miso_i),
      .config_cs_n_o(config_cs_n_o),
      .config_sclk_o(config_sclk_o),
      .config_mosi_o(config_mosi_o),
      .wstrb_i(wstrb),
      .rdata_o(uart_rdata),
      .rx_i(rx_i),
      .tx_o(tx_o)
  );

  localparam integer STARTUP_DELAY_BIT = 8;
  machine_timer #(
      .WIDTH(1),
      .STARTUP_DELAY_BIT(STARTUP_DELAY_BIT),
      .MTIME_TAP_BIT(MTIME_TAP_BIT),
      .MTIME_OFFSET(MTIME_BASE[15:0]),
      .MTIMECMP_OFFSET(MTIMECMP_BASE[15:0])
  ) timer (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .valid_i(timer_select),
      .addr_i(paddr[15:0]),
      .wdata_i(wdata),
      .wstrb_i(wstrb),
      .rdata_o(timer_rdata),
      .ready_o(timer_ready),
      .timer_irq_o(timer_irq),
      .startup_delay_done_o(startup_delay_done),
      .mtime_tap_o(mtime_tap_o)
  );

  assign ready = cache_ready || uart_select || io_select || timer_ready || access_fault;
  always_comb begin
    rdata = cache_rdata;
    if (timer_select) rdata = timer_rdata;
    if (uart_select) rdata = uart_rdata;
    if (io_select) rdata = io_rdata;
  end

  logic mem_valid, mem_ready;
  logic [24:0] mem_addr;
  logic [2:0] burst_words_minus_one;
  logic nibble_valid;
  logic [2:0] nibble_index;

  unified_cache #(
      .CACHE_BYTES(CACHE_BYTES)
  ) l1 (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i),
      .valid_i(cache_select),
      .addr_i(chip_addr),
      .wstrb_i(wstrb),
      .ready_o(cache_ready),
      .rdata_o(cache_rdata),
      .mem_valid_o(mem_valid),
      .mem_ready_i(mem_ready),
      .mem_addr_o(mem_addr),
      .burst_words_minus_one_o(burst_words_minus_one),
      .nibble_valid_i(nibble_valid),
      .nibble_index_i(nibble_index),
      .dq_i(dq_i),
      .tag_write_o(tag_write),
      .tag_addr_o(tag_addr),
      .tag_wdata_o(tag_wdata),
      .tag_rdata_i(tag_rdata)
  );

  qspi_memory_controller #(
      .RAM_QPI(1),
      .NOR_QPI(1),
      .REGISTER_DQ(1),
      .POWERUP_CYCLES(0)
  ) memory_controller (
      .clk_i(clk_i),
      .reset_n_i(reset_n_i && startup_delay_done),
      .valid_i(mem_valid),
      .addr_i(mem_addr),
      .wdata_i(wdata),
      .wstrb_i(wstrb),
      .burst_words_minus_one_i(burst_words_minus_one),
      .ready_o(mem_ready),
      .rdata_o(),
      .nibble_valid_o(nibble_valid),
      .nibble_index_o(nibble_index),
      .sclk_en_o(sclk_en_o),
      .late_i(read_late_i),
      .cs_n_o(cs_n_o),
      .dq_i(dq_i),
      .dq_o(dq_o),
      .dq_oe_o(dq_oe_o)
  );
endmodule
