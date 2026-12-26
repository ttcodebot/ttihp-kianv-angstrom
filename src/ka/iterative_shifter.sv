// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0

module iterative_shifter #(
    parameter int WIDTH = 8
) (
    input logic clk_i,
    input logic enable_i,
    input kianv_angstrom_pkg::cpu_control_t control_i,
    input logic register_count_i,
    input logic right_i,
    input logic arithmetic_i,
    input kianv_angstrom_pkg::bit_index_t shamt_i,
    input logic [WIDTH-1:0] read_slice_i,
    input logic [WIDTH-1:0] saved_slice_i,
    input logic carry_i,
    output logic [WIDTH-1:0] result_o,
    output logic done_o,
    output logic repeat_o,
    output logic save_neighbor_o,
    output logic carry_o
);

  localparam int XLEN = kianv_angstrom_pkg::XLEN;
  localparam int SHAMT_BITS = kianv_angstrom_pkg::BIT_INDEX_WIDTH;
  localparam int NIBBLE_BITS = 4;
  kianv_angstrom_pkg::bit_index_t shift_remaining, shift_count, step;

  if (WIDTH >= SHAMT_BITS) begin : single_read
    assign shift_count = SHAMT_BITS'(read_slice_i);
  end else begin : gather_count
    always_comb begin
      shift_count = shift_remaining;
      for (int n = 0; n < SHAMT_BITS; n++) begin
        if (control_i.slice_index == SHAMT_BITS'(n / WIDTH)) shift_count[n] = read_slice_i[n%WIDTH];
      end
    end
  end

  logic forward_result;
  logic [WIDTH-1:0] source;
  logic first_slice;
  logic sign_fill;
  logic incoming_bit;
  logic [WIDTH-1:0] neighbor;
  assign forward_result = WIDTH == XLEN && repeat_o;
  assign source         = forward_result ? saved_slice_i : read_slice_i;
  assign first_slice    = control_i.slice_index == 0;
  assign sign_fill      = right_i && arithmetic_i && source[WIDTH-1];
  assign incoming_bit   = first_slice ? sign_fill : carry_i;
  assign neighbor       = first_slice ? {WIDTH{sign_fill}} : saved_slice_i;
  assign carry_o        = right_i ? read_slice_i[0] : read_slice_i[WIDTH-1];

  logic [WIDTH-1:0] by_one, by_four;
  assign by_one = right_i ? WIDTH'({incoming_bit, source} >> 1) : WIDTH'({source, incoming_bit});

  if (WIDTH > NIBBLE_BITS) begin : shift_four
    assign by_four = right_i ? WIDTH'({neighbor[NIBBLE_BITS-1:0], source} >> NIBBLE_BITS)
                             : WIDTH'({source, neighbor[WIDTH-1 -: NIBBLE_BITS]});
  end else begin : no_partial_nibble
    assign by_four = '0;
  end

  always_comb begin
    if (WIDTH > 1 && XLEN'(shift_remaining) >= WIDTH) begin
      step = SHAMT_BITS'(WIDTH);
      result_o = neighbor;
    end else if (WIDTH > NIBBLE_BITS && XLEN'(shift_remaining) >= NIBBLE_BITS) begin
      step = SHAMT_BITS'(NIBBLE_BITS);
      result_o = by_four;
    end else begin
      step = 1;
      result_o = shift_remaining == 0 ? source : by_one;
    end
  end
  assign done_o = shift_remaining <= step;
  assign save_neighbor_o = step != 1;

  always_ff @(posedge clk_i) begin
    if (enable_i) begin
      case (control_i.state)
        kianv_angstrom_pkg::SHIFT_PRIME: begin
          shift_remaining <= register_count_i ? shift_count : shamt_i;
          repeat_o <= 0;
        end
        kianv_angstrom_pkg::DO_SHIFT: begin
          if (control_i.last_slice) begin
            shift_remaining <= shift_remaining - step;
            repeat_o <= 1;
          end
        end
        default: ;
      endcase
    end
  end

endmodule
