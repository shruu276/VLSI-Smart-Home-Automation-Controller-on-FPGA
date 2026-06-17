# Project Report: Smart Home Automation Controller on FPGA

## 1. Project Objective
The objective of this project is to design, verify, and document a parameterizable, industry-relevant **Smart Home Automation Controller** on an FPGA. The system manages multiple loads including 4 dimmable lighting channels (via 8-bit Pulse Width Modulation), 2 fan speed channels (via 8-bit PWM), and 4 relay socket switches. It processes inputs from physical switches and sensors (PIR motion, LDR light level, digital temperature threshold, door/window contacts, and power overcurrent safety) and implements a priority-based control FSM. Additionally, it integrates a hardware UART transceiver and packet protocol engine to enable remote monitoring and control via an IoT bridge (like an ESP32 or Raspberry Pi linked to MQTT or Home Assistant).

---

## 2. System Architecture & Concepts
Home and building automation systems require low-latency, deterministic, and highly reliable control logic. While software running on microcontrollers can experience task scheduling delay or crash, an FPGA implementation runs all sensory evaluations and safety interlocks concurrently in hardware, ensuring immediate safety cut-off and jitter-free PWM signals.

### Conceptual Explanations
*   **Simple Explanation**: Think of this controller as the central brain of a smart house. It monitors the home through sensors (checking if someone is in the room, if it is dark, or if a door is open) and buttons. If it is dark and someone walks in, it turns on the lights. If the temperature gets hot, it turns on the AC. If it detects a safety hazard like an electrical short (overcurrent), it immediately shuts off power to the sockets and flashes the alarm lights. It also has a serial communications bridge so that a Wi-Fi-enabled chip (like an ESP32) can let you monitor or control your house from a smartphone app.
*   **Technical Explanation**: The system is a hardware-implemented multi-channel control system designed in Verilog HDL. It uses asynchronous input conditioning (synchronization and integration debouncing) to prevent metastability and debounce contacts. It relies on a single clock domain, utilizing clock-enable ticks (1 kHz for PWM counters and 10 Hz for scheduler/timers) to maintain design synchronous hygiene and avoid Clock Domain Crossing (CDC) errors. The control logic is driven by a Finite State Machine (FSM) that prioritizes safety over user and automation commands. System parameters can be configured at compile-time (e.g., clock frequency, UART baud rate, simulation mode).

### Block Diagram Workflow
```
[Physical Sensors / Switches]
         │ (Asynchronous raw signals)
         ▼
 ┌────────────────────────────────────────────────────────┐
 │ Input Conditioning (Double-FF Sync + Debounce Counter) │
 └───────────────────────┬────────────────────────────────┘
                         │ (Synchronous clean signals)
                         ▼
 ┌────────────────────────────────────────────────────────┐     ┌────────────────┐
 │                 Central Control FSM                    │◄───►│ Scene Presets  │
 └───────────────────────┬────────────────────────────────┘     │ (ROM Table)    │
                         │                                      └────────────────┘
                         ├────────────────────────┐
                         ▼                        ▼
 ┌──────────────────────────────────────┐ ┌──────────────────────────────────────┐
 │    Appliance PWM / Relay Outputs     │ │      UART Protocol Transceiver       │
 │   (Lighting, Fan Speed, Relays)      │ │          (ESP32 IoT Bridge)          │
 └──────────────────────────────────────┘ └───────────────────┬──────────────────┘
                                                              │ (Rx / Tx Lines)
                                                              ▼
                                                        [ESP32 / MQTT]
```

---

## 3. Input / Output Signals
The system contains 14 external I/O ports connected to board components, sensors, and external communication channels.

| Signal Name | Direction | Width | Pin Category | Description |
| :--- | :---: | :---: | :--- | :--- |
| `clk_50m` | Input | 1 | Clock | Master clock source (50 MHz default, scaling compatible) |
| `rst_btn` | Input | 1 | Pushbutton | Master Reset (Active-High, mapped to center button) |
| `pir_raw` | Input | 1 | Slide Switch | Passive Infrared Sensor (High = Motion detected) |
| `ldr_dark_raw` | Input | 1 | Slide Switch | Light Dependent Resistor (High = Dark environment) |
| `overcur_raw` | Input | 1 | Slide Switch | Current sensor threshold (High = Power fault/short) |
| `temp_high_raw`| Input | 1 | Slide Switch | Temperature sensor comparator (High = Too hot) |
| `door_open_raw`| Input | 1 | Slide Switch | Door/Window magnetic contact (High = Open) |
| `security_mode_raw`| Input | 1 | Slide Switch | Arm Security System (High = Security Armed) |
| `btn0_raw` | Input | 1 | Pushbutton | Manual control: Toggle Light 0 ON/OFF |
| `btn1_raw` | Input | 1 | Pushbutton | Manual control: Toggle Light 1 ON/OFF |
| `btn2_raw` | Input | 1 | Pushbutton | Manual control: Toggle Fan 0 ON/OFF |
| `btn3_raw` | Input | 1 | Pushbutton | Manual override clear / Alarm clear button |
| `uart_rx_line` | Input | 1 | Serial Port | Receive line (RX) from ESP32 / PC |
| `uart_tx_line` | Output | 1 | Serial Port | Transmit line (TX) to ESP32 / PC |
| `L0_PWM` to `L3_PWM` | Output | 4 | LED/PMOD | PWM outputs driving dimmable lighting channels |
| `F0_PWM`, `F1_PWM` | Output | 2 | LED/PMOD | PWM outputs driving variable-speed fan controllers |
| `R0` to `R3` | Output | 4 | LED/Relay | Relay coil digital control signals (High = Relay closed) |
| `ALARM_LED` | Output | 1 | LED | Red Status LED (Flashes during Alarm state) |
| `NIGHT_LED` | Output | 1 | LED | Blue Status LED (Indicates Night Mode is active) |

---

## 4. Control Logic & Finite State Machine
The core decision-making lies inside [ctrl_fsm.v](file:///C:/Users/Admin/.gemini/antigravity/scratch/Smart-Home-Automation-FPGA/rtl/ctrl_fsm.v). The controller switches between 5 states depending on input priorities:

```mermaid
stateDiagram-v2
    [*] --> STATE_OFF : Reset
    STATE_OFF --> STATE_MANUAL : Button Press / UART Cmd
    STATE_OFF --> STATE_AUTO : PIR & LDR Active
    STATE_OFF --> STATE_SCHED : Scheduled Scene Trigger
    
    STATE_SCHED --> STATE_MANUAL : Button Press / UART Cmd
    STATE_SCHED --> STATE_AUTO : PIR & LDR Active
    
    STATE_AUTO --> STATE_MANUAL : Button Press / UART Cmd
    STATE_AUTO --> STATE_SCHED : Motion Timer Timeout
    
    STATE_MANUAL --> STATE_OFF : Clear Alarm Button (btn3)
    
    STATE_OFF --> STATE_ALARM : Overcurrent / Door Open (Armed)
    STATE_SCHED --> STATE_ALARM : Overcurrent / Door Open (Armed)
    STATE_AUTO --> STATE_ALARM : Overcurrent / Door Open (Armed)
    STATE_MANUAL --> STATE_ALARM : Overcurrent / Door Open (Armed)
    
    STATE_ALARM --> STATE_OFF : Clear Alarm Button (btn3)
```

### State Definitions
1.  **STATE_OFF (3'd0)**: System is idle. All lights, fans, and relays are turned off.
2.  **STATE_SCHED (3'd1)**: System is driven by the internal simulated clock scheduler. Scenes (Evening, Work, Night, Off) load automatically at fixed time intervals.
3.  **STATE_AUTO (3'd2)**: Sensor-driven automation mode. Triggered when LDR detects darkness and PIR detects motion. AC compressor activates if temperature is high. If motion stops, the system dims lights (ECO mode) and exits to `STATE_SCHED` after a timeout.
4.  **STATE_MANUAL (3'd3)**: High-priority manual override. Activated by pressing onboard buttons or sending UART override commands. User selections take priority.
5.  **STATE_ALARM (3'd4)**: Highest priority safety state. Activated by overcurrent detection or door breach while armed. System locks, disables power sockets (relays = 0), shuts off fans to contain drafts, and flashes all lights at 1 Hz.

### Priority Resolution Table
When multiple triggers occur simultaneously, the FSM resolves them according to this hierarchy:

| Current State | Active Inputs | Next State | Outputs Policy | Rationale |
| :--- | :--- | :---: | :--- | :--- |
| **Any State** | `overcur == 1` or `door_open == 1` (armed) | **STATE_ALARM** | Relays=0, Fans=0, Lights=Flashes | Fire prevention and security take absolute precedence. |
| **Any State** | `manual_event` (Button/UART Cmd) | **STATE_MANUAL** | User selection | User manual inputs override sensors and schedules. |
| **OFF/SCHED** | `pir == 1` and `dark == 1` | **STATE_AUTO** | Lights=Auto levels, Fan=Temp-driven | Auto-activate convenience lighting and climate controls. |
| **OFF** | `sched_scene_update == 1` | **STATE_SCHED** | ROM Preset levels | Follow time-of-day profile if no overrides or motion. |

---

## 5. UART Communication Protocol
The FPGA features a custom binary serial interface running at 115200-N-8-1 to communicate with a secondary network chip (like an ESP32).

### Packet Structures
*   **Host to FPGA Frame**: `0xAA <CMD> <LEN> <Payload Bytes...> <XOR_Checksum>`
    *   *SET_DUTY (CMD=0x01, LEN=2)*: Payload = `[channel_idx, duty_value]`.
    *   *SET_RELAY (CMD=0x02, LEN=1)*: Payload = `[relay_mask]`.
    *   *LOAD_SCENE (CMD=0x03, LEN=1)*: Payload = `[scene_idx]`.
    *   *SET_NIGHT_MODE (CMD=0x04, LEN=1)*: Payload = `[1=ON, 0=OFF]`.
*   **FPGA to Host Telemetry**: `0x55 <EVT> <LEN> <Payload Bytes...> <XOR_Checksum>`
    *   *STATUS (EVT=0x81, LEN=9)*: Payload = `[L0, L1, L2, L3, F0, F1, relay_state, flags, temp_val]`. Transmitted every 1 second.
    *   *SENSOR (EVT=0x82, LEN=4)*: Payload = `[pir, dark, overcurrent, temp_val]`. Transmitted instantly on sensor state transition.

---

## 6. Simulation & Verification Plan
The design has been verified using [home_tb.v](file:///C:/Users/Admin/.gemini/antigravity/scratch/Smart-Home-Automation-FPGA/tb/home_tb.v). The testbench models physical timing, serial data streaming, and faults:

1.  **Phase 1: Power-On Reset**: System resets and confirms all outputs are zero.
2.  **Phase 2: Manual Control**: Toggles physical buttons and asserts that duty cycles change and FSM locks into `STATE_MANUAL`.
3.  **Phase 3: Sensor Auto**: Asserts `pir_raw` and `ldr_dark_raw`, verifying that lights turn on. Triggers `temp_high_raw` and verifies that Fan 0 and AC Relay 0 activate.
4.  **Phase 4: Timeout/ECO Mode**: Deasserts `pir_raw` and monitors the lights dimming to energy-saving levels before turning off.
5.  **Phase 5: UART Command Parsing**: Streams serial data corresponding to `SET_DUTY`, `SET_NIGHT_MODE` (capping light brightness), and `LOAD_SCENE`. Checks output compliance.
6.  **Phase 6: Safety Alarm**: Triggers `overcur_raw`, verifying that all relays immediately open (cut power) and alarm LED flashes.

---

## 7. FPGA Implementation Guide
This section explains how to implement the project using Xilinx Vivado.

### Vivado Project Creation
1.  Launch Vivado and select **Create Project**.
2.  Set the project name to `Smart_Home_Controller` and choose **RTL Project**.
3.  Add all source files from `rtl/` (`clk_en.v`, `debounce.v`, `pwm8.v`, `scenes.v`, `uart_rx.v`, `uart_tx.v`, `proto.v`, `ctrl_fsm.v`, `top.v`).
4.  Add the testbench file `tb/home_tb.v` as a simulation-only source.
5.  Add the constraints file `constraints/board_pins.xdc`.
6.  Select the target FPGA board or part (e.g., Nexys A7: `xc7a100tcsg324-1`).

### Synthesis & Implementation Steps
1.  **Run Synthesis**: Click **Run Synthesis** in Vivado Flow Navigator. Once finished, inspect the **Synthesis Report** to check resource utilization (LUTs, FFs, BRAMs).
2.  **Run Implementation**: Click **Run Implementation**. Vivado will perform placement and routing.
3.  **Generate Bitstream**: Click **Generate Bitstream** to create the `.bit` file for programming the FPGA.
4.  **Program Hardware**: Connect the Nexys A7 board to your computer via USB. Open Vivado **Hardware Manager**, select **Open Target**, then **Program Device** and select the generated `.bit` file.

### Virtual Verification Proof (No Hardware)
If you do not have physical hardware, you can prove your implementation works by uploading the following files to your portfolio:
*   **Simulation Waveform Output**: The generated `home.vcd` file showing timing matches.
*   **Synthesis Log / Report**: Upload the Vivado synthesis report (`synth_1/runme.log`) showing successful compilation and zero latch generation.
*   **Utilization Summary**: Screenshot or text report of device resources utilized.

---

## 8. Interview Preparation
Use these questions to prepare for technical interviews regarding this project.

### Q1: Explain your project.
**Answer**: I designed and verified a parameterizable Smart Home Automation Controller on an FPGA. The system manages domestic loads including 4 lighting channels (PWM-controlled), 2 fan speed channels (PWM-controlled), and 4 relay-controlled sockets. It integrates input conditioning (metastability synchronization and button/sensor debouncing) and a central priority-based Finite State Machine. It features automation triggers (PIR and LDR sensors), a scheduler, and high-priority manual overrides. Additionally, it implements a hardware UART transceiver and custom binary protocol parser to act as an IoT bridge to an ESP32 or Raspberry Pi for MQTT and Home Assistant integrations, along with strict emergency safety shutdown interlocks.

### Q2: Why did you choose an FPGA rather than a microcontroller for this system?
**Answer**: In home and industrial automation, safety-critical tasks (like overcurrent protection, gas leak detection, or fire alarms) and precise load timings (like multi-channel PWM or phase-cut dimming) must be deterministic and executed in real-time. A microcontroller runs instructions sequentially and can suffer from software crashes, stack overflows, or interrupt latency. An FPGA executes all logic in parallel, meaning sensor polling, safety cut-offs, and communication transceivers operate concurrently in dedicated hardware fabric, ensuring immediate response times and zero jitter.

### Q3: How did you handle asynchronous inputs from buttons and sensors in your design?
**Answer**: Asynchronous inputs can cause metastability and signal chatter. In my design, all external inputs pass through a synchronization and debouncing block (`debounce.v`). I first pass the asynchronous signal through a 2-stage D-flip-flop synchronizer to prevent metastability. Then, I feed the synchronized signal into an integration counter that increments only when the signal matches a clock-enable tick. The signal must remain stable for a predefined number of ticks before the debounced level is updated, and we extract a single clock-cycle pulse on the rising edge.

### Q4: Why did you use clock enables instead of creating separate divided clocks in your design?
**Answer**: Creating multiple clock domains by dividing clocks using counters or registers introduces Clock Domain Crossing (CDC) issues, setup/hold time violations, and routing skew, which complicates timing closure. Instead, I used a single clock domain running on the master oscillator and generated clock-enable "ticks" (pulses that are High for a single master clock cycle at 1 kHz or 10 Hz). The registers in the sub-modules remain on the main clock domain but only toggle their state when the clock-enable tick is High. This maintains a clean, synchronous design.

### Q5: Describe the priority resolution scheme in your FSM.
**Answer**: The FSM resolves priorities in the following order: Emergency Alarm > Manual Override > Sensor-Automation > Clock Scheduler > Default OFF.
*   The **Alarm** state is triggered by overcurrent or door breaches in security mode. It immediately cuts power to relays, stops fans to prevent circulating drafts, and flashes all lights.
*   **Manual Override** is triggered by a button press or UART command. It overrides sensors and scheduler presets.
*   **Sensor-Automation** turns lights on if it is dark and motion is detected, and runs a timeout counter.
*   **Scheduler** runs ROM-based scene presets periodically when no overrides are active.

### Q6: How does the UART packet parser ensure frame synchronization and data integrity?
**Answer**: The custom protocol uses a frame synchronization header (`0xAA` for Host-to-FPGA, and `0x55` for FPGA-to-Host) to identify the start of a packet. The packet structure includes a `CMD` byte, a `LEN` byte (which determines the size of the incoming payload), the payload itself, and an `XOR` checksum. The protocol parser (`proto.v`) uses a state machine to shift in bytes sequentially. It computes the cumulative XOR sum of the packet header, command, length, and payload, and compares it to the final checksum byte. The command is executed only if the checksum is valid, preventing noise from triggering false controls.

### Q7: What is the purpose of the Scene ROM in this project?
**Answer**: The Scene ROM (`scenes.v`) acts as a lookup table that maps a 3-bit scene index to preset levels for all 4 lights, 2 fans, and 4 relays. Rather than requiring the host processor to send individual commands to configure 10 separate parameters, the host or the internal scheduler simply transmits a single 3-bit scene index (such as "Evening" or "Night"). The ROM immediately retrieves and applies the configured presets, reducing communication overhead.

### Q8: How did you implement energy-saving (ECO) mode in your sensor automation?
**Answer**: When the system is in `STATE_AUTO` (triggered by motion in the dark), the lights are set to high brightness levels. If the PIR motion sensor stops detecting movement, rather than turning the lights off immediately, the FSM starts a timeout counter. During this timeout period, the lights are dimmed to a low value (dim caps) to save energy while keeping the pathway partially illuminated. If motion is detected again, the lights restore to full brightness; if no motion is detected before the timeout expires, the lights turn off completely.

### Q9: How does "Night Mode" protect energy consumption and eyes in your design?
**Answer**: Night Mode is a configurable boolean flag. When Night Mode is enabled, the FSM applies a strict limit (`max_light_val` capped at 60 out of 255) to the lighting duty cycles. Even if a manual user override or a scheduled scene requests a light to go to full brightness (e.g. 255), the FSM caps the intensity at the night mode threshold, preventing blinding glare and reducing energy consumption.

### Q10: How would you verify that your synthesis doesn't generate latches?
**Answer**: I would check the Vivado Synthesis Log file (`runme.log` or warning window) and search for "Latch" or warning message `[Synth 8-327] inferring latch`. To prevent latch generation in my RTL, I ensured that every combinational `always @(*)` block assigns default values to all outputs at the beginning of the block, and that all branches of `if-else` and `case` statements are fully defined, including a `default` case.

---

## 9. Conclusion
The Smart Home Automation Controller project successfully demonstrates key FPGA and VLSI digital design concepts including clock dividers, synchronous input conditioning, pulse width modulation, ROM memories, Finite State Machines, and UART interfaces. It is verified, compile-ready, and presents a complete proof-of-work portfolio suitable for git and recruitment.
