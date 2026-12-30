/*
 * SwizzlePad: 16-byte two-bank scratchpad with an on-tile INT4 dot-product unit
 * SPDX-License-Identifier: Apache-2.0
 */
`default_nettype none

module tt_um_swizzlepad (
    input  wire [7:0] ui_in,    // command payload / read page
    output wire [7:0] uo_out,   // read data, or status when CMD is not READ
    input  wire [7:0] uio_in,   // [3:0] CMD
    output wire [7:0] uio_out,  // [7] ERR, [5] FULL, [4] READY
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
  wire ready, full, err;

  swizzlepad_core #(.LANES(2), .FLAT(0)) core (
      .clk(clk), .rst_n(rst_n), .cmd(uio_in[3:0]), .payload(ui_in),
      .dout(uo_out), .ready(ready), .full(full), .err(err)
  );

  assign uio_out = {err, 1'b0, full, ready, 4'b0000};
  assign uio_oe  = 8'hF0;

  wire _unused = &{ena, uio_in[7:4], 1'b0};
endmodule
