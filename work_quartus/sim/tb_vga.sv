// Testbench for vga_controller + pixel_register.
// Checks the VGA timing numbers and a few colors, and prints PASS / FAIL.
// 16x16: 256 cells of 30 px.
`timescale 1ns/1ps
module tb_vga;

    logic clk = 0, rst_n = 0;
    logic toggle_cell = 0, clear = 0, start = 0, busy = 0;
    logic paint = 0, erase = 0;                          // 16x16
    logic [7:0] cell_num = 0;                            // 16x16
    logic [255:0] pixels, pixels_accel;                  // 16x16
    logic [9:0] cursor_x = 10'd95, cursor_y = 10'd15;    // 16x16: middle of cell 0
    logic gui_valid = 0;                                 // ARGMAX GUI
    logic [3:0] gui_digit = 0;
    logic [59:0] bar_len = 0;
    logic [7:0] R, G, B;
    logic HS, VS, BLANK_N, SYNC_N, VCLK;

    integer errors = 0;

    always #10 clk = ~clk;      // 50 MHz

    pixel_register u_pix(
        .clk(clk), .rst_n(rst_n), .toggle_cell(toggle_cell), .paint(paint), .erase(erase),
        .cell_num(cell_num), .clear(clear),
        .start(start), .busy(busy), .pixels(pixels), .pixels_accel(pixels_accel)
    );

    vga_controller u_vga(
        .clk(clk), .rst_n(rst_n), .pixels(pixels), .cursor_x(cursor_x), .cursor_y(cursor_y),
        .gui_valid(gui_valid), .gui_digit(gui_digit), .bar_len(bar_len),
        .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_HS(HS), .VGA_VS(VS),
        .VGA_BLANK_N(BLANK_N), .VGA_SYNC_N(SYNC_N), .VGA_CLK(VCLK)
    );

    task check(input string name, input integer got, input integer expected);
        if (got == expected) $display("PASS %s = %0d", name, got);
        else begin $display("FAIL %s = %0d (expected %0d)", name, got, expected); errors = errors + 1; end
    endtask

    logic [255:0] px_before;

    // one cycle of paint / erase on cell c
    task brush(input [7:0] c, input p, input e);
        @(negedge clk) cell_num = c; paint = p; erase = e;
        @(negedge clk) paint = 0; erase = 0;
    endtask

    task pulse_toggle(input [7:0] c);
        @(negedge clk) cell_num = c; toggle_cell = 1;
        @(negedge clk) toggle_cell = 0;
    endtask

    // ---------------- measure the timing on VGA_CLK ----------------
    integer hs_low = 0, h_period = 0, vis_in_line = 0;
    integer lines_vs_low = 0, lines_per_frame = 0, vis_lines = 0;
    logic hs_old = 1, vs_old = 1;
    integer count_h = 0, count_lines = 0, vis_count = 0;
    logic line_had_video = 0;
    logic measuring = 0;

    // count VGA_CLK cycles (rising edge is when the DAC reads)
    always @(posedge VCLK) if (measuring) begin
        count_h = count_h + 1;
        if (!HS) hs_low = hs_low + 1;
        if (BLANK_N) begin vis_count = vis_count + 1; line_had_video = 1; end
        // falling edge of hsync = start of a new measurement
        if (hs_old && !HS) begin
            h_period = count_h; count_h = 0;
            if (vis_count != 0) vis_in_line = vis_count;
            vis_count = 0;
            count_lines = count_lines + 1;
            if (!VS) lines_vs_low = lines_vs_low + 1;
            if (line_had_video) vis_lines = vis_lines + 1;
            line_had_video = 0;
        end
        if (vs_old && !VS) begin
            lines_per_frame = count_lines; count_lines = 0;
        end
        hs_old = HS; vs_old = VS;
    end

    initial begin
        #55 rst_n = 1;

        // ---------------- pixel register ----------------
        check("pixels after reset", pixels == 0, 1);
        pulse_toggle(0);
        pulse_toggle(255);
        pulse_toggle(27);
        check("cells 0, 27, 255 set", pixels == ((256'd1 << 0) | (256'd1 << 27) | (256'd1 << 255)), 1);
        pulse_toggle(27);
        check("cell 27 toggled back to 0", pixels[27], 0);

        // 16x16 brush: paint / erase change a 2x2 block (cell, right, below, diagonal)
        px_before = pixels;
        brush(100, 1, 0);
        check("paint 2x2 at cell 100 (100, 101, 116, 117)", (pixels ^ px_before) ==
              ((256'd1 << 100) | (256'd1 << 101) | (256'd1 << 116) | (256'd1 << 117)), 1);
        brush(100, 1, 0);
        check("paint again keeps the 4 cells", $countones(pixels ^ px_before), 4);
        brush(100, 1, 1);
        check("erase wins over paint (block back to empty)", pixels == px_before, 1);

        // edges: the brush must not wrap to another row or column
        brush(15, 1, 0);        // row 0, col 15 -> only 15 and 31
        check("paint at col 15 only touches 15 and 31", (pixels ^ px_before) ==
              ((256'd1 << 15) | (256'd1 << 31)), 1);
        brush(15, 0, 1);
        brush(240, 1, 0);       // row 15, col 0 -> only 240 and 241
        check("paint at row 15 only touches 240 and 241", (pixels ^ px_before) ==
              ((256'd1 << 240) | (256'd1 << 241)), 1);
        brush(240, 0, 1);
        brush(254, 1, 0);       // row 15, col 14 -> 254 and 255 (255 was already 1)
        check("paint at cell 254 only touches 254", (pixels ^ px_before) == (256'd1 << 254), 1);
        brush(254, 0, 1);       // erase 254 and 255
        check("erase at cell 254 clears 254 and 255", pixels[254] == 0 && pixels[255] == 0, 1);
        pulse_toggle(255);      // put 255 back for the color test
        check("back to the state before the brush tests", pixels == px_before, 1);

        // Classify: copy goes to the accelerator
        @(negedge clk) start = 1; @(negedge clk) start = 0;
        check("pixels_accel copied", pixels_accel == pixels, 1);

        // while busy, drawing still works but the copy does not change
        busy = 1;
        pulse_toggle(5);
        @(negedge clk) start = 1; @(negedge clk) start = 0;
        check("pixels_accel stays while busy", pixels_accel[5], 0);
        check("live pixels still change while busy", pixels[5], 1);
        busy = 0;
        pulse_toggle(5);

        // ---------------- VGA timing ----------------
        // wait one frame to sync, then measure two frames
        @(negedge VS); measuring = 1; hs_low = 0;
        @(negedge VS); @(negedge VS);
        measuring = 0;

        check("hsync period (pixels)", h_period, 800);
        check("visible pixels per line", vis_in_line, 640);
        check("lines per frame", lines_per_frame, 525);
        check("visible lines per frame", vis_lines / 2, 480);
        check("hsync low width (pixels)", hs_low / (525*2), 96);
        check("vsync low (lines)", lines_vs_low / 2, 2);
        check("VGA_SYNC_N", SYNC_N, 0);

        // ---------------- colors ----------------
        // wait until the controller is at screen pixel (x, y) and read what the DAC sees
        read_color(95, 15);                 check("cursor is red", color, 24'hFF2020);
        read_color(80 + 15*30 + 15, 15*30 + 15); check("painted cell 255 is white", color, 24'hFFFFFF);
        read_color(80 + 45, 15);            check("empty cell 1 is dark blue", color, 24'h000040);
        read_color(80 + 30, 15);            check("grid line is gray", color, 24'h606060);
        read_color(20, 100);                check("outside the grid is dark gray", color, 24'h202020);

        // ---------------- ARGMAX GUI ----------------
        // before the first classification both panels are empty, even with data on the inputs
        gui_digit = 2;
        for (integer d = 0; d < 10; d++) bar_len[6*d +: 6] = (d == 2) ? 6'd50 : 6'd20;
        read_color(24 + 5, 2*48 + 24);      check("GUI off: left panel empty", color, 24'h202020);
        read_color(600, 198);               check("GUI off: right panel empty", color, 24'h202020);

        gui_valid = 1;                      // winner = 2 (bar 50), the rest bar 20
        read_color(24 + 49, 2*48 + 24);     check("winner bar is full (x = 73) and white", color, 24'hFFFFFF);
        read_color(24 + 50, 2*48 + 24);     check("winner bar ends at 50 px", color, 24'h202020);
        read_color(24 + 10, 5*48 + 24);     check("loser bar (digit 5) is gray", color, 24'h606060);
        read_color(24 + 30, 5*48 + 24);     check("loser bar (digit 5) is shorter (20 px)", color, 24'h202020);
        read_color(6 + 10, 1*48 + 13 + 5);  check("label 1, segment b is gray", color, 24'h606060);
        read_color(6 + 1, 1*48 + 13 + 5);   check("label 1, no segment f", color, 24'h202020);
        read_color(6 + 6, 2*48 + 13 + 1);   check("label 2 (winner), segment a is white", color, 24'hFFFFFF);
        read_color(600, 198);               check("big 2: segment a lit", color, 24'hFFFFFF);
        read_color(575 + 3, 195 + 70);      check("big 2: segment e lit", color, 24'hFFFFFF);
        read_color(575 + 46, 195 + 70);     check("big 2: segment c off", color, 24'h202020);
        read_color(575 + 3, 195 + 20);      check("big 2: segment f off", color, 24'h202020);
        read_color(600, 195 + 45);          check("big 2: segment g lit", color, 24'hFFFFFF);
        read_color(80 + 15*30 + 15, 15*30 + 15); check("grid still drawn (cell 255 white)", color, 24'hFFFFFF);
        cursor_x = 600; cursor_y = 198;
        read_color(600, 198);               check("cursor is drawn over the big digit", color, 24'hFF2020);

        if (errors == 0) $display("ALL TESTS PASSED");
        else $display("%0d TESTS FAILED", errors);
        $finish;
    end

    // The color for (x, y) is registered on the tick where the counter is at (x, y).
    // The DAC reads it on the next rising edge of VGA_CLK.
    integer color;
    task read_color(input integer px, input integer py);
        @(posedge clk);
        while (!(u_vga.x == px && u_vga.y == py && u_vga.tick)) @(posedge clk);
        @(posedge VCLK);
        #1 color = {R, G, B};
    endtask

endmodule
