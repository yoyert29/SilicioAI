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
    output logic valid_argmax,
    output logic sequencer_done
);

    // States
    typedef enum logic [1:0] {
        idle,
        run_neuron_layer_1,
        run_neuron_layer_2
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
    logic next_sequencer_done;

    always_ff @(posedge clk, negedge rst_n) begin
        if (rst_n == 0) begin
            n <= 5'b0;
            h_ram_address <= 5'b0;
            h_ram_wren <= 1'b0;          // FIX: h_ram_wren had no driver
            neuron_layer <= 1'b0;
            start_fsm <= 1'b0;
            start_argmax <= 1'b0;
            valid_argmax <= 1'b0;
            sequencer_done <= 1'b0;

            current_state <= idle;

        end else begin 
            n <= next_n;
            h_ram_address <= next_h_ram_address;
            h_ram_wren <= next_h_ram_wren;
            neuron_layer <= next_neuron_layer;
            start_fsm <= next_start_fsm;
            start_argmax <= next_start_argmax;
            valid_argmax <= next_valid_argmax;
            sequencer_done <= next_sequencer_done;

            current_state <= next_state;
        end

    end

    always_comb begin
        next_n = n;
        next_h_ram_address = h_ram_address;
        next_neuron_layer = neuron_layer;

        // FIX: these are pulses (1 cycle), so they go back to 0 by default
        next_start_fsm = 0;
        next_h_ram_wren = 0;
        next_start_argmax = 0;
        next_valid_argmax = 0;
        next_sequencer_done = 0;

        next_state = current_state;

        case(current_state)
            idle: begin
                next_n = 5'b0;
                next_h_ram_address = 5'b0;
                next_neuron_layer = 0;

                if (start_process == 1) begin
                    next_state = run_neuron_layer_1;
                    next_start_fsm = 1;
                end

            end

            run_neuron_layer_1: begin
                if (fsm_done == 1) begin
                    // FIX: save h of this neuron in h_ram at address n
                    next_h_ram_wren = 1;
                    next_h_ram_address = n;

                    // FIX: n is 5 bits, so it never reaches 32. The last neuron is 31.
                    if (n == 31) begin
                        next_state = run_neuron_layer_2;
                        next_neuron_layer = 1;
                        next_n = 0;
                        next_start_fsm = 1;     // FIX: start the first neuron of layer 2
                        next_start_argmax = 1;
                    end else begin
                        next_n = n + 1;
                        next_start_fsm = 1;
                    end

                end

            end

            run_neuron_layer_2: begin
                if (fsm_done == 1) begin
                    next_valid_argmax = 1;

                    // FIX: the last digit is 9 (n goes 0..9)
                    if (n == 9) begin
                        next_state = idle;
                        next_sequencer_done = 1;   // FIX: was never set to 1
                    end else begin
                        next_n = n + 1;            // FIX: n was never incremented in layer 2
                        next_start_fsm = 1;        // FIX: start the next digit neuron
                    end

                end

            end 

            default: next_state = idle;

        endcase

    end


endmodule
