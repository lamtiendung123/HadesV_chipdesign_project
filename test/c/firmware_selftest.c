/* ---------------------------------------------------------------------
 * File: firmware_selftest.c
 *
 * Firmware self-test for the HaDes-V MCU, compiled with the normal C flow:
 *   make test/c/firmware_selftest
 *
 * Every check reports to the test peripheral (0 = pass, 1 = fail); start.c halts the
 * simulation (2) when main returns. Like the assembly tests, the very first check fails on
 * purpose to prove that failures are seen, so a correct CPU ends with
 *   "All tests passed! (# Errors: 1 = initial test)".
 * The number of the running test group is shown on the LEDs.
 *
 * What it exercises (all at -O0, so lots of stack traffic):
 *   1. libgcc soft multiply/divide/modulo and 64-bit arithmetic   (shifts, branches, calls)
 *   2. byte/halfword/word loads and stores, sign/zero extension    (Memory Stage lanes)
 *   3. recursion, function pointers, switch jump tables            (JAL/JALR, stack)
 *   4. .data / .rodata / .bss globals, CRC-32 and insertion sort   (a "real" workload)
 *   5. CSRs: mscratch, mcycle/minstret counting, read-only zero CSRs
 *   6. synchronous traps: ecall, ebreak, illegal instruction, misaligned load/store,
 *      illegal CSR access                                          (mcause, mepc, mret)
 *   7. timer interrupt (mtime/mtimecmp) and external interrupt (test peripheral)
 *   8. peripherals: LED register read-back, 7-segment register
 * ---------------------------------------------------------------------
 */

#include <stdint.h>
#include "peripherals.h"

// The C flow links with -nostdlib: provide what GCC may call implicitly.
void *memcpy(void *dest, const void *src, uint32_t n) {
    uint8_t *d = (uint8_t *) dest;
    const uint8_t *s = (const uint8_t *) src;
    while (n--) *d++ = *s++;
    return dest;
}

void *memset(void *dest, int value, uint32_t n) {
    uint8_t *d = (uint8_t *) dest;
    while (n--) *d++ = (uint8_t) value;
    return dest;
}

// ------------------------------------------------------------------------------------------------
// |                                     Reporting helpers                                        |
// ------------------------------------------------------------------------------------------------

static void check(int condition) {
    *TEST_ADDRESS = condition ? 0 : 1;
}

static void group(uint16_t number) {
    *LEDS_ADDRESS = number;
}

static inline uint32_t read_mcycle(void)   { uint32_t v; asm volatile("csrr %0, mcycle"   : "=r"(v)); return v; }
static inline uint32_t read_minstret(void) { uint32_t v; asm volatile("csrr %0, minstret" : "=r"(v)); return v; }

// ------------------------------------------------------------------------------------------------
// |                                     Trap infrastructure                                      |
// ------------------------------------------------------------------------------------------------

volatile uint32_t last_mcause;
volatile uint32_t last_mepc;
volatile uint32_t trap_count;
volatile uint32_t timer_ticks;
volatile uint32_t external_irqs;

// One handler for everything (mtvec direct mode). Synchronous exceptions are skipped by
// advancing mepc by one instruction (no compressed instructions in RV32I).
__attribute__((interrupt("machine")))
void trap_handler(void) {
    uint32_t mcause, mepc;
    asm volatile("csrr %0, mcause" : "=r"(mcause));
    asm volatile("csrr %0, mepc"   : "=r"(mepc));
    last_mcause = mcause;
    last_mepc   = mepc;
    trap_count++;

    if (mcause == 0x80000007u) {            // machine timer interrupt
        timer_ticks++;
        *TIMER_MTIMECMPH_ADDRESS = 0xFFFFFFFFu;   // push the compare value away
        *TIMER_MTIMECMP_ADDRESS  = 0xFFFFFFFFu;
    }
    else if (mcause == 0x8000000Bu) {       // machine external interrupt (test peripheral)
        external_irqs++;
        *(TEST_ADDRESS + 1) = 0;            // disarm the interrupt counter
    }
    else {                                  // exception: skip the faulting instruction
        asm volatile("csrw mepc, %0" : : "r"(mepc + 4));
    }
}

// ------------------------------------------------------------------------------------------------
// |                                          Workloads                                           |
// ------------------------------------------------------------------------------------------------

static int fibonacci(int n) {
    return (n < 2) ? n : fibonacci(n - 1) + fibonacci(n - 2);
}

static int add(int a, int b) { return a + b; }
static int sub(int a, int b) { return a - b; }
static int mul(int a, int b) { return a * b; }

static int dispatch(int selector, int value) {
    switch (selector) {                     // dense switch -> jump table (JALR)
        case 0: return value + 11;
        case 1: return value ^ 0x5A;
        case 2: return value << 3;
        case 3: return value >> 1;
        case 4: return -value;
        case 5: return value * 7;
        default: return 0;
    }
}

static uint32_t crc32(const uint8_t *data, uint32_t length) {
    uint32_t crc = 0xFFFFFFFFu;
    for (uint32_t i = 0; i < length; i++) {
        crc ^= data[i];
        for (int bit = 0; bit < 8; bit++) {
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
        }
    }
    return ~crc;
}

static void insertion_sort(int32_t *values, int count) {
    for (int i = 1; i < count; i++) {
        int32_t key = values[i];
        int j = i - 1;
        while (j >= 0 && values[j] > key) {
            values[j + 1] = values[j];
            j--;
        }
        values[j + 1] = key;
    }
}

static const char message[] = "123456789";                    // .rodata
int32_t unsorted[8] = { 42, -7, 1000, 0, -32768, 7, 99, -1 }; // .data
uint32_t scratch_bss[4];                                       // .bss

// ------------------------------------------------------------------------------------------------
// |                                            main                                              |
// ------------------------------------------------------------------------------------------------

int main(void) {
    // 0: prove that a failing check is reported
    group(0);
    check(0);

    // 1: arithmetic through libgcc (no M extension)
    group(1);
    volatile int32_t a = -123456, b = 789;
    volatile uint32_t ua = 4000000000u, ub = 65537u;
    check(a * b == -97406784);
    check(a / b == -156);
    check(a % b == -372);
    check(ua / ub == 61034u);
    check(ua % ub == 4000000000u - 61034u * 65537u);
    volatile uint64_t big = 0x123456789ull;            // 4886718345
    volatile uint64_t product = big * 1000u;            // __muldi3
    check(product / 1000u == big);                      // __udivdi3
    check((uint32_t) (product >> 32) == 1137u);         // 4886718345000 / 2^32 = 1137.78
    check((int32_t) 0x80000000 >> 31 == -1);
    check(0x80000000u >> 31 == 1u);

    // 2: memory lanes, sign and zero extension
    group(2);
    volatile uint32_t word = 0;
    volatile uint8_t  *bytes = (volatile uint8_t *) &word;
    volatile uint16_t *halves = (volatile uint16_t *) &word;
    bytes[0] = 0x11; bytes[1] = 0x22; bytes[2] = 0x83; bytes[3] = 0xF4;
    check(word == 0xF4832211u);
    check(halves[0] == 0x2211u && halves[1] == 0xF483u);
    check(((volatile int8_t *) bytes)[2] == -125);
    check(((volatile int16_t *) halves)[1] == (int16_t) 0xF483);
    halves[1] = 0x1234;
    check(word == 0x12342211u);

    // 3: control flow
    group(3);
    check(fibonacci(15) == 610);
    int (*operations[3])(int, int) = { add, sub, mul };
    check(operations[0](20, 22) == 42 && operations[1](20, 22) == -2 && operations[2](-6, 7) == -42);
    int dispatched = 0;
    for (int s = 0; s < 7; s++) dispatched += dispatch(s, 100);
    check(dispatched == 111 + (100 ^ 0x5A) + 800 + 50 - 100 + 700 + 0);

    // 4: data sections and a real workload
    group(4);
    check(crc32((const uint8_t *) message, 9) == 0xCBF43926u);
    insertion_sort(unsorted, 8);
    int sorted = 1;
    for (int i = 1; i < 8; i++) sorted &= (unsorted[i - 1] <= unsorted[i]);
    check(sorted && unsorted[0] == -32768 && unsorted[7] == 1000);
    for (int i = 0; i < 4; i++) scratch_bss[i] = 0xA5A5A5A5u ^ (uint32_t) i;
    check(scratch_bss[3] == 0xA5A5A5A6u);

    // 5: CSRs
    group(5);
    uint32_t scratch;
    asm volatile("csrw mscratch, %0" : : "r"(0xCAFEBABEu));
    asm volatile("csrr %0, mscratch" : "=r"(scratch));
    check(scratch == 0xCAFEBABEu);
    uint32_t cycle0 = read_mcycle(), instret0 = read_minstret();
    for (volatile int i = 0; i < 10; i++);
    uint32_t cycle1 = read_mcycle(), instret1 = read_minstret();
    check(cycle1 - cycle0 > instret1 - instret0);  // stalls exist, so cycles > instructions
    check(instret1 - instret0 > 50);
    uint32_t misa, mvendorid;
    asm volatile("csrr %0, misa" : "=r"(misa));
    asm volatile("csrr %0, mvendorid" : "=r"(mvendorid));
    check(misa == 0 && mvendorid == 0);

    // 6: synchronous traps
    group(6);
    asm volatile("csrw mtvec, %0" : : "r"(trap_handler));
    trap_count = 0;
    asm volatile("ecall");
    check(last_mcause == 11 && trap_count == 1);
    asm volatile("ebreak");
    check(last_mcause == 3 && trap_count == 2);
    asm volatile(".word 0x00000000");                     // illegal instruction
    check(last_mcause == 2 && trap_count == 3);
    asm volatile("csrw mvendorid, zero");                 // write to a read-only CSR
    check(last_mcause == 2 && trap_count == 4);
    volatile uint32_t misaligned_target = 0;
    volatile uint32_t *misaligned = (volatile uint32_t *) ((uint32_t) &misaligned_target + 2);
    (void) *misaligned;                                   // load address misaligned
    check(last_mcause == 4 && trap_count == 5);
    *misaligned = 1;                                      // store address misaligned
    check(last_mcause == 6 && trap_count == 6 && misaligned_target == 0);
    (void) *(volatile uint32_t *) 0x4;                    // load access fault
    check(last_mcause == 5 && trap_count == 7);

    // 7: interrupts
    group(7);
    timer_ticks = 0;
    external_irqs = 0;
    *TIMER_MTIMECMPH_ADDRESS = 0xFFFFFFFFu;
    *TIMER_MTIMECMP_ADDRESS  = *TIMER_MTIME_ADDRESS + 200;
    *TIMER_MTIMECMPH_ADDRESS = *TIMER_MTIMEH_ADDRESS;
    asm volatile("csrs mie, %0" : : "r"((1u << 7) | (1u << 11)));
    asm volatile("csrs mstatus, %0" : : "r"(1u << 3));
    for (volatile int i = 0; i < 400 && timer_ticks == 0; i++);
    check(timer_ticks == 1 && last_mcause == 0x80000007u);
    *(TEST_ADDRESS + 1) = 20;                             // external interrupt in 20 cycles
    for (volatile int i = 0; i < 100 && external_irqs == 0; i++);
    check(external_irqs == 1 && last_mcause == 0x8000000Bu);
    asm volatile("csrc mstatus, %0" : : "r"(1u << 3));
    uint32_t mstatus;
    asm volatile("csrr %0, mstatus" : "=r"(mstatus));
    check(mstatus == (1u << 7));                          // MPIE set by the last mret, MIE clear

    // 8: peripherals
    group(8);
    *LEDS_ADDRESS = 0xBEEF;
    check(*LEDS_ADDRESS == 0xBEEF);
    *SEGMENTS_ADDRESS = 0x3F063F06u;
    group(9);

    return 0;
}
