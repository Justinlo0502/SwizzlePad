/*
 * Command decoder, pair address generator, bank steering and MAC.
 * SPDX-License-Identifier: Apache-2.0
 *
 * A run visits the 8 address pairs (a, a ^ mask) and accumulates
 *   sum over lanes of int4(M[a]) * int4(M[b]).
 * A pair takes one step when both bytes can be read together, else two.
 *
 * LANES: 2 multiplies both nibbles of each byte, 1 uses the low nibble only.
 * FLAT:  0 = two single-read banks. 1 = one array with two full read ports
 *        (area reference only, it never has a bank conflict).
 */
`default_nettype none

module swizzlepad_core #(
    parameter LANES = 2,
    parameter FLAT  = 0
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [3:0] cmd,
    input  wire [7:0] payload,
    output reg  [7:0] dout,
    output wire       ready,
    output wire       full,
    output reg        err
);
  localparam CMD_IDLE = 4'd0, CMD_RELOAD = 4'd1, CMD_WRITE = 4'd2,
             CMD_RUN = 4'd4, CMD_READ = 4'd5;

  // Image state
  reg       map_q;      // 0: bank = a[0], 1: bank = a[0] ^ a[1]
  reg       open_q;     // a load has been started since reset
  reg [4:0] idx;        // next byte to write, 16 = full
  assign full = open_q & idx[4];

  // Run state
  reg         busy, phase, serial_q;
  reg  [3:0]  mask;
  reg  [2:0]  pair;
  reg  [5:0]  passes_left;
  reg  [7:0]  hold;
  reg  [10:0] steps;
  reg signed [15:0] acc;
  assign ready = ~busy;

  // Command legality
  wire do_reload = ready && cmd == CMD_RELOAD && payload[7:1] == 0;
  wire do_write  = ready && cmd == CMD_WRITE && open_q && !idx[4];
  wire do_run    = ready && cmd == CMD_RUN && full;
  wire bad_cmd   = ready && cmd != CMD_IDLE && cmd != CMD_READ
                   && !do_reload && !do_write && !do_run;

  // Pair address generator: insert a 0 at the lowest set bit of mask
  reg [3:0] gen_a;
  always @(*) begin
    casez (mask)
      4'b??10: gen_a = {pair[2:1], 1'b0, pair[0]};
      4'b?100: gen_a = {pair[2], 1'b0, pair[1:0]};
      4'b1000: gen_a = {1'b0, pair};
      default: gen_a = {pair, 1'b0};
    endcase
  end
  wire [3:0] a = busy ? gen_a : payload[3:0];
  wire [3:0] b = a ^ mask;

  wire bank_a = a[0] ^ (map_q & a[1]);
  wire bank_b = b[0] ^ (map_q & b[1]);
  wire same_bank = (FLAT == 0) && (bank_a == bank_b);
  wire split = busy && (a != b) && (serial_q || same_bank);

  wire [7:0] qa, qb;
  wire [3:0] waddr = idx[3:0];
  generate
    if (FLAT == 0) begin : g_bank
      wire wbank = waddr[0] ^ (map_q & waddr[1]);
      // Split pairs read A, then B. Otherwise each bank serves its own operand.
      wire sel_b0 = split ? phase :  bank_a;
      wire sel_b1 = split ? phase : ~bank_a;
      wire [7:0] q0, q1;
      swizzlepad_bank bank0 (.clk(clk), .rst_n(rst_n), .we(do_write & ~wbank), .wrow(waddr[3:1]),
                             .wdata(payload), .rrow(sel_b0 ? b[3:1] : a[3:1]), .rdata(q0));
      swizzlepad_bank bank1 (.clk(clk), .rst_n(rst_n), .we(do_write &  wbank), .wrow(waddr[3:1]),
                             .wdata(payload), .rrow(sel_b1 ? b[3:1] : a[3:1]), .rdata(q1));
      assign qa = bank_a ? q1 : q0;
      assign qb = bank_b ? q1 : q0;
    end else begin : g_flat
      reg [7:0] mem [0:15];
      integer i;
      always @(posedge clk or negedge rst_n)
        if (!rst_n) for (i = 0; i < 16; i = i + 1) mem[i] <= 8'd0;
        else if (do_write) mem[waddr] <= payload;
      assign qa = mem[a];
      assign qb = mem[b];
    end
  endgenerate

  // Dot-product unit
  wire [7:0] op_a = split ? hold : qa;
  wire signed [7:0] p0 = $signed(op_a[3:0]) * $signed(qb[3:0]);
  wire signed [8:0] psum;
  generate
    if (LANES == 2) begin : g_l2
      wire signed [7:0] p1 = $signed(op_a[7:4]) * $signed(qb[7:4]);
      assign psum = p0 + p1;
    end else begin : g_l1
      assign psum = {p0[7], p0};
    end
  endgenerate

  wire pair_done = busy & (~split | phase);

  // Every flip-flop uses the asynchronous reset. IHP flip-flops always have a
  // reset pin, and leaving it unused costs a tie cell for each one.
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      map_q  <= 1'b0;
      open_q <= 1'b0;
      idx    <= 5'd0;
      busy   <= 1'b0;
      phase  <= 1'b0;
      err    <= 1'b0;
      mask   <= 4'd0;
      acc    <= 16'd0;
      steps  <= 11'd0;
      hold   <= 8'd0;
      pair   <= 3'd0;
      serial_q <= 1'b0;
      passes_left <= 6'd0;
    end else begin
      if (bad_cmd) err <= 1'b1;
      if (do_reload) begin
        map_q  <= payload[0];
        open_q <= 1'b1;
        idx    <= 5'd0;
        err    <= 1'b0;
      end
      if (do_write) idx <= idx + 5'd1;
      if (do_run) begin
        busy     <= 1'b1;
        phase    <= 1'b0;
        pair     <= 3'd0;
        mask     <= payload[3:0];
        serial_q <= payload[4];
        if (!payload[5]) begin
          acc   <= 16'd0;
          steps <= 11'd0;
        end
        case (payload[7:6])
          2'd0: passes_left <= 6'd0;
          2'd1: passes_left <= 6'd3;
          2'd2: passes_left <= 6'd15;
          default: passes_left <= 6'd63;
        endcase
      end
      if (busy) begin
        steps <= steps + 11'd1;
        phase <= split & ~phase;
        if (split & ~phase) hold <= qa;
        if (pair_done) begin
          acc  <= acc + {{7{psum[8]}}, psum};
          pair <= pair + 3'd1;
          if (pair == 3'd7) begin
            passes_left <= passes_left - 6'd1;
            if (passes_left == 6'd0) busy <= 1'b0;
          end
        end
      end
    end
  end

  // Read port: combinational, valid while CMD_READ and the page are held
  wire [7:0] status = {err, 1'b0, full, ready, 3'b000, map_q};
  always @(*) begin
    dout = status;
    if (cmd == CMD_READ) begin
      if (payload[4]) dout = ready ? qa : 8'd0;
      else case (payload[2:0])
        3'd1: dout = acc[7:0];
        3'd2: dout = acc[15:8];
        3'd3: dout = steps[7:0];
        3'd4: dout = {5'd0, steps[10:8]};
        3'd5: dout = 8'hD6;
        3'd6: dout = {3'd0, idx};
        default: dout = status;
      endcase
    end
  end
endmodule
