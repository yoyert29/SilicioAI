// Layer 2 weights in a RAM instead of a ROM, so the trainer can change them.
// Starts with the same values as w2_rom (w2.mif). 320 x 8 bits.
// Same timing as the ROM: the address is registered and the output is registered,
// so q is 2 cycles after the address (the FSM already expects that).

`default_nettype none
module w2_learn_ram(
    input wire logic clk,
    input wire logic [8:0] address,
    input wire logic we,
    input wire logic [7:0] data,
    output logic [7:0] q
);

    // Quartus fills the RAM from the .mif when it compiles (same path as the w2_rom IP)
    (* ram_init_file = "../work_python/training_Python/out16/w2.mif" *)
    logic [7:0] mem [0:319];

    // For simulation (Quartus ignores this part)
    // synthesis translate_off
    initial $readmemh("../work_python/training_Python/out16/w2.hex", mem);
    // synthesis translate_on

    logic [8:0] addr_reg;

    always_ff @(posedge clk)
    begin
        if (we)
            mem[address] <= data;
        addr_reg <= address;
    end

    always_ff @(posedge clk)
    begin
        q <= mem[addr_reg];
    end

endmodule
`default_nettype wire
