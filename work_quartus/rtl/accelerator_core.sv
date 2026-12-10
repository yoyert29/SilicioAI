`default_nettype none
module accelerator_core(
    input wire logic clk,
    input wire logic rst_n,
    input wire logic start,
    input wire logic [4:0] n,
    input wire logic layer,                 // FIX: 0 = layer 1, 1 = layer 2 (comes from the sequencer)
    input wire logic [255:0] pixels,        // 16x16: 256 pixels
    input wire logic signed [7:0] h_in,     // FIX: h[i] read from h_ram, input of layer 2

    // CHANGE (train mode): the trainer reads and writes the layer 2 weights
    input wire logic t_own,
    input wire logic [8:0] t_addr,
    input wire logic t_we,
    input wire logic [7:0] t_data,
    output logic [7:0] w2_q,

    output logic signed [31:0] acc,
    output logic [7:0] h,
    output logic [4:0] h_addr,              // FIX: address to read h_ram in layer 2
    output logic done
);

    // neuron_fsm
    logic [4:0] b_addr;
    logic [12:0] w_addr;                    // 16x16
    logic load;
    logic en;
    logic [7:0] pix_idx;                    // 16x16

    // FIX: each layer gets its own wires. Before, both layers drove "weight" and "bias"
    // at the same time (two drivers on one wire), so it could not compile.
    logic [127:0] weight_L1;                // 16 MAC: 16 weights of layer 1 at once
    logic [15:0] px16;                      // 16 MAC: the 16 pixels of this block
    logic signed [31:0] bias_L1;
    logic signed [7:0] weight_L2;
    logic signed [31:0] bias_L2;

    // MAC
    logic signed [7:0] weight;
    logic signed [31:0] bias;
    logic signed [7:0] x;

    neuron_fsm u_neuron_fsm (
        // Inputs
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .n(n),
        .layer(layer),          // FIX: was not connected

        // Outputs
        .b_addr(b_addr),
        .w_addr(w_addr),
        .pix_idx(pix_idx),
        .h_addr(h_addr),
        .load(load),
        .en(en),
        .done(done)
    );

    // 16 MAC: pixels b*16 .. b*16+15 of block b = pix_idx[3:0]
    always_comb
        for (int k = 0; k < 16; k++)
            px16[k] = pixels[{pix_idx[3:0], k[3:0]}];

    // 16 MAC: 16 lanes in layer 1, lane 0 in layer 2
    mac16 u_mac (
        // Inputs
        .clk(clk),
        .rst_n(rst_n),
        .load(load),
        .en(en),
        .layer(layer),
        .bias(bias),
        .w16(weight_L1),
        .px16(px16),
        .x(x),
        .w(weight),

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
        .bias(bias_L1),
        .w(weight_L1)           // FIX: the port in neuron_first_layer is called "w", not "weight"
    );

    neuron_second_layer u_neuron_second_layer(
        // Inputs
        .clk(clk),
        .b_addr(b_addr[3:0]),
        .w_addr(w_addr[8:0]),
        .t_own(t_own),
        .t_addr(t_addr),
        .t_we(t_we),
        .t_data(t_data),

        // Outputs
        .weight(weight_L2),
        .bias(bias_L2)
    );

    // FIX: this mux already existed but was not used
    weight_bias_multiplexer u_weight_bias_multiplexer(
        // Inputs
        .weight_L1(8'sd0),      // 16 MAC: layer 1 weights go straight to mac16
        .weight_L2(weight_L2),
        .bias_L1(bias_L1),
        .bias_L2(bias_L2),
        .layer(layer),

        // Outputs
        .weight_out(weight),
        .bias_out(bias)
    );

    assign w2_q = weight_L2;

    mac_input_multiplexer u_mac_input_multiplexer(
        // Inputs
        .first_layer_x(1'b0),   // 16 MAC: layer 1 pixels go straight to mac16 (px16)
        .second_layer_x(h_in),  // FIX: layer 2 uses h[i] from h_ram, not the requant of the current neuron
        .layer(layer),          // FIX: was not connected

        //Outputs
        .output_x(x)            // FIX: removed the extra comma at the end
    );

endmodule
`default_nettype wire
