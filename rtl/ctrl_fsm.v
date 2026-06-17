// ctrl_fsm.v
// Central Finite State Machine for the Smart Home Controller.
// Implements priority-based control logic:
//   ALARM (Highest) > MANUAL > SENSOR_AUTO > SCHEDULE > S_OFF (Lowest)
//
// Highlights:
//   - Emergency ALARM flashes lights and cuts relay socket power.
//   - SENSOR_AUTO uses LDR and PIR: lights turn on when dark+motion is detected,
//     and dim down to an energy-saving level before turning off after a timeout.
//   - Temp control: AC (Relay 0) and Fans activate if temperature is high.
//   - Night Mode caps maximum light intensity.
//   - Scheduler runs a simulated 24-hour cycle (sped up for simulation).

module ctrl_fsm #(
    parameter integer SIMULATION = 0 // If 1, speeds up timers for simulation
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick_10,        // 10 Hz tick enable for timers/scheduler
    
    // Physical Sensor & Switch Inputs (debounced)
    input  wire        pir,            // Motion detected
    input  wire        dark,           // LDR ambient light level low
    input  wire        overcur,        // Safety: Over-current fault
    input  wire        temp_high,      // Temperature exceeds threshold
    input  wire        door_open,      // Security: Door switch opened
    input  wire        security_mode,  // Security system armed
    
    // Manual Button Inputs (debounced rising edges)
    input  wire        btn0_L0_toggle, // Toggles Light 0
    input  wire        btn1_L1_toggle, // Toggles Light 1
    input  wire        btn2_F0_toggle, // Toggles Fan 0
    input  wire        btn3_clear_alarm,// Manually clears alarms
    
    // UART Strobe Commands (from proto.v)
    input  wire        cmd_set_duty,
    input  wire  [2:0] cmd_duty_ch,
    input  wire  [7:0] cmd_duty_val,
    
    input  wire        cmd_set_relay,
    input  wire  [3:0] cmd_relay_mask,
    
    input  wire        cmd_load_scene,
    input  wire  [2:0] cmd_scene_idx,
    
    input  wire        cmd_set_night_mode,
    input  wire        cmd_night_mode_on,
    
    // Scene ROM Interface
    output reg   [2:0] scene_idx_rom,
    input  wire  [7:0] rom_L0, rom_L1, rom_L2, rom_L3,
    input  wire  [7:0] rom_F0, rom_F1,
    input  wire  [3:0] rom_R,
    
    // Controller Outputs
    output reg   [7:0] duty_L0, duty_L1, duty_L2, duty_L3,
    output reg   [7:0] duty_F0, duty_F1,
    output reg   [3:0] relays,
    output reg         alarm_active,
    output reg         night_mode
);

    // FSM States
    localparam [2:0] STATE_OFF    = 3'd0,
                     STATE_SCHED  = 3'd1,
                     STATE_AUTO   = 3'd2,
                     STATE_MANUAL = 3'd3,
                     STATE_ALARM  = 3'd4;

    reg [2:0] state, next_state;

    // Timeout Constants (expressed in 10Hz ticks)
    // In simulation: 5 seconds (50 ticks)
    // In real hardware: 30 seconds (300 ticks)
    localparam integer AUTO_TIMEOUT = SIMULATION ? 50 : 300;

    // Internal Registers for Manual Override State
    reg [7:0] man_L0, man_L1, man_L2, man_L3;
    reg [7:0] man_F0, man_F1;
    reg [3:0] man_R;

    // Timer counters
    reg [15:0] auto_timer;
    reg [31:0] sched_counter; // Sped up clock counter for scheduler
    reg [7:0]  sched_minutes; // Simulated minutes counter
    reg [2:0]  sched_scene_idx;
    reg        sched_scene_update;

    // Alarm state variables
    reg alarm_trigger;
    reg [3:0] alarm_flash_cnt;
    reg alarm_flash_out;

    // Night mode dimming caps
    wire [7:0] max_light_val = night_mode ? 8'd60 : 8'd255;

    // Helper: Detect any manual event (button press or UART override command)
    wire manual_event = btn0_L0_toggle | btn1_L1_toggle | btn2_F0_toggle |
                        cmd_set_duty | cmd_set_relay | cmd_load_scene;

    // ==========================================
    // 1. SCHEDULER & TIMING LOGIC
    // ==========================================
    // Counts time and selects scene preset based on simulated "time of day"
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sched_counter      <= 0;
            sched_minutes      <= 0;
            sched_scene_idx    <= 3'd0;
            sched_scene_update <= 1'b0;
        end else if (tick_10) begin
            sched_scene_update <= 1'b0;
            // In simulation, 1 simulated minute = 5 seconds (50 ticks)
            // In hardware, 1 simulated minute = 60 seconds (600 ticks)
            if (sched_counter == (SIMULATION ? 50 - 1 : 600 - 1)) begin
                sched_counter <= 0;
                if (sched_minutes == 59) begin
                    sched_minutes <= 0;
                end else begin
                    sched_minutes <= sched_minutes + 1'b1;
                end
                
                // Simple schedule table (20-minute cycle for demonstration)
                // 00 - 04 min: Night scene (Scene 3)
                // 05 - 09 min: Morning work (Scene 2)
                // 10 - 14 min: Evening relax (Scene 1)
                // 15 - 19 min: All OFF (Scene 0)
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

    // ==========================================
    // 2. ALARM TRIGGER LOGIC
    // ==========================================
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

    // Alarm light flasher (Flashes output at ~1 Hz using tick_10)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            alarm_flash_cnt <= 0;
            alarm_flash_out <= 1'b0;
        end else if (tick_10) begin
            if (state == STATE_ALARM) begin
                if (alarm_flash_cnt == 5 - 1) begin // toggle every 0.5s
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

    // ==========================================
    // 3. STATE TRANSITION LOGIC
    // ==========================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= STATE_OFF;
        end else begin
            state <= next_state;
        end
    end

    always @(*) begin
        next_state = state;
        
        // Priority 1: Emergency Alarm override
        if (alarm_trigger) begin
            next_state = STATE_ALARM;
        end else begin
            case (state)
                STATE_ALARM: begin
                    // Remain in alarm until alarm_trigger is cleared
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
                        // Revert to scheduler or off when motion is idle
                        next_state = STATE_SCHED;
                    end
                end

                STATE_MANUAL: begin
                    // Stays in manual override until manually cleared or reset, 
                    // or if another automatic scheduled scene comes in (optional, let's keep user manual priority)
                    if (btn3_clear_alarm) begin
                        next_state = STATE_OFF;
                    end
                end

                default: next_state = STATE_OFF;
            endcase
        end
    end

    // ==========================================
    // 4. MANUAL & CONFIGURATION REGISTERS
    // ==========================================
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
            // Manage Night Mode config
            if (cmd_set_night_mode) begin
                night_mode <= cmd_night_mode_on;
            end

            // Physical button interactions (Toggle manual lights/fans)
            if (btn0_L0_toggle) begin
                man_L0 <= (man_L0 == 8'd0) ? 8'd255 : 8'd0;
            end
            if (btn1_L1_toggle) begin
                man_L1 <= (man_L1 == 8'd0) ? 8'd255 : 8'd0;
            end
            if (btn2_F0_toggle) begin
                man_F0 <= (man_F0 == 8'd0) ? 8'd180 : 8'd0;
            end

            // UART command sets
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
                // If the user loads a scene manually, copy ROM values to manual registers
                // scene_idx_rom will read cmd_scene_idx in next cycle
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

    // ROM scene index selector based on state
    always @(*) begin
        if (state == STATE_SCHED) begin
            scene_idx_rom = sched_scene_idx;
        end else if (cmd_load_scene) begin
            scene_idx_rom = cmd_scene_idx;
        end else begin
            scene_idx_rom = 3'd0;
        end
    end

    // ==========================================
    // 5. SENSOR AUTO MODE TIMEOUTS
    // ==========================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            auto_timer <= 0;
        end else if (state == STATE_AUTO) begin
            if (pir) begin
                auto_timer <= AUTO_TIMEOUT; // Rearm timer if motion is active
            end else if (tick_10 && (auto_timer > 0)) begin
                auto_timer <= auto_timer - 1'b1;
            end
        end else begin
            auto_timer <= 0;
        end
    end

    // ==========================================
    // 6. OUTPUT MULTIPLEXER (Based on FSM state)
    // ==========================================
    always @(*) begin
        // Reset defaults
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
                // Flash all lights high and low for emergency visibility
                duty_L0 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_L1 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_L2 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_L3 = alarm_flash_out ? 8'd255 : 8'd0;
                duty_F0 = 8'd0; // Cut fans
                duty_F1 = 8'd0;
                relays  = 4'b0000; // Shut down sockets to avoid fire/shock
            end

            STATE_MANUAL: begin
                // Apply manual controls with night mode caps
                duty_L0 = (man_L0 > max_light_val) ? max_light_val : man_L0;
                duty_L1 = (man_L1 > max_light_val) ? max_light_val : man_L1;
                duty_L2 = (man_L2 > max_light_val) ? max_light_val : man_L2;
                duty_L3 = (man_L3 > max_light_val) ? max_light_val : man_L3;
                duty_F0 = man_F0;
                duty_F1 = man_F1;
                relays  = man_R;
            end

            STATE_AUTO: begin
                // Auto lighting rules: Turn on lights when dark and motion active.
                // If motion becomes inactive but timer hasn't expired yet:
                // dim the lights to save energy (ECO mode).
                if (pir) begin
                    duty_L0 = (8'd180 > max_light_val) ? max_light_val : 8'd180;
                    duty_L1 = (8'd150 > max_light_val) ? max_light_val : 8'd150;
                end else begin // Motion inactive, dimming before timeout
                    duty_L0 = (8'd40 > max_light_val) ? max_light_val : 8'd40;
                    duty_L1 = (8'd30 > max_light_val) ? max_light_val : 8'd30;
                end

                // Temp regulation: high temp turns on AC (Relay 0) and Fan 0
                if (temp_high) begin
                    duty_F0 = 8'd200; // AC fan high
                    relays  = 4'b0001; // Relay 0 active (AC Compressor)
                end else begin
                    duty_F0 = 8'd0;
                    relays  = 4'b0000;
                end
                
                duty_L2 = 8'd0;
                duty_L3 = 8'd0;
                duty_F1 = 8'd0;
            end

            STATE_SCHED: begin
                // Apply ROM values with night mode caps
                duty_L0 = (rom_L0 > max_light_val) ? max_light_val : rom_L0;
                duty_L1 = (rom_L1 > max_light_val) ? max_light_val : rom_L1;
                duty_L2 = (rom_L2 > max_light_val) ? max_light_val : rom_L2;
                duty_L3 = (rom_L3 > max_light_val) ? max_light_val : rom_L3;
                duty_F0 = rom_F0;
                duty_F1 = rom_F1;
                relays  = rom_R;
            end

            STATE_OFF: begin
                // All outputs remain off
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
