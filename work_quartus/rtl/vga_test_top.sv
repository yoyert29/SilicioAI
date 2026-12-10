// Test top to try the VGA + pixel register + accelerator on the board
// WITHOUT the mouse (until Roberto's input controller is ready).
// A "fake input controller" made of switches and buttons:
//
//   16x16:
//   SW[7:0]  -> cell to change (row*16 + col). The red cursor sits on that cell.
//   KEY[0]   -> reset
//   KEY[1]   -> toggle the selected cell
//   KEY[2]   -> clear the grid
//   KEY[3]   -> classify
//   HEX0     -> predicted digit
//   LEDG[0]  -> busy
//
// To use it: set vga_test_top as the top-level entity in Quartus
// (Assignments > Settings > General). Port names match the .qsf.

`default_nettype none
module vga_test_top(
    input wire logic CLOCK_50,
    input wire logic [3:0] KEY,          // active low
    input wire logic [17:0] SW,

    output logic [6:0] HEX0,
    output logic [8:0] LEDG,

    output logic [7:0] VGA_R,
    output logic [7:0] VGA_G,
    output logic [7:0] VGA_B,
    output logic VGA_HS,
    output logic VGA_VS,
    output logic VGA_BLANK_N,
    output logic VGA_SYNC_N,
    output logic VGA_CLK
);

    logic rst_n;
    assign rst_n = KEY[0];

    // ---------------- buttons -> 1 cycle pulses ----------------
    // A button stays pressed for millions of cycles, so we only keep the moment
    // it goes down. Two flip-flops first, because KEY is not synced to the clock.
    logic [3:0] key_s1, key_s2, key_old;
    logic toggle_pulse, clear_pulse, start_pulse;

    always_ff @(posedge CLOCK_50 or negedge rst_n)
    begin
        if (!rst_n) begin
            key_s1 <= 4'hF;
            key_s2 <= 4'hF;
            key_old <= 4'hF;
        end
        else begin
            key_s1 <= KEY;
            key_s2 <= key_s1;
            key_old <= key_s2;
        end
    end

    // pressed = was 1 (up) and now is 0 (down)
    assign toggle_pulse = key_old[1] & ~key_s2[1];
    assign clear_pulse  = key_old[2] & ~key_s2[2];
    assign start_pulse  = key_old[3] & ~key_s2[3];

    // ---------------- pixel register ----------------
    logic [255:0] pixels, pixels_accel;     // 16x16
    logic busy, done;
    logic [3:0] digit;

    pixel_register u_pixel_register(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .toggle_cell(toggle_pulse),
        .paint(1'b0),                 // 16x16: no mouse here, only toggle
        .erase(1'b0),
        .cell_num(SW[7:0]),             // 16x16
        .clear(clear_pulse),
        .start(start_pulse),
        .busy(busy),
        .pixels(pixels),
        .pixels_accel(pixels_accel)
    );

    // ---------------- accelerator ----------------
    accelerator_top u_accelerator_top(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .start(start_pulse),
        .pixels(pixels_accel),
        .learn(1'b0),               // train mode is only in silicio_top
        .format(1'b0),
        .label(4'd0),
        .learn_ok(),
        .learn_fail(),
        .busy(busy),
        .done(done),
        .digit(digit)
    );

    // keep the last digit on the HEX until the next classification
    logic [3:0] shown_digit;
    always_ff @(posedge CLOCK_50 or negedge rst_n)
    begin
        if (!rst_n)
            shown_digit <= 0;
        else if (done)
            shown_digit <= digit;
    end

    binary_to_7segment_hex u_hex0(
        .binaryBits(shown_digit),
        .hexCode_L(HEX0)
    );

    assign LEDG = {8'b0, busy};

    // ---------------- VGA ----------------
    // 16x16: cursor in the middle of the selected cell: col = SW[3:0], row = SW[7:4], cells of 30 px
    logic [9:0] cursor_x, cursor_y;
    assign cursor_x = 80 + SW[3:0] * 30 + 15;
    assign cursor_y = SW[7:4] * 30 + 15;

    vga_controller u_vga_controller(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .pixels(pixels),
        .cursor_x(cursor_x),
        .cursor_y(cursor_y),
        .gui_valid(1'b0),           // ARGMAX GUI: not used in this test
        .gui_digit(4'd0),
        .bar_len(60'd0),
        .VGA_R(VGA_R),
        .VGA_G(VGA_G),
        .VGA_B(VGA_B),
        .VGA_HS(VGA_HS),
        .VGA_VS(VGA_VS),
        .VGA_BLANK_N(VGA_BLANK_N),
        .VGA_SYNC_N(VGA_SYNC_N),
        .VGA_CLK(VGA_CLK)
    );

endmodule
`default_nettype wire
