#include <stdint.h>
#include <stddef.h>
#ifdef KV_SBI
static inline uint32_t kv_mtime(void){ uint32_t t; __asm__ volatile("rdtime %0":"=r"(t)); return t; }
#else
static inline uint32_t kv_mtime(void){ return *(volatile uint32_t*)0x0200bff8; }  // clk / 64 = 625 kHz at 40 MHz
#endif
static inline void mp_hal_set_interrupt_char(char c){ (void)c; }
