// ARGMAX GUI: draws one digit as a 7-segment figure made of rectangles.
//
// (lx, ly) = position inside a W x H box (0,0 = top left). on = 1 if that pixel
// belongs to a lit segment of "digit". Only comparators, no memory and no font ROM.
//
//      aaaa
//     f    b
//     f    b
//      gggg
//     e    c
//     e    c
//      dddd

`default_nettype none
module seg7_shape #(
    parameter W = 50,       // box width
    parameter H = 90,       // box height
    parameter T = 8         // segment thickness
)(
    input wire logic [9:0] lx,
    input wire logic [9:0] ly,
    input wire logic [3:0] digit,
    output logic on
);

    logic [6:0] seg;        // {g, f, e, d, c, b, a}

    always_comb
    begin
        case (digit)
            4'd0: seg = 7'b0111111;
            4'd1: seg = 7'b0000110;
            4'd2: seg = 7'b1011011;
            4'd3: seg = 7'b1001111;
            4'd4: seg = 7'b1100110;
            4'd5: seg = 7'b1101101;
            4'd6: seg = 7'b1111101;
            4'd7: seg = 7'b0000111;
            4'd8: seg = 7'b1111111;
            4'd9: seg = 7'b1101111;
            default: seg = 7'b0000000;
        endcase
    end

    logic top, bottom, middle, left, right, upper, lower, in_box;

    assign in_box = (lx < W) && (ly < H);
    assign top    = (ly < T);
    assign bottom = (ly >= H - T);
    assign middle = (ly >= H/2 - T/2) && (ly < H/2 - T/2 + T);
    assign left   = (lx < T);
    assign right  = (lx >= W - T);
    assign upper  = (ly <= H/2);
    assign lower  = (ly >= H/2);

    assign on = in_box && (
                (seg[0] && top) ||
                (seg[1] && right && upper) ||
                (seg[2] && right && lower) ||
                (seg[3] && bottom) ||
                (seg[4] && left && lower) ||
                (seg[5] && left && upper) ||
                (seg[6] && middle));

endmodule
`default_nettype wire
