// proto.v
// UART Binary Protocol Parser and Transmitter.
// Parses frames from Host (ESP32/PC) -> FPGA: 0xAA <cmd> <len> <payload...> <xor>
// Formats and sends telemetry from FPGA -> Host: 0x55 <evt> <len> <payload...> <xor>
//
// Commands (Host -> FPGA):
//   0x01 (SET_DUTY):       len=2, payload=[ch, val] (ch: 0..3 lights, 4..5 fans)
//   0x02 (SET_RELAY):      len=1, payload=[mask] (4-bit relay mask)
//   0x03 (LOAD_SCENE):     len=1, payload=[idx] (3-bit scene index)
//   0x04 (SET_NIGHT_MODE): len=1, payload=[on_off] (0 or 1)
//
// Telemetry (FPGA -> Host):
//   0x81 (STATUS):  len=9, payload=[L0, L1, L2, L3, F0, F1, relays, flags, temp] (flags: bit0=alarm, bit1=night)
//   0x82 (SENSOR):  len=4, payload=[pir, dark, overcur, temp] (sent on sensor state change)

module proto #(
    parameter integer CLK_HZ = 50_000_000
) (
    input  wire        clk,
    input  wire        rst_n,
    
    // UART RX Interface
    input  wire        rx_done,
    input  wire  [7:0] rx_data,
    
    // UART TX Interface
    output reg         tx_start,
    output reg   [7:0] tx_data,
    input  wire        tx_busy,
    
    // System Outputs (from parsed Host commands)
    output reg         cmd_set_duty,
    output reg   [2:0] cmd_duty_ch,
    output reg   [7:0] cmd_duty_val,
    
    output reg         cmd_set_relay,
    output reg   [3:0] cmd_relay_mask,
    
    output reg         cmd_load_scene,
    output reg   [2:0] cmd_scene_idx,
    
    output reg         cmd_set_night_mode,
    output reg         cmd_night_mode_on,
    
    // System Inputs (for Telemetry Generation)
    input  wire  [7:0] duty_L0, duty_L1, duty_L2, duty_L3,
    input  wire  [7:0] duty_F0, duty_F1,
    input  wire  [3:0] relays,
    input  wire        alarm_active,
    input  wire        night_mode,
    input  wire        pir,
    input  wire        dark,
    input  wire        overcur,
    input  wire  [7:0] temp_val,
    input  wire        tick_1s         // Pulse once every second for status report
);

    // ==========================================
    // 1. RECEIVER PATH (Parsing Host -> FPGA)
    // ==========================================
    localparam [2:0] RX_SYNC    = 3'd0,
                     RX_CMD     = 3'd1,
                     RX_LEN     = 3'd2,
                     RX_PAYLOAD = 3'd3,
                     RX_XOR     = 3'd4;

    reg [2:0] rx_state;
    reg [7:0] rx_cmd_reg;
    reg [7:0] rx_len_reg;
    reg [7:0] rx_payload_buf [0:7];
    reg [2:0] rx_pay_idx;
    reg [7:0] rx_xor_calc;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state           <= RX_SYNC;
            rx_cmd_reg         <= 8'd0;
            rx_len_reg         <= 8'd0;
            rx_pay_idx         <= 3'd0;
            rx_xor_calc        <= 8'd0;
            cmd_set_duty       <= 1'b0;
            cmd_duty_ch        <= 3'd0;
            cmd_duty_val       <= 8'd0;
            cmd_set_relay      <= 1'b0;
            cmd_relay_mask     <= 4'd0;
            cmd_load_scene     <= 1'b0;
            cmd_scene_idx      <= 3'd0;
            cmd_set_night_mode <= 1'b0;
            cmd_night_mode_on  <= 1'b0;
        end else begin
            // Clear command strobes by default
            cmd_set_duty       <= 1'b0;
            cmd_set_relay      <= 1'b0;
            cmd_load_scene     <= 1'b0;
            cmd_set_night_mode <= 1'b0;

            if (rx_done) begin
                case (rx_state)
                    RX_SYNC: begin
                        if (rx_data == 8'hAA) begin
                            rx_xor_calc <= 8'hAA;
                            rx_state    <= RX_CMD;
                        end
                    end

                    RX_CMD: begin
                        rx_cmd_reg  <= rx_data;
                        rx_xor_calc <= rx_xor_calc ^ rx_data;
                        rx_state    <= RX_LEN;
                    end

                    RX_LEN: begin
                        rx_len_reg  <= rx_data;
                        rx_xor_calc <= rx_xor_calc ^ rx_data;
                        rx_pay_idx  <= 3'd0;
                        if (rx_data == 8'd0) begin
                            rx_state <= RX_XOR;
                        end else if (rx_data <= 8'd8) begin
                            rx_state <= RX_PAYLOAD;
                        end else begin
                            rx_state <= RX_SYNC; // Invalid packet size
                        end
                    end

                    RX_PAYLOAD: begin
                        rx_payload_buf[rx_pay_idx] <= rx_data;
                        rx_xor_calc                <= rx_xor_calc ^ rx_data;
                        rx_pay_idx                 <= rx_pay_idx + 1'b1;
                        if (rx_pay_idx == rx_len_reg - 1'b1) begin
                            rx_state <= RX_XOR;
                        end
                    end

                    RX_XOR: begin
                        if (rx_data == rx_xor_calc) begin
                            // Dispatch Command
                            case (rx_cmd_reg)
                                8'h01: begin // SET_DUTY
                                    if (rx_len_reg >= 2) begin
                                        cmd_set_duty <= 1'b1;
                                        cmd_duty_ch  <= rx_payload_buf[0][2:0];
                                        cmd_duty_val <= rx_payload_buf[1];
                                    end
                                end
                                8'h02: begin // SET_RELAY
                                    if (rx_len_reg >= 1) begin
                                        cmd_set_relay  <= 1'b1;
                                        cmd_relay_mask <= rx_payload_buf[0][3:0];
                                    end
                                end
                                8'h03: begin // LOAD_SCENE
                                    if (rx_len_reg >= 1) begin
                                        cmd_load_scene <= 1'b1;
                                        cmd_scene_idx  <= rx_payload_buf[0][2:0];
                                    end
                                end
                                8'h04: begin // SET_NIGHT_MODE
                                    if (rx_len_reg >= 1) begin
                                        cmd_set_night_mode <= 1'b1;
                                        cmd_night_mode_on  <= rx_payload_buf[0][0];
                                    end
                                end
                                default: ;
                            endcase
                        end
                        rx_state <= RX_SYNC;
                    end

                    default: rx_state <= RX_SYNC;
                endcase
            end
        end
    end

    // ==========================================
    // 2. SENSOR CHANGE DETECTION
    // ==========================================
    reg prev_pir, prev_dark, prev_overcur;
    reg sensor_changed;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prev_pir       <= 1'b0;
            prev_dark      <= 1'b0;
            prev_overcur   <= 1'b0;
            sensor_changed <= 1'b0;
        end else begin
            prev_pir     <= pir;
            prev_dark    <= dark;
            prev_overcur <= overcur;

            if ((pir != prev_pir) || (dark != prev_dark) || (overcur != prev_overcur)) begin
                sensor_changed <= 1'b1;
            end else begin
                sensor_changed <= 1'b0;
            end
        end
    end

    // ==========================================
    // 3. TRANSMITTER PATH (FPGA -> Host Telemetry)
    // ==========================================
    localparam [2:0] TX_IDLE      = 3'd0,
                     TX_START     = 3'd1,
                     TX_SEND_BYTE = 3'd2,
                     TX_WAIT_BUSY = 3'd3,
                     TX_WAIT_DONE = 3'd4;

    reg [2:0] tx_state;
    reg [7:0] tx_frame [0:12]; // Buffer up to 13 bytes (header + cmd + len + 9 pay + xor)
    reg [3:0] tx_len_total;
    reg [3:0] tx_idx;
    reg [7:0] tx_xor_calc;

    reg send_status_pending;
    reg send_sensor_pending;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state            <= TX_IDLE;
            tx_start            <= 1'b0;
            tx_data             <= 8'd0;
            tx_len_total        <= 4'd0;
            tx_idx              <= 4'd0;
            tx_xor_calc         <= 8'd0;
            send_status_pending <= 1'b0;
            send_sensor_pending <= 1'b0;
        end else begin
            tx_start <= 1'b0;

            // Catch requests
            if (tick_1s) begin
                send_status_pending <= 1'b1;
            end
            if (sensor_changed) begin
                send_sensor_pending <= 1'b1;
            end

            case (tx_state)
                TX_IDLE: begin
                    if (send_status_pending) begin
                        send_status_pending <= 1'b0;
                        
                        // Construct STATUS frame
                        tx_frame[0]  <= 8'h55; // Sync byte
                        tx_frame[1]  <= 8'h81; // CMD: STATUS (0x81)
                        tx_frame[2]  <= 8'd9;  // LEN: 9 bytes
                        tx_frame[3]  <= duty_L0;
                        tx_frame[4]  <= duty_L1;
                        tx_frame[5]  <= duty_L2;
                        tx_frame[6]  <= duty_L3;
                        tx_frame[7]  <= duty_F0;
                        tx_frame[8]  <= duty_F1;
                        tx_frame[9]  <= {4'd0, relays};
                        tx_frame[10] <= {6'd0, night_mode, alarm_active};
                        tx_frame[11] <= temp_val;
                        
                        // Calculate checksum
                        tx_frame[12] <= 8'h55 ^ 8'h81 ^ 8'd9 ^ duty_L0 ^ duty_L1 ^ duty_L2 ^ duty_L3 ^
                                        duty_F0 ^ duty_F1 ^ {4'd0, relays} ^ {6'd0, night_mode, alarm_active} ^ temp_val;

                        tx_len_total <= 4'd13;
                        tx_idx       <= 4'd0;
                        tx_state     <= TX_START;
                    end else if (send_sensor_pending) begin
                        send_sensor_pending <= 1'b0;
                        
                        // Construct SENSOR frame
                        tx_frame[0] <= 8'h55; // Sync byte
                        tx_frame[1] <= 8'h82; // CMD: SENSOR (0x82)
                        tx_frame[2] <= 8'd4;  // LEN: 4 bytes
                        tx_frame[3] <= {7'd0, pir};
                        tx_frame[4] <= {7'd0, dark};
                        tx_frame[5] <= {7'd0, overcur};
                        tx_frame[6] <= temp_val;
                        
                        // Calculate checksum
                        tx_frame[7] <= 8'h55 ^ 8'h82 ^ 8'd4 ^ {7'd0, pir} ^ {7'd0, dark} ^ {7'd0, overcur} ^ temp_val;

                        tx_len_total <= 4'd8;
                        tx_idx       <= 4'd0;
                        tx_state     <= TX_START;
                    end
                end

                TX_START: begin
                    if (!tx_busy) begin
                        tx_data  <= tx_frame[tx_idx];
                        tx_start <= 1'b1;
                        tx_state <= TX_WAIT_BUSY;
                    end
                end

                TX_WAIT_BUSY: begin
                    if (tx_busy) begin
                        tx_state <= TX_WAIT_DONE;
                    end
                end

                TX_WAIT_DONE: begin
                    if (!tx_busy) begin
                        if (tx_idx == tx_len_total - 1'b1) begin
                            tx_state <= TX_IDLE;
                        end else begin
                            tx_idx   <= tx_idx + 1'b1;
                            tx_state <= TX_START;
                        end
                    end
                end

                default: tx_state <= TX_IDLE;
            endcase
        end
    end

endmodule
