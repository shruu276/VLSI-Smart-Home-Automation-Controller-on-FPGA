// ============================================================================
// COMBINED RTL DESIGN FOR SMART HOME AUTOMATION CONTROLLER ON FPGA
// ============================================================================
// Suitable for copy-pasting directly into a single file (e.g., design.v on EDA Playground)
//
// Contains:
//   1. clk_en.v      - Clock-enable tick generator (1 kHz and 10 Hz ticks)
//   2. debounce.v    - Asynchronous 2FF synchronizer and integration debouncer
//   3. pwm8.v        - 8-bit Pulse Width Modulator
//   4. scenes.v      - Scene Preset Lookup Table (ROM)
//   5. uart_rx.v     - Oversampled UART Receiver (16x oversampling)
//   6. uart_tx.v     - UART Transmitter
//   7. proto.v       - Binary packet protocol parser and telemetry generator
//   8. ctrl_fsm.v    - Central priority FSM controller
//   9. top.v         - Top-level wrapper integrating all submodules
// ============================================================================

// ==========================================
// 1. clk_en.v
// ==========================================
module clk_en #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer TICK_HZ = 1000
) (
    input  wire clk,
    input  wire rst_n,
    output reg  tick
);
    localparam integer DIV = CLK_HZ / TICK_HZ;
    reg [$clog2(DIV)-1:0] cnt;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt  <= 0;
            tick <= 1'b0;
        end else begin
            tick <= 1'b0;
            if (cnt == DIV - 1) begin
                cnt  <= 0;
                tick <= 1'b1;
            end else begin
                cnt <= cnt + 1'b1;
            end
        end
    end
endmodule

// ==========================================
// 2. debounce.v
// ==========================================
module debounce #(
    parameter integer CNT = 5
) (
    input  wire clk,
    input  wire rst_n,
    input  wire tick,
    input  wire async_in,
    output reg  level,
    output reg  rise_pulse
);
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

    reg [$clog2(CNT+1)-1:0] db_cnt;
    reg stable;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            db_cnt     <= 0;
            stable     <= 1'b0;
            level      <= 1'b0;
            rise_pulse <= 1'b0;
        end else begin
            rise_pulse <= 1'b0;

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

            if (stable && !level) begin
                level      <= 1'b1;
                rise_pulse <= 1'b1;
            end else if (!stable) begin
                level      <= 1'b0;
            end
        end
    end
endmodule

// ==========================================
// 3. pwm8.v
// ==========================================
module pwm8 (
    input  wire clk,
    input  wire rst_n,
    input  wire [7:0] duty,
    output reg  out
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

// ==========================================
// 4. scenes.v
// ==========================================
module scenes (
    input  wire        clk,
    input  wire  [2:0] idx,
    output reg   [7:0] L0, L1, L2, L3,
    output reg   [7:0] F0, F1,
    output reg   [3:0] R
);
    always @(posedge clk) begin
        case (idx)
            3'd0: begin // ALL OFF
                L0 <= 8'd0;   L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd0;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b0000;
            end
            3'd1: begin // EVENING
                L0 <= 8'd80;  L1 <= 8'd50;  L2 <= 8'd20;  L3 <= 8'd0;
                F0 <= 8'd100; F1 <= 8'd0;
                R  <= 4'b0011;
            end
            3'd2: begin // WORK
                L0 <= 8'd220; L1 <= 8'd200; L2 <= 8'd100; L3 <= 8'd0;
                F0 <= 8'd150; F1 <= 8'd80;
                R  <= 4'b0111;
            end
            3'd3: begin // NIGHT
                L0 <= 8'd15;  L1 <= 8'd0;   L2 <= 8'd0;   L3 <= 8'd15;
                F0 <= 8'd60;  F1 <= 8'd40;
                R  <= 4'b0000;
            end
            3'd4: begin // PARTY
                L0 <= 8'd255; L1 <= 8'd255; L2 <= 8'd255; L3 <= 8'd100;
                F0 <= 8'd255; F1 <= 8'd255;
                R  <= 4'b1111;
            end
            3'd5: begin // AWAY
                L0 <= 8'd0;   L1 <= 8'd0;   L2 <= 8'd50;  L3 <= 8'd0;
                F0 <= 8'd0;   F1 <= 8'd0;
                R  <= 4'b1000;
            end
            3'd6: begin // ECO MODE
                L0 <= 8'd40;  L1 <= 8'd30;  L2 <= 8'd20;  L3 <= 8'd10;
                F0 <= 8'd80;  F1 <= 8'd60;
                R  <= 4'b0001;
            end
            3'd7: begin // MAX POWER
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

// ==========================================
// 5. uart_rx.v
// ==========================================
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

    localparam [1:0] STATE_IDLE  = 2'b00,
                     STATE_START = 2'b01,
                     STATE_DATA  = 2'b10,
                     STATE_STOP  = 2'b11;

    reg [1:0] state;
    reg [$clog2(OVERSAMPLE_DIV)-1:0] clk_cnt;
    reg [3:0] sample_cnt;
    reg [2:0] bit_cnt;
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
                    if (rx_s2 == 1'b0) begin
                        state <= STATE_START;
                    end
                end

                STATE_START: begin
                    if (clk_cnt == OVERSAMPLE_DIV - 1) begin
                        clk_cnt <= 0;
                        if (sample_cnt == 7) begin
                            if (rx_s2 == 1'b0) begin
                                sample_cnt <= 0;
                                state      <= STATE_DATA;
                            end else begin
                                state      <= STATE_IDLE;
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
                            if (rx_s2 == 1'b1) begin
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

// ==========================================
// 6. uart_tx.v
// ==========================================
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
                    tx_out <= 1'b0;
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
                    tx_out <= 1'b1;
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

// ==========================================
// 7. proto.v
// ==========================================
module proto #(
    parameter integer CLK_HZ = 50_000_000
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        rx_done,
    input  wire  [7:0] rx_data,
    output reg         tx_start,
    output reg   [7:0] tx_data,
    input  wire        tx_busy,
    
    output reg         cmd_set_duty,
    output reg   [2:0] cmd_duty_ch,
    output reg   [7:0] cmd_duty_val,
    output reg         cmd_set_relay,
    output reg   [3:0] cmd_relay_mask,
    output reg         cmd_load_scene,
    output reg   [2:0] cmd_scene_idx,
    output reg         cmd_set_night_mode,
    output reg         cmd_night_mode_on,
    
    input  wire  [7:0] duty_L0, duty_L1, duty_L2, duty_L3,
    input  wire  [7:0] duty_F0, duty_F1,
    input  wire  [3:0] relays,
    input  wire        alarm_active,
    input  wire        night_mode,
    input  wire        pir,
    input  wire        dark,
    input  wire        overcur,
    input  wire  [7:0] temp_val,
    input  wire        tick_1s
);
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
                            rx_state <= RX_SYNC;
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
                            case (rx_cmd_reg)
                                8'h01: begin
                                    if (rx_len_reg >= 2) begin
                                        cmd_set_duty <= 1'b1;
                                        cmd_duty_ch  <= rx_payload_buf[0][2:0];
                                        cmd_duty_val <= rx_payload_buf[1];
                                    end
                                end
                                8'h02: begin
                                    if (rx_len_reg >= 1) begin
                                        cmd_set_relay  <= 1'b1;
                                        cmd_relay_mask <= rx_payload_buf[0][3:0];
                                    end
                                end
                                8'h03: begin
                                    if (rx_len_reg >= 1) begin
                                        cmd_load_scene <= 1'b1;
                                        cmd_scene_idx  <= rx_payload_buf[0][2:0];
                                    end
                                end
                                8'h04: begin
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

    localparam [2:0] TX_IDLE      = 3'd0,
                     TX_START     = 3'd1,
                     TX_SEND_BYTE = 3'd2,
                     TX_WAIT_BUSY = 3'd3,
                     TX_WAIT_DONE = 3'd4;

    reg [2:0] tx_state;
    reg [7:0] tx_frame [0:12];
    reg [3:0] tx_len_total;
    reg [3:0] tx_idx;

    reg send_status_pending;
    reg send_sensor_pending;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state            <= TX_IDLE;
            tx_start            <= 1'b0;
            tx_data             <= 8'd0;
            tx_len_total        <= 4'd0;
            tx_idx              <= 4'd0;
            send_status_pending <= 1'b0;
            send_sensor_pending <= 1'b0;
        end else begin
            tx_start <= 1'b0;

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
                        tx_frame[0]  <= 8'h55;
                        tx_frame[1]  <= 8'h81;
                        tx_frame[2]  <= 8'd9;
                        tx_frame[3]  <= duty_L0;
                        tx_frame[4]  <= duty_L1;
                        tx_frame[5]  <= duty_L2;
                        tx_frame[6]  <= duty_L3;
                        tx_frame[7]  <= duty_F0;
                        tx_frame[8]  <= duty_F1;
                        tx_frame[9]  <= {4'd0, relays};
                        tx_frame[10] <= {6'd0, night_mode, alarm_active};
                        tx_frame[11] <= temp_val;
                        tx_frame[12] <= 8'h55 ^ 8'h81 ^ 8'd9 ^ duty_L0 ^ duty_L1 ^ duty_L2 ^ duty_L3 ^
                                        duty_F0 ^ duty_F1 ^ {4'd0, relays} ^ {6'd0, night_mode, alarm_active} ^ temp_val;
                        tx_len_total <= 4'd13;
                        tx_idx       <= 4'd0;
                        tx_state     <= TX_START;
                    end else if (send_sensor_pending) begin
                        send_sensor_pending <= 1'b0;
                        tx_frame[0] <= 8'h55;
                        tx_frame[1] <= 8'h82;
                        tx_frame[2] <= 8'd4;
                        tx_frame[3] <= {7'd0, pir};
                        tx_frame[4] <= {7'd0, dark};
                        tx_frame[5] <= {7'd0, overcur};
                        tx_frame[6] <= temp_val;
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

// ==========================================
// 8. ctrl_fsm.v
// ==========================================
module ctrl_fsm #(
    parameter integer SIMULATION = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick_10,
    
    input  wire        pir,
    input  wire        dark,
    input  wire        overcur,
    input  wire        temp_high,
    input  wire        door_open,
    input  wire        security_mode,
    
    input  wire        btn0_L0_toggle,
    input  wire        btn1_L1_toggle,
    input  wire        btn2_F0_toggle,
    input  wire        btn3_clear_alarm,
    
    input  wire        cmd_set_duty,
    input  wire  [2:0] cmd_duty_ch,
    input  wire  [7:0] cmd_duty_val,
    input  wire        cmd_set_relay,
    input  wire  [3:0] cmd_relay_mask,
    input  wire        cmd_load_scene,
    input  wire  [2:0] cmd_scene_idx,
    input  wire        cmd_set_night_mode,
    input  wire        cmd_night_mode_on,
    
    output reg   [2:0] scene_idx_rom,
    input  wire  [7:0] rom_L0, rom_L1, rom_L2, rom_L3,
    input  wire  [7:0] rom_F0, rom_F1,
    input  wire  [3:0] rom_R,
    
    output reg   [7:0] duty_L0, duty_L1, duty_L2, duty_L3,
    output reg   [7:0] duty_F0, duty_F1,
    output reg   [3:0] relays,
    output reg         alarm_active,
    output reg         night_mode
);
    localparam [2:0] STATE_OFF    = 3'd0,
                     STATE_SCHED  = 3'd1,
                     STATE_AUTO   = 3'd2,
                     STATE_MANUAL = 3'd3,
                     STATE_ALARM  = 3'd4;

    reg [2:0] state, next_state;
    localparam integer AUTO_TIMEOUT = SIMULATION ? 50 : 300;

    reg [7:0] man_L0, man_L1, man_L2, man_L3;
    reg [7:0] man_F0, man_F1;
    reg [3:0] man_R;

    reg [15:0] auto_timer;
    reg [31:0] sched_counter;
    reg [7:0]  sched_minutes;
    reg [2:0]  sched_scene_idx;
    reg        sched_scene_update;

    reg alarm_trigger;
    reg [3:0] alarm_flash_cnt;
    reg alarm_flash_out;

    wire [7:0] max_light_val = night_mode ? 8'd60 : 8'd255;
    wire manual_event = btn0_L0_toggle | btn1_L1_toggle | btn2_F0_toggle |
                        cmd_set_duty | cmd_set_relay | cmd_load_scene;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sched_counter      <= 0;
            sched_minutes      <= 0;
            sched_scene_idx    <= 3'd0;
            sched_scene_update <= 1'b0;
        end else if (tick_10) begin
            sched_scene_update <= 1'b0;
            if (sched_counter == (SIMULATION ? 50 - 1 : 600 - 1)) begin
                sched_counter <= 0;
                if (sched_minutes == 59) begin
                    sched_minutes <= 0;
                end else begin
                    sched_minutes <= sched_minutes + 1'b1;
                end
                
                if (sched_minutes < 5) begin
                    sched_scene_idx    <= 3'd3;
                    sched_scene_update <= 1'b1;
                end else if (sched_minutes < 10) begin
                    sched_scene_idx    <= 3'd2;
                    sched_scene_update <= 1'b1;
                end else if (sched_minutes < 15) begin
                    sched_scene_idx    <= 3'd1;
                    sched_scene_update <= 1'b1;
                end else begin
                    sched_scene_idx    <= 3'd0;
                    sched_scene_update <= 1'b1;
                end
            end else begin
                sched_counter <= sched_counter + 1'b1;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            alarm_trigger <= 1'b0;
        end else begin
            if (overcur || (security_mode && door_open)) begin
                alarm_trigger <= 1'b1;
            end else if (btn3_clear_alarm) begin
                alarm_trigger <= 1'b0;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            alarm_flash_cnt <= 0;
            alarm_flash_out <= 1'b0;
        end else if (tick_10) begin
            if (state == STATE_ALARM) begin
                if (alarm_flash_cnt == 5 - 1) begin
                    alarm_flash_cnt <= 0;
                    alarm_flash_out <= ~alarm_flash_out;
                end else begin
                    alarm_flash_cnt <= alarm_flash_cnt + 1'b1;
                end
            end else begin
                alarm_flash_cnt <= 0;
                alarm_flash_out <= 1'b0;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= STATE_OFF;
        end else begin
            state <= next_state;
        end
    end

    always @(*) begin
        next_state = state;
        if (alarm_trigger) begin
            next_state = STATE_ALARM;
        end else begin
            case (state)
                STATE_ALARM: begin
                    if (!alarm_trigger) begin
                        next_state = STATE_OFF;
                    end
                end
                STATE_OFF: begin
                    if (manual_event) begin
                        next_state = STATE_MANUAL;
                    end else if (pir && dark) begin
                        next_state = STATE_AUTO;
                    end else if (sched_scene_update) begin
                        next_state = STATE_SCHED;
                    end
                end
                STATE_SCHED: begin
                    if (manual_event) begin
                        next_state = STATE_MANUAL;
                    end else if (pir && dark) begin
                        next_state = STATE_AUTO;
                    end
                end
                STATE_AUTO: begin
                    if (manual_event) begin
                        next_state = STATE_MANUAL;
                    end else if (!pir && (auto_timer == 0)) begin
                        next_state = STATE_SCHED;
                    end
                end
                STATE_MANUAL: begin
                    if (btn3_clear_alarm) begin
                        next_state = STATE_OFF;
                    end
                end
                default: next_state = STATE_OFF;
            endcase
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            man_L0     <= 8'd0;
            man_L1     <= 8'd0;
            man_L2     <= 8'd0;
            man_L3     <= 8'd0;
            man_F0     <= 8'd0;
            man_F1     <= 8'd0;
            man_R      <= 4'b0000;
            night_mode <= 1'b0;
        end else begin
            if (cmd_set_night_mode) begin
                night_mode <= cmd_night_mode_on;
            end
            if (btn0_L0_toggle) begin
                man_L0 <= (man_L0 == 8'd0) ? 8'd255 : 8'd0;
            end
            if (btn1_L1_toggle) begin
                man_L1 <= (man_L1 == 8'd0) ? 8'd255 : 8'd0;
            end
            if (btn2_F0_toggle) begin
                man_F0 <= (man_F0 == 8'd0) ? 8'd180 : 8'd0;
            end

            if (cmd_set_duty) begin
                case (cmd_duty_ch)
                    3'd0: man_L0 <= cmd_duty_val;
                    3'd1: man_L1 <= cmd_duty_val;
                    3'd2: man_L2 <= cmd_duty_val;
                    3'd3: man_L3 <= cmd_duty_val;
                    3'd4: man_F0 <= cmd_duty_val;
                    3'd5: man_F1 <= cmd_duty_val;
                    default: ;
                endcase
            end
            if (cmd_set_relay) begin
                man_R <= cmd_relay_mask;
            end
            if (cmd_load_scene) begin
                man_L0 <= rom_L0;
                man_L1 <= rom_L1;
                man_L2 <= rom_L2;
                man_L3 <= rom_L3;
                man_F0 <= rom_F0;
                man_F1 <= rom_F1;
                man_R  <= rom_R;
            end
        end
    end

    always @(*) begin
        if (state == STATE_SCHED) begin
            scene_idx_rom = sched_scene_idx;
        end else if (cmd_load_scene) begin
            scene_idx_rom = cmd_scene_idx;
        end else begin
            scene_idx_rom = 3'd0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            auto_timer <= 0;
        end else if (state == STATE_AUTO) begin
            if (pir) begin
                auto_timer <= AUTO_TIMEOUT;
            end else if (tick_10 && (auto_timer > 0)) begin
                auto_timer <= auto_timer - 1'b1;
            end
        end else begin
            auto_timer <= 0;
        end
    end

    always @(*) begin
        duty_L0      = 8'd0;
        duty_L1      = 8'd0;
        duty_L2      = 8'd0;
        duty_L3      = 8'd0;
        duty_F0      = 8'd0;
        duty_F1      = 8'd0;
        relays       = 4'b0000;
        alarm_active = 1'b0;

        case (state)
            STATE_ALARM: begin
                alarm_active = 1'b1;
                duty_L0 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_L1 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_L2 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_L3 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_F0 = 8'd0;
                duty_F1 = 8'd0;
                relays  = 4'b0000;
            end

            STATE_MANUAL: begin
                duty_L0 = (man_L0 > max_light_val) ? max_light_val : man_L0;
                duty_L1 = (man_L1 > max_light_val) ? max_light_val : man_L1;
                duty_L2 = (man_L2 > max_light_val) ? max_light_val : man_L2;
                duty_L3 = (man_L3 > max_light_val) ? max_light_val : man_L3;
                duty_F0 = man_F0;
                duty_F1 = man_F1;
                relays  = man_R;
            end

            STATE_AUTO: begin
                if (pir) begin
                    duty_L0 = (8'd180 > max_light_val) ? max_light_val : 8'd180;
                    duty_L1 = (8'd150 > max_light_val) ? max_light_val : 8'd150;
                end else begin
                    duty_L0 = (8'd40 > max_light_val) ? max_light_val : 8'd40;
                    duty_L1 = (8'd30 > max_light_val) ? max_light_val : 8'd30;
                end
                if (temp_high) begin
                    duty_F0 = 8'd200;
                    relays  = 4'b0001;
                end else begin
                    duty_F0 = 8'd0;
                    relays  = 4'b0000;
                end
                duty_L2 = 8'd0;
                duty_L3 = 8'd0;
                duty_F1 = 8'd0;
            end

            STATE_SCHED: begin
                duty_L0 = (rom_L0 > max_light_val) ? max_light_val : rom_L0;
                duty_L1 = (rom_L1 > max_light_val) ? max_light_val : rom_L1;
                duty_L2 = (rom_L2 > max_light_val) ? max_light_val : rom_L2;
                duty_L3 = (rom_L3 > max_light_val) ? max_light_val : rom_L3;
                duty_F0 = rom_F0;
                duty_F1 = rom_F1;
                relays  = rom_R;
            end

            STATE_OFF: begin
                duty_L0 = 8'd0;
                duty_L1 = 8'd0;
                duty_L2 = 8'd0;
                duty_L3 = 8'd0;
                duty_F0 = 8'd0;
                duty_F1 = 8'd0;
                relays  = 4'b0000;
            end
            default: ;
        endcase
    end
endmodule

// ==========================================
// 9. top.v
// ==========================================
module top #(
    parameter integer CLK_HZ     = 50_000_000,
    parameter integer BAUD_RATE  = 115200,
    parameter integer SIMULATION = 0
) (
    input  wire        clk_50m,
    input  wire        rst_btn,
    
    input  wire        pir_raw,
    input  wire        ldr_dark_raw,
    input  wire        overcur_raw,
    input  wire        temp_high_raw,
    input  wire        door_open_raw,
    input  wire        security_mode_raw,
    
    input  wire        btn0_raw,
    input  wire        btn1_raw,
    input  wire        btn2_raw,
    input  wire        btn3_raw,
    
    input  wire        uart_rx_line,
    output wire        uart_tx_line,
    
    output wire        L0_PWM, L1_PWM, L2_PWM, L3_PWM,
    output wire        F0_PWM, F1_PWM,
    output wire        R0, R1, R2, R3,
    output wire        ALARM_LED,
    output wire        NIGHT_LED
);
    wire rst_n = ~rst_btn;

    wire tick_1k;
    wire tick_10;
    reg  tick_1s;
    reg [3:0] div_1s;

    clk_en #(.CLK_HZ(CLK_HZ), .TICK_HZ(1000)) u_clk_en_1k (.clk(clk_50m), .rst_n(rst_n), .tick(tick_1k));
    clk_en #(.CLK_HZ(CLK_HZ), .TICK_HZ(10))   u_clk_en_10 (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10));

    always @(posedge clk_50m or negedge rst_n) begin
        if (!rst_n) begin
            div_1s  <= 4'd0;
            tick_1s <= 1'b0;
        end else begin
            tick_1s <= 1'b0;
            if (tick_10) begin
                if (div_1s == 4'd9) begin
                    div_1s  <= 4'd0;
                    tick_1s <= 1'b1;
                end else begin
                    div_1s <= div_1s + 1'b1;
                end
            end
        end
    end

    wire pir, dark, overcur, temp_high, door_open, security_mode;
    wire b0_pulse, b1_pulse, b2_pulse, b3_pulse;

    localparam integer DB_CNT_BTN = SIMULATION ? 1 : 3;
    localparam integer DB_CNT_SNS = SIMULATION ? 1 : 2;

    debounce #(.CNT(DB_CNT_SNS)) u_db_pir     (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(pir_raw),           .level(pir),           .rise_pulse());
    debounce #(.CNT(DB_CNT_SNS)) u_db_dark    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(ldr_dark_raw),      .level(dark),          .rise_pulse());
    debounce #(.CNT(DB_CNT_SNS)) u_db_overcur (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(overcur_raw),       .level(overcur),       .rise_pulse());
    debounce #(.CNT(DB_CNT_SNS)) u_db_temp    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(temp_high_raw),     .level(temp_high),     .rise_pulse());
    debounce #(.CNT(DB_CNT_SNS)) u_db_door    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(door_open_raw),     .level(door_open),     .rise_pulse());
    debounce #(.CNT(DB_CNT_SNS)) u_db_sec     (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(security_mode_raw), .level(security_mode), .rise_pulse());

    debounce #(.CNT(DB_CNT_BTN)) u_db_btn0    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(btn0_raw),          .level(),              .rise_pulse(b0_pulse));
    debounce #(.CNT(DB_CNT_BTN)) u_db_btn1    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(btn1_raw),          .level(),              .rise_pulse(b1_pulse));
    debounce #(.CNT(DB_CNT_BTN)) u_db_btn2    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(btn2_raw),          .level(),              .rise_pulse(b2_pulse));
    debounce #(.CNT(DB_CNT_BTN)) u_db_btn3    (.clk(clk_50m), .rst_n(rst_n), .tick(tick_10), .async_in(btn3_raw),          .level(),              .rise_pulse(b3_pulse));

    wire       rx_done;
    wire [7:0] rx_data;
    wire       tx_start;
    wire [7:0] tx_data;
    wire       tx_busy;

    uart_rx #(.CLK_HZ(CLK_HZ), .BAUD_RATE(BAUD_RATE)) u_uart_rx (.clk(clk_50m), .rst_n(rst_n), .rx_in(uart_rx_line), .rx_done(rx_done), .rx_data(rx_data));
    uart_tx #(.CLK_HZ(CLK_HZ), .BAUD_RATE(BAUD_RATE)) u_uart_tx (.clk(clk_50m), .rst_n(rst_n), .tx_start(tx_start), .tx_data(tx_data), .tx_out(uart_tx_line), .tx_busy(tx_busy));

    wire       cmd_set_duty;
    wire [2:0] cmd_duty_ch;
    wire [7:0] cmd_duty_val;
    wire       cmd_set_relay;
    wire [3:0] cmd_relay_mask;
    wire       cmd_load_scene;
    wire [2:0] cmd_scene_idx;
    wire       cmd_set_night_mode;
    wire       cmd_night_mode_on;

    wire [7:0] duty_L0, duty_L1, duty_L2, duty_L3;
    wire [7:0] duty_F0, duty_F1;
    wire [3:0] relays;
    wire       alarm_active;
    wire       night_mode;

    proto #(.CLK_HZ(CLK_HZ)) u_proto (
        .clk(clk_50m), .rst_n(rst_n), .rx_done(rx_done), .rx_data(rx_data), .tx_start(tx_start), .tx_data(tx_data), .tx_busy(tx_busy),
        .cmd_set_duty(cmd_set_duty), .cmd_duty_ch(cmd_duty_ch), .cmd_duty_val(cmd_duty_val),
        .cmd_set_relay(cmd_set_relay), .cmd_relay_mask(cmd_relay_mask),
        .cmd_load_scene(cmd_load_scene), .cmd_scene_idx(cmd_scene_idx),
        .cmd_set_night_mode(cmd_set_night_mode), .cmd_night_mode_on(cmd_night_mode_on),
        .duty_L0(duty_L0), .duty_L1(duty_L1), .duty_L2(duty_L2), .duty_L3(duty_L3),
        .duty_F0(duty_F0), .duty_F1(duty_F1), .relays(relays), .alarm_active(alarm_active), .night_mode(night_mode),
        .pir(pir), .dark(dark), .overcur(overcur), .temp_val(temp_high ? 8'd45 : 8'd24), .tick_1s(tick_1s)
    );

    wire [2:0] scene_idx_rom;
    wire [7:0] rom_L0, rom_L1, rom_L2, rom_L3;
    wire [7:0] rom_F0, rom_F1;
    wire [3:0] rom_R;

    scenes u_scenes (.clk(clk_50m), .idx(scene_idx_rom), .L0(rom_L0), .L1(rom_L1), .L2(rom_L2), .L3(rom_L3), .F0(rom_F0), .F1(rom_F1), .R(rom_R));

    ctrl_fsm #(.SIMULATION(SIMULATION)) u_ctrl_fsm (
        .clk(clk_50m), .rst_n(rst_n), .tick_10(tick_10), .pir(pir), .dark(dark), .overcur(overcur), .temp_high(temp_high), .door_open(door_open), .security_mode(security_mode),
        .btn0_L0_toggle(b0_pulse), .btn1_L1_toggle(b1_pulse), .btn2_F0_toggle(b2_pulse), .btn3_clear_alarm(b3_pulse),
        .cmd_set_duty(cmd_set_duty), .cmd_duty_ch(cmd_duty_ch), .cmd_duty_val(cmd_duty_val),
        .cmd_set_relay(cmd_set_relay), .cmd_relay_mask(cmd_relay_mask),
        .cmd_load_scene(cmd_load_scene), .cmd_scene_idx(cmd_scene_idx),
        .cmd_set_night_mode(cmd_set_night_mode), .cmd_night_mode_on(cmd_night_mode_on),
        .scene_idx_rom(scene_idx_rom), .rom_L0(rom_L0), .rom_L1(rom_L1), .rom_L2(rom_L2), .rom_L3(rom_L3), .rom_F0(rom_F0), .rom_F1(rom_F1), .rom_R(rom_R),
        .duty_L0(duty_L0), .duty_L1(duty_L1), .duty_L2(duty_L2), .duty_L3(duty_L3), .duty_F0(duty_F0), .duty_F1(duty_F1), .relays(relays), .alarm_active(alarm_active), .night_mode(night_mode)
    );

    pwm8 u_pwm_L0 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L0), .out(L0_PWM));
    pwm8 u_pwm_L1 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L1), .out(L1_PWM));
    pwm8 u_pwm_L2 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L2), .out(L2_PWM));
    pwm8 u_pwm_L3 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L3), .out(L3_PWM));
    pwm8 u_pwm_F0 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_F0), .out(F0_PWM));
    pwm8 u_pwm_F1 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_F1), .out(F1_PWM));

    assign {R3, R2, R1, R0} = relays;
    assign ALARM_LED = alarm_active;
    assign NIGHT_LED = night_mode;
endmodule
