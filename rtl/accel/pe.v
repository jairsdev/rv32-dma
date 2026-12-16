`timescale 1ns/1ps
`default_nettype none

module pe #(
    // So para a demonstracao do UVM (plano de verificacao, 13.1): com o define
    // INJECT_BUG, o PE com BUG = 1 soma 1 a mais no primeiro produto de cada
    // tile. Sem o define, o parametro nao muda nada.
    parameter BUG = 0
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               en,
    input  wire               clr_acc,
    input  wire signed [7:0]  a_in,
    input  wire signed [7:0]  b_in,
    output reg  signed [7:0]  a_out,
    output reg  signed [7:0]  b_out,
    output reg  signed [31:0] acc_out,
    output wire signed [31:0] acc_next
);

    wire signed [15:0] prod;
    assign prod = a_in * b_in;

    // acc_next e o valor que o acumulador vai ter na proxima borda. O accel usa
    // isso para copiar C para o banco no mesmo ciclo em que entra o ultimo produto.
    wire signed [31:0] acc_base = clr_acc ? 32'sd0 : acc_out;
`ifdef INJECT_BUG
    // falha preparada para a demonstracao: soma 1 a mais no primeiro produto do tile
    assign acc_next = en ? (acc_base + {{16{prod[15]}}, prod} + ((BUG != 0 && clr_acc) ? 32'sd1 : 32'sd0))
                         : acc_base;
`else
    assign acc_next = en ? (acc_base + {{16{prod[15]}}, prod}) : acc_base;
`endif

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_out   <= 8'sd0;
            b_out   <= 8'sd0;
            acc_out <= 32'sd0;
        end else begin
            acc_out <= acc_next;

            // os operandos so andam para os vizinhos enquanto a malha esta rodando
            if (en) begin
                a_out <= a_in;
                b_out <= b_in;
            end
        end
    end

endmodule

`default_nettype wire
