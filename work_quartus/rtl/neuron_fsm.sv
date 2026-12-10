`default_nettype none

module neuron_fsm (
	input wire logic  				clk,
	input wire logic  				rst_n,
	input wire logic  				start,
	input wire logic [4:0]  		n,
	input wire logic 				layer,

	output logic  	[4:0]			b_addr,
	output logic [12:0] 			w_addr,      // 16x16: 32 neurons x 256 weights = 8192
	output logic [7:0] 				pix_idx,     // 16x16: 256 pixels
	output logic [4:0] 				h_addr,  // FIX: read address for h_ram in layer 2
	output logic 					load,
	output logic 					en,
	output logic 					done	
);


parameter IDLE = 3'd0, 
          BIAS = 3'd1,
			 RUN = 3'd2,
			 DRAIN1 = 3'd3,
			 DRAIN2 = 3'd4,
			 DONE = 3'd5;


	logic [2:0] state, next_state;
	logic [4:0] neuron; 
	logic [7:0] i;          // 16x16: counts up to 255
	logic [7:0] delay_1_i;   // 16x16
	logic [7:0] delay_2_i;   // 16x16	
	logic ask_bias; 
	logic ask_weight;
	logic delay_1_bias;
	logic delay_2_bias;
	logic delay_1_weight;
	logic delay_2_weight;


	always_ff @(posedge clk or negedge rst_n)
	begin: state_assignment
		if(!rst_n)
			state <= IDLE;
		else
			state <= next_state;
	end
/*
	always_ff @(posedge clk or negedge rst_n)
	begin: bias_wait
		if(!rst_n)
			ask_bias <= 0;
		else if ()
			ask_bias <= n;
	end
*/
 
	always_ff @(posedge clk or negedge rst_n)
	begin: save_neuron
		if (!rst_n)
			neuron <= 0;
		else if (state == IDLE && start)
			neuron <= n;
	end
	
	always_ff @(posedge clk or negedge rst_n)
	begin: pixel_counter // 16x16: 256 Run cycles in layer 1, 32 in layer 2
		if (!rst_n)
			i <= 0;
		else if (state == RUN)
			i <= i + 1;
		else
			i <= 0;
		end
	
	always_ff @(posedge clk or negedge rst_n)
	begin: wait_for_rom
		if (!rst_n) begin
			delay_1_bias <= 0;
			delay_2_bias <= 0;
			delay_1_weight <= 0;
			delay_2_weight <= 0;
			delay_1_i <= 0;
			delay_2_i <= 0;
		end
		else begin

			delay_1_bias <= ask_bias;
			delay_2_bias <= delay_1_bias; // delay_2_bias es LOAD
			delay_1_weight <= ask_weight;
			delay_2_weight <= delay_1_weight;
			delay_1_i <= i;
			delay_2_i <= delay_1_i;
		end
	end
	
	// 16 MAC: layer 1 reads w1_wide_rom (16 weights per word): address = {neuron, block of 16 pixels}
	//         layer 2 = neuron*32 + i (same as before)
	assign w_addr = (~layer) ? {4'b0, neuron, i[3:0]} : {4'b0, neuron[3:0], i[4:0]};
	
	//b1_rom bias_rom 
	always_comb 


	begin: next_state_logic

	next_state = state;
	ask_bias = 0;
	ask_weight = 0;
	done = 0;

	case(state)
		IDLE: begin
			if (start)
				next_state = BIAS;
			else
				next_state = IDLE;
		end
		BIAS: begin 
			ask_bias = 1;
			next_state = RUN;
		end

		RUN : begin 
			ask_weight = 1;
			// FIX: layer 2 has 10 neurons, but each one does 32 MACs (one per h), so it ends at i == 31
			// 16 MAC: layer 1 does 16 pixels per cycle, so 256 pixels end at i == 15
			if ((i == 15 && ~layer) || (i == 31 && layer)) begin
				next_state = DRAIN1;
			end
		end
		DRAIN1: begin 
			next_state = DRAIN2;

		end
		DRAIN2: begin 
			next_state = DONE;
		end

		DONE: begin 
			next_state = IDLE;
			done = 1;
		end
		default: next_state = IDLE;
	endcase

//		assign 
	end
	assign load = delay_2_bias;
	assign en = delay_2_weight;
	assign pix_idx = delay_2_i;    // 16 MAC: in layer 1 this is the block of 16 pixels (0-15)
	assign b_addr = neuron;
	// FIX: h_ram has the same 2 cycle latency as the ROMs, so it gets i at the same
	// time as w_addr. That way h[i] and its weight reach the MAC in the same cycle.
	assign h_addr = i[4:0];
	
endmodule