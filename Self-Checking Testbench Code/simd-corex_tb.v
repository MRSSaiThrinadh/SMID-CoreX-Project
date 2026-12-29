`timescale 1ns/1ps

module simd_corex_tb;

// TESTBENCH SIGNALS

reg clk;
reg rst;
reg in_valid;

reg [1:0] opcode;
reg [31:0] vector_a;
reg [31:0] vector_b;

wire out_valid;
wire [63:0] result_out;

integer test_count;
integer pass_count;
integer fail_count;
integer random_count;

integer log_file;
integer csv_file;

integer transaction_id;
integer expected_id;

reg expected_valid;
reg [63:0] expected_result;
reg [1:0] expected_opcode;

// DUT INSTANTIATION

simd_corex_top dut (
    .clk(clk),
    .rst(rst),
    .in_valid(in_valid),
    .opcode(opcode),
    .vector_a(vector_a),
    .vector_b(vector_b),
    .out_valid(out_valid),
    .result_out(result_out)
);

// CLOCK GENERATION

initial clk = 1'b0;

always #10 clk = ~clk;

// REFERENCE MODEL

function [63:0] reference_model;

    input [31:0] a;
    input [31:0] b;
    input [1:0] op;

    reg signed [7:0] aa;
    reg signed [7:0] bb;

    reg signed [15:0] product;
    reg signed [19:0] dot_sum;

    reg [63:0] result_temp;

    integer i;

    begin
        result_temp = 64'b0;
        dot_sum = 20'sd0;
        product = 16'sd0;

        for (i = 0; i < 4; i = i + 1) begin

            aa = a[i*8 +: 8];
            bb = b[i*8 +: 8];

            case (op)

                2'b00: begin
                    result_temp[i*8 +: 8] = aa + bb;
                end

                2'b01: begin
                    result_temp[i*8 +: 8] = aa - bb;
                end

                2'b10: begin
                    product = aa * bb;
                    result_temp[i*16 +: 16] = product;
                end

                2'b11: begin
                    product = aa * bb;
                    dot_sum = dot_sum
                            + {{4{product[15]}}, product};
                end

                default: begin
                    result_temp = 64'b0;
                end

            endcase

        end

        if (op == 2'b11) begin
            result_temp = {
                {44{dot_sum[19]}},
                dot_sum
            };
        end

        reference_model = result_temp;
    end

endfunction

// SELF-CHECKING SCOREBOARD

always @(posedge clk) begin

    #1;

    if (rst) begin

        if ((out_valid !== 1'b0) ||
            (result_out !== 64'b0)) begin

            fail_count = fail_count + 1;

            $display("FAIL RESET: Output not cleared");

            $fdisplay(log_file,
                "FAIL RESET: Output not cleared");
        end

        expected_valid = 1'b0;
        expected_result = 64'b0;
        expected_opcode = 2'b00;
        expected_id = 0;

    end
    else begin

        if (out_valid !== expected_valid) begin

            fail_count = fail_count + 1;

            $display(
                "FAIL VALID: Expected=%b Actual=%b",
                expected_valid, out_valid
            );

            $fdisplay(log_file,
                "FAIL VALID: Expected=%b Actual=%b",
                expected_valid, out_valid
            );

        end
        else if (expected_valid) begin

            test_count = test_count + 1;

            if (result_out === expected_result) begin

                pass_count = pass_count + 1;

                $display(
                    "PASS TC%0d OP=%b EXPECTED=%h ACTUAL=%h",
                    expected_id,
                    expected_opcode,
                    expected_result,
                    result_out
                );

                $fdisplay(log_file,
                    "PASS TC%0d OP=%b EXPECTED=%h ACTUAL=%h",
                    expected_id,
                    expected_opcode,
                    expected_result,
                    result_out
                );

                $fdisplay(csv_file,
                    "%0d,%b,%h,%h,PASS",
                    expected_id,
                    expected_opcode,
                    expected_result,
                    result_out
                );

            end
            else begin

                fail_count = fail_count + 1;

                $display(
                    "FAIL TC%0d OP=%b EXPECTED=%h ACTUAL=%h",
                    expected_id,
                    expected_opcode,
                    expected_result,
                    result_out
                );

                $fdisplay(log_file,
                    "FAIL TC%0d OP=%b EXPECTED=%h ACTUAL=%h",
                    expected_id,
                    expected_opcode,
                    expected_result,
                    result_out
                );

                $fdisplay(csv_file,
                    "%0d,%b,%h,%h,FAIL",
                    expected_id,
                    expected_opcode,
                    expected_result,
                    result_out
                );

            end

        end

        expected_valid = in_valid;

        if (in_valid) begin

            expected_result =
                reference_model(vector_a, vector_b, opcode);

            expected_opcode = opcode;
            expected_id = transaction_id;

        end

    end

end

// APPLY TEST VECTOR

task apply_test;

    input [1:0] op;
    input [31:0] a;
    input [31:0] b;

    begin

        @(negedge clk);

        opcode = op;
        vector_a = a;
        vector_b = b;
        in_valid = 1'b1;

        transaction_id = transaction_id + 1;

    end

endtask

// INVALID CYCLE

task invalid_cycle;

    begin
        @(negedge clk);
        in_valid = 1'b0;
    end

endtask

// TEST STIMULUS

initial begin

    rst = 1'b1;
    in_valid = 1'b0;

    opcode = 2'b00;
    vector_a = 32'b0;
    vector_b = 32'b0;

    test_count = 0;
    pass_count = 0;
    fail_count = 0;

    transaction_id = 0;

    expected_valid = 1'b0;
    expected_result = 64'b0;
    expected_opcode = 2'b00;
    expected_id = 0;

    log_file = $fopen("simulation.log", "w");
    csv_file = $fopen("test_results.csv", "w");

    $fdisplay(csv_file,
        "Test_ID,Opcode,Expected,Actual,Status");

    $dumpfile("simd_corex.vcd");
    $dumpvars(0, simd_corex_tb);

    // RESET TEST

    repeat (3) @(negedge clk);

    rst = 1'b0;

    // DIRECTED TESTS

    // TC01: VADD positive
    apply_test(
        2'b00,
        32'h04030201,
        32'h08070605
    );

    // TC02: VSUB positive
    apply_test(
        2'b01,
        32'h08070605,
        32'h04030201
    );

    // TC03: VMUL positive
    apply_test(
        2'b10,
        32'h04030201,
        32'h08070605
    );

    // TC04: DOT positive
    apply_test(
        2'b11,
        32'h04030201,
        32'h08070605
    );

    // TC05: VADD negative
    apply_test(
        2'b00,
        32'hFCFDFEFF,
        32'h04030201
    );

    // TC06: VSUB negative
    apply_test(
        2'b01,
        32'hFCFDFEFF,
        32'h04030201
    );

    // TC07: VMUL negative
    apply_test(
        2'b10,
        32'hFCFDFEFF,
        32'h04030201
    );

    // TC08: DOT negative
    apply_test(
        2'b11,
        32'hFCFDFEFF,
        32'h04030201
    );

    // TC09: All-zero operands
    apply_test(
        2'b00,
        32'h00000000,
        32'h00000000
    );

    // TC10: Maximum signed values
    apply_test(
        2'b10,
        32'h7F7F7F7F,
        32'h7F7F7F7F
    );

    // TC11: Minimum signed values
    apply_test(
        2'b10,
        32'h80808080,
        32'h80808080
    );

    // TC12: ADD overflow
    apply_test(
        2'b00,
        32'h7F7F7F7F,
        32'h01010101
    );

    // TC13: SUB overflow
    apply_test(
        2'b01,
        32'h80808080,
        32'h01010101
    );

    // TC14: Lane ordering
    apply_test(
        2'b00,
        32'h01020304,
        32'h10203040
    );

    // TC15: DOT mixed signs
    apply_test(
        2'b11,
        32'h807F01FF,
        32'hFF0203FE
    );

    // INVALID CYCLE TEST

    invalid_cycle();

    // RANDOM TESTS

    for (random_count = 0;
         random_count < 100;
         random_count = random_count + 1) begin

        apply_test(
            random_count % 4,
            $random,
            $random
        );

    end

    // PIPELINE VERIFICATION

    invalid_cycle();

    repeat (3) @(negedge clk);

    // FINAL REPORT

    $display("SIMD-COREX VERIFICATION SUMMARY");

    $display("Checked transactions = %0d", test_count);
    $display("Passed transactions  = %0d", pass_count);
    $display("Failed checks        = %0d", fail_count);

    $fdisplay(log_file,
        "Checked transactions = %0d", test_count);

    $fdisplay(log_file,
        "Passed transactions = %0d", pass_count);

    $fdisplay(log_file,
        "Failed checks = %0d", fail_count);

    if (fail_count == 0)
        $display("FINAL RESULT: PASS");
    else
        $display("FINAL RESULT: FAIL");

    $fclose(log_file);
    $fclose(csv_file);

    $finish;

end

endmodule