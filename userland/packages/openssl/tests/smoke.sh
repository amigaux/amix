#!/bin/sh
#
# smoke.sh -- the on-box acceptance test of the openssl package.
#
#     sh tests/smoke.sh
#
# Written for the 1992 Bourne shell: backticks and simple test commands only.
# Known answers for SHA-256, AES-128 (FIPS-197; NetBSD's aes-m68k.S),
# X25519 (RFC 7748; 64-bit products, NetBSD's __muldi3), RSA-2048 sign and
# verify (RFC 9500's test key) and P-256 ECDSA verify (RFC 6979; both on
# bn-m68k.S), ChaCha20 and Poly1305 (RFC 8439; poly1305-m68k.S); an
# AES-256-CBC round trip, the random device, and a P-256 certificate made,
# read and verified through openssl.cnf. Needs /dev/urandom (the random
# module).

O=/opt/amix/bin/openssl
T=/tmp/ossl$$
fails=0

ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }

echo "== openssl on-box smoke =="
rm -rf "${T:?}"
mkdir "$T" || { echo "RES smoke FAIL cannot make $T"; exit 1; }

v=`"$O" version 2>&1`
case "$v" in
"OpenSSL 3.5.10 "*) ok "version: $v" ;;
*) bad "version: $v" ;;
esac

d=`"$O" version -d 2>&1`
if [ "$d" = 'OPENSSLDIR: "/opt/amix/ssl"' ]; then
    ok "$d"
else
    bad "openssl version -d: $d"
fi

if [ -s /opt/amix/ssl/openssl.cnf ]; then
    ok "/opt/amix/ssl/openssl.cnf is there"
else
    bad "/opt/amix/ssl/openssl.cnf missing or empty"
fi

echo abc > "$T/abc"
h=`"$O" dgst -sha256 "$T/abc" 2>&1`
case "$h" in
*"= edeaaff3f1774ad2888673770c6d64097e391bc362d7d6fb34982ddf0efd18cb") ok "SHA-256 known answer" ;;
*) bad "SHA-256: $h" ;;
esac

echo ABEiM0RVZneImaq7zN3u/w== > "$T/pt.b64"
"$O" base64 -d -in "$T/pt.b64" -out "$T/pt" 2>/dev/null
c=`"$O" enc -aes-128-ecb -K 000102030405060708090a0b0c0d0e0f -nopad -in "$T/pt" 2>&1 | "$O" base64 2>&1`
if [ "$c" = "acTg2Gp7BDDYzbeAcLTFWg==" ]; then
    ok "AES-128 known answer (FIPS-197)"
else
    bad "AES-128: $c"
fi

cat > "$T/a.pem" <<'PEM'
-----BEGIN PRIVATE KEY-----
MC4CAQAwBQYDK2VuBCIEIHcHbQpzGKV9PBbBclGyZkXfTC+H68CZKrF3+6UduSwq
-----END PRIVATE KEY-----
PEM
cat > "$T/b.pem" <<'PEM'
-----BEGIN PUBLIC KEY-----
MCowBQYDK2VuAyEA3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=
-----END PUBLIC KEY-----
PEM
x=`"$O" pkeyutl -derive -inkey "$T/a.pem" -peerkey "$T/b.pem" 2>&1 | "$O" base64 2>&1`
if [ "$x" = "Sl2dW6TOLeFyjjv0gDUPJeB+IclH0Z4zdvCbPB4WF0I=" ]; then
    ok "X25519 known answer (RFC 7748)"
else
    bad "X25519: $x"
fi

# RSA-2048 PKCS#1 v1.5 with SHA-256 is deterministic: the signature of
# "abc\n" under RFC 9500's testRSA2048 has a known SHA-256.
cat > "$T/rsa.pem" <<'PEM'
-----BEGIN RSA PRIVATE KEY-----
MIIEowIBAAKCAQEAsPnoGUOnrpiSqt4XynxA+HRP7S+BSObI6qJ7fQAVSPtRkqso
tWxQYLEYzNEx5ZSHTGypibVsJylvCfuToDTfMul8b/CZjP2Ob0LdpYrNH6l5hvFE
89FU1nZQF15oVLOpUgA7wGiHuEVawrGfey92UE68mOyUVXGweJIVDdxqdMoPvNNU
l86BU02vlBiESxOuox+dWmuVV7vfYZ79Toh/LUK43YvJh+rhv4nKuF7iHjVjBd9s
B6iDjj70HFldzOQ9r8SRI+9NirupPTkF5AKNe6kUhKJ1luB7S27ZkvB3tSTT3P59
3VVJvnzOjaA1z6Cz+4+eRvcysqhrRgFlwI9TEwIDAQABAoIBAEEYiyDP29vCzx/+
dS3LqnI5BjUuJhXUnc6AWX/PCgVAO+8A+gZRgvct7PtZb0sM6P9ZcLrweomlGezI
FrL0/6xQaa8bBr/ve/a8155OgcjFo6fZEw3Dz7ra5fbSiPmu4/b/kvrg+Br1l77J
aun6uUAs1f5B9wW+vbR7tzbT/mxaUeDiBzKpe15GwcvbJtdIVMa2YErtRjc1/5B2
BGVXyvlJv0SIlcIEMsHgnAFOp1ZgQ08aDzvilLq8XVMOahAhP1O2A3X8hKdXPyrx
IVWE9bS9ptTo+eF6eNl+d7htpKGEZHUxinoQpWEBTv+iOoHsVunkEJ3vjLP3lyI/
fY0NQ1ECgYEA3RBXAjgvIys2gfU3keImF8e/TprLge1I2vbWmV2j6rZCg5r/AS0u
pii5CvJ5/T5vfJPNgPBy8B/yRDs+6PJO1GmnlhOkG9JAIPkv0RBZvR0PMBtbp6nT
Y3yo1lwamBVBfY6rc0sLTzosZh2aGoLzrHNMQFMGaauORzBFpY5lU50CgYEAzPHl
u5DI6Xgep1vr8QvCUuEesCOgJg8Yh1UqVoY/SmQh6MYAv1I9bLGwrb3WW/7kqIoD
fj0aQV5buVZI2loMomtU9KY5SFIsPV+JuUpy7/+VE01ZQM5FdY8wiYCQiVZYju9X
Wz5LxMNoz+gT7pwlLCsC4N+R8aoBk404aF1gum8CgYAJ7VTq7Zj4TFV7Soa/T1eE
k9y8a+kdoYk3BASpCHJ29M5R2KEA7YV9wrBklHTz8VzSTFTbKHEQ5W5csAhoL5Fo
qoHzFFi3Qx7MHESQb9qHyolHEMNx6QdsHUn7rlEnaTTyrXh3ifQtD6C0yTmFXUIS
CW9wKApOrnyKJ9nI0HcuZQKBgQCMtoV6e9VGX4AEfpuHvAAnMYQFgeBiYTkBKltQ
XwozhH63uMMomUmtSG87Sz1TmrXadjAhy8gsG6I0pWaN7QgBuFnzQ/HOkwTm+qKw
AsrZt4zeXNwsH7QXHEJCFnCmqw9QzEoZTrNtHJHpNboBuVnYcoueZEJrP8OnUG3r
UjmopwKBgAqB2KYYMUqAOvYcBnEfLDmyZv9BTVNHbR2lKkMYqv5LlvDaBxVfilE0
2riO4p6BaAdvzXjKeRrGNEKoHNBpOSfYCOM16NjL8hIZB1CaV3WbT5oY+jp7Mzd5
7d56RZOE+ERK2uz/7JX9VSsM/LbH9pJibd4e8mikDS9ntciqOH/3
-----END RSA PRIVATE KEY-----
PEM
"$O" pkey -in "$T/rsa.pem" -pubout -out "$T/rsa.pub" 2>"$T/err"
if "$O" dgst -sha256 -sign "$T/rsa.pem" -out "$T/abc.sig" "$T/abc" 2>>"$T/err"; then
    h=`"$O" dgst -sha256 "$T/abc.sig" 2>&1`
    case "$h" in
    *"= bf571b4ac32dc9f3b4fe3dc9c9f5f1b2aee2754217361c282bb9d3fb7663eb30") ok "RSA-2048 sign known answer (RFC 9500 key)" ;;
    *) bad "RSA-2048 sign: $h" ;;
    esac
    y=`"$O" dgst -sha256 -verify "$T/rsa.pub" -signature "$T/abc.sig" "$T/abc" 2>&1`
    if [ "$y" = "Verified OK" ]; then
        ok "RSA-2048 verify"
    else
        bad "RSA-2048 verify: $y"
    fi
else
    bad "RSA-2048 sign: `cat "$T/err"`"
fi

# P-256 ECDSA with SHA-256, message "sample": RFC 6979 A.2.5's public key
# and its (r, s).
cat > "$T/p256.pub" <<'PEM'
-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEYP7UuiVanTHJYet0xjVtaMBJuJI7
Yfps5mliLmDyn7Z5A/4QCLi8maQa6elWKLxk8vGyDC1+n1F3o8KU1EYimQ==
-----END PUBLIC KEY-----
PEM
echo c2FtcGxl > "$T/sample.b64"
echo MEYCIQDv1IsqrLao/RFA3ZzUXoHWnSyHe1aq+ZHDTQ6oTq83FgIhAPfLHJQtZXxB1DbHobbin2Xz6QDbua/0Bk3Eqy+EOs2o > "$T/p256.b64"
"$O" base64 -d -A -in "$T/sample.b64" -out "$T/sample" 2>/dev/null
"$O" base64 -d -A -in "$T/p256.b64" -out "$T/p256.sig" 2>/dev/null
y=`"$O" dgst -sha256 -verify "$T/p256.pub" -signature "$T/p256.sig" "$T/sample" 2>&1`
if [ "$y" = "Verified OK" ]; then
    ok "P-256 ECDSA verify known answer (RFC 6979)"
else
    bad "P-256 ECDSA verify: $y"
fi

# RFC 8439 2.4.2 (ChaCha20, the "sunscreen" text; the ciphertext's SHA-256)
# and 2.5.2 (Poly1305: two full blocks and a partial one).
echo TGFkaWVzIGFuZCBHZW50bGVtZW4gb2YgdGhlIGNsYXNzIG9mICc5OTogSWYgSSBjb3VsZCBvZmZlciB5b3Ugb25seSBvbmUgdGlwIGZvciB0aGUgZnV0dXJlLCBzdW5zY3JlZW4gd291bGQgYmUgaXQu > "$T/ladies.b64"
"$O" base64 -d -A -in "$T/ladies.b64" -out "$T/ladies" 2>/dev/null
"$O" enc -chacha20 -K 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f \
    -iv 01000000000000000000004a00000000 -in "$T/ladies" -out "$T/ladies.ct" 2>/dev/null
h=`"$O" dgst -sha256 "$T/ladies.ct" 2>&1`
case "$h" in
*"= 24daf11c996cb497b6ed7087f377a4cde496a6ea830319b9b06b9eab832bbb74") ok "ChaCha20 known answer (RFC 8439)" ;;
*) bad "ChaCha20: $h" ;;
esac
echo Q3J5cHRvZ3JhcGhpYyBGb3J1bSBSZXNlYXJjaCBHcm91cA== > "$T/cfrg.b64"
"$O" base64 -d -A -in "$T/cfrg.b64" -out "$T/cfrg" 2>/dev/null
m=`"$O" mac -macopt hexkey:85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b -in "$T/cfrg" Poly1305 2>&1`
if [ "$m" = "A8061DC1305136C6C22B8BAF0C0127A9" ]; then
    ok "Poly1305 known answer (RFC 8439)"
else
    bad "Poly1305: $m"
fi

r=`"$O" rand -hex 16 2>&1`
n=`expr "$r" : '[0-9a-f]*$'`
if [ "$n" = 32 ]; then
    ok "rand -hex 16: 32 hex digits from /dev/urandom"
else
    bad "rand -hex 16: $r (no /dev/urandom? load the random module)"
fi

cp /etc/passwd "$T/plain"
if "$O" enc -aes-256-cbc -pbkdf2 -pass pass:smoke -in "$T/plain" -out "$T/enc" 2>"$T/err" &&
   "$O" enc -d -aes-256-cbc -pbkdf2 -pass pass:smoke -in "$T/enc" -out "$T/dec" 2>>"$T/err" &&
   cmp -s "$T/plain" "$T/dec"; then
    ok "AES-256-CBC round trip"
else
    bad "AES-256-CBC round trip: `cat "$T/err"`"
fi

if "$O" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
        -subj /CN=smoke -days 1 -keyout "$T/key" -out "$T/crt" >"$T/err" 2>&1; then
    s=`"$O" x509 -in "$T/crt" -noout -subject 2>&1`
    case "$s" in
    *CN*smoke*) ok "P-256 certificate made: $s" ;;
    *) bad "x509 -subject: $s" ;;
    esac
    y=`"$O" verify -CAfile "$T/crt" "$T/crt" 2>&1`
    case "$y" in
    *": OK") ok "verify of the certificate: $y" ;;
    *) bad "verify: $y" ;;
    esac
else
    bad "req -x509: `cat "$T/err"`"
fi

rm -rf "${T:?}"

if [ "$fails" -eq 0 ]; then
    echo "RES smoke PASS"
else
    echo "RES smoke FAIL $fails"
fi

exit "$fails"
