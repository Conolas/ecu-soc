// Replays a vector file (../vectors/*.txt) into hw_pid_accel and checks EVERY expected value:
//   pwm_cmd_o, pid_sat_o, STATUS.SAT, and the telemetry registers P_TERM, I_TERM, D_TERM, U_OUT read over the slave bus.
// Also checks: valid is exactly a 1-cycle pulse, latency <= 16 cycles, setpoint_o follows the SETPOINT register, ID reads.
// run:   +VEC=<file>      (parameter I_WIDE must match the vector set: spec = 0, wide = 1)
`timescale 1ns/1ps
module tb_hw_pid_accel;
  parameter I_WIDE = 1;
  // Vivado/xsim: EDIT this line to the ABSOLUTE path of the vector file on your PC (forward slashes), e.g.
  //   "C:/Users/you/pid_block/vectors/directed_vectors_wide.txt"
  // (Verilator / run_all.sh pass +VEC=... instead, which overrides this default.)
  parameter [1023:0] VEC_DEFAULT = "C:/Users/jatin/pid_block/vectors/directed_wide_more.txt";
  reg clk = 0, rst_n = 0; always #10 clk = ~clk;
  reg s_sel = 0, s_we = 0; reg [11:0] s_addr = 0; reg [31:0] s_wdata = 0; wire [31:0] s_rdata;
  reg err_valid = 0; reg [31:0] err = 0, rate = 0; reg run = 0;
  wire [31:0] cmd, setpoint; wire cmd_valid, sat;
  hw_pid_accel #(.I_WIDE(I_WIDE)) dut (.clk(clk), .rst_n(rst_n), .s_sel_i(s_sel), .s_we_i(s_we), .s_be_i(4'hF), .s_addr_i(s_addr), .s_wdata_i(s_wdata), .s_rdata_o(s_rdata),
      .err_valid_i(err_valid), .err_i(err), .rate_i(rate), .run_i(run), .pwm_cmd_o(cmd), .pwm_cmd_valid_o(cmd_valid), .pid_sat_o(sat), .setpoint_o(setpoint));
  integer errors = 0, n_samples = 0, n_writes = 0, n_resets = 0, max_lat = 0;
  reg [1023:0] vecname; integer fd, rc;
  reg [31:0] op, a, b, c, eu, ep, ei, ed, es;

  task bus_wr(input [11:0] addr, input [31:0] data);
    begin @(posedge clk); #1 s_sel = 1; s_we = 1; s_addr = addr; s_wdata = data; @(posedge clk); #1 s_sel = 0; s_we = 0; end
  endtask
  task bus_rd(input [11:0] addr, output [31:0] data);
    begin @(posedge clk); #1 s_sel = 1; s_we = 0; s_addr = addr; @(posedge clk); #1 s_sel = 0; @(posedge clk); #1 data = s_rdata; end   // registered read: valid one cycle after select
  endtask
  task check(input [255:0] what, input [31:0] got, input [31:0] exp);
    begin if (got !== exp) begin errors = errors + 1; if (errors < 15) $display("MISMATCH %0s: got %h expected %h (sample %0d)", what, got, exp, n_samples); end end
  endtask
  reg [31:0] rd; integer lat; reg done;
  initial begin
    if (!$value$plusargs("VEC=%s", vecname)) vecname = VEC_DEFAULT;
    $display("PID testbench: vector file = %0s, I_WIDE = %0d", vecname, I_WIDE);
    fd = $fopen(vecname, "r");
    if (fd == 0) begin $display("ERROR: cannot open the vector file above. Use an ABSOLUTE path (edit VEC_DEFAULT)."); $finish; end
    repeat (4) @(posedge clk); #1 rst_n = 1;
    bus_rd(12'h000, rd); check("ID", rd, 32'h5049_4401);
    while (!$feof(fd)) begin
      rc = $fscanf(fd, "%h %h %h %h %h %h %h %h %h\n", op, a, b, c, eu, ep, ei, ed, es);
      if (rc == 9) case (op)
        0: begin n_resets = n_resets + 1; #1 rst_n = 0; repeat (3) @(posedge clk); #1 rst_n = 1; end
        1: begin n_writes = n_writes + 1; bus_wr(a[11:0], b);
                 if (a == 32'h14) begin @(posedge clk); #1 check("setpoint_o", setpoint, b); end end
        2: begin
             n_samples = n_samples + 1;
             @(posedge clk); #1 err = a; rate = b; run = c[0]; err_valid = 1;
             @(posedge clk); #1 err_valid = 0; lat = 1; done = 0;
             while (!done && lat < 40) begin if (cmd_valid) done = 1; else begin @(posedge clk); #1 lat = lat + 1; end end
             if (!done) begin errors = errors + 1; $display("TIMEOUT sample %0d", n_samples); end
             else begin
               if (lat > max_lat) max_lat = lat; if (lat > 16) begin errors = errors + 1; $display("LATENCY %0d > 16", lat); end
               check("pwm_cmd_o", cmd, eu); check("pid_sat_o", {31'd0, sat}, es);
               @(posedge clk); #1 if (cmd_valid) begin errors = errors + 1; $display("valid is longer than 1 cycle"); end
               bus_rd(12'h024, rd); check("P_TERM", rd, ep); bus_rd(12'h028, rd); check("I_TERM", rd, ei);
               bus_rd(12'h02C, rd); check("D_TERM", rd, ed); bus_rd(12'h030, rd); check("U_OUT", rd, eu);
               bus_rd(12'h020, rd); check("STATUS.SAT", {31'd0, rd[0]}, es);
             end
           end
        default: ;
      endcase
    end
    $fclose(fd);
    $display("samples %0d, register writes %0d, resets %0d, max latency %0d cycles (spec cap 16)", n_samples, n_writes, n_resets, max_lat);
    if (errors == 0) $display("RESULT: PASS  (%0s, I_WIDE=%0d)", vecname, I_WIDE); else $display("RESULT: FAIL  %0d mismatches", errors);
    $finish;
  end
endmodule