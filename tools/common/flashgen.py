"""Own implementation of the dongle app-IAP write stream (from the protocol as read in upstream's notes/flasher).
OFFLINE ONLY: builds report lists, never touches a device.
  python -I flashgen.py check <stock_payload> <vendor_template>      # must MATCH the captured vendor stream
  python -I flashgen.py diff  <stock_payload> <patched_payload>       # which reports differ between stock and patched
"""
import sys

def crc16(d):
    c = 0xFFFF
    for x in d:
        c ^= x
        for _ in range(8):
            c = (c >> 1) ^ 0xA001 if c & 1 else c >> 1
    return c & 0xFFFF

def rep(cmd):
    r = bytearray(64); r[0], r[1], r[2] = 0x81, 0x05, cmd; return r

def rep_data(cmd, data, crc=None, off=0, len10=True):
    r = rep(cmd)
    r[6:8] = len(data).to_bytes(2, 'little')
    r[8:10] = (crc16(data) if crc is None else crc).to_bytes(2, 'little')
    if len10: r[10:14] = len(data).to_bytes(4, 'little')
    r[14:18] = off.to_bytes(4, 'little')
    r[18:18 + len(data)] = data
    return bytes(r)

def sectors(lo, hi):
    return [(a, min(0x1000, hi - a)) for a in range(lo, hi, 0x1000)]

def session():
    a = rep(0x00); a[3], a[4] = 0x21, 0x01
    return [bytes(a), bytes(rep(0xC1))]

DONGLE = dict(s_start=1, s_end=1, version=0x67, write_len=0x7000)
CTRL = dict(s_start=4, s_end=2, version=0x6D, write_len=1 << 30)

def sequence(payload, t=DONGLE):  # t = DONGLE or CTRL
    total = len(payload); write = min(t['write_len'], total); seq = []
    for _ in range(t['s_start']): seq += session()
    for a, ln in sectors(0, write):
        seq.append(rep_data(0xC3, a.to_bytes(4, 'little') + ln.to_bytes(4, 'little') + b'\xcc' * 4, len10=False))
        r = rep(0x04); r[14:18] = a.to_bytes(4, 'little'); seq.append(bytes(r))
        for o in range(0, ln, 46):
            seq.append(rep_data(0x03, payload[a + o:a + o + min(46, ln - o)], off=a + o))
    for a, ln in sectors(write, total):
        seq.append(rep_data(0xC3, a.to_bytes(4, 'little') + ln.to_bytes(4, 'little') + b'\xcc' * 4, len10=False))
    for a, ln in sectors(0, total):
        seq.append(rep_data(0xC3, a.to_bytes(4, 'little') + ln.to_bytes(4, 'little') + b'\xcc' * 4, len10=False))
    seq.append(rep_data(0xC4, total.to_bytes(4, 'little') + t['version'].to_bytes(4, 'little')))
    seq.append(rep_data(0x07, b'\x00' * 8, crc=0))
    for _ in range(t['s_end']): seq += session()
    return seq

if __name__ == '__main__':
    PROFILE = CTRL if sys.argv[-1] == 'ctrl' else DONGLE
    sys.argv = [a for a in sys.argv if a != 'ctrl']
    mode = sys.argv[1]
    stock = open(sys.argv[2], 'rb').read()
    if mode == 'emit':   # python -I flashgen.py emit <payload> <out.txt>   one 64-byte report per line, hex
        open(sys.argv[3], 'w').write(chr(10).join(r.hex() for r in sequence(stock, PROFILE)) + chr(10))
        print('wrote', sys.argv[3], len(sequence(stock, PROFILE)), 'reports')
    elif mode == 'check':
        tmpl = [bytes.fromhex(x) for x in open(sys.argv[3]).read().split()]
        seq = sequence(stock, PROFILE)
        diffs = [i for i in range(min(len(seq), len(tmpl))) if seq[i] != tmpl[i]]
        print('generated', len(seq), 'vs vendor capture', len(tmpl), '->', 'MATCH' if not diffs and len(seq) == len(tmpl) else '%d diffs, first %s' % (len(diffs), diffs[:3]))
    else:
        new = open(sys.argv[3], 'rb').read()
        a, b = sequence(stock, PROFILE), sequence(new, PROFILE)
        assert len(a) == len(b)
        d = [i for i in range(len(a)) if a[i] != b[i]]
        cmds = {}
        for i in d: cmds[a[i][2]] = cmds.get(a[i][2], 0) + 1
        print('reports', len(a), 'differing', len(d), 'by command', {hex(k): v for k, v in cmds.items()})
        touched = sorted({int.from_bytes(b[i][14:18], 'little') for i in d if b[i][2] == 0x03})
        print('data reports differ at payload offsets:', [hex(x) for x in touched])
        print('sectors touched:', sorted({hex(x & ~0xFFF) for x in touched}))
