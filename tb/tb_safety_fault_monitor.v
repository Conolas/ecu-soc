`timescale 1ns / 1ps

module tb_safety_fault_monitor;

    // 50 MHz clock (20 ns period)
    reg clk = 1'b0;
    always #10 clk = ~clk;

    reg         rst_n;
    reg         s_sel_i;
    reg         s_we_i;
    reg  [3:0]  s_be_i;
    reg  [11:0] s_addr_i;
    reg  [31:0] s_wdata_i;
    wire [31:0] s_rdata_o;

    reg         control_tick_i;
    reg         imu_valid_i;
    reg         imu_err_i;
    reg         imu_init_done_i;
    reg         calib_done_i;
    reg         pipe_valid_i;
    reg  [31:0] angle_i;
    reg         pid_sat_i;
    reg         estop_n_i;
    reg         arm_sw_i;

    wire        pwm_enable_o;
    wire        irq_fault_o;
    wire [7:0]  dbg_o;

    // Fault masks
    localparam [7:0] M_TILT  = 8'h01,
                     M_SENS  = 8'h02,
                     M_I2C   = 8'h04,
                     M_SAT   = 8'h08,
                     M_WD    = 8'h10,
                     M_ESTOP = 8'h20;

    integer err_cnt = 0;
    integer i;
    reg [31:0] rdata;

    safety_fault_monitor dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .s_sel_i         (s_sel_i),
        .s_we_i          (s_we_i),
        .s_be_i          (s_be_i),
        .s_addr_i        (s_addr_i),
        .s_wdata_i       (s_wdata_i),
        .s_rdata_o       (s_rdata_o),
        .control_tick_i  (control_tick_i),
        .imu_valid_i     (imu_valid_i),
        .imu_err_i       (imu_err_i),
        .imu_init_done_i (imu_init_done_i),
        .calib_done_i    (calib_done_i),
        .pipe_valid_i    (pipe_valid_i),
        .angle_i         (angle_i),
        .pid_sat_i       (pid_sat_i),
        .estop_n_i       (estop_n_i),
        .arm_sw_i        (arm_sw_i),
        .pwm_enable_o    (pwm_enable_o),
        .irq_fault_o     (irq_fault_o),
        .dbg_o           (dbg_o)
    );

    // -------------------------------------------------------------------------
    // Helper Tasks
    // -------------------------------------------------------------------------
    task mmio_write(input [11:0] addr, input [31:0] data);
        begin
            @(posedge clk);
            s_sel_i   <= 1'b1;
            s_we_i    <= 1'b1;
            s_be_i    <= 4'hF;
            s_addr_i  <= addr;
            s_wdata_i <= data;
            @(posedge clk);
            s_sel_i   <= 1'b0;
            s_we_i    <= 1'b0;
            s_be_i    <= 4'h0;
        end
    endtask

    task mmio_read(input [11:0] addr, output [31:0] data);
        begin
            @(posedge clk);
            s_sel_i  <= 1'b1;
            s_we_i   <= 1'b0;
            s_be_i   <= 4'hF;
            s_addr_i <= addr;
            @(posedge clk);
            #1;
            data     = s_rdata_o;
            s_sel_i  <= 1'b0;
            s_be_i   <= 4'h0;
        end
    endtask

    task check_eq(input [31:0] got, input [31:0] exp, input [255:0] label);
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s: got 0x%08h, exp 0x%08h", label, got, exp);
                err_cnt = err_cnt + 1;
            end else begin
                $display("[PASS] %0s = 0x%08h", label, got);
            end
        end
    endtask

    task pulse_pipe(input [31:0] ang, input sat);
        begin
            @(posedge clk);
            angle_i      <= ang;
            pid_sat_i    <= sat;
            pipe_valid_i <= 1'b1;
            @(posedge clk);
            pipe_valid_i <= 1'b0;
        end
    endtask

    task pulse_tick;
        begin
            @(posedge clk);
            control_tick_i <= 1'b1;
            @(posedge clk);
            control_tick_i <= 1'b0;
        end
    endtask

    task rearm_clean(input wd_en);
        begin
            angle_i   <= 32'd0;
            pid_sat_i <= 1'b0;
            estop_n_i <= 1'b1;
            arm_sw_i  <= 1'b0;
            repeat (3) @(posedge clk);
            // Clear ARM=0 and pulse FAULT_CLR=1 (b3), keep TILT_EN=1 (b2), IRQ_EN=1 (b4)
            mmio_write(12'h004, wd_en ? 32'h0000_001E : 32'h0000_001C);
            repeat (2) @(posedge clk);
            // Raise ARM=1
            mmio_write(12'h004, wd_en ? 32'h0000_0017 : 32'h0000_0015);
            repeat (2) @(posedge clk);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main Test Sequence (14 Scenarios)
    // -------------------------------------------------------------------------
    initial begin
        // Init
        rst_n           = 1'b0;
        s_sel_i         = 1'b0;
        s_we_i          = 1'b0;
        s_be_i          = 4'h0;
        s_addr_i        = 12'd0;
        s_wdata_i       = 32'd0;
        control_tick_i  = 1'b0;
        imu_valid_i     = 1'b0;
        imu_err_i       = 1'b0;
        imu_init_done_i = 1'b1;
        calib_done_i    = 1'b0;
        pipe_valid_i    = 1'b0;
        angle_i         = 32'd0;
        pid_sat_i       = 1'b0;
        estop_n_i       = 1'b1;
        arm_sw_i        = 1'b0;

        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        repeat (2) @(posedge clk);

        // S1: Reset defaults & anti-aliasing check
        mmio_read(12'h000, rdata); check_eq(rdata, 32'h5341_4601, "S1 ID");
        mmio_read(12'h004, rdata); check_eq(rdata, 32'h0000_0004, "S1 CTRL reset=0x04");
        mmio_read(12'h01C, rdata); check_eq(rdata, 32'h0000_0000, "S1 FAULT_STATUS=0");
        mmio_read(12'h024, rdata); check_eq(rdata, 32'h0000_0000, "S1 STATE=DISARMED");
        mmio_read(12'h040, rdata); check_eq(rdata, 32'h0000_0000, "S1 No alias +0x40");
        check_eq({31'd0, pwm_enable_o}, 32'd0, "S1 pwm_enable_o=0");

        // S2: Refuse to arm while calib_done_i=0
        mmio_write(12'h004, 32'h0000_0015); // ARM=1, TILT_EN=1, IRQ_EN=1
        repeat (2) @(posedge clk);
        mmio_read(12'h024, rdata); check_eq(rdata, 32'h0000_0000, "S2 stays DISARMED");
        check_eq({31'd0, pwm_enable_o}, 32'd0, "S2 pwm_enable_o=0");

        // S3: Arm succeeds once calib_done_i=1
        calib_done_i <= 1'b1;
        repeat (2) @(posedge clk);
        mmio_read(12'h024, rdata); check_eq(rdata, 32'h0000_0001, "S3 ARMED");
        check_eq({31'd0, pwm_enable_o}, 32'd1, "S3 pwm_enable_o=1");

        // S5: 2 over-tilt samples + 1 clean sample must NOT trip
        pulse_pipe(32'sd45875, 1'b0); // 0.7 rad
        pulse_pipe(32'sd45875, 1'b0);
        pulse_pipe(32'sd0,     1'b0);
        mmio_read(12'h01C, rdata); check_eq(rdata, 32'h0000_0000, "S5 debounce no fault");

        // S4: 3 consecutive over-tilt samples trip TILT fault
        pulse_pipe(32'sd45875, 1'b0);
        pulse_pipe(32'sd45875, 1'b0);
        pulse_pipe(32'sd45875, 1'b0);
        repeat (2) @(posedge clk);
        check_eq({31'd0, pwm_enable_o}, 32'd0, "S4 pwm_enable_o=0");
        check_eq({31'd0, irq_fault_o},  32'd1, "S4 irq_fault_o=1");
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_TILT}, "S4 TILT sticky");

        // S11: FAULT_CLR while still tilted must keep sticky TILT flag
        mmio_write(12'h004, 32'h0000_001D); // ARM=1, TILT_EN=1, FAULT_CLR=1, IRQ_EN=1
        repeat (2) @(posedge clk);
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_TILT}, "S11 flag stays");

        // S12: Clear angle & FAULT_CLR, but without ARM toggle -> stays FAULT
        angle_i <= 32'd0;
        repeat (2) @(posedge clk);
        mmio_write(12'h004, 32'h0000_001D);
        repeat (2) @(posedge clk);
        mmio_read(12'h024, rdata); check_eq(rdata, 32'h0000_0002, "S12 stays FAULT without toggle");

        // S13: Toggle ARM 0->1 -> re-ARMs cleanly
        mmio_write(12'h004, 32'h0000_0014); // ARM=0
        repeat (2) @(posedge clk);
        mmio_write(12'h004, 32'h0000_0015); // ARM=1
        repeat (2) @(posedge clk);
        mmio_read(12'h024, rdata); check_eq(rdata, 32'h0000_0001, "S13 re-ARMED");

        // S6: SENSOR_TIMEOUT (8 ticks without imu_valid_i)
        for (i = 0; i < 8; i = i + 1) pulse_tick();
        repeat (2) @(posedge clk);
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_SENS}, "S6 SENSOR_TIMEOUT");
        rearm_clean(1'b0);

        // S7: I2C_ERR debounce (2 errs + valid resets, then 3 errs trip)
        repeat (2) begin
            @(posedge clk); imu_err_i <= 1'b1;
            @(posedge clk); imu_err_i <= 1'b0;
        end
        @(posedge clk); imu_valid_i <= 1'b1;
        @(posedge clk); imu_valid_i <= 1'b0;
        mmio_read(12'h01C, rdata); check_eq(rdata, 32'h0000_0000, "S7 reset on valid");
        repeat (3) begin
            @(posedge clk); imu_err_i <= 1'b1;
            @(posedge clk); imu_err_i <= 1'b0;
        end
        repeat (2) @(posedge clk);
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_I2C}, "S7 I2C_ERR");
        rearm_clean(1'b0);

        // S8: PID_SAT (256 consecutive saturated samples)
        for (i = 0; i < 256; i = i + 1) pulse_pipe(32'd0, 1'b1);
        repeat (2) @(posedge clk);
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_SAT}, "S8 PID_SAT");
        rearm_clean(1'b1); // enable WD_EN=1

        // S9: Watchdog (kicked stays ok, unkicked trips at 100 ticks)
        // Pulse imu_valid_i alongside ticks so SENSOR_TIMEOUT does not trip first
        for (i = 0; i < 50; i = i + 1) begin
            @(posedge clk); imu_valid_i <= 1'b1; control_tick_i <= 1'b1;
            @(posedge clk); imu_valid_i <= 1'b0; control_tick_i <= 1'b0;
        end
        mmio_write(12'h008, 32'h1234_5678); // WD_KICK
        for (i = 0; i < 60; i = i + 1) begin
            @(posedge clk); imu_valid_i <= 1'b1; control_tick_i <= 1'b1;
            @(posedge clk); imu_valid_i <= 1'b0; control_tick_i <= 1'b0;
        end
        mmio_read(12'h01C, rdata); check_eq(rdata, 32'h0000_0000, "S9 kicked no fault");
        for (i = 0; i < 50; i = i + 1) begin
            @(posedge clk); imu_valid_i <= 1'b1; control_tick_i <= 1'b1;
            @(posedge clk); imu_valid_i <= 1'b0; control_tick_i <= 1'b0;
        end
        repeat (2) @(posedge clk);
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_WD}, "S9 WATCHDOG");
        rearm_clean(1'b0);

        // S10: Raw E-stop (active-low) cuts pwm_enable_o & latches ESTOP
        estop_n_i <= 1'b0;
        repeat (4) @(posedge clk);
        check_eq({31'd0, pwm_enable_o}, 32'd0, "S10 pwm_enable_o=0");
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, M_ESTOP}, "S10 ESTOP latched");
        rearm_clean(1'b0);

        // S14: Two simultaneous faults (TILT + ESTOP)
        pulse_pipe(32'sd45875, 1'b0);
        pulse_pipe(32'sd45875, 1'b0);
        pulse_pipe(32'sd45875, 1'b0);
        estop_n_i <= 1'b0;
        repeat (4) @(posedge clk);
        mmio_read(12'h01C, rdata); check_eq(rdata, {24'd0, (M_ESTOP | M_TILT)}, "S14 two faults");

        if (err_cnt == 0) begin
            $display("TB_PASS safety_fault_monitor");
        end else begin
            $display("TB_FAIL safety_fault_monitor (errors=%0d)", err_cnt);
        end
        $finish;
    end

endmodule
