`timescale 1ns / 1ps

module tb_actuation_safety_int;

    // 50 MHz clock (20 ns period)
    reg clk = 1'b0;
    always #10 clk = ~clk;

    reg rst_n;

    // -------------------------------------------------------------------------
    // SAFE bank v1.1 slave bus (0x1000_5000)
    // -------------------------------------------------------------------------
    reg         safe_sel_i;
    reg         safe_we_i;
    reg  [3:0]  safe_be_i;
    reg  [11:0] safe_addr_i;
    reg  [31:0] safe_wdata_i;
    wire [31:0] safe_rdata_o;

    // -------------------------------------------------------------------------
    // ACTUATION bank v1.1 slave bus (0x1000_4000)
    // -------------------------------------------------------------------------
    reg         act_sel_i;
    reg         act_we_i;
    reg  [3:0]  act_be_i;
    reg  [11:0] act_addr_i;
    reg  [31:0] act_wdata_i;
    wire [31:0] act_rdata_o;

    // -------------------------------------------------------------------------
    // Safety inputs
    // -------------------------------------------------------------------------
    reg         control_tick_i;
    reg         imu_valid_i;
    reg         imu_err_i;
    reg         imu_init_done_i;
    reg         calib_done_i;
    reg         pipe_valid_i;
    reg  [31:0] angle_i;         // Q16.16 signed rad
    reg         pid_sat_i;
    reg         estop_n_i;       // active-low raw pin
    reg         arm_sw_i;

    // Interconnect: SAFE -> ACTUATION
    wire        pwm_enable_int;
    wire        irq_fault_o;
    wire [7:0]  dbg_o;

    // -------------------------------------------------------------------------
    // Actuation inputs & Dual BTS7960 outputs
    // -------------------------------------------------------------------------
    reg                cmd_valid_i;
    reg  signed [31:0] cmd_i;        // Q16.16 (+0.5 = 32'h0000_8000)
    reg                bench_en_i;
    reg  [1:0]         bench_sel_i;

    wire               l_rpwm_o, l_lpwm_o, l_r_en_o, l_l_en_o;
    wire               r_rpwm_o, r_lpwm_o, r_r_en_o, r_l_en_o;
    wire [15:0]        duty_l_o, duty_r_o;

    wire any_bts_high = l_rpwm_o | l_lpwm_o | l_r_en_o | l_l_en_o |
                        r_rpwm_o | r_lpwm_o | r_r_en_o | r_l_en_o;

    integer err_cnt = 0;
    integer cyc_cnt = 0;

    // -------------------------------------------------------------------------
    // Instantiate Safety Fault Monitor (Part 2 - Verified)
    // -------------------------------------------------------------------------
    safety_fault_monitor u_safe (
        .clk             (clk),
        .rst_n           (rst_n),
        .s_sel_i         (safe_sel_i),
        .s_we_i          (safe_we_i),
        .s_be_i          (safe_be_i),
        .s_addr_i        (safe_addr_i),
        .s_wdata_i       (safe_wdata_i),
        .s_rdata_o       (safe_rdata_o),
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
        .pwm_enable_o    (pwm_enable_int),
        .irq_fault_o     (irq_fault_o),
        .dbg_o           (dbg_o)
    );

    // -------------------------------------------------------------------------
    // Instantiate Actuation Subsystem (Part 1 - Matched Verbatim)
    // -------------------------------------------------------------------------
    actuation_subsystem u_act (
        .clk          (clk),
        .rst_n        (rst_n),
        .s_sel_i      (act_sel_i),
        .s_we_i       (act_we_i),
        .s_be_i       (act_be_i),
        .s_addr_i     (act_addr_i),
        .s_wdata_i    (act_wdata_i),
        .s_rdata_o    (act_rdata_o),
        .cmd_valid_i  (cmd_valid_i),
        .cmd_i        (cmd_i),
        .pwm_enable_i (pwm_enable_int),
        .bench_en_i   (bench_en_i),
        .bench_sel_i  (bench_sel_i),
        .l_rpwm_o     (l_rpwm_o),
        .l_lpwm_o     (l_lpwm_o),
        .l_r_en_o     (l_r_en_o),
        .l_l_en_o     (l_l_en_o),
        .r_rpwm_o     (r_rpwm_o),
        .r_lpwm_o     (r_lpwm_o),
        .r_r_en_o     (r_r_en_o),
        .r_l_en_o     (r_l_en_o),
        .duty_l_o     (duty_l_o),
        .duty_r_o     (duty_r_o)
    );

    // -------------------------------------------------------------------------
    // Helper Tasks
    // -------------------------------------------------------------------------
    task safe_write(input [11:0] addr, input [31:0] data);
        begin
            @(posedge clk);
            safe_sel_i   <= 1'b1;
            safe_we_i    <= 1'b1;
            safe_be_i    <= 4'hF;
            safe_addr_i  <= addr;
            safe_wdata_i <= data;
            @(posedge clk);
            safe_sel_i   <= 1'b0;
            safe_we_i    <= 1'b0;
            safe_be_i    <= 4'h0;
        end
    endtask

    task act_write(input [11:0] addr, input [31:0] data);
        begin
            @(posedge clk);
            act_sel_i   <= 1'b1;
            act_we_i    <= 1'b1;
            act_be_i    <= 4'hF;
            act_addr_i  <= addr;
            act_wdata_i <= data;
            @(posedge clk);
            act_sel_i   <= 1'b0;
            act_we_i    <= 1'b0;
            act_be_i    <= 4'h0;
        end
    endtask

    task pulse_cmd(input signed [31:0] cmd_val);
        begin
            @(posedge clk);
            cmd_i       <= cmd_val;
            cmd_valid_i <= 1'b1;
            @(posedge clk);
            cmd_valid_i <= 1'b0;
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

    task rearm_clean;
        begin
            angle_i   <= 32'd0;
            pid_sat_i <= 1'b0;
            estop_n_i <= 1'b1;
            arm_sw_i  <= 1'b0;
            repeat (3) @(posedge clk);
            safe_write(12'h004, 32'h0000_001C); // ARM=0, FAULT_CLR=1, TILT_EN=1, IRQ_EN=1
            repeat (2) @(posedge clk);
            safe_write(12'h004, 32'h0000_0015); // ARM=1, TILT_EN=1, IRQ_EN=1
            repeat (3) @(posedge clk);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main Part 3 Integration Test Sequence
    // -------------------------------------------------------------------------
    initial begin
        // Init
        rst_n           = 1'b0;
        safe_sel_i      = 1'b0;
        safe_we_i       = 1'b0;
        safe_be_i       = 4'h0;
        safe_addr_i     = 12'd0;
        safe_wdata_i    = 32'd0;

        act_sel_i       = 1'b0;
        act_we_i        = 1'b0;
        act_be_i        = 4'h0;
        act_addr_i      = 12'd0;
        act_wdata_i     = 32'd0;

        control_tick_i  = 1'b0;
        imu_valid_i     = 1'b0;
        imu_err_i       = 1'b0;
        imu_init_done_i = 1'b1;
        calib_done_i    = 1'b1;
        pipe_valid_i    = 1'b0;
        angle_i         = 32'd0;
        pid_sat_i       = 1'b0;
        estop_n_i       = 1'b1;
        arm_sw_i        = 1'b0;

        cmd_valid_i     = 1'b0;
        cmd_i           = 32'sd0;
        bench_en_i      = 1'b0;
        bench_sel_i     = 2'b00;

        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (5) @(posedge clk);

        // ---------------------------------------------------------------------
        // T1: Nominal path - Enable pwm_generator, ARM, and drive +0.5 forward
        // ---------------------------------------------------------------------
        act_write(12'h004, 32'h0000_0001);  // Enable pwm_generator (DEF_EN=0 at reset)
        safe_write(12'h004, 32'h0000_0015); // ARM=1, TILT_EN=1, IRQ_EN=1
        pulse_cmd(32'h0000_8000);           // +0.5 in Q16.16
        repeat (5) @(posedge clk);
        check_eq({31'd0, pwm_enable_int}, 32'd1, "T1 SAFE pwm_enable_o=1");
        check_eq({31'd0, l_r_en_o},       32'd1, "T1 LEFT  r_en_o=1");
        check_eq({31'd0, l_l_en_o},       32'd1, "T1 LEFT  l_en_o=1");
        check_eq({31'd0, r_r_en_o},       32'd1, "T1 RIGHT r_en_o=1");
        check_eq({31'd0, r_l_en_o},       32'd1, "T1 RIGHT l_en_o=1");

        // ---------------------------------------------------------------------
        // T2: E-stop latency - raw pin to ALL 8 BTS7960 pins == 0
        // ---------------------------------------------------------------------
        cyc_cnt = 0;
        @(posedge clk);
        estop_n_i <= 1'b0;
        while (any_bts_high !== 1'b0 && cyc_cnt < 20) begin
            @(posedge clk);
            cyc_cnt = cyc_cnt + 1;
        end
        $display("[INFO] T2 E-stop raw pin -> all 8 BTS7960 pins off latency = %0d clk cycles (%0d ns)", cyc_cnt, cyc_cnt * 20);
        check_eq({31'd0, pwm_enable_int}, 32'd0, "T2 pwm_enable_int=0");
        check_eq({31'd0, any_bts_high},   32'd0, "T2 all 8 BTS7960 pins=0");

        // ---------------------------------------------------------------------
        // T3: No auto-restart after releasing E-stop
        // ---------------------------------------------------------------------
        estop_n_i <= 1'b1;
        repeat (10) @(posedge clk);
        check_eq({31'd0, pwm_enable_int}, 32'd0, "T3 stays off after E-stop release");
        check_eq({31'd0, any_bts_high},   32'd0, "T3 BTS7960 stays off");

        rearm_clean();
        check_eq({31'd0, pwm_enable_int}, 32'd1, "T3b re-armed after FAULT_CLR + ARM toggle");

        // ---------------------------------------------------------------------
        // T4: Qualified TILT latency - 3 consecutive over-tilt samples
        // ---------------------------------------------------------------------
        pulse_pipe(32'sd45875, 1'b0); // sample 1
        pulse_pipe(32'sd45875, 1'b0); // sample 2
        cyc_cnt = 0;
        @(posedge clk);
        angle_i      <= 32'sd45875;   // sample 3
        pipe_valid_i <= 1'b1;
        @(posedge clk);
        pipe_valid_i <= 1'b0;
        cyc_cnt = 1;
        while (any_bts_high !== 1'b0 && cyc_cnt < 20) begin
            @(posedge clk);
            cyc_cnt = cyc_cnt + 1;
        end
        $display("[INFO] T4 3rd over-tilt sample -> all 8 BTS7960 pins off latency = %0d clk cycles (%0d ns)", cyc_cnt, cyc_cnt * 20);
        check_eq({31'd0, pwm_enable_int}, 32'd0, "T4 TILT cuts pwm_enable_int");
        check_eq({31'd0, any_bts_high},   32'd0, "T4 all 8 BTS7960 pins=0");

        // ---------------------------------------------------------------------
        // T5: Reversal dead-time / shoot-through check (both motors)
        // ---------------------------------------------------------------------
        rearm_clean();
        pulse_cmd(32'h0000_8000); // +0.5 forward
        repeat (50) @(posedge clk);
        pulse_cmd(-32'sd32768);   // -0.5 reverse
        repeat (300) begin
            @(posedge clk);
            if ((l_rpwm_o && l_lpwm_o) || (r_rpwm_o && r_lpwm_o)) begin
                $display("[FAIL] T5 Shoot-through detected at %0t", $time);
                err_cnt = err_cnt + 1;
            end
        end
        $display("[PASS] T5 Zero RPWM/LPWM overlap verified across reversal (both motors)");

        if (err_cnt == 0) begin
            $display("TB_PASS actuation_safety_int");
        end else begin
            $display("TB_FAIL actuation_safety_int (errors=%0d)", err_cnt);
        end
        $finish;
    end

endmodule

