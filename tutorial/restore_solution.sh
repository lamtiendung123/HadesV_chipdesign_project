#!/usr/bin/env bash
# ---------------------------------------------------------------------
# File: restore_solution.sh
#
# Puts the reference solution back into rtl/ (all eight exercise files, or the ones named).
#   tutorial/restore_solution.sh                  # everything
#   tutorial/restore_solution.sh fetch_stage      # one module, e.g. to unblock yourself
#
# Source: tutorial/solution_snapshot/rtl/ (written by start_tutorial.sh). Without a snapshot
# the files are taken from the git branch or commit in SOLUTION_REF, e.g.
#   SOLUTION_REF=hades-v-implementation tutorial/restore_solution.sh
# ---------------------------------------------------------------------
set -euo pipefail

files="${*:-cpu fetch_stage decode_stage register_file instruction_decoder execute_stage memory_stage writeback_stage}"

for f in $files; do
    if [ -f "tutorial/solution_snapshot/rtl/$f.sv" ]; then
        cp "tutorial/solution_snapshot/rtl/$f.sv" "rtl/$f.sv"
        echo "restored rtl/$f.sv from tutorial/solution_snapshot"
    elif [ -n "${SOLUTION_REF:-}" ]; then
        git show "$SOLUTION_REF:rtl/$f.sv" > "rtl/$f.sv"
        echo "restored rtl/$f.sv from $SOLUTION_REF"
    else
        echo "no snapshot for $f.sv: run with SOLUTION_REF=<branch or commit with the solution>" >&2
        exit 1
    fi
done
