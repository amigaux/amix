# build.sh -- AMIX hooks for olha.


# The upstream Makefile assigns CC and CFLAGS normally; framework command-line
# values override them. GCC 14's default gnu17 mode is intentional: it keeps
# AMIX's normal POSIX declarations visible without strict ANSI/C99 mode.
EXTRA_CFLAGS="-Wall -Wextra -Werror -O2 -Isrc -MMD -MP"

make_args()
{
    echo V=1
}

post_build()
{
    [ -s "$TREE/olha" ] || {
        echo "[FAIL] olha executable was not produced" >&2
        return 1
    }

    [ -x "$TREE/olha" ] || chmod 0755 "$TREE/olha" || return 1
    echo "  built olha: $(wc -c < "$TREE/olha") bytes"
}

stage()
{
    b="$DEST$PREFIX"

    mkdir -p "$b/bin" "$b/doc/$NAME" || return 1

    cp "$TREE/olha" "$b/bin/olha" || return 1
    ln -s /opt/amix/bin/olha "$b/bin/lha" || return 1
    cp "$TREE/LICENSE" "$b/doc/$NAME/LICENSE" || return 1
    cp "$TREE/README.md" "$b/doc/$NAME/README.md" || return 1

    chmod 0755 "$b/bin/olha" || return 1
    chmod 0644 "$b/doc/$NAME/LICENSE" "$b/doc/$NAME/README.md" || return 1

    . "$HERE/../tools/manpages.sh" || return 1
    amix_man "$HERE/man/olha.1" 1 || return 1
    amix_man_alias lha 1 olha || return 1
    amix_man_whatis || return 1
}
