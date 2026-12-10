// PS/2 mouse: turns it on and gives clean movement packets.
//
// When it powers up, a mouse does NOT send movement until the host sends
// 0xF4 ("enable data reporting"). It answers 0xFA (ACK).
// If the mouse is unplugged and plugged again it sends 0xAA 0x00,
// and then we have to send 0xF4 again.
//
// Packet (3 bytes):
//   byte 0: bit0 left, bit1 right, bit2 middle, bit3 always 1,
//           bit4 X sign, bit5 Y sign, bit6 X overflow, bit7 Y overflow
//   byte 1: X movement (low 8 bits)
//   byte 2: Y movement (low 8 bits), positive = up

`default_nettype none
module ps2_mouse(
    input wire logic clk,
    input wire logic rst_n,

    inout wire logic PS2_CLK,
    inout wire logic PS2_DAT,

    output logic signed [8:0] dx,
    output logic signed [8:0] dy,
    output logic left,
    output logic right,
    output logic overflow,
    output logic packet_valid,      // 1 cycle pulse when dx, dy, left, right are new
    output logic streaming          // 1 = mouse is on and sending packets
);

    parameter START_WAIT = 1000000;     // 20 ms after reset before sending 0xF4

    logic [7:0] rx_byte;
    logic rx_valid;
    logic tx_start;
    logic tx_busy;

    ps2_port u_ps2_port(
        .clk(clk),
        .rst_n(rst_n),
        .PS2_CLK(PS2_CLK),
        .PS2_DAT(PS2_DAT),
        .rx_byte(rx_byte),
        .rx_valid(rx_valid),
        .tx_byte(8'hF4),            // the only command we ever send
        .tx_start(tx_start),
        .tx_busy(tx_busy)
    );

    // packet logic (declared here because the "turn on" part also uses restart)
    logic [1:0] byte_num;
    logic [7:0] b0, b1;
    logic [19:0] gap_count;
    logic restart;

    // ---------------- turn the mouse on ----------------
    logic [19:0] wait_count;
    logic send_now;
    logic got_aa;

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            wait_count <= 0;
            send_now <= 0;
            tx_start <= 0;
            streaming <= 0;
            got_aa <= 0;
        end
        else begin
            tx_start <= 0;

            // first time: wait a bit after reset, then send 0xF4
            if (wait_count < START_WAIT) begin
                wait_count <= wait_count + 1;
                if (wait_count == START_WAIT - 1)
                    send_now <= 1;
            end

            if (send_now && !tx_busy) begin
                tx_start <= 1;
                send_now <= 0;
            end

            if (rx_valid && !streaming) begin
                if (rx_byte == 8'hFA)
                    streaming <= 1;             // ACK: the mouse is on
                else if (rx_byte == 8'hAA)
                    got_aa <= 1;                // self test passed, 0x00 comes next
                else if (rx_byte == 8'h00 && got_aa) begin
                    got_aa <= 0;
                    send_now <= 1;              // plugged again: send 0xF4 again
                end
            end

            // plugged again while streaming (found by the packet logic below)
            if (restart) begin
                streaming <= 0;
                send_now <= 1;
            end
        end
    end

    // ---------------- build the 3 byte packets ----------------
    // The 3 bytes of a packet come less than 2 ms apart. If we wait ~20 ms with
    // half a packet, something is wrong: start over. If those bytes were 0xAA 0x00
    // the mouse was plugged again (byte 0xAA has bit3 = 1, so it looks like a packet start).

    always_ff @(posedge clk or negedge rst_n)
    begin
        if (!rst_n) begin
            byte_num <= 0;
            b0 <= 0;
            b1 <= 0;
            dx <= 0;
            dy <= 0;
            left <= 0;
            right <= 0;
            overflow <= 0;
            packet_valid <= 0;
            restart <= 0;
            gap_count <= 0;
        end
        else begin
            packet_valid <= 0;
            restart <= 0;

            if (rx_valid || byte_num == 0)
                gap_count <= 0;
            else
                gap_count <= gap_count + 1;

            if (!streaming)
                byte_num <= 0;
            else if (gap_count == 20'hFFFFF) begin
                byte_num <= 0;
                if (byte_num == 2 && b0 == 8'hAA && b1 == 8'h00)
                    restart <= 1;
            end
            else if (rx_valid) begin
                case (byte_num)
                    0: begin
                        // bit3 of byte 0 is always 1. If not, we lost sync: skip this byte.
                        if (rx_byte[3]) begin
                            b0 <= rx_byte;
                            byte_num <= 1;
                        end
                    end
                    1: begin
                        b1 <= rx_byte;
                        byte_num <= 2;
                    end
                    2: begin
                        byte_num <= 0;
                        if (b0 == 8'hAA && b1 == 8'h00)
                            restart <= 1;           // mouse was plugged again
                        else begin
                            dx <= {b0[4], b1};          // 9 bit signed
                            dy <= {b0[5], rx_byte};
                            left <= b0[0];
                            right <= b0[1];
                            overflow <= b0[6] | b0[7];
                            packet_valid <= 1;
                        end
                    end
                    default: byte_num <= 0;
                endcase
            end
        end
    end

endmodule
`default_nettype wire
