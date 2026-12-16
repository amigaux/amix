#!/bin/sh
#
# smoke.sh -- the on-box acceptance test of the openssl package.
#
#     sh tests/smoke.sh
#
# Written for the 1992 Bourne shell: backticks and simple test commands only.
# Known answers for SHA-256, AES-128 (FIPS-197; NetBSD's aes-m68k.S) and
# X25519 (RFC 7748; 64-bit products, NetBSD's __muldi3), an AES-256-CBC
# round trip, the random device, and a P-256 certificate made, read and
# verified through openssl.cnf. Needs /dev/urandom (the random module).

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
