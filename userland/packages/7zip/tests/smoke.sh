#!/bin/sh
#
# 7-Zip AMIX format smoke test.
#
# Creates a 100 KiB random input file and tests every format for which
# upstream 7-Zip supports both packing and unpacking.
#
# Extract-only formats can be tested using fixtures arranged as:
#   tests/fixtures/<format>/<archive-file>
#
# Usage:
#   sh tests/smoke.sh
#
# Override:
#   SEVENZIP=/path/to/7zip
#   SEVENZIP_FIXTURES=/path/to/fixtures

BIN=${SEVENZIP:-/opt/amix/bin/7zip}
SCRIPT_DIR=`dirname "$0"`
FIXTURES=${SEVENZIP_FIXTURES:-"$SCRIPT_DIR/fixtures"}

PASS=0
FAIL=0
SKIP=0

WORK=/tmp/7zip-smoke-$$

pass() {
    PASS=`expr "$PASS" + 1`
    echo "PASS: $1"
}

fail() {
    FAIL=`expr "$FAIL" + 1`
    echo "FAIL: $1"
}

skip() {
    SKIP=`expr "$SKIP" + 1`
    echo "SKIP: $1"
}

compare_single_extracted_file() {
    EXTRACT_DIR=$1
    ORIGINAL=$2
    FILE_LIST=$3

    find "$EXTRACT_DIR" -type f -print > "$FILE_LIST" || {
        echo "[compare] find failed for $EXTRACT_DIR"
        return 1
    }

    FILE_COUNT=`wc -l < "$FILE_LIST"`

    if [ "$FILE_COUNT" -ne 1 ]; then
        echo "[compare] expected exactly one extracted file; found $FILE_COUNT"
        if [ -s "$FILE_LIST" ]; then
            echo "[compare] extracted files:"
            cat "$FILE_LIST"
        fi
        return 1
    fi

    CANDIDATE=`sed -n '1p' "$FILE_LIST"`

    if [ -z "$CANDIDATE" ]; then
        echo "[compare] extracted file list was empty"
        return 1
    fi

    if cmp "$ORIGINAL" "$CANDIDATE" >/dev/null 2>&1; then
        echo "[compare] byte-for-byte match: $CANDIDATE"
        return 0
    fi

    echo "[compare] extracted file differs from input"
    echo "[compare] source: $ORIGINAL"
    echo "[compare] extracted: $CANDIDATE"
    echo "[compare] source size:"
    wc -c "$ORIGINAL"
    echo "[compare] extracted size:"
    wc -c "$CANDIDATE"
    return 1
}

roundtrip_format() {
    NAME=$1
    TYPE=$2
    EXT=$3

    ARCHIVE="$WORK/$NAME.$EXT"
    OUT="$WORK/extract-$NAME"
    TESTLOG="$WORK/$NAME.log"

    echo
    echo "=== $NAME ($TYPE) ==="

    mkdir "$OUT" || {
        fail "$NAME: cannot create extraction directory"
        return
    }

    (
        cd "$WORK" &&
        "$BIN" a "-t$TYPE" "$ARCHIVE" input.bin &&
        [ -s "$ARCHIVE" ] &&
        "$BIN" t "-t$TYPE" "$ARCHIVE" &&
        "$BIN" x -y "-t$TYPE" "-o$OUT" "$ARCHIVE" &&
        compare_single_extracted_file "$OUT" "$WORK/input.bin" "$WORK/$NAME.files"
    ) > "$TESTLOG" 2>&1

    RC=$?

    if [ "$RC" -eq 0 ]; then
        pass "$NAME: create, test, extract and compare"
    else
        fail "$NAME: operation failed (status $RC)"
        echo "--- $TESTLOG ---"
        cat "$TESTLOG"
    fi
}

extract_fixture() {
    FORMAT=$1
    FIXTURE=$2
    BASE=${FIXTURE##*/}
    OUT="$WORK/fixture-$FORMAT-$BASE"
    TESTLOG="$WORK/fixture-$FORMAT-$BASE.log"

    echo
    echo "=== Extract-only fixture: $FORMAT / $BASE ==="

    mkdir "$OUT" || {
        fail "$FORMAT/$BASE: cannot create extraction directory"
        return
    }

    (
        "$BIN" t "-t$FORMAT" "$FIXTURE" &&
        "$BIN" x -y "-t$FORMAT" "-o$OUT" "$FIXTURE" &&
        find "$OUT" -type f -print | grep . >/dev/null
    ) > "$TESTLOG" 2>&1

    RC=$?

    if [ "$RC" -eq 0 ]; then
        pass "$FORMAT/$BASE: test and extract"
    else
        fail "$FORMAT/$BASE: extraction failed (status $RC)"
        echo "--- $TESTLOG ---"
        cat "$TESTLOG"
    fi
}

main() {
    echo "=== 7-Zip AMIX format smoke test ==="
    echo "Binary: $BIN"

    if [ -x "$BIN" ]; then
        :
    else
        echo "FAIL: 7-Zip executable not found or not executable: $BIN"
        return 1
    fi

    mkdir "$WORK" || {
        echo "FAIL: cannot create working directory: $WORK"
        return 1
    }

    echo "Working directory: $WORK"

    echo
    echo "=== Generate random test input ==="

    dd if=/dev/urandom of="$WORK/input.bin" bs=1024 count=100 2>/dev/null
    RC=$?

    if [ "$RC" -ne 0 ]; then
        echo "FAIL: could not generate random test input"
        return 1
    fi

    SIZE=`wc -c < "$WORK/input.bin"`

    if [ "$SIZE" -ne 102400 ]; then
        echo "FAIL: expected 102400 bytes, generated $SIZE"
        return 1
    fi

    echo "Generated input.bin: $SIZE bytes"

    echo
    echo "=== Packing and unpacking formats ==="

    roundtrip_format 7z 7z 7z
    roundtrip_format xz xz xz
    roundtrip_format bzip2 bzip2 bz2
    roundtrip_format gzip gzip gz
    roundtrip_format tar tar tar
    roundtrip_format zip zip zip
    roundtrip_format wim wim wim

    echo
    echo "=== Extraction-only formats ==="
    echo "Fixture directory: $FIXTURES"

    for FORMAT in \
        apfs ar arj cab chm cpio cramfs dmg ext fat gpt hfs ihex \
        iso lzh lzma mbr msi nsis ntfs qcow2 rar rpm squashfs \
        udf uefi vdi vhd vhdx vmdk xar z
    do
        FOUND=0

        for FIXTURE in "$FIXTURES/$FORMAT"/*
        do
            [ -f "$FIXTURE" ] || continue
            FOUND=1
            extract_fixture "$FORMAT" "$FIXTURE"
        done

        if [ "$FOUND" -eq 0 ]; then
            skip "$FORMAT: no extraction fixture supplied"
        fi
    done

    echo
    echo "=== Results ==="
    echo "Passed:  $PASS"
    echo "Failed:  $FAIL"
    echo "Skipped: $SKIP"
    echo "Input:   $WORK/input.bin"
    echo "Logs:    $WORK"

    if [ "$FAIL" -eq 0 ]; then
        echo
        echo "7-Zip smoke test completed without failures."
        return 0
    fi

    echo
    echo "7-Zip smoke test FAILED."
    return 1
}

main "$@"
