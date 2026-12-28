#!/bin/sh
# AMIX runtime smoke tests for ambtool.
# Intended for the legacy AMIX /bin/sh.
# All guest-side temporary files are kept under /tmp.
#
# Optional environment:
#   AMBTOOL=/opt/amix/bin/ambtool
#   AMBTOOL_SMOKE_HOST_BASE=/tmp/ambtool-smoke-host-<unique-id>
#   AMBTOOL_SMOKE_DISK_DRIVE=DF0
#
# Without AMBTOOL_SMOKE_DISK_DRIVE, the first physical empty drive is used.
# Occupied drives and entries reporting "(no drive)" are never selected.
#
# The original native_code setting is saved and restored after host-facing tests.

AMBTOOL=${AMBTOOL-/opt/amix/bin/ambtool}
HOST_BASE=${AMBTOOL_SMOKE_HOST_BASE-/tmp/ambtool-smoke-host.$$}
HOST_FILE=${HOST_BASE}.dat
HOST_ADF=${HOST_BASE}.adf
DISK_DRIVE=${AMBTOOL_SMOKE_DISK_DRIVE-}
TMP_DIR=

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

CLIP_SAVED=no
DISK_INSERTED=no
HOST_FILE_CREATED=no
HOST_ADF_CREATED=no

NATIVE_CODE_ORIGINAL=
NATIVE_CODE_ORIGINAL_VALID=no
HOST_CODE_ENABLED=no

pass()
{
    PASS_COUNT=`expr "$PASS_COUNT" + 1`
    printf 'RES ok %s\n' "$1"
}

fail()
{
    FAIL_COUNT=`expr "$FAIL_COUNT" + 1`
    printf 'RES FAIL %s\n' "$1"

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
    printf 'RES SKIP %s\n' "$1"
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

# Query one drive.
#
# Expected states:
#   EMPTY       physical drive present, no disk inserted
#   NO_DRIVE    no physical drive
#   OURS        the exact expected host image is mounted
#   OCCUPIED    a different disk/image is mounted
#   NOT_LISTED  drive does not appear in the listing
#   QUERY_FAILED disk list command failed
#
# For OURS, the listing must include the full host path or its unique basename.
# An unidentifiable occupied drive is never ejected.
disk_state()
{
    DS_DRIVE=$1
    DS_EXPECTED=$2
    DS_BASENAME=

    if [ -n "$DS_EXPECTED" ]; then
        awk -v path="$DS_EXPECTED" '
            BEGIN {
                n = split(path, part, "/")
                print part[n]
            }
        ' >"$TMP_DIR/disk.expected-name"

        read DS_BASENAME <"$TMP_DIR/disk.expected-name"
    fi

    if "$AMBTOOL" disk list \
        >"$TMP_DIR/disk.query" 2>"$TMP_DIR/stderr"
    then
        awk \
            -v drive="${DS_DRIVE}:" \
            -v expected="$DS_EXPECTED" \
            -v basename="$DS_BASENAME" '
            $1 == drive && !found {
                found = 1

                if ($2 == "(empty)" && NF == 2)
                    print "EMPTY"
                else if ($2 == "(no" && $3 == "drive)" && NF == 3)
                    print "NO_DRIVE"
                else if (expected != "" && index($0, expected) > 0)
                    print "OURS"
                else if (basename != "" && index($0, basename) > 0)
                    print "OURS"
                else
                    print "OCCUPIED"
            }

            END {
                if (!found)
                    print "NOT_LISTED"
            }
        ' "$TMP_DIR/disk.query" >"$TMP_DIR/disk.state"

        read DISK_STATE <"$TMP_DIR/disk.state"
    else
        DISK_STATE=QUERY_FAILED
    fi
}
# Read and validate the current native_code setting.
# Only the values accepted by ambtool's Host Tools guard are accepted.
read_native_code_setting()
{
    if "$AMBTOOL" config get native_code \
        >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
    then
        NATIVE_CODE_VALUE=`sed \
            -e 's/^[^=:]*[=:][  ]*//' \
            -e 's/[  ]*$//' "$TMP_DIR/stdout" |
            tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'`

        case "$NATIVE_CODE_VALUE" in
            true|false)
                return 0
                ;;
        esac
    fi

    return 1
}

# Amiberry applies a config set at its next preferences update, so a get
# straight after a set can still return the old value: poll for up to 10 s.
wait_native_code()
{
    WAIT_TRIES=0
    while [ "$WAIT_TRIES" -lt 10 ]; do
        if read_native_code_setting && [ "$NATIVE_CODE_VALUE" = "$1" ]; then
            return 0
        fi
        WAIT_TRIES=`expr "$WAIT_TRIES" + 1`
        sleep 1
    done
    return 1
}

enable_host_code()
{
    # Snapshot the setting before making any changes.
    if read_native_code_setting; then
        NATIVE_CODE_ORIGINAL=$NATIVE_CODE_VALUE
        NATIVE_CODE_ORIGINAL_VALID=yes
    else
        fail 'could not read the original native_code setting; leaving it unchanged'
        return 1
    fi

    case "$NATIVE_CODE_ORIGINAL" in
        true)
            HOST_CODE_ENABLED=yes
            pass 'native_code was already enabled; original setting saved'
            return 0
            ;;

        false)
            :
            ;;

        *)
            fail "unexpected original native_code value: $NATIVE_CODE_ORIGINAL"
            return 1
            ;;
    esac

    # Only enable it when it was originally disabled.
    if "$AMBTOOL" config set native_code true \
        >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
    then
        :
    else
        fail 'config set native_code true'
        return 1
    fi

    if wait_native_code true; then
        case "$NATIVE_CODE_VALUE" in
            true)
                HOST_CODE_ENABLED=yes
                pass 'config get confirms native_code is enabled'
                return 0
                ;;
        esac
    fi

    fail 'could not verify native_code after enabling'
    return 1
}


restore_native_code()
{
    if [ "$NATIVE_CODE_ORIGINAL_VALID" != yes ]; then
        return 0
    fi

    printf 'CLEANUP: restoring native_code to its original setting (%s)\n' \
        "$NATIVE_CODE_ORIGINAL"

    # Avoid changing the setting if it is already at its original value.
    if read_native_code_setting; then
        if [ "$NATIVE_CODE_VALUE" = "$NATIVE_CODE_ORIGINAL" ]; then
            case "$NATIVE_CODE_ORIGINAL" in
                true) HOST_CODE_ENABLED=yes ;;
                false) HOST_CODE_ENABLED=no ;;
            esac

            pass "native_code remains at its original setting ($NATIVE_CODE_ORIGINAL)"
            return 0
        fi
    fi

    # Restore even if enabling previously returned an error: Amiberry
    # might have applied the setting before the command failed.
    if "$AMBTOOL" config set native_code "$NATIVE_CODE_ORIGINAL" \
        >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
    then
        :
    else
        fail "could not restore native_code to $NATIVE_CODE_ORIGINAL"
        return 1
    fi

    if wait_native_code "$NATIVE_CODE_ORIGINAL"; then
        if [ "$NATIVE_CODE_VALUE" = "$NATIVE_CODE_ORIGINAL" ]; then
            case "$NATIVE_CODE_ORIGINAL" in
                true) HOST_CODE_ENABLED=yes ;;
                false) HOST_CODE_ENABLED=no ;;
            esac

            pass "native_code restored to its original setting ($NATIVE_CODE_ORIGINAL)"
            return 0
        fi
    fi

    fail "native_code restoration verification failed (expected: $NATIVE_CODE_ORIGINAL)"
    return 1
}

# Eject only if the drive still contains our exact temporary image.
# Never eject a different or unidentifiable disk.
cleanup_disk()
{
    if [ "$DISK_INSERTED" != yes ]; then
        return 0
    fi

    printf 'CLEANUP: checking %s before ejecting\n' "$DISK_DRIVE"

    disk_state "$DISK_DRIVE" "$HOST_ADF"
    CLEANUP_DISK_STATE=$DISK_STATE

    case "$CLEANUP_DISK_STATE" in
        OURS)
            printf 'CLEANUP: confirmed our test image in %s\n' "$DISK_DRIVE"

            if "$AMBTOOL" disk eject "$DISK_DRIVE" \
                >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
            then
                pass "cleanup eject $DISK_DRIVE"
            else
                fail "cleanup eject $DISK_DRIVE"
                return 1
            fi

            disk_state "$DISK_DRIVE" "$HOST_ADF"

            case "$DISK_STATE" in
                EMPTY)
                    DISK_INSERTED=no
                    pass "cleanup confirms $DISK_DRIVE is empty"
                    return 0
                    ;;
                *)
                    cp "$TMP_DIR/disk.query" "$TMP_DIR/stdout" 2>/dev/null
                    fail "cleanup could not confirm $DISK_DRIVE is empty (state: $DISK_STATE)"
                    return 1
                    ;;
            esac
            ;;

        EMPTY)
            DISK_INSERTED=no
            pass "cleanup confirms $DISK_DRIVE is already empty"
            return 0
            ;;

        OCCUPIED)
            cp "$TMP_DIR/disk.query" "$TMP_DIR/stdout" 2>/dev/null
            fail "cleanup refused to eject $DISK_DRIVE: it no longer reports our test image"
            return 1
            ;;

        NO_DRIVE)
            fail "cleanup cannot eject $DISK_DRIVE: physical drive is no longer present"
            return 1
            ;;

        NOT_LISTED)
            fail "cleanup cannot verify $DISK_DRIVE: drive is not listed"
            return 1
            ;;

        *)
            fail "cleanup cannot verify $DISK_DRIVE (state: $CLEANUP_DISK_STATE)"
            return 1
            ;;
    esac
}

# Delete only a host file which this test run successfully created.
# ambtool delete verifies that the path is absent before returning success.
cleanup_created_host_file()
{
    CLEANUP_PATH=$1
    CLEANUP_DESCRIPTION=$2

    printf 'CLEANUP: removing %s from the Amiberry host: %s\n' \
        "$CLEANUP_DESCRIPTION" "$CLEANUP_PATH"

    if "$AMBTOOL" delete "$CLEANUP_PATH" \
        >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
    then
        pass "removed $CLEANUP_DESCRIPTION from host ($CLEANUP_PATH)"
        return 0
    fi

    fail "could not remove $CLEANUP_DESCRIPTION; host path may remain: $CLEANUP_PATH"
    return 1
}

cleanup()
{
    CLEANUP_STATUS=0

    # Restore host state while native code is still enabled.
    if cleanup_disk; then
        :
    else
        CLEANUP_STATUS=1
    fi

    if [ "$CLIP_SAVED" = yes ]; then
        printf '%s\n' 'CLEANUP: restoring the previous host clipboard'

        if "$AMBTOOL" clip <"$TMP_DIR/clipboard.before" \
            >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
        then
            CLIP_SAVED=no
            pass 'previous host clipboard restored'
        else
            fail 'could not restore the previous host clipboard'
            CLEANUP_STATUS=1
        fi
    fi

    # These files are removed only when their corresponding put
    # operation succeeded during this test run.
    if [ "$HOST_FILE_CREATED" = yes ]; then
        if cleanup_created_host_file "$HOST_FILE" 'transfer test file'; then
            HOST_FILE_CREATED=no
        else
            CLEANUP_STATUS=1
        fi
    fi

    # Never remove the ADF while it might still be mounted.
    if [ "$HOST_ADF_CREATED" = yes ]; then
        if [ "$DISK_INSERTED" = yes ]; then
            fail "preserving host test ADF because $DISK_DRIVE may still contain it; path: $HOST_ADF"
            CLEANUP_STATUS=1
        else
            if cleanup_created_host_file "$HOST_ADF" 'test ADF image'; then
                HOST_ADF_CREATED=no
            else
                CLEANUP_STATUS=1
            fi
        fi
    fi

    # Restore the native_code setting found before the tests.
    if restore_native_code; then
        :
    else
        CLEANUP_STATUS=1
    fi

    if rm -rf "$TMP_DIR" && [ ! -d "$TMP_DIR" ]; then
        pass "removed guest temporary directory $TMP_DIR"
    else
        fail "could not remove guest temporary directory: $TMP_DIR"
        CLEANUP_STATUS=1
    fi

    return "$CLEANUP_STATUS"
}

finish()
{
    FINAL_STATUS=$?
    trap '' 0

    if cleanup; then
        :
    else
        if [ "$FINAL_STATUS" -eq 0 ]; then
            FINAL_STATUS=1
        fi
    fi

    exit "$FINAL_STATUS"
}

umask 077

# S5 directory components are limited to 14 characters. Use a
# one-character prefix plus the process ID, trying alternatives if needed.
TMP_DIR=
for TMP_PREFIX in a b c d e f g h i j; do
    TMP_CANDIDATE=/tmp/${TMP_PREFIX}$$
    if mkdir "$TMP_CANDIDATE" 2>/dev/null; then
        TMP_DIR=$TMP_CANDIDATE
        break
    fi
done

if [ -z "$TMP_DIR" ]; then
    printf 'ERROR: cannot create a short guest temporary directory (last tried: %s)\n' "$TMP_CANDIDATE"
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

# Without root, or without the UAE Board (a real Amiga, or Amiberry
# with uaeboard=disabled), there is nothing to test: one SKIP, status 0.
HOST_TOOLS=yes
if [ "$FAIL_COUNT" -eq 0 ]; then
    if "$AMBTOOL" version >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
        :
    elif grep 'root privileges are required' "$TMP_DIR/stderr" >/dev/null 2>&1; then
        skip 'all tests: ambtool needs root for /dev/mem'
        HOST_TOOLS=no
    elif grep 'UAE Board not found' "$TMP_DIR/stderr" >/dev/null 2>&1; then
        skip 'all tests: no UAE Board (not Amiberry, or uaeboard=disabled)'
        HOST_TOOLS=no
    fi
fi

if [ "$FAIL_COUNT" -eq 0 ] && [ "$HOST_TOOLS" = yes ]; then
    # Version detection and minimum-version gate.
    run_ok 'version detection' "$AMBTOOL" version

    # Verify config list enumerates live configuration entries.
    if "$AMBTOOL" config list >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"; then
        if grep '^cpu_model=' "$TMP_DIR/stdout" >/dev/null 2>&1; then
            if grep '^;' "$TMP_DIR/stdout" >/dev/null 2>&1; then
                fail 'config list includes Amiberry section comments'
            else
                pass 'config list lists current configuration entries'
                pass 'config list omits section comments'
            fi
        else
            fail 'config list output is missing cpu_model'
        fi
    else
        fail 'config list (command returned non-zero)'
    fi

    # Exercise config get and set without changing the effective value.
    if "$AMBTOOL" config get cpu_throttle \
        >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
    then
        CONFIG_VALUE=`sed \
            -e 's/^[^=:]*[=:][  ]*//' \
            -e 's/[  ]*$//' "$TMP_DIR/stdout"`

        if [ -n "$CONFIG_VALUE" ]; then
            pass 'config get cpu_throttle'

            if run_ok 'config set cpu_throttle to its current value' \
                "$AMBTOOL" config set cpu_throttle "$CONFIG_VALUE"
            then
                if "$AMBTOOL" config get cpu_throttle \
                    >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
                then
                    CONFIG_AFTER=`sed \
                        -e 's/^[^=:]*[=:][  ]*//' \
                        -e 's/[  ]*$//' "$TMP_DIR/stdout"`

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

    # Enable native code for host-facing operations.
    if enable_host_code; then

        # Verify the delete command refuses directories.
        run_fail 'delete refuses to remove a host directory' \
            "$AMBTOOL" delete /tmp

        run_fail 'delete refuses a relative host path' \
            "$AMBTOOL" delete ambtool-smoke-relative

        run_fail 'delete reports an absent host file' \
            "$AMBTOOL" delete "${HOST_BASE}.absent"

        # File-transfer tests.
        printf 'ambtool smoke transfer payload A\nsecond line\n' >"$TMP_DIR/source-a"
        printf 'ambtool smoke transfer payload B\000binary-tail\n' >"$TMP_DIR/source-b"

        if run_ok 'put creates a host-side file' \
            "$AMBTOOL" put "$TMP_DIR/source-a" "$HOST_FILE"
        then
            HOST_FILE_CREATED=yes

            if run_ok 'get verifies the uploaded host-side file' \
                "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/uploaded-a"
            then
                if files_equal "$TMP_DIR/source-a" "$TMP_DIR/uploaded-a"; then
                    pass 'put preserves file contents'
                else
                    fail 'put content verification'
                fi
            fi

            run_fail 'put refuses to overwrite without force' \
                "$AMBTOOL" put "$TMP_DIR/source-b" "$HOST_FILE"

            if run_ok 'get verifies failed put left host file unchanged' \
                "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/after-put-refusal"
            then
                if files_equal "$TMP_DIR/source-a" "$TMP_DIR/after-put-refusal"; then
                    pass 'failed put leaves existing host file unchanged'
                else
                    fail 'failed put changed existing host file'
                fi
            fi

            if run_ok 'put force overwrites an existing host file' \
                "$AMBTOOL" put "$TMP_DIR/source-b" "$HOST_FILE" force
            then
                if run_ok 'get downloads the overwritten host-side file' \
                    "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/downloaded"
                then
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
                        "$AMBTOOL" get "$HOST_FILE" "$TMP_DIR/existing" force
                    then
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
        if "$AMBTOOL" clip paste \
            >"$TMP_DIR/clipboard.before" 2>"$TMP_DIR/stderr"
        then
            CLIP_SAVED=yes

            printf '%s' "ambtool clipboard argument test $$" \
                >"$TMP_DIR/clipboard.expected"

            if run_ok 'clip copy from command-line argument' \
                "$AMBTOOL" clip copy "ambtool clipboard argument test $$"
            then
                if "$AMBTOOL" clip paste \
                    >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"
                then
                    if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                        pass 'clip paste returns copied argument'
                    else
                        fail 'clip paste argument content verification'
                    fi
                else
                    fail 'clip paste after argument copy'
                fi
            fi

            printf '%s' "ambtool clipboard direct argument test $$" \
                >"$TMP_DIR/clipboard.expected"

            if run_ok 'clip copies a direct text argument' \
                "$AMBTOOL" clip "ambtool clipboard direct argument test $$"
            then
                if "$AMBTOOL" clip paste \
                    >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"
                then
                    if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                        pass 'clip paste returns the direct text argument'
                    else
                        fail 'clip direct argument content verification'
                    fi
                else
                    fail 'clip paste after direct argument copy'
                fi
            fi

            # Create a NUL byte using /dev/zero.
            printf 'nul-before' >"$TMP_DIR/clipboard.nul"

            if dd if=/dev/zero bs=1 count=1 \
                >>"$TMP_DIR/clipboard.nul" 2>"$TMP_DIR/dd.stderr"
            then
                printf 'nul-after' >>"$TMP_DIR/clipboard.nul"
                NUL_SIZE=`wc -c <"$TMP_DIR/clipboard.nul" | sed 's/ //g'`

                if [ "$NUL_SIZE" = 20 ]; then
                    run_fail 'clip rejects NUL-containing standard input' \
                        "$AMBTOOL" clip <"$TMP_DIR/clipboard.nul"

                    if "$AMBTOOL" clip paste \
                        >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"
                    then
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

            printf 'ambtool clipboard stdin test %s\n' "$$" \
                >"$TMP_DIR/clipboard.expected"

            if run_ok 'clip copies standard input' \
                "$AMBTOOL" clip <"$TMP_DIR/clipboard.expected"
            then
                if "$AMBTOOL" clip paste \
                    >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"
                then
                    if files_equal "$TMP_DIR/clipboard.expected" "$TMP_DIR/clipboard.after"; then
                        pass 'clip paste returns copied standard input'
                    else
                        fail 'clip paste stdin content verification'
                    fi
                else
                    fail 'clip paste after stdin copy'
                fi
            fi

            printf '%s' "ambtool clipboard -c alias $$" \
                >"$TMP_DIR/clipboard.expected"

            if run_ok 'clip -c copy alias' \
                "$AMBTOOL" clip -c "ambtool clipboard -c alias $$"
            then
                if "$AMBTOOL" clip -p \
                    >"$TMP_DIR/clipboard.after" 2>"$TMP_DIR/stderr"
                then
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

        # Disk insertion/ejection: select an empty physical drive automatically.
        if [ -n "$DISK_DRIVE" ]; then
            case "$DISK_DRIVE" in
                DF0|DF1|DF2|DF3)
                    :
                    ;;
                *)
                    fail "invalid AMBTOOL_SMOKE_DISK_DRIVE: $DISK_DRIVE"
                    DISK_DRIVE=
                    ;;
            esac
        fi

        if "$AMBTOOL" disk list \
            >"$TMP_DIR/disk.before" 2>"$TMP_DIR/stderr"
        then
            pass 'disk list before insertion'

            if [ -n "$DISK_DRIVE" ]; then
                awk -v wanted="$DISK_DRIVE" \
                    -v drive="${DISK_DRIVE}:" '
                    $1 == drive && !found {
                        found = 1

                        if ($2 == "(empty)" && NF == 2)
                            print "EMPTY " wanted
                        else if ($2 == "(no" && $3 == "drive)" && NF == 3)
                            print "NO_DRIVE " wanted
                        else
                            print "OCCUPIED " wanted
                    }

                    END {
                        if (!found)
                            print "NOT_LISTED"
                    }
                ' "$TMP_DIR/disk.before" >"$TMP_DIR/disk.scan"
            else
                awk '
                    $1 ~ /^DF[0-3]:$/ && !found {
                        drive = $1
                        sub(/:$/, "", drive)
                        rows++

                        if ($2 == "(empty)" && NF == 2) {
                            print "EMPTY " drive
                            found = 1
                        } else if ($2 == "(no" && $3 == "drive)" && NF == 3) {
                            no_drive++
                        }
                    }

                    END {
                        if (!found) {
                            if (rows == 0)
                                print "UNRECOGNIZED"
                            else if (no_drive == rows)
                                print "NO_DRIVES"
                            else
                                print "NO_EMPTY_DRIVE"
                        }
                    }
                ' "$TMP_DIR/disk.before" >"$TMP_DIR/disk.scan"
            fi

            read DISK_SCAN DISK_DETECTED_DRIVE <"$TMP_DIR/disk.scan"

            case "$DISK_SCAN" in
                EMPTY)
                    DISK_DRIVE=$DISK_DETECTED_DRIVE
                    pass "selected empty physical floppy drive $DISK_DRIVE"

                    if dd if=/dev/zero of="$TMP_DIR/smoke.adf" \
                        bs=512 count=1760 \
                        >"$TMP_DIR/stdout" 2>"$TMP_DIR/stderr"
                    then
                        ADF_SIZE=`wc -c <"$TMP_DIR/smoke.adf" | sed 's/ //g'`

                        if [ "$ADF_SIZE" = 901120 ]; then
                            pass 'created 901120-byte test ADF image'

                            if run_ok 'put creates temporary ADF image on host' \
                                "$AMBTOOL" put "$TMP_DIR/smoke.adf" "$HOST_ADF"
                            then
                                HOST_ADF_CREATED=yes

                                # Recheck the drive immediately before insertion.
                                disk_state "$DISK_DRIVE" ""

                                case "$DISK_STATE" in
                                    EMPTY)
                                        pass "$DISK_DRIVE remains empty before insertion"

                                        # Set this before insertion so cleanup can
                                        # inspect the drive even if insertion returns
                                        # an error after partially succeeding.
                                        DISK_INSERTED=yes

                                        if run_ok "disk insert $DISK_DRIVE" \
                                            "$AMBTOOL" disk insert "$DISK_DRIVE" "$HOST_ADF"
                                        then
                                            disk_state "$DISK_DRIVE" "$HOST_ADF"

                                            case "$DISK_STATE" in
                                                OURS)
                                                    pass "disk list confirms our ADF in $DISK_DRIVE"

                                                    # Verify identity again before eject.
                                                    disk_state "$DISK_DRIVE" "$HOST_ADF"

                                                    if [ "$DISK_STATE" = OURS ]; then
                                                        if run_ok "disk eject $DISK_DRIVE" \
                                                            "$AMBTOOL" disk eject "$DISK_DRIVE"
                                                        then
                                                            disk_state "$DISK_DRIVE" "$HOST_ADF"

                                                            if [ "$DISK_STATE" = EMPTY ]; then
                                                                DISK_INSERTED=no
                                                                pass "$DISK_DRIVE is empty after ejection"
                                                            else
                                                                cp "$TMP_DIR/disk.query" "$TMP_DIR/stdout" 2>/dev/null
                                                                fail "$DISK_DRIVE did not become empty after ejection (state: $DISK_STATE)"
                                                            fi
                                                        fi
                                                    else
                                                        cp "$TMP_DIR/disk.query" "$TMP_DIR/stdout" 2>/dev/null
                                                        fail "refusing to eject $DISK_DRIVE: test image identity changed (state: $DISK_STATE)"
                                                    fi
                                                    ;;

                                                *)
                                                    cp "$TMP_DIR/disk.query" "$TMP_DIR/stdout" 2>/dev/null
                                                    fail "disk insert could not be verified (state: $DISK_STATE)"
                                                    ;;
                                            esac
                                        fi
                                        ;;

                                    *)
                                        cp "$TMP_DIR/disk.query" "$TMP_DIR/stdout" 2>/dev/null
                                        skip "$DISK_DRIVE changed before insertion (state: $DISK_STATE); left untouched"
                                        ;;
                                esac
                            fi
                        else
                            fail "test ADF has unexpected size: $ADF_SIZE (expected 901120)"
                        fi
                    else
                        fail 'create test ADF image'
                    fi
                    ;;

                NO_DRIVE)
                    skip "floppy drive $DISK_DETECTED_DRIVE reports no physical drive"
                    ;;

                OCCUPIED)
                    skip "floppy drive $DISK_DRIVE is occupied; existing disk left untouched"
                    ;;

                NOT_LISTED)
                    skip "requested floppy drive $DISK_DRIVE is not listed"
                    ;;

                NO_DRIVES)
                    skip 'no physical floppy drives detected'
                    ;;

                NO_EMPTY_DRIVE)
                    skip 'no empty physical floppy drive; existing disks left untouched'
                    ;;

                UNRECOGNIZED)
                    fail 'could not interpret floppy drive list output'
                    cp "$TMP_DIR/disk.before" "$TMP_DIR/stdout"
                    ;;

                *)
                    fail "unexpected floppy drive detection result: $DISK_SCAN"
                    ;;
            esac
        else
            fail 'disk list before insertion'
        fi
    else
        skip 'file-transfer tests: native_code could not be enabled'
        skip 'clipboard tests: native_code could not be enabled'
        skip 'disk insertion/ejection: native_code could not be enabled'
    fi

    # Disk listing is also tested independently as a read-only operation.
    run_ok 'disk defaults to list' "$AMBTOOL" disk
    run_ok 'disk list' "$AMBTOOL" disk list
fi

# Restore the clipboard, safely eject our image if it remains mounted,
# and restore native_code to its original setting before the final summary.
trap '' 0

if cleanup; then
    :
else
    :
fi

printf '\nSummary: %s passed, %s failed, %s skipped\n' \
    "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"

if [ "$FAIL_COUNT" -eq 0 ]; then
    FINAL_STATUS=0
    printf 'RES smoke PASS\n'
else
    FINAL_STATUS=1
    printf 'RES smoke FAIL %s\n' "$FAIL_COUNT"
fi

printf 'Smoke test exit status: %s\n' "$FINAL_STATUS"
exit "$FINAL_STATUS"
