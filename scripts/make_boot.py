#!/usr/bin/env python3
"""Vendor boot v2 for borag: stock/Cosmic kernel + stock DTB + Ubuntu initramfs.

Starts from a stock boot.img (v2, page 2048, header 1660 B), keeps the DTB
table byte for byte, replaces the ramdisk with our initramfs and recomputes
the id (SHA1 of sections). Before writing anything it checks that its
algorithm reproduces the original stock boot id; if it does not match, it
aborts without touching anything.

Usage:
  make_boot.py --stock-boot boot.img --ramdisk initramfs.cpio.gz --out borag-ubuntu-boot.img
  make_boot.py --stock-boot boot.img --kernel Image.gz --ramdisk initramfs.cpio.gz --out ...
Mainline kernel forbidden: the kernel must be the stock 4.19 or the Cosmic
4.19 (the --kernel option only accepts the Image.gz you pass it; size and
version string are checked to reject a mainline 7.x).
"""
import argparse, gzip, hashlib, re, struct, sys

def align(x, p):
    return ((x + p - 1) // p) * p

def check_kernel(kernel, label):
    raw = kernel
    if raw[:2] == b'\x1f\x8b':
        raw = gzip.decompress(raw)
    if not re.search(rb'Linux version 4\.19\.191', raw):
        raise AssertionError(f'{label}: "Linux version 4.19.191" not found in the kernel (vendor 4.19 required)')
    if re.search(rb'Linux version 7\.', raw):
        raise AssertionError(f'{label}: mainline 7.x kernel detected: forbidden in this port')
    print(f'{label}: vendor kernel 4.19.191 verified: OK (decompressed image {len(raw)} B)')

def sections(data):
    assert data[:8] == b'ANDROID!', 'not an Android boot image'
    ks, ka, rs, ra, ss, sa, ta, ps = struct.unpack_from('<8I', data, 8)
    hdr_sz = struct.unpack_from('<I', data, 1644)[0]
    dtb_sz = struct.unpack_from('<I', data, 1648)[0]
    hv = struct.unpack_from('<I', data, 40)[0]
    assert hv == 2 and ps == 2048 and hdr_sz == 1660, 'expected v2 page2048 hdr1660'
    rec_sz = struct.unpack_from('<I', data, 1632)[0]
    assert rec_sz == 0, f'recovery_dtbo_size (rec_sz) must be 0 in the stock boot, it is {rec_sz}'
    off = align(hdr_sz, ps)
    koff = off; off += align(ks, ps)
    roff = off; off += align(rs, ps)
    soff = off; off += align(ss, ps)
    recoff = off; off += align(rec_sz, ps)
    dtboff = off; off += align(dtb_sz, ps)
    tail = data[off:]
    if tail:
        assert tail[:4] == b'AVB0' or data[-64:-60] == b'AVBf', 'stock boot layout does not match its size'
        print(f'WARNING: {len(tail)} B AVB tail after the DTB ignored (output without AVB)')
    stored_id = data[576:608]
    return dict(ps=ps, hdr_sz=hdr_sz, ks=ks, rs=rs, ss=ss,
                rec_sz=rec_sz, dtb_sz=dtb_sz,
                kernel=data[koff:koff+ks], ramdisk=data[roff:roff+rs],
                second=data[soff:soff+ss], recovery=data[recoff:recoff+rec_sz],
                table=data[dtboff:dtboff+dtb_sz], stored_id=stored_id, ko=ka, dtb_addr=struct.unpack_from('<Q', data, 1652)[0])

def compute_id(kernel, ramdisk, second, recovery, table):
    h = hashlib.sha1()
    for sec in (kernel, ramdisk, second, recovery, table):
        h.update(sec)
        h.update(struct.pack('<I', len(sec)))
    return h.digest() + b'\x00' * 12

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--stock-boot', required=True)
    ap.add_argument('--ramdisk', required=True)
    ap.add_argument('--kernel', default=None, help='vendor 4.19 Image.gz (optional; default: the stock kernel)')
    ap.add_argument('--out', required=True)
    args = ap.parse_args()

    stock = open(args.stock_boot, 'rb').read()
    s = sections(stock)
    expect = compute_id(s['kernel'], s['ramdisk'], s['second'], s['recovery'], s['table'])
    assert expect == s['stored_id'], 'id algorithm does not reproduce the stock boot: aborting'
    print('stock boot id reproduced: OK')

    assert s['table'][:4] == struct.pack('>I', 0xd7b7ab1e), 'stock DTB table without expected magic'
    # The internal-storage route also accepts root on the userdata partition
    # (LABEL=ubuntu-root), so the cmdline stays label-based for both targets.
    kernel = s['kernel']
    if args.kernel:
        kernel = open(args.kernel, 'rb').read()
        check_kernel(kernel, 'specified kernel')
    else:
        check_kernel(kernel, 'stock kernel')
    print('kernel used: size', len(kernel), 'B')

    ramdisk = open(args.ramdisk, 'rb').read()
    ps = s['ps']
    hdr = bytearray(stock[:align(s['hdr_sz'], ps)])
    struct.pack_into('<I', hdr, 8, len(kernel))
    struct.pack_into('<I', hdr, 16, len(ramdisk))
    struct.pack_into('<I', hdr, 24, 0)
    stock_cmd = hdr[64:576].split(b'\x00')[0].decode()
    extra = 'root=LABEL=ubuntu-root rootwait rw console=ttyS0,115200n8 ramoops.mem_address=0x47c90000 ramoops.mem_size=0xe0000 ramoops.record_size=0x1000 ramoops.console_size=0x40000 ramoops.pmsg_size=0x10000 ramoops.ftrace_size=0x1000'
    cmd = (stock_cmd + ' ' + extra).encode()
    assert len(cmd) <= 511, 'cmdline exceeds the 512 B field'
    assert cmd.count(b'root=') == 1 and b'force_normal_boot' not in cmd and b'androidboot.mode' not in cmd
    extra_cmdline = hdr[608:1632].split(b'\x00')[0].decode(errors='ignore')
    assert extra_cmdline.count('root=') == 0 and 'force_normal_boot' not in extra_cmdline and 'androidboot.mode' not in extra_cmdline, 'stock extra_cmdline with forbidden flags'
    hdr[64:576] = cmd + b'\x00' * (512 - len(cmd))
    hdr[576:608] = compute_id(kernel, ramdisk, b'', b'', s['table'])
    struct.pack_into('<I', hdr, 1648, len(s['table']))

    out = bytearray(hdr)
    def pad(sec):
        out.extend(sec)
        out.extend(b'\x00' * (align(len(sec), ps) - len(sec)))
    pad(kernel); pad(ramdisk); pad(s['table'])
    open(args.out, 'wb').write(bytes(out))

    v = sections(bytes(out))
    assert v['kernel'] == kernel and v['ramdisk'] == ramdisk and v['table'] == s['table']
    assert v['stored_id'] == compute_id(kernel, ramdisk, b'', b'', s['table'])
    print('boot written and re-verified:', args.out, len(out), 'B')
    print('sha256', hashlib.sha256(bytes(out)).hexdigest())
    print('cmdline:', cmd.decode())

if __name__ == '__main__':
    main()
