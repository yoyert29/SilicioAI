//Testbench of neuron
`timescale 1ns/1ps
`default_nettype none

module tb_neuron;
    import nn_params_pkg::*;

    logic clk;
    logic rst_n;
    logic start;
    logic [4:0] n;
    logic [63:0] pixels;
    logic done;
    logic signed [31:0] acc;
    logic [7:0] h;

    int pass_count = 0;
    int fail_count = 0;

    localparam string IMG0 = "0011110000100000001000000011110000000110000001000110010000111000";

    accelerator_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .n(n),
        .pixels(pixels),
        .done(done),
        .acc(acc),
        .h(h)
    );

    // Clock: 20ns period (50MHz)
    initial begin
        clk = 1'b0;
        forever #10ns clk = ~clk;
    end

    // Load the image in pixels
    initial begin
        for (int i = 0; i < 64; i++) begin
            pixels[i] = (IMG0[i] == "1");
        end
    end

    // Reusable check
    task automatic check(
        input string name,
        input logic signed [31:0] got,
        input logic signed [31:0] expected
    );

        if (got === expected) begin
            pass_count++;
            $display("PASS %-14s got %0d", name, got);

        end else begin 
            fail_count++;
            $display("FAIL %-24s got %0d, expected %0d (t=%0t)", name, got, expected, $time);

        end
    endtask

    // Reusable transaction: start, wait for done, check result
    task automatic run_case(
        input string name,
        input logic [4:0] neuron_ID,
        input logic signed [31:0] expected_acc,
        input logic [7:0] expected_h
    );

        int cycles = 0;

        n = neuron_ID;

        @(negedge clk) start = 1;
        cycles += 1;

        @(negedge clk) start = 0;
        cycles += 1;
        check({name, " done=0"}, done, 0);

        while (done !== 1 && cycles < 1000) begin
            @(negedge clk);
            cycles += 1;
        end

        check({name, " done=1"}, done, 1);
        check({name, " acc"}, acc, expected_acc);
        check({name, " h"}, h, expected_h);
        $display("INFO %-24s cycles= %0d", name, cycles);

    endtask

    // Test sequence
    initial begin
        $timeformat(-9, 0, " ns", 0);
        start = 0;
        rst_n = 1;
        n = 5'b0;

        repeat (2) @(negedge clk);
        rst_n = 0;
        repeat (2) @(negedge clk);
        rst_n = 1;
        repeat (2) @(negedge clk);

        check("after reset", done, 0);

        //First five neurons of image 0
        run_case("Image 0, Neuron 0", 0, -240, 0);
        run_case("Image 0, Neuron 1", 1, -12, 0);
        run_case("Image 0, Neuron 2", 2, 32, 6);
        run_case("Image 0, Neuron 3", 3, 45, 9);
        run_case("Image 0, Neuron 4", 4, 111, 23);

        //Last five neurons of image 0
        run_case("Image 0, Neuron 27", 27, -41, 0);
        run_case("Image 0, Neuron 28", 28, 96, 19);
        run_case("Image 0, Neuron 29", 29, -193, 0);
        run_case("Image 0, Neuron 30", 30, 23, 4);
        run_case("Image 0, Neuron 31", 31, 40, 8);

        $display("There were %0d fails and %0d tests passed", fail_count, pass_count);
        $finish;
    end

    // Watchdog: stop if the test hangs
    initial begin
        #100us;
        $display("TIMEOUT");
        $finish;
    end

endmodule