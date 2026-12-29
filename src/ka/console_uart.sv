// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module console_uart #(
    parameter integer CLK_HZ = 60_000_000,
    parameter integer BAUD   = 115200
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic valid_i,
    input logic [15:0] addr_i,
    input logic [31:0] wdata_i,
    input logic [3:0] wstrb_i,
    output logic [31:0] rdata_o,
    input logic config_miso_i,
    output logic config_cs_n_o,
    output logic config_sclk_o,
    output logic config_mosi_o,
    input logic rx_i,
    output logic tx_o
);
  localparam int SAMPLES_PER_BIT = 8;
  localparam int PHASE_BITS = $clog2(SAMPLES_PER_BIT);
  localparam integer SAMPLE_HZ = SAMPLES_PER_BIT * BAUD;
  localparam integer SAMPLE_DIV = (CLK_HZ + SAMPLE_HZ / 2) / SAMPLE_HZ;
  localparam integer DIV_BITS = 10;
  wire status_selected = addr_i[4];
  wire divider_selected = addr_i[4:2] == 3'd3;
  wire data_selected = addr_i[4:2] == 3'd0;
  logic [DIV_BITS-1:0] divider;
  logic [DIV_BITS-1:0] divider_last;  // offset 12: clocks per 1/8 bit, minus 1
  wire sample_tick = divider == divider_last;

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) divider_last <= DIV_BITS'(SAMPLE_DIV - 1);
    else if (valid_i && divider_selected && &wstrb_i[1:0]) divider_last <= wdata_i[DIV_BITS-1:0];
    if (!reset_n_i || sample_tick || (valid_i && divider_selected)) divider <= '0;
    else divider <= divider + 1'b1;
  end

  wire rx_data_read = valid_i && data_selected && !(|wstrb_i);
  wire status_read = valid_i && status_selected && !(|wstrb_i);

  logic [PHASE_BITS-1:0] tx_phase;
  logic [10:0] tx_frame;
  wire tx_empty = tx_frame == 0;
  wire tx_load = valid_i && data_selected && wstrb_i[0] && tx_empty;
  wire tx_shift = sample_tick && &tx_phase && !tx_empty;

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      tx_phase <= 0;
      tx_frame <= 0;
      tx_o <= 1;
    end else begin
      if (sample_tick) tx_phase <= tx_phase + 1'b1;
      if (tx_load) tx_frame <= {2'b11, wdata_i[7:0], 1'b0};
      else if (tx_shift) begin
        tx_frame <= tx_frame >> 1;
        tx_o <= tx_frame[0];
      end
    end
  end

  logic rx_meta, rx_sync;
  always_ff @(posedge clk_i) begin
    rx_meta <= rx_i;
    rx_sync <= rx_meta;
  end

  logic [6:0] rx_sample_count;
  logic [7:0] rx_shift;

  localparam logic [PHASE_BITS-1:0] MID_BIT = PHASE_BITS'(SAMPLES_PER_BIT / 2);
  wire [3:0] bit_number = rx_sample_count[6:PHASE_BITS];
  wire rx_bit_center = rx_sample_count[PHASE_BITS-1:0] == MID_BIT;
  wire rx_start_center = rx_sample_count == 7'(MID_BIT);
  wire rx_stop_center = bit_number[3] && bit_number[0] && rx_bit_center;
  wire stop_timeout = bit_number[3] && bit_number[1];

  wire first_timeout_sample = stop_timeout && !rx_sample_count[0];
  wire break_held = stop_timeout && rx_sample_count[0];
  wire rx_complete = sample_tick && ((rx_stop_center && rx_sync) || first_timeout_sample);
  wire rx_rearm = rx_sync && (rx_start_center || rx_stop_center || stop_timeout);
  wire rx_counting = rx_sample_count != 0 || !rx_sync;

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) rx_sample_count <= 0;
    else if (sample_tick) begin
      if (rx_rearm) rx_sample_count <= 0;
      else if (!break_held && rx_counting) rx_sample_count <= rx_sample_count + 1'b1;
      if (rx_bit_center && !rx_stop_center) rx_shift <= {rx_sync, rx_shift[7:1]};
    end
  end

  logic [7:0] rx_slots[0:1];
  logic rx_head, rx_data_ready, rx_full;

  wire rx_tail = rx_head ^ (rx_data_ready && !rx_full);
  wire rx_pop = rx_data_ready && rx_data_read;
  wire rx_push = rx_complete && (!rx_full || rx_pop);

  always_ff @(posedge clk_i) begin
    if (rx_push && !rx_tail) rx_slots[0] <= rx_shift;
    if (rx_push && rx_tail) rx_slots[1] <= rx_shift;

    if (!reset_n_i) begin
      rx_data_ready <= 0;
      rx_full <= 0;
      rx_head <= 0;
    end else begin
      if (rx_pop) rx_head <= !rx_head;

      case ({
        rx_push, rx_pop
      })
        2'b10: begin
          rx_data_ready <= 1;
          rx_full <= rx_data_ready;
        end
        2'b01: begin
          rx_data_ready <= rx_full;
          rx_full <= 0;
        end
        default: ;
      endcase
    end
  end

  logic rx_overrun, rx_framing_error;
  wire overrun_event = rx_complete && rx_full && !rx_pop;
  wire framing_event = rx_complete && first_timeout_sample;
  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      rx_overrun <= 0;
      rx_framing_error <= 0;
    end else begin
      rx_overrun <= overrun_event || (rx_overrun && !status_read);
      rx_framing_error <= framing_event || (rx_framing_error && !status_read);
    end
  end

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) {config_cs_n_o, config_sclk_o, config_mosi_o} <= 3'b100;
    else if (valid_i && status_selected && wstrb_i[0])
      {config_cs_n_o, config_sclk_o, config_mosi_o} <= wdata_i[2:0];
  end

  logic [7:0] line_status;
  always_comb begin
    line_status = '0;
    line_status[7] = config_miso_i;
    line_status[6] = tx_empty;
    line_status[5] = tx_empty;
    line_status[3] = rx_framing_error;
    line_status[1] = rx_overrun;
    line_status[0] = rx_data_ready;

    rdata_o = '0;
    if (status_selected) rdata_o[7:0] = line_status;
    else rdata_o[7:0] = rx_head ? rx_slots[1] : rx_slots[0];
  end
endmodule
