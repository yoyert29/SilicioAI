// VGA timing for 640x480 at 60 Hz.
// Runs on the 50 MHz clock, but the counters only move when tick = 1
// (every other cycle), so the pixel rate is 25 MHz.
//
//              visible   front porch   sync   back porch   total
// horizontal     640         16         96        48        800
// vertical       480         10          2        33        525
//
// hsync and vsync are active low.

`default_nettype none
module vga_timing(
    input wire logic clk,
    input wire logic rst_n,
    input wire logic tick,          // 25 MHz enable

    output logic [9:0] x,           // 0-799 (visible 0-639)
    output logic [9:0] y,           // 0-524 (visible 0-479)
    output logic hsync,
    output logic vsync,
    output logic video_on
);

    parameter H_VISIBLE = 640, H_FRONT = 16, H_SYNC = 96, H_BACK = 48;
    parameter V_VISIBLE = 480, V_FRONT = 10, V_SYNC = 2,  V_BACK = 33;
    parameter H_TOTAL = H_VISIBLE + H_FRONT + H_SYNC + H_BACK;  // 800
    parameter V_TOTAL = V_VISIBLE + V_FRONT + V_SYNC + V_BACK;  // 525

    // Horizontal counter: 0 to 799, then back to 0
    // Vertical counter: moves one line every time the horizontal one wraps
    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            x <= 0;
            y <= 0;
        end
        else if (tick) begin
            if (x == H_TOTAL - 1) begin
                x <= 0;
                if (y == V_TOTAL - 1)
                    y <= 0;
                else
                    y <= y + 1;
            end
            else
                x <= x + 1;
        end
    end

    // hsync is 0 from 656 to 751, vsync is 0 on lines 490 and 491
    assign hsync = ~((x >= H_VISIBLE + H_FRONT) && (x < H_VISIBLE + H_FRONT + H_SYNC));
    assign vsync = ~((y >= V_VISIBLE + V_FRONT) && (y < V_VISIBLE + V_FRONT + V_SYNC));
    assign video_on = (x < H_VISIBLE) && (y < V_VISIBLE);

endmodule
`default_nettype wire
