
module ChampionBaseball_SND
(
    input                clk,
    input                cen_cpu,
    input                cen_ay,
    input                reset,
    input                pause,

    input         [7:0]  sound_latch,
    input                sound_latch_wr,
    input         [7:0]  ay_din,
    input                ay_addr_wr,
    input                ay_data_wr,

    output       [15:0]  rom_addr,
    input         [7:0]  rom_data,

    output signed [15:0] sound_out,

    output chip_pool_pkg::z80r_i_t z80_1_i,
    input  chip_pool_pkg::z80r_o_t z80_1_o,
    output chip_pool_pkg::ay8910_i_t ay_0_i,
    input  chip_pool_pkg::ay8910_o_t ay_0_o,
    output ram_pool_pkg::pram_i_t  pr_i,
    input  ram_pool_pkg::pram_o_t  pr_o
);

    wire [15:0] A;
    wire  [7:0] cpu_dout;
    wire        mreq_n, iorq_n, rd_n, wr_n, m1_n;

    wire mem_wr = ~mreq_n & ~wr_n;

    wire cs_rom   = (A[15:13] <  3'b011);
    wire cs_latch = (A[15:13] == 3'b011);
    wire cs_ret   = (A[15:13] == 3'b100);
    wire cs_clr   = (A[15:13] == 3'b101);
    wire cs_dac   = (A[15:13] == 3'b110);
    wire cs_ram   = (A[15:13] == 3'b111);

    assign rom_addr = A;

    reg [7:0] latch_reg = 8'd0;

    always_ff @(posedge clk) begin
        if (reset)                          latch_reg <= 8'd0;
        else if (sound_latch_wr)            latch_reg <= sound_latch;
        else if (cen_cpu & mem_wr & cs_clr) latch_reg <= 8'd0;
    end

    reg [5:0] dac_reg = 6'd32;

    always_ff @(posedge clk) begin
        if (reset)                          dac_reg <= 6'd32;
        else if (cen_cpu & mem_wr & cs_dac) dac_reg <= cpu_dout[5:0];
    end

    wire signed [16:0] dac_signed = ($signed({10'd0, dac_reg}) - 17'sd32) <<< 10;

    wire [7:0] ram_dout;

    assign pr_i.a_addr = 16'(A[9:0]);
    assign pr_i.a_d    = cpu_dout;
    assign pr_i.a_we   = cen_cpu & mem_wr & cs_ram;
    assign pr_i.b_addr = 16'(10'd0);
    assign pr_i.b_d    = 8'd0;
    assign pr_i.b_we   = 1'b0;
    assign ram_dout = pr_o.a_q;

    reg        ay_pending = 1'b0;
    reg        ay_bc1_lat = 1'b0;
    reg  [7:0] ay_din_lat = 8'd0;

    always_ff @(posedge clk) begin
        if (reset) ay_pending <= 1'b0;
        else if (ay_addr_wr | ay_data_wr) begin
            ay_pending <= 1'b1;
            ay_bc1_lat <= ay_addr_wr;
            ay_din_lat <= ay_din;
        end else if (cen_ay) ay_pending <= 1'b0;
    end

    // The AY mix carries the chip's output-curve offset (-12288 with every channel off); a slow high-pass removes it
    // (reset value = the idle level, so no step at power-up). One AY step per cen_ay.
    reg  signed [32:0] ay_dc = -33'sd402653184;
    wire signed [17:0] ay_x  = $signed(ay_0_o.mix) - ay_dc[32:15];
    always_ff @(posedge clk) begin
        if (reset)       ay_dc <= -33'sd402653184;
        else if (cen_ay) ay_dc <= ay_dc + 33'(ay_x);
    end

    // AY level = 329/1024 (0.321) of the chip's output scale (32768 = 1.0)
    wire signed [27:0] ay_scaled = ay_x * 28'sd329;
    wire signed [17:0] ay_lvl    = ay_scaled[27:10];

    wire signed [17:0] dac_x  = {dac_signed[16], dac_signed};

    wire signed [17:0] mix = (dac_x  >>> 1) + (dac_x  >>> 2) + ay_lvl;

    assign sound_out = pause ? 16'sd0 : mix[15:0];

    reg [7:0] cpu_din;

    always_comb begin
        if      (cs_rom)   cpu_din = rom_data;
        else if (cs_latch) cpu_din = latch_reg;
        else if (cs_ram)   cpu_din = ram_dout;
        else               cpu_din = 8'hFF;
    end

    assign A      = z80_1_o.a;
    assign cpu_dout = z80_1_o.dout;
    assign m1_n   = z80_1_o.m1_n;
    assign mreq_n = z80_1_o.mreq_n;
    assign iorq_n = z80_1_o.iorq_n;
    assign rd_n   = z80_1_o.rd_n;
    assign wr_n   = z80_1_o.wr_n;

    assign z80_1_i.reset_n = ~reset;
    assign z80_1_i.ce      = cen_cpu & ~pause;
    assign z80_1_i.int_n   = 1'b1;
    assign z80_1_i.nmi_n   = 1'b1;
    assign z80_1_i.di      = cpu_din;
    assign ay_0_i.rst    = reset;
    assign ay_0_i.ce     = cen_ay;
    assign ay_0_i.sel    = 1'b1;
    assign ay_0_i.bc2    = 1'b1;
    assign ay_0_i.bdir   = ay_pending;
    assign ay_0_i.bc1    = ay_bc1_lat;
    assign ay_0_i.din    = ay_din_lat;
    assign ay_0_i.ioa_in = 8'hFF;
    assign ay_0_i.iob_in = 8'hFF;
    assign ay_0_i.ym = 1'b0;

endmodule
