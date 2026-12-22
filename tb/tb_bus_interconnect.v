`timescale 1ns/1ps
`default_nettype none

module tb_bus_interconnect;

  reg clk;
  reg rst_n;

  initial clk = 1'b0;
  always #10 clk = ~clk; // 50 MHz (20 ns period)

  // CPU-side stimulus
  reg         instr_req;
  reg  [31:0] instr_addr;
  wire        instr_gnt;
  wire        instr_rvalid;
  wire [31:0] instr_rdata;
  wire        instr_err;

  reg         data_req;
  reg         data_we;
  reg  [3:0]  data_be;
  reg  [31:0] data_addr;
  reg  [31:0] data_wdata;
  wire        data_gnt;
  wire        data_rvalid;
  wire [31:0] data_rdata;
  wire        data_err;

  // Slave wires
  wire        rom_ia_req;
  wire [12:0] rom_ia_addr;
  wire [31:0] rom_ia_rdata;

  wire        rom_sel;
  wire [12:0] rom_addr;
  wire [31:0] rom_rdata;

  wire        ram_sel, ram_we;
  wire [3:0]  ram_be;
  wire [11:0] ram_addr;
  wire [31:0] ram_wdata, ram_rdata;

  wire        tmr_sel, tmr_we, i2c_sel, i2c_we, sens_sel, sens_we;
  wire        pid_sel, pid_we, pwm_sel, pwm_we, saf_sel, saf_we;
  wire [3:0]  tmr_be, i2c_be, sens_be, pid_be, pwm_be, saf_be;
  wire [11:0] tmr_addr, i2c_addr, sens_addr, pid_addr, pwm_addr, saf_addr;
  wire [31:0] tmr_wdata, i2c_wdata, sens_wdata, pid_wdata, pwm_wdata, saf_wdata;

  reg  [31:0] tmr_rdata, i2c_rdata, sens_rdata, pid_rdata, pwm_rdata, saf_rdata;
  reg  [31:0] tmr_scratch;

  wire any_data_sel = rom_sel | ram_sel | tmr_sel | i2c_sel |
                      sens_sel | pid_sel | pwm_sel | saf_sel;
  wire any_data_we  = ram_we | tmr_we | i2c_we | sens_we | pid_we | pwm_we | saf_we;

  bus_interconnect dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .instr_req_i    (instr_req),
    .instr_addr_i   (instr_addr),
    .instr_gnt_o    (instr_gnt),
    .instr_rvalid_o (instr_rvalid),
    .instr_rdata_o  (instr_rdata),
    .instr_err_o    (instr_err),
    .data_req_i     (data_req),
    .data_we_i      (data_we),
    .data_be_i      (data_be),
    .data_addr_i    (data_addr),
    .data_wdata_i   (data_wdata),
    .data_gnt_o     (data_gnt),
    .data_rvalid_o  (data_rvalid),
    .data_rdata_o   (data_rdata),
    .data_err_o     (data_err),
    .rom_ia_req_o   (rom_ia_req),
    .rom_ia_addr_o  (rom_ia_addr),
    .rom_ia_rdata_i (rom_ia_rdata),
    .rom_sel_o      (rom_sel),
    .rom_addr_o     (rom_addr),
    .rom_rdata_i    (rom_rdata),
    .ram_sel_o      (ram_sel),
    .ram_we_o       (ram_we),
    .ram_be_o       (ram_be),
    .ram_addr_o     (ram_addr),
    .ram_wdata_o    (ram_wdata),
    .ram_rdata_i    (ram_rdata),
    .tmr_sel_o      (tmr_sel),
    .tmr_we_o       (tmr_we),
    .tmr_be_o       (tmr_be),
    .tmr_addr_o     (tmr_addr),
    .tmr_wdata_o    (tmr_wdata),
    .tmr_rdata_i    (tmr_rdata),
    .i2c_sel_o      (i2c_sel),
    .i2c_we_o       (i2c_we),
    .i2c_be_o       (i2c_be),
    .i2c_addr_o     (i2c_addr),
    .i2c_wdata_o    (i2c_wdata),
    .i2c_rdata_i    (i2c_rdata),
    .sens_sel_o     (sens_sel),
    .sens_we_o      (sens_we),
    .sens_be_o      (sens_be),
    .sens_addr_o    (sens_addr),
    .sens_wdata_o   (sens_wdata),
    .sens_rdata_i   (sens_rdata),
    .pid_sel_o      (pid_sel),
    .pid_we_o       (pid_we),
    .pid_be_o       (pid_be),
    .pid_addr_o     (pid_addr),
    .pid_wdata_o    (pid_wdata),
    .pid_rdata_i    (pid_rdata),
    .pwm_sel_o      (pwm_sel),
    .pwm_we_o       (pwm_we),
    .pwm_be_o       (pwm_be),
    .pwm_addr_o     (pwm_addr),
    .pwm_wdata_o    (pwm_wdata),
    .pwm_rdata_i    (pwm_rdata),
    .saf_sel_o      (saf_sel),
    .saf_we_o       (saf_we),
    .saf_be_o       (saf_be),
    .saf_addr_o     (saf_addr),
    .saf_wdata_o    (saf_wdata),
    .saf_rdata_i    (saf_rdata)
  );

  rom_dp #(.ROM_WORDS(2048), .INIT_FILE("tb/tb_rom_init.hex")) u_rom (
    .clk        (clk),
    .ia_req_i   (rom_ia_req),
    .ia_addr_i  (rom_ia_addr),
    .ia_rdata_o (rom_ia_rdata),
    .s_sel_i    (rom_sel),
    .s_addr_i   (rom_addr),
    .s_rdata_o  (rom_rdata)
  );

  ram_sp #(.RAM_WORDS(1024)) u_ram (
    .clk       (clk),
    .s_sel_i   (ram_sel),
    .s_we_i    (ram_we),
    .s_be_i    (ram_be),
    .s_addr_i  (ram_addr),
    .s_wdata_i (ram_wdata),
    .s_rdata_o (ram_rdata)
  );

  // Registered 1-cycle stub peripheral banks (ID at 0x000; scratch at TMR 0x004)
  always @(posedge clk) begin
    if (!rst_n) begin
      tmr_rdata   <= 32'd0;
      i2c_rdata   <= 32'd0;
      sens_rdata  <= 32'd0;
      pid_rdata   <= 32'd0;
      pwm_rdata   <= 32'd0;
      saf_rdata   <= 32'd0;
      tmr_scratch <= 32'd0;
    end else begin
      if (tmr_sel) begin
        if (tmr_we && tmr_addr == 12'h004) tmr_scratch <= tmr_wdata;
        tmr_rdata <= (tmr_addr == 12'h000) ? 32'h5449_4D01 :
                     (tmr_addr == 12'h004) ? tmr_scratch : 32'd0;
      end
      if (i2c_sel)  i2c_rdata  <= (i2c_addr  == 12'h000) ? 32'h4932_4301 : 32'd0;
      if (sens_sel) sens_rdata <= (sens_addr == 12'h000) ? 32'h5345_4E01 : 32'd0;
      if (pid_sel)  pid_rdata  <= (pid_addr  == 12'h000) ? 32'h5049_4401 : 32'd0;
      if (pwm_sel)  pwm_rdata  <= (pwm_addr  == 12'h000) ? 32'h5057_4D01 : 32'd0;
      if (saf_sel)  saf_rdata  <= (saf_addr  == 12'h000) ? 32'h5341_4601 : 32'd0;
    end
  end

  integer errs = 0;

  task chk1(input got, input exp, input [255:0] name);
    if (got !== exp) begin
      errs = errs + 1;
      $display("FAIL %0s got=%b exp=%b at %0t", name, got, exp, $time);
    end
  endtask

  task chk32(input [31:0] got, input [31:0] exp, input [255:0] name);
    if (got !== exp) begin
      errs = errs + 1;
      $display("FAIL %0s got=0x%08h exp=0x%08h at %0t", name, got, exp, $time);
    end
  endtask

  initial begin
    $dumpfile("bus_interconnect_sim.vcd");
    $dumpvars(0, tb_bus_interconnect);

    instr_req = 1'b0; instr_addr = 32'd0;
    data_req  = 1'b0; data_we = 1'b0; data_be = 4'd0; data_addr = 32'd0; data_wdata = 32'd0;

    // 0. Reset gating check
    rst_n = 1'b0;
    @(negedge clk);
    instr_req = 1'b1; instr_addr = 32'h0000_0080;
    data_req  = 1'b1; data_we = 1'b1; data_be = 4'hF; data_addr = 32'h2000_0010; data_wdata = 32'hDEAD_BEEF;
    #1;
    chk1(instr_gnt, 1'b0, "rst_ignt");
    chk1(data_gnt, 1'b0, "rst_dgnt");
    chk1(any_data_sel, 1'b0, "rst_no_sel");
    chk1(rom_ia_req, 1'b0, "rst_no_ia");
    @(posedge clk); #1;
    chk1(instr_rvalid, 1'b0, "rst_irv");
    chk1(data_rvalid, 1'b0, "rst_drv");

    @(negedge clk);
    instr_req = 1'b0; data_req = 1'b0; data_we = 1'b0;
    rst_n = 1'b1;

    // 1. Byte-lane RAM store (write response returns rvalid=1, err=0)
    @(negedge clk);
    data_req = 1'b1; data_we = 1'b1; data_be = 4'b1111;
    data_addr = 32'h2000_0010; data_wdata = 32'h1122_3344;
    #1; chk1(data_gnt, 1'b1, "ram_wr_gnt"); chk1(ram_sel, 1'b1, "ram_wr_sel"); chk1(ram_we, 1'b1, "ram_wr_we");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "ram_wr_rv"); chk1(data_err, 1'b0, "ram_wr_err"); chk32(data_rdata, 32'd0, "ram_wr_rdata");

    @(negedge clk);
    data_req = 1'b1; data_we = 1'b1; data_be = 4'b0001;
    data_addr = 32'h2000_0010; data_wdata = 32'h0000_00AA;
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "ram_sb_rv"); chk1(data_err, 1'b0, "ram_sb_err");

    @(negedge clk);
    data_req = 1'b1; data_we = 1'b1; data_be = 4'b1100;
    data_addr = 32'h2000_0010; data_wdata = 32'hBBCC_0000;
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "ram_sh_rv"); chk1(data_err, 1'b0, "ram_sh_err");

    // 2. Back-to-back reads across 6 banks + RAM (zero idle cycles)
    @(negedge clk);
    data_req = 1'b1; data_we = 1'b0; data_be = 4'hF; data_addr = 32'h1000_0000; // TMR
    #1; chk1(tmr_sel, 1'b1, "b2b_tmr_sel");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "b2b_tmr_rv"); chk1(data_err, 1'b0, "b2b_tmr_err"); chk32(data_rdata, 32'h5449_4D01, "b2b_tmr_id");

    @(negedge clk);
    data_addr = 32'h1000_1000; // I2C while TMR response is still on bus
    #1; chk32(data_rdata, 32'h5449_4D01, "b2b_tmr_hold"); chk1(i2c_sel, 1'b1, "b2b_i2c_sel"); chk1(tmr_sel, 1'b0, "b2b_tmr_off");
    @(posedge clk); #1;
    chk32(data_rdata, 32'h4932_4301, "b2b_i2c_id");

    @(negedge clk);
    data_addr = 32'h1000_2000; // SENS
    #1; chk32(data_rdata, 32'h4932_4301, "b2b_i2c_hold"); chk1(sens_sel, 1'b1, "b2b_sens_sel");
    @(posedge clk); #1;
    chk32(data_rdata, 32'h5345_4E01, "b2b_sens_id");

    @(negedge clk);
    data_addr = 32'h1000_3000; // PID
    #1; chk32(data_rdata, 32'h5345_4E01, "b2b_sens_hold"); chk1(pid_sel, 1'b1, "b2b_pid_sel");
    @(posedge clk); #1;
    chk32(data_rdata, 32'h5049_4401, "b2b_pid_id");

    @(negedge clk);
    data_addr = 32'h1000_4000; // PWM
    #1; chk32(data_rdata, 32'h5049_4401, "b2b_pid_hold"); chk1(pwm_sel, 1'b1, "b2b_pwm_sel");
    @(posedge clk); #1;
    chk32(data_rdata, 32'h5057_4D01, "b2b_pwm_id");

    @(negedge clk);
    data_addr = 32'h1000_5000; // SAFE
    #1; chk32(data_rdata, 32'h5057_4D01, "b2b_pwm_hold"); chk1(saf_sel, 1'b1, "b2b_saf_sel");
    @(posedge clk); #1;
    chk32(data_rdata, 32'h5341_4601, "b2b_saf_id");

    @(negedge clk);
    data_addr = 32'h2000_0010; // RAM byte-lane result
    #1; chk32(data_rdata, 32'h5341_4601, "b2b_saf_hold"); chk1(ram_sel, 1'b1, "b2b_ram_sel");
    @(posedge clk); #1;
    chk32(data_rdata, 32'hBBCC_33AA, "b2b_ram_data");

    // 3. Peripheral bank write & readback (TMR scratch 0x004)
    @(negedge clk);
    data_req = 1'b1; data_we = 1'b1; data_addr = 32'h1000_0004; data_wdata = 32'hDEAD_C0DE;
    #1; chk1(tmr_sel, 1'b1, "tmr_wr_sel"); chk1(tmr_we, 1'b1, "tmr_wr_we");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "tmr_wr_rv"); chk1(data_err, 1'b0, "tmr_wr_err");

    @(negedge clk);
    data_req = 1'b1; data_we = 1'b0; data_addr = 32'h1000_0004;
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "tmr_rd_rv"); chk1(data_err, 1'b0, "tmr_rd_err"); chk32(data_rdata, 32'hDEAD_C0DE, "tmr_rd_val");

    // 4. Simultaneous instruction + data ROM read
    @(negedge clk);
    instr_req = 1'b1; instr_addr = 32'h0000_0080;
    data_req  = 1'b1; data_we = 1'b0; data_addr = 32'h0000_0014;
    #1;
    chk1(instr_gnt, 1'b1, "sim_ignt"); chk1(rom_ia_req, 1'b1, "sim_irom");
    chk1(data_gnt, 1'b1, "sim_dgnt");  chk1(rom_sel, 1'b1, "sim_drom");
    @(posedge clk); #1;
    chk1(instr_rvalid, 1'b1, "sim_irv"); chk1(instr_err, 1'b0, "sim_ierr"); chk32(instr_rdata, 32'hCAFE_F00D, "sim_irdata");
    chk1(data_rvalid, 1'b1, "sim_drv");  chk1(data_err, 1'b0, "sim_derr");  chk32(data_rdata, 32'h1234_5678, "sim_drdata");
    @(negedge clk); instr_req = 1'b0;

    // 5. ROM write error (must NOT select any slave, and ROM stays intact)
    @(negedge clk);
    data_req = 1'b1; data_we = 1'b1; data_addr = 32'h0000_0080; data_wdata = 32'hBAD0_BAD0;
    #1;
    chk1(data_gnt, 1'b1, "romwr_gnt");
    chk1(any_data_sel, 1'b0, "romwr_no_sel");
    chk1(any_data_we, 1'b0, "romwr_no_we");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "romwr_rv"); chk1(data_err, 1'b1, "romwr_err"); chk32(data_rdata, 32'd0, "romwr_rdata0");

    @(negedge clk);
    data_req = 1'b1; data_we = 1'b0; data_addr = 32'h0000_0080;
    @(posedge clk); #1;
    chk1(data_err, 1'b0, "rom_chk_err"); chk32(data_rdata, 32'hCAFE_F00D, "rom_unchanged");

    // 6. Unmapped data accesses (read past SAFE, write past RAM, far unmapped)
    @(negedge clk);
    data_req = 1'b1; data_we = 1'b0; data_addr = 32'h1000_6000;
    #1; chk1(data_gnt, 1'b1, "unmap1_gnt"); chk1(any_data_sel, 1'b0, "unmap1_no_sel");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "unmap1_rv"); chk1(data_err, 1'b1, "unmap1_err"); chk32(data_rdata, 32'd0, "unmap1_rdata0");

    @(negedge clk);
    data_req = 1'b1; data_we = 1'b1; data_addr = 32'h2000_1000; data_wdata = 32'hFFFF_FFFF;
    #1; chk1(data_gnt, 1'b1, "unmap2_gnt"); chk1(any_data_sel, 1'b0, "unmap2_no_sel"); chk1(any_data_we, 1'b0, "unmap2_no_we");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "unmap2_rv"); chk1(data_err, 1'b1, "unmap2_err");

    @(negedge clk);
    data_req = 1'b1; data_we = 1'b0; data_addr = 32'h0000_2000;
    #1; chk1(any_data_sel, 1'b0, "unmap3_no_sel");
    @(posedge clk); #1;
    chk1(data_rvalid, 1'b1, "unmap3_rv"); chk1(data_err, 1'b1, "unmap3_err");
    @(negedge clk); data_req = 1'b0; data_we = 1'b0;

    // 7. Out-of-ROM instruction fetch (0x0000_2000)
    @(negedge clk);
    instr_req = 1'b1; instr_addr = 32'h0000_2000;
    #1; chk1(instr_gnt, 1'b1, "oor_ignt"); chk1(rom_ia_req, 1'b0, "oor_no_rom");
    @(posedge clk); #1;
    chk1(instr_rvalid, 1'b1, "oor_irv"); chk1(instr_err, 1'b1, "oor_ierr"); chk32(instr_rdata, 32'd0, "oor_irdata0");
    @(negedge clk); instr_req = 1'b0;

    if (errs == 0) begin
      $display("TB_PASS tb_bus_interconnect (all 7 test groups passed at %0t)", $time);
      $finish;
    end else begin
      $display("TB_FAIL tb_bus_interconnect (%0d errors)", errs);
      $fatal(1, "tb_bus_interconnect failed");
    end
  end

  initial begin
    #20_000;
    $display("TB_TIMEOUT tb_bus_interconnect");
    $fatal(1, "tb_bus_interconnect timed out");
  end

endmodule
`default_nettype wire
