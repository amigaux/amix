#!/usr/bin/env python3
# crcfix.py -- test helper: damage a store member so that only its SHA-256
# can tell.  Inverts the byte at START+OFF of FILE and rewrites the four
# bytes after it so that the CRC-32 of FILE[START:START+LEN] (zlib's, the
# store's) is what it was; the size does not change.
#
#   crcfix.py FILE START LEN OFF
#
# Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
import sys
import zlib

path, start, n, off = sys.argv[1], int(sys.argv[2], 0), int(sys.argv[3], 0), int(sys.argv[4], 0)
d = bytearray(open(path, 'rb').read())
r = d[start:start + n]
if len(r) != n or off + 5 > n:
    sys.exit('crcfix: %s: no room at %d in %d bytes' % (path, off, n))
want = zlib.crc32(bytes(r))
r[off] ^= 0xff
fx = off + 1
base = zlib.crc32(bytes(r))
# the CRC-32 is affine in the data: the change each bit of the four bytes
# makes, then the bits whose changes sum (over GF(2)) to base ^ want
basis = {}
for j in range(32):
    r[fx + j // 8] ^= 1 << (j % 8)
    v, m = zlib.crc32(bytes(r)) ^ base, 1 << j
    r[fx + j // 8] ^= 1 << (j % 8)
    while v:
        h = v.bit_length() - 1
        if h not in basis:
            basis[h] = (v, m)
            break
        v, m = v ^ basis[h][0], m ^ basis[h][1]
t, x = base ^ want, 0
while t:
    h = t.bit_length() - 1
    if h not in basis:
        sys.exit('crcfix: no solution')
    t, x = t ^ basis[h][0], x ^ basis[h][1]
for j in range(32):
    if x >> j & 1:
        r[fx + j // 8] ^= 1 << (j % 8)
if zlib.crc32(bytes(r)) != want or r == d[start:start + n]:
    sys.exit('crcfix: failed')
d[start:start + n] = r
open(path, 'wb').write(d)
