// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module machine_timer #(
    parameter integer WIDTH = 1,
    parameter integer STARTUP_DELAY_BIT = 8,
    parameter integer MTIME_TAP_BIT = 16,
    parameter logic [15:0] MTIME_OFFSET = 16'hbff8,
    parameter logic [15:0] MTIMECMP_OFFSET = 16'h4000
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic valid_i,
    input logic [15:0] addr_i,
    input logic [31:0] wdata_i,
    input logic [3:0] wstrb_i,
    output logic [31:0] rdata_o,
    output logic ready_o,
    output logic timer_irq_o,
    output logic startup_delay_done_o,
    output logic mtime_tap_o
);

  if (WIDTH != 1 && WIDTH != 2 && WIDTH != 4 && WIDTH != 8) begin : invalid_width
    initial $fatal(1, "Timer WIDTH must be 1, 2, 4 or 8");
  end
  if (STARTUP_DELAY_BIT < 0 || STARTUP_DELAY_BIT >= 64) begin : invalid_delay
    initial $fatal(1, "STARTUP_DELAY_BIT must select an mtime bit");
  end

  if (MTIME_TAP_BIT < 0 || MTIME_TAP_BIT >= 64) begin : invalid_tap
    initial $fatal(1, "MTIME_TAP_BIT must select an mtime bit");
  end

  localparam integer SLICES = 64 / WIDTH;
  localparam integer PHASE_BITS = $clog2(SLICES);
  localparam int SLICES_PER_BYTE = 8 / WIDTH;
  localparam int BYTE_LSB = $clog2(SLICES_PER_BYTE);
  localparam int STARTUP_SLICE = STARTUP_DELAY_BIT / WIDTH;
  localparam int STARTUP_BIT = STARTUP_DELAY_BIT % WIDTH;

  logic [WIDTH-1:0] time_part, cmp_part;
  logic [PHASE_BITS-1:0] phase;
  logic initializing, busy, carry, borrow;

  wire [PHASE_BITS-1:0] next_phase = phase + 1'b1;
  wire first_slice = phase == 0;
  wire last_slice = &phase;
  wire accept = last_slice && valid_i && !busy;

  wire select_time = addr_i[15:3] == MTIME_OFFSET[15:3];
  wire select_cmp = addr_i[15:3] == MTIMECMP_OFFSET[15:3];
  wire selected_half = addr_i[2] == phase[PHASE_BITS-1];
  wire write_part = busy && selected_half && wstrb_i[phase[BYTE_LSB+:2]];
  wire [WIDTH-1:0] data_part = rdata_o[WIDTH-1:0];

  wire increment = first_slice ? !(busy && select_time && |wstrb_i) : carry;
  wire [WIDTH:0] sum = {1'b0, time_part} + (WIDTH + 1)'(increment);
  logic [WIDTH-1:0] next_time, next_cmp;

  always_comb begin
    next_time = sum[WIDTH-1:0];
    next_cmp  = cmp_part;
    if (initializing) begin
      next_time = '0;
      next_cmp  = '1;
    end else if (write_part) begin
      if (select_time) next_time = data_part;
      if (select_cmp) next_cmp = data_part;
    end
  end

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) mtime_tap_o <= 1'b0;
    else if (phase == PHASE_BITS'(MTIME_TAP_BIT / WIDTH))
      mtime_tap_o <= next_time[MTIME_TAP_BIT%WIDTH];
  end

  wire [WIDTH:0] difference = {1'b0, next_time} - {1'b0, next_cmp} - (WIDTH+1)'(!first_slice && borrow);

  // Every slice is read, updated and written back once per turn: a ring.
  logic [2*WIDTH-1:0] ring[0:SLICES-1];
  always_ff @(posedge clk_i) begin
    ring[0] <= {next_cmp, next_time};
    for (int n = 1; n < SLICES; n++) ring[n] <= ring[n-1];
  end
  assign {cmp_part, time_part} = ring[SLICES-1];

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      phase <= 0;
      initializing <= 1;
      busy <= 0;
      ready_o <= 0;
      timer_irq_o <= 0;
    end else begin
      phase   <= next_phase;
      carry   <= sum[WIDTH];
      borrow  <= difference[WIDTH];
      ready_o <= last_slice && busy;
      if (last_slice) begin
        initializing <= 0;
        busy <= accept;
        timer_irq_o <= !difference[WIDTH];
      end
    end
  end

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) startup_delay_done_o <= 0;
    else if (!initializing && phase == PHASE_BITS'(STARTUP_SLICE) && next_time[STARTUP_BIT])
      startup_delay_done_o <= 1;
  end

  logic [WIDTH-1:0] read_part;
  always_comb begin
    read_part = '0;
    if (select_time) read_part = time_part;
    else if (select_cmp) read_part = cmp_part;
  end

  always_ff @(posedge clk_i) begin
    if (accept) rdata_o <= wdata_i;
    else if (busy && selected_half) rdata_o <= {read_part, rdata_o[31:WIDTH]};
  end
endmodule
