#!/bin/sh
#
#  Wget 1.25.0 on-box smoke test.
#
#     sh tests/smoke.sh
#
#  Uses the 1992 Bourne shell subset available on AMIX.  The live checks
#  reach sites on the internet; when Wget cannot reach one (exit status 4,
#  a network failure) the check is a SKIP, not a FAIL, since the package
#  is not at fault.
#

WGET=/opt/amix/bin/wget
WGETRC=/opt/amix/etc/wgetrc
CAFILE=/opt/amix/ssl/cert.pem
TMP=/tmp/wget-smoke.$$
PASS=0
FAIL=0
SKIP=0

ok() {
    echo "RES ok $1"
    PASS=`expr "$PASS" + 1`
}

bad() {
    echo "RES FAIL $1"
    FAIL=`expr "$FAIL" + 1`
}

skip() {
    echo "RES SKIP $1"
    SKIP=`expr "$SKIP" + 1`
}

# netfail <rc> <what>: true, after a SKIP line, when Wget's exit status
# says the site could not be reached.
netfail() {
    if [ "$1" -eq 4 ]; then
        skip "$2: network failure (rc=4), no internet or the site is down"
        return 0
    fi
    return 1
}

if [ -x "$WGET" ]; then
    :
else
    bad "installed executable missing or not executable: $WGET"
    echo "RES smoke FAIL $FAIL"
    exit 1
fi

mkdir "$TMP"
RC=$?
if [ "$RC" -ne 0 ]; then
    bad "cannot create temporary directory $TMP (rc=$RC)"
    echo "RES smoke FAIL $FAIL"
    exit 1
fi

# Keep diagnostic files when a test fails; remove them after a clean run.
trap 'if [ "$FAIL" -eq 0 ]; then rm -rf "$TMP"; else echo "RES logs $TMP"; fi' 0

"$WGET" --version > "$TMP/version" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep 'GNU Wget 1.25.0' "$TMP/version" > /dev/null 2>&1; then
    ok "version 1.25.0"
else
    bad "version command or version string (rc=$RC)"
fi

"$WGET" --help > "$TMP/help" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep 'hsts-file' "$TMP/help" > /dev/null 2>&1; then
    ok "HTTPS/HSTS options present in help"
else
    bad "help command or HSTS option missing (rc=$RC)"
fi

if [ -r "$WGETRC" ]; then
    ok "installed wgetrc is readable"
else
    bad "installed wgetrc missing or unreadable: $WGETRC"
fi

# A plain HTTP transfer, with HSTS disabled so prior user state cannot
# silently change the protocol being tested.
"$WGET" --no-config --no-proxy --no-hsts --timeout=25 --tries=1 \
    -q -O "$TMP/http.html" http://example.com/ > "$TMP/http.log" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && [ -s "$TMP/http.html" ]; then
    ok "HTTP download from example.com"
elif netfail "$RC" "HTTP download from example.com"; then
    :
else
    bad "HTTP download failed (rc=$RC; see $TMP/http.log)"
fi

# TLS transport is tested regardless of whether the separate CA bundle
# package is installed. Certificate verification is tested when it is.
if [ -r "$CAFILE" ]; then
    "$WGET" --no-config --no-proxy --no-hsts --timeout=25 --tries=1 \
        --ca-certificate="$CAFILE" -q -O "$TMP/https.html" \
        https://example.com/ > "$TMP/https.log" 2>&1
    RC=$?
    if [ "$RC" -eq 0 ] && [ -s "$TMP/https.html" ]; then
        ok "verified HTTPS download from example.com"
    elif netfail "$RC" "verified HTTPS download from example.com"; then
        :
    else
        bad "verified HTTPS download failed (rc=$RC; see $TMP/https.log)"
    fi

    # A transient connection failure is not a certificate result. Retry
    # it once, but require Wget's certificate-verification exit status.
    ATTEMPT=1
    while [ "$ATTEMPT" -le 2 ]
    do
        "$WGET" --no-config --no-proxy --no-hsts --timeout=25 --tries=1 \
            --ca-certificate="$CAFILE" --debug --server-response \
            -O "$TMP/self-signed.html" \
            https://self-signed.badssl.com/ \
            > "$TMP/self-signed.log" 2>&1
        RC=$?

        if [ "$RC" -ne 4 ]; then
            break
        fi

        ATTEMPT=`expr "$ATTEMPT" + 1`
        echo "RES note retrying self-signed test after connection failure"
    done

    if [ "$RC" -eq 5 ] &&
        grep -i 'Self-signed certificate encountered' \
            "$TMP/self-signed.log" > /dev/null 2>&1; then
        ok "rejects self-signed HTTPS certificate (Wget exit 5)"
    elif netfail "$RC" "self-signed certificate rejection"; then
        :
    else
        bad "self-signed certificate rejection not confirmed (rc=$RC; see $TMP/self-signed.log)"
    fi
else
    "$WGET" --no-config --no-proxy --no-hsts --timeout=25 --tries=1 \
        --no-check-certificate -q -O "$TMP/https.html" \
        https://example.com/ > "$TMP/https.log" 2>&1
    RC=$?
    if [ "$RC" -eq 0 ] && [ -s "$TMP/https.html" ]; then
        ok "HTTPS TLS transfer (certificate verification disabled)"
    elif netfail "$RC" "HTTPS TLS transfer"; then
        :
    else
        bad "HTTPS TLS transfer failed (rc=$RC; see $TMP/https.log)"
    fi
    skip "trusted certificate verification (install ca-cert for this test)"
    skip "self-signed certificate rejection (install ca-cert for this test)"
fi

# Exercise the exact 64-bit HSTS reader fix. Both stored values exceed
# signed 32-bit range. The .invalid host is intentionally unresolvable;
# the HSTS rewrite must happen before name resolution is attempted.
cat > "$TMP/hsts-large" <<'HSTS'
# HSTS 1.0 Known Hosts database for GNU Wget.
hsts-probe.invalid 0 0 3000000000 3000000000
HSTS

"$WGET" --no-config --no-proxy --debug -v --spider \
    --hsts-file="$TMP/hsts-large" http://hsts-probe.invalid/ \
    > "$TMP/hsts-large.log" 2>&1
RC=$?
if grep 'URL transformed to HTTPS due to an HSTS policy' "$TMP/hsts-large.log" > /dev/null 2>&1; then
    ok "HSTS reader parses both 64-bit fields above INT32_MAX and upgrades HTTP"
else
    bad "64-bit HSTS database entry was not applied (wget rc=$RC; see $TMP/hsts-large.log)"
fi

# Exercise the HSTS writer and a subsequent database read using BadSSL's
# dedicated HTTPS endpoint, which sends a Strict-Transport-Security header.
if [ -r "$CAFILE" ]; then
    "$WGET" --no-config --no-proxy --timeout=25 --tries=1 \
        --ca-certificate="$CAFILE" --hsts-file="$TMP/hsts-live" \
        --debug --server-response -O "$TMP/hsts-live.html" \
        https://hsts.badssl.com/ > "$TMP/hsts-write.log" 2>&1
    RC=$?

    if [ "$RC" -eq 0 ] && [ -s "$TMP/hsts-live.html" ] &&
        [ -s "$TMP/hsts-live" ] &&
        grep -i 'Strict-Transport-Security:' \
            "$TMP/hsts-write.log" > /dev/null 2>&1 &&
        grep -i 'hsts.badssl.com' \
            "$TMP/hsts-live" > /dev/null 2>&1; then
        ok "HSTS writer persists policy received from hsts.badssl.com"

        # A separate Wget process must load the database and rewrite HTTP
        # before connecting. The upgraded HTTPS probe may time out; the
        # URL transformation itself is the behaviour this check verifies.
        "$WGET" --no-config --no-proxy --timeout=25 --tries=1 \
            --ca-certificate="$CAFILE" --hsts-file="$TMP/hsts-live" \
            --debug -v --spider http://hsts.badssl.com/ \
            > "$TMP/hsts-readback.log" 2>&1
        RC=$?

        if grep 'URL transformed to HTTPS due to an HSTS policy' \
            "$TMP/hsts-readback.log" > /dev/null 2>&1; then
            ok "HSTS policy survives process restart and upgrades HTTP"
            if [ "$RC" -ne 0 ]; then
                echo "RES note upgraded HTTPS probe ended with rc=$RC"
            fi
        else
            bad "written HSTS policy was not applied on the next run (rc=$RC; see $TMP/hsts-readback.log)"
        fi
    elif netfail "$RC" "live HSTS writer/readback test"; then
        :
    else
        bad "could not obtain and persist HSTS policy (rc=$RC; see $TMP/hsts-write.log)"
    fi
else
    skip "live HSTS writer/readback test (install ca-cert for certificate verification)"
fi

echo "RES smoke summary pass=$PASS fail=$FAIL skip=$SKIP"
if [ "$FAIL" -eq 0 ]; then
    echo "RES smoke PASS"
    exit 0
fi

echo "RES smoke FAIL $FAIL"
exit 1
