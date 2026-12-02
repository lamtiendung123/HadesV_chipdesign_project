#!/usr/bin/env bash
# ---------------------------------------------------------------------
# File: run_diff_cpu.sh
#
# Runs a program on the student CPU and on the golden ref_cpu side by side
# (test/sv/diff_cpu.sv) and reports the first cycle in which their buses differ.
#
# Usage (from the repository root, inside Linux/WSL):
#   test/run_diff_cpu.sh test/asm/ops
#   test/run_diff_cpu.sh test/c/firmware_selftest
# ---------------------------------------------------------------------
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "usage: $0 test/<asm|c>/<name>" >&2
    exit 2
fi

program="${1%.s}"
program="${program%.c}"
export VERILATOR="${VERILATOR:-verilator}"

make --no-print-directory "build/${program}/init.mem"
mkdir -p build/test/sv/diff_cpu
cp "build/${program}/init.mem" build/test/sv/diff_cpu/init.mem
make --no-print-directory test/sv/diff_cpu
