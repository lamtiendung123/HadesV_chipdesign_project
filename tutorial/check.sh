#!/usr/bin/env bash
# ---------------------------------------------------------------------
# File: check.sh
#
# Runs the tests that belong to one tutorial exercise and prints PASS/FAIL per test.
#   tutorial/check.sh 2        # Exercise 2: fetch stage
#   tutorial/check.sh all      # everything (= test/run_all.sh)
# Logs: build/logs/
# ---------------------------------------------------------------------
set -uo pipefail
export VERILATOR="${VERILATOR:-verilator}"
mkdir -p build/logs

programs="test/asm/ops test/asm/forwarding test/asm/trap"
failures=0

check() {   # check <name> <command...>
    local name="$1"; shift
    local log="build/logs/${name//\//_}.log"
    "$@" >"$log" 2>&1
    if grep -q "All tests passed" "$log"; then
        printf '  %-40s PASS\n' "$name"
    else
        printf '  %-40s FAIL   (log: %s)\n' "$name" "$log"
        failures=$((failures + 1))
    fi
}

sv()       { check "test/sv/$1" make --no-print-directory "test/sv/$1"; }
programs() { for p in $programs; do check "$p" make --no-print-directory "$p"; done; }
cosim()    { for p in $programs; do check "diff_cpu:$p" test/run_diff_cpu.sh "$p"; done; }

case "${1:-}" in
    1) programs; cosim ;;
    2) sv diff_fetch_stage; programs; cosim ;;
    3) sv test_example; sv diff_register_file; sv diff_decode_stage; programs; cosim ;;
    4) sv diff_instruction_decoder; programs; cosim ;;
    5) sv diff_execute_stage; sv probe_execute_jalr; programs; cosim ;;
    6) sv diff_memory_stage; programs; cosim ;;
    7) sv diff_writeback_stage; sv probe_writeback_counters; sv probe_writeback_csr
       programs; check "test/c/firmware_selftest" make --no-print-directory test/c/firmware_selftest; cosim ;;
    8) check "bootloader_upload" test/run_bootloader_upload.sh test/c/firmware_selftest
       echo "  synthesis: run 'make synthesis' (Linux) or see tutorial/README.md for Windows Vivado" ;;
    all) exec test/run_all.sh ;;
    *) echo "usage: $0 <1..8|all>"; exit 2 ;;
esac

echo
[ "$failures" = 0 ] && echo "Exercise ${1}: all checks passed" || echo "Exercise ${1}: $failures check(s) failed"
exit $(( failures > 0 ))
