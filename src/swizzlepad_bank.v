/*
 * 8 x 8 flip-flop bank: one write row, one combinational read row.
 * SPDX-License-Identifier: Apache-2.0
 */
`default_nettype none

module swizzlepad_bank (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       we,
    input  wire [2:0] wrow,
    input  wire [7:0] wdata,
    input  wire [2:0] rrow,
    output wire [7:0] rdata
);
  reg [7:0] mem [0:7];
  integer i;
  always @(posedge clk or negedge rst_n)
    if (!rst_n) for (i = 0; i < 8; i = i + 1) mem[i] <= 8'd0;
    else if (we) mem[wrow] <= wdata;
  assign rdata = mem[rrow];
endmodule
