//Testbench of neuron
`timescale 1ns/1ps
`default_nettype none

module tb_neuron;
    import nn_params_pkg::*;

    logic clk;
    logic rst_n;
    logic start;
    logic [4:0] n;
    logic done;
    logic signed [31:0] acc;
    logic [7:0] h;

    localparam string IMG0 = "0011110000100000001000000011110000000110000001000110010000111000"

    
