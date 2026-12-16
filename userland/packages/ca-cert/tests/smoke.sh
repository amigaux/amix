#!/bin/sh
#
# smoke.sh -- Check the installed Certifi CA bundle on an AMIX system.
#
#     sh tests/smoke.sh
#
# Written for the 1992 Bourne shell: backticks and simple test commands only.
# Checks that the installed bundle is readable and holds exactly the number
# of certificates packaged (WANT; the build checks it against the bundle),
# with matching PEM BEGIN and END markers; with the openssl package
# installed, that OpenSSL parses every certificate of it.

B=/opt/amix/ssl/cert.pem
WANT=113
O=/opt/amix/bin/openssl
fails=0

ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }

echo "== ca-cert on-box smoke =="

if [ -s "$B" ]; then
    ok "$B exists and is non-empty"
else
    bad "$B missing or empty"
fi

if [ -r "$B" ]; then
    begins=`grep -c '^-----BEGIN CERTIFICATE-----$' "$B" 2>/dev/null`
    ends=`grep -c '^-----END CERTIFICATE-----$' "$B" 2>/dev/null`

    case "$begins" in
        ''|*[!0-9]*)
            bad "invalid PEM BEGIN count: $begins"
            begins=0
            ;;
    esac

    case "$ends" in
        ''|*[!0-9]*)
            bad "invalid PEM END count: $ends"
            ends=0
            ;;
    esac

    if [ "$begins" -eq "$WANT" ] && [ "$ends" -eq "$WANT" ]; then
        ok "$begins PEM certificate entries, as packaged; BEGIN and END counts match"
    else
        bad "PEM entry counts BEGIN=$begins END=$ends, packaged $WANT"
    fi

    if [ -x "$O" ]; then
        parsed=`"$O" crl2pkcs7 -nocrl -certfile "$B" 2>/dev/null |
            "$O" pkcs7 -print_certs -noout 2>/dev/null | grep -c '^subject='`
        if [ "$parsed" = "$WANT" ]; then
            ok "OpenSSL parses all $parsed certificates"
        else
            bad "OpenSSL parses $parsed certificates, packaged $WANT"
        fi
    else
        echo "RES skip OpenSSL parse: $O is not installed"
    fi
else
    bad "$B is not readable"
fi

if [ "$fails" -eq 0 ]; then
    echo "RES smoke PASS"
else
    echo "RES smoke FAIL $fails"
fi

exit "$fails"
