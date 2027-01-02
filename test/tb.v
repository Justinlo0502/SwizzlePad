`timescale 1ns / 1ps
`default_nettype none
module tb ();
  initial begin
    $dumpfile("tb.fst");
    $dumpvars(0, tb);
    #1;
  end
  reg clk, rst_n, ena;
  reg  [7:0] ui_in, uio_in;
  wire [7:0] uo_out, uio_out, uio_oe;
  tt_um_razorcpu user_project (
      .ui_in(ui_in), .uo_out(uo_out), .uio_in(uio_in), .uio_out(uio_out),
      .uio_oe(uio_oe), .ena(ena), .clk(clk), .rst_n(rst_n));
endmodule

`ifdef RTL_SIM
// Data-dependent ALU delay. Until the result settles the output is wrong on purpose.
module alu_delay (input wire [2:0] op, input wire [7:0] a, input wire [7:0] b,
                  input wire [7:0] y_f, output reg [7:0] y);
  real scale = 1.0;            // tests change this to model a slower or faster chip
  real d;
  reg  [7:0] val [0:15];
  reg  [3:0] n = 0, arrived = 0;
  integer i;
  always @(op, a, b, y_f) begin
    d = 0.6;                                             // register and decode
    case (op)
      3'd0, 3'd1: d = d + 1.8;
      3'd7:       d = d + 3.0 + 0.35 * $countones(a);   // high byte, up to 5.8 ns
      3'd4:       d = d + 2.0 + 0.35 * $countones(a) ;   // 2.0 to 4.8 ns
      default:    d = d + 0.5;
    endcase
    n = n + 1;
    val[n] = y_f;
    y = y_f ^ 8'h5a;
    arrived <= #(d * scale) n;
  end
  always @(arrived) if (arrived == n) y = val[n];
endmodule
`endif
