/*
 * 8 x 8 flip-flop bank: one write row, one combinational read row.
 * SPDX-License-Identifier: Apache-2.0
 */
`default_nettype none

module swizzlepad_bank (
    input  wire       clk,
    input  wire       we,
    input  wire [2:0] wrow,
    input  wire [7:0] wdata,
    input  wire [2:0] rrow,
    output wire [7:0] rdata
);
  reg [7:0] mem [0:7];
  always @(posedge clk) if (we) mem[wrow] <= wdata;
  assign rdata = mem[rrow];
endmodule
