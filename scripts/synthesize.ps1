# ---------------------------------------------------------------------
# File: synthesize.ps1
#
# Exercise 8 on Windows: builds the bootloader firmware in WSL (it becomes the RAM contents of
# the bitstream), then runs the official synth/synth.tcl with the Windows installation of
# Vivado. Results: build\synth\hades-v.bit, hades-v.bin, reports\*.rpt, vivado.log
#
#   .\scripts\synthesize.ps1
#   .\scripts\synthesize.ps1 -Vivado D:\Xilinx\2024.2\Vivado\bin\vivado.bat
# ---------------------------------------------------------------------
param([string] $Vivado = "C:\Xilinx\2025.2\Vivado\bin\vivado.bat")

$repo  = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$synth = Join-Path $repo "build\synth"

& (Join-Path $PSScriptRoot "hades.ps1") make --no-print-directory build/test/c/bootloader/init.mem
if ($LASTEXITCODE -ne 0) { Write-Host "bootloader build failed"; exit 1 }

New-Item -ItemType Directory -Force $synth | Out-Null
Push-Location $synth
& $Vivado -mode batch -source ..\..\synth\synth.tcl -log vivado.log -journal vivado.jou
$status = $LASTEXITCODE
Pop-Location

$issues = (Select-String -Path (Join-Path $synth "vivado.log") -Pattern '^(ERROR|CRITICAL WARNING|WARNING)').Count
Write-Host "Vivado exit code $status, $issues error/warning line(s) in build\synth\vivado.log"
Write-Host "Bitstream: build\synth\hades-v.bit   Reports: build\synth\reports\"
exit $status
