.section .kvinit,"ax"
.globl kv_start
kv_start: la sp,_estack
 la gp,__global_pointer$
 j cmain
