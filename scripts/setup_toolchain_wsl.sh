#!/usr/bin/env bash
# Sets up the HaDes-V toolchain inside WSL Ubuntu 24.04 (run as root).
#  - Verilator v5.006 (same version that built the golden-reference .so files),
#    installed to /opt/verilator-5.006 so the distro's own verilator stays untouched.
#  - Ubuntu's riscv64-unknown-elf GCC + picolibc headers, wrapped as
#    /opt/riscv32i/bin/riscv32-unknown-elf-* (the paths the HaDes-V Makefile expects).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "=== [1/4] apt packages"
apt-get update -qq
apt-get install -y -qq git autoconf flex bison libfl-dev help2man make perl python3 \
    gcc-11 g++-11 ccache \
    gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf picolibc-riscv64-unknown-elf >/dev/null
echo "apt done"

echo "=== [2/4] Verilator v5.006"
if [ ! -x /opt/verilator-5.006/bin/verilator ]; then
    mkdir -p /opt/src
    cd /opt/src
    rm -rf verilator
    git clone -q --depth 1 --branch v5.006 https://github.com/verilator/verilator
    cd verilator
    autoconf
    CC=gcc-11 CXX=g++-11 ./configure --prefix=/opt/verilator-5.006 >/dev/null
    make -j20 >/opt/src/verilator_build.log 2>&1 || { tail -40 /opt/src/verilator_build.log; exit 1; }
    make install >/dev/null
fi
/opt/verilator-5.006/bin/verilator --version

echo "=== [3/4] riscv32i wrappers"
mkdir -p /opt/riscv32i/bin
PICO_INC=$(dirname "$(find /usr/lib/picolibc -path '*riscv64-unknown-elf/include/string.h' | head -1)")
echo "picolibc include: ${PICO_INC}"
cat > /opt/riscv32i/bin/riscv32-unknown-elf-gcc <<EOF
#!/bin/sh
# Wrapper: Ubuntu riscv64 GCC targeting plain RV32I (+Zicsr/Zifencei so CSR and fence.i assemble).
exec riscv64-unknown-elf-gcc -march=rv32i_zicsr_zifencei -mabi=ilp32 -isystem ${PICO_INC} "\$@"
EOF
for t in objcopy objdump as ld nm readelf size; do
    printf '#!/bin/sh\nexec riscv64-unknown-elf-%s "$@"\n' "$t" > /opt/riscv32i/bin/riscv32-unknown-elf-$t
done
chmod +x /opt/riscv32i/bin/*
/opt/riscv32i/bin/riscv32-unknown-elf-gcc --version | head -1
echo "multilibs:"; riscv64-unknown-elf-gcc -print-multi-lib | head -20
echo "libgcc for rv32i/ilp32: $(/opt/riscv32i/bin/riscv32-unknown-elf-gcc -print-libgcc-file-name)"

echo "=== [4/4] done"
