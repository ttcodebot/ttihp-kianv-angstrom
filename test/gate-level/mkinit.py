import re,sys
t=open(sys.argv[1]).read(); q=[]; ram=re.findall(r'\n\s*(RM_\w+)\s+(\S+)\s+\(',t)
for m in re.finditer(r'sg13cmos5l_dfrbp\w*\s+(\S+)\s+\((.*?)\);',t,re.S):
    c=re.search(r'\.Q\s*\((.*?)\)\s*(?=,|$)',m[2],re.S)
    if c: q.append(m[1])
f=open(sys.argv[2],'w'); f.write('module init; integer s,i,r; initial begin if(!$value$plusargs("SEED=%d",s)) s=1; #0.5;\n')
for n in q: f.write(f' r=$random(s); $deposit(tb.t.{n} .Q, r[7]);\n')
for m,n in ram:
    d=re.search(r"1P_(\d+)x",m)[1]; M=".i_SRAM_1P_behavioral_bm_bist"
    f.write(" for(i=0;i<%s;i=i+1) tb.t.%s %s.memory[i]=$random(s);\n tb.t.%s %s.dr_r=$random(s);\n"%(d,n,M,n,M))
f.write('end endmodule\n'); print(len(q),'flops',len(ram),'SRAMs')
