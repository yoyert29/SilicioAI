// Testbench of neuron (layer 1), 16x16 version.
// 16x16: reads all 1600 lines of out16/neuron_vectors.txt (50 images x 32 neurons)
// and checks acc and h of every neuron against Python.
// Line format: 256 bits (row 0 first)  image  neuron  acc1  h
// Run it from work_quartus/ so the ../work_python/... path works.
`timescale 1ns/1ps
`default_nettype none

module tb_neuron;

    logic clk;
    logic rst_n;
    logic start;
    logic [4:0] n;
    logic [255:0] pixels;           // 16x16
    logic done;
    logic signed [31:0] acc;
    logic [7:0] h;
    logic [7:0] w2_q;
    logic [4:0] h_addr;

    int pass_count = 0;
    int fail_count = 0;
    int cycles_last = 0;

    accelerator_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .n(n),
        .layer(1'b0),               // only layer 1 here
        .pixels(pixels),
        .h_in(8'sd0),
        .t_own(1'b0),
        .t_addr(9'd0),
        .t_we(1'b0),
        .t_data(8'd0),
        .w2_q(w2_q),
        .acc(acc),
        .h(h),
        .h_addr(h_addr),
        .done(done)
    );

    // Clock: 20ns period (50MHz)
    initial begin
        clk = 1'b0;
        forever #10ns clk = ~clk;
    end

    // start, wait for done, return how many cycles it took
    task automatic run_neuron(input logic [4:0] neuron_ID, output int cycles);
        cycles = 0;
        n = neuron_ID;
        @(negedge clk) start = 1;
        @(negedge clk) start = 0;
        cycles = 1;
        while (done !== 1 && cycles < 2000) begin
            @(negedge clk);
            cycles++;
        end
    endtask

    integer fd, r, img, neu, exp_acc, exp_h, k;
    reg [8*400-1:0] line;
    reg [8*256-1:0] s;

    initial begin
        $timeformat(-9, 0, " ns", 0);
        start = 0;
        rst_n = 1;
        n = 5'b0;
        pixels = '0;

        repeat (2) @(negedge clk);
        rst_n = 0;
        repeat (2) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        fd = $fopen("../work_python/training_Python/out16/neuron_vectors.txt", "r");
        if (fd == 0) begin
            $display("ERROR: can not open neuron_vectors.txt (run from work_quartus/)");
            $finish;
        end
        r = $fgets(line, fd);       // header

        while (!$feof(fd)) begin
            r = $fgets(line, fd);
            if (r == 0) break;
            r = $sscanf(line, "%s %d %d %d %d", s, img, neu, exp_acc, exp_h);
            if (r != 5) continue;

            // char k of the string -> pixels[k]
            for (k = 0; k < 256; k++)
                pixels[k] = (s[8*(255-k) +: 8] == "1");

            run_neuron(neu[4:0], cycles_last);

            if (done === 1 && acc === exp_acc && h === exp_h[7:0])
                pass_count++;
            else begin
                fail_count++;
                if (fail_count <= 20)
                    $display("FAIL image %0d neuron %0d: acc %0d (expected %0d), h %0d (expected %0d), done=%b",
                             img, neu, acc, exp_acc, h, exp_h, done);
            end
            @(negedge clk);
        end
        $fclose(fd);

        $display("cycles per neuron (start to done) = %0d", cycles_last);
        $display("%0d / %0d neurons match Python (%0d fails)", pass_count, pass_count + fail_count, fail_count);
        if (fail_count == 0 && pass_count == 1600) $display("ALL TESTS PASSED");
        else $display("TESTS FAILED");
        $finish;
    end

    // Watchdog: stop if the test hangs
    initial begin
        #20ms;
        $display("TIMEOUT");
        $finish;
    end

endmodule
