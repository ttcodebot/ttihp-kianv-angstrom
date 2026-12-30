#include <string.h>
#include "py/builtin.h"
#include "py/compile.h"
#include "py/runtime.h"
#include "py/repl.h"
#include "py/gc.h"
#include "py/mperrno.h"
#include "py/mphal.h"
#include "py/stackctrl.h"
#include "shared/runtime/pyexec.h"
#include "shared/runtime/gchelper.h"
#define UART ((volatile uint32_t*)0x10000000)
extern char _sbss,_ebss,_sdata,_edata,_sidata,_estack;
#ifdef KV_SBI
static char *heap=(char*)0x80200000;
#else
static char *heap=(char*)0x80100000;
#endif
#define HEAP (12u<<20)
#ifdef KV_SBI
static long sbi(long f,long x){ register long a0 __asm__("a0")=x; register long a7 __asm__("a7")=f; __asm__ volatile("ecall":"+r"(a0):"r"(a7):"a1","memory"); return a0; }
int mp_hal_stdin_rx_chr(void){ long c; while((c=sbi(2,0))<0); return c&0xff; }
mp_uint_t mp_hal_stdout_tx_strn(const char*s,size_t n){ for(size_t i=0;i<n;i++) sbi(1,(uint8_t)s[i]); return n; }
#else
int mp_hal_stdin_rx_chr(void){ while(!(UART[5]&1)); return UART[0]&0xff; }
mp_uint_t mp_hal_stdout_tx_strn(const char*s,size_t n){ for(size_t i=0;i<n;i++){ while(!(UART[5]&0x20)); UART[0]=(uint8_t)s[i]; } return n; }
#endif
mp_uint_t mp_hal_ticks_ms(void){ return (mp_uint_t)((uint64_t)kv_mtime()*8/5000); }
mp_uint_t mp_hal_ticks_us(void){ return (mp_uint_t)((uint64_t)kv_mtime()*8/5); }
mp_uint_t mp_hal_ticks_cpu(void){ return kv_mtime()*64; }
void mp_hal_delay_us(mp_uint_t u){ uint32_t s=kv_mtime(),t=u*5/8; while(kv_mtime()-s<t); }
void mp_hal_delay_ms(mp_uint_t m){ while(m--) mp_hal_delay_us(1000); }
void gc_collect(void){ gc_collect_start(); gc_helper_collect_regs_and_stack(); gc_collect_end(); }
void nlr_jump_fail(void*v){ (void)v; mp_hal_stdout_tx_strn("nlr fail\n",9); for(;;); }
mp_lexer_t *mp_lexer_new_from_file(qstr f){ (void)f; mp_raise_OSError(MP_ENOENT); }
mp_import_stat_t mp_import_stat(const char*p){ (void)p; return MP_IMPORT_STAT_NO_EXIST; }
extern const char script[];
static void run(const char*src){ nlr_buf_t nlr; if(nlr_push(&nlr)==0){ mp_lexer_t*l=mp_lexer_new_from_str_len(MP_QSTR__lt_stdin_gt_,src,strlen(src),0); qstr n=l->source_name; mp_parse_tree_t t=mp_parse(l,MP_PARSE_FILE_INPUT); mp_call_function_0(mp_compile(&t,n,false)); nlr_pop(); } else mp_obj_print_exception(&mp_plat_print,(mp_obj_t)nlr.ret_val); }
void cmain(void){ for(char*d=&_sdata,*s=&_sidata;d<&_edata;) *d++=*s++; for(char*b=&_sbss;b<&_ebss;) *b++=0;
 mp_cstack_init_with_top(&_estack,60000); gc_init(heap,heap+HEAP); mp_init(); run(script); pyexec_friendly_repl(); for(;;); }
static mp_obj_t kv_open(size_t n,const mp_obj_t*a,mp_map_t*k){ (void)n;(void)a;(void)k; mp_raise_OSError(MP_ENOENT); }
MP_DEFINE_CONST_FUN_OBJ_KW(mp_builtin_open_obj, 1, kv_open);
int main(void){return 0;}
