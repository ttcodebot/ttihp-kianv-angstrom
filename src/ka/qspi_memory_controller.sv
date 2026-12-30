// SPDX-License-Identifier: Apache-2.0
/*
 * KianV Angstroem
 * KianV RISC-V Linux/XV6 SoC
 * RISC-V SoC/ASIC Design
 *
 * Copyright (c) 2026 Hirosh Dabui <hirosh@dabui.de>
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
// Adapted from kianv_smem (TTIHP26a) for the iCE40. See LICENSING.md.

`default_nettype none
module qspi_memory_controller #(
    parameter integer POWERUP_CYCLES = 10000,
    parameter bit REGISTER_DQ = 0,
    parameter bit RAM_QPI = 0,
    parameter bit NOR_QPI = 0,
    parameter bit QPI_READ_EB = 0,
    parameter bit SPI_WRITES_BANK_A = 0,

    parameter bit SPI_ONLY = 0,

    parameter bit EXTRA_CS_LEAD = 0,
    parameter bit EXTRA_PHASE_GAPS = 0,
    parameter integer WRITE_SETUP_CYCLES = 0
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic valid_i,
    input logic [24:0] addr_i,
    input logic [31:0] wdata_i,
    input logic [3:0] wstrb_i,
    input logic [2:0] burst_words_minus_one_i,
    output logic ready_o,
    output logic [31:0] rdata_o,
    output logic nibble_valid_o,
    output logic [2:0] nibble_index_o,
    output logic sclk_en_o,
    output logic [3:0] cs_n_o,
    input logic late_i,  // read data is taken one cycle later
    input logic [3:0] dq_i,
    output logic [3:0] dq_o,
    output logic [3:0] dq_oe_o
);

  localparam logic [2:0] SPI_BYTE_LAST = 7, QUAD_WORD_LAST = 7, QUAD_ADDRESS_LAST = 5;
  localparam logic [2:0] QPI_DUMMY_LAST = 3, EB_DUMMY_LAST = 5;
  localparam logic [2:0] QPI_COMMAND_LAST = 1, NOR_SETUP_LAST = 3;
  localparam logic [7:0] SPI_READ_CMD = 8'h03, SPI_WRITE_CMD = 8'h02;
  localparam logic [7:0] QUAD_READ_CMD = 8'heb, QUAD_WRITE_CMD = 8'h38;
  localparam logic [7:0] QPI_READ_CMD = 8'h0b, QPI_WRITE_CMD = 8'h02;
  localparam logic [7:0] RESET_ENABLE_CMD = 8'h66, RESET_CMD = 8'h99;
  localparam logic [7:0] RAM_ENTER_QPI = 8'h35, RAM_EXIT_QPI = 8'hf5;
  localparam logic [7:0] NOR_ENTER_QPI = 8'h38, NOR_EXIT_QPI = 8'hff;
  localparam logic [15:0] NOR_READ_PARAMETERS = 16'hc010;
  localparam logic [3:0] DRIVE_ALL = 4'b1111, DRIVE_MOSI = 4'b0001, RELEASE_DQ = 4'b0000;

  typedef enum logic [3:0] {
    POWER_UP,
    IDLE,
    COMMAND,
    QUAD_ADDRESS,
    READ_DUMMY,
    QUAD_DATA,
    DONE,
    CS_HIGH,
    SPI_ADDR = 4'd9,
    SPI_WRITE,
    SPI_READ,
    CS_SETUP,
    PHASE_GAP
  } state_t;
  state_t state, gap_target;
  localparam bit PHASE_GAPS = EXTRA_PHASE_GAPS && REGISTER_DQ;
  wire [3:0] pad_phase = PHASE_GAPS && state == PHASE_GAP ? gap_target : state;
  localparam integer START_BITS = $clog2(POWERUP_CYCLES + 1);
  localparam integer TIMER_BITS = START_BITS > 0 ? START_BITS : 1;
  logic [TIMER_BITS-1:0] timer;
  logic [2:0] phase_count, transfers_left;
  logic [1:0] spi_byte;
  logic [1:0] init_bank;
  logic initializing, sclk_en;

  localparam logic [1:0] EXIT_QUAD = 0, CONFIGURE_CHIP = 2, RAM_ENABLE_QPI = 3;
  localparam logic [2:0] INIT_CS_HIGH_LAST = 3;
  logic [1:0] init_step;
  localparam [1:0] FIRST_INIT_STEP = EXIT_QUAD;
  localparam [1:0] LAST_INIT_STEP = RAM_QPI && !SPI_ONLY ? RAM_ENABLE_QPI : CONFIGURE_CHIP;

  logic [31:0] rx_shift;
  if (SPI_ONLY) begin : serial_rx
    logic receive_bit;
    if (REGISTER_DQ) begin : delayed
      logic delayed_strobe;
      always_ff @(posedge clk_i) delayed_strobe <= reset_n_i && state == SPI_READ;
      assign receive_bit = delayed_strobe;
    end else begin : direct
      assign receive_bit = state == SPI_READ;
    end
    always_ff @(posedge clk_i) if (receive_bit) rx_shift <= {rx_shift[30:0], dq_i[1]};
  end else begin : quad_rx
    always_ff @(posedge clk_i) rx_shift <= {rx_shift[27:0], dq_i};
  end
  assign rdata_o = {rx_shift[7:0], rx_shift[15:8], rx_shift[23:16], rx_shift[31:24]};

  wire write = |wstrb_i;
  localparam bit EXTRA_WRITE_SETUP = WRITE_SETUP_CYCLES != 0 && REGISTER_DQ;
  localparam bit SPLIT_WRITE_SETUP = WRITE_SETUP_CYCLES >= 2 && REGISTER_DQ;
  localparam bit SINGLE_LANE_SETUP = WRITE_SETUP_CYCLES == 4 && REGISTER_DQ;
  localparam logic [1:0] LAST_SETUP_STEP = SINGLE_LANE_SETUP ? 2'd3 : 2'd1;

  wire [1:0] byte_offset = {!(|wstrb_i[1:0]) && write, !(wstrb_i[0] || wstrb_i[2]) && write};
  // Bit 23 is part of the NOR address, but selects the bank of the RAM
  wire [23:0] byte_addr = {addr_i[24] && addr_i[23], addr_i[22:2], byte_offset};
  wire [2:0] write_lane = {2'd3 - phase_count[2:1] + byte_offset, phase_count[0]};

  wire receive = state == QUAD_DATA && !write;
  wire [2:0] read_lane = {~phase_count[2:1], phase_count[0]};
  if (REGISTER_DQ) begin : pad_delay
    logic capture, capture_late, active;
    logic [2:0] index, index_late;
    always_ff @(posedge clk_i) begin
      active  <= reset_n_i && sclk_en;
      capture <= reset_n_i && receive;
      index   <= read_lane;
      capture_late <= reset_n_i && capture;
      index_late   <= index;
    end
    assign sclk_en_o = active;
    assign nibble_valid_o = late_i ? capture_late : capture;
    assign nibble_index_o = late_i ? index_late : index;
  end else begin : direct
    assign sclk_en_o = sclk_en;
    assign nibble_valid_o = receive;
    assign nibble_index_o = read_lane;
  end
  wire [3:0] nibble = pad_phase == QUAD_ADDRESS
      ? byte_addr[phase_count*4+:4]
      : wdata_i[write_lane*4+:4];

  logic [3:0] output_nibble;
  logic write_setup_done;
  if (SPLIT_WRITE_SETUP) begin : stage_write_lanes
    logic [1:0] step;
    logic [2:0] held;
    wire sending = state == QUAD_DATA && write;
    always_ff @(posedge clk_i) begin
      if (state == QUAD_ADDRESS) begin
        step <= 0;
        held <= nibble[3:1];
      end else if (sending) begin
        step <= sclk_en ? 0 : step + 1'b1;
        if (SINGLE_LANE_SETUP) begin
          case (step)
            0: held[0] <= nibble[1];
            1: held[1] <= nibble[2];
            2: held[2] <= nibble[3];
            default: ;
          endcase
        end else if (step == 0) held <= nibble[3:1];
      end
    end
    wire dq2 = SINGLE_LANE_SETUP ? held[1] : nibble[2];
    assign output_nibble = sending ? {held[2], dq2, held[0], nibble[0]} : nibble;
    assign write_setup_done = step == LAST_SETUP_STEP;
  end else begin : direct_write
    assign output_nibble = nibble;
    assign write_setup_done = 1'b1;
  end

  localparam integer NOR_BIT = 24, RAM_BANK_BIT = 23;

  wire nor_mode = !NOR_QPI && addr_i[NOR_BIT] && pad_phase == READ_DUMMY && phase_count[2];
  wire qpi = addr_i[NOR_BIT]
      ? NOR_QPI
      : RAM_QPI && !SPI_ONLY && (!SPI_WRITES_BANK_A || addr_i[RAM_BANK_BIT]);
  wire serial_ram_write = SPI_ONLY || (SPI_WRITES_BANK_A && !addr_i[RAM_BANK_BIT]);
  wire spi_write = serial_ram_write && !addr_i[NOR_BIT] && write;
  wire spi_read = SPI_ONLY && !addr_i[NOR_BIT] && !write;
  wire insert_gap = PHASE_GAPS && !addr_i[NOR_BIT];

  wire nor_init = NOR_QPI && init_bank[1];

  wire [1:0] last_init = nor_init || (SPI_WRITES_BANK_A && init_bank == 0) ?
                          CONFIGURE_CHIP : LAST_INIT_STEP;
  localparam [1:0] LAST_CHIP = NOR_QPI ? 2 : 1;

  wire nor_parameters = nor_init && init_step == CONFIGURE_CHIP;
  wire quad_cmd = initializing ? init_step == EXIT_QUAD || nor_parameters : qpi;
  logic [7:0] spi_cmd, qpi_cmd;
  logic [3:0] quad_bits;

  always_comb begin
    if (initializing) begin
      if (nor_init) spi_cmd = NOR_ENTER_QPI;
      else
        case (init_step)
          RAM_ENABLE_QPI: spi_cmd = RAM_ENTER_QPI;
          CONFIGURE_CHIP: spi_cmd = RESET_CMD;
          default: spi_cmd = RESET_ENABLE_CMD;
        endcase
    end else if (write) spi_cmd = spi_write ? SPI_WRITE_CMD : QUAD_WRITE_CMD;
    else spi_cmd = spi_read ? SPI_READ_CMD : QUAD_READ_CMD;
  end

  always_comb begin
    if (initializing) qpi_cmd = nor_init ? NOR_EXIT_QPI : RAM_EXIT_QPI;
    else if (write) qpi_cmd = QPI_WRITE_CMD;
    else qpi_cmd = QPI_READ_EB ? QUAD_READ_CMD : QPI_READ_CMD;
  end

  always_comb begin
    quad_bits = phase_count[0] ? qpi_cmd[7:4] : qpi_cmd[3:0];
    if (initializing && nor_init && init_step != EXIT_QUAD) begin
      case (phase_count)
        3: quad_bits = NOR_READ_PARAMETERS[15:12];
        1: quad_bits = NOR_READ_PARAMETERS[7:4];
        default: quad_bits = 0;
      endcase
    end
  end

  wire [3:0] opcode = quad_cmd ? quad_bits : {3'b0, spi_cmd[phase_count]};
  wire serial_body = (SPI_ONLY || SPI_WRITES_BANK_A) && (state == SPI_ADDR || state == SPI_WRITE);
  wire serial_bit = state == SPI_ADDR
      ? byte_addr[{spi_byte, phase_count}]
      : wdata_i[{spi_byte, phase_count}];
  wire drive_quad = nor_mode || pad_phase == QUAD_ADDRESS || (pad_phase == QUAD_DATA && write) ||
                    state == POWER_UP;
  always_comb begin
    if (nor_mode) dq_o = 4'hf;
    else if (state == POWER_UP) dq_o = 0;
    else if (state == COMMAND) dq_o = opcode;
    else if (serial_body) dq_o = {3'b0, serial_bit};
    else dq_o = output_nibble;

    if (state == COMMAND) dq_oe_o = quad_cmd ? DRIVE_ALL : DRIVE_MOSI;
    else if (serial_body) dq_oe_o = DRIVE_MOSI;
    else dq_oe_o = drive_quad ? DRIVE_ALL : RELEASE_DQ;
  end

  wire full_word = &wstrb_i;
  wire half_word = wstrb_i == 4'b0011 || wstrb_i == 4'b1100;

  localparam logic [2:0] WORD_END = 0, HALFWORD_END = 4, BYTE_END = 6;
  logic [2:0] last_write_nibble, last_spi_byte;
  always_comb begin
    if (full_word) last_write_nibble = WORD_END;
    else if (half_word) last_write_nibble = HALFWORD_END;
    else last_write_nibble = BYTE_END;

    if (!write || full_word) last_spi_byte = 3;
    else if (half_word) last_spi_byte = 1;
    else last_spi_byte = 0;
  end

  always_ff @(posedge clk_i) begin
    if (!reset_n_i) begin
      state <= POWER_UP;
      timer <= TIMER_BITS'(POWERUP_CYCLES);
      initializing <= 1;
      init_step <= FIRST_INIT_STEP;
      init_bank <= 2'd0;
      cs_n_o <= 4'hf;
      ready_o <= 0;
      sclk_en <= 0;
    end else begin
      ready_o <= 0;

      phase_count <= phase_count - 1'b1;
      case (state)
        POWER_UP: begin
          if (timer != 0) timer <= timer - 1'b1;
          else state <= IDLE;
        end
        IDLE: begin
          if (initializing || valid_i) begin
            cs_n_o <= ~(4'b1 << (initializing ? init_bank
                : {addr_i[NOR_BIT], !addr_i[NOR_BIT] && addr_i[RAM_BANK_BIT]}));
            if (initializing && nor_parameters) phase_count <= NOR_SETUP_LAST;
            else phase_count <= quad_cmd ? QPI_COMMAND_LAST : SPI_BYTE_LAST;
            sclk_en <= !EXTRA_CS_LEAD;
            state   <= EXTRA_CS_LEAD ? CS_SETUP : COMMAND;
          end
        end
        CS_SETUP: begin
          phase_count <= phase_count;
          sclk_en <= 1;
          state <= COMMAND;
        end
        PHASE_GAP: begin

          phase_count <= phase_count;
          sclk_en <= !(gap_target == QUAD_DATA && write && EXTRA_WRITE_SETUP);
          state <= gap_target;
        end
        COMMAND: begin
          if (phase_count == 0) begin
            if (initializing) begin
              sclk_en <= 0;
              state   <= DONE;
            end else if (spi_write || spi_read) begin
              spi_byte <= 2;
              phase_count <= SPI_BYTE_LAST;
              state <= SPI_ADDR;
            end else begin
              phase_count <= QUAD_ADDRESS_LAST;
              if (insert_gap) begin
                sclk_en <= 0;
                gap_target <= QUAD_ADDRESS;
                state <= PHASE_GAP;
              end else state <= QUAD_ADDRESS;
            end
          end
        end
        SPI_ADDR: begin
          if (phase_count == 0) begin
            phase_count <= SPI_BYTE_LAST;
            if (spi_byte != 0) spi_byte <= spi_byte - 1'b1;
            else begin
              spi_byte <= byte_offset;
              transfers_left <= last_spi_byte;
              state <= write ? SPI_WRITE : SPI_READ;
            end
          end
        end

        SPI_WRITE, SPI_READ: begin
          if (phase_count == 0) begin
            phase_count <= SPI_BYTE_LAST;
            if (state == SPI_WRITE) spi_byte <= spi_byte + 1'b1;
            transfers_left <= transfers_left - 1'b1;
            if (transfers_left == 0) begin
              sclk_en <= 0;
              state   <= DONE;
            end
          end
        end
        QUAD_ADDRESS: begin
          if (phase_count == 0) begin
            if (write) begin

              phase_count <= QUAD_WORD_LAST;
              if (EXTRA_WRITE_SETUP) sclk_en <= 0;
            end else begin
              phase_count <= qpi && !QPI_READ_EB ? QPI_DUMMY_LAST : EB_DUMMY_LAST;
            end
            if (insert_gap) begin
              sclk_en <= 0;
              gap_target <= write ? QUAD_DATA : READ_DUMMY;
              state <= PHASE_GAP;
            end else state <= write ? QUAD_DATA : READ_DUMMY;
            transfers_left <= burst_words_minus_one_i;
          end
        end
        READ_DUMMY: begin
          if (phase_count == 0) begin
            phase_count <= QUAD_WORD_LAST;
            if (insert_gap) begin
              sclk_en <= 0;
              gap_target <= QUAD_DATA;
              state <= PHASE_GAP;
            end else state <= QUAD_DATA;
          end
        end
        QUAD_DATA: begin
          if (write) begin

            if (EXTRA_WRITE_SETUP) sclk_en <= !sclk_en && write_setup_done;
            if (EXTRA_WRITE_SETUP && !sclk_en) phase_count <= phase_count;
            else if (phase_count == last_write_nibble) begin
              sclk_en <= 0;
              state   <= DONE;
            end
          end else if (phase_count == 0) begin
            ready_o <= 1;
            transfers_left <= transfers_left - 1'b1;
            if (transfers_left == 0) begin
              sclk_en <= 0;
              state   <= DONE;
            end
          end
        end
        DONE: begin
          cs_n_o  <= 4'hf;
          ready_o <= !initializing && (write || spi_read);
          if (initializing) begin
            init_step <= init_step == last_init ? FIRST_INIT_STEP : init_step + 1'b1;
            if (init_step == last_init) begin
              init_bank <= init_bank + 1'b1;
              initializing <= init_bank != LAST_CHIP;
            end
          end
          phase_count <= initializing ? INIT_CS_HIGH_LAST : 3'd0;
          state <= CS_HIGH;
        end
        CS_HIGH: if (phase_count == 0) state <= IDLE;
        default: state <= POWER_UP;
      endcase
    end
  end
endmodule
`default_nettype wire
