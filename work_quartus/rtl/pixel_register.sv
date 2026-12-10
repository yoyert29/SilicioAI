// Pixel register 256b: "the sheet of paper".
// 16x16: 256 flip-flops, one per cell of the 16x16 grid. 1 = painted, 0 = empty.
// Cell number = row*16 + col, row 0 on top, col 0 on the left.
// This is the same order train16.py uses (test_vectors.txt: "row 0 first").
//
// The input controller writes here, the VGA and the accelerator read.
// pixels      -> live drawing, for the VGA
// pixels_accel -> copy taken when Classify is pressed, for the accelerator.
//                 It does not change while busy, so the user can keep drawing.

`default_nettype none
module pixel_register(
    input wire logic clk,
    input wire logic rst_n,

    // from the input controller
    input wire logic toggle_cell,   // 1 cycle pulse: change the cell (0 -> 1, 1 -> 0)
    input wire logic paint,         // 16x16 brush: level, set the 2x2 block to 1 (left button held)
    input wire logic erase,         // 16x16 brush: level, set the 2x2 block to 0 (right button held)
    input wire logic [7:0] cell_num, // 16x16: which cell (0-255)
    input wire logic clear,         // 1 cycle pulse: erase everything
    input wire logic start,         // 1 cycle pulse: Classify

    // from the accelerator
    input wire logic busy,

    output logic [255:0] pixels,        // 16x16
    output logic [255:0] pixels_accel   // 16x16
);

    // 16x16 brush: paint and erase use a 2x2 brush: the cell, the one to its right,
    // the one below and the diagonal. At the right edge (col 15) or the bottom edge (row 15)
    // the extra cells are skipped, so the brush never wraps to another row or column.
    // toggle_cell (vga_test_top) still changes only one cell.
    logic [3:0] row, col;
    logic has_right, has_below;
    logic [7:0] cell_r, cell_d, cell_rd;

    assign row = cell_num[7:4];
    assign col = cell_num[3:0];
    assign has_right = (col != 4'd15);
    assign has_below = (row != 4'd15);
    assign cell_r  = {row, col + 4'd1};             // right
    assign cell_d  = {row + 4'd1, col};             // below
    assign cell_rd = {row + 4'd1, col + 4'd1};    // diagonal

    // Live drawing
    // 16x16: priority clear > erase > paint > toggle_cell
    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n)
            pixels <= '0;
        else if (clear)
            pixels <= '0;
        else if (erase || paint) begin
            // 16x16 brush: erase writes 0, paint writes 1, on the 2x2 block
            pixels[cell_num] <= paint & ~erase;
            if (has_right)              pixels[cell_r]  <= paint & ~erase;
            if (has_below)              pixels[cell_d]  <= paint & ~erase;
            if (has_right && has_below) pixels[cell_rd] <= paint & ~erase;
        end
        else if (toggle_cell)
            pixels[cell_num] <= ~pixels[cell_num];
    end

    // Copy for the accelerator. Only taken when it is not busy,
    // so pixels_accel never changes in the middle of a classification.
    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n)
            pixels_accel <= '0;
        else if (start && !busy)
            pixels_accel <= pixels;
    end

endmodule
`default_nettype wire
