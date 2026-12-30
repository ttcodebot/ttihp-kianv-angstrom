d=open('gl/test.bin','rb').read()
with open('gl/img.hex','w') as f:
    i=0
    while i<len(d):
        if d[i:i+16]!=b'\xff'*16: f.write('@%x\n'%i+' '.join('%02x'%b for b in d[i:i+16])+'\n')
        i+=16
