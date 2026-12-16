`timescale 1ns/1ps
`default_nettype none

module top_synth #(
    parameter ARRAY_SIZE = 4,
    parameter PINGPONG   = 1,
    parameter MAX_BURST  = 16
)(
    input  wire        clk,
    input  wire        rst_n,
    output wire        irq,
    output wire        halt,

    // Porta I da CPU (IMEM externa)
    output wire        i_valid,
    output wire [31:0] i_addr,
    input  wire        i_ready,
    input  wire [31:0] i_rdata,

    // Interface SRAM do axi_mem_ctrl (DMEM externa)
    output wire [31:0] ram_addr,
    output wire [3:0]  ram_wr,
    output wire        ram_wr_req,
    output wire        ram_rd,
    output wire [31:0] ram_write_data,
    input  wire        ram_accept,
    input  wire        ram_ack,
    input  wire [31:0] ram_read_data
);

    localparam IW  = (ARRAY_SIZE > 1) ? $clog2(ARRAY_SIZE) : 1;
    localparam WPR = (ARRAY_SIZE + 3) / 4;
    localparam WW  = (WPR > 1) ? $clog2(WPR) : 1;

    // CPU Porta D
    wire        d_valid, d_ready;
    wire [31:0] d_addr, d_wdata, d_rdata;
    wire [3:0]  d_wstrb;

    rv32i_cpu u_cpu (
        .clk(clk), .rst_n(rst_n),
        .i_valid(i_valid), .i_addr(i_addr), .i_ready(i_ready), .i_rdata(i_rdata),
        .d_valid(d_valid), .d_addr(d_addr), .d_wstrb(d_wstrb), .d_wdata(d_wdata),
        .d_ready(d_ready), .d_rdata(d_rdata),
        .irq(irq), .halt(halt)
    );

    // Barramento AXI4: M0 (CPU), M1 (DMA), S0 (DMEM), S1 (DMA regs)
    wire [0:0]  m0_awid, m0_bid, m0_arid, m0_rid;
    wire [31:0] m0_awaddr, m0_wdata, m0_araddr, m0_rdata;
    wire [7:0]  m0_awlen, m0_arlen;
    wire [2:0]  m0_awsize, m0_arsize;
    wire [1:0]  m0_awburst, m0_arburst, m0_bresp, m0_rresp;
    wire [3:0]  m0_wstrb;
    wire        m0_awvalid, m0_awready, m0_wlast, m0_wvalid, m0_wready, m0_bvalid, m0_bready;
    wire        m0_arvalid, m0_arready, m0_rlast, m0_rvalid, m0_rready;

    wire [0:0]  m1_awid, m1_bid, m1_arid, m1_rid;
    wire [31:0] m1_awaddr, m1_wdata, m1_araddr, m1_rdata;
    wire [7:0]  m1_awlen, m1_arlen;
    wire [2:0]  m1_awsize, m1_arsize;
    wire [1:0]  m1_awburst, m1_arburst, m1_bresp, m1_rresp;
    wire [3:0]  m1_wstrb;
    wire        m1_awvalid, m1_awready, m1_wlast, m1_wvalid, m1_wready, m1_bvalid, m1_bready;
    wire        m1_arvalid, m1_arready, m1_rlast, m1_rvalid, m1_rready;

    wire [1:0]  s0_awid, s0_bid, s0_arid, s0_rid;
    wire [31:0] s0_awaddr, s0_wdata, s0_araddr, s0_rdata;
    wire [7:0]  s0_awlen, s0_arlen;
    wire [2:0]  s0_awsize, s0_arsize;
    wire [1:0]  s0_awburst, s0_arburst, s0_bresp, s0_rresp;
    wire [3:0]  s0_wstrb;
    wire        s0_awvalid, s0_awready, s0_wlast, s0_wvalid, s0_wready, s0_bvalid, s0_bready;
    wire        s0_arvalid, s0_arready, s0_rlast, s0_rvalid, s0_rready;

    wire [1:0]  s1_awid, s1_bid, s1_arid, s1_rid;
    wire [31:0] s1_awaddr, s1_wdata, s1_araddr, s1_rdata;
    wire [7:0]  s1_awlen, s1_arlen;
    wire [2:0]  s1_awsize, s1_arsize;
    wire [1:0]  s1_awburst, s1_arburst, s1_bresp, s1_rresp;
    wire [3:0]  s1_wstrb;
    wire        s1_awvalid, s1_awready, s1_wlast, s1_wvalid, s1_wready, s1_bvalid, s1_bready;
    wire        s1_arvalid, s1_arready, s1_rlast, s1_rvalid, s1_rready;

    cpu_axi_adapter #(.ID_W(1)) u_adapter (
        .clk(clk), .rst_n(rst_n),
        .d_valid(d_valid), .d_addr(d_addr), .d_wstrb(d_wstrb), .d_wdata(d_wdata),
        .d_ready(d_ready), .d_rdata(d_rdata),
        .m_awid(m0_awid), .m_awaddr(m0_awaddr), .m_awlen(m0_awlen), .m_awsize(m0_awsize),
        .m_awburst(m0_awburst), .m_awvalid(m0_awvalid), .m_awready(m0_awready),
        .m_wdata(m0_wdata), .m_wstrb(m0_wstrb), .m_wlast(m0_wlast), .m_wvalid(m0_wvalid),
        .m_wready(m0_wready),
        .m_bid(m0_bid), .m_bresp(m0_bresp), .m_bvalid(m0_bvalid), .m_bready(m0_bready),
        .m_arid(m0_arid), .m_araddr(m0_araddr), .m_arlen(m0_arlen), .m_arsize(m0_arsize),
        .m_arburst(m0_arburst), .m_arvalid(m0_arvalid), .m_arready(m0_arready),
        .m_rid(m0_rid), .m_rdata(m0_rdata), .m_rresp(m0_rresp), .m_rlast(m0_rlast),
        .m_rvalid(m0_rvalid), .m_rready(m0_rready)
    );

    axi_xbar #(.ID_W(1)) u_xbar (
        .clk(clk), .rst_n(rst_n),
        .m0_awid(m0_awid), .m0_awaddr(m0_awaddr), .m0_awlen(m0_awlen), .m0_awsize(m0_awsize),
        .m0_awburst(m0_awburst), .m0_awvalid(m0_awvalid), .m0_awready(m0_awready),
        .m0_wdata(m0_wdata), .m0_wstrb(m0_wstrb), .m0_wlast(m0_wlast), .m0_wvalid(m0_wvalid),
        .m0_wready(m0_wready),
        .m0_bid(m0_bid), .m0_bresp(m0_bresp), .m0_bvalid(m0_bvalid), .m0_bready(m0_bready),
        .m0_arid(m0_arid), .m0_araddr(m0_araddr), .m0_arlen(m0_arlen), .m0_arsize(m0_arsize),
        .m0_arburst(m0_arburst), .m0_arvalid(m0_arvalid), .m0_arready(m0_arready),
        .m0_rid(m0_rid), .m0_rdata(m0_rdata), .m0_rresp(m0_rresp), .m0_rlast(m0_rlast),
        .m0_rvalid(m0_rvalid), .m0_rready(m0_rready),
        .m1_awid(m1_awid), .m1_awaddr(m1_awaddr), .m1_awlen(m1_awlen), .m1_awsize(m1_awsize),
        .m1_awburst(m1_awburst), .m1_awvalid(m1_awvalid), .m1_awready(m1_awready),
        .m1_wdata(m1_wdata), .m1_wstrb(m1_wstrb), .m1_wlast(m1_wlast), .m1_wvalid(m1_wvalid),
        .m1_wready(m1_wready),
        .m1_bid(m1_bid), .m1_bresp(m1_bresp), .m1_bvalid(m1_bvalid), .m1_bready(m1_bready),
        .m1_arid(m1_arid), .m1_araddr(m1_araddr), .m1_arlen(m1_arlen), .m1_arsize(m1_arsize),
        .m1_arburst(m1_arburst), .m1_arvalid(m1_arvalid), .m1_arready(m1_arready),
        .m1_rid(m1_rid), .m1_rdata(m1_rdata), .m1_rresp(m1_rresp), .m1_rlast(m1_rlast),
        .m1_rvalid(m1_rvalid), .m1_rready(m1_rready),
        .s0_awid(s0_awid), .s0_awaddr(s0_awaddr), .s0_awlen(s0_awlen), .s0_awsize(s0_awsize),
        .s0_awburst(s0_awburst), .s0_awvalid(s0_awvalid), .s0_awready(s0_awready),
        .s0_wdata(s0_wdata), .s0_wstrb(s0_wstrb), .s0_wlast(s0_wlast), .s0_wvalid(s0_wvalid),
        .s0_wready(s0_wready),
        .s0_bid(s0_bid), .s0_bresp(s0_bresp), .s0_bvalid(s0_bvalid), .s0_bready(s0_bready),
        .s0_arid(s0_arid), .s0_araddr(s0_araddr), .s0_arlen(s0_arlen), .s0_arsize(s0_arsize),
        .s0_arburst(s0_arburst), .s0_arvalid(s0_arvalid), .s0_arready(s0_arready),
        .s0_rid(s0_rid), .s0_rdata(s0_rdata), .s0_rresp(s0_rresp), .s0_rlast(s0_rlast),
        .s0_rvalid(s0_rvalid), .s0_rready(s0_rready),
        .s1_awid(s1_awid), .s1_awaddr(s1_awaddr), .s1_awlen(s1_awlen), .s1_awsize(s1_awsize),
        .s1_awburst(s1_awburst), .s1_awvalid(s1_awvalid), .s1_awready(s1_awready),
        .s1_wdata(s1_wdata), .s1_wstrb(s1_wstrb), .s1_wlast(s1_wlast), .s1_wvalid(s1_wvalid),
        .s1_wready(s1_wready),
        .s1_bid(s1_bid), .s1_bresp(s1_bresp), .s1_bvalid(s1_bvalid), .s1_bready(s1_bready),
        .s1_arid(s1_arid), .s1_araddr(s1_araddr), .s1_arlen(s1_arlen), .s1_arsize(s1_arsize),
        .s1_arburst(s1_arburst), .s1_arvalid(s1_arvalid), .s1_arready(s1_arready),
        .s1_rid(s1_rid), .s1_rdata(s1_rdata), .s1_rresp(s1_rresp), .s1_rlast(s1_rlast),
        .s1_rvalid(s1_rvalid), .s1_rready(s1_rready)
    );

    // Frontend AXI4 da DMEM (sem a matriz SRAM de 64 KiB)
    wire [3:0]  s0_awid4 = {2'b00, s0_awid};
    wire [3:0]  s0_arid4 = {2'b00, s0_arid};
    wire [3:0]  s0_bid4, s0_rid4;
    assign s0_bid = s0_bid4[1:0];
    assign s0_rid = s0_rid4[1:0];

    wire [3:0]  dm_awid, dm_arid, dm_bid, dm_rid;
    wire [31:0] dm_awaddr, dm_araddr, dm_wdata, dm_rdata_raw, dm_rdata;
    wire [7:0]  dm_awlen, dm_arlen;
    wire [2:0]  dm_awsize, dm_arsize;
    wire [1:0]  dm_awburst, dm_arburst, dm_bresp, dm_rresp;
    wire [3:0]  dm_wstrb;
    wire        dm_awvalid, dm_awready, dm_wlast, dm_wvalid, dm_wready, dm_bvalid, dm_bready;
    wire        dm_arvalid, dm_arready, dm_rlast, dm_rvalid, dm_rready;
    wire [7:0]  ram_len_unused;
    wire [2:0]  ram_size_unused;
    wire [1:0]  resp_addr_lo;
    wire [2:0]  resp_size;
    wire [31:0] ram_addr_raw;

    assign ram_addr = {ram_addr_raw[31:2], 2'b00};

    axi_address_decoder u_mem_decoder (
        .aclk(clk), .aresetn(rst_n),
        .s_axi_awid(s0_awid4), .s_axi_awaddr(s0_awaddr), .s_axi_awlen(s0_awlen),
        .s_axi_awsize(s0_awsize), .s_axi_awburst(s0_awburst),
        .s_axi_awvalid(s0_awvalid), .s_axi_awready(s0_awready),
        .s_axi_wdata(s0_wdata), .s_axi_wstrb(s0_wstrb), .s_axi_wlast(s0_wlast),
        .s_axi_wvalid(s0_wvalid), .s_axi_wready(s0_wready),
        .s_axi_bid(s0_bid4), .s_axi_bresp(s0_bresp), .s_axi_bvalid(s0_bvalid), .s_axi_bready(s0_bready),
        .s_axi_arid(s0_arid4), .s_axi_araddr(s0_araddr), .s_axi_arlen(s0_arlen),
        .s_axi_arsize(s0_arsize), .s_axi_arburst(s0_arburst),
        .s_axi_arvalid(s0_arvalid), .s_axi_arready(s0_arready),
        .s_axi_rid(s0_rid4), .s_axi_rdata(s0_rdata), .s_axi_rresp(s0_rresp),
        .s_axi_rlast(s0_rlast), .s_axi_rvalid(s0_rvalid), .s_axi_rready(s0_rready),
        .m_axi_awid(dm_awid), .m_axi_awaddr(dm_awaddr), .m_axi_awlen(dm_awlen),
        .m_axi_awsize(dm_awsize), .m_axi_awburst(dm_awburst),
        .m_axi_awvalid(dm_awvalid), .m_axi_awready(dm_awready),
        .m_axi_wdata(dm_wdata), .m_axi_wstrb(dm_wstrb), .m_axi_wlast(dm_wlast),
        .m_axi_wvalid(dm_wvalid), .m_axi_wready(dm_wready),
        .m_axi_bid(dm_bid), .m_axi_bresp(dm_bresp), .m_axi_bvalid(dm_bvalid), .m_axi_bready(dm_bready),
        .m_axi_arid(dm_arid), .m_axi_araddr(dm_araddr), .m_axi_arlen(dm_arlen),
        .m_axi_arsize(dm_arsize), .m_axi_arburst(dm_arburst),
        .m_axi_arvalid(dm_arvalid), .m_axi_arready(dm_arready),
        .m_axi_rid(dm_rid), .m_axi_rdata(dm_rdata), .m_axi_rresp(dm_rresp), .m_axi_rlast(dm_rlast),
        .m_axi_rvalid(dm_rvalid), .m_axi_rready(dm_rready)
    );

    axi_transaction_manager u_mem_manager (
        .clk_i(clk), .rst_i(~rst_n),
        .axi_awvalid_i(dm_awvalid), .axi_awaddr_i(dm_awaddr), .axi_awid_i(dm_awid),
        .axi_awlen_i(dm_awlen), .axi_awburst_i(dm_awburst), .axi_awsize_i(dm_awsize),
        .axi_wvalid_i(dm_wvalid), .axi_wdata_i(dm_wdata), .axi_wstrb_i(dm_wstrb), .axi_wlast_i(dm_wlast),
        .axi_bready_i(dm_bready),
        .axi_arvalid_i(dm_arvalid), .axi_araddr_i(dm_araddr), .axi_arid_i(dm_arid),
        .axi_arlen_i(dm_arlen), .axi_arburst_i(dm_arburst), .axi_arsize_i(dm_arsize),
        .axi_rready_i(dm_rready),
        .ram_accept_i(ram_accept), .ram_ack_i(ram_ack), .ram_error_i(1'b0),
        .ram_read_data_i(ram_read_data),
        .axi_awready_o(dm_awready), .axi_wready_o(dm_wready),
        .axi_bvalid_o(dm_bvalid), .axi_bresp_o(dm_bresp), .axi_bid_o(dm_bid),
        .axi_arready_o(dm_arready),
        .axi_rvalid_o(dm_rvalid), .axi_rdata_o(dm_rdata_raw), .axi_rresp_o(dm_rresp),
        .axi_rid_o(dm_rid), .axi_rlast_o(dm_rlast),
        .ram_wr_o(ram_wr), .ram_rd_o(ram_rd), .ram_len_o(ram_len_unused),
        .ram_addr_o(ram_addr_raw), .ram_write_data_o(ram_write_data),
        .ram_size_o(ram_size_unused), .ram_wr_req_o(ram_wr_req),
        .resp_addr_lo_o(resp_addr_lo), .resp_size_o(resp_size)
    );

    axi_narrow_read_align u_mem_align (
        .rdata_raw(dm_rdata_raw), .addr_lo(resp_addr_lo), .axsize(resp_size),
        .rdata_aligned(dm_rdata)
    );

    // DMA e acelerador
    wire          buf_a_we, buf_b_we, buf_bank;
    wire [IW-1:0] buf_row;
    wire [WW-1:0] buf_word;
    wire [31:0]   buf_wdata;
    wire          tile_start, tile_bank, first_k, last_k;
    wire          acc_busy, acc_active, tile_done, c_valid, c_release, c_rd;
    wire [IW-1:0] c_row, c_col;
    wire [31:0]   c_rdata;

    dma #(
        .ARRAY_SIZE (ARRAY_SIZE),
        .PINGPONG   (PINGPONG),
        .MAX_BURST  (MAX_BURST),
        .ID_W       (1),
        .S_ID_W     (2)
    ) u_dma (
        .clk(clk), .rst_n(rst_n), .irq(irq),
        .s_awid(s1_awid), .s_awaddr(s1_awaddr), .s_awlen(s1_awlen), .s_awsize(s1_awsize),
        .s_awburst(s1_awburst), .s_awvalid(s1_awvalid), .s_awready(s1_awready),
        .s_wdata(s1_wdata), .s_wstrb(s1_wstrb), .s_wlast(s1_wlast), .s_wvalid(s1_wvalid),
        .s_wready(s1_wready),
        .s_bid(s1_bid), .s_bresp(s1_bresp), .s_bvalid(s1_bvalid), .s_bready(s1_bready),
        .s_arid(s1_arid), .s_araddr(s1_araddr), .s_arlen(s1_arlen), .s_arsize(s1_arsize),
        .s_arburst(s1_arburst), .s_arvalid(s1_arvalid), .s_arready(s1_arready),
        .s_rid(s1_rid), .s_rdata(s1_rdata), .s_rresp(s1_rresp), .s_rlast(s1_rlast),
        .s_rvalid(s1_rvalid), .s_rready(s1_rready),
        .m_awid(m1_awid), .m_awaddr(m1_awaddr), .m_awlen(m1_awlen), .m_awsize(m1_awsize),
        .m_awburst(m1_awburst), .m_awlock(), .m_awcache(), .m_awprot(),
        .m_awvalid(m1_awvalid), .m_awready(m1_awready),
        .m_wdata(m1_wdata), .m_wstrb(m1_wstrb), .m_wlast(m1_wlast), .m_wvalid(m1_wvalid),
        .m_wready(m1_wready),
        .m_bid(m1_bid), .m_bresp(m1_bresp), .m_bvalid(m1_bvalid), .m_bready(m1_bready),
        .m_arid(m1_arid), .m_araddr(m1_araddr), .m_arlen(m1_arlen), .m_arsize(m1_arsize),
        .m_arburst(m1_arburst), .m_arlock(), .m_arcache(), .m_arprot(),
        .m_arvalid(m1_arvalid), .m_arready(m1_arready),
        .m_rid(m1_rid), .m_rdata(m1_rdata), .m_rresp(m1_rresp), .m_rlast(m1_rlast),
        .m_rvalid(m1_rvalid), .m_rready(m1_rready),
        .buf_a_we(buf_a_we), .buf_b_we(buf_b_we), .buf_bank(buf_bank), .buf_row(buf_row),
        .buf_word(buf_word), .buf_wdata(buf_wdata),
        .tile_start(tile_start), .tile_bank(tile_bank), .first_k(first_k), .last_k(last_k),
        .busy(acc_busy), .acc_active(acc_active), .tile_done(tile_done),
        .c_valid(c_valid), .c_release(c_release), .c_rd(c_rd), .c_row(c_row), .c_col(c_col),
        .c_rdata(c_rdata)
    );

    accel #(.ARRAY_SIZE(ARRAY_SIZE), .PINGPONG(PINGPONG)) u_accel (
        .clk(clk), .rst_n(rst_n),
        .buf_a_we(buf_a_we), .buf_b_we(buf_b_we), .buf_bank(buf_bank), .buf_row(buf_row),
        .buf_word(buf_word), .buf_wdata(buf_wdata),
        .tile_start(tile_start), .tile_bank(tile_bank), .first_k(first_k), .last_k(last_k),
        .busy(acc_busy), .acc_active(acc_active), .tile_done(tile_done),
        .c_valid(c_valid), .c_release(c_release), .c_rd(c_rd), .c_row(c_row), .c_col(c_col),
        .c_rdata(c_rdata)
    );

endmodule

`default_nettype wire
