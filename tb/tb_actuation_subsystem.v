`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 26.12.2026 17:22:17
// Design Name: 
// Module Name: tb_actuation_subsystem
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////

module tb_actuation_subsystem;

    // 50 MHz System Clock (20 ns period)
    reg clk = 1'b0;
    always #10 clk = ~clk;

    reg                rst_n;
    reg                s_sel_i;
    reg                s_we_i;
    reg  [3:0]         s_be_i;
    reg  [11:0]        s_addr_i;
    reg  [31:0]        s_wdata_i;
    wire [31:0]        s_rdata_o;

    reg                cmd_valid_i;
    reg  signed [31:0] cmd_i;
    reg                pwm_enable_i;
    reg                bench_en_i;
    reg  [1:0]         bench_sel_i;

    wire               l_rpwm_o, l_lpwm_o, l_r_en_o, l_l_en_o;
    wire               r_rpwm_o, r_lpwm_o, r_r_en_o, r_l_en_o;
    wire [15:0]        duty_l_o, duty_r_o;

    integer err_cnt = 0;
    reg [31:0] rdata;

    actuation_subsystem #(
        .DEF_EN       (1'b0),
        .PERIOD_DEF   (16'd2500),
        .DEADTIME_DEF (16'd250)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .s_sel_i      (s_sel_i),
        .s_we_i       (s_we_i),
        .s_be_i       (s_be_i),
        .s_addr_i     (s_addr_i),
        .s_wdata_i    (s_wdata_i),
        .s_rdata_o    (s_rdata_o),
        .cmd_valid_i  (cmd_valid_i),
        .cmd_i        (cmd_i),
        .pwm_enable_i (pwm_enable_i),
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

    // Continuous shoot-through assertion
    always @(posedge clk) begin
        if (l_rpwm_o && l_lpwm_o) begin
            $display("[FAIL] Shoot-through on LEFT at %0t", $time);
            err_cnt = err_cnt + 1;
        end
        if (r_rpwm_o && r_lpwm_o) begin
            $display("[FAIL] Shoot-through on RIGHT at %0t", $time);
            err_cnt = err_cnt + 1;
        end
    end

    task mmio_write(input [11:0] addr, input [31:0] data, input [3:0] be);
        begin
            @(posedge clk);
            s_sel_i   <= 1'b1;
            s_we_i    <= 1'b1;
            s_be_i    <= be;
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
            data = s_rdata_o;
            s_sel_i <= 1'b0;
            s_be_i  <= 4'h0;
        end
    endtask

    task check_eq(input [31:0] got, input [31:0] exp, input [255:0] label);
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s: got 0x%08X, exp 0x%08X", label, got, exp);
                err_cnt = err_cnt + 1;
            end else begin
                $display("[PASS] %0s = 0x%08X", label, got);
            end
        end
    endtask

    task send_pid_cmd(input signed [31:0] q16_cmd);
        begin
            @(posedge clk);
            cmd_i       <= q16_cmd;
            cmd_valid_i <= 1'b1;
            @(posedge clk);
            cmd_valid_i <= 1'b0;
        end
    endtask

    initial begin
        rst_n        = 1'b0;
        s_sel_i      = 1'b0;
        s_we_i       = 1'b0;
        s_be_i       = 4'h0;
        s_addr_i     = 12'h000;
        s_wdata_i    = 32'd0;
        cmd_valid_i  = 1'b0;
        cmd_i        = 32'sd0;
        pwm_enable_i = 1'b0;
        bench_en_i   = 1'b0;
        bench_sel_i  = 2'b00;

        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 1. Check reset defaults & ID / Anti-aliasing
        mmio_read(12'h000, rdata); check_eq(rdata, 32'h5057_4D01, "ID (+0x00)");
        mmio_read(12'h004, rdata); check_eq(rdata, 32'h0000_0010, "CTRL reset (+0x04)");
        mmio_read(12'h008, rdata); check_eq(rdata, 32'd2500,        "PERIOD reset (+0x08)");
        mmio_read(12'h010, rdata); check_eq(rdata, 32'd250,         "DEADTIME reset (+0x10)");
        mmio_read(12'h040, rdata); check_eq(rdata, 32'h0000_0000, "No alias (+0x40)");

        // 2. Enable PWM (CTRL=0x11) and set MAX_DUTY=0xFFFF
        mmio_write(12'h004, 32'h0000_0011, 4'hF);
        mmio_write(12'h00C, 32'h0000_FFFF, 4'hF);
        pwm_enable_i = 1'b1;

        // 3. Forward +0.5 (+32768) -> duty = 1250
        send_pid_cmd(32'sd32768);
        repeat (2505) @(posedge clk);
        check_eq({16'd0, duty_l_o}, 32'd1250, "Duty L (+0.5)");
        check_eq({16'd0, duty_r_o}, 32'd1250, "Duty R (+0.5)");

        // 4. Reverse -0.5 (-32768) -> wait wrap + dead-time
        send_pid_cmd(-32'sd32768);
        repeat (2800) @(posedge clk);
        check_eq({16'd0, duty_l_o}, 32'd1250, "Duty L (-0.5)");
        if (!l_lpwm_o && !l_rpwm_o) begin
            // Allowed if momentarily in low half of cycle; verify enable stayed on
            check_eq({31'd0, l_l_en_o}, 32'd1, "Left L_EN active");
        end

        // 5. DIR_INV_L = 1 (CTRL = 0x15)
        mmio_write(12'h004, 32'h0000_0015, 4'hF);
        repeat (2800) @(posedge clk);

        // 6. Bench switch override (2-flop sync takes 2 clk)
        bench_en_i  = 1'b1;
        bench_sel_i = 2'b11; // +0.5
        repeat (5) @(posedge clk);
        send_pid_cmd(-32'sd65536); // Ignored while bench_en_i == 1
        repeat (2600) @(posedge clk);
        check_eq({16'd0, duty_l_o}, 32'd1250, "Bench override duty L");

        // 7. Emergency stop (pwm_enable_i = 0)
        pwm_enable_i = 1'b0;
        repeat (2) @(posedge clk);
        check_eq({28'd0, l_rpwm_o, l_lpwm_o, l_r_en_o, l_l_en_o}, 32'd0, "E-stop L pins off");
        check_eq({28'd0, r_rpwm_o, r_lpwm_o, r_r_en_o, r_l_en_o}, 32'd0, "E-stop R pins off");

        if (err_cnt == 0) begin
            $display("TB_PASS actuation_subsystem");
        end else begin
            $display("TB_FAIL actuation_subsystem (errors=%0d)", err_cnt);
            $fatal;
        end
        $finish;
    end

endmodule
