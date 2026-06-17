// home_tb.v
// Self-checking testbench for the Smart Home Automation Controller on FPGA.
// Simulates environmental sensors, physical button presses, and UART commands.
// Validates FSM states, PWM outputs, relays, night mode caps, and safety alarms.

`timescale 1ns/1ps

module home_tb;

    // Testbench Clock & Reset Signals
    reg clk_50m = 0;
    reg rst_btn = 1; // Active-high reset

    // Raw Inputs (Sensors & Switches)
    reg pir_raw           = 0;
    reg ldr_dark_raw      = 0;
    reg overcur_raw       = 0;
    reg temp_high_raw     = 0;
    reg door_open_raw     = 0;
    reg security_mode_raw = 0;

    // Raw Inputs (Buttons)
    reg btn0_raw = 0;
    reg btn1_raw = 0;
    reg btn2_raw = 0;
    reg btn3_raw = 0;

    // UART rx line
    reg uart_rx_line = 1'b1;

    // Outputs from DUT
    wire L0_PWM, L1_PWM, L2_PWM, L3_PWM;
    wire F0_PWM, F1_PWM;
    wire R0, R1, R2, R3;
    wire ALARM_LED;
    wire NIGHT_LED;
    wire uart_tx_line;

    // Instantiate Design Under Test (DUT)
    top #(
        .CLK_HZ(50_000_000),
        .BAUD_RATE(115200),
        .SIMULATION(1) // Speeds up debouncers and FSM timeouts for fast simulation
    ) DUT (
        .clk_50m(clk_50m),
        .rst_btn(rst_btn),
        .pir_raw(pir_raw),
        .ldr_dark_raw(ldr_dark_raw),
        .overcur_raw(overcur_raw),
        .temp_high_raw(temp_high_raw),
        .door_open_raw(door_open_raw),
        .security_mode_raw(security_mode_raw),
        .btn0_raw(btn0_raw),
        .btn1_raw(btn1_raw),
        .btn2_raw(btn2_raw),
        .btn3_raw(btn3_raw),
        .uart_rx_line(uart_rx_line),
        .uart_tx_line(uart_tx_line),
        .L0_PWM(L0_PWM),
        .L1_PWM(L1_PWM),
        .L2_PWM(L2_PWM),
        .L3_PWM(L3_PWM),
        .F0_PWM(F0_PWM),
        .F1_PWM(F1_PWM),
        .R0(R0), .R1(R1), .R2(R2), .R3(R3),
        .ALARM_LED(ALARM_LED),
        .NIGHT_LED(NIGHT_LED)
    );

    // Clock Generation (50 MHz = 20ns period)
    always #10 clk_50m = ~clk_50m;

    // UART helper: transmits 1 byte of serial data (115200 baud -> ~8680ns per bit)
    localparam integer BIT_TIME = 8680;
    task send_uart_byte;
        input [7:0] data;
        integer i;
        begin
            uart_rx_line = 1'b0; // Start bit
            #BIT_TIME;
            for (i = 0; i < 8; i = i + 1) begin
                uart_rx_line = data[i];
                #BIT_TIME;
            end
            uart_rx_line = 1'b1; // Stop bit
            #BIT_TIME;
        end
    endtask

    // Helper: Sends a complete UART Command frame with checksum
    task send_uart_frame;
        input [7:0] cmd;
        input [7:0] len;
        input [7:0] p0;
        input [7:0] p1;
        reg [7:0] checksum;
        integer i;
        begin
            checksum = 8'hAA ^ cmd ^ len;
            $display("[TB] Sending UART Frame: CMD=0x%h, LEN=%0d, Payload=[0x%h, 0x%h]", cmd, len, p0, p1);
            
            send_uart_byte(8'hAA); // Header
            send_uart_byte(cmd);  // Command
            send_uart_byte(len);  // Length
            
            if (len >= 1) begin
                send_uart_byte(p0);
                checksum = checksum ^ p0;
            end
            if (len >= 2) begin
                send_uart_byte(p1);
                checksum = checksum ^ p1;
            end
            
            send_uart_byte(checksum); // XOR Checksum
            #20000; // Small delay between frames
        end
    endtask

    // Simulation Sequence
    initial begin
        $dumpfile("home.vcd");
        $dumpvars(0, home_tb);
        
        $display("====================================================");
        $display("Starting Smart Home Automation Controller Simulation");
        $display("====================================================");
        
        // --------------------------------------------------
        // PHASE 1: Reset System
        // --------------------------------------------------
        #100;
        rst_btn = 1;
        #200;
        rst_btn = 0;
        #100;
        
        // Verify we started in S_OFF (All lights/fans/relays OFF)
        #20;
        if (DUT.u_ctrl_fsm.state == 3'd0) begin
            $display("[PASS] System initialized correctly in STATE_OFF.");
        end else begin
            $display("[FAIL] System failed to initialize in STATE_OFF. State = %d", DUT.u_ctrl_fsm.state);
            $finish;
        end
        
        // --------------------------------------------------
        // PHASE 2: Manual Physical Button Toggles
        // --------------------------------------------------
        $display("\n--- Testing Phase 2: Physical Button Control ---");
        // Press button 0 (Toggle Light 0)
        btn0_raw = 1;
        #100000; // Wait for debouncer
        btn0_raw = 0;
        #100000; // Stabilize
        
        if (DUT.u_ctrl_fsm.state == 3'd3) begin // STATE_MANUAL
            $display("[PASS] Transitioned to STATE_MANUAL after button press.");
        end else begin
            $display("[FAIL] Did not enter STATE_MANUAL. State = %d", DUT.u_ctrl_fsm.state);
        end
        
        // Check if light 0 is on
        #50000; // Wait a few cycles
        if (DUT.duty_L0 == 8'd255) begin
            $display("[PASS] Light 0 successfully toggled ON via physical button.");
        end else begin
            $display("[FAIL] Light 0 is not ON. Duty = %d", DUT.duty_L0);
        end

        // Clear manual mode back to OFF
        btn3_raw = 1;
        #100000;
        btn3_raw = 0;
        #100000;
        
        if (DUT.u_ctrl_fsm.state == 3'd0) begin
            $display("[PASS] Manual override cleared successfully.");
        end else begin
            $display("[FAIL] Failed to clear manual override. State = %d", DUT.u_ctrl_fsm.state);
        end

        // --------------------------------------------------
        // PHASE 3: Sensor-Auto Mode (Motion + Dark)
        // --------------------------------------------------
        $display("\n--- Testing Phase 3: Sensor Automation Mode ---");
        
        // Simulate dark ambient light and motion detection
        ldr_dark_raw = 1;
        pir_raw = 1;
        #100000; // Wait for debounce
        
        if (DUT.u_ctrl_fsm.state == 3'd2) begin // STATE_AUTO
            $display("[PASS] Transitioned to STATE_AUTO upon Dark + PIR detection.");
        end else begin
            $display("[FAIL] Failed to enter STATE_AUTO. State = %d", DUT.u_ctrl_fsm.state);
        end

        #50000;
        if (DUT.duty_L0 == 8'd180 && DUT.duty_L1 == 8'd150) begin
            $display("[PASS] Auto lighting turned ON to default auto levels (L0=180, L1=150).");
        end else begin
            $display("[FAIL] Auto lighting duty cycles incorrect. L0=%d, L1=%d", DUT.duty_L0, DUT.duty_L1);
        end

        // Simulate high temperature condition during auto mode
        temp_high_raw = 1;
        #100000;
        
        if (DUT.relays[0] == 1'b1 && DUT.duty_F0 == 8'd200) begin
            $display("[PASS] High temperature auto-activated Fan 0 (duty=200) and Relay 0 (AC compressor).");
        end else begin
            $display("[FAIL] AC compressor/fan did not trigger on high temp. Relay0=%b, F0=%d", DUT.relays[0], DUT.duty_F0);
        end

        // Remove temperature trigger
        temp_high_raw = 0;
        #100000;

        // --------------------------------------------------
        // PHASE 4: Auto Mode Timeout & Dimming
        // --------------------------------------------------
        $display("\n--- Testing Phase 4: Auto Mode Idle Timeout ---");
        // Clear motion sensor
        pir_raw = 0;
        #100000;
        
        // Wait for dimming (while motion is inactive, duties dim down)
        #50000;
        if (DUT.duty_L0 == 8'd40 && DUT.duty_L1 == 8'd30) begin
            $display("[PASS] System dimmed lights (L0=40, L1=30) while waiting for motion timeout.");
        end else begin
            $display("[FAIL] System failed to dim lights during inactive period. L0=%d, L1=%d", DUT.duty_L0, DUT.duty_L1);
        end

        // Wait for the FSM to timeout and transition back to scheduler / off state
        // FSM timeout is set to 50 clock ticks in simulation mode (50 * 100ms = 5s)
        // Since we are running simulation, tick_10 frequency is simulated:
        #1000000; // Wait for timeout
        if (DUT.u_ctrl_fsm.state == 3'd1 || DUT.u_ctrl_fsm.state == 3'd0) begin
            $display("[PASS] Auto mode timed out and successfully exited back to scheduling/off.");
        end else begin
            $display("[FAIL] System did not time out of auto mode. State = %d, Auto Timer = %d", DUT.u_ctrl_fsm.state, DUT.u_ctrl_fsm.auto_timer);
        end

        ldr_dark_raw = 0;
        #100000;

        // --------------------------------------------------
        // PHASE 5: UART Command Interfacing
        // --------------------------------------------------
        $display("\n--- Testing Phase 5: UART Host Command Execution ---");
        
        // Command 1: SET_DUTY (CMD=0x01, LEN=2, payload=[ch=0x00 (L0), val=0xC8 (200)])
        send_uart_frame(8'h01, 8'd2, 8'h00, 8'hC8);
        #10000;
        if (DUT.u_ctrl_fsm.state == 3'd3 && DUT.duty_L0 == 8'd200) begin
            $display("[PASS] UART SET_DUTY command executed. L0 set to 200.");
        end else begin
            $display("[FAIL] UART SET_DUTY command failed. State = %d, L0 = %d", DUT.u_ctrl_fsm.state, DUT.duty_L0);
        end

        // Command 2: SET_NIGHT_MODE (CMD=0x04, LEN=1, payload=[on=0x01])
        send_uart_frame(8'h04, 8'd1, 8'h01, 8'h00);
        #10000;
        if (NIGHT_LED == 1'b1) begin
            $display("[PASS] UART SET_NIGHT_MODE command executed. Night mode active.");
        end else begin
            $display("[FAIL] Night mode was not enabled. NIGHT_LED = %b", NIGHT_LED);
        end

        // Verify night mode capping: L0 duty (200) must now be capped at 60
        #10000;
        if (DUT.duty_L0 == 8'd60) begin
            $display("[PASS] Light 0 intensity successfully capped at Night Mode threshold (60).");
        end else begin
            $display("[FAIL] Night mode capping failed. L0 = %d (expected 60)", DUT.duty_L0);
        end

        // Disable Night Mode
        send_uart_frame(8'h04, 8'd1, 8'h00, 8'h00);
        #10000;

        // Command 3: LOAD_SCENE (CMD=0x03, LEN=1, payload=[scene_idx=0x02 (Work)])
        // Work scene sets L0=220, L1=200, F0=150, F1=80, relays=4'b0111
        send_uart_frame(8'h03, 8'd1, 8'h02, 8'h00);
        #100000; // Allow scene lookup and propagation
        if (DUT.duty_L0 == 8'd220 && DUT.duty_L1 == 8'd200 && DUT.relays == 4'b0111) begin
            $display("[PASS] UART LOAD_SCENE (Work Presets) executed correctly.");
        end else begin
            $display("[FAIL] Scene load incorrect. L0=%d, L1=%d, relays=%b", DUT.duty_L0, DUT.duty_L1, DUT.relays);
        end

        // --------------------------------------------------
        // PHASE 6: Safety Alarms
        // --------------------------------------------------
        $display("\n--- Testing Phase 6: Safety Alarms & Interlocks ---");
        
        // Assert overcurrent fault
        overcur_raw = 1;
        #100000; // Debounce
        
        if (DUT.u_ctrl_fsm.state == 3'd4 && ALARM_LED == 1'b1) begin
            $display("[PASS] System entered emergency STATE_ALARM immediately on overcurrent.");
        end else begin
            $display("[FAIL] Emergency alarm not triggered. State = %d, ALARM_LED = %b", DUT.u_ctrl_fsm.state, ALARM_LED);
        end

        // Assert that all relays are cut and fans stopped
        if (DUT.relays == 4'b0000 && DUT.duty_F0 == 8'd0 && DUT.duty_F1 == 8'd0) begin
            $display("[PASS] Emergency interlock successfully cut power to fans and relay sockets.");
        end else begin
            $display("[FAIL] Emergency interlocks failed to shut down hazards. Relays=%b, F0=%d", DUT.relays, DUT.duty_F0);
        end

        // Clear alarm manually
        overcur_raw = 0;
        #100000;
        btn3_raw = 1; // Alarm clear button
        #100000;
        btn3_raw = 0;
        #100000;

        if (DUT.u_ctrl_fsm.state == 3'd0) begin
            $display("[PASS] System cleared from Alarm and returned to S_OFF.");
        end else begin
            $display("[FAIL] System failed to clear alarm state. State = %d", DUT.u_ctrl_fsm.state);
        end

        // --------------------------------------------------
        // END SIMULATION
        // --------------------------------------------------
        $display("\n====================================================");
        $display("Smart Home Automation Controller Verification Completed!");
        $display("====================================================");
        #10000;
        $finish;
    end

endmodule
