#!/usr/bin/env bash
# ---------------------------------------------------------------------
# File: run_bootloader_upload.sh
#
# Firmware upload test: boots the MCU with the bootloader in RAM and sends a C program's
# Intel HEX file over the UART (test/sv/bootloader_upload.sv). Passes if the uploaded
# program runs and its self-checks pass.
#
# Usage (from the repository root, inside Linux/WSL):
#   test/run_bootloader_upload.sh test/c/firmware_selftest
# ---------------------------------------------------------------------
set -euo pipefail

program="${1:-test/c/firmware_selftest}"
program="${program%.c}"
export VERILATOR="${VERILATOR:-verilator}"

make --no-print-directory build/test/c/bootloader/init.mem "build/${program}/out.hex"
mkdir -p build/test/sv/bootloader_upload
cp build/test/c/bootloader/init.mem build/test/sv/bootloader_upload/init.mem
cp "build/${program}/out.hex"       build/test/sv/bootloader_upload/payload.hex
make --no-print-directory test/sv/bootloader_upload
