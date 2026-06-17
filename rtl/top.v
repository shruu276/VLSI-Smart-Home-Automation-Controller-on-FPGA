// top.v
// Top-Level wrapper module for the Smart Home Automation Controller on FPGA.
// Integrates clock dividers, debouncers, UART transceivers, protocol encoders, 
// scene memory, FSM control logic, and PWM output drivers.

module top #(
    parameter integer CLK_HZ     = 50_000_000,
    parameter integer BAUD_RATE  = 115200,
    parameter integer SIMULATION = 0            // Set to 1 in testbench to bypass slow debounce / timers
) (
    input  wire        clk_50m,           // Master clock input
    input  wire        rst_btn,           // Active-high reset button (e.g., Nexys center button)
    
    // Sensor & Switch Inputs (Raw)
    input  wire        pir_raw,           // Motion sensor
    input  wire        ldr_dark_raw,      // Light level sensor
    input  wire        overcur_raw,       // Power line overcurrent sensor
    input  wire        temp_high_raw,     // Temperature sensor
    input  wire        door_open_raw,     // Security: door sensor
    input  wire        security_mode_raw, // Security: armed switch
    
    // Physical Button Inputs (Raw)
    input  wire        btn0_raw,          // Toggles Light 0
    input  wire        btn1_raw,          // Toggles Light 1
    input  wire        btn2_raw,          // Toggles Fan 0
    input  wire        btn3_raw,          // Clears alarm state
    
    // UART Interface
    input  wire        uart_rx_line,      // Serial input from ESP32/PC
    output wire        uart_tx_line,      // Serial output to ESP32/PC
    
    // Appliance & Status Outputs
    output wire        L0_PWM, L1_PWM, L2_PWM, L3_PWM, // Light intensity (PWM)
    output wire        F0_PWM, F1_PWM,                 // Fan speed (PWM)
    output wire        R0, R1, R2, R3,                 // Relay switch controls
    output wire        ALARM_LED,                      // Flashing alarm LED status indicator
    output wire        NIGHT_LED                       // Night mode indicator
);

    // Active-low internal reset
    wire rst_n = ~rst_btn;

    // ==========================================
    // 1. CLOCK ENABLE GENERATION (TICKS)
    // ==========================================
    wire tick_1k;
    wire tick_10;
    reg  tick_1s;
    reg [3:0] div_1s;

    clk_en #(
        .CLK_HZ(CLK_HZ),
        .TICK_HZ(1000)
    ) u_clk_en_1k (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_1k)
    );

    clk_en #(
        .CLK_HZ(CLK_HZ),
        .TICK_HZ(10)
    ) u_clk_en_10 (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick(tick_10)
    );

    // Generate 1 Hz tick by dividing 10 Hz tick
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

    // ==========================================
    // 2. INPUT CONDITIONING & DEBOUNCING
    // ==========================================
    wire pir, dark, overcur, temp_high, door_open, security_mode;
    wire b0_pulse, b1_pulse, b2_pulse, b3_pulse;

    // Configurable debounce count: 1 tick in simulation, 3 ticks (300ms) in hardware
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

    // ==========================================
    // 3. UART TRANSCEIVER & PROTOCOL ENGINE
    // ==========================================
    wire       rx_done;
    wire [7:0] rx_data;
    wire       tx_start;
    wire [7:0] tx_data;
    wire       tx_busy;

    uart_rx #(
        .CLK_HZ(CLK_HZ),
        .BAUD_RATE(BAUD_RATE)
    ) u_uart_rx (
        .clk(clk_50m),
        .rst_n(rst_n),
        .rx_in(uart_rx_line),
        .rx_done(rx_done),
        .rx_data(rx_data)
    );

    uart_tx #(
        .CLK_HZ(CLK_HZ),
        .BAUD_RATE(BAUD_RATE)
    ) u_uart_tx (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tx_start(tx_start),
        .tx_data(tx_data),
        .tx_out(uart_tx_line),
        .tx_busy(tx_busy)
    );

    // UART binary commands
    wire       cmd_set_duty;
    wire [2:0] cmd_duty_ch;
    wire [7:0] cmd_duty_val;
    wire       cmd_set_relay;
    wire [3:0] cmd_relay_mask;
    wire       cmd_load_scene;
    wire [2:0] cmd_scene_idx;
    wire       cmd_set_night_mode;
    wire       cmd_night_mode_on;

    // FSM State outputs wired back to protocol telemetry
    wire [7:0] duty_L0, duty_L1, duty_L2, duty_L3;
    wire [7:0] duty_F0, duty_F1;
    wire [3:0] relays;
    wire       alarm_active;
    wire       night_mode;

    proto #(
        .CLK_HZ(CLK_HZ)
    ) u_proto (
        .clk(clk_50m),
        .rst_n(rst_n),
        .rx_done(rx_done),
        .rx_data(rx_data),
        .tx_start(tx_start),
        .tx_data(tx_data),
        .tx_busy(tx_busy),
        
        // Output Commands
        .cmd_set_duty(cmd_set_duty),
        .cmd_duty_ch(cmd_duty_ch),
        .cmd_duty_val(cmd_duty_val),
        .cmd_set_relay(cmd_set_relay),
        .cmd_relay_mask(cmd_relay_mask),
        .cmd_load_scene(cmd_load_scene),
        .cmd_scene_idx(cmd_scene_idx),
        .cmd_set_night_mode(cmd_set_night_mode),
        .cmd_night_mode_on(cmd_night_mode_on),
        
        // Input Telemetry States
        .duty_L0(duty_L0),
        .duty_L1(duty_L1),
        .duty_L2(duty_L2),
        .duty_L3(duty_L3),
        .duty_F0(duty_F0),
        .duty_F1(duty_F1),
        .relays(relays),
        .alarm_active(alarm_active),
        .night_mode(night_mode),
        .pir(pir),
        .dark(dark),
        .overcur(overcur),
        .temp_val(temp_high ? 8'd45 : 8'd24), // Send static simulated values for reporting
        .tick_1s(tick_1s)
    );

    // ==========================================
    // 4. SCENE LOOKUP TABLE (ROM)
    // ==========================================
    wire [2:0] scene_idx_rom;
    wire [7:0] rom_L0, rom_L1, rom_L2, rom_L3;
    wire [7:0] rom_F0, rom_F1;
    wire [3:0] rom_R;

    scenes u_scenes (
        .clk(clk_50m),
        .idx(scene_idx_rom),
        .L0(rom_L0),
        .L1(rom_L1),
        .L2(rom_L2),
        .L3(rom_L3),
        .F0(rom_F0),
        .F1(rom_F1),
        .R(rom_R)
    );

    // ==========================================
    // 5. CENTRAL CONTROL FSM
    // ==========================================
    ctrl_fsm #(
        .SIMULATION(SIMULATION)
    ) u_ctrl_fsm (
        .clk(clk_50m),
        .rst_n(rst_n),
        .tick_10(tick_10),
        .pir(pir),
        .dark(dark),
        .overcur(overcur),
        .temp_high(temp_high),
        .door_open(door_open),
        .security_mode(security_mode),
        .btn0_L0_toggle(b0_pulse),
        .btn1_L1_toggle(b1_pulse),
        .btn2_F0_toggle(b2_pulse),
        .btn3_clear_alarm(b3_pulse),
        
        // Commands
        .cmd_set_duty(cmd_set_duty),
        .cmd_duty_ch(cmd_duty_ch),
        .cmd_duty_val(cmd_duty_val),
        .cmd_set_relay(cmd_set_relay),
        .cmd_relay_mask(cmd_relay_mask),
        .cmd_load_scene(cmd_load_scene),
        .cmd_scene_idx(cmd_scene_idx),
        .cmd_set_night_mode(cmd_set_night_mode),
        .cmd_night_mode_on(cmd_night_mode_on),
        
        // Scenes ROM
        .scene_idx_rom(scene_idx_rom),
        .rom_L0(rom_L0),
        .rom_L1(rom_L1),
        .rom_L2(rom_L2),
        .rom_L3(rom_L3),
        .rom_F0(rom_F0),
        .rom_F1(rom_F1),
        .rom_R(rom_R),
        
        // Outputs
        .duty_L0(duty_L0),
        .duty_L1(duty_L1),
        .duty_L2(duty_L2),
        .duty_L3(duty_L3),
        .duty_F0(duty_F0),
        .duty_F1(duty_F1),
        .relays(relays),
        .alarm_active(alarm_active),
        .night_mode(night_mode)
    );

    // ==========================================
    // 6. APPLIANCE PWM DRIVERS
    // ==========================================
    pwm8 u_pwm_L0 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L0), .out(L0_PWM));
    pwm8 u_pwm_L1 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L1), .out(L1_PWM));
    pwm8 u_pwm_L2 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L2), .out(L2_PWM));
    pwm8 u_pwm_L3 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_L3), .out(L3_PWM));
    
    pwm8 u_pwm_F0 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_F0), .out(F0_PWM));
    pwm8 u_pwm_F1 (.clk(clk_50m), .rst_n(rst_n), .duty(duty_F1), .out(F1_PWM));

    // Relay Socket outputs
    assign {R3, R2, R1, R0} = relays;

    // Status visual outputs
    assign ALARM_LED = alarm_active;
    assign NIGHT_LED = night_mode;

endmodule
