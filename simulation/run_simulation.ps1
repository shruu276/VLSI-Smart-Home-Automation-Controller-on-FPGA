# run_simulation.ps1
# PowerShell script to automate compiling and executing the Smart Home Controller simulation
# using Icarus Verilog (iverilog) and vvp.

$rtl_files = @(
    "../rtl/clk_en.v",
    "../rtl/debounce.v",
    "../rtl/pwm8.v",
    "../rtl/scenes.v",
    "../rtl/uart_rx.v",
    "../rtl/uart_tx.v",
    "../rtl/proto.v",
    "../rtl/ctrl_fsm.v",
    "../rtl/top.v"
)
$tb_file = "../tb/home_tb.v"
$output_file = "sim_out.vvp"

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Compiling Smart Home Automation FPGA..." -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# Check if iverilog is installed
if (Get-Command iverilog -ErrorAction SilentlyContinue) {
    # Compile
    $cmd = "iverilog -o $output_file -g2005-sv " + ($rtl_files -join " ") + " " + $tb_file
    Write-Host "Running: $cmd" -ForegroundColor Gray
    Invoke-Expression $cmd

    if ($LASTEXITCODE -eq 0) {
        Write-Host "`nCompilation Successful! Running simulation..." -ForegroundColor Green
        
        # Execute
        vvp $output_file
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "`nSimulation Finished successfully. Output dumped to simulation/home.vcd" -ForegroundColor Green
            Write-Host "Open GTKWave to inspect the simulation wave." -ForegroundColor Yellow
        } else {
            Write-Host "`nSimulation execution failed!" -ForegroundColor Red
        }
    } else {
        Write-Host "`nCompilation Failed!" -ForegroundColor Red
    }
} else {
    Write-Host "Error: 'iverilog' (Icarus Verilog) is not installed or not in system PATH." -ForegroundColor Red
    Write-Host "Please install Icarus Verilog to run simulation locally, or upload the code to EDA Playground." -ForegroundColor Yellow
}
