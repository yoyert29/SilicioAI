`default_nettype none
module accelerator_core(
    input wire logic clk,
    input wire logic rst_n,
    input wire logic start,
    input wire logic [4:0] n,
    input wire logic [63:0] pixels,
    
    output logic signed [31:0] acc,
    output logic [7:0] h,
    output logic done
);

    // neuron_fsm
    logic [4:0] b_addr;
    logic [10:0] w_addr;
    logic load;
    logic en;
    logic [5:0] pix_idx;

    // requant

    // MAC
    logic signed [7:0] w;
    logic signed [31:0] bias;

    neuron_fsm u_neuron_fsm (
        // Inputs
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .n(n),

        // Outputs
        .b_addr(b_addr),
        .w_addr(w_addr),
        .pix_idx(pix_idx),
        .load(load),
        .en(en),
        .done(done)
    );

    mac u_mac (
        // Inputs
        .clk(clk),
        .rst_n(rst_n),
        .load(load),
        .en(en),
        .bias(bias),
        .x($signed({7'b0, pixels[pix_idx]})),
        .w(w),

        // Outputs
        .acc(acc)
    );

    requant u_requant (
        // Inputs
        .acc(acc),

        // Outputs
        .h_q(h)
    );

    neuron_first_layer u_neuron_first_layer (
        // Inputs
        .clk(clk),
        .b_addr(b_addr),
        .w_addr(w_addr),

        // Outputs
        .bias(bias),
        .w(w)
    );

endmodule
`default_nettype wire