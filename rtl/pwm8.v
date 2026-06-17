// pwm8.v
// Generates an 8-bit Pulse Width Modulated (PWM) signal.
// Used for smooth dimming of lights (0-255) and variable speed fan control.
// Running on the master clock ensures a high carrier frequency (e.g., 50 MHz / 256 = 195 kHz),
// which is completely flicker-free and suitable for LEDs or motor drivers.

module pwm8 (
    input  wire clk,
    input  wire rst_n,
    input  wire [7:0] duty,  // Duty cycle from 0 (always OFF) to 255 (nearly always ON)
    output reg  out          // PWM output signal
);

    reg [7:0] cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt <= 8'd0;
            out <= 1'b0;
        end else begin
            cnt <= cnt + 8'd1;
            out <= (cnt < duty);
        end
    end

endmodule
