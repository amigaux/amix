# build.sh -- Install the Certifi Mozilla CA certificate bundle.

build() {
    {
        echo "=== Verify Certifi source ==="

        [ -s certifi/cacert.pem ] || {
            echo "[FAIL] certifi/cacert.pem missing or empty"
            return 1
        }

        [ -s LICENSE ] || {
            echo "[FAIL] upstream LICENSE missing or empty"
            return 1
        }

        count=$(grep -c '^-----BEGIN CERTIFICATE-----$' certifi/cacert.pem)

        case "$count" in
            ''|0|*[!0-9]*)
                echo "[FAIL] Invalid CA bundle certificate count: $count"
                return 1
                ;;
        esac

        # the smoke test checks the installed bundle against this count
        want=$(sed -n 's/^WANT=//p' "$HERE/tests/smoke.sh")
        [ "$count" = "$want" ] || {
            echo "[FAIL] the bundle has $count certificates, tests/smoke.sh WANT=$want"
            return 1
        }

        echo "  CA certificates: $count"
        echo "  Source licence: LICENSE"
    } > "$BUILD/make.log" 2>&1
}

stage() {
    ssl="$DEST$PREFIX/ssl"
    doc="$DEST$PREFIX/doc/ca-cert"

    [ -s certifi/cacert.pem ] || {
        echo "[FAIL] certifi/cacert.pem missing" >&2
        return 1
    }

    [ -s LICENSE ] || {
        echo "[FAIL] upstream LICENSE missing" >&2
        return 1
    }

    mkdir -p "$ssl" "$doc" || return 1

    cp certifi/cacert.pem "$ssl/cert.pem" || return 1
    chmod 0644 "$ssl/cert.pem" || return 1

    cp LICENSE "$doc/LICENSE" || return 1
    chmod 0644 "$doc/LICENSE" || return 1

    # LICENSE is Certifi's MPL-2.0 notice; the licence text itself
    cp "$HERE/files/MPL-2.0" "$doc/MPL-2.0" || return 1
    chmod 0644 "$doc/MPL-2.0" || return 1
}
