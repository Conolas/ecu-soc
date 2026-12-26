`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 26.12.2026 17:20:12
// Design Name: 
// Module Name: bts7960_motor_if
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
module bts7960_motor_if (
    input  wire        clk,           // 50 MHz system clock
    input  wire        rst_n,         // Synchronous active-low reset

    // Inputs from pwm_generator
    input  wire        global_en_i,   // pwm_enable_i && CTRL.EN
    input  wire        pwm_i,         // Raw PWM pulse from pwm_generator
    input  wire        dir_i,         // 1 = Forward (+), 0 = Reverse (-)
    input  wire        zero_i,        // 1 = Duty is 0 (stop)
    input  wire        dir_inv_i,     // Wiring polarity swap bit
    input  wire [15:0] deadtime_i,    // Dead-time in clk cycles (default 250 = 5 us)

    // Feedback to pwm_generator STATUS register
    output wire        in_deadtime_o, // 1 while dead-time pause is active

    // Physical Pins to BTS7960 H-Bridge Driver
    output wire        rpwm_o,        // Forward PWM pulses
    output wire        lpwm_o,        // Reverse PWM pulses
    output wire        r_en_o,        // Right half-bridge enable
    output wire        l_en_o         // Left half-bridge enable
);

    localparam [1:0] ST_DEAD    = 2'b00,
                     ST_RUN_FWD = 2'b01,
                     ST_RUN_REV = 2'b10;

    reg [1:0]  state;
    reg [15:0] dt_cnt;

    wire req_dir = dir_i ^ dir_inv_i;

    // Synchronous active-low reset per v1.1 contract
    always @(posedge clk) begin
        if (!rst_n) begin
            state  <= ST_DEAD;
            dt_cnt <= 16'd0;
        end else if (!global_en_i) begin
            state  <= ST_DEAD;
            dt_cnt <= deadtime_i;
        end else begin
            case (state)
                ST_DEAD: begin
                    if (dt_cnt > 16'd0) begin
                        dt_cnt <= dt_cnt - 16'd1;
                    end else if (!zero_i) begin
                        state <= req_dir ? ST_RUN_FWD : ST_RUN_REV;
                    end
                end

                ST_RUN_FWD: begin
                    if (!zero_i && !req_dir) begin
                        state  <= ST_DEAD;
                        dt_cnt <= (deadtime_i > 16'd0) ? (deadtime_i - 16'd1) : 16'd0;
                    end
                end

                ST_RUN_REV: begin
                    if (!zero_i && req_dir) begin
                        state  <= ST_DEAD;
                        dt_cnt <= (deadtime_i > 16'd0) ? (deadtime_i - 16'd1) : 16'd0;
                    end
                end

                default: begin
                    state  <= ST_DEAD;
                    dt_cnt <= deadtime_i;
                end
            endcase
        end
    end

    assign in_deadtime_o = (state == ST_DEAD) && (dt_cnt > 16'd0);

    // Hardware shoot-through interlock
    wire fwd_ok = global_en_i && (state == ST_RUN_FWD) &&  req_dir && !zero_i;
    wire rev_ok = global_en_i && (state == ST_RUN_REV) && !req_dir && !zero_i;

    assign rpwm_o = fwd_ok ? pwm_i : 1'b0;
    assign lpwm_o = rev_ok ? pwm_i : 1'b0;

    assign r_en_o = global_en_i;
    assign l_en_o = global_en_i;

endmodule
