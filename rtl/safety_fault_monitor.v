`timescale 1ns / 1ps

module safety_fault_monitor #(
    parameter DEF_EN    = 0,
    parameter DEF_WD_EN = 0
) (
    input  wire        clk,
    input  wire        rst_n,

    // v1.1 Slave Bus (SAFE bank, base 0x1000_5000)
    input  wire        s_sel_i,
    input  wire        s_we_i,
    input  wire [3:0]  s_be_i,
    input  wire [11:0] s_addr_i,
    input  wire [31:0] s_wdata_i,
    output reg  [31:0] s_rdata_o,

    // Observation / Safety Inputs
    input  wire        control_tick_i,
    input  wire        imu_valid_i,
    input  wire        imu_err_i,
    input  wire        imu_init_done_i,
    input  wire        calib_done_i,
    input  wire        pipe_valid_i,
    input  wire [31:0] angle_i,         // Q16.16 signed rad, filtered
    input  wire        pid_sat_i,
    input  wire        estop_n_i,       // active-low, raw (2-FF synced inside)
    input  wire        arm_sw_i,        // raw (2-FF synced inside)

    // Outputs
    output reg         pwm_enable_o,    // 1 = motors allowed, default 0
    output wire        irq_fault_o,     // level while any sticky fault set & IRQ_EN
    output wire [7:0]  dbg_o
);

    // -------------------------------------------------------------------------
    // Constants & States
    // -------------------------------------------------------------------------
    localparam [31:0] ID_VAL = 32'h5341_4601;

    localparam [1:0] ST_DISARMED = 2'd0,
                     ST_ARMED    = 2'd1,
                     ST_FAULT    = 2'd2;

    // -------------------------------------------------------------------------
    // 2-Flop Synchronisers for Raw estop_n_i and arm_sw_i
    // -------------------------------------------------------------------------
    reg estop_n_ff1, estop_n_sync;
    reg arm_sw_ff1,  arm_sw_sync;

    always @(posedge clk) begin
        if (!rst_n) begin
            estop_n_ff1  <= 1'b1; // safe idle high for active-low pin
            estop_n_sync <= 1'b1;
            arm_sw_ff1   <= 1'b0;
            arm_sw_sync  <= 1'b0;
        end else begin
            estop_n_ff1  <= estop_n_i;
            estop_n_sync <= estop_n_ff1;
            arm_sw_ff1   <= arm_sw_i;
            arm_sw_sync  <= arm_sw_ff1;
        end
    end

    // -------------------------------------------------------------------------
    // Registers (Base 0x1000_5000)
    // -------------------------------------------------------------------------
    reg        ctrl_arm;
    reg        ctrl_wd_en;
    reg        ctrl_tilt_en;
    reg        ctrl_irq_en;

    reg [31:0] reg_tilt_limit;      // Q16.16, default 39322 (0.6 rad)
    reg [31:0] reg_sensor_timeout;  // control ticks, default 8
    reg [31:0] reg_sat_limit;       // consecutive saturated samples, default 256
    reg [31:0] reg_wd_timeout;      // ticks without kick, default 100
    reg [7:0]  reg_dbg_out;         // firmware LED bits [7:4]

    reg [7:0]  fault_status;        // sticky fault flags
    reg [1:0]  state;
    reg        arm_req_prev;        // for low->high edge detect on re-arm

    wire arm_req     = ctrl_arm | arm_sw_sync;
    wire arm_posedge = arm_req & ~arm_req_prev;

    // -------------------------------------------------------------------------
    // Fault Qualification Counters & Live Conditions
    // -------------------------------------------------------------------------
    wire signed [31:0] angle_s   = angle_i;
    wire [31:0]        angle_abs = angle_s[31] ? (~angle_s + 32'd1) : angle_s;
    wire               tilt_over = ctrl_tilt_en && (angle_abs > reg_tilt_limit);

    reg [1:0]  tilt_cnt;
    reg [1:0]  i2c_err_cnt;
    reg [31:0] sens_to_cnt;
    reg [31:0] sat_cnt;
    reg [31:0] wd_cnt;

    wire wr_wd_kick   = s_sel_i && s_we_i && (s_addr_i == 12'h008);
    wire wr_fault_clr = s_sel_i && s_we_i && (s_addr_i == 12'h004) && s_be_i[0] && s_wdata_i[3];

    // Live fault vector (bits [7:6] reserved = 0)
    // tilt_live stays high while TILT is sticky and |angle_i| > TILT_LIMIT
    // so FAULT_CLR refuses to clear it until the physical tilt is gone.
    wire estop_live = ~estop_n_sync;
    wire tilt_live  = (fault_status[0] && tilt_over) ||
                      ((state == ST_ARMED) && ((tilt_cnt >= 2'd3) || (pipe_valid_i && tilt_over && tilt_cnt >= 2'd2)));
    wire sens_live  = (state == ST_ARMED) && (sens_to_cnt >= reg_sensor_timeout);
    wire i2c_live   = (state == ST_ARMED) && ((i2c_err_cnt >= 2'd3) || (imu_err_i && !imu_valid_i && i2c_err_cnt >= 2'd2));
    wire sat_live   = (state == ST_ARMED) && ((sat_cnt >= reg_sat_limit) || (pipe_valid_i && pid_sat_i && sat_cnt >= (reg_sat_limit - 32'd1)));
    wire wd_live    = (state == ST_ARMED) && ctrl_wd_en && (wd_cnt >= reg_wd_timeout);

    wire [7:0] fault_live       = {2'b00, estop_live, wd_live, sat_live, i2c_live, sens_live, tilt_live};
    wire       any_fault_live   = |fault_live;
    wire       any_fault_sticky = |fault_status;

    // -------------------------------------------------------------------------
    // Main Sequential Logic: Registers, Fault Counters, FSM (Sync Reset)
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (!rst_n) begin
            ctrl_arm           <= (DEF_EN != 0) ? 1'b1 : 1'b0;
            ctrl_wd_en         <= (DEF_WD_EN != 0) ? 1'b1 : 1'b0;
            ctrl_tilt_en       <= 1'b1; // CTRL reset = 0x04 when DEF_EN=DEF_WD_EN=0
            ctrl_irq_en        <= 1'b0;

            reg_tilt_limit     <= 32'd39322;
            reg_sensor_timeout <= 32'd8;
            reg_sat_limit      <= 32'd256;
            reg_wd_timeout     <= 32'd100;
            reg_dbg_out        <= 8'd0;

            fault_status       <= 8'd0;
            state              <= ST_DISARMED;
            pwm_enable_o       <= 1'b0;
            arm_req_prev       <= 1'b0;

            tilt_cnt           <= 2'd0;
            i2c_err_cnt        <= 2'd0;
            sens_to_cnt        <= 32'd0;
            sat_cnt            <= 32'd0;
            wd_cnt             <= 32'd0;
            s_rdata_o          <= 32'd0;
        end else begin
            arm_req_prev <= arm_req;

            // --- Fault Counters (evaluated while ARMED; cleared when not ARMED) ---
            if (state == ST_ARMED) begin
                // TILT debounce: 3 consecutive pipe_valid_i with |angle| > TILT_LIMIT
                if (pipe_valid_i) begin
                    if (tilt_over) begin
                        if (tilt_cnt < 2'd3) tilt_cnt <= tilt_cnt + 2'd1;
                    end else begin
                        tilt_cnt <= 2'd0;
                    end
                end

                // I2C_ERR debounce: 3 consecutive imu_err_i (reset on imu_valid_i)
                if (imu_valid_i) begin
                    i2c_err_cnt <= 2'd0;
                end else if (imu_err_i) begin
                    if (i2c_err_cnt < 2'd3) i2c_err_cnt <= i2c_err_cnt + 2'd1;
                end

                // SENSOR_TIMEOUT: consecutive control_tick_i without imu_valid_i
                if (imu_valid_i) begin
                    sens_to_cnt <= 32'd0;
                end else if (control_tick_i) begin
                    if (sens_to_cnt < reg_sensor_timeout) sens_to_cnt <= sens_to_cnt + 32'd1;
                end

                // PID_SAT: consecutive pipe_valid_i with pid_sat_i high
                if (pipe_valid_i) begin
                    if (pid_sat_i) begin
                        if (sat_cnt < reg_sat_limit) sat_cnt <= sat_cnt + 32'd1;
                    end else begin
                        sat_cnt <= 32'd0;
                    end
                end

                // WATCHDOG: ticks without WD_KICK write while WD_EN
                if (!ctrl_wd_en || wr_wd_kick) begin
                    wd_cnt <= 32'd0;
                end else if (control_tick_i) begin
                    if (wd_cnt < reg_wd_timeout) wd_cnt <= wd_cnt + 32'd1;
                end
            end else begin
                tilt_cnt    <= 2'd0;
                i2c_err_cnt <= 2'd0;
                sens_to_cnt <= 32'd0;
                sat_cnt     <= 32'd0;
                wd_cnt      <= 32'd0;
            end

            // --- Sticky Fault Latching & W1C via FAULT_CLR ---
            // Clear only flags whose live condition is gone
            if (wr_fault_clr) begin
                fault_status <= (fault_status & fault_live) | fault_live;
            end else begin
                fault_status <= fault_status | fault_live;
            end

            // --- State Machine & pwm_enable_o ---
            if (estop_live) begin
                // E-stop from ANY state forces motors off immediately
                state        <= ST_FAULT;
                pwm_enable_o <= 1'b0;
            end else begin
                case (state)
                    ST_DISARMED: begin
                        pwm_enable_o <= 1'b0;
                        if (arm_req && calib_done_i && !any_fault_live && !any_fault_sticky) begin
                            state        <= ST_ARMED;
                            pwm_enable_o <= 1'b1;
                        end
                    end

                    ST_ARMED: begin
                        if (any_fault_live) begin
                            state        <= ST_FAULT;
                            pwm_enable_o <= 1'b0;
                        end else if (!arm_req) begin
                            // Deliberate disarm
                            state        <= ST_DISARMED;
                            pwm_enable_o <= 1'b0;
                        end else begin
                            pwm_enable_o <= 1'b1;
                        end
                    end

                    ST_FAULT: begin
                        pwm_enable_o <= 1'b0;
                        // Deliberate re-arm: flags cleared + no live fault + arm_req low->high
                        if (!any_fault_live && !any_fault_sticky && arm_posedge && calib_done_i) begin
                            state        <= ST_ARMED;
                            pwm_enable_o <= 1'b1;
                        end
                    end

                    default: begin
                        state        <= ST_DISARMED;
                        pwm_enable_o <= 1'b0;
                    end
                endcase
            end

            // --- v1.1 MMIO Register Read / Write (Full 12-bit Offset, No Aliasing) ---
            if (s_sel_i) begin
                if (s_we_i) begin
                    case (s_addr_i)
                        12'h004: begin // CTRL (b3 FAULT_CLR is SC, handled above)
                            if (s_be_i[0]) begin
                                ctrl_arm     <= s_wdata_i[0];
                                ctrl_wd_en   <= s_wdata_i[1];
                                ctrl_tilt_en <= s_wdata_i[2];
                                ctrl_irq_en  <= s_wdata_i[4];
                            end
                        end
                        12'h008: ; // WD_KICK (WO, handled in wd_cnt above)
                        12'h00C: begin // TILT_LIMIT
                            if (s_be_i[0]) reg_tilt_limit[7:0]   <= s_wdata_i[7:0];
                            if (s_be_i[1]) reg_tilt_limit[15:8]  <= s_wdata_i[15:8];
                            if (s_be_i[2]) reg_tilt_limit[23:16] <= s_wdata_i[23:16];
                            if (s_be_i[3]) reg_tilt_limit[31:24] <= s_wdata_i[31:24];
                        end
                        12'h010: begin // SENSOR_TIMEOUT
                            if (s_be_i[0]) reg_sensor_timeout[7:0]   <= s_wdata_i[7:0];
                            if (s_be_i[1]) reg_sensor_timeout[15:8]  <= s_wdata_i[15:8];
                            if (s_be_i[2]) reg_sensor_timeout[23:16] <= s_wdata_i[23:16];
                            if (s_be_i[3]) reg_sensor_timeout[31:24] <= s_wdata_i[31:24];
                        end
                        12'h014: begin // SAT_LIMIT
                            if (s_be_i[0]) reg_sat_limit[7:0]   <= s_wdata_i[7:0];
                            if (s_be_i[1]) reg_sat_limit[15:8]  <= s_wdata_i[15:8];
                            if (s_be_i[2]) reg_sat_limit[23:16] <= s_wdata_i[23:16];
                            if (s_be_i[3]) reg_sat_limit[31:24] <= s_wdata_i[31:24];
                        end
                        12'h018: begin // WD_TIMEOUT
                            if (s_be_i[0]) reg_wd_timeout[7:0]   <= s_wdata_i[7:0];
                            if (s_be_i[1]) reg_wd_timeout[15:8]  <= s_wdata_i[15:8];
                            if (s_be_i[2]) reg_wd_timeout[23:16] <= s_wdata_i[23:16];
                            if (s_be_i[3]) reg_wd_timeout[31:24] <= s_wdata_i[31:24];
                        end
                        12'h028: begin // DBG_OUT
                            if (s_be_i[0]) reg_dbg_out <= s_wdata_i[7:0];
                        end
                        default: ;
                    endcase
                end else begin
                    case (s_addr_i)
                        12'h000: s_rdata_o <= ID_VAL;
                        12'h004: s_rdata_o <= {27'd0, ctrl_irq_en, 1'b0, ctrl_tilt_en, ctrl_wd_en, ctrl_arm};
                        12'h00C: s_rdata_o <= reg_tilt_limit;
                        12'h010: s_rdata_o <= reg_sensor_timeout;
                        12'h014: s_rdata_o <= reg_sat_limit;
                        12'h018: s_rdata_o <= reg_wd_timeout;
                        12'h01C: s_rdata_o <= {24'd0, fault_status};
                        12'h020: s_rdata_o <= {24'd0, fault_live};
                        12'h024: s_rdata_o <= {30'd0, state};
                        12'h028: s_rdata_o <= {24'd0, reg_dbg_out};
                        default: s_rdata_o <= 32'd0;
                    endcase
                end
            end else begin
                s_rdata_o <= 32'd0;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Outputs
    // -------------------------------------------------------------------------
    assign irq_fault_o = ctrl_irq_en & any_fault_sticky;
    assign dbg_o[3:0]  = {calib_done_i, imu_init_done_i, any_fault_sticky, pwm_enable_o};
    assign dbg_o[7:4]  = reg_dbg_out[7:4];

endmodule
