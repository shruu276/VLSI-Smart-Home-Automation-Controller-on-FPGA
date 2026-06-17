// debounce.v
// Synchronizes and debounces an asynchronous input signal.
// Uses a 2-flip-flop synchronizer to prevent metastability,
// followed by an integration counter to debounce contact bounce/noise.

module debounce #(
    parameter integer CNT = 5 // Number of ticks the input must be stable
) (
    input  wire clk,
    input  wire rst_n,
    input  wire tick,         // Clock enable pulse (e.g., 10 Hz)
    input  wire async_in,     // Raw asynchronous input
    output reg  level,        // Debounced stable level
    output reg  rise_pulse    // Single clock cycle pulse on rising edge of debounced signal
);

    // 2-stage shift register for synchronization
    reg s1, s2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s1 <= 1'b0;
            s2 <= 1'b0;
        end else begin
            s1 <= async_in;
            s2 <= s1;
        end
    end

    // Debounce counter and stable state register
    reg [$clog2(CNT+1)-1:0] db_cnt;
    reg stable;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            db_cnt     <= 0;
            stable     <= 1'b0;
            level      <= 1'b0;
            rise_pulse <= 1'b0;
        end else begin
            rise_pulse <= 1'b0; // Default to 0, will pulse for a single clock cycle

            if (tick) begin
                if (s2 != stable) begin
                    if (db_cnt == CNT - 1) begin
                        stable <= s2;
                        db_cnt <= 0;
                    end else begin
                        db_cnt <= db_cnt + 1'b1;
                    end
                end else begin
                    db_cnt <= 0;
                end
            end

            // Edge and level generation (runs on master clock for low latency output once stable)
            if (stable && !level) begin
                level      <= 1'b1;
                rise_pulse <= 1'b1;
            end else if (!stable) begin
                level      <= 1'b0;
            end
        end
    end

endmodule
