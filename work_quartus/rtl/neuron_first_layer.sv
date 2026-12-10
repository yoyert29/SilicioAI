`default_nettype none
module neuron_first_layer(
    input wire logic clk,
    input wire logic [4:0] b_addr,
	input wire logic [12:0] w_addr,   // 16 MAC: only [8:0] is used (512 words)
    
    output logic signed [31:0] bias,
	output logic [127:0] w            // 16 MAC: 16 weights at once
);

    b1_rom u_b1_rom(
        // Inputs
        .address(b_addr),
        .clock(clk),

        // Outputs
        .q(bias)
    );

    // 16 MAC: wide ROM, 512 x 128 bits (same weights as w1_rom, 16 per word)
    w1_wide_rom u_w1_rom(
        // Inputs
        .address(w_addr[8:0]),
        .clock(clk),

        // Outputs
        .q(w)
    );

endmodule
`default_nettype wire