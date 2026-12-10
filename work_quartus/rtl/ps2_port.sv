// PS/2 port: receives and sends bytes on PS2_CLK / PS2_DAT.
//
// The mouse makes its own slow clock (10-16.7 kHz), so PS2_CLK is NOT used as a clock.
// It goes through 2 flip-flops (synchronizer) and a small filter, and we look for its
// falling edge in our 50 MHz logic.
//
// Frame (11 bits): start (0), 8 data bits (LSB first), odd parity, stop (1).
//
// Both lines are open drain: we only pull them to 0, or let them float ('z').
// The board has pull-up resistors, so floating reads as 1.

`default_nettype none
module ps2_port(
    input wire logic clk,           // 50 MHz
    input wire logic rst_n,

    inout wire logic PS2_CLK,
    inout wire logic PS2_DAT,

    // receive
    output logic [7:0] rx_byte,
    output logic rx_valid,          // 1 cycle pulse when a good byte arrived

    // send (host -> mouse)
    input wire logic [7:0] tx_byte,
    input wire logic tx_start,      // 1 cycle pulse
    output logic tx_busy
);

    parameter CLK_LOW_TIME = 6000;      // 120 us at 50 MHz (spec asks at least 100 us)
    parameter TIMEOUT = 100000;         // 2 ms with no clock edge -> start over

    // ---------------- open drain outputs ----------------
    logic clk_low, dat_low;             // 1 = we pull the line to 0
    assign PS2_CLK = clk_low ? 1'b0 : 1'bz;
    assign PS2_DAT = dat_low ? 1'b0 : 1'bz;

    // ---------------- synchronizer + filter ----------------
    logic [1:0] clk_sync, dat_sync;
    logic [7:0] clk_hist;
    logic clk_f, clk_f_old;
    logic fall;
    logic dat_in;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            clk_sync <= 2'b11;
            dat_sync <= 2'b11;
            clk_hist <= 8'hFF;
            clk_f <= 1;
            clk_f_old <= 1;
        end
        else begin
            clk_sync <= {clk_sync[0], PS2_CLK};
            dat_sync <= {dat_sync[0], PS2_DAT};
            clk_hist <= {clk_hist[6:0], clk_sync[1]};
            // only change when the line was the same for 8 cycles (removes glitches)
            if (clk_hist == 8'h00)      clk_f <= 0;
            else if (clk_hist == 8'hFF) clk_f <= 1;
            clk_f_old <= clk_f;
        end
    end

    assign fall = clk_f_old & ~clk_f;
    assign dat_in = dat_sync[1];

    // ---------------- receive ----------------
    logic [10:0] rx_shift;
    logic [3:0] rx_count;
    logic [16:0] idle_count;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            rx_shift <= 0;
            rx_count <= 0;
            rx_byte <= 0;
            rx_valid <= 0;
            idle_count <= 0;
        end
        else begin
            rx_valid <= 0;

            if (tx_busy) begin
                rx_count <= 0;
                idle_count <= 0;
            end
            else if (fall) begin
                idle_count <= 0;
                // bits arrive LSB first, so shift in from the top
                rx_shift <= {dat_in, rx_shift[10:1]};

                if (rx_count == 10) begin
                    rx_count <= 0;
                    // before this last shift: rx_shift[10] = parity, [9:2] = data, [1] = start, and dat_in = stop
                    // check: start = 0, stop = 1, odd parity
                    if (rx_shift[1] == 0 && dat_in == 1 && (^rx_shift[10:2]) == 1) begin
                        rx_byte <= rx_shift[9:2];
                        rx_valid <= 1;
                    end
                end
                else
                    rx_count <= rx_count + 1;
            end
            else if (rx_count != 0) begin
                // a frame that stops in the middle is thrown away
                if (idle_count == TIMEOUT) begin
                    rx_count <= 0;
                    idle_count <= 0;
                end
                else
                    idle_count <= idle_count + 1;
            end
        end
    end

    // ---------------- send ----------------
    // 1. pull clock low for 120 us (tells the mouse "I want to talk")
    // 2. pull data low (start bit) and let the clock go
    // 3. the mouse makes the clock. On each falling edge we put the next bit:
    //    edges 1-8 data, 9 parity, 10 stop (let data go), 11 the mouse answers with ACK
    typedef enum logic [1:0] {
        TX_IDLE,
        TX_CLK_LOW,
        TX_BITS
    } tx_state_t;

    tx_state_t tx_state;
    logic [12:0] tx_timer;
    logic [3:0] tx_edges;
    logic [8:0] tx_data;            // {parity, data}

    assign tx_busy = (tx_state != TX_IDLE);

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            tx_state <= TX_IDLE;
            tx_timer <= 0;
            tx_edges <= 0;
            tx_data <= 0;
            clk_low <= 0;
            dat_low <= 0;
        end
        else begin
            case (tx_state)
                TX_IDLE: begin
                    clk_low <= 0;
                    dat_low <= 0;
                    if (tx_start) begin
                        tx_data <= {~(^tx_byte), tx_byte};   // odd parity
                        tx_timer <= 0;
                        clk_low <= 1;
                        tx_state <= TX_CLK_LOW;
                    end
                end

                TX_CLK_LOW: begin
                    tx_timer <= tx_timer + 1;
                    if (tx_timer == CLK_LOW_TIME - 200)
                        dat_low <= 1;                   // start bit
                    if (tx_timer == CLK_LOW_TIME) begin
                        clk_low <= 0;                   // let the mouse drive the clock
                        tx_edges <= 0;
                        tx_state <= TX_BITS;
                    end
                end

                TX_BITS: begin
                    if (fall) begin
                        tx_edges <= tx_edges + 1;
                        if (tx_edges < 9) begin
                            // data bits and parity: pull low for 0, float for 1
                            dat_low <= ~tx_data[tx_edges];
                        end
                        else if (tx_edges == 9) begin
                            dat_low <= 0;                // stop bit
                        end
                        else begin
                            tx_state <= TX_IDLE;         // edge 11: ACK from the mouse, done
                        end
                    end
                end

                default: tx_state <= TX_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
