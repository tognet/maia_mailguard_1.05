#!/bin/sh
# warnings.sh PLATFORM KIND:FILE...: the warnings in an install's output and
# reports, each checked against tests/expected-warnings.txt. One that is not
# listed there is a failed check: a warning is a problem until someone has
# looked at it and written down why it is all right.
#
# PLATFORM is the installer or system the test runs on (debian-13,
# freebsd-15.1, openbsd-7.9, netbsd-11.1...), matched against the list's
# first column. Each FILE is read as KIND says:
#   install, upgrade  the installer's or the upgrade's output: its warning:
#                     and error: lines, and lines from the programs it runs
#                     that warn, say something failed, is deprecated, missing
#                     or not installed, or that cannot be done
#   configtest.pl     configtest.pl's output: rows whose result is not OK
#                     or PASSED
#   configtest.php    admin/configtest.php's page as fetched: rows that say
#                     SKIPPED or FAILED, and what PHP printed into the page
#   maillog           the mail log while the test ran (journalctl's output
#                     on Linux): maiad's lines that warn or report trouble,
#                     an error or a failure, and Postfix's warning:, error:,
#                     fatal: and panic: lines
# It prints each warning, with its reason when it is expected, and the lines
# that follow one that is not in the installer's or the upgrade's output. It
# exits 1 when one is not expected, 0 otherwise.
#
# tests/expected-warnings.txt: one warning a line, four fields separated by
# a tab: the platforms (comma-separated shell patterns: *, netbsd-*,
# debian-13), the kind (or *), an extended regular expression the line has to
# match, and why it is expected. Lines starting with # are comments.
cd "$(dirname "$0")/.." || exit 2
platform=$1
shift
list=tests/expected-warnings.txt
tmp=$(mktemp -d /tmp/warnings.XXXXXX) || exit 2
trap 'rm -rf "$tmp"' EXIT

# A word as a whole: not part of a package's or a file's name
# (perl-encoding-warnings, Directive.Deprecated.txt)
b='(^|[^-/._A-Za-z0-9])'
e='([^-/._A-Za-z0-9]|$)'
n=0
for arg in "$@"; do
  kind=${arg%%:*}
  file=${arg#*:}
  [ -s "$file" ] || continue
  n=$((n + 1))
  # the file without terminal colours, kept for the lines that follow a
  # warning
  copy=$tmp/$n
  tr -d '\033\r' <"$file" | sed 's/\[[0-9;]*m//g' >"$copy"
  case "$kind" in
  install|upgrade)
    grep -E -e '^(warning|error|fatal):' -e '^E: ' \
        -e "$b([Ww]arn(ing|ings|ed)?|WARN(ING|INGS)?)$e" \
        -e "$b([Dd]eprecated|DEPRECATED)$e" \
        -e "$b([Ee]rror|ERROR)s?:" -e "$b([Ff]ailed|FAILED|[Ff]atal|FATAL|[Pp]anic)$e" \
        -e '[Nn]ot (installed|found|available)' -e 'command not found' \
        -e "[Cc]an't (locate|connect|open|find)" -e "$b[Cc]annot$e" \
        -e '[Nn]o such file' -e '[Pp]ermission denied' -e 'unmet' -e 'partial install' "$copy" \
      | grep -v -E -e '^ok:' -e '^==>' -e '^(ok|skip|FAIL) +- ' \
          -e 'warnings: 0, errors: 0$' -e 'is not installed, so not removed$'
    ;;
  configtest.pl)
    awk -F' : ' 'NF >= 2 { r = $NF; sub(/^ +/, "", r); if (r !~ /^(OK|PASSED)/) print }' "$copy"
    ;;
  configtest.php)
    # a row a line ("gd graphics library | SKIPPED: ..."), and what PHP
    # printed into the page (Warning:, Deprecated:, Notice:)
    tr '\n' ' ' <"$copy" | awk '{
      n = split($0, row, /<\/?[Tt][Rr][^>]*>|<[Bb][Rr][^>]*>|<\/?[Tt][Aa][Bb][Ll][Ee][^>]*>/)
      for (i = 1; i <= n; i++) {
        r = row[i]
        gsub(/<\/[Tt][Dd]>/, " | ", r)
        gsub(/<[^>]*>/, "", r)
        gsub(/&nbsp;/, " ", r)
        gsub(/[ \t]+/, " ", r)
        sub(/[ |]+$/, "", r)
        print r
      }
    }' | grep -E -e 'SKIPPED|FAILED|(Warning|Deprecated|Notice|Fatal error|Parse error):'
    ;;
  maillog)
    # maiad's "extra modules loaded" line, and its parts ("..." lines),
    # name modules such as XML/LibXML/Error.pm
    sed -n -E 's/^.*[ /](maiad|postfix\/[a-z0-9_-]+)\[[0-9]+\]: (\([0-9-]+\) )?/\1: /p' "$copy" \
      | grep -v -E -e '^maiad: (extra modules loaded|\.\.\.)' \
      | grep -i -E -e '^maiad: .*(warn|trouble|error|fail|panic|died|fatal)' \
          -e '^postfix/[^:]*: (warning|error|fatal|panic):'
    ;;
  *)
    echo "warnings.sh: $kind: not a kind of file it reads" >&2
    exit 2
    ;;
  esac | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | cut -c1-300 \
    | sed "s|^|$kind	$copy	|"
done | sort -t '	' -k1,1 -k3 -u >"$tmp/found"

# each warning against the list
awk -F'\t' -v platform="$platform" -v context="$tmp/context" '
  function glob_matches(globs, name,    n, i, g, parts) {
    n = split(globs, parts, ",")
    for (i = 1; i <= n; i++) {
      g = parts[i]
      gsub(/^ +| +$/, "", g)
      gsub(/\./, "\\.", g)
      gsub(/\*/, ".*", g)
      gsub(/\?/, ".", g)
      if (name ~ ("^" g "$")) return 1
    }
    return 0
  }
  FILENAME == ARGV[1] {
    if ($0 ~ /^#/ || $0 ~ /^[[:space:]]*$/ || NF < 4) next
    if (!glob_matches($1, platform)) next
    n++; ekind[n] = $2; ere[n] = $3; why[n] = $4
    next
  }
  {
    kind = $1
    line = substr($0, length($1) + length($2) + 3)
    reason = ""
    for (i = 1; i <= n; i++)
      if ((ekind[i] == "*" || ekind[i] == kind) && line ~ ere[i]) { reason = why[i]; break }
    if (reason != "") {
      printf "ok   - expected warning (%s), %s: %s\n", reason, kind, line
    } else {
      printf "FAIL - warning, %s: %s\n", kind, line
      if (kind == "install" || kind == "upgrade") print $2 "\t" line > context
      bad++
    }
  }
  END {
    if (bad) printf "%d warning(s) not in tests/expected-warnings.txt: look at each, then fix it or list it there with why it is all right\n", bad
    exit bad ? 1 : 0
  }' "$list" "$tmp/found"
status=$?

# the lines that follow each unexpected warning in the installer's or the
# upgrade's output, where the rest of what it says often is
if [ -s "$tmp/context" ]; then
  echo "--- the lines after each, in the installer's or the upgrade's output"
  while IFS='	' read -r copy line; do
    at=$(grep -n -F -- "$(printf '%s' "$line" | cut -c1-120)" "$copy" | head -n 1 | cut -d: -f1)
    [ -n "$at" ] || continue
    echo "=> $line"
    sed -n "$((at + 1)),$((at + 3))p" "$copy" | cut -c1-200 | sed 's/^/      | /'
  done <"$tmp/context"
fi
exit $status
