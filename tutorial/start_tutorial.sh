#!/usr/bin/env bash
# ---------------------------------------------------------------------
# File: start_tutorial.sh
#
# Replaces the eight exercise files in rtl/ with the tutorial skeletons from
# tutorial/skeleton/rtl/. Every skeleton still instantiates the golden reference, so the
# whole CPU keeps working; you replace one module at a time (Exercise 1 .. 7).
#
# The reference solution is never lost: it is copied to tutorial/solution_snapshot/rtl/
# first (git-ignored). tutorial/restore_solution.sh copies it back, and you can compare
# your work with it at any time:
#   git diff --no-index tutorial/solution_snapshot/rtl/fetch_stage.sv rtl/fetch_stage.sv
#
# Recommended:  git switch -c my-attempt   before running this script.
# Usage (repository root, inside Linux/WSL):  tutorial/start_tutorial.sh
# ---------------------------------------------------------------------
set -euo pipefail

files="cpu fetch_stage decode_stage register_file instruction_decoder execute_stage memory_stage writeback_stage"

if grep -q "golden(" rtl/fetch_stage.sv; then
    echo "rtl/ already contains skeletons (or the template stubs): nothing to do."
    exit 0
fi

mkdir -p tutorial/solution_snapshot/rtl
for f in $files; do
    cp "rtl/$f.sv" "tutorial/solution_snapshot/rtl/$f.sv"
done
echo "saved the reference solution to tutorial/solution_snapshot/rtl/"

for f in $files; do
    cp "tutorial/skeleton/rtl/$f.sv" "rtl/$f.sv"
done
echo "rtl/ now holds the tutorial skeletons. Open tutorial/WORKBOOK.md and start with Exercise 1."
