`default_nettype none
module neuron_first_layer(
    input wire logic clk,
    input wire logic [4:0] b_addr,
	input wire logic [10:0] w_addr,
    
    output logic signed [31:0] bias,
	output logic signed [7:0] w
);

    b1_rom u_b1_rom(
        // Inputs
        .address(b_addr),
        .clock(clk),

        // Outputs
        .q(bias)
    );

    w1_rom u_w1_rom(
        // Inputs
        .address(w_addr),
        .clock(clk),

        // Outputs
        .q(w)
    );

endmodule
`default_nettype wire