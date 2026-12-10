// 16x16: testbench of the full accelerator (accelerator_top), layer 1 + layer 2 + argmax.
// Reads out16/test_vectors.txt: 256 bits  label  expected_digit  logit0..logit9
// Checks the digit AND the 10 logits (acc of layer 2, taken when valid_argmax = 1).
// ARGMAX GUI: also checks the scores outputs (the 10 logits kept for the screen).
// Run it from work_quartus/ so the ../work_python/... path works.
`timescale 1ns/1ps
module tb_accel;

    logic clk = 0, rst_n = 0, start = 0;
    logic [255:0] pixels = '0;
    logic busy, done, learn_ok, learn_fail;
    logic [3:0] digit;
    logic [319:0] scores;               // ARGMAX GUI
    logic signed [31:0] score_max;
    logic [3:0] score_digit;
    logic scores_valid;

    accelerator_top dut(
        .clk(clk), .rst_n(rst_n), .start(start), .pixels(pixels),
        .learn(1'b0), .format(1'b0), .label(4'd0),
        .learn_ok(learn_ok), .learn_fail(learn_fail),
        .busy(busy), .done(done), .digit(digit),
        .scores(scores), .score_max(score_max), .score_digit(score_digit), .scores_valid(scores_valid)
    );

    always #10 clk = ~clk;

    // catch the 10 logits in order d0..d9 (what argmax sees)
    integer logits [0:9];
    integer li = 0;
    always @(posedge clk) begin
        if (dut.valid_argmax === 1'b1) begin
            if (li < 10) logits[li] = dut.acc;
            li = li + 1;
        end
    end

    integer fd, r, k, d, lab, expd, cycles;
    integer exp_l [0:9];
    integer n_pass = 0, n_logit_bad = 0, n_total = 0;
    integer n_score_bad = 0, emax;
    reg [8*500-1:0] line;
    reg [8*256-1:0] s;
    logic bad;

    initial begin
        #55 rst_n = 1;
        #100;

        fd = $fopen("../work_python/training_Python/out16/test_vectors.txt", "r");
        if (fd == 0) begin
            $display("ERROR: can not open test_vectors.txt (run from work_quartus/)");
            $finish;
        end
        r = $fgets(line, fd);       // header

        if (scores_valid !== 1'b0) begin
            $display("FAIL scores_valid should be 0 before the first classification");
            n_score_bad = n_score_bad + 1;
        end

        while (!$feof(fd)) begin
            r = $fgets(line, fd);
            if (r == 0) break;
            r = $sscanf(line, "%s %d %d %d %d %d %d %d %d %d %d %d %d", s, lab, expd,
                        exp_l[0], exp_l[1], exp_l[2], exp_l[3], exp_l[4],
                        exp_l[5], exp_l[6], exp_l[7], exp_l[8], exp_l[9]);
            if (r != 13) continue;
            for (k = 0; k < 256; k++) pixels[k] = (s[8*(255-k) +: 8] == "1");

            li = 0;
            @(negedge clk) start = 1;
            @(negedge clk) start = 0;
            cycles = 1;
            while (done !== 1) begin @(negedge clk); cycles = cycles + 1; end

            bad = 0;
            if (li != 10) begin
                $display("FAIL image %0d: got %0d logits, expected 10", n_total, li);
                bad = 1;
            end
            for (d = 0; d < 10; d++) begin
                if (logits[d] != exp_l[d]) begin
                    if (n_logit_bad < 20)
                        $display("FAIL image %0d logit %0d = %0d (expected %0d)", n_total, d, logits[d], exp_l[d]);
                    n_logit_bad = n_logit_bad + 1;
                    bad = 1;
                end
            end
            if (digit != expd) begin
                $display("FAIL image %0d: digit %0d (expected %0d)", n_total, digit, expd);
                bad = 1;
            end
            // ARGMAX GUI: one cycle after done the scores must be the 10 logits
            @(negedge clk);
            emax = exp_l[0];
            for (d = 1; d < 10; d++) if (exp_l[d] > emax) emax = exp_l[d];
            for (d = 0; d < 10; d++)
                if ($signed(scores[32*d +: 32]) != exp_l[d]) begin
                    if (n_score_bad < 20)
                        $display("FAIL image %0d scores[%0d] = %0d (expected %0d)", n_total, d, $signed(scores[32*d +: 32]), exp_l[d]);
                    n_score_bad = n_score_bad + 1;
                    bad = 1;
                end
            if (score_max != emax || score_digit != expd || scores_valid !== 1'b1) begin
                $display("FAIL image %0d: score_max %0d (exp %0d) score_digit %0d (exp %0d) valid %b",
                         n_total, score_max, emax, score_digit, expd, scores_valid);
                n_score_bad = n_score_bad + 1;
                bad = 1;
            end

            if (!bad) n_pass = n_pass + 1;
            n_total = n_total + 1;
            @(negedge clk);
        end
        $fclose(fd);

        $display("cycles per image (start to done) = %0d", cycles);
        $display("logit mismatches = %0d", n_logit_bad);
        $display("scores (GUI) mismatches = %0d", n_score_bad);
        $display("PASS %0d/%0d (digit, 10 logits and 10 GUI scores equal to Python)", n_pass, n_total);
        if (n_pass == 50 && n_total == 50 && n_score_bad == 0) $display("ALL TESTS PASSED");
        else $display("TESTS FAILED");
        $finish;
    end

    initial begin
        #50ms;
        $display("TIMEOUT");
        $finish;
    end

endmodule
