#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <pthread.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
typedef volatile unsigned vu;
static int fails; static char t[120];
static void ck(const char*n,unsigned g,unsigned e){ if(g!=e)fails++; write(1,t,snprintf(t,120,"%s %s got %08x want %08x\n",g==e?"ok":"FAIL",n,g,e)); }
int main(void){
 write(1,"@A init\n",8);
 int fd=open("/dev/mem",O_RDWR|O_SYNC); if(fd<0){ perror("devmem"); }
 vu*g=mmap(0,4096,3,MAP_SHARED,fd,0x10600000),*s=mmap(0,4096,3,MAP_SHARED,fd,0x10500000);
 vu*f=mmap(0,4096,PROT_READ,MAP_SHARED,fd,0x20abc000);
 if(g==MAP_FAILED||s==MAP_FAILED||f==MAP_FAILED){ perror("mmap"); for(;;)pause(); }
 g[1]=0x41; g[0]=0x60; ck("gpio enable",g[0],0x60); ck("gpio out",g[1],0x41); ck("gpio in",g[2]&0xfb,0x5a);
 s[0]=1; s[4]=4; unsigned r=0; for(int i=0;i<4;i++){ s[1]=0x91+i*0x22; while(s[0]>>31); r=r<<8|s[1]; } s[0]=0; ck("spi loop",r,0x91b3d5f7);
 ck("flash +0xabcdec",f[0xdec/4],0x5a7e11ed);
 int a=5; ck("amoadd",__atomic_fetch_add(&a,7,5),5); ck("sum",a,12); int e=12; ck("cas",__atomic_compare_exchange_n(&a,&e,99,0,5,5),1); ck("cas val",a,99);
 { volatile int x=-1234567,y=89; ck("div",x/y,(unsigned)-13871); ck("rem",x%y,(unsigned)-48); ck("mul",x*y,(unsigned)-109876463); }
 write(1,t,snprintf(t,120,"fails %d\n@Z done\n",fails)); for(;;)pause(); }
