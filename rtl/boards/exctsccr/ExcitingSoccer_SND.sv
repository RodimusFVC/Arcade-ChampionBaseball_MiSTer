
module ExcitingSoccer_SND
(
    input                clk,
    input                reset,
    input                pause,

    input                is_exctscc2,

    input         [7:0]  sound_latch,
    input                sound_latch_wr,

    output       [15:0]  rom_addr,
    input         [7:0]  rom_data,

    output signed [15:0] sound_out,

    output chip_pool_pkg::z80r_i_t       z80_1_i,
    input  chip_pool_pkg::z80r_o_t       z80_1_o,
    output chip_pool_pkg::ay8910_i_t [3:0] ay_i,
    input  chip_pool_pkg::ay8910_o_t [3:0] ay_o,
    output ram_pool_pkg::pram_i_t        pr_i,
    input  ram_pool_pkg::pram_o_t        pr_o
);

    localparam [24:0] INC_Z80 = 25'd1221797;
    localparam [24:0] INC_AY1 = 25'd662263;

    reg [24:0] acc_z80 = 25'd0;
    reg [24:0] acc_ay1 = 25'd0;
    always_ff @(posedge clk) begin
        acc_z80 <= {1'b0, acc_z80[23:0]} + INC_Z80;
        acc_ay1 <= {1'b0, acc_ay1[23:0]} + INC_AY1;
    end

    wire cen_z80 = acc_z80[24];

    reg ay_tog = 1'b0;
    always_ff @(posedge clk) if (cen_z80) ay_tog <= ~ay_tog;

    wire cen_ay  = cen_z80 & ay_tog;
    wire cen_ay1 = is_exctscc2 ? cen_ay : acc_ay1[24];

    localparam [13:0] NMI_DIV = 14'd12287;
    localparam [19:0] IRQ_DIV = 20'd655359;

    reg [13:0] nmi_div_cnt = 14'd0;
    reg [19:0] irq_div_cnt = 20'd0;
    wire nmi_tick = (nmi_div_cnt == 14'd0);
    wire irq_tick = (irq_div_cnt == 20'd0);

    always_ff @(posedge clk) begin
        if (reset) begin
            nmi_div_cnt <= NMI_DIV;
            irq_div_cnt <= IRQ_DIV;
        end else begin
            nmi_div_cnt <= nmi_tick ? NMI_DIV : (nmi_div_cnt - 14'd1);
            irq_div_cnt <= irq_tick ? IRQ_DIV : (irq_div_cnt - 20'd1);
        end
    end

    wire [15:0] A;
    wire  [7:0] cpu_dout;
    wire        mreq_n, iorq_n, rd_n, wr_n, m1_n;

    wire int_ack = cen_z80 & ~iorq_n & ~m1_n;

    reg int_n_r = 1'b1;
    always_ff @(posedge clk) begin
        if (reset)         int_n_r <= 1'b1;
        else if (irq_tick) int_n_r <= 1'b0;
        else if (int_ack)  int_n_r <= 1'b1;
    end

    reg [3:0] nmi_cnt = 4'd0;
    always_ff @(posedge clk) begin
        if (reset)                          nmi_cnt <= 4'd0;
        else if (nmi_tick)                  nmi_cnt <= 4'hF;
        else if (cen_z80 && nmi_cnt != 4'd0) nmi_cnt <= nmi_cnt - 4'd1;
    end
    wire nmi_n_r = (nmi_cnt == 4'd0);

    wire mem_wr = ~mreq_n & ~wr_n;

    wire cs_rom     = (A[15:12] <= 4'h8);
    wire cs_ram     = (A[15:11] == 5'b1010_0);
    wire cs_dac1    = (A == 16'hC008);
    wire cs_dac2    = (A == 16'hC009);
    wire cs_latchcl = (A == 16'hC00C);
    wire cs_latchrd = (A == 16'hC00D);

    assign rom_addr = A;

    reg [7:0] latch_reg = 8'd0;

    always_ff @(posedge clk) begin
        if (reset)                               latch_reg <= 8'd0;
        else if (sound_latch_wr)                 latch_reg <= sound_latch;
        else if (cen_z80 & mem_wr & cs_latchcl)  latch_reg <= 8'd0;
    end

    reg [5:0] dac1_reg = 6'd32;
    reg [5:0] dac2_reg = 6'd32;

    always_ff @(posedge clk) begin
        if (reset) begin
            dac1_reg <= 6'd32;
            dac2_reg <= 6'd32;
        end else if (cen_z80 & mem_wr) begin
            if (cs_dac1) dac1_reg <= cpu_dout[5:0];
            if (cs_dac2) dac2_reg <= cpu_dout[5:0];
        end
    end

    wire signed [16:0] dac1_signed = ($signed({10'd0, dac1_reg}) - 17'sd32) <<< 10;
    wire signed [16:0] dac2_signed = ($signed({10'd0, dac2_reg}) - 17'sd32) <<< 10;

    wire [7:0] ram_dout;

    assign pr_i.a_addr = 16'(A[10:0]);
    assign pr_i.a_d    = cpu_dout;
    assign pr_i.a_we   = cen_z80 & mem_wr & cs_ram;
    assign pr_i.b_addr = 16'(11'd0);
    assign pr_i.b_d    = 8'd0;
    assign pr_i.b_we   = 1'b0;
    assign ram_dout = pr_o.a_q;

    wire io_wr = cen_z80 & ~iorq_n & ~wr_n & m1_n;

    wire hit_82 = io_wr & (A[7:1] == 7'b1000_001);
    wire hit_86 = io_wr & (A[7:1] == 7'b1000_011);
    wire hit_8a = io_wr & (A[7:1] == 7'b1000_101);
    wire hit_8e = io_wr & (A[7:1] == 7'b1000_111);

    wire ay1_wr = is_exctscc2 ? hit_8a : hit_82;
    wire ay2_wr = is_exctscc2 ? hit_8e : hit_86;
    wire ay3_wr = is_exctscc2 ? 1'b0   : hit_8a;
    wire ay4_wr = is_exctscc2 ? 1'b0   : hit_8e;

    wire signed [17:0] ay1_x, ay2_x, ay3_x, ay4_x;

    es_ay ay1 (.clk(clk), .reset(reset), .cen(cen_ay1),
               .wr(ay1_wr), .a0(A[0]), .din(cpu_dout), .x(ay1_x),
               .ay_i(ay_i[0]), .ay_o(ay_o[0]));
    es_ay ay2 (.clk(clk), .reset(reset), .cen(cen_ay),
               .wr(ay2_wr), .a0(A[0]), .din(cpu_dout), .x(ay2_x),
               .ay_i(ay_i[1]), .ay_o(ay_o[1]));
    es_ay ay3 (.clk(clk), .reset(reset), .cen(cen_ay),
               .wr(ay3_wr), .a0(A[0]), .din(cpu_dout), .x(ay3_x),
               .ay_i(ay_i[2]), .ay_o(ay_o[2]));
    es_ay ay4 (.clk(clk), .reset(reset), .cen(cen_ay),
               .wr(ay4_wr), .a0(A[0]), .din(cpu_dout), .x(ay4_x),
               .ay_i(ay_i[3]), .ay_o(ay_o[3]));

    wire signed [19:0] ay_sum = {{2{ay1_x[17]}}, ay1_x} + {{2{ay2_x[17]}}, ay2_x}
                              + {{2{ay3_x[17]}}, ay3_x} + {{2{ay4_x[17]}}, ay4_x};

    // AY level = 85/1024 (0.083) of the chips' output scale (32768 = 1.0) per chip
    wire signed [29:0] ay_scaled = ay_sum * 30'sd85;
    wire signed [19:0] ay_lvl    = ay_scaled[29:10];

    wire signed [19:0] dac_sum = {{3{dac1_signed[16]}}, dac1_signed}
                               + {{3{dac2_signed[16]}}, dac2_signed};

    wire signed [19:0] mix = (dac_sum >>> 2) + (dac_sum >>> 4) + ay_lvl;

    assign sound_out = pause ? 16'sd0 : mix[15:0];

    reg [7:0] cpu_din;

    always_comb begin
        if      (cs_rom)     cpu_din = rom_data;
        else if (cs_ram)     cpu_din = ram_dout;
        else if (cs_latchrd) cpu_din = latch_reg;
        else                 cpu_din = 8'hFF;
    end

    assign A      = z80_1_o.a;
    assign cpu_dout = z80_1_o.dout;
    assign m1_n   = z80_1_o.m1_n;
    assign mreq_n = z80_1_o.mreq_n;
    assign iorq_n = z80_1_o.iorq_n;
    assign rd_n   = z80_1_o.rd_n;
    assign wr_n   = z80_1_o.wr_n;

    assign z80_1_i.reset_n = ~reset;
    assign z80_1_i.ce      = cen_z80 & ~pause;
    assign z80_1_i.int_n   = int_n_r;
    assign z80_1_i.nmi_n   = nmi_n_r;
    assign z80_1_i.di      = cpu_din;

endmodule

module es_ay
(
    input        clk,
    input        reset,
    input        cen,
    input        wr,
    input        a0,          // 0 = data write, 1 = address latch
    input  [7:0] din,
    output signed [17:0] x,   // AY output with the curve offset removed
    output chip_pool_pkg::ay8910_i_t ay_i,
    input  chip_pool_pkg::ay8910_o_t ay_o
);

    reg       pending = 1'b0;
    reg       bc1_lat = 1'b0;
    reg [7:0] din_lat = 8'd0;

    always_ff @(posedge clk) begin
        if (reset) pending <= 1'b0;
        else if (wr) begin
            pending <= 1'b1;
            bc1_lat <= a0;
            din_lat <= din;
        end else if (cen) pending <= 1'b0;
    end

    assign ay_i.rst    = reset;
    assign ay_i.ce     = cen;
    assign ay_i.sel    = 1'b1;
    assign ay_i.bc2    = 1'b1;
    assign ay_i.bdir   = pending;
    assign ay_i.bc1    = bc1_lat;
    assign ay_i.din    = din_lat;
    assign ay_i.ioa_in = 8'hFF;
    assign ay_i.iob_in = 8'hFF;
    assign ay_i.ym = 1'b0;

    // The mix carries the chip's output-curve offset (-12288 with every channel off); a slow high-pass removes it
    // (reset value = the idle level, so no step at power-up). One step per AY clock enable.
    reg  signed [32:0] dc = -33'sd402653184;
    assign x = $signed(ay_o.mix) - dc[32:15];
    always_ff @(posedge clk) begin
        if (reset)    dc <= -33'sd402653184;
        else if (cen) dc <= dc + 33'(x);
    end

endmodule
