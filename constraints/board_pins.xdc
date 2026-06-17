## constraints/board_pins.xdc
## Physical constraints mapping for the Smart Home Automation Controller on FPGA.
## Targeted at the Digilent Nexys A7-100T Board (XC7A100T-1CSG324C).
##
## This file maps system clocks, slide switches (sensors), pushbuttons (manual controls),
## onboard LEDs (PWM visualizers, relay statuses, alarms), and the USB UART bridge.

# ==========================================
# 1. CLOCK SIGNAL (100 MHz Master Oscillator)
# ==========================================
# Note: If the board oscillator runs at 100 MHz, the top-level CLK_HZ parameter should
# be overridden to 100_000_000 during instantiation in the hardware wrapper, or 
# the clock enable divider will count twice as fast.
set_property -dict { PACKAGE_PIN E3    IOSTANDARD LVCMOS33 } [get_ports { clk_50m }];
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_50m }];

# ==========================================
# 2. SYSTEM RESET (Center Pushbutton)
# ==========================================
set_property -dict { PACKAGE_PIN N17   IOSTANDARD LVCMOS33 } [get_ports { rst_btn }]; # BTNC

# ==========================================
# 3. SENSOR & SWITCH INPUTS (Slide Switches)
# ==========================================
set_property -dict { PACKAGE_PIN J15   IOSTANDARD LVCMOS33 } [get_ports { pir_raw }];           # SW0
set_property -dict { PACKAGE_PIN L16   IOSTANDARD LVCMOS33 } [get_ports { ldr_dark_raw }];      # SW1
set_property -dict { PACKAGE_PIN M13   IOSTANDARD LVCMOS33 } [get_ports { overcur_raw }];       # SW2
set_property -dict { PACKAGE_PIN R15   IOSTANDARD LVCMOS33 } [get_ports { temp_high_raw }];     # SW3
set_property -dict { PACKAGE_PIN R17   IOSTANDARD LVCMOS33 } [get_ports { door_open_raw }];     # SW4
set_property -dict { PACKAGE_PIN T18   IOSTANDARD LVCMOS33 } [get_ports { security_mode_raw }]; # SW5

# ==========================================
# 4. MANUAL CONTROLS (Momentary Pushbuttons)
# ==========================================
set_property -dict { PACKAGE_PIN P17   IOSTANDARD LVCMOS33 } [get_ports { btn0_raw }]; # BTNL (Toggle L0)
set_property -dict { PACKAGE_PIN M17   IOSTANDARD LVCMOS33 } [get_ports { btn1_raw }]; # BTNR (Toggle L1)
set_property -dict { PACKAGE_PIN M18   IOSTANDARD LVCMOS33 } [get_ports { btn2_raw }]; # BTNU (Toggle F0)
set_property -dict { PACKAGE_PIN P18   IOSTANDARD LVCMOS33 } [get_ports { btn3_raw }]; # BTND (Clear Alarm)

# ==========================================
# 5. USB-UART BRIDGE (ESP32/PC Serial Interface)
# ==========================================
set_property -dict { PACKAGE_PIN C4    IOSTANDARD LVCMOS33 } [get_ports { uart_rx_line }]; # MCU_RXD (FPGA Rx)
set_property -dict { PACKAGE_PIN D4    IOSTANDARD LVCMOS33 } [get_ports { uart_tx_line }]; # MCU_TXD (FPGA Tx)

# ==========================================
# 6. PWM LIGHT & FAN OUTPUTS (LEDs 0 to 5)
# ==========================================
# The brightness of LEDs 0..3 will modulate to visually demonstrate PWM dimming.
set_property -dict { PACKAGE_PIN H17   IOSTANDARD LVCMOS33 } [get_ports { L0_PWM }];    # LED0
set_property -dict { PACKAGE_PIN K15   IOSTANDARD LVCMOS33 } [get_ports { L1_PWM }];    # LED1
set_property -dict { PACKAGE_PIN J13   IOSTANDARD LVCMOS33 } [get_ports { L2_PWM }];    # LED2
set_property -dict { PACKAGE_PIN N14   IOSTANDARD LVCMOS33 } [get_ports { L3_PWM }];    # LED3
set_property -dict { PACKAGE_PIN R18   IOSTANDARD LVCMOS33 } [get_ports { F0_PWM }];    # LED4 (Fan 0 Speed indicator)
set_property -dict { PACKAGE_PIN V17   IOSTANDARD LVCMOS33 } [get_ports { F1_PWM }];    # LED5 (Fan 1 Speed indicator)

# ==========================================
# 7. RELAY SOCKET CONTROLS (LEDs 10 to 13)
# ==========================================
set_property -dict { PACKAGE_PIN U14   IOSTANDARD LVCMOS33 } [get_ports { R0 }]; # LED10 (Relay Socket 0)
set_property -dict { PACKAGE_PIN T16   IOSTANDARD LVCMOS33 } [get_ports { R1 }]; # LED11 (Relay Socket 1)
set_property -dict { PACKAGE_PIN V15   IOSTANDARD LVCMOS33 } [get_ports { R2 }]; # LED12 (Relay Socket 2)
set_property -dict { PACKAGE_PIN V14   IOSTANDARD LVCMOS33 } [get_ports { R3 }]; # LED13 (Relay Socket 3)

# ==========================================
# 8. STATUS INDICATORS (LEDs 14 and 15)
# ==========================================
set_property -dict { PACKAGE_PIN V12   IOSTANDARD LVCMOS33 } [get_ports { NIGHT_LED }]; # LED14 (Night Mode Active)
set_property -dict { PACKAGE_PIN V11   IOSTANDARD LVCMOS33 } [get_ports { ALARM_LED }]; # LED15 (Alarm Active / Siren)

# ==========================================
# 9. VOLTAGE CONFIGURATION (Best Practice)
# ==========================================
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
