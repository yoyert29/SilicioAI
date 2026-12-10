// ARGMAX GUI: turns the 10 logits into 10 bar lengths for the VGA.
//
// bar = 50 - min(50, (max - logit) >> K)
//   the winner always gets the full 50 px, the others are shorter by how far behind they are.
//   K = 7 (divide by 128): in the 50 test images the runner-up is 460 to 4001 behind
//   (median 1851), so it is 3 to 31 px shorter (median 14 px), and the last ones
//   (median 6268 behind) are almost empty. With K = 8 the runner-up would be only ~7 px
//   shorter and hard to see. No dividers: a subtract, a shift and a compare per digit.
//
// Everything is registered, so this math is not in the VGA path. The inputs only change
// when a classification ends (accelerator_top keeps them until the next one).

`default_nettype none
module logit_bars #(
    parameter K = 7,
    parameter MAXLEN = 50
)(
    input wire logic clk,
    input wire logic rst_n,
    input wire logic [319:0] scores,            // logit d = bits [32d+31:32d]
    input wire logic signed [31:0] score_max,
    input wire logic [3:0] score_digit,
    input wire logic scores_valid,

    output logic [59:0] bar_len,                // bar d = bits [6d+5:6d], 0-50 px
    output logic [3:0] win_digit,
    output logic gui_valid
);

    logic signed [32:0] diff [10];
    logic [32:0] behind [10];
    logic [5:0] len [10];

    always_comb
    begin
        for (int d = 0; d < 10; d++) begin
            diff[d] = score_max - $signed(scores[32*d +: 32]);     // always >= 0
            behind[d] = diff[d] >>> K;
            len[d] = (behind[d] >= MAXLEN) ? 6'd0 : MAXLEN - behind[d][5:0];
        end
    end

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            bar_len <= 0;
            win_digit <= 0;
            gui_valid <= 0;
        end
        else begin
            for (int d = 0; d < 10; d++)
                bar_len[6*d +: 6] <= len[d];
            win_digit <= score_digit;
            gui_valid <= scores_valid;
        end
    end

endmodule
`default_nettype wire
