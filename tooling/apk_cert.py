import struct, hashlib, sys

def u32(b,o): return struct.unpack_from('<I', b, o)[0], o+4
def u64(b,o): return struct.unpack_from('<Q', b, o)[0], o+8

def lp(b, o):
    n, o = u32(b, o)
    return b[o:o+n], o+n

def certs_from(apk):
    d = open(apk,'rb').read()
    magic = b'APK Sig Block 42'
    pos = d.rfind(magic)
    if pos < 0: return None
    size2 = struct.unpack_from('<Q', d, pos-8)[0]
    start = (pos+16) - (size2 + 8)
    o = start + 8
    out = {}
    while o < pos - 8:
        ln, o = u64(d, o)
        pid, o = u32(d, o)
        val = d[o:o+ln-4]
        o += ln-4
        if pid in (0x7109871a, 0xf05368c0):
            out[pid] = val
    return out

def first_cert(val):
    signers, _ = lp(val, 0)
    signer, _ = lp(signers, 0)
    signed_data, _ = lp(signer, 0)
    # signed_data: digests, certificates, attributes
    _, o = lp(signed_data, 0)          # digests
    certs, o = lp(signed_data, o)      # certificates sequence
    cert, _ = lp(certs, 0)
    return cert

for apk in sys.argv[1:]:
    blocks = certs_from(apk)
    print('==', apk)
    for pid, val in blocks.items():
        c = first_cert(val)
        h = hashlib.sha256(c).hexdigest().upper()
        fp = ':'.join(h[i:i+2] for i in range(0, len(h), 2))
        print(('v2' if pid==0x7109871a else 'v3'), 'cert sha256:', fp)
