#!/bin/sh
# test-lint.sh -- checks over the files base ships to the box: the source of
# each put and cp in pkg/*/build.sh, less the man pages and documents.
#
#   sh userland/base/test-lint.sh [awk]   (default awk)
#
# mkdir -p: the stock mkdir -p exits 2, "File exists", on a directory that is
# already there, so a script that runs twice breaks. Each mkdir -p stands
# behind [ -d <dir> ] || for the same <dir>, one directory a call. A line
# that is meant to differ carries the marker "# lint: mkdir-p".
#
# trap ... 0: the stock sh exits with an EXIT trap's last status, not the
# one exit was given (exit 3 under trap "true" 0 gives 0), and the trap sees
# $? as 0, so a script that cleans up in one loses every failing status.
# Clean up in a function that ends with exit $1 instead. The marker for a
# line that is meant to differ: "# lint: trap-0".
#
# : > file: the stock sh empties the file only the first time that command
# runs; run again, in a function or a loop, it leaves what is there. Empty a
# file with echo, cp /dev/null or a plain > file. The marker: "# lint: colon".
#
# "...`... "a^b" ...`...": in a command substitution inside a double-quoted
# string, the stock sh takes an inner double quote as the end of the outer
# string, so what the inner quotes hold is not quoted at all; and ^ is its
# old word for |. "`cat "$f"`" still works; "`sed -n "s/^x *//p"`" runs a
# pipe into a command named after x. bash and dash quote it as meant, so a
# host test does not see it. Flagged: an inner double-quoted string holding
# ^ | & ; ( ) < > * ? [ or a blank. Put the substitution's result in a
# variable first. The marker: "# lint: nested-quote".
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
AWK=${1:-awk}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-lint.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
same() { [ "$2" = "$3" ] && ok || bad "$1: want [$2] got [$3]"; }
expect() { case "$3" in *"$2"*) ok ;; *) bad "$1: want [$2] got [$3]" ;; esac; }

# shipped: one source path a line, relative to userland/base
shipped() {
	cat "$here"/pkg/*/build.sh | $AWK '
	$1 == "put" && NF >= 4 { s = $3; d = $4 }
	$1 == "cp" && NF >= 3 { s = $2; d = $3 }
	$1 == "put" || $1 == "cp" {
		gsub(/"/, "", s)
		gsub(/"/, "", d)
		if (d !~ /\/opt\/amix\/(man|doc)\//)
			print s
	}' | sort -u
}

# lint_mkdir <file>: "<file>:<line>: <text>" for each mkdir -p out of rule
lint_mkdir() {
	$AWK -v f="$1" '
	/^[ \t]*#/ { next }
	index($0, "# lint: mkdir-p") { next }
	{
		line = $0
		pre = ""
		while ((i = index(line, "mkdir -p")) > 0) {
			pre = pre substr(line, 1, i - 1)
			rest = substr(line, i + 8)
			line = rest
			sub(/^[ \t]+/, "", rest)
			arg = rest
			sub(/[ \t;|&)}].*$/, "", arg)
			after = substr(rest, length(arg) + 1)
			sub(/^[ \t]+/, "", after)
			g = "[ -d " arg " ] || "
			guarded = arg != "" && length(pre) >= length(g) && \
			    substr(pre, length(pre) - length(g) + 1) == g
			one = after == "" || after ~ /^([0-9]?>|\|\||&&|;|\)|\})/
			if (!guarded || !one) {
				print f ":" NR ": " $0
				next
			}
			pre = pre "mkdir -p"
		}
	}' "$1"
}

# lint_trap <file>: "<file>:<line>: <text>" for each EXIT trap
lint_trap() {
	$AWK -v f="$1" '
	/^[ \t]*#/ { next }
	index($0, "# lint: trap-0") { next }
	/(^|[;&|])[ \t]*trap[ \t].*[ \t](0|EXIT)([ \t]|$)/ { print f ":" NR ": " $0 }' "$1"
}

# lint_colon <file>: "<file>:<line>: <text>" for each : > file
lint_colon() {
	$AWK -v f="$1" '
	/^[ \t]*#/ { next }
	index($0, "# lint: colon") { next }
	/(^|[;&|({])[ \t]*:[ \t]*[0-9]?>([^>&]|$)/ ||
	/(^|[ \t])(then|do|else)[ \t]+:[ \t]*[0-9]?>([^>&]|$)/ { print f ":" NR ": " $0 }' "$1"
}

# lint_nestq <file>: "<file>:<line>: <text>" for each double-quoted string
# with a character the stock sh would then take unquoted, inside a
# backquoted command inside a double-quoted string, on one line
lint_nestq() {
	$AWK -v f="$1" '
	/^[ \t]*#/ { next }
	index($0, "# lint: nested-quote") { next }
	{
		dq = 0; bq = 0; bqdq = 0; n = length($0)
		for (i = 1; i <= n; i++) {
			c = substr($0, i, 1)
			if (c == "\\") { i++; continue }
			if (bq) {
				if (c == "`") bq = 0
				else if (c == "\047") { j = index(substr($0, i + 1), "\047"); if (!j) break; i += j }
				else if (c == "\"" && bqdq) {
					j = index(substr($0, i + 1), "\"")
					if (!j) break
					if (substr($0, i + 1, j - 1) ~ /[\^|&;()<>*?[ \t]/) { print f ":" NR ": " $0; break }
					i += j
				}
				continue
			}
			if (dq) {
				if (c == "\"") dq = 0
				else if (c == "`") { bq = 1; bqdq = 1 }
				continue
			}
			if (c == "\047") { j = index(substr($0, i + 1), "\047"); if (!j) break; i += j; continue }
			if (c == "#" && (i == 1 || substr($0, i - 1, 1) ~ /[ \t;]/)) break
			if (c == "\"") dq = 1
			else if (c == "`") { bq = 1; bqdq = 0 }
		}
	}' "$1"
}

# --- the rule itself, on lines made for it
cat > "$T/sample" <<'EOF'
[ -d "$d" ] || mkdir -p "$d"
[ -d "$RC_BGLOG" ] || mkdir -p "$RC_BGLOG" 2>/dev/null
[ -d "$d" ] || mkdir -p "$d" || exit 1
	# a comment: mkdir -p "$x" is fine here
mkdir -p "$a"
[ -d "$a" ] || mkdir -p "$b"
[ -d "$a" ] || mkdir -p "$a" "$b"
mkdir -p "$TMPD"   # lint: mkdir-p (made fresh by the line before)
x=1; mkdir -p /var/x; y=2
EOF
o=$(lint_mkdir "$T/sample")
same "rule: the flagged lines" "$T/sample:5: mkdir -p \"\$a\"
$T/sample:6: [ -d \"\$a\" ] || mkdir -p \"\$b\"
$T/sample:7: [ -d \"\$a\" ] || mkdir -p \"\$a\" \"\$b\"
$T/sample:9: x=1; mkdir -p /var/x; y=2" "$o"

cat > "$T/traps" <<'EOF'
trap 'rm -f "$t"' 0
	trap finish 0 1 2
trap 'finish 1' 1 2 15
trap '' 1
x=1; trap "echo bye" EXIT
trap 'rm -f "$t"' 0   # lint: trap-0 (nothing fails after it)
# trap 'x' 0 in a comment
EOF
o=$(lint_trap "$T/traps")
same "rule: the EXIT traps flagged" "$T/traps:1: trap 'rm -f \"\$t\"' 0
$T/traps:2: 	trap finish 0 1 2
$T/traps:5: x=1; trap \"echo bye\" EXIT" "$o"

cat > "$T/colons" <<'EOF'
: > "$f"
	x=1; : >$f
[ -f a ] && : > a
for i in 1 2; do : > "$i"; done
if true; then : > b; fi
: >> "$f"
: ${x:=1}
case $a in *:*) echo > "$f" ;; esac
echo "a: > b"
: > "$f"   # lint: colon (runs once)
# : > x in a comment
EOF
o=$(lint_colon "$T/colons")
same "rule: : > flagged" "$T/colons:1: : > \"\$f\"
$T/colons:2: 	x=1; : >\$f
$T/colons:3: [ -f a ] && : > a
$T/colons:4: for i in 1 2; do : > \"\$i\"; done
$T/colons:5: if true; then : > b; fi" "$o"

cat > "$T/nestq" <<'EOF'
rc_log display "start $dm: `$XSTART -n -$dm 2>&1 | sed -n "s/^$dm *//p"`"
note "useradd $U rc $?: `grep "^$U:" /etc/passwd`"
[ "`cat "$IF_STATE/ifup.primary" 2>/dev/null`" = "$1" ]
c="$c `wc -c < "$F" | tr -d ' '`"
note "shadow: `egrep "($U|uy):" /etc/shadow`"
say "cards: `disp_cards | tr '\012' ' '`"
x=`sed -n "s/^$dm *//p" f`; rc_log display "start $dm: $x"
echo "a \`b \"c\" d\` e"
say "it: `echo \"q\"`"
y="`echo "z"`"   # lint: nested-quote (tested on the box)
# "`a "b"`" in a comment
echo 'single "`x "y"`"'
EOF
o=$(lint_nestq "$T/nestq")
same "rule: nested quotes flagged" "$T/nestq:1: rc_log display \"start \$dm: \`\$XSTART -n -\$dm 2>&1 | sed -n \"s/^\$dm *//p\"\`\"
$T/nestq:2: note \"useradd \$U rc \$?: \`grep \"^\$U:\" /etc/passwd\`\"
$T/nestq:5: note \"shadow: \`egrep \"(\$U|uy):\" /etc/shadow\`\"" "$o"

# --- the shipped set: the box's scripts are in it, the man pages are not
s=$(shipped)
for f in net/ifup net/ifdown net/ifup.subr net/inetinit net/dhcpc-hook rc/rc.subr \
    rc/devnodes rc/swap syslog/syslogd display/xstart display/display.subr man/man.sh; do
	expect "shipped: $f" "$f" "$s"
done
case "$s" in *.1m*|*LICENSE*) bad "shipped: a man page or licence in [$s]" ;; *) ok ;; esac

# --- every shipped file
n=0
for f in $s
do
	[ -f "$here/$f" ] || continue
	n=$((n + 1))
	o=$(lint_mkdir "$here/$f")
	same "mkdir -p behind [ -d ]: $f" "" "$o"
	o=$(lint_trap "$here/$f")
	same "no EXIT trap: $f" "" "$o"
	o=$(lint_colon "$here/$f")
	same "no : > file: $f" "" "$o"
	o=$(lint_nestq "$here/$f")
	same "no nested double quote: $f" "" "$o"
done
[ "$n" -ge 12 ] && ok || bad "only $n shipped files found"

echo "test-lint: $pass passed, $fail failed ($n files, $AWK)"
[ "$fail" -eq 0 ]
