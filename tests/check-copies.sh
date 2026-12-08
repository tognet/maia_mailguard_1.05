#!/bin/bash
# Checks that the copies of maiad and of Maia's scripts kept for each
# platform say the same thing.
#
# maiad and the scripts in maia_scripts/ exist in several copies:
#
#   linux/maiad           files/maiad           freebsd/sbin/maiad
#   maia_scripts/*        linux/maia_scripts/*  freebsd/maia_scripts/*
#   freebsd/sbin/configtest.pl (a copy of freebsd/maia_scripts/configtest.pl)
#
# A fix made to one copy has to be made to the others. This script finds
# the copies that differ. Before comparing, it maps what is meant to
# differ between Linux and FreeBSD:
#
#   #!/usr/local/bin/perl             -> #!/usr/bin/perl   (first line only)
#   /usr/local/etc/maia-mailguard     -> /etc/maia
#   /usr/local/share/maia-mailguard   -> /var/lib/maia
#
# and leaves out the lines listed in platform_only below. Any other
# difference, and any script missing from a platform's folder or found
# only there, makes it fail.
#
# The configuration templates (linux/cfg_tpl and the FreeBSD ones) are not
# compared: they differ between the platforms by design. Neither is
# files/maiad-ol, an old variant kept for an obsolete installer.
#
# Run from anywhere in the source tree:
#
#   tests/check-copies.sh
set -u

cd "$(dirname "$0")/.." || exit 2

failures=0
checked=0
ok()   { echo "ok   - $*"; checked=$((checked + 1)); }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); checked=$((checked + 1)); }

# Lines that only one platform's copy has, on purpose: "file|line", with the
# whole line exactly as it is in the file. The line is left out of that copy
# before comparing. If it is no longer in the file, the check fails, so that
# an entry here does not outlive its reason.
platform_only=(
    # FreeBSD's SpamAssassin package keeps its rules in /var/db/spamassassin.
    'freebsd/maia_scripts/load-sa-rules.pl|        "/var/db/spamassassin/%%VERSION%%",'
)

# normalise FILE: the file, with the platform differences mapped and the
# platform_only lines left out.
normalise() {
    local file=$1 entry
    local -a drop=()
    for entry in "${platform_only[@]}"; do
        [ "${entry%%|*}" = "$file" ] && drop+=(-e "${entry#*|}")
    done
    sed -e '1s|^#!/usr/local/bin/perl|#!/usr/bin/perl|' \
        -e 's|/usr/local/etc/maia-mailguard|/etc/maia|g' \
        -e 's|/usr/local/share/maia-mailguard|/var/lib/maia|g' "$file" |
        if [ ${#drop[@]} -gt 0 ]; then grep -v -x -F "${drop[@]}"; else cat; fi
}

# same REFERENCE COPY: the two files say the same thing.
same() {
    local reference=$1 copy=$2 diffs
    if [ ! -f "$copy" ]; then
        fail "$copy is missing (a copy of $reference)"
        return
    fi
    if diffs=$(diff -u --label "$reference" --label "$copy" \
                    <(normalise "$reference") <(normalise "$copy")); then
        ok "$copy matches $reference"
    else
        fail "$copy differs from $reference:"
        echo "$diffs" | sed 's/^/    /'
    fi
}

echo "=== maiad"
same linux/maiad files/maiad
same linux/maiad freebsd/sbin/maiad

echo
echo "=== scripts"
for script in maia_scripts/*; do
    [ -f "$script" ] || continue
    name=${script#maia_scripts/}
    same "$script" "linux/maia_scripts/$name"
    same "$script" "freebsd/maia_scripts/$name"
done
for platform in linux freebsd; do
    for script in "$platform"/maia_scripts/*; do
        [ -f "$script" ] || continue
        name=${script#"$platform"/maia_scripts/}
        [ -f "maia_scripts/$name" ] \
            || fail "$script has no counterpart in maia_scripts/"
    done
done
same freebsd/maia_scripts/configtest.pl freebsd/sbin/configtest.pl

echo
echo "=== lines only one platform has"
for entry in "${platform_only[@]}"; do
    file=${entry%%|*}
    line=${entry#*|}
    if grep -q -x -F -e "$line" "$file" 2>/dev/null; then
        ok "$file has its own line: ${line#"${line%%[! ]*}"}"
    else
        fail "$file no longer has the line listed for it in platform_only: ${line#"${line%%[! ]*}"}"
    fi
done

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures of $checked checks failed"
    exit 1
fi
echo "all $checked checks passed"
