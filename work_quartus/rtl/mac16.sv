// 16 MAC: 16 multiply lanes + an adder tree + one accumulator.
//
// Layer 1: every cycle the 16 lanes do 16 products at the same time,
// x = 16 pixels (0 or 1) and w = their 16 weights (one 128-bit word of w1_wide_rom),
// and the sum of the 16 products goes into acc. A neuron needs 256 / 16 = 16 cycles.
// Layer 2: only lane 0 works (x = h[i], w = w2), the same as the old mac,
// so layer 2, h_ram, w2_learn_ram and the trainer do not change.
//
// The result is the same integer as before (just added in a different order),
// so the hardware still matches Python bit by bit.

`default_nettype none
module mac16 (
    input wire logic clk,
    input wire logic rst_n,
    input wire logic load,                  // bias
    input wire logic en,
    input wire logic layer,                 // 0 = layer 1 (16 lanes), 1 = layer 2 (lane 0)
    input wire logic signed [31:0] bias,
    input wire logic [127:0] w16,           // layer 1: 16 weights, lane k = bits [8k+7:8k]
    input wire logic [15:0] px16,           // layer 1: 16 pixels, lane k
    input wire logic signed [7:0] x,        // layer 2: h[i]
    input wire logic signed [7:0] w,        // layer 2: w2
    output logic signed [31:0] acc
);

    logic signed [7:0] xk [16];
    logic signed [7:0] wk [16];
    logic signed [15:0] product [16];
    logic signed [19:0] sum;                // 16 products of 16 bits fit in 20 bits

    always_comb
    begin
        sum = 0;
        for (int k = 0; k < 16; k++) begin
            if (!layer) begin
                xk[k] = {7'b0, px16[k]};
                wk[k] = w16[8*k +: 8];
            end
            else begin
                xk[k] = (k == 0) ? x : 8'sd0;
                wk[k] = (k == 0) ? w : 8'sd0;
            end
            product[k] = xk[k] * wk[k];
            sum = sum + product[k];
        end
    end

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n)     acc <= 32'b0;
        else if (load)  acc <= bias;
        else if (en)    acc <= acc + sum;
    end
    // load wins over en, like the old mac

endmodule
`default_nettype wire
