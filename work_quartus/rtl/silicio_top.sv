// Final top: mouse drawing on the VGA grid + accelerator + HEX.
//
//   16x16 grid (cells of 30 px):
//   Mouse        -> move the cursor, drag with left = paint, drag with right = erase
//   KEY[0]       -> reset
//   KEY[2]       -> clear the grid (the only way to clear now)
//   KEY[3]       -> classify
//   HEX0         -> predicted digit
//   LEDG[0]      -> busy
//   LEDG[1]      -> mouse is on (answered 0xF4)
//
// Train mode (the board learns from you, only layer 2):
//   SW[17]       -> 1 = train mode (LEDG2 on, HEX2 shows the label)
//   SW[14:11]    -> the right digit for the drawing (0-9)
//   KEY[1]       -> (in train mode) classify and learn until it gets it right
//   SW[16]       -> flip it up to erase everything it learned (back to the original weights)
//   LEDG[3]      -> last lesson worked, LEDG[4] -> last lesson gave up
//
// To use it: set silicio_top as the top-level entity in Quartus
// (Assignments > Settings > General). Port names match the .qsf.

`default_nettype none
module silicio_top(
    input wire logic CLOCK_50,
    input wire logic [3:0] KEY,
    input wire logic [17:0] SW,
    inout wire logic PS2_CLK,
    inout wire logic PS2_DAT,

    output logic [6:0] HEX0,
    output logic [6:0] HEX2,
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

    // ---------------- input controller ----------------
    logic paint, erase, clear, start, mouse_on;   // 16x16: paint/erase instead of toggle_cell
    logic [7:0] cell_num;                         // 16x16: 0-255
    logic [9:0] cursor_x, cursor_y;

    input_controller u_input_controller(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .PS2_CLK(PS2_CLK),
        .PS2_DAT(PS2_DAT),
        .key_clear_n(KEY[2]),
        .key_classify_n(KEY[3]),
        .paint(paint),
        .erase(erase),
        .cell_num(cell_num),
        .clear(clear),
        .start(start),
        .cursor_x(cursor_x),
        .cursor_y(cursor_y),
        .mouse_on(mouse_on)
    );

    // ---------------- train mode controls ----------------
    logic train_mode;
    logic [3:0] label;
    logic [1:0] key1_sync, sw16_sync;
    logic key1_old, sw16_old;
    logic learn, format;
    logic learn_ok, learn_fail;

    assign train_mode = SW[17];
    assign label = SW[14:11];

    // KEY1 and SW16 are not synced to the clock: 2 flip-flops, then find the edge
    always_ff @(posedge CLOCK_50 or negedge rst_n)
    begin
        if (!rst_n) begin
            key1_sync <= 2'b11;
            sw16_sync <= 2'b00;
            key1_old <= 1;
            sw16_old <= 0;
        end
        else begin
            key1_sync <= {key1_sync[0], KEY[1]};
            sw16_sync <= {sw16_sync[0], SW[16]};
            key1_old <= key1_sync[1];
            sw16_old <= sw16_sync[1];
        end
    end

    assign learn  = train_mode & key1_old & ~key1_sync[1];     // KEY1 pressed in train mode
    assign format = ~sw16_old & sw16_sync[1];                  // SW16 flipped up

    // ---------------- pixel register ----------------
    logic [255:0] pixels, pixels_accel;     // 16x16
    logic busy, done;
    logic [3:0] digit;

    // ARGMAX GUI
    logic [319:0] scores;
    logic signed [31:0] score_max;
    logic [3:0] score_digit, win_digit;
    logic scores_valid, gui_valid;
    logic [59:0] bar_len;

    pixel_register u_pixel_register(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .toggle_cell(1'b0),               // 16x16: not used, paint/erase do the drawing
        .paint(paint),
        .erase(erase),
        .cell_num(cell_num),
        .clear(clear),
        .start(start | learn),          // learning also classifies, so it needs the copy too
        .busy(busy),
        .pixels(pixels),
        .pixels_accel(pixels_accel)
    );

    // ---------------- accelerator ----------------
    // pixel_register copies the drawing on the same start pulse,
    // and the accelerator only reads pixels a few cycles later, so this is safe
    accelerator_top u_accelerator_top(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .start(start),
        .pixels(pixels_accel),
        .learn(learn),
        .format(format),
        .label(label),
        .learn_ok(learn_ok),
        .learn_fail(learn_fail),
        .busy(busy),
        .done(done),
        .digit(digit),
        .scores(scores),
        .score_max(score_max),
        .score_digit(score_digit),
        .scores_valid(scores_valid)
    );

    // ARGMAX GUI: 10 logits -> 10 bar lengths for the screen
    logit_bars u_logit_bars(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .scores(scores),
        .score_max(score_max),
        .score_digit(score_digit),
        .scores_valid(scores_valid),
        .bar_len(bar_len),
        .win_digit(win_digit),
        .gui_valid(gui_valid)
    );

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

    // HEX2 shows the label in train mode, off otherwise
    logic [6:0] label_hex;
    binary_to_7segment_hex u_hex2(
        .binaryBits(label),
        .hexCode_L(label_hex)
    );
    assign HEX2 = train_mode ? label_hex : 7'h7F;

    assign LEDG = {4'b0, learn_fail, learn_ok, train_mode, mouse_on, busy};

    // ---------------- VGA ----------------
    vga_controller u_vga_controller(
        .clk(CLOCK_50),
        .rst_n(rst_n),
        .pixels(pixels),
        .cursor_x(cursor_x),
        .cursor_y(cursor_y),
        .gui_valid(gui_valid),      // ARGMAX GUI
        .gui_digit(win_digit),
        .bar_len(bar_len),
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
