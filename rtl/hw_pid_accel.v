`timescale 1ns / 1ps
`default_nettype none
module hw_pid_accel #(
  parameter        DEF_EN        = 0,
  parameter [31:0] DEF_KP        = 32'd0,
  parameter [31:0] DEF_KI        = 32'd0,
  parameter [31:0] DEF_KD        = 32'd0,
  parameter [31:0] DEF_SETPOINT  = 32'd0,
  parameter [31:0] DEF_OUT_LIMIT = 32'd16384,
  parameter        I_WIDE        = 1
) (
  input  wire        clk,
  input  wire        rst_n,
  input  wire        s_sel_i,
  input  wire        s_we_i,
  input  wire [3:0]  s_be_i,
  input  wire [11:0] s_addr_i,
  input  wire [31:0] s_wdata_i,
  output reg  [31:0] s_rdata_o,
  input  wire        err_valid_i,
  input  wire [31:0] err_i,
  input  wire [31:0] rate_i,
  input  wire        run_i,
  output reg  [31:0] pwm_cmd_o,
  output reg         pwm_cmd_valid_o,
  output reg         pid_sat_o,
  output wire [31:0] setpoint_o
);
  localparam [31:0] ID_WORD = 32'h5049_4401;
  localparam [2:0] S_IDLE = 3'd0, S_P = 3'd1, S_D = 3'd2,
                   S_I = 3'd3, S_SUM = 3'd4, S_OUT = 3'd5, S_STOP = 3'd6;
                   
                   
  reg        en_r, dsrc_r, sat_sticky_r;
  reg [31:0] kp_r, ki_r, kd_r, sp_r, ilim_r, olim_r;
  reg [31:0] p_tel, d_tel, u_tel;
  reg signed [48:0] acc;

  reg [2:0]         st;
  reg signed [31:0] e_q, r_q, e_prev;
  reg signed [31:0] p_r, d_r, i_try_r, u_r;
  reg signed [48:0] acc_try_r;
  reg               sat_r;

  assign setpoint_o = sp_r;
  
  function [31:0] sat32_65(input signed [64:0] x);
    begin
      if (x > 65'sd2147483647)       sat32_65 = 32'h7FFF_FFFF;
      else if (x < -65'sd2147483648) sat32_65 = 32'h8000_0000;
      else                           sat32_65 = x[31:0];
    end
  endfunction

  wire [31:0] ilim_eff = ilim_r[31] ? 32'd0 : ilim_r;
  wire [31:0] olim_eff = olim_r[31] ? 32'd0 :
                         (olim_r > 32'd65536) ? 32'd65536 : olim_r;
   
  wire signed [32:0] e_ext    = {e_q[31], e_q};
  wire signed [32:0] neg_r    = -{r_q[31], r_q};
  wire signed [32:0] e_diff   = {e_q[31], e_q} - {e_prev[31], e_prev};
  wire        [31:0] e_diff_s = (e_diff >  33'sd2147483647) ? 32'h7FFF_FFFF :
                                (e_diff < -33'sd2147483648) ? 32'h8000_0000 :
                                e_diff[31:0];
  reg  signed [31:0] mul_a;
  reg  signed [32:0] mul_b;
  always @* begin
    mul_a = 32'sd0; mul_b = 33'sd0;
    case (st)
      S_P: begin mul_a = kp_r; mul_b = e_ext; end
      S_D: begin mul_a = kd_r;
                 mul_b = dsrc_r ? neg_r : {e_diff_s[31], e_diff_s}; end
      S_I: begin mul_a = ki_r; mul_b = e_ext; end
      default: ;
    endcase
  end
  wire signed [64:0] prod   = mul_a * mul_b;
  wire signed [64:0] prod_s = prod >>> 16;
  wire        [31:0] mulq   = sat32_65(prod_s);
  
  wire signed [63:0] inc_w    = prod[63:0];
  wire signed [63:0] inc_n    = {{32{mulq[31]}}, mulq};
  wire signed [63:0] acc_sum  = {{15{acc[48]}}, acc} + (I_WIDE ? inc_w : inc_n);
  wire signed [63:0] lim_s    = I_WIDE ? {16'd0, 1'b0, ilim_eff[30:0], 16'd0}
                                       : {32'd0, ilim_eff};
  wire signed [63:0] acc_cl   = (acc_sum >  lim_s) ?  lim_s :
                                (acc_sum < -lim_s) ? -lim_s : acc_sum;
  wire signed [48:0] acc_cl49 = acc_cl[48:0];
  wire signed [48:0] i_sh     = I_WIDE ? (acc_cl49 >>> 16) : acc_cl49;
  
  wire signed [35:0] u_try   = {{4{p_r[31]}}, p_r} + {{4{i_try_r[31]}}, i_try_r} + {{4{d_r[31]}}, d_r};
  wire signed [35:0] olim_s  = {4'd0, olim_eff};
  wire               freeze  = ((u_try >  olim_s) && (e_q > 32'sd0)) || ((u_try < -olim_s) && (e_q < 32'sd0));
  wire signed [48:0] acc_new = freeze ? acc : acc_try_r;
  wire signed [48:0] i_new49 = I_WIDE ? (acc_new >>> 16) : acc_new;
  wire signed [31:0] i_new   = i_new49[31:0];
  wire signed [35:0] total   = {{4{p_r[31]}}, p_r} + {{4{i_new[31]}}, i_new} + {{4{d_r[31]}}, d_r};
  wire signed [35:0] u_cl    = (total > olim_s) ? olim_s : (total < -olim_s) ? -olim_s : total;
  wire signed [48:0] acc_view = I_WIDE ? (acc >>> 16) : acc;
  
  wire       wr   = s_sel_i && s_we_i;
  wire [9:0] widx = s_addr_i[11:2];

  always @(posedge clk) begin
    if (!rst_n) begin
      en_r <= (DEF_EN != 0); 
      dsrc_r <= 1'b1; 
      sat_sticky_r <= 1'b0;
      kp_r <= DEF_KP; 
      ki_r <= DEF_KI; 
      kd_r <= DEF_KD;
      sp_r <= DEF_SETPOINT; 
      ilim_r <= 32'd19661; 
      olim_r <= DEF_OUT_LIMIT;
      p_tel <= 32'd0; 
      d_tel <= 32'd0; 
      u_tel <= 32'd0; 
      acc <= 49'sd0;
      st <= S_IDLE; 
      e_q <= 32'sd0; 
      r_q <= 32'sd0; 
      e_prev <= 32'sd0;
      p_r <= 32'sd0; 
      d_r <= 32'sd0; 
      i_try_r <= 32'sd0; 
      u_r <= 32'sd0;
      acc_try_r <= 49'sd0; 
      sat_r <= 1'b0;
      pwm_cmd_o <= 32'd0; 
      pwm_cmd_valid_o <= 1'b0; 
      pid_sat_o <= 1'b0;
    end else begin
      pwm_cmd_valid_o <= 1'b0;
      if (wr) begin
        case (widx)
          10'd1: begin en_r <= s_wdata_i[0]; dsrc_r <= s_wdata_i[2];
                       if (s_wdata_i[1]) acc <= 49'sd0; end
          10'd2: kp_r   <= s_wdata_i;
          10'd3: ki_r   <= s_wdata_i;
          10'd4: kd_r   <= s_wdata_i;
          10'd5: sp_r   <= s_wdata_i;
          10'd6: ilim_r <= s_wdata_i;
          10'd7: olim_r <= s_wdata_i;
          10'd8: if (s_wdata_i[1]) sat_sticky_r <= 1'b0;
          default: ;
        endcase
      end
            case (st)
        S_IDLE: if (err_valid_i) begin
          e_q <= $signed(err_i);
          r_q <= $signed(rate_i);
          st  <= (run_i && en_r) ? S_P : S_STOP;
        end
        S_STOP: begin
          acc <= 49'sd0;  e_prev <= e_q;
          p_tel <= 32'd0; d_tel <= 32'd0; u_tel <= 32'd0;
          pwm_cmd_o <= 32'd0; pid_sat_o <= 1'b0;
          pwm_cmd_valid_o <= 1'b1;
          st <= S_IDLE;
        end
        S_P:   begin p_r <= mulq; st <= S_D; end
        S_D:   begin d_r <= mulq; st <= S_I; end
        S_I:   begin acc_try_r <= acc_cl49; i_try_r <= i_sh[31:0]; st <= S_SUM; end
        S_SUM: begin
          acc    <= acc_new;
          u_r    <= u_cl[31:0];
          sat_r  <= (total != u_cl);
          e_prev <= e_q;
          st     <= S_OUT;
        end
        S_OUT: begin
          pwm_cmd_o <= u_r; pid_sat_o <= sat_r; pwm_cmd_valid_o <= 1'b1;
          p_tel <= p_r; d_tel <= d_r; u_tel <= u_r;
          if (sat_r) sat_sticky_r <= 1'b1;
          st <= S_IDLE;
        end
        default: st <= S_IDLE;
      endcase
      if (wr && widx == 10'd1 && s_wdata_i[1]) acc <= 49'sd0;
    end
  end
  
  always @(posedge clk) begin
    if (!rst_n) s_rdata_o <= 32'd0;
    else if (s_sel_i && !s_we_i) begin
      case (widx)
        10'd0:  s_rdata_o <= ID_WORD;
        10'd1:  s_rdata_o <= {29'd0, dsrc_r, 1'b0, en_r};
        10'd2:  s_rdata_o <= kp_r;
        10'd3:  s_rdata_o <= ki_r;
        10'd4:  s_rdata_o <= kd_r;
        10'd5:  s_rdata_o <= sp_r;
        10'd6:  s_rdata_o <= ilim_r;
        10'd7:  s_rdata_o <= olim_r;
        10'd8:  s_rdata_o <= {29'd0, (en_r & run_i), sat_sticky_r, pid_sat_o};
        10'd9:  s_rdata_o <= p_tel;
        10'd10: s_rdata_o <= acc_view[31:0];
        10'd11: s_rdata_o <= d_tel;
        10'd12: s_rdata_o <= u_tel;
        default: s_rdata_o <= 32'd0;
      endcase
    end
  end
  
  wire unused_ok = &{1'b0, s_be_i, s_addr_i[1:0], acc_cl[63:49],
                     i_sh[48:32], i_new49[48:32], acc_view[48:32]};
endmodule
