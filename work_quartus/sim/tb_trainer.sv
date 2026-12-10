// Testbench for train mode (accelerator_top + trainer), 16x16 version.
// 1. Runs the 50 test vectors of out16: the digit must match Python (50/50).
// 2. Takes the first vector where Python is wrong (label != expected) and teaches it its label.
//    If Python gets all 50 right (the USPS + MNIST model does), it takes the vector where
//    Python is least sure (smallest gap between the best and second logit) and teaches it
//    its second choice. That is what happens on the board when a drawing is almost right.
// 3. Checks learn_ok = 1 and that the vector now gives the taught digit.
// 4. Formats and checks that the 50 vectors match Python again (50/50),
//    and that the taught vector is back to Python's answer.
// Run it from work_quartus/ so the .mif/.hex paths work.
`timescale 1ns/1ps
module tb_trainer;

    logic clk = 0, rst_n = 0, start = 0, learn = 0, format = 0;
    logic [3:0] label = 0;
    logic [255:0] pixels = '0;      // 16x16
    logic busy, done, learn_ok, learn_fail;
    logic [3:0] digit;
    integer errors = 0;

    accelerator_top dut(
        .clk(clk), .rst_n(rst_n), .start(start), .pixels(pixels),
        .learn(learn), .format(format), .label(label),
        .learn_ok(learn_ok), .learn_fail(learn_fail),
        .busy(busy), .done(done), .digit(digit),
        .scores(), .score_max(), .score_digit(), .scores_valid()     // ARGMAX GUI: not checked here
    );

    always #10 clk = ~clk;

    task check(input string name, input integer got, input integer expected);
        if (got == expected) $display("PASS %s = %0d", name, got);
        else begin $display("FAIL %s = %0d (expected %0d)", name, got, expected); errors = errors + 1; end
    endtask

    // 16x16: char k of the string -> pixels[k] (row 0 first, like test_vectors.txt)
    task set_image(input [8*256-1:0] s);
        integer k;
        for (k = 0; k < 256; k = k + 1) pixels[k] = (s[8*(255-k) +: 8] == "1");
    endtask

    task classify();
        @(negedge clk) start = 1; @(negedge clk) start = 0;
        @(negedge clk);
        while (busy) @(negedge clk);
    endtask

    task teach(input [3:0] l);
        @(negedge clk) label = l; learn = 1; @(negedge clk) learn = 0;
        @(negedge clk);
        while (busy) @(negedge clk);
    endtask

    // the 50 vectors are kept in memory
    reg [8*256-1:0] img [0:49];
    integer lab_v [0:49], exp_v [0:49];

    integer fd, r, k, n_label, n_python, first_bad, teach_label;
    reg [8*500-1:0] line;
    reg [8*256-1:0] s;
    integer lab, expd;
    integer lg [0:9];
    integer gap_v [0:49], second_v [0:49];
    integer d, best_d, sec_d;

    task load_vectors();
        fd = $fopen("../work_python/training_Python/out16/test_vectors.txt", "r");
        r = $fgets(line, fd);
        for (k = 0; k < 50; k = k + 1) begin
            r = $fgets(line, fd);
            r = $sscanf(line, "%s %d %d %d %d %d %d %d %d %d %d %d %d", s, lab, expd,
                        lg[0], lg[1], lg[2], lg[3], lg[4], lg[5], lg[6], lg[7], lg[8], lg[9]);
            img[k] = s; lab_v[k] = lab; exp_v[k] = expd;
            // second choice of Python and how far it is from the first
            best_d = expd; sec_d = (expd == 0) ? 1 : 0;
            for (d = 0; d < 10; d = d + 1)
                if (d != best_d && lg[d] > lg[sec_d]) sec_d = d;
            second_v[k] = sec_d; gap_v[k] = lg[best_d] - lg[sec_d];
        end
        $fclose(fd);
    endtask

    // run the 50 vectors: count how many match the label, and how many match Python
    task run_vectors();
        n_label = 0; n_python = 0;
        for (k = 0; k < 50; k = k + 1) begin
            set_image(img[k]);
            classify();
            if (digit == lab_v[k]) n_label = n_label + 1;
            if (digit == exp_v[k]) n_python = n_python + 1;
        end
    endtask

    initial begin
        #55 rst_n = 1;
        load_vectors();

        run_vectors();
        check("before learning: matches Python", n_python, 50);
        $display("      before learning: %0d / 50 match the label", n_label);

        // first vector where Python is wrong
        first_bad = -1;
        for (k = 0; k < 50; k = k + 1)
            if (first_bad < 0 && lab_v[k] != exp_v[k]) first_bad = k;
        if (first_bad >= 0) begin
            teach_label = lab_v[first_bad];
            $display("      first vector where Python is wrong: %0d (label %0d, Python says %0d)",
                     first_bad, lab_v[first_bad], exp_v[first_bad]);
        end else begin
            first_bad = 0;
            for (k = 1; k < 50; k = k + 1)
                if (gap_v[k] < gap_v[first_bad]) first_bad = k;
            teach_label = second_v[first_bad];
            $display("      Python gets all 50 right: teaching vector %0d (Python says %0d, gap %0d) its second choice %0d",
                     first_bad, exp_v[first_bad], gap_v[first_bad], teach_label);
        end

        set_image(img[first_bad]);
        classify();
        check("vector before learning (Python answer)", digit, exp_v[first_bad]);
        teach(teach_label);
        check("learn_ok after teaching", learn_ok, 1);
        check("learn_fail after teaching", learn_fail, 0);
        classify();
        check("vector after learning (taught digit)", digit, teach_label);

        run_vectors();
        $display("      after learning: %0d / 50 match the label, %0d / 50 match Python", n_label, n_python);

        // format: back to the original weights
        @(negedge clk) format = 1; @(negedge clk) format = 0;
        @(negedge clk); while (busy) @(negedge clk);
        run_vectors();
        check("after format: matches Python again", n_python, 50);
        set_image(img[first_bad]);
        classify();
        check("taught vector after format (back to Python answer)", digit, exp_v[first_bad]);

        if (errors == 0) $display("ALL TESTS PASSED");
        else $display("%0d TESTS FAILED", errors);
        $finish;
    end

endmodule
