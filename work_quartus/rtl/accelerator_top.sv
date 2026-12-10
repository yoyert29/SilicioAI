// NEW: joins the sequencer, the accelerator core, h_ram and argmax.
// This is the interface from the build guide (M5): start + pixels in, busy + done + digit out.
// Hold pixels steady while busy is high (the pixel register already does this).

`default_nettype none
module accelerator_top(
    input wire logic clk,
    input wire logic rst_n,
    input wire logic start,
    input wire logic [255:0] pixels,    // 16x16: 256 pixels

    // CHANGE (train mode)
    input wire logic learn,             // 1 cycle pulse: classify and learn "label"
    input wire logic format,            // 1 cycle pulse: go back to the original weights
    input wire logic [3:0] label,
    output logic learn_ok,
    output logic learn_fail,

    output logic busy,
    output logic done,
    output logic [3:0] digit,

    // ARGMAX GUI: the 10 logits of the last classification, for the screen.
    // They change only when a classification ends (at done) and stay until the next one.
    output logic [319:0] scores,            // logit d = bits [32d+31:32d]
    output logic signed [31:0] score_max,   // the biggest of the 10 (the winner's)
    output logic [3:0] score_digit,         // the winner (same as digit)
    output logic scores_valid               // 0 until the first classification
);

    // sequencer
    logic [4:0] n;
    logic start_fsm;
    logic [4:0] h_ram_address;
    logic h_ram_wren;
    logic neuron_layer;
    logic start_argmax;
    logic valid_argmax;
    logic sequencer_done;

    // accelerator core
    logic signed [31:0] acc;
    logic [7:0] h;
    logic [4:0] h_addr;
    logic fsm_done;

    // h_ram
    logic [4:0] h_ram_addr_mux;
    logic [7:0] h_ram_q;

    logic argmax_valid_out;

    // trainer
    logic run_start;
    logic t_own, t_we, t_busy;
    logic [4:0] t_h_addr;
    logic [8:0] t_addr;
    logic [7:0] t_data, w2_q;
    logic seq_start;
    logic run_busy;

    // a classification starts from the Classify button (when nothing is running)
    // or from the trainer
    assign seq_start = (start & ~busy) | run_start;

    sequencer u_sequencer(
        // Inputs
        .clk(clk),
        .rst_n(rst_n),
        .start_process(seq_start),
        .fsm_done(fsm_done),

        // Outputs
        .n(n),
        .start_fsm(start_fsm),
        .h_ram_address(h_ram_address),
        .h_ram_wren(h_ram_wren),
        .neuron_layer(neuron_layer),
        .start_argmax(start_argmax),
        .valid_argmax(valid_argmax),
        .sequencer_done(sequencer_done)
    );

    accelerator_core u_accelerator_core(
        // Inputs
        .clk(clk),
        .rst_n(rst_n),
        .start(start_fsm),
        .n(n),
        .layer(neuron_layer),
        .pixels(pixels),
        .h_in(h_ram_q),
        .t_own(t_own),
        .t_addr(t_addr),
        .t_we(t_we),
        .t_data(t_data),
        .w2_q(w2_q),

        // Outputs
        .acc(acc),
        .h(h),
        .h_addr(h_addr),
        .done(fsm_done)
    );

    // h_ram has only one port. When the sequencer writes (layer 1) it uses its address,
    // the rest of the time the FSM reads h[i] (layer 2).
    // CHANGE (train mode): the trainer also reads h_ram
    assign h_ram_addr_mux = h_ram_wren ? h_ram_address :
                            t_own      ? t_h_addr      : h_addr;

    h_ram u_h_ram(
        .address(h_ram_addr_mux),
        .clock(clk),
        .data(h),
        .wren(h_ram_wren),
        .q(h_ram_q)
    );

    argmax u_argmax(
        .acc2(acc),
        .valid(valid_argmax),
        .clk(clk),
        .reset_L(rst_n),
        .start(start_argmax),
        .digit(digit),
        .valid_out(argmax_valid_out)
    );

    // CHANGE (train mode)
    trainer u_trainer(
        .clk(clk),
        .rst_n(rst_n),
        .learn(learn & ~busy),
        .format(format & ~busy),
        .label(label),
        .run_start(run_start),
        .run_done(done),
        .digit(digit),
        .h_addr(t_h_addr),
        .h_q(h_ram_q),
        .t_own(t_own),
        .w_addr(t_addr),
        .w_we(t_we),
        .w_data(t_data),
        .w_q(w2_q),
        .busy(t_busy),
        .learn_ok(learn_ok),
        .learn_fail(learn_fail)
    );

    // argmax updates digit one cycle after the sequencer finishes,
    // so done is the sequencer_done delayed by one cycle.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            done <= 0;
            run_busy <= 0;
        end else begin
            done <= sequencer_done;

            if (seq_start)
                run_busy <= 1;
            else if (done)
                run_busy <= 0;
        end
    end

    assign busy = run_busy | t_busy;

    // ARGMAX GUI: catch the 10 logits as they go to argmax (d0..d9), and the biggest one.
    // A copy is made at done, so the screen never sees a half finished classification.
    logic signed [31:0] cap [10];
    logic signed [31:0] cap_max;
    logic [3:0] cap_i;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cap_i <= 0;
            cap_max <= 32'sh8000_0000;
            for (int d = 0; d < 10; d++) cap[d] <= 0;
            scores <= 0;
            score_max <= 0;
            score_digit <= 0;
            scores_valid <= 0;
        end else begin
            if (seq_start) begin
                cap_i <= 0;
                cap_max <= 32'sh8000_0000;
            end else if (valid_argmax && cap_i < 10) begin
                cap[cap_i] <= acc;
                cap_i <= cap_i + 1'b1;
                if (acc > cap_max) cap_max <= acc;     // same rule as argmax (first max wins)
            end

            if (done) begin
                for (int d = 0; d < 10; d++) scores[32*d +: 32] <= cap[d];
                score_max <= cap_max;
                score_digit <= digit;
                scores_valid <= 1;
            end
        end
    end

endmodule
`default_nettype wire
