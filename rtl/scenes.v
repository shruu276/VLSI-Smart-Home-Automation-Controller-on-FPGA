// scenes.v
// Scene Lookup Table (ROM).
// Contains 8 preset scenes for lighting, fan speeds, and relay states.
// Recalling a scene immediately sets all outputs to the specified levels.

module scenes (
    input  wire        clk,
    input  wire  [2:0] idx,        // 3-bit index selecting one of 8 scenes
    output reg   [7:0] L0, L1, L2, L3, // PWM duty cycles for lights 0..3
    output reg   [7:0] F0, F1,     // PWM duty cycles for fans 0..1
    output reg   [3:0] R           // 4-bit relay socket states
);

    always @(posedge clk) begin
        case (idx)
            3'd0: begin // ALL OFF
                L0 <= 8'd0;   L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd0;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b0000;
            end
            3'd1: begin // EVENING (Relaxing ambient light)
                L0 <= 8'd80;  L1 <= 8'd50;  L2 <= 8'd20;  L3 <= 8'd0;
                F0 <= 8'd100; F1 <= 8'd0;
                R  <= 4'b0011; // Enable living room TV and charger relays
            end
            3'd2: begin // WORK / STUDY (Bright task lighting)
                L0 <= 8'd220; L1 <= 8'd200; L2 <= 8'd100; L3 <= 8'd0;
                F0 <= 8'd150; F1 <= 8'd80;
                R  <= 4'b0111; // PC and printer relays active
            end
            3'd3: begin // NIGHT (Very dim pathway, low fan)
                L0 <= 8'd15;  L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd15;
                F0 <= 8'd60;  F1 <= 8'd40;
                R  <= 4'b0000;
            end
            3'd4: begin // PARTY (Bright lights, full fan)
                L0 <= 8'd255; L1 <= 8'd255; L2 <= 8'd255; L3 <= 8'd100;
                F0 <= 8'd255; F1 <= 8'd255;
                R  <= 4'b1111;
            end
            3'd5: begin // AWAY / SECURITY (Simulate presence, security relays active)
                L0 <= 8'd0;   L1 <= 8'd0;   L2 <= 8'd50;  L3 <= 8'd0;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b1000; // Security system relay active
            end
            3'd6: begin // ECO MODE (Low light, low fan, energy saving)
                L0 <= 8'd40;  L1 <= 8'd30;  L2 <= 8'd20;  L3 <= 8'd10;
                F0 <= 8'd80;  F1 <= 8'd60;
                R  <= 4'b0001;
            end
            3'd7: begin // MAX POWER / FULL ON
                L0 <= 8'd255; L1 <= 8'd255; L2 <= 8'd255; L3 <= 8'd255;
                F0 <= 8'd255; F1 <= 8'd255;
                R  <= 4'b1111;
            end
            default: begin
                L0 <= 8'd0;   L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd0;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b0000;
            end
        endcase
    end

endmodule
