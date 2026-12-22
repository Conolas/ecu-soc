`timescale 1ns / 1ps
`default_nettype none

module tb_cpu_bus;

  // Clock (50 MHz = 20 ns) & reset (starts high, falling edge after t=0)
  logic clk;
  logic rst_n;

  initial clk = 1'b0;
  always #10 clk = ~clk;

  initial begin
    rst_n = 1'b1;
    #1;
    rst_n = 1'b0;
    #100;
    @(posedge clk);
    rst_n = 1'b1;
  end

  // CPU <-> bus_interconnect wires
  wire        instr_req, instr_gnt, instr_rvalid, instr_err;
  wire [31:0] instr_addr, instr_rdata;

  wire        data_req, data_gnt, data_rvalid, data_we, data_err;
  wire [3:0]  data_be;
  wire [31:0] data_addr, data_wdata, data_rdata;

  logic       irq_timer;
  logic       irq_fault;
  wire        core_sleep, double_fault_seen;

  // bus_interconnect <-> ROM / RAM / 6 named stub banks
  wire        rom_ia_req, rom_sel;
  wire [12:0] rom_ia_addr, rom_addr;
  wire [31:0] rom_ia_rdata, rom_rdata;

  wire        ram_sel, ram_we;
  wire [3:0]  ram_be;
  wire [11:0] ram_addr;
  wire [31:0] ram_wdata, ram_rdata;

  wire        tmr_sel, tmr_we, i2c_sel, i2c_we, sens_sel, sens_we;
  wire        pid_sel, pid_we, pwm_sel, pwm_we, saf_sel, saf_we;
  wire [3:0]  tmr_be, i2c_be, sens_be, pid_be, pwm_be, saf_be;
  wire [11:0] tmr_addr, i2c_addr, sens_addr, pid_addr, pwm_addr, saf_addr;
  wire [31:0] tmr_wdata, i2c_wdata, sens_wdata, pid_wdata, pwm_wdata, saf_wdata;
  logic [31:0] tmr_rdata, i2c_rdata, sens_rdata, pid_rdata, pwm_rdata, saf_rdata;
  logic [31:0] tmr_scratch;

  // DUT 1: Ibex wrapper
  cpu_subsystem #(.BOOT_ADDR(32'h0000_0000)) u_cpu (
    .clk                 (clk),
    .rst_n               (rst_n),
    .instr_req_o         (instr_req),
    .instr_gnt_i         (instr_gnt),
    .instr_rvalid_i      (instr_rvalid),
    .instr_addr_o        (instr_addr),
    .instr_rdata_i       (instr_rdata),
    .instr_err_i         (instr_err),
    .data_req_o          (data_req),
    .data_gnt_i          (data_gnt),
    .data_rvalid_i       (data_rvalid),
    .data_we_o           (data_we),
    .data_be_o           (data_be),
    .data_addr_o         (data_addr),
    .data_wdata_o        (data_wdata),
    .data_rdata_i        (data_rdata),
    .data_err_i          (data_err),
    .irq_timer_i         (irq_timer),
    .irq_fault_i         (irq_fault),
    .core_sleep_o        (core_sleep),
    .double_fault_seen_o (double_fault_seen)
  );

  // DUT 2: Real bus_interconnect
  bus_interconnect u_bus (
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

  // Real dual-port ROM (8 KiB) & single-port byte-enabled RAM (4 KiB)
  rom_dp #(.ROM_WORDS(2048), .INIT_FILE("firmware.hex")) u_rom (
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

  // Named 1-cycle simulation peripheral banks (replace 1-by-1 in integration)
  // STUB_TMR_BANK (ID at 0x000, writable scratch at 0x004)
  // STUB_I2C_BANK / STUB_SENS_BANK / STUB_PID_BANK / STUB_PWM_BANK / STUB_SAFE_BANK
  always_ff @(posedge clk) begin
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

  // Track pending data write for 1-cycle-later rvalid/err verification
  logic        pend_we;
  logic [31:0] pend_addr, pend_wdata;
  logic        first_fetch_seen, first_fetch_ok;
  logic        tmr_wr_ok, ram_sig_seen, timer_irq_seen, fault_irq_seen;

  initial begin
    $dumpfile("cpu_bus_sim.vcd");
    $dumpvars(0, tb_cpu_bus);
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      irq_timer        <= 1'b0;
      irq_fault        <= 1'b0;
      pend_we          <= 1'b0;
      pend_addr        <= 32'd0;
      pend_wdata       <= 32'd0;
      first_fetch_seen <= 1'b0;
      first_fetch_ok   <= 1'b0;
      tmr_wr_ok        <= 1'b0;
      ram_sig_seen     <= 1'b0;
      timer_irq_seen   <= 1'b0;
      fault_irq_seen   <= 1'b0;
    end else begin
      // Instruction trace & first-fetch 0x80 assertion
      if (instr_req && instr_gnt) begin
        if (!first_fetch_seen) begin
          first_fetch_seen <= 1'b1;
          if (instr_addr == 32'h0000_0080) begin
            first_fetch_ok <= 1'b1;
            $display("[FIRST_FETCH] OK addr=0x%08x at %0t", instr_addr, $time);
          end else begin
            $display("[FIRST_FETCH] FAIL exp=0x00000080 got=0x%08x at %0t", instr_addr, $time);
            $fatal(1, "Unexpected first fetch address");
          end
        end
        $display("[IBUS] t=%0t addr=0x%08x", $time, instr_addr);

        // Clear stimulus-driven IRQs once Ibex vectors to slot 7 / slot 11
        if (instr_addr == 32'h0000_001C && irq_timer) begin
          irq_timer      <= 1'b0;
          timer_irq_seen <= 1'b1;
          $display("[STIM_IRQ] Timer vector 0x0000001c entered, clearing irq_timer_i at %0t", $time);
        end
        if (instr_addr == 32'h0000_002C && irq_fault) begin
          irq_fault      <= 1'b0;
          fault_irq_seen <= 1'b1;
          $display("[STIM_IRQ] Fault vector 0x0000002c entered, clearing irq_fault_i at %0t", $time);
        end
      end

      // Capture pending data write request
      pend_we <= data_req && data_gnt && data_we;
      if (data_req && data_gnt) begin
        pend_addr  <= data_addr;
        pend_wdata <= data_wdata;
        $display("[DBUS] t=%0t %s addr=0x%08x be=%b wdata=0x%08x",
                 $time, data_we ? "WR" : "RD", data_addr, data_be, data_wdata);
      end

      // Check response on rvalid cycle
      if (data_rvalid) begin
        $display("[DRSP] t=%0t rdata=0x%08x err=%b", $time, data_rdata, data_err);

        if (pend_we) begin
          if (pend_addr == 32'h1000_0004 && pend_wdata == 32'hDEAD_C0DE && !data_err) begin
            tmr_wr_ok <= 1'b1;
            $display("[BANK_WR] OK STUB_TMR_BANK[0x004]=0x%08x at %0t", pend_wdata, $time);
          end else if (pend_addr == 32'h2000_0008 && pend_wdata == 32'hC0DE_2026 && !data_err) begin
            ram_sig_seen <= 1'b1;
            $display("[RAM_SIG] OK fresh signature 0x%08x at %0t", pend_wdata, $time);
          end else if (pend_addr == 32'h2000_0FFC) begin
            if (pend_wdata == 32'h0000_0001 && !data_err) begin
              irq_timer <= 1'b1;
              $display("[STIM_IRQ] Driving irq_timer_i=1 (stimulus-driven) at %0t", $time);
            end else if (pend_wdata == 32'h0000_0002 && !data_err) begin
              irq_fault <= 1'b1;
              $display("[STIM_IRQ] Driving irq_fault_i=1 (stimulus-driven) at %0t", $time);
            end else if (pend_wdata == 32'h0000_600D && !data_err) begin
              if (first_fetch_ok && tmr_wr_ok && ram_sig_seen && timer_irq_seen && fault_irq_seen) begin
                $display("TB_PASS tb_cpu_bus (real bus_interconnect+rom_dp+ram_sp, mailbox=0x%08x at %0t)", pend_wdata, $time);
                $finish;
              end else begin
                $display("TB_FAIL tb_cpu_bus missing checks: ff=%b tmr_wr=%b sig=%b tirq=%b firq=%b",
                         first_fetch_ok, tmr_wr_ok, ram_sig_seen, timer_irq_seen, fault_irq_seen);
                $fatal(1, "Mailbox PASS received before required checks completed");
              end
            end else if (pend_wdata == 32'h0000_BAD0) begin
              $display("TB_FAIL tb_cpu_bus (mailbox=0x%08x at %0t)", pend_wdata, $time);
              $fatal(1, "Firmware reported FAIL (0xBAD0)");
            end
          end
        end
      end
    end
  end

  // Watchdog timeout: 200 us
  initial begin
    #200_000;
    $display("TB_TIMEOUT tb_cpu_bus (no verified mailbox PASS after 200us)");
    $fatal(1, "Simulation timed out waiting for verified mailbox PASS");
  end

endmodule
`default_nettype wire
