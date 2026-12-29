// KianV Angstroem
// Copyright (c) 2026 Hirosh Dabui
// SPDX-License-Identifier: Apache-2.0
// Modified for IHP SRAM: one single-port RAM, at most 32 bits per entry.
//  - The staged VPN bits wait in flip-flops until the fill writes the entry.
//  - Only 16 MiB of RAM, NOR and devices are reachable while translating, so
//    the PPN is kept as {window, 12 bits}. Any other PPN reads back as page 0,
//    which the address map faults just the same.
//  - Fetch entries need only X, data entries only {W, R}.

module sv32_tlb #(
    parameter integer ENTRIES_PER_BANK = 128
) (
    input logic clk_i,
    input logic reset_n_i,
    input logic valid_i,
    input logic consume_i,
    input logic translate_i,
    input logic [31:0] vaddr_i,
    input logic [1:0] access_type_i,
    output logic ready_o,
    output logic miss_o,
    output logic [31:0] paddr_o,
    input logic flush_i,
    input logic fill_i,
    input logic fill_megapage_i,
    input logic fill_instruction_i,
    input logic stage_vpn_i,
    input logic [19:0] fill_vpn_i,
    input logic [19:0] fill_ppn_i,
    input logic [2:0] fill_permissions_i
);
  localparam logic [1:0] FETCH = 2'd0, STORE = 2'd2;
  localparam int PAGE_BITS = 12;
  localparam int ROW_BITS = $clog2(ENTRIES_PER_BANK);
  localparam int INDEX_BITS = ROW_BITS + 1;
  localparam int TAG_LSB = PAGE_BITS + ROW_BITS;
  localparam int TAG_BITS = 32 - TAG_LSB;
  localparam int STAGED_BITS = 16 - ROW_BITS;
  localparam int ENTRY_BITS = TAG_BITS + 2 + 12 + 1 + 2;

  wire [INDEX_BITS-1:0] lookup_index = {access_type_i == FETCH, vaddr_i[TAG_LSB-1:PAGE_BITS]};
  logic [INDEX_BITS-1:0] write_index;
  logic [STAGED_BITS-1:0] staged_vpn;
  logic clearing, probe_pending;

  always_ff @(posedge clk_i) begin
    if (stage_vpn_i) staged_vpn <= fill_vpn_i[15:ROW_BITS];
    if (!reset_n_i || flush_i) begin
      clearing <= 1;
      write_index <= 0;
      probe_pending <= 0;
    end else begin
      if (clearing) begin
        write_index <= write_index + 1'b1;
        if (&write_index) clearing <= 0;
      end else if (stage_vpn_i) write_index <= {fill_instruction_i, fill_vpn_i[ROW_BITS-1:0]};
      probe_pending <= valid_i && translate_i && !clearing && !(ready_o && consume_i);
    end
  end

  wire fill_io = fill_ppn_i[19:12] == 8'h10;  // window code 3
  wire fill_ram = fill_ppn_i[19:12] == 8'h80 || fill_io;
  wire fill_nor = fill_ppn_i[19:12] == 8'h20 || fill_io;
  wire [1:0] fill_allowed = clearing ? 2'b0
      : fill_instruction_i ? {1'b0, fill_permissions_i[0]} : fill_permissions_i[2:1];
  wire [ENTRY_BITS-1:0] fill_entry = {
    fill_vpn_i[19:16], staged_vpn, fill_nor, fill_ram, fill_ppn_i[11:0], fill_megapage_i, fill_allowed
  };

  wire write = clearing || fill_i;
  wire [31:0] wdata = 32'(fill_entry);
  wire [31:0] rdata;
  ka_tlb_sram #(.AW(INDEX_BITS)) mem_lo (
      .clk_i(clk_i),
      .write_i(write),
      .addr_i(write ? write_index : lookup_index),
      .wdata_i(wdata[0+:16]),
      .rdata_o(rdata[0+:16])
  );
  ka_tlb_sram #(.AW(INDEX_BITS)) mem_hi (
      .clk_i(clk_i),
      .write_i(write),
      .addr_i(write ? write_index : lookup_index),
      .wdata_i(wdata[16+:16]),
      .rdata_o(rdata[16+:16])
  );

  wire [TAG_BITS-1:0] tag;
  wire in_nor, in_ram, megapage;
  wire [11:0] ppn_low;
  wire [1:0] allowed;
  assign {tag, in_nor, in_ram, ppn_low, megapage, allowed} = rdata[ENTRY_BITS-1:0];
  wire in_io = in_ram && in_nor;
  wire [19:0] ppn = {in_ram && !in_io, 1'b0, in_nor && !in_io, in_io, 4'b0, ppn_low};
  wire permitted = access_type_i == STORE ? allowed[1] : allowed[0];

  assign ready_o = valid_i && (!translate_i || (probe_pending && !flush_i));
  assign miss_o  = ready_o && translate_i && (tag != vaddr_i[31:TAG_LSB] || !permitted);

  assign paddr_o = {
    translate_i ? ppn[19:10] : vaddr_i[31:22],
    translate_i && !megapage ? ppn[9:0] : vaddr_i[21:12],
    vaddr_i[11:0]
  };
endmodule
