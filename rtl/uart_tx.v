// uart_tx.v
// UART Transmitter module.
// Configurable clock frequency and baud rate.
// Inputs: tx_start (pulse), tx_data (byte).
// Outputs: tx_out (serial), tx_busy (active during transmission).

module uart_tx #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD_RATE = 115200
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tx_start,
    input  wire [7:0] tx_data,
    output reg        tx_out,
    output reg        tx_busy
);

    localparam integer BIT_CNT_MAX = CLK_HZ / BAUD_RATE;

    localparam [1:0] STATE_IDLE  = 2'b00,
                     STATE_START = 2'b01,
                     STATE_DATA  = 2'b10,
                     STATE_STOP  = 2'b11;

    reg [1:0] state;
    reg [$clog2(BIT_CNT_MAX)-1:0] clk_cnt;
    reg [2:0] bit_cnt;
    reg [7:0] tx_shift;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= STATE_IDLE;
            clk_cnt  <= 0;
            bit_cnt  <= 0;
            tx_shift <= 8'd0;
            tx_out   <= 1'b1;
            tx_busy  <= 1'b0;
        end else begin
            case (state)
                STATE_IDLE: begin
                    tx_out  <= 1'b1;
                    tx_busy <= 1'b0;
                    clk_cnt <= 0;
                    bit_cnt <= 0;
                    if (tx_start) begin
                        tx_shift <= tx_data;
                        tx_busy  <= 1'b1;
                        state    <= STATE_START;
                    end
                end

                STATE_START: begin
                    tx_out <= 1'b0; // Start bit
                    if (clk_cnt == BIT_CNT_MAX - 1) begin
                        clk_cnt <= 0;
                        state   <= STATE_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                STATE_DATA: begin
                    tx_out <= tx_shift[0];
                    if (clk_cnt == BIT_CNT_MAX - 1) begin
                        clk_cnt <= 0;
                        tx_shift <= {1'b0, tx_shift[7:1]};
                        if (bit_cnt == 7) begin
                            state <= STATE_STOP;
                        end else begin
                            bit_cnt <= bit_cnt + 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                STATE_STOP: begin
                    tx_out <= 1'b1; // Stop bit
                    if (clk_cnt == BIT_CNT_MAX - 1) begin
                        clk_cnt <= 0;
                        tx_busy <= 1'b0;
                        state   <= STATE_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= STATE_IDLE;
            endcase
        end
    end

endmodule
