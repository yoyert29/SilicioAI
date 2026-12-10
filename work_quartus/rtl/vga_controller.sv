// VGA controller: draws the 16x16 grid, the painted cells and the mouse cursor.
//
// Screen layout (640x480):
//   16x16: cells are 30x30, so the grid is still 480x480 and uses the full height.
//   it starts at x = 80, so it is centered (80 px free on each side).
//   ARGMAX GUI: the free sides show the result of the last classification:
//     left  (x 0-79):    10 rows of 48 px, digit 0 on top: small 7-segment label + bar.
//                        The winner's bar is full (50 px), the others are shorter by how
//                        far behind the winner they are (see logit_bars.sv).
//     right (x 560-639): the winning digit, big (50x90 px, 7 segments).
//   Winner in white, the rest gray. Nothing is drawn before the first classification.
//
// Clock: everything runs on CLOCK_50. VGA_CLK is CLOCK_50 divided by 2 (25 MHz).
// The colors change on the falling edge of VGA_CLK, so they are stable
// when the DAC (ADV7123) reads them on the rising edge.

`default_nettype none
module vga_controller(
    input wire logic clk,               // 50 MHz
    input wire logic rst_n,
    input wire logic [255:0] pixels,    // 16x16: from the pixel register
    input wire logic [9:0] cursor_x,    // mouse position in screen pixels (0-639)
    input wire logic [9:0] cursor_y,    // (0-479)
    input wire logic gui_valid,         // ARGMAX GUI: 1 after the first classification
    input wire logic [3:0] gui_digit,   // ARGMAX GUI: winning digit
    input wire logic [59:0] bar_len,    // ARGMAX GUI: bar d = bits [6d+5:6d], 0-50 px

    output logic [7:0] VGA_R,
    output logic [7:0] VGA_G,
    output logic [7:0] VGA_B,
    output logic VGA_HS,
    output logic VGA_VS,
    output logic VGA_BLANK_N,
    output logic VGA_SYNC_N,
    output logic VGA_CLK
);

    parameter GRID_X0 = 80;     // left edge of the grid
    parameter CELL = 30;        // 16x16: cell size in pixels
    parameter N = 16;           // 16x16: cells per side
    parameter LINE = 2;         // grid line thickness

    // ---------------- 25 MHz ----------------
    logic vga_clk_reg;
    logic tick;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n)
            vga_clk_reg <= 0;
        else
            vga_clk_reg <= ~vga_clk_reg;
    end

    // tick = 1 on the cycles where VGA_CLK is about to fall
    assign tick = vga_clk_reg;
    assign VGA_CLK = vga_clk_reg;

    // ---------------- timing ----------------
    logic [9:0] x, y;
    logic hsync, vsync, video_on;

    vga_timing u_vga_timing(
        .clk(clk),
        .rst_n(rst_n),
        .tick(tick),
        .x(x),
        .y(y),
        .hsync(hsync),
        .vsync(vsync),
        .video_on(video_on)
    );

    // ---------------- where am I in the grid? ----------------
    logic in_grid;
    logic [9:0] gx;             // x inside the grid (0-479)
    logic [3:0] col, row;       // 16x16: 0-15
    logic [9:0] sub_x, sub_y;   // position inside the cell (0-29)
    logic on_line;
    logic painted;
    logic on_cursor;

    assign in_grid = (x >= GRID_X0) && (x < GRID_X0 + N*CELL) && (y < N*CELL);
    assign gx = x - GRID_X0;

    // Column and row without a divider: just compare against the cell edges
    // 16x16: with 16 cells a loop is shorter than 16 if/else (it makes the same comparators)
    always_comb
    begin
        col = 0;
        row = 0;
        for (int k = 1; k < N; k++) begin
            if (gx >= k*CELL) col = k;
            if (y >= k*CELL) row = k;
        end
    end

    // position inside the cell (multiply by a constant is cheap, divide is not)
    assign sub_x = gx - col * CELL;
    assign sub_y = y - row * CELL;

    // grid lines: first LINE pixels of each cell, plus the right and bottom border
    assign on_line = (sub_x < LINE) || (sub_y < LINE) ||
                     (gx >= N*CELL - LINE) || (y >= N*CELL - LINE);   // 16x16

    // cell number = row*16 + col, same as {row, col} (16x16)
    assign painted = pixels[{row, col}];

    // cursor: 7x7 square centered on (cursor_x, cursor_y)
    assign on_cursor = (x + 3 >= cursor_x) && (x <= cursor_x + 3) &&
                       (y + 3 >= cursor_y) && (y <= cursor_y + 3);

    // ---------------- ARGMAX GUI ----------------
    parameter ROW_H = 48;                       // left panel: 10 rows of 48 px
    parameter LBL_X = 6, LBL_Y = 13;            // small label: 12x22 px
    parameter BAR_X = 24, BAR_Y = 16, BAR_H = 16;
    parameter BIG_X = 575, BIG_Y = 195;         // big digit: 50x90 px, centered in 560-639

    logic [3:0] grow;           // row of the left panel = digit 0-9
    logic [9:0] ry;             // y inside the row (0-47)
    logic [5:0] blen;
    logic in_left, lbl_raw, lbl_on, bar_on, big_raw, big_on, winner_row;
    logic [9:0] lbl_lx, lbl_ly, big_lx, big_ly;     // position inside each digit box

    always_comb
    begin
        grow = 0;
        for (int k = 1; k < 10; k++)
            if (y >= k*ROW_H) grow = k;
    end
    assign ry = y - grow * ROW_H;
    assign in_left = (x < GRID_X0);
    assign blen = bar_len[grow*6 +: 6];
    assign winner_row = (grow == gui_digit);
    assign lbl_lx = x - LBL_X;
    assign lbl_ly = ry - LBL_Y;
    assign big_lx = x - BIG_X;
    assign big_ly = y - BIG_Y;

    seg7_shape #(.W(12), .H(22), .T(3)) u_small_digit(
        .lx(lbl_lx), .ly(lbl_ly), .digit(grow), .on(lbl_raw));
    assign lbl_on = in_left && (x >= LBL_X) && (ry >= LBL_Y) && lbl_raw;

    assign bar_on = in_left && (x >= BAR_X) && (x < BAR_X + blen) &&
                    (ry >= BAR_Y) && (ry < BAR_Y + BAR_H);

    seg7_shape #(.W(50), .H(90), .T(8)) u_big_digit(
        .lx(big_lx), .ly(big_ly), .digit(gui_digit), .on(big_raw));
    assign big_on = (x >= BIG_X) && (y >= BIG_Y) && big_raw;

    // ---------------- color of this pixel ----------------
    logic [23:0] color;

    always_comb
    begin
        if (!video_on)
            color = 24'h000000;     // must be black outside the visible area
        else if (on_cursor)
            color = 24'hFF2020;     // red cursor
        else if (gui_valid && (lbl_on || bar_on))
            color = winner_row ? 24'hFFFFFF : 24'h606060;   // ARGMAX GUI: winner white, rest gray
        else if (gui_valid && big_on)
            color = 24'hFFFFFF;     // ARGMAX GUI: big winning digit
        else if (!in_grid)
            color = 24'h202020;     // dark gray background
        else if (on_line)
            color = 24'h606060;     // gray grid lines
        else if (painted)
            color = 24'hFFFFFF;     // white painted cell
        else
            color = 24'h000040;     // dark blue empty cell
    end

    // ---------------- outputs ----------------
    // Registered all together so sync and color stay lined up.
    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            VGA_R <= 0;
            VGA_G <= 0;
            VGA_B <= 0;
            VGA_HS <= 1;
            VGA_VS <= 1;
            VGA_BLANK_N <= 0;
        end
        else if (tick) begin
            VGA_R <= color[23:16];
            VGA_G <= color[15:8];
            VGA_B <= color[7:0];
            VGA_HS <= hsync;
            VGA_VS <= vsync;
            VGA_BLANK_N <= video_on;
        end
    end

    assign VGA_SYNC_N = 1'b0;   // sync on green is not used (DE2-115 manual)

endmodule
`default_nettype wire
