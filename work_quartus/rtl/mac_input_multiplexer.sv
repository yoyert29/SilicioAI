`default_nettype none

module mac_input_multiplexer(
	input wire logic first_layer_x,
    input wire logic signed [7:0] second_layer_x,
    input wire logic layer,

    output logic signed [7:0] output_x
);

    assign output_x = (~layer) ? {7'b0, first_layer_x} : second_layer_x;

endmodule

`default_nettype wire