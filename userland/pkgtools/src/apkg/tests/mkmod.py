#!/usr/bin/env python3
# mkmod.py - write a stand-in module object: an ELF32 big-endian ET_REL
# EM_68K file whose only content is a .moddata section (type 13, C3-1 §3:
# a zero word 0, "MD2\0", then the key=value strings and an empty one),
# enough for apkg's reading of depend= (kspace.c, gate 3).
#
# Copyright (c) 2026 Jussi Alanärä.  MIT license - see ../LICENSE.
#
# usage: mkmod.py <out> key=value...     (name=, depend=, ...)
import struct, sys

out = sys.argv[1]
md = b"\0\0\0\0MD2\0" + b"".join(a.encode() + b"\0" for a in sys.argv[2:]) + b"\0"
md += b"\0" * ((4 - len(md) % 4) % 4)
strtab = b"\0.moddata\0.shstrtab\0"
ehsize, shentsize = 52, 40
md_off = ehsize
str_off = md_off + len(md)
sh_off = str_off + len(strtab) + ((4 - len(strtab) % 4) % 4)
eh = b"\x7fELF\x01\x02\x01" + b"\0" * 9 + struct.pack(
    ">HHIIIIIHHHHHH", 1, 4, 1, 0, 0, sh_off, 0, ehsize, 0, 0, shentsize, 3, 2)
def sh(name, typ, off, size):
    return struct.pack(">IIIIIIIIII", name, typ, 0, 0, off, size, 0, 0, 1, 0)
body = eh + md + strtab + b"\0" * (sh_off - str_off - len(strtab))
body += sh(0, 0, 0, 0) + sh(1, 13, md_off, len(md)) + sh(10, 3, str_off, len(strtab))
open(out, "wb").write(body)
