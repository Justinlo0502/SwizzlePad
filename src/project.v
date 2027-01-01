/*
 * Self-tuning processor for Tiny Tapeout: host interface, program store, speed tuner
 * SPDX-License-Identifier: Apache-2.0
 */
`default_nettype none

module tt_um_razorcpu (
    input  wire [7:0] ui_in,    // data for a command, or the page to read
    output wire [7:0] uo_out,   // selected page
    input  wire [7:0] uio_in,   // [2:0] command
    output wire [7:0] uio_out,  // [4] core clock / 64, [5] error seen, [6] running, [7] done
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
  // Commands, taken on a rising clk edge. Hold ui_in for the whole cycle.
  localparam C_PROG = 3'd1, C_MODE = 3'd2, C_CODE = 3'd3, C_LIMIT = 3'd4,
             C_START = 3'd5, C_STOP = 3'd6, C_REWIND = 3'd7;
  wire [2:0] cmd = uio_in[2:0];

  // ---- program: 16 latched bytes, written in order while the core is stopped
  wire       pclk;
  reg  [3:0] wptr;
  rz_icg u_pg (.clk(clk), .en(cmd == C_PROG), .gclk(pclk));
  wire rew_n = rst_n & ~rewind;
  reg  rewind;
  always @(posedge clk or negedge rst_n)
    if (!rst_n) rewind <= 1'b0;
    else        rewind <= cmd == C_REWIND;
  always @(negedge pclk or negedge rew_n)
    if (!rew_n) wptr <= 4'd0;
    else        wptr <= wptr + 4'd1;
  wire [7:0] prog [0:15];
  genvar i;
  generate for (i = 0; i < 16; i = i + 1) begin : p
    wire g = pclk & (wptr == i);
    genvar k;
    for (k = 0; k < 8; k = k + 1) begin : b
      rz_latch u (.d(ui_in[k]), .g(g), .rst_n(rst_n), .q(prog[i][k]));
    end
  end endgenerate
  wire [3:0] pc;
  wire [7:0] instr = prog[pc];

  // ---- settings
  reg [5:0] mode;              // {delta[1:0], auto, inject, spec, ext}
  reg [4:0] code, limit;       // current speed, and the fastest the tuner may choose
  wire ext = mode[0], auto_on = mode[3];

  // ---- run control and tuner, on the host clock
  localparam S_STOP = 2'd0, S_SPIN = 2'd1, S_RUN = 2'd2, S_DRAIN = 2'd3;
  reg [1:0] st;
  reg [7:0] tmr;
  reg       active, clr_win;
  wire      win_err, done;
  always @(posedge clk or negedge rst_n)
    if (!rst_n) begin
      st <= S_STOP; tmr <= 0; active <= 0; clr_win <= 1;
      mode <= 6'b000001; code <= 5'd31; limit <= 5'd0;
    end else begin
      clr_win <= 1'b0;
      tmr <= tmr + 8'd1;
      case (st)
        S_STOP: begin
          tmr <= 0;
          if (cmd == C_MODE)  mode  <= ui_in[5:0];
          if (cmd == C_LIMIT) limit <= ui_in[4:0];
          if (cmd == C_CODE)  code  <= ui_in[4:0];
          if (cmd == C_START) begin active <= 1; clr_win <= 1; st <= S_SPIN; end
          if (cmd == C_MODE || cmd == C_REWIND) active <= 0;   // restart from address 0 next time
        end
        // let the ring settle at the new code before opening the clock gate
        S_SPIN: if (tmr[2:0] == 3'd7) begin st <= S_RUN; tmr <= 0; end
        S_RUN:
          if (cmd == C_STOP) begin active <= 1; st <= S_DRAIN; tmr <= 8'd128; end
          else if (auto_on && &tmr) begin st <= S_DRAIN; tmr <= 0; end
        // clock gate closing; win_err is steady by the time it is read
        S_DRAIN: if (tmr[3:0] == 4'd15) begin
          tmr <= 0;
          st  <= tmr[7] ? S_STOP : S_SPIN;
          if (!tmr[7]) begin
            clr_win <= 1'b1;
            if (win_err)            code <= (&code) ? code : code + 5'd1;
            else if (code != limit) code <= code - 5'd1;
          end
        end
      endcase
    end

  wire cke, ck;
  clkgen u_clk (.clk(clk), .rst_n(rst_n), .ext(ext),
      .ring_on(~ext & (st == S_SPIN | st == S_RUN | (st == S_DRAIN & ~tmr[3]))),
      .go(st == S_RUN), .code(code), .delta(mode[5:4]), .cke(cke), .ck(ck));

  wire [7:0]  errs;
  wire [5:0]  div;
  wire [31:0] regs;
  core u_core (.cke(cke), .ck(ck), .rst_n(rst_n), .run_n(active), .spec(mode[1]),
      .inject(mode[2]), .clr_win(clr_win), .pc_o(pc), .instr(instr),
      .done(done), .win_err(win_err), .errs(errs), .div(div), .regs(regs));

  // ---- readback: stop the core first
  reg [7:0] page;
  always @* case (ui_in[2:0])
    3'd0: page = regs[7:0];
    3'd1: page = regs[15:8];
    3'd2: page = regs[23:16];
    3'd3: page = regs[31:24];
    3'd4: page = errs;
    default: page = {3'b000, code};
  endcase
  assign uo_out  = page;
  assign uio_out = {done, st != S_STOP, win_err, div[5], 4'b0000};
  assign uio_oe  = 8'hF0;
  wire _unused = &{ena, uio_in[7:3], ui_in[7:6], 1'b0};
endmodule
