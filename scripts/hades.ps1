# ---------------------------------------------------------------------
# File: hades.ps1
#
# Runs a HaDes-V command inside WSL (Ubuntu-24.04) from Windows PowerShell, in this repository,
# with the Verilator 5.006 build that matches the golden reference libraries.
#
#   .\scripts\hades.ps1 make test/asm/ops
#   .\scripts\hades.ps1 test/run_all.sh
#   .\scripts\hades.ps1 tutorial/check.sh 2
#
# Override the distribution or Verilator:  $env:HADES_WSL_DISTRO, $env:HADES_VERILATOR
# ---------------------------------------------------------------------
param([Parameter(ValueFromRemainingArguments = $true)][string[]] $Command)

if (-not $Command) {
    Write-Host "usage: .\scripts\hades.ps1 <command inside the repository>, e.g. make test/asm/ops"
    exit 2
}

$distro    = if ($env:HADES_WSL_DISTRO) { $env:HADES_WSL_DISTRO } else { "Ubuntu-24.04" }
$verilator = if ($env:HADES_VERILATOR)  { $env:HADES_VERILATOR }  else { "/opt/verilator-5.006/bin/verilator" }

$repo    = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$drive   = $repo.Substring(0, 1).ToLower()
$wslPath = "/mnt/$drive" + ($repo.Substring(2) -replace '\\', '/')

wsl.exe -d $distro --exec bash -lc "cd '$wslPath' && export VERILATOR='$verilator' && $($Command -join ' ')"
exit $LASTEXITCODE
