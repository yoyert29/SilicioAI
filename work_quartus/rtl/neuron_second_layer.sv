`default_nettype none

module neuron_second_layer(
    input wire logic clk,
    input wire logic [8:0] w_addr,
    input wire logic [3:0] b_addr,

    // CHANGE (train mode): the trainer can take the w2 memory to read and write it
    input wire logic t_own,             // 1 = the trainer is using w2
    input wire logic [8:0] t_addr,
    input wire logic t_we,
    input wire logic [7:0] t_data,

    output logic [31:0] bias,
    output logic [7:0] weight

);

    logic [8:0] w2_address;

    b2_rom u_b2_rom (
        //Inputs
        .address(b_addr),
        .clock(clk),

        //Outputs
        .q(bias)
    );

    // CHANGE (train mode): w2 is now a RAM that starts with w2.mif, instead of w2_rom
    assign w2_address = t_own ? t_addr : w_addr;

    w2_learn_ram u_w2_learn_ram(
        //Inputs
        .clk(clk),
        .address(w2_address),
        .we(t_own & t_we),
        .data(t_data),

        //Outputs
        .q(weight)
    );

endmodule

`default_nettype wire
