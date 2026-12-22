`timescale 1ns/1ps
`default_nettype none

module bus_interconnect (
  input  wire        clk,
  input  wire        rst_n,

  // Ibex instruction port
  input  wire        instr_req_i,
  input  wire [31:0] instr_addr_i,
  output wire        instr_gnt_o,
  output reg         instr_rvalid_o,
  output wire [31:0] instr_rdata_o,
  output reg         instr_err_o,

  // Ibex data port
  input  wire        data_req_i,
  input  wire        data_we_i,
  input  wire [3:0]  data_be_i,
  input  wire [31:0] data_addr_i,
  input  wire [31:0] data_wdata_i,
  output wire        data_gnt_o,
  output reg         data_rvalid_o,
  output reg  [31:0] data_rdata_o,
  output reg         data_err_o,

  // ROM instruction port (0x0000_0000 - 0x0000_1FFF, 8 KiB)
  output wire        rom_ia_req_o,
  output wire [12:0] rom_ia_addr_o,
  input  wire [31:0] rom_ia_rdata_i,

  // ROM data-side read port (read-only)
  output wire        rom_sel_o,
  output wire [12:0] rom_addr_o,
  input  wire [31:0] rom_rdata_i,

  // RAM port (0x2000_0000 - 0x2000_0FFF, 4 KiB)
  output wire        ram_sel_o,
  output wire        ram_we_o,
  output wire [3:0]  ram_be_o,
  output wire [11:0] ram_addr_o,
  output wire [31:0] ram_wdata_o,
  input  wire [31:0] ram_rdata_i,

  // Peripheral bank 0: TMR (0x1000_0000 - 0x1000_0FFF)
  output wire        tmr_sel_o,
  output wire        tmr_we_o,
  output wire [3:0]  tmr_be_o,
  output wire [11:0] tmr_addr_o,
  output wire [31:0] tmr_wdata_o,
  input  wire [31:0] tmr_rdata_i,

  // Peripheral bank 1: I2C (0x1000_1000 - 0x1000_1FFF)
  output wire        i2c_sel_o,
  output wire        i2c_we_o,
  output wire [3:0]  i2c_be_o,
  output wire [11:0] i2c_addr_o,
  output wire [31:0] i2c_wdata_o,
  input  wire [31:0] i2c_rdata_i,

  // Peripheral bank 2: SENS (0x1000_2000 - 0x1000_2FFF)
  output wire        sens_sel_o,
  output wire        sens_we_o,
  output wire [3:0]  sens_be_o,
  output wire [11:0] sens_addr_o,
  output wire [31:0] sens_wdata_o,
  input  wire [31:0] sens_rdata_i,

  // Peripheral bank 3: PID (0x1000_3000 - 0x1000_3FFF)
  output wire        pid_sel_o,
  output wire        pid_we_o,
  output wire [3:0]  pid_be_o,
  output wire [11:0] pid_addr_o,
  output wire [31:0] pid_wdata_o,
  input  wire [31:0] pid_rdata_i,

  // Peripheral bank 4: PWM (0x1000_4000 - 0x1000_4FFF)
  output wire        pwm_sel_o,
  output wire        pwm_we_o,
  output wire [3:0]  pwm_be_o,
  output wire [11:0] pwm_addr_o,
  output wire [31:0] pwm_wdata_o,
  input  wire [31:0] pwm_rdata_i,

  // Peripheral bank 5: SAFE (0x1000_5000 - 0x1000_5FFF)
  output wire        saf_sel_o,
  output wire        saf_we_o,
  output wire [3:0]  saf_be_o,
  output wire [11:0] saf_addr_o,
  output wire [31:0] saf_wdata_o,
  input  wire [31:0] saf_rdata_i
);

  localparam [3:0] TGT_NONE = 4'd0;
  localparam [3:0] TGT_ROM  = 4'd1;
  localparam [3:0] TGT_RAM  = 4'd2;
  localparam [3:0] TGT_TMR  = 4'd3;
  localparam [3:0] TGT_I2C  = 4'd4;
  localparam [3:0] TGT_SENS = 4'd5;
  localparam [3:0] TGT_PID  = 4'd6;
  localparam [3:0] TGT_PWM  = 4'd7;
  localparam [3:0] TGT_SAF  = 4'd8;

  // Instruction path: ROM 0x0000_0000 - 0x0000_1FFF
  wire i_acc    = rst_n & instr_req_i;
  wire i_is_rom = (instr_addr_i[31:13] == 19'd0);

  assign instr_gnt_o   = i_acc;
  assign rom_ia_req_o  = i_acc & i_is_rom;
  assign rom_ia_addr_o = instr_addr_i[12:0];

  reg instr_ok_q;
  assign instr_rdata_o = instr_ok_q ? rom_ia_rdata_i : 32'd0;

  always @(posedge clk) begin
    if (!rst_n) begin
      instr_rvalid_o <= 1'b0;
      instr_err_o    <= 1'b0;
      instr_ok_q     <= 1'b0;
    end else begin
      instr_rvalid_o <= i_acc;
      instr_err_o    <= i_acc & (~i_is_rom);
      instr_ok_q     <= i_acc & i_is_rom;
    end
  end

  // Data path address decode
  wire d_acc     = rst_n & data_req_i;
  wire d_is_rom  = (data_addr_i[31:13] == 19'd0);
  wire d_is_ram  = (data_addr_i[31:12] == 20'h20000);
  wire d_is_tmr  = (data_addr_i[31:12] == 20'h10000);
  wire d_is_i2c  = (data_addr_i[31:12] == 20'h10001);
  wire d_is_sens = (data_addr_i[31:12] == 20'h10002);
  wire d_is_pid  = (data_addr_i[31:12] == 20'h10003);
  wire d_is_pwm  = (data_addr_i[31:12] == 20'h10004);
  wire d_is_saf  = (data_addr_i[31:12] == 20'h10005);

  wire d_rom_wr_err = d_is_rom & data_we_i;
  wire d_hit_any    = d_is_rom | d_is_ram | d_is_tmr | d_is_i2c |
                      d_is_sens | d_is_pid | d_is_pwm | d_is_saf;
  wire d_err_cond   = d_rom_wr_err | (~d_hit_any);

  assign data_gnt_o = d_acc;

  // Slave select & write-enable routing (no target selected on error or reset)
  assign rom_sel_o   = d_acc & d_is_rom & (~data_we_i);
  assign rom_addr_o  = data_addr_i[12:0];

  assign ram_sel_o   = d_acc & d_is_ram;
  assign ram_we_o    = ram_sel_o & data_we_i;
  assign ram_be_o    = data_be_i;
  assign ram_addr_o  = data_addr_i[11:0];
  assign ram_wdata_o = data_wdata_i;

  assign tmr_sel_o   = d_acc & d_is_tmr;
  assign tmr_we_o    = tmr_sel_o & data_we_i;
  assign tmr_be_o    = data_be_i;
  assign tmr_addr_o  = data_addr_i[11:0];
  assign tmr_wdata_o = data_wdata_i;

  assign i2c_sel_o   = d_acc & d_is_i2c;
  assign i2c_we_o    = i2c_sel_o & data_we_i;
  assign i2c_be_o    = data_be_i;
  assign i2c_addr_o  = data_addr_i[11:0];
  assign i2c_wdata_o = data_wdata_i;

  assign sens_sel_o   = d_acc & d_is_sens;
  assign sens_we_o    = sens_sel_o & data_we_i;
  assign sens_be_o    = data_be_i;
  assign sens_addr_o  = data_addr_i[11:0];
  assign sens_wdata_o = data_wdata_i;

  assign pid_sel_o   = d_acc & d_is_pid;
  assign pid_we_o    = pid_sel_o & data_we_i;
  assign pid_be_o    = data_be_i;
  assign pid_addr_o  = data_addr_i[11:0];
  assign pid_wdata_o = data_wdata_i;

  assign pwm_sel_o   = d_acc & d_is_pwm;
  assign pwm_we_o    = pwm_sel_o & data_we_i;
  assign pwm_be_o    = data_be_i;
  assign pwm_addr_o  = data_addr_i[11:0];
  assign pwm_wdata_o = data_wdata_i;

  assign saf_sel_o   = d_acc & d_is_saf;
  assign saf_we_o    = saf_sel_o & data_we_i;
  assign saf_be_o    = data_be_i;
  assign saf_addr_o  = data_addr_i[11:0];
  assign saf_wdata_o = data_wdata_i;

  // Registered selected target for 1-cycle-later read data mux
  reg [3:0] data_tgt_q;

  always @(posedge clk) begin
    if (!rst_n) begin
      data_rvalid_o <= 1'b0;
      data_err_o    <= 1'b0;
      data_tgt_q    <= TGT_NONE;
    end else begin
      data_rvalid_o <= d_acc;
      data_err_o    <= d_acc & d_err_cond;

      if (!d_acc || data_we_i) begin
        data_tgt_q <= TGT_NONE;
      end else if (d_is_rom) begin
        data_tgt_q <= TGT_ROM;
      end else if (d_is_ram) begin
        data_tgt_q <= TGT_RAM;
      end else if (d_is_tmr) begin
        data_tgt_q <= TGT_TMR;
      end else if (d_is_i2c) begin
        data_tgt_q <= TGT_I2C;
      end else if (d_is_sens) begin
        data_tgt_q <= TGT_SENS;
      end else if (d_is_pid) begin
        data_tgt_q <= TGT_PID;
      end else if (d_is_pwm) begin
        data_tgt_q <= TGT_PWM;
      end else if (d_is_saf) begin
        data_tgt_q <= TGT_SAF;
      end else begin
        data_tgt_q <= TGT_NONE;
      end
    end
  end

  always @(*) begin
    case (data_tgt_q)
      TGT_ROM:  data_rdata_o = rom_rdata_i;
      TGT_RAM:  data_rdata_o = ram_rdata_i;
      TGT_TMR:  data_rdata_o = tmr_rdata_i;
      TGT_I2C:  data_rdata_o = i2c_rdata_i;
      TGT_SENS: data_rdata_o = sens_rdata_i;
      TGT_PID:  data_rdata_o = pid_rdata_i;
      TGT_PWM:  data_rdata_o = pwm_rdata_i;
      TGT_SAF:  data_rdata_o = saf_rdata_i;
      default:  data_rdata_o = 32'd0;
    endcase
  end

endmodule
`default_nettype wire
