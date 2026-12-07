# independent re-implementation of jgus-org's flash2c.py boot_flash() report building, for cross-checking boot_flash.ps1 -DumpReports
import sys, hashlib
def crc16(d):
    c=0xFFFF
    for x in d:
        c^=x
        for _ in range(8): c=(c>>1)^0xA001 if c&1 else c>>1
    return c&0xFFFF
def _boot(cmd, addr=0, param4=0, datalen=0, data=b"", crc=0):
    r=bytearray(64); r[0]=5; r[1:3]=cmd.to_bytes(2,'little'); r[5:7]=datalen.to_bytes(2,'little'); r[7:9]=crc.to_bytes(2,'little')
    r[9:13]=param4.to_bytes(4,'little'); r[13:17]=addr.to_bytes(4,'little'); r[17:17+len(data)]=data; return bytes(r)
bk=open(sys.argv[1],'rb').read(); addr=int(sys.argv[2],16); n=int(sys.argv[3],16)
src=bk[addr:addr+n]
reps=[_boot(4,addr=addr,param4=(n+0xFFF)&~0xFFF)]
for off in range(0,n,46):
    blk=src[off:off+46]
    if all(b==0xFF for b in blk): continue
    reps.append(_boot(3,addr=addr+off,param4=n,datalen=len(blk),data=blk,crc=crc16(blk)))
allb=b''.join(b'\x00'+r for r in reps)      # Windows prepends the report-id byte
print('reports: %d  sha256 over all 65-byte buffers: %s'%(len(reps),hashlib.sha256(allb).hexdigest()))
print('first (erase):  '+(b'\x00'+reps[0])[:25].hex()); print('second (write): '+(b'\x00'+reps[1])[:25].hex())
