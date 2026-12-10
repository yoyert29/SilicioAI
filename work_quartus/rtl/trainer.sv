// Trainer: the board learns from the user (only layer 2).
//
// learn (button): classify the drawing. If the answer is not "label", change the
// layer 2 weights with the perceptron rule and classify again, until it is right
// (or MAX_STEPS tries):
//     w2[label][n] = w2[label][n] + (h[n] >> SHIFT)     (more like the right digit)
//     w2[pred][n]  = w2[pred][n]  - (h[n] >> SHIFT)     (less like the wrong one)
// h[n] are the 32 hidden values of this drawing, they are already in h_ram.
// The new weights are saturated to -128..127 so they still fit in 8 bits.
//
// format (switch): copy the original weights from w2_rom back into the RAM.
//
// 16x16: SHIFT is now 4 (was 5). With the USPS + MNIST model the answers are more sure,
// and with SHIFT = 5 only 33 of the 50 test vectors could be taught their second choice
// in 16 steps (simulated in Python). With SHIFT = 4: 48 / 50, and one lesson changes
// about 3 of the other 49 answers, same as before.
// (8x8 notes:) SHIFT = 5 and MAX_STEPS = 16 were picked in Python: they fix the test drawings
// (a thin 1 and a square 8) and the 50 test vectors only go from 44 to 41 right.

`default_nettype none
module trainer(
    input wire logic clk,
    input wire logic rst_n,

    input wire logic learn,             // 1 cycle pulse
    input wire logic format,            // 1 cycle pulse
    input wire logic [3:0] label,       // the right digit (0-9)

    // talk to the accelerator
    output logic run_start,             // start a classification
    input wire logic run_done,
    input wire logic [3:0] digit,

    // h_ram (read only)
    output logic [4:0] h_addr,
    input wire logic [7:0] h_q,

    // w2 memory
    output logic t_own,                 // 1 = trainer uses h_ram and w2
    output logic [8:0] w_addr,
    output logic w_we,
    output logic [7:0] w_data,
    input wire logic [7:0] w_q,

    output logic busy,
    output logic learn_ok,              // last lesson ended with the right answer
    output logic learn_fail             // last lesson gave up after MAX_STEPS
);

    parameter SHIFT = 4;                // 16x16: was 5, see the note at the top
    parameter MAX_STEPS = 16;

    typedef enum logic [4:0] {
        T_IDLE,
        T_CLASSIFY, T_WAIT,
        T_A_SET, T_A_W1, T_A_W2,        // read h[n] and w2[label][n]
        T_B_SET, T_B_W1, T_B_W2,        // read w2[pred][n]
        T_WR_L, T_WR_P,                 // write both new weights
        T_F_SET, T_F_W1, T_F_W2, T_F_WR // format: copy ROM -> RAM
    } state_t;

    state_t state;

    logic [3:0] lab, pred;
    logic [4:0] n;
    logic [4:0] steps;
    logic [8:0] f_addr;
    logic [7:0] h_cap;
    logic signed [7:0] wl, wp;
    logic signed [9:0] step;            // h >> SHIFT (0 to 7 with SHIFT = 4)
    logic signed [9:0] new_l, new_p;
    logic [7:0] rom_q;

    // original weights, for format
    w2_rom u_w2_rom(
        .address(f_addr),
        .clock(clk),
        .q(rom_q)
    );

    assign step = {2'b00, h_cap >> SHIFT};
    assign new_l = wl + step;
    assign new_p = wp - step;

    // who owns the memories: everything except idle and "classify"
    assign t_own = !(state == T_IDLE || state == T_CLASSIFY || state == T_WAIT);
    assign busy = (state != T_IDLE);
    assign h_addr = n;

    always_comb
    begin
        w_addr = {lab, n};          // label*32 + n
        w_we = 0;
        w_data = 0;
        case (state)
            T_B_SET, T_B_W1, T_B_W2, T_WR_P: w_addr = {pred, n};
            T_F_SET, T_F_W1, T_F_W2, T_F_WR: w_addr = f_addr;
            default: ;
        endcase

        if (state == T_WR_L) begin
            w_we = 1;
            if (new_l > 127)        w_data = 8'd127;
            else                    w_data = new_l[7:0];
        end
        else if (state == T_WR_P) begin
            w_we = 1;
            if (new_p < -128)       w_data = 8'h80;     // -128
            else                    w_data = new_p[7:0];
        end
        else if (state == T_F_WR) begin
            w_we = 1;
            w_data = rom_q;
        end
    end

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            state <= T_IDLE;
            lab <= 0;
            pred <= 0;
            n <= 0;
            steps <= 0;
            f_addr <= 0;
            h_cap <= 0;
            wl <= 0;
            wp <= 0;
            run_start <= 0;
            learn_ok <= 0;
            learn_fail <= 0;
        end
        else begin
            run_start <= 0;

            case (state)
                T_IDLE: begin
                    if (format) begin
                        f_addr <= 0;
                        learn_ok <= 0;
                        learn_fail <= 0;
                        state <= T_F_SET;
                    end
                    else if (learn && label <= 9) begin
                        lab <= label;
                        steps <= 0;
                        learn_ok <= 0;
                        learn_fail <= 0;
                        state <= T_CLASSIFY;
                    end
                end

                // ---------------- classify and check ----------------
                T_CLASSIFY: begin
                    run_start <= 1;
                    state <= T_WAIT;
                end

                T_WAIT: begin
                    if (run_done) begin
                        if (digit == lab) begin
                            learn_ok <= 1;
                            state <= T_IDLE;
                        end
                        else if (steps == MAX_STEPS) begin
                            learn_fail <= 1;
                            state <= T_IDLE;
                        end
                        else begin
                            pred <= digit;
                            n <= 0;
                            state <= T_A_SET;
                        end
                    end
                end

                // ---------------- one lesson: 32 weights per digit ----------------
                // memories answer 2 cycles after the address
                T_A_SET: state <= T_A_W1;
                T_A_W1:  state <= T_A_W2;
                T_A_W2: begin
                    h_cap <= h_q;
                    wl <= w_q;
                    state <= T_B_SET;
                end
                T_B_SET: state <= T_B_W1;
                T_B_W1:  state <= T_B_W2;
                T_B_W2: begin
                    wp <= w_q;
                    state <= T_WR_L;
                end
                T_WR_L: state <= T_WR_P;
                T_WR_P: begin
                    if (n == 31) begin
                        steps <= steps + 1;
                        state <= T_CLASSIFY;    // try again with the new weights
                    end
                    else begin
                        n <= n + 1;
                        state <= T_A_SET;
                    end
                end

                // ---------------- format ----------------
                T_F_SET: state <= T_F_W1;
                T_F_W1:  state <= T_F_W2;
                T_F_W2:  state <= T_F_WR;
                T_F_WR: begin
                    if (f_addr == 319)
                        state <= T_IDLE;
                    else begin
                        f_addr <= f_addr + 1;
                        state <= T_F_SET;
                    end
                end

                default: state <= T_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
