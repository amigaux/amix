# smoke.py -- Python 3.11 acceptance, run on the box by smoke.sh.  Prints one
# "RES ok|FAIL <what>" line per check.
import sys
fails = 0
def check(what, cond):
    global fails
    print("RES %s %s" % ("ok  " if cond else "FAIL", what))
    if not cond:
        fails += 1

check("version %s" % sys.version.split()[0], sys.version_info[:3] == (3, 11, 18))
check("big integers: 2**200 mod 1000003", 2 ** 200 % 1000003 == pow(2, 200, 1000003))
check("float: 0.1 + 0.2 repr", repr(0.1 + 0.2) == "0.30000000000000004")
import json
check("json round trip", json.loads(json.dumps({"a": [1, 2.5, "x"]})) == {"a": [1, 2.5, "x"]})
import zlib
data = bytes(range(256)) * 400
check("zlib round trip of %d bytes" % len(data), zlib.decompress(zlib.compress(data, 9)) == data)
import hashlib
check("sha256 of b'abc'", hashlib.sha256(b"abc").hexdigest() ==
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
import datetime
check("datetime arithmetic", datetime.date(2026, 10, 31) - datetime.date(2026, 1, 1) == datetime.timedelta(days=303))
import threading, queue
q = queue.Queue()
def worker(n):
    q.put(sum(range(n)))
ts = [threading.Thread(target=worker, args=(10000 * (i + 1),)) for i in range(4)]
for t in ts:
    t.start()
for t in ts:
    t.join()
got = sorted(q.get() for _ in range(4))
check("four threads through pth", got == sorted(sum(range(10000 * (i + 1))) for i in range(4)))
import os, tempfile
d = tempfile.mkdtemp(dir=".")
with open(os.path.join(d, "f"), "w") as f:
    f.write("hello\n")
check("file I/O and listdir", os.listdir(d) == ["f"] and open(os.path.join(d, "f")).read() == "hello\n")
import re
# a search for a prefix of two or more literal characters in text whose widest
# character is U+0100..U+FFFF (3.11.18-6 found nothing: the compiler's sre_ucs2_search)
eur = "\u20ac"
check("re prefix search in UCS2 text", re.search("ab", eur + "ab") is not None and
      re.findall("ab", eur + "abab") == ["ab", "ab"] and re.sub("ab", "X", "ab" + eur) == "X" + eur)
import sysconfig
# sys.platform names the sysconfig data; get_platform() is built from uname at run time
# ("unix_system_v-4.0-Amiga_(Unlimited)") and is only printed
prefix = sysconfig.get_config_var("prefix")
check("sys.platform %s, sysconfig data loads (prefix %s; get_platform %s)" % (sys.platform, prefix, sysconfig.get_platform()),
      sys.platform == "amigaunix" and prefix == "/opt/amix")
print("RES python %s" % ("PASS" if fails == 0 else "FAIL %d" % fails))
sys.exit(1 if fails else 0)
