`default_nettype none
module weight_bias_multiplexer(
	input wire logic signed [7:0] weight_L1,
    input wire logic signed [7:0] weight_L2,
    input wire logic signed [31:0] bias_L1,
    input wire logic signed [31:0] bias_L2,
    input wire logic layer,

    output logic signed [7:0] weight_out,
    output logic signed [31:0] bias_out
);

    assign weight_out = (~layer) ? weight_L1 : weight_L2;
    assign bias_out = (~layer) ? bias_L1 : bias_L2;

endmodule
`default_nettype wire