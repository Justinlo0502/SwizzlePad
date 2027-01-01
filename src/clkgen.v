// Core clock pair. `cke` samples the ALU early; `ck` is the same edge, later.
// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module clkgen (
    input  wire       clk,      // host clock
    input  wire       rst_n,
    input  wire       ext,      // 1: run from the host clock (ck is its falling edge)
    input  wire       ring_on,  // let the ring oscillate
    input  wire       go,       // pass clock edges to the core
    input  wire [4:0] code,     // larger is slower
    input  wire [1:0] delta,    // gap from cke to ck
    output wire       cke,
    output wire       ck
);
  // Ring: one inversion, then five switched delays worth roughly 1, 2, 4, 8 and 16 steps.
  wire [5:0] r;
  wire       ring;
  rz_nand u_ring (.a(ring_on), .b(r[5]), .y(ring));
  rz_line #(0, 2) u_base (.a(ring), .x(r[0]));
  genvar i;
  generate for (i = 0; i < 5; i = i + 1) begin : g
    wire slow;
    rz_line #(i == 0 ? 1 : i == 1 ? 2 : i == 2 ? 1 : 0,
              i == 2 ? 1 : i == 3 ? 3 : i == 4 ? 6 : 0) u_l (.a(r[i]), .x(slow));
    rz_mux u_m (.a0(r[i]), .a1(slow), .s(code[i]), .x(r[i+1]));
  end endgenerate

  // Buffers mark where each clock tree starts, so the layout tool leaves the ring alone.
  wire rclk;
  rz_buf u_rclk (.a(ring), .x(rclk));

  // `go` comes from the host clock, so synchronise it before it opens the ring's gate.
  reg [1:0] sync;
  always @(posedge rclk or negedge rst_n)
    if (!rst_n) sync <= 2'b00;
    else        sync <= {sync[0], go};

  wire cke_ring, cke_ext, cke_raw, ck_raw;
  rz_icg u_gr (.clk(rclk), .en(sync[1]),  .gclk(cke_ring));
  rz_icg u_ge (.clk(clk),  .en(go & ext), .gclk(cke_ext));
  rz_mux u_sel (.a0(cke_ring), .a1(cke_ext), .s(ext), .x(cke_raw));
  rz_buf u_cke (.a(cke_raw), .x(cke));

  // ck = cke delayed by delta (ring), or inverted (host clock).
  wire d0, d1, d1s, d2, d2s, n;
  rz_line #(0, 4) u_d0 (.a(cke_raw), .x(d0));
  rz_line #(0, 1) u_d1 (.a(d0), .x(d1s));
  rz_mux  u_m1 (.a0(d0), .a1(d1s), .s(delta[0]), .x(d1));
  rz_line #(0, 2) u_d2 (.a(d1), .x(d2s));
  rz_mux  u_m2 (.a0(d1), .a1(d2s), .s(delta[1]), .x(d2));
  rz_nand u_inv (.a(cke_raw), .b(1'b1), .y(n));
  rz_mux  u_ck (.a0(d2), .a1(n), .s(ext), .x(ck_raw));
  rz_buf u_ckb (.a(ck_raw), .x(ck));
endmodule
