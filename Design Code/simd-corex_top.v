`timescale 1ns/1ps

// ============================================================
// PROJECT: SIMD-CoreX
// 4-Lane SIMD Processor for DSP and ML
//
// PPA-CONSCIOUS RTL IMPLEMENTATION
//
// Operations:
// 00 - VADD
// 01 - VSUB
// 10 - VMUL
// 11 - DOT
//
// Input: Two 32-bit vectors
// Lanes: Four signed 8-bit lanes
// Output: 64 bits
// Pipeline: 2 stages
// Reset: Active-high synchronous
// Clock target: 50 MHz
// ============================================================


// Module 1: OPCODE DECODER

module simd_decoder(
    input  wire [1:0]opcode,
    output wire [1:0]lane_op,
    output wire      dot_enable
);
assign dot_enable =(opcode==2'b11);
assign lane_op=dot_enable ? 2'b10 :opcode;
endmodule

// Module 2: SIMD ARITHMETIC LANE

module simd_lane(
input wire signed [7:0]a,
input wire signed [7:0]b,
input wire        [1:0]lane_op,
output wire signed [7:0]result,
output wire signed [15:0]product
);
wire sub_enable;
wire [7:0] b_modified;
wire [7:0] addsub_result;
assign sub_enable = (lane_op==2'b01);
assign b_modified =b^{8{sub_enable}};
assign addsub_result =a+b_modified+sub_enable;
assign result =(lane_op[1]==1'b0) ? addsub_result :8'b0;
assign product =a*b;
endmodule


// Module 3: DOT PRODUCT REDUCTION

module simd_dot(
input wire signed [15:0]p0,
input wire signed [15:0]p1,
input wire signed [15:0]p2,
input wire signed [15:0]p3,
output wire signed [19:0]dot_result
);
wire signed [16:0]sum01;
wire signed [16:0]sum23;
assign sum01 = $signed({p0[15], p0}) + $signed({p1[15], p1});
assign sum23 = $signed({p2[15], p2}) + $signed({p3[15], p3});
assign dot_result = $signed({{3{sum01[16]}}, sum01}) + $signed({{3{sum23[16]}}, sum23});
endmodule


//Module 4: OUTPUT PACKING AND RESULT SSELECTION

module simd_packing(
input wire [1:0]opcode,
input wire      dot_enable,
input wire [7:0] r0,
input wire [7:0] r1,
input wire [7:0] r2,
input wire [7:0] r3,
input wire [15:0] p0,
input wire [15:0] p1,
input wire [15:0] p2,
input wire [15:0] p3,
input wire signed [19:0] dot_result,
output reg [63:0] selected_result
);
wire [31:0] packed_addsub;
wire [63:0] packed_mul;
wire [63:0] packed_dot;
assign packed_addsub ={r3,r2,r1,r0};
assign packed_mul ={p3,p2,p1,p0};
assign packed_dot ={{44{dot_result[19]}}, dot_result};
always@(*) begin
  if(dot_enable) begin
     selected_result=packed_dot;
     end
     else begin
       case(opcode)
         2'b00: selected_result={32'b0, packed_addsub};
         2'b01: selected_result={32'b0, packed_addsub};
         2'b10: selected_result=packed_mul;
         default: selected_result=64'b0;
        endcase
    end
end
endmodule


//Module 5: SIMD-COREX TOP MODULE

module simd_corex_top(
input wire clk,
input wire rst,
input wire in_valid,
input wire [1:0] opcode,
input wire [31:0] vector_a,
input wire [31:0] vector_b,
output reg out_valid,
output reg [63:0] result_out
);

//STAGE 1: INPUT REGISTERS

reg [31:0] a_reg;
reg [31:0] b_reg;
reg [1:0] opcode_reg;
reg       valid_stage1;
always@(posedge  clk) begin
if(rst) 
    begin
     a_reg <=32'b0;
     b_reg <=32'b0;
     opcode_reg <=2'b00;
     valid_stage1<=1'b0;
    end
else begin
     valid_stage1<=in_valid;
     if(in_valid) begin
     a_reg <=vector_a;
     b_reg <=vector_b;
     opcode_reg <=opcode;
     end
  end
end

// OPCODE DECODER

wire [1:0] lane_op;
wire  dot_enable;
simd_decoder decoder(
        .opcode(opcode_reg),
        .lane_op(lane_op),
        .dot_enable(dot_enable)
    );


// LANE SPLITTING
    

wire signed [7:0] a0, a1, a2, a3;
wire signed [7:0] b0, b1, b2, b3;
assign a0 = a_reg[7:0];
assign a1 = a_reg[15:8];
assign a2 = a_reg[23:16];
assign a3 = a_reg[31:24];
assign b0 = b_reg[7:0];
assign b1 = b_reg[15:8];
assign b2 = b_reg[23:16];
assign b3 = b_reg[31:24];


// FOUR PARALLEL ARITHMETIC LANES


wire signed [7:0] r0, r1, r2, r3;
wire signed [15:0] p0, p1, p2, p3;

    // Lane 0
    simd_lane lane0 (
        .a(a0),
        .b(b0),
        .lane_op(lane_op),
        .result(r0),
        .product(p0)
    );

    // Lane 1
    simd_lane lane1 (
        .a(a1),
        .b(b1),
        .lane_op(lane_op),
        .result(r1),
        .product(p1)
    );

    // Lane 2
    simd_lane lane2 (
        .a(a2),
        .b(b2),
        .lane_op(lane_op),
        .result(r2),
        .product(p2)
    );

    // Lane 3
    simd_lane lane3 (
        .a(a3),
        .b(b3),
        .lane_op(lane_op),
        .result(r3),
        .product(p3)
    );


    
    // DOT PRODUCT REDUCTION

wire signed [19:0] dot_result;
simd_dot dot_unit (
        .p0(p0),
        .p1(p1),
        .p2(p2),
        .p3(p3),
        .dot_result(dot_result)
    );

// OUTPUT PACKING AND SELECTION

wire [63:0] selected_result;
simd_packing packing_unit (
        .opcode(opcode_reg),
        .dot_enable(dot_enable),
        .r0(r0),
        .r1(r1),
        .r2(r2),
        .r3(r3),
        .p0(p0),
        .p1(p1),
        .p2(p2),
        .p3(p3),
        .dot_result(dot_result),
        .selected_result(selected_result)
    );



    // STAGE 2: OUTPUT REGISTRATION


    always @(posedge clk) begin
        if (rst) begin
            result_out <= 64'b0;
            out_valid  <= 1'b0;
        end
        else begin
            out_valid <= valid_stage1;
            if (valid_stage1) begin
                result_out <= selected_result;
            end
        end
    end
endmodule