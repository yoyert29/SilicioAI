// Testbench for the mouse side: a fake PS/2 mouse talks to silicio_top.
// It checks: 0xF4 is sent, the cursor moves and stops at the edges,
// 16x16: dragging with left paints, dragging with right erases, KEY2 clears,
// and replugging the mouse works.
`timescale 1ns/1ps
module tb_input_controller;

    logic clk = 0;
    logic [3:0] KEY = 4'hF;
    logic [17:0] SW = 0;
    logic [6:0] HEX2;
    tri1 PS2_CLK, PS2_DAT;              // tri1 = pull-up resistor, like the board
    logic [6:0] HEX0;
    logic [8:0] LEDG;
    logic [7:0] R, G, B;
    logic HS, VS, BN, SN, VCLK;

    silicio_top dut(
        .CLOCK_50(clk), .KEY(KEY), .SW(SW), .HEX2(HEX2), .PS2_CLK(PS2_CLK), .PS2_DAT(PS2_DAT),
        .HEX0(HEX0), .LEDG(LEDG), .VGA_R(R), .VGA_G(G), .VGA_B(B),
        .VGA_HS(HS), .VGA_VS(VS), .VGA_BLANK_N(BN), .VGA_SYNC_N(SN), .VGA_CLK(VCLK)
    );

    // shorter wait after reset so the simulation is faster
    defparam dut.u_input_controller.START_WAIT = 2000;

    always #10 clk = ~clk;

    // ---------------- fake mouse ----------------
    logic m_clk_low = 0, m_dat_low = 0;
    assign PS2_CLK = m_clk_low ? 1'b0 : 1'bz;
    assign PS2_DAT = m_dat_low ? 1'b0 : 1'bz;

    integer errors = 0;
    logic [7:0] got_cmd;
    integer cmds = 0;

    task check(input string name, input integer got, input integer expected);
        if (got == expected) $display("PASS %s = %0d", name, got);
        else begin $display("FAIL %s = %0d (expected %0d)", name, got, expected); errors = errors + 1; end
    endtask

    // mouse -> host: one byte, 11 bits, 80 us per bit
    task automatic send_byte(input [7:0] b);
        logic [10:0] frame;
        integer k;
        frame = {1'b1, ~(^b), b, 1'b0};     // stop, odd parity, data, start
        for (k = 0; k < 11; k = k + 1) begin
            m_dat_low = ~frame[k];
            #20000 m_clk_low = 1;           // host reads on the falling edge
            #40000 m_clk_low = 0;
            #20000;
        end
        m_dat_low = 0;
        #100000;                            // gap between bytes
    endtask

    task automatic send_packet(input logic l, input logic r, input integer x, input integer y);
        logic [8:0] x9, y9;
        x9 = x; y9 = y;
        send_byte({2'b00, y9[8], x9[8], 1'b1, 1'b0, r, l});
        send_byte(x9[7:0]);
        send_byte(y9[7:0]);
        #50000;
    endtask

    // host -> mouse: the host pulls the clock low, then data low, then lets the clock go
    always begin
        @(negedge PS2_CLK);
        if (!m_clk_low) begin
            @(posedge PS2_CLK);
            if (PS2_DAT == 0) begin
                read_command();
            end
        end
    end

    task automatic read_command();
        logic [9:0] bits;
        integer k;
        #20000;
        for (k = 0; k < 10; k = k + 1) begin
            m_clk_low = 1; #40000;
            m_clk_low = 0; #1000 bits[k] = PS2_DAT; #39000;   // read on the rising edge
        end
        // ACK: mouse pulls data low for one clock
        m_dat_low = 1;
        m_clk_low = 1; #40000;
        m_clk_low = 0; #40000;
        m_dat_low = 0;
        got_cmd = bits[7:0];
        cmds = cmds + 1;
        $display("mouse got command 0x%h (parity ok = %0d, stop = %0d) at %0t", got_cmd, (^bits[8:0]) == 1, bits[9], $time);
        #100000;
        send_byte(8'hFA);                   // ACK byte
    endtask

    initial begin
        KEY[0] = 0; #200; KEY[0] = 1;

        // wait for 0xF4 and the ACK (and let the fake mouse finish talking)
        wait (LEDG[1] == 1);
        #300000;
        check("command sent is 0xF4", got_cmd, 8'hF4);
        check("mouse_on LED", LEDG[1], 1);
        check("cursor starts at x", dut.cursor_x, 320);

        // move right 50 and down 30 (mouse Y is positive going up)
        send_packet(0, 0, 50, -30);
        check("cursor x after move", dut.cursor_x, 370);
        check("cursor y after move", dut.cursor_y, 270);

        // 16x16: press left at (370, 270): gx = 290 -> col 9, row 9 -> cell 153
        // 16x16 brush: 2x2 block -> 153, 154 (right), 169 (below), 170 (diagonal)
        send_packet(1, 0, 0, 0);
        check("cell 153 painted", dut.pixels[153], 1);
        check("2x2 brush: 153, 154, 169, 170", dut.pixels == ((256'd1 << 153) | (256'd1 << 154) |
              (256'd1 << 169) | (256'd1 << 170)), 1);

        // drag right 30 + 30 with left held -> brush at 154 and 155
        // stroke 2 cells thick: 153-156 in row 9 and 169-172 in row 10
        send_packet(1, 0, 30, 0);
        send_packet(1, 0, 30, 0);
        send_packet(0, 0, 0, 0);
        check("cell 155 painted (drag)", dut.pixels[155], 1);
        check("cell 172 painted (drag, second row)", dut.pixels[172], 1);
        check("8 cells painted after drag (2 cells thick)", $countones(dut.pixels), 8);

        // move without a button: paints nothing (cursor goes to x = 460, cell 156)
        send_packet(0, 0, 30, 0);
        check("moving without a button paints nothing", $countones(dut.pixels), 8);

        // right drag back to x = 430 (cell 155) and x = 400 (cell 154) -> 2x2 erased
        // erases 154, 155, 156 and 170, 171, 172: only 153 and 169 are left
        send_packet(0, 1, -30, 0);
        send_packet(0, 1, -30, 0);
        send_packet(0, 0, 0, 0);
        check("cell 155 erased", dut.pixels[155], 0);
        check("cell 154 erased", dut.pixels[154], 0);
        check("only cells 153 and 169 left", dut.pixels == ((256'd1 << 153) | (256'd1 << 169)), 1);

        // move far left: x stops at 0
        send_packet(0, 0, -200, 0);
        send_packet(0, 0, -200, 0);
        send_packet(0, 0, -200, 0);
        check("cursor x stops at 0", dut.cursor_x, 0);

        // press outside the grid does nothing (left and right)
        send_packet(1, 0, 0, 0);
        send_packet(0, 0, 0, 0);
        send_packet(0, 1, 0, 0);
        send_packet(0, 0, 0, 0);
        check("press outside the grid", $countones(dut.pixels), 2);

        // go to top-left cell (cell 0) and paint it
        send_packet(0, 0, 100, 255);
        send_packet(0, 0, 0, 255);
        check("cursor y stops at 0", dut.cursor_y, 0);
        send_packet(1, 0, 0, 0);
        send_packet(0, 0, 0, 0);
        check("cell 0 painted", dut.pixels[0], 1);
        check("2x2 at cell 0 (0, 1, 16, 17) + the 2 old cells", $countones(dut.pixels), 6);

        // KEY2 clears everything
        KEY[2] = 0; #2000;
        KEY[2] = 1; #2000;
        check("KEY2 clears", $countones(dut.pixels), 0);

        // unplug and plug again: mouse sends 0xAA 0x00, we must send 0xF4 again
        send_byte(8'hAA);
        send_byte(8'h00);
        wait (cmds == 2);
        wait (LEDG[1] == 1);
        #200000;
        check("0xF4 sent again after replug", cmds, 2);
        send_packet(0, 0, 10, 0);
        check("mouse works after replug", dut.cursor_x, 110);

        // KEY3 = classify -> busy
        KEY[3] = 0; #2000;
        check("classify starts the accelerator", LEDG[0], 1);
        KEY[3] = 1;

        if (errors == 0) $display("ALL TESTS PASSED");
        else $display("%0d TESTS FAILED", errors);
        $finish;
    end

    initial begin
        #200000000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
