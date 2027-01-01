// Four-stage 8-bit processor that forwards an early, possibly wrong, ALU result
// and replays the instruction that used it when the late copy disagrees.
// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module core (
    input  wire        cke,      // early sampling edge
    input  wire        ck,       // everything else
    input  wire        rst_n,    // full reset
    input  wire        run_n,    // low clears the pipeline, keeps the registers
    input  wire        spec,     // 1: forward the early result, 0: wait one cycle
    input  wire        inject,   // flip a bit of some early samples, to test recovery
    input  wire        clr_win,  // clear the window error flag
    output wire [3:0]  pc_o,
    input  wire [7:0]  instr,
    output reg         done,
    output reg         win_err,
    output reg  [7:0]  errs,
    output reg  [5:0]  div,
    output wire [31:0] regs
);
  localparam ADD = 3'd0, SUB = 3'd1, AND = 3'd2, XOR = 3'd3,
             MUL = 3'd4, MOV = 3'd5, SHR = 3'd6, MLH = 3'd7;
  wire crst_n = rst_n & run_n;

  reg  [3:0] pc, id_pc, ex_pc;
  reg  [7:0] ir;
  reg        id_v, ex_v, wb_v;
  reg  [2:0] ex_op;
  reg        ex_we, ex_bnz, ex_spec, wb_we;
  reg  [1:0] ex_rd, wb_rd;
  reg  [7:0] a, b, early, late;
  reg        err;
  reg  [7:0] r [0:3];

  assign pc_o = pc;
  assign regs = {r[3], r[2], r[1], r[0]};

  // ---- decode: 0ooo ddss ALU, 10dd iiii LDI, 11ss tttt BNZ. MOV d,d is HALT.
  wire       is_ldi = ir[7:6] == 2'b10;
  wire       is_bnz = ir[7:6] == 2'b11;
  wire       is_alu = ~ir[7];
  wire       is_hlt = is_alu & (ir[6:4] == MOV) & (ir[3:2] == ir[1:0]);
  wire [1:0] sa = ir[7] ? ir[5:4] : ir[3:2];
  wire [1:0] sb = ir[1:0];
  wire       use_a = ~is_ldi;
  wire       use_b = is_alu;
  wire       ex_w = ex_v & ex_we;
  wire       wb_w = wb_v & wb_we;
  wire       ha = ex_w & (ex_rd == sa), hb = ex_w & (ex_rd == sb);
  wire       dep = (use_a & ha) | (use_b & hb);
  wire       stall = id_v & dep & ~spec;

  wire [7:0] ra = (wb_w & (wb_rd == sa)) ? late : r[sa];
  wire [7:0] rb = (wb_w & (wb_rd == sb)) ? late : r[sb];
  // The early result goes through the last mux, because it arrives last.
  wire [7:0] na = ha ? early : ra;
  wire [7:0] nb = ~use_b ? {4'b0, ir[3:0]} : hb ? early : rb;

  // ---- execute
  reg  [7:0]  y_f;
  wire [15:0] prod = a * b;
  always @* case (ex_op)
    ADD: y_f = a + b;
    SUB: y_f = a - b;
    AND: y_f = a & b;
    XOR: y_f = a ^ b;
    MUL: y_f = prod[7:0];
    MLH: y_f = prod[15:8];
    SHR: y_f = {1'b0, a[7:1]};
    default: y_f = b;
  endcase
  wire [7:0] y;
`ifdef RTL_SIM
  alu_delay u_delay (.op(ex_op), .a(a), .b(b), .y_f(y_f), .y(y));
`else
  assign y = y_f;
`endif

  wire taken  = ex_v & ex_bnz & (a != 8'd0);
  wire replay = err & ex_spec;   // ex_spec implies ex_v. This has only the cke-to-ck gap to settle.
  wire halt   = ex_v & ~ex_bnz & ~ex_we;
  // Everything that does not need replay is worked out first, and replay goes through the last gate.
  wire flush  = taken | halt | done;
  wire [3:0] pc_n = taken ? b[3:0] : stall ? pc : pc + 4'd1;
  // Fixed gates, so synthesis cannot fold replay back into the slow logic to save area.
  wire id_v_n, ex_v_n, ex_spec_n;
  rz_and u_kid (.a(~flush),                          .b(~replay), .x(id_v_n));
  rz_and u_kex (.a(id_v & ~flush & ~stall),          .b(~replay), .x(ex_v_n));
  rz_and u_ksp (.a(id_v & ~flush & dep & spec),      .b(~replay), .x(ex_spec_n));
  wire [3:0] pc_d;
  rz_mux u_pc [3:0] (.a0(ex_pc), .a1(pc_n), .s(~replay), .x(pc_d));   // one gate fewer than .s(replay)
  reg  err_q;   // the error counter can lag by a cycle, which keeps its load off err

  // ---- early sample and the check, both on cke
  always @(posedge cke or negedge crst_n)
    if (!crst_n) begin
      early <= 8'd0;
      err   <= 1'b0;
    end else begin
      early <= y ^ {7'd0, inject & div[1]};
      err   <= wb_w & (early != late);
    end

  always @(posedge ck or negedge crst_n)
    if (!crst_n) begin
      pc <= 0; id_pc <= 0; ex_pc <= 0; ir <= 0;
      id_v <= 0; ex_v <= 0; wb_v <= 0;
      ex_op <= 0; ex_we <= 0; ex_bnz <= 0; ex_spec <= 0; wb_we <= 0;
      ex_rd <= 0; wb_rd <= 0;
      done <= 0; errs <= 0; div <= 0; err_q <= 0;
    end else begin
      div <= div + 6'd1;
      err_q <= err;
      if (err_q & ~&errs) errs <= errs + 8'd1;
      if (halt & ~replay) done <= 1'b1;

      // fetch
      pc <= pc_d;
      if (!stall) begin ir <= instr; id_pc <= pc; end
      id_v <= id_v_n;   // a stalled instruction stays valid

      // decode -> execute
      ex_v    <= ex_v_n;
      ex_op   <= is_ldi ? MOV : ir[6:4];
      ex_we   <= is_ldi | (is_alu & ~is_hlt);
      ex_bnz  <= is_bnz;
      ex_rd   <= sa;
      ex_pc   <= id_pc;
      ex_spec <= ex_spec_n;

      // execute -> write back
      wb_v  <= ex_v & ~replay;
      wb_we <= ex_we;
      wb_rd <= ex_rd;
    end

  always @(posedge ck or negedge rst_n)
    if (!rst_n) begin
      a <= 0; b <= 0; late <= 0;
      r[0] <= 0; r[1] <= 0; r[2] <= 0; r[3] <= 0;
    end else begin
      a <= na;
      b <= nb;
      late <= y;
      if (wb_w) r[wb_rd] <= late;
    end

  wire win_rst_n = rst_n & ~clr_win;
  always @(posedge ck or negedge win_rst_n)
    if (!win_rst_n) win_err <= 1'b0;
    else if (err)   win_err <= 1'b1;
endmodule
