// ARGMAX GUI: classifies test vector 0 and saves one full VGA frame (640x480) as a .ppm.
// Not a PASS/FAIL test: it is to SEE the screen. Convert it to PNG with:
//   py ../work_python/training_Python/ppm_to_png.py vga_frame_argmax.ppm ../vga_frame_argmax.png
// Run it from work_quartus/ so the ../work_python/... path works.
`timescale 1ns/1ps
module tb_frame;

    logic clk = 0, rst_n = 0, start = 0;
    logic [255:0] pixels = '0;
    logic busy, done, learn_ok, learn_fail;
    logic [3:0] digit, score_digit, win_digit;
    logic [319:0] scores;
    logic signed [31:0] score_max;
    logic scores_valid, gui_valid;
    logic [59:0] bar_len;
    logic [7:0] R, G, B;
    logic HS, VS, BLANK_N, SYNC_N, VCLK;

    always #10 clk = ~clk;

    accelerator_top u_acc(
        .clk(clk), .rst_n(rst_n), .start(start), .pixels(pixels),
        .learn(1'b0), .format(1'b0), .label(4'd0),
        .learn_ok(learn_ok), .learn_fail(learn_fail),
        .busy(busy), .done(done), .digit(digit),
        .scores(scores), .score_max(score_max), .score_digit(score_digit), .scores_valid(scores_valid)
    );

    logit_bars u_bars(
        .clk(clk), .rst_n(rst_n), .scores(scores), .score_max(score_max),
        .score_digit(score_digit), .scores_valid(scores_valid),
        .bar_len(bar_len), .win_digit(win_digit), .gui_valid(gui_valid)
    );

    vga_controller u_vga(
        .clk(clk), .rst_n(rst_n), .pixels(pixels),
        .cursor_x(10'd1000), .cursor_y(10'd1000),          // cursor off the screen
        .gui_valid(gui_valid), .gui_digit(win_digit), .bar_len(bar_len),
        .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_HS(HS), .VGA_VS(VS),
        .VGA_BLANK_N(BLANK_N), .VGA_SYNC_N(SYNC_N), .VGA_CLK(VCLK)
    );

    integer fd, r, k, n;
    reg [8*500-1:0] line;
    reg [8*256-1:0] s;
    logic grabbing = 0;

    initial begin
        #55 rst_n = 1;
        #100;
        fd = $fopen("../work_python/training_Python/out16/test_vectors.txt", "r");
        r = $fgets(line, fd);       // header
        r = $fgets(line, fd);       // test vector 0
        r = $sscanf(line, "%s", s);
        $fclose(fd);
        for (k = 0; k < 256; k++) pixels[k] = (s[8*(255-k) +: 8] == "1");

        @(negedge clk) start = 1;
        @(negedge clk) start = 0;
        wait (done === 1);
        repeat (5) @(negedge clk);
        $display("digit = %0d", digit);
        for (k = 0; k < 10; k++)
            $display("  logit %0d = %0d   bar = %0d px", k, $signed(scores[32*k +: 32]), bar_len[6*k +: 6]);

        // one full frame, starting at (0, 0)
        fd = $fopen("vga_frame_argmax.ppm", "w");
        $fwrite(fd, "P3\n640 480\n255\n");
        @(posedge clk);
        while (!(u_vga.x == 0 && u_vga.y == 0 && u_vga.tick)) @(posedge clk);
        n = 0;
        while (n < 640*480) begin
            if (u_vga.tick && u_vga.video_on) begin
                $fwrite(fd, "%0d %0d %0d\n", u_vga.color[23:16], u_vga.color[15:8], u_vga.color[7:0]);
                n = n + 1;
            end
            @(posedge clk);
        end
        $fclose(fd);
        $display("saved vga_frame_argmax.ppm (%0d pixels)", n);
        $finish;
    end

endmodule
