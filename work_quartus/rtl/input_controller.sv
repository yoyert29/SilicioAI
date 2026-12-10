// Input controller: mouse + buttons -> clean orders for the pixel register.
//
//   - moves the cursor with the mouse (stays inside 640x480)
//   16x16:
//   - left button held over the grid  -> paint (cell under the cursor goes to 1)
//   - right button held over the grid -> erase (cell under the cursor goes to 0)
//     so you can drag to draw / erase, like a brush
//   - KEY2 -> clear (erase everything)
//   - KEY3 -> start (Classify)
//   cell_num = row*16 + col
//
// The grid math is the same as in vga_controller: cells of 30 px, grid starts at x = 80.

`default_nettype none
module input_controller(
    input wire logic clk,               // 50 MHz
    input wire logic rst_n,

    inout wire logic PS2_CLK,
    inout wire logic PS2_DAT,
    input wire logic key_clear_n,       // KEY2, active low
    input wire logic key_classify_n,    // KEY3, active low

    output logic paint,                 // 16x16: level, left button held inside the grid
    output logic erase,                 // 16x16: level, right button held inside the grid
    output logic [7:0] cell_num,        // 16x16: 0-255
    output logic clear,                 // 1 cycle pulse
    output logic start,                 // 1 cycle pulse
    output logic [9:0] cursor_x,
    output logic [9:0] cursor_y,
    output logic mouse_on               // for a LED: 1 when the mouse answered
);

    parameter GRID_X0 = 80;
    parameter CELL = 30;     // 16x16
    parameter N = 16;        // 16x16: cells per side
    parameter START_WAIT = 1000000;

    // ---------------- mouse ----------------
    logic signed [8:0] dx, dy;
    logic left, right, overflow, packet_valid;

    ps2_mouse #(.START_WAIT(START_WAIT)) u_ps2_mouse(
        .clk(clk),
        .rst_n(rst_n),
        .PS2_CLK(PS2_CLK),
        .PS2_DAT(PS2_DAT),
        .dx(dx),
        .dy(dy),
        .left(left),
        .right(right),
        .overflow(overflow),
        .packet_valid(packet_valid),
        .streaming(mouse_on)
    );

    // ---------------- cursor ----------------
    // Use 11 bit signed numbers so a move past the edge can be negative before we clamp it.
    logic signed [11:0] new_x, new_y;

    // mouse Y is positive going up, screen Y grows going down, so we subtract
    assign new_x = $signed({2'b00, cursor_x}) + dx;
    assign new_y = $signed({2'b00, cursor_y}) - dy;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            cursor_x <= 320;        // start in the middle of the screen
            cursor_y <= 240;
        end
        else if (packet_valid && !overflow) begin
            if (new_x < 0)          cursor_x <= 0;
            else if (new_x > 639)   cursor_x <= 639;
            else                    cursor_x <= new_x[9:0];

            if (new_y < 0)          cursor_y <= 0;
            else if (new_y > 479)   cursor_y <= 479;
            else                    cursor_y <= new_y[9:0];
        end
    end

    // ---------------- which cell is under the cursor? ----------------
    logic in_grid;
    logic [9:0] gx;
    logic [3:0] col, row;               // 16x16

    assign in_grid = (cursor_x >= GRID_X0) && (cursor_x < GRID_X0 + N*CELL) && (cursor_y < N*CELL);
    assign gx = cursor_x - GRID_X0;

    // 16x16: same loop as in vga_controller
    always_comb
    begin
        col = 0;
        row = 0;
        for (int k = 1; k < N; k++) begin
            if (gx >= k*CELL) col = k;
            if (cursor_y >= k*CELL) row = k;
        end
    end

    assign cell_num = {row, col};       // row*16 + col

    // ---------------- buttons of the mouse ----------------
    // 16x16: now we keep the state of the buttons (held or not), not the click edge.
    // It is updated with every packet, so while you drag with the button down
    // every cell the cursor passes over gets painted / erased.
    logic left_held, right_held;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            left_held <= 0;
            right_held <= 0;
        end
        else if (packet_valid) begin
            left_held <= left;
            right_held <= right;
        end
    end

    // ---------------- buttons ----------------
    // KEY is not synced to our clock: 2 flip-flops first, then look for the press.
    logic [1:0] clr_sync, cls_sync;
    logic clr_old, cls_old;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            clr_sync <= 2'b11;
            cls_sync <= 2'b11;
            clr_old <= 1;
            cls_old <= 1;
        end
        else begin
            clr_sync <= {clr_sync[0], key_clear_n};
            cls_sync <= {cls_sync[0], key_classify_n};
            clr_old <= clr_sync[1];
            cls_old <= cls_sync[1];
        end
    end

    // 16x16: paint / erase only inside the grid. If both buttons are held, erase wins.
    assign paint = left_held & in_grid & ~right_held;
    assign erase = right_held & in_grid;
    assign clear = clr_old & ~clr_sync[1];     // 16x16: only KEY2 clears now
    assign start = cls_old & ~cls_sync[1];

endmodule
`default_nettype wire
