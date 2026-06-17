# Smart Home Automation Controller on FPGA

An industry-oriented VLSI course project implementing a parameterizable, priority-based smart home automation controller in Verilog HDL. Featuring synchronous input debouncing, clock-enable tick division, multi-channel PWM dimmers, a preset scene ROM, custom UART packet communications for IoT gateways, and critical safety interlock systems.

---

## 🚀 Overview & Key Features
This project designs and verifies a hardware-based smart home controller on an FPGA. Unlike software-driven microcontrollers that can experience crash loops or interrupt latency, this controller utilizes the FPGA's parallel architecture to evaluate sensors, manage load cycles, and enforce safety shutdowns in real-time.

*   **Load Control**: Supports 4 dimmable lighting channels (via 8-bit PWM), 2 variable-speed fan controllers (via 8-bit PWM), and 4 relay-controlled sockets.
*   **Sensor Automation**: Triggers lighting and climate systems based on PIR (motion), LDR (darkness), and temperature sensors. Includes automatic dimming and timeout.
*   **Central Control FSM**: Priority-based Finite State Machine (Alarm > Manual Override > Sensor Auto > Scheduler > Off).
*   **IoT UART Bridge**: Implements a packet protocol engine (header, command, length, checksum) to interface with Wi-Fi modules (ESP32/Raspberry Pi) for MQTT and Home Assistant integration.
*   **Safety Interlocks**: Immediate overcurrent cut-off and door breach alarms. Locks system, opens relays, disables fans, and flashes emergency lights.
*   **Night Mode**: Enforces brightness caps (max 60/255 duty cycle) on lights for energy savings.

---

## 📁 Folder Structure
```
Smart-Home-Automation-FPGA/
│
├── rtl/                   # Synthesizable Verilog Source Files
│   ├── clk_en.v           # Clock-enable tick generator (1 kHz and 10 Hz)
│   ├── debounce.v         # Asynchronous double-FF sync & integrator debouncer
│   ├── pwm8.v             # 8-bit Pulse Width Modulator
│   ├── scenes.v           # Lookup Table (ROM) with 8 scene configurations
│   ├── uart_rx.v          # 16x oversampling UART Receiver
│   ├── uart_tx.v          # UART Transmitter
│   ├── proto.v            # Binary protocol frame parser & telemetry generator
│   ├── ctrl_fsm.v         # Central priority-based Control FSM
│   └── top.v              # Top-level module wrapper
│
├── tb/                    # Testbenches
│   └── home_tb.v          # Self-checking testbench
│
├── constraints/           # Physical Constraint Files
│   └── board_pins.xdc     # Pinout mappings for Digilent Nexys A7-100T
│
├── simulation/            # Simulation Automation
│   └── run_simulation.ps1 # Compile & run script (Icarus Verilog)
│
├── docs/                  # Detailed Project Reports & Guides
│   └── project_report.md  # Comprehensive project report & interview prep
│
└── README.md              # Project showcase page
```

---

## ⚡ VLSI & Digital Design Concepts Used
1.  **Finite State Machine (FSM)**: Implemented as a clean Moore/Mealy machine to execute logic states sequentially and safely.
2.  **Clock-Enable Tick Generator**: Avoids clock-domain-crossing (CDC) timing violations by using clock-enable tick flags on a single system clock domain instead of frequency divider clocks.
3.  **Metastability & Contact Debouncing**: Synchronizes external sensor switches via D-flip-flops and filters contact bounce using integrating counters.
4.  **Pulse Width Modulation (PWM)**: Standard 8-bit counter comparisons running at high clock speed to provide flicker-free analogue outputs.
5.  **Look-Up Table (ROM)**: Hardcoded scene table maps scene selections to multiple outputs in a single lookup cycle.
6.  **UART Protocol Engine**: Integrates oversampled serial receiver/transmitter with XOR checksum framing for reliable board-to-MCU networking.

---

## 🔄 FSM priority and State Transitions
```
                +---------------------------------------+
                |          [STATE_OFF] (Idle)           |
                +-------------------+-------------------+
                                    |
            +-----------------------+-----------------------+
            | (PIR & LDR)           | (Button/UART Cmd)     | (Scheduler Trigger)
            ▼                       ▼                       ▼
    +---------------+       +---------------+       +---------------+
    | [STATE_AUTO]  |       | [STATE_MANU]  |       | [STATE_SCHED] |
    +-------+-------+       +-------+-------+       +-------+-------+
            |                       |                       |
            +-----------------------+-----------------------+
                                    | (Overcurrent / Breach)
                                    ▼
                        +-----------------------+
                        |     [STATE_ALARM]     |
                        +-----------------------+
```

---

## 🛠️ How to Simulate & Verify

### Option 1: Local Simulation (Icarus Verilog + PowerShell)
If you have **Icarus Verilog** installed:
1.  Open PowerShell and navigate to the project directory:
    ```powershell
    cd simulation
    ```
2.  Execute the script:
    ```powershell
    .\run_simulation.ps1
    ```
3.  The simulation will run and dump waveforms to `simulation/home.vcd`. Open the VCD file in **GTKWave** to analyze the logic.

### Option 2: EDA Playground (Cloud Simulation)
1.  Go to [EDA Playground](https://www.edaplayground.com).
2.  Copy the code from the files inside `rtl/` and `tb/home_tb.v`.
3.  Select **Icarus Verilog** or **Aldec Riviera-PRO** as the simulator.
4.  Check **EPWave** to view waveforms online.
5.  Click **Run**.

---

## 📊 Sample Waveform Verification Logs
When the simulation script runs, the self-checking testbench displays logs verifying proper functionality:
```text
====================================================
Starting Smart Home Automation Controller Simulation
====================================================
[PASS] System initialized correctly in STATE_OFF.

--- Testing Phase 2: Physical Button Control ---
[PASS] Transitioned to STATE_MANUAL after button press.
[PASS] Light 0 successfully toggled ON via physical button.
[PASS] Manual override cleared successfully.

--- Testing Phase 3: Sensor Automation Mode ---
[PASS] Transitioned to STATE_AUTO upon Dark + PIR detection.
[PASS] Auto lighting turned ON to default auto levels (L0=180, L1=150).
[PASS] High temperature auto-activated Fan 0 (duty=200) and Relay 0 (AC compressor).

--- Testing Phase 4: Auto Mode Idle Timeout ---
[PASS] System dimmed lights (L0=40, L1=30) while waiting for motion timeout.
[PASS] Auto mode timed out and successfully exited back to scheduling/off.

--- Testing Phase 5: UART Host Command Execution ---
[TB] Sending UART Frame: CMD=0x01, LEN=2, Payload=[0x00, 0xC8]
[PASS] UART SET_DUTY command executed. L0 set to 200.
[TB] Sending UART Frame: CMD=0x04, LEN=1, Payload=[0x01, 0x00]
[PASS] UART SET_NIGHT_MODE command executed. Night mode active.
[PASS] Light 0 intensity successfully capped at Night Mode threshold (60).
[TB] Sending UART Frame: CMD=0x03, LEN=1, Payload=[0x02, 0x00]
[PASS] UART LOAD_SCENE (Work Presets) executed correctly.

--- Testing Phase 6: Safety Alarms & Interlocks ---
[PASS] System entered emergency STATE_ALARM immediately on overcurrent.
[PASS] Emergency interlock successfully cut power to fans and relay sockets.
[PASS] System cleared from Alarm and returned to S_OFF.

====================================================
Smart Home Automation Controller Verification Completed!
====================================================
```

---

## 📷 Screenshots Checklist (Proof of Work)
To present this project on GitHub for recruiters, take the following screenshots and place them in the `/images` folder:
- [ ] **RTL Design Hierarchy**: Screenshot of your Vivado Sources window showing the file structure.
- [ ] **Simulation Waveforms**: Captures of GTKWave or Vivado Waveform Viewer showing:
    - *Overcurrent trigger*: Instant transition to S_ALARM, cutting relays to 0.
    - *Auto Mode Dimming*: Lights dropping to 40/30 duties upon PIR motion loss.
    - *UART frame sync*: Zoom in on the serial RX bits and the subsequent `rx_done` flag.
- [ ] **Elaborated Design Schematic**: Open the Elaborated Design in Vivado and capture the gate-level schematic.
- [ ] **Synthesis Summary**: Vivado Synthesis Report showing successful compilation with zero errors or latches.
- [ ] **Utilization Report**: Pie charts/tables showing FPGA resource consumption (LUTs, FFs, I/O pins).

---

## 🌟 Future Scope & Extensions
1.  **Physical Sensor Interfaces**: Add I2C Master modules (e.g., to read temperature from an LM75) and SPI Master modules (to read LDR voltage levels via an ADC).
2.  **Home Assistant Integration**: Flash an ESP32 with ESPHome using a custom UART configuration to map this protocol natively into Home Assistant dashboard buttons.
3.  **Non-Volatile Memory (NVM)**: Interface with an SPI Flash memory block to save user scene adjustments so they persist after power cycles.
4.  **Formal Verification**: Write safety assertions in SystemVerilog Bind format and run SymbiYosys to mathematically prove that the alarm always shuts down the relays.

---

## 🎓 Learning Outcomes
*   Designed parameterizable digital controllers using Verilog HDL.
*   Managed asynchronous logic hazards through synchronized debouncing.
*   Designed complex multi-state priority control state machines.
*   Implemented precise Pulse Width Modulation (PWM) duty cycling.
*   Verified digital systems using self-checking testbenches and waveform analysis.
*   Structured a VLSI development workflow in Xilinx Vivado.
