// uart_rx.v
// UART Receiver module with 16x oversampling.
// Configurable clock frequency and baud rate.
// Output: rx_done (pulse) and rx_data (byte).

module uart_rx #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD_RATE = 115200
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       rx_in,
    output reg        rx_done,
    output reg  [7:0] rx_data
);

    localparam integer BIT_CNT_MAX = CLK_HZ / BAUD_RATE;
    localparam integer OVERSAMPLE_DIV = BIT_CNT_MAX / 16;

    // Synchronizer for rx_in to prevent metastability
    reg rx_s1, rx_s2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_s1 <= 1'b1;
            rx_s2 <= 1'b1;
        end else begin
            rx_s1 <= rx_in;
            rx_s2 <= rx_s1;
        end
    end

    // FSM States
    localparam [1:0] STATE_IDLE  = 2'b00,
                     STATE_START = 2'b01,
                     STATE_DATA  = 2'b10,
                     STATE_STOP  = 2'b11;

    reg [1:0] state;
    reg [$clog2(OVERSAMPLE_DIV)-1:0] clk_cnt;
    reg [3:0] sample_cnt; // 0..15 for oversampling
    reg [2:0] bit_cnt;    // 0..7 data bits
    reg [7:0] rx_shift;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= STATE_IDLE;
            clk_cnt     <= 0;
            sample_cnt  <= 0;
            bit_cnt     <= 0;
            rx_shift    <= 8'd0;
            rx_done     <= 1'b0;
            rx_data     <= 8'd0;
        end else begin
            rx_done <= 1'b0;

            case (state)
                STATE_IDLE: begin
                    clk_cnt    <= 0;
                    sample_cnt <= 0;
                    bit_cnt    <= 0;
                    if (rx_s2 == 1'b0) begin // Detect start bit (falling edge)
                        state <= STATE_START;
                    end
                end

                STATE_START: begin
                    if (clk_cnt == OVERSAMPLE_DIV - 1) begin
                        clk_cnt <= 0;
                        if (sample_cnt == 7) begin // Sample middle of start bit
                            if (rx_s2 == 1'b0) begin // Confirm start bit
                                sample_cnt <= 0;
                                state      <= STATE_DATA;
                            end else begin
                                state      <= STATE_IDLE; // False start
                            end
                        end else begin
                            sample_cnt <= sample_cnt + 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                STATE_DATA: begin
                    if (clk_cnt == OVERSAMPLE_DIV - 1) begin
                        clk_cnt <= 0;
                        if (sample_cnt == 15) begin
                            sample_cnt <= 0;
                            rx_shift   <= {rx_s2, rx_shift[7:1]};
                            if (bit_cnt == 7) begin
                                state <= STATE_STOP;
                            end else begin
                                bit_cnt <= bit_cnt + 1'b1;
                            end
                        end else begin
                            sample_cnt <= sample_cnt + 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                STATE_STOP: begin
                    if (clk_cnt == OVERSAMPLE_DIV - 1) begin
                        clk_cnt <= 0;
                        if (sample_cnt == 15) begin
                            if (rx_s2 == 1'b1) begin // Verify stop bit is High
                                rx_done <= 1'b1;
                                rx_data <= rx_shift;
                            end
                            state <= STATE_IDLE;
                        end else begin
                            sample_cnt <= sample_cnt + 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1'b1;
                    end
                end

                default: state <= STATE_IDLE;
            endcase
        end
    end

endmodule
