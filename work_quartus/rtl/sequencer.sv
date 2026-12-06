`default_nettype none
module sequencer(
    input wire logic clk,
    input wire logic rst_n,
    input wire logic start_process,
    input wire fsm_done,

    output logic [4:0] n,
    output logic start_fsm,
    output logic [4:0] h_ram_address ,
    output logic h_ram_wren,
    output logic neuron_layer,
    output logic start_argmax,
    output logic valid_argmax
);

    // States
    typedef enum logic [1:0] {
        idle,
        run_neuron,
        done_process
    } statetype;

    statetype current_state, next_state;

    // output logic port drivers
    logic [4:0] next_n;
    logic [4:0] next_h_ram_address;
    logic next_start_fsm;
    logic next_h_ram_wren;
    logic next_neuron_layer;
    logic next_start_argmax;
    logic next_valid_argmax;

    always_ff @(posedge clk, negedge rst_n) begin
        if (rst_n == 0) begin
            n <= 5'b0;
            h_ram_address <= 5'b0;
            neuron_layer <= 1'b0;
            start_fsm <= 1'b0;
            start_argmax <= 1'b0;
            valid_argmax <= 1'b0;

            current_state <= idle;

        end else begin 
            n <= next_n;
            h_ram_address <= next_h_ram_address;
            neuron_layer <= next_neuron_layer;
            start_fsm <= next_start_fsm;
            start_argmax <= next_start_argmax;
            valid_argmax <= next_valid_argmax;

            current_state <= next_state;
        end

    end

    always_comb begin
        next_n = n;
        next_h_ram_address = h_ram_address;
        next_neuron_layer = neuron_layer;
        next_start_fsm = start_fsm;
        next_start_argmax = start_argmax;
        next_valid_argmax = valid_argmax;

        next_state = current_state;

        case(current_state)
            idle: begin
                next_n = 5'b0;
                next_h_ram_address = 5'b0;
                next_neuron_layer = 0;
                next_start_fsm = 0;
                next_start_argmax = 0;
                next_valid_argmax = 0;

                if (start_process == 1) begin
                    next_state = run_neuron;
                    next_start_fsm = 1;
                end

            end

            run_neuron: begin
                next_start_fsm = 0;
                next_valid_argmax = 0; 

                if (fsm_done == 1) begin
                    next_n = n + 1;
                    next_start_fsm = 1;
                    next_h_ram_address = h_ram_address + 1;

                    if ((neuron_layer == 0) && (n == 31)) begin
                        next_neuron_layer = 1;
                        next_n = 0;
                        next_h_ram_address = 0;
                        next_start_argmax = 1;
                    
                    end else if (neuron_layer == 1) begin
                        next_valid_argmax = 1;

                        if (n == 9) begin
                            next_valid_argmax = 0;
                            next_state = done_process;
                        end
                    end 

                end

            end
            
            done_process: begin

            end

        endcase

    end


endmodule