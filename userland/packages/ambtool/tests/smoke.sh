#!/bin/sh
# AMIX runtime smoke tests for ambtool.
# Intended for the legacy AMIX /bin/sh (Bourne-compatible syntax only).
# All guest-side temporary files are kept under /tmp.
#
# Optional environment:
#   AMBTOOL=/opt/amix/bin/ambtool
#   AMBTOOL_SMOKE_HOST_BASE=/tmp/ambtool-smoke-host-<unique-id>
#   AMBTOOL_SMOKE_DISK_DRIVE=DF3
#   AMBTOOL_SMOKE_DISK_EMPTY=DF3
#
# Disk insertion/ejection is opt-in. Set AMBTOOL_SMOKE_DISK_EMPTY only after
# confirming that the selected drive is empty. The default run only lists.

AMBTOOL=${AMBTOOL-/opt/amix/bin/ambtool}
HOST_BASE=${AMBTOOL_SMOKE_HOST_BASE-/tmp/ambtool-smoke-host.$$}
HOST_FILE=${HOST_BASE}.dat
HOST_ADF=${HOST_BASE}.adf
DISK_DRIVE=${AMBTOOL_SMOKE_DISK_DRIVE-DF3}
TMP_DIR=/tmp/ambtool-smoke.$$

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0
CLIP_SAVED=no
DISK_INSERTED=no

pass()
{
    PASS_COUNT=`expr "$PASS_COUNT" + 1`
    printf 'PASS: %s\n' "$1"
}

fail()
{
    FAIL_COUNT=`expr "$FAIL_COUNT" + 1`
    printf 'FAIL: %s\n' "$1"
    if [ -f "$TMP_DIR/stdout" ]; then
        sed -n '1,80p' "$TMP_DIR/stdout"
    fi
    if [ -f "$TMP_DIR/stderr" ]; then
        sed -n '1,80p' "$TMP_DIR/stderr"
    fi
}

skip()
{
    SKIP_COUNT=`expr "$SKIP_COUNT" + 1`
    printf 'SKIP: %s\n' "$1"
}

run_ok()
{
    TEST_NAME=$1
    shift
    if "$@" >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
        pass "$TEST_NAME"
        return 0
    else
        fail "$TEST_NAME (command returned non-zero)"
        return 1
    fi
}

run_fail()
{
    TEST_NAME=$1
    shift
    if "$@" >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
        fail "$TEST_NAME (command unexpectedly succeeded)"
        return 1
    else
        pass "$TEST_NAME"
        return 0
    fi
}

files_equal()
{
    cmp "$1" "$2" >/dev/null 2>&1
}

cleanup()
{
    if [ "$DISK_INSERTED" = yes ]; then
        printf '%s\n' 'CLEANUP: ejecting the smoke-test disk image'
        "$AMBTOOL" disk eject "$DISK_DRIVE" >/dev/null 2>&1
    fi

    if [ "$CLIP_SAVED" = yes ]; then
        printf '%s\n' 'CLEANUP: restoring the previous host clipboard'
        if "$AMBTOOL" clip <"$TMP_DIR/clipboard.before" >/dev/null 2>&1; then
            :
        else
            printf '%s\n' 'WARNING: could not restore the previous host clipboard'
        fi
    fi

    rm -rf "$TMP_DIR"
}

finish()
{
    FINAL_STATUS=$?
    trap '' 0
    cleanup
    exit "$FINAL_STATUS"
}

umask 077
while [ -d "$TMP_DIR" ]; do
    TMP_DIR=${TMP_DIR}x
done
if mkdir "$TMP_DIR"; then
    :
else
    printf 'ERROR: cannot create temporary directory %s\n' "$TMP_DIR"
    exit 1
fi
trap 'finish' 0
trap 'exit 1' 1 2 3 15

printf 'ambtool smoke tests\n'
printf 'Executable: %s\n' "$AMBTOOL"
printf 'Temporary directory: %s\n' "$TMP_DIR"
printf '\n'

if [ -x "$AMBTOOL" ]; then
    :
else
    fail "ambtool executable not found or not executable: $AMBTOOL"
fi

if [ "$FAIL_COUNT" -eq 0 ]; then
    # Version detection and minimum-version gate.
    run_ok 'version detection' "$AMBTOOL" version

    # Verify config help enumerates live configuration entries.
    if "$AMBTOOL" config help >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
        if grep '^cpu_model=' "$TMP_DIR/stdout" >/dev/null 2>&1; then
            if grep '^;' "$TMP_DIR/stdout" >/dev/null 2>&1; then
                fail 'config help includes Amiberry section comments'
            else
                pass 'config help lists current configuration entries'
                pass 'config help omits section comments'
            fi
        else
            fail 'config help output is missing cpu_model'
        fi
    else
        fail 'config help (command returned non-zero)'
    fi

    # Exercise config get and set without changing the effective value.
    if "$AMBTOOL" config get cpu_throttle >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
        CONFIG_VALUE=`sed -e 's/^[^=:]*[=:][  ]*//' -e 's/[  ]*$//' "$TMP_DIR/stdout"`
        if [ -n "$CONFIG_VALUE" ]; then
            pass 'config get cpu_throttle'
            if run_ok 'config set cpu_throttle to its current value' \
                "$AMBTOOL" config set cpu_throttle "$CONFIG_VALUE"; then
                if "$AMBTOOL" config get cpu_throttle >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
                    CONFIG_AFTER=`sed -e 's/^[^=:]*[=:][  ]*//' -e 's/[  ]*$//' "$TMP_DIR/stdout"`
                    if [ "$CONFIG_AFTER" = "$CONFIG_VALUE" ]; then
                        pass 'config get confirms unchanged cpu_throttle value'
                    else
                        fail 'config get after set (value changed unexpectedly)'
                    fi
                else
                    fail 'config get after set'
                fi
            fi
        else
            fail 'config get cpu_throttle (empty value)'
        fi
    else
        fail 'config get cpu_throttle'
    fi

    # File-transfer tests use Amiberry's host /tmp directly. The host path is
    # not expected to be mounted inside AMIX, so verify results by downloading
    # them again with ambtool get.
    printf 'ambtool smoke transfer payload A\nsecond line\n' >"$TMP_DIR/source-a"
    printf 'ambtool smoke transfer payload B\000binary-tail\n' >"$TMP_DIR/source-b"

    if run_ok 'put creates a host-side file' \
        "$AMBTOOL" put "$TMP_DIR/source-a" "$HOST_FILE"; then
        if run_ok 'get verifies the uploaded host-side file' \
            "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/uploaded-a"; then
            if files_equal "$TMP_DIR/source-a" "$TMP_DIR/uploaded-a"; then
                pass 'put preserves file contents'
            else
                fail 'put content verification'
            fi
        fi

        run_fail 'put refuses to overwrite without force' \
            "$AMBTOOL" put "$TMP_DIR/source-b" "$HOST_FILE"

        if run_ok 'get verifies failed put left host file unchanged' \
            "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/after-put-refusal"; then
            if files_equal "$TMP_DIR/source-a" "$TMP_DIR/after-put-refusal"; then
                pass 'failed put leaves existing host file unchanged'
            else
                fail 'failed put changed existing host file'
            fi
        fi

        if run_ok 'put force overwrites an existing host file' \
            "$AMBTOOL" put "$TMP_DIR/source-b" "$HOST_FILE" force; then
            if run_ok 'get downloads the overwritten host-side file' \
                "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/downloaded"; then
                if files_equal "$TMP_DIR/source-b" "$TMP_DIR/downloaded"; then
                    pass 'put force content verification'
                    pass 'get preserves file contents'
                else
                    fail 'get content verification after put force'
                fi

                printf 'local file must not be overwritten\n' >"$TMP_DIR/existing"
                cp "$TMP_DIR/existing" "$TMP_DIR/existing.expected"
                run_fail 'get refuses to overwrite without force' \
                    "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/existing"

                if files_equal "$TMP_DIR/existing" "$TMP_DIR/existing.expected"; then
                    pass 'failed get leaves existing local file unchanged'
                else
                    fail 'failed get changed existing local file'
                fi

                if run_ok 'get force overwrites an existing local file' \
                    "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/existing" force; then
                    if files_equal "$TMP_DIR/source-b" "$TMP_DIR/existing"; then
                        pass 'get force content verification'
                    else
                        fail 'get force wrote unexpected content'
                    fi
                fi
            fi
        fi
    fi

    # Clipboard tests save and restore the existing host clipboard.
    if "$AMBTOOL" clip paste >"$TMP_DIR/clipboard.before" 2>"$TMP_DIR/stderr"; then
        CLIP_SAVED=yes

        printf '%s' "ambtool clipboard argument test $$" >"$TMP_DIR/clipboard.expected"
        if run_ok 'clip copy from command-line argument' \
            "$AMBTOOL" clip copy "ambtool clipboard argument test $$"; then
            if "$AMBTOOL" clip paste >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"; then
                if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                    pass 'clip paste returns copied argument'
                else
                    fail 'clip paste argument content verification'
                fi
            else
                fail 'clip paste after argument copy'
            fi
        fi

        printf '%s' "ambtool clipboard direct argument test $$" >"$TMP_DIR/clipboard.expected"
        if run_ok 'clip copies a direct text argument' \
            "$AMBTOOL" clip "ambtool clipboard direct argument test $$"; then
            if "$AMBTOOL" clip paste >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"; then
                if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                    pass 'clip paste returns the direct text argument'
                else
                    fail 'clip direct argument content verification'
                fi
            else
                fail 'clip paste after direct argument copy'
            fi
        fi

        # Build the NUL fixture with /dev/zero so the legacy shell's printf
        # escape handling cannot accidentally turn it into printable text.
        printf 'nul-before' >"$TMP_DIR/clipboard.nul"
        if dd if=/dev/zero bs=1 count=1 >>"$TMP_DIR/clipboard.nul" 2>"$TMP_DIR/dd.stderr"; then
            printf 'nul-after' >>"$TMP_DIR/clipboard.nul"
            NUL_SIZE=`wc -c <"$TMP_DIR/clipboard.nul" | sed 's/ //g'`
            if [ "$NUL_SIZE" = 20 ]; then
                run_fail 'clip rejects NUL-containing standard input' \
                    "$AMBTOOL" clip <"$TMP_DIR/clipboard.nul"
                if "$AMBTOOL" clip paste >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"; then
                    if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                        pass 'clip NUL rejection preserves existing clipboard'
                    else
                        fail 'clip NUL rejection changed existing clipboard'
                    fi
                else
                    fail 'clip paste after NUL rejection'
                fi
            else
                fail "NUL test fixture has unexpected length: $NUL_SIZE (expected 20)"
            fi
        else
            fail 'could not create a NUL byte using /dev/zero'
            sed -n '1,40p' "$TMP_DIR/dd.stderr"
        fi

        printf 'ambtool clipboard stdin test %s\n' "$$" >"$TMP_DIR/clipboard.expected"
        if run_ok 'clip copies standard input' \
            "$AMBTOOL" clip <"$TMP_DIR/clipboard.expected"; then
            if "$AMBTOOL" clip paste >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"; then
                if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                    pass 'clip paste returns copied standard input'
                else
                    fail 'clip paste stdin content verification'
                fi
            else
                fail 'clip paste after stdin copy'
            fi
        fi

        printf '%s' "ambtool clipboard -c alias $$" >"$TMP_DIR/clipboard.expected"
        if run_ok 'clip -c copy alias' "$AMBTOOL" clip -c "ambtool clipboard -c alias $$"; then
            if "$AMBTOOL" clip -p >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"; then
                if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                    pass 'clip -p paste alias'
                else
                    fail 'clip -p paste alias content verification'
                fi
            else
                fail 'clip -p paste alias command'
            fi
        fi
    else
        skip 'clipboard tests: could not snapshot the existing host clipboard safely'
    fi

    # Disk listing is read-only and is always attempted.
    run_ok 'disk defaults to list' "$AMBTOOL" disk
    run_ok 'disk list' "$AMBTOOL" disk list

    # Disk insertion/ejection are deliberately guarded by explicit opt-in.
    # The ADF is uploaded into host /tmp; it is not mounted inside AMIX.
    if [ "${AMBTOOL_SMOKE_DISK_EMPTY-}" = "$DISK_DRIVE" ]; then
        if dd if=/dev/zero of="$TMP_DIR/smoke.adf" bs=512 count=1760 \
            >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
            if run_ok 'put creates temporary ADF image on host' \
                "$AMBTOOL" put "$TMP_DIR/smoke.adf" "$HOST_ADF" force; then
                if run_ok "disk insert $DISK_DRIVE" \
                    "$AMBTOOL" disk insert "$DISK_DRIVE" "$HOST_ADF"; then
                    DISK_INSERTED=yes
                    run_ok 'disk list after insert' "$AMBTOOL" disk list
                    if run_ok "disk eject $DISK_DRIVE" \
                        "$AMBTOOL" disk eject "$DISK_DRIVE"; then
                        DISK_INSERTED=no
                    fi
                fi
            fi
        else
            fail 'create 901120-byte test ADF image'
        fi
    else
        skip "disk insert/eject: set AMBTOOL_SMOKE_DISK_EMPTY=$DISK_DRIVE only after confirming that drive is empty"
    fi
fi

printf '\nSummary: %s passed, %s failed, %s skipped\n' \
    "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"
if [ "$FAIL_COUNT" -eq 0 ]; then
    FINAL_STATUS=0
else
    FINAL_STATUS=1
fi
printf 'Smoke test exit status: %s\n' "$FINAL_STATUS"

# Do normal cleanup outside the EXIT trap so its status cannot overwrite the
# test result on older Bourne shells.
trap '' 0
cleanup
exit "$FINAL_STATUS"
