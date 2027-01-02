// Technology cells the clock generator depends on. Everything else is synthesised.
// SPDX-License-Identifier: Apache-2.0
`default_nettype none

// Behavioural models for simulation; real cells for layout. Delays are rough typical values.
`ifdef RTL_SIM
`timescale 1ns / 1ps
module rz_icg (input wire clk, input wire en, output wire gclk);
  reg q;
  always @* if (!clk) q = en;
  assign gclk = clk & q;
endmodule
module rz_dly (input wire a, output wire x);
  assign #0.18 x = a;
endmodule
module rz_dly3 (input wire a, output wire x);
  assign #0.50 x = a;
endmodule
module rz_latch (input wire d, input wire g, input wire rst_n, output reg q);
  always @* if (!rst_n) q = 1'b0; else if (g) q = d;
endmodule
module rz_nand (input wire a, input wire b, output wire y);
  assign #0.05 y = ~(a & b);
endmodule
module rz_buf (input wire a, output wire x);
  assign #0.10 x = a;
endmodule
module rz_and (input wire a, input wire b, output wire x);
  assign x = a & b;
endmodule
module rz_mux (input wire a0, input wire a1, input wire s, output wire x);
  assign #0.10 x = s ? a1 : a0;
endmodule
`else
module rz_icg (input wire clk, input wire en, output wire gclk);
  (* keep *) sg13cmos5l_lgcp_1 u (.CLK(clk), .GATE(en), .GCLK(gclk));
endmodule
module rz_dly (input wire a, output wire x);
  (* keep *) sg13cmos5l_dlygate4sd1_1 u (.A(a), .X(x));
endmodule
module rz_dly3 (input wire a, output wire x);
  (* keep *) sg13cmos5l_dlygate4sd3_1 u (.A(a), .X(x));
endmodule
module rz_latch (input wire d, input wire g, input wire rst_n, output wire q);
  sg13cmos5l_dlhrq_1 u (.D(d), .GATE(g), .RESET_B(rst_n), .Q(q));
endmodule
module rz_nand (input wire a, input wire b, output wire y);
  (* keep *) sg13cmos5l_nand2_1 u (.A(a), .B(b), .Y(y));
endmodule
module rz_buf (input wire a, output wire x);
  (* keep *) sg13cmos5l_buf_2 u (.A(a), .X(x));
endmodule
module rz_and (input wire a, input wire b, output wire x);
  (* keep *) sg13cmos5l_and2_1 u (.A(a), .B(b), .X(x));
endmodule
module rz_mux (input wire a0, input wire a1, input wire s, output wire x);
  (* keep *) sg13cmos5l_mux2_1 u (.A0(a0), .A1(a1), .S(s), .X(x));
endmodule
`endif

// N1 short and N3 long delay cells in a row (about 0.15 and 0.4 ns each)
module rz_line #(parameter N1 = 1, parameter N3 = 0) (input wire a, output wire x);
  wire [N1+N3:0] t;
  assign t[0] = a;
  genvar i;
  generate for (i = 0; i < N1 + N3; i = i + 1) begin : g
    if (i < N1) begin : s rz_dly  d (.a(t[i]), .x(t[i+1])); end
    else        begin : l rz_dly3 d (.a(t[i]), .x(t[i+1])); end
  end endgenerate
  assign x = t[N1+N3];
endmodule
