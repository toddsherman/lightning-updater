"""Offline interoperability reference for 40MAX UpgradeTools_en.exe, build 1.9.0.4.
No Windows runtime, native code execution or network calls. See Tests/README.md.
"""
import sys, struct, hashlib
from pathlib import Path
import pefile
from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_CODE
from unicorn.x86_const import (UC_X86_REG_RAX as AX, UC_X86_REG_RCX as CX,
    UC_X86_REG_RDX as DX, UC_X86_REG_R8 as R8, UC_X86_REG_R9 as R9,
    UC_X86_REG_RIP as IP, UC_X86_REG_RSP as SP)

exe, image = [Path(p).read_bytes() for p in sys.argv[1:]]
assert hashlib.sha256(exe).hexdigest() == '91a220a232d4a75e23a087f25306a1c734034f1e1e7453cca6bcf92ea6fe1e3f'
assert hashlib.sha256(image).hexdigest() == '4653b2064553932b17d2fa3a60f549330aba67ed4e66aa3a3835abc9c3ec8d33'
m = Uc(UC_ARCH_X86, UC_MODE_64)
base = 0x140000000
data = 0x200000
stack = data + 0xf0000 - 8
local = base + 0x328670
m.mem_map(base, 0x350000)
m.mem_write(base, pefile.PE(data=exe).get_memory_mapped_image())
m.mem_map(data, 0x100000)
def put(addr, val, size=8):
    m.mem_write(addr, val.to_bytes(size, 'little'))
def get(addr, size=8):
    return int.from_bytes(m.mem_read(addr, size), 'little')

# One interface, one route, empty send queue, mimicking the Qt setup.
put(local, 0xf1, 1)
put(local + 0xf1, 1, 1)
put(local + 0xf0 + 0x4e1, 1, 1)
queue = local + 0xf0 + 0x4b0
put(queue, queue)
put(queue+8, queue)
# Substitute the parsed vendor header and QByteArray pointer on MainWindow.
put(data+8,data+0x100)
m.mem_write(data+0x100+0x68, image[:64])
put(data+0x100+0xb0, data+0x1000)
m.mem_write(data+0x1000, image[64:])
frames = []
def stub(m, address, size, user):
    offset=address-base
    sp, a, b, c, d = [m.reg_read(r) for r in [SP,CX,DX,R8,R9]]
    result = 0
    if offset==0x19f40:
        result=data+0x300
    elif offset==0xe800:  # deterministic stand-in for the random distribution
        result=0x12345678
    elif offset==0x1a1a0:
        m.mem_write(a,bytes(m.mem_read(b,c)))
        result=a
    elif offset==0x1a290:
        m.mem_write(a,bytes([b])*c)
        result=a
    elif offset==0x13820:
        result=data+0x40000
        m.mem_write(result,bytes(a))
    elif offset==0xd350:
        # Replace blocking wait with a successful synthetic response.
        m.mem_write(get(sp+0x28), bytes(m.mem_read(c,8))+bytes(4))
        put(get(sp+0x38),12,4)
        m.reg_write(IP,base+0x13370) # protocol_send with the original arguments
        return
    elif offset==0x14ac4:  # directly after append_crc32 in the send queue
        packet=m.reg_read(UC_X86_REG_R15)
        frames.append(bytes(m.mem_read(packet,get(packet+1,2))))
        return
    m.reg_write(AX,result)
    m.reg_write(IP,get(sp))
    m.reg_write(SP,sp+8)

from unicorn.x86_const import UC_X86_REG_R15
for off in [0x19f40,0x19f10,0x19e60,0x19e80,0x19e70,0xe800,0x121f0,
            0x1a1a0,0x1a290,0x13820,0xcc20,0xcc30,0xd350,0x14ac4]:
    m.hook_add(UC_HOOK_CODE,stub,begin=base+off,end=base+off)
def invoke(off, end=0x100):
    m.reg_write(SP,stack)
    put(stack,base+end)
    m.emu_start(base+off,base+end,count=10000000)
    assert m.reg_read(IP)==base+end
invoke(0xf06e, 0xf09d) # command config from the executable
invoke(0x4ba0) # GetVersion
m.reg_write(CX,data)
invoke(0x6e50,0x81a9) # upgrade worker
assert len(frames)==269
assert get(data+0x164,4)==100
for i in (0,1,2,3,267,268):
    frame=frames[i]
    print(i,len(frame),frame[:32].hex(),frame[-4:].hex())
print('All frames SHA-256',hashlib.sha256(b''.join(frames)).hexdigest())
