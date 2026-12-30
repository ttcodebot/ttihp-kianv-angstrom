# self-checking M/A/IO test: writes test.bin and expected.txt
import random,struct
R=random.Random(7); M=0xffffffff
def s(x): return x-(1<<32) if x>>31 else x
code=[];exp=[]
def e(w): code.append(w&M)
def I(op,f3,d,r,imm): return (imm&0xfff)<<20|r<<15|f3<<12|d<<7|op
def S(b,a,imm): imm&=0xfff; return (imm>>5)<<25|b<<20|a<<15|2<<12|(imm&31)<<7|0x23
def li(d,v):
    v&=M; lo=v&0xfff; lo=lo-4096 if lo>2047 else lo
    e(((v-lo)&0xfffff000)|d<<7|0x37); e(I(0x13,0,d,d,lo))
def out(r,v): # store register r to the result log pointed to by x31
    e(S(r,31,0)); e(I(0x13,0,31,31,4)); exp.append(v&M)
def md(f3,a,b):
    A,B=s(a),s(b)
    if f3==0: return a*b
    if f3==1: return (A*B)>>32
    if f3==2: return (A*b)>>32
    if f3==3: return (a*b)>>32
    if f3==4: return M if b==0 else (abs(A)//abs(B))*(1 if (A<0)==(B<0) else -1)
    if f3==5: return M if b==0 else a//b
    if f3==6: return a if b==0 else (abs(A)%abs(B))*(-1 if A<0 else 1)
    return a if b==0 else a%b
edge=[0,1,2,M,M-1,0x80000000,0x7fffffff,0x80000001,0xffff,0x10000,3,7]
def pick(): return R.choice(edge) if R.random()<.5 else R.getrandbits(R.choice((8,16,32,32)))
li(31,0x80400000); li(30,0x80200000)
n=0
for a in edge:
    for b in edge:
        for f in range(8):
            li(5,a);li(6,b);e(1<<25|6<<20|5<<15|f<<12|7<<7|0x33);out(7,md(f,a,b)); n+=1
for _ in range(1500):
    a,b,f=pick(),pick(),R.randrange(8); d,x,y=R.choice([(5,5,6),(6,5,6),(7,5,5),(5,5,5),(0,5,6),(7,5,6)])
    li(5,a);li(6,b); e(1<<25|y<<20|x<<15|f<<12|d<<7|0x33); v=md(f,a,b if y==6 else a); out(d,v if d else 0); n+=1
def amo(f,o,b):
    return {0:o+b,1:b,4:o^b,8:o|b,12:o&b,16:o if s(o)<s(b) else b,20:o if s(o)>s(b) else b,24:min(o,b),28:max(o,b)}[f]&M
def A(f,d,a,b): return f<<27|R.randrange(4)<<25|b<<20|a<<15|2<<12|d<<7|0x2f
for _ in range(1200):
    f=R.choice((0,1,4,8,12,16,20,24,28)); o,b=pick(),pick(); d=R.choice((7,6,0,7)); off=R.randrange(0,500)*4
    li(5,o);li(6,b);e(I(0x13,0,28,30,off));e(S(5,28,0));e(A(f,d,28,6)); out(d,o if d else 0); e(I(3,2,9,28,0)); out(9,amo(f,o,b)); n+=1
    if d==6: li(6,0)
for k in range(200): # lr/sc
    o,b=pick(),pick(); li(5,o);li(6,b);e(I(0x13,0,28,30,64));e(I(0x13,0,29,30,68)); e(S(5,28,0));e(S(5,29,0))
    mode=k%5
    if mode!=3: e(A(2,7,28,0)&~(31<<20)); out(7,o)
    if mode==1: e(A(3,0,29,6))                  # sc elsewhere fails and cancels
    if mode==4: e(A(3,8,28,6)); out(8,0)        # consumes the reservation
    ok= mode in(0,2)
    if mode==4: li(6,b^M)
    e(A(3,9,28,6)); out(9,0 if ok else 1); e(I(3,2,9,28,0)); out(9,b if mode in(0,2,4) else o); e(I(3,2,9,29,0)); out(9,o)
# AMO to 16 MiB flash addresses: plain loads from the upper half
for a in (0x20800000,0x20abcdec,0x20fffffc,0x20000010): li(5,a);e(I(3,2,7,5,0));out(7,(a*2654435761)&M)
# GPIO, SPI loop-back (tb ties miso to mosi), divider
li(5,0x10600000);li(6,0xa5);e(S(6,5,0));li(6,0x3c);e(S(6,5,4)); e(I(3,2,7,5,0));out(7,0xa5);e(I(3,2,7,5,4));out(7,0x3c);e(I(3,2,7,5,8));out(7,0x5e)
li(5,0x10600000);e(S(0,5,0));li(5,0x10500000);li(6,1);e(S(6,5,0)); li(6,3); e(S(6,5,16)); li(6,0xc7); e(S(6,5,4))
p=len(code); e(I(3,2,7,5,0)); e(0xfe03cee3|0) # poll: lw x7,0(x5); blt x7,x0,-4
e(I(3,2,7,5,4)); out(7,0xc7)
li(5,0x80600000); li(6,0x600d); e(S(6,5,0)); e(0x6f)
img=bytearray(b'\xff'*(1<<24)); img[0x720000:0x720000+4*len(code)]=struct.pack(f'<{len(code)}I',*code)
for a in (0x800000,0xabcdec,0xfffffc,0x10): img[a:a+4]=struct.pack('<I',((0x20000000+a)*2654435761)&M)
assert 4*len(code)<0x90000,len(code)
if 0x720000+4*len(code)>0x800000: print('overlaps 0x800000 by',4*len(code)-0xe0000)
open('test.bin','wb').write(img); open('expected.txt','w').write('\n'.join('%08x'%x for x in exp)); print(n,'ops',len(exp),'results',4*len(code),'bytes')
