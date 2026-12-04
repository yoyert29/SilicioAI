//Testbench de argmax
`timescale 1ns/1ps
`default_nettype none

module tb_argmax;
	//import nn_params_pkg::*;
	
	logic signed [31:0] acc2;
	logic valid;
	logic clk;
	logic reset_L;
	logic start;
	logic [3:0] digit;
	logic valid_out;
	
	int pass_count = 0;
	int fail_count = 0;
	
	argmax dut (
		.acc2(acc2), 
		.valid(valid), 
		.clk(clk),
		.reset_L(reset_L),
		.start(start),
		.digit(digit),
		.valid_out(valid_out)
	);
	
	// Clock: 20 ns period (50 MHz)
	initial begin
		clk = 1'b0;
		forever #10ns clk = ~clk;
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
			$display("FAIL %-14s got %0d, expected %0d (t=%0t)", name, got, expected, $time);
			
		end
	endtask
	
	// Reusable transaction: start, send 10 values, check result
	task automatic run_case(
		input string name,
		input logic signed [31:0] v [10]
		);
	
		int expected_digit = 0;
		logic signed [31:0] max_val = v[0];
		
		@(negedge clk) start = 1;
		@(negedge clk) start = 0;
		check({name, " valid_out=0"}, valid_out, 0);
		
		foreach (v[i]) begin
			@(negedge clk);
			acc2 = v[i];
			valid = 1;
			
			if (v[i] > max_val) begin
				max_val = v[i];
				expected_digit = i;
			end
				
		end
		
		@(negedge clk) valid = 0;
		check({name, " digit"}, digit, expected_digit);
		check({name, " valid_out=1"}, valid_out, 1);
	
	endtask
	
	// Test sequence
	initial begin
		$timeformat(-9, 0, " ns", 0);
		acc2 = 0;
		valid = 0;
		start = 0;
		reset_L = 1;
		
		repeat (2) @(negedge clk);
		reset_L = 0;
		repeat (2)  @(negedge clk);
		reset_L = 1;
		repeat (2) @(negedge clk);
		
		check("after reset", valid_out, 0);
		
		run_case("max at 4", 		'{5, 5, 5, 5, 50, 5, 5, 5, 5, 5});
		run_case("tie 2 and 7", 	'{1, 2, 9, 3, 4, 5, 6, 9, 0, 0});
		run_case("all negative", 	'{-50, -40, -30, -20, -10, -11, -60, -70, -80, -90});
		run_case("max at 9", 		'{0, 0, 0, 0, 0, 0, 0, 0, 0, 1});
		run_case("max at 0", 		'{1, -1, -2, -3, -4, -5, -6, -7, -8, -9});
		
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