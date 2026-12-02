#!/usr/bin/env bash
# ---------------------------------------------------------------------
# File: run_all.sh
#
# Runs the complete HaDes-V verification suite and prints a summary:
#   - assembly tests     test/asm/*.s           (self-checking programs)
#   - C firmware tests   test/c/firmware_*.c    (self-checking programs)
#   - SystemVerilog unit, differential and directed tests  test/sv/*.sv
#   - CPU co-simulation  test/sv/diff_cpu.sv against ref_cpu for every program above
#   - firmware upload    test/sv/bootloader_upload.sv (bootloader + Intel HEX over UART)
#
# Usage (from the repository root, inside Linux/WSL):
#   test/run_all.sh            # everything
#   test/run_all.sh quick      # skip the CPU co-simulations
# Logs: build/logs/<test>.log
# ---------------------------------------------------------------------
set -uo pipefail

export VERILATOR="${VERILATOR:-verilator}"
mode="${1:-full}"
mkdir -p build/logs

declare -a names results
failures=0

record() {   # record <name> <log file>
    local name="$1" log="$2" result
    if grep -q "All tests passed" "$log"; then
        result="PASS"
    else
        result="FAIL"
        failures=$((failures + 1))
    fi
    names+=("$name")
    results+=("$result")
    printf '%-40s %s\n' "$name" "$result"
}

run() {      # run <name> <command...>
    local name="$1"; shift
    local log="build/logs/${name//\//_}.log"
    "$@" >"$log" 2>&1
    record "$name" "$log"
}

programs=()
for f in test/asm/*.s;            do programs+=("${f%.s}"); done
for f in test/c/firmware_*.c;     do [ -e "$f" ] && programs+=("${f%.c}"); done

echo "== Programs on the student CPU"
for p in "${programs[@]}"; do
    run "$p" make --no-print-directory "$p"
done

echo "== SystemVerilog tests"
for f in test/sv/*.sv; do
    t="${f%.sv}"
    case "$t" in
        test/sv/diff_cpu|test/sv/bootloader_upload) continue ;;   # need prepared files, see below
    esac
    run "$t" make --no-print-directory "$t"
done

if [ "$mode" != "quick" ]; then
    echo "== CPU co-simulation against ref_cpu (cycle by cycle)"
    for p in "${programs[@]}"; do
        run "diff_cpu:${p}" test/run_diff_cpu.sh "$p"
    done

    echo "== Firmware upload through the bootloader (UART, Intel HEX)"
    run "bootloader_upload:test/c/firmware_selftest" test/run_bootloader_upload.sh test/c/firmware_selftest
fi

echo
echo "== Summary: $(( ${#names[@]} - failures )) of ${#names[@]} passed"
exit $(( failures > 0 ))
