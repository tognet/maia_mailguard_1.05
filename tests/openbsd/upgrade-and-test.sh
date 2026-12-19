#!/bin/sh
# Installs Maia Mailguard on this OpenBSD system (tests/openbsd/install-and-
# test.sh), changes it as a site would, and runs the installer again: it
# has to upgrade the install it finds (upgrade/maia-upgrade.sh), keep what
# the site changed, put back what is missing, and leave an install that
# works; then rollback.sh has to put the install back as it was.
#
# There is no earlier Maia for OpenBSD to upgrade from: the upgrade here is
# of this version, as a host would get one from a newer source tree.
#
# For a fresh system that is thrown away afterwards, as root, from the top
# of the source tree:
#
#   sh tests/openbsd/upgrade-and-test.sh
set -u

failures=0
ok()   { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
note() { echo; echo "=== $*"; }
backups() { ls -d /var/backups/maia-upgrade-* 2>/dev/null | wc -l | tr -d ' '; }
installer=installers/openbsd.sh
templates=/var/lib/maia/templates
scripts=/var/lib/maia/scripts
web=/var/www/maia
theme_file=themes/ocean_surf/templates/login.tpl

[ "$(id -u)" = 0 ] || { echo "run this as root" >&2; exit 2; }
[ -f "$installer" ] || { echo "run this from the top of the source tree" >&2; exit 2; }

# The PEAR modules must come from Composer, not files/pear: a system where
# Composer does not work shows here (composer_fallback, in installer-lib.sh).
export MAIA_COMPOSER_REQUIRED=1
release=$(uname -r)

note "a fresh install, tested"
if sh tests/openbsd/install-and-test.sh >/tmp/first-install.log 2>&1; then
    ok "the install and its tests passed"
else
    fail "the install or its tests failed"
    grep -E '^(FAIL|=> |      \|)' /tmp/first-install.log
    echo "--- its last lines"
    tail -n 60 /tmp/first-install.log
fi

note "changes a site would make"
echo "<!-- this site's own change -->" >>"$templates/digest.tpl"
# as maiad.conf was before 1.0.6: maiad keeps the _maia group alone, not
# ClamAV's, which clamd's socket is in
perl -pi -e 's/^\$daemon_group\s*=.*/\$daemon_group = \x27_maia\x27;/' /etc/maia/maiad.conf
echo "# this site's own setting" >>/etc/maia/maiad.conf
cp /etc/maia/maiad.conf /tmp/maiad.conf.before
[ -f "$web/$theme_file" ] && echo "/* this site's own style */" >>"$web/$theme_file"
rm -f "$scripts/configtest.pl"
# as clamd.conf was in 1.0.6's first OpenBSD and NetBSD installers: the
# socket given to the _maia group, which clamd cannot do (clamd is not
# restarted, so its socket stays in ClamAV's group, as it would)
perl -pi -e 's/^LocalSocketGroup.*/LocalSocketGroup _maia/' /etc/clamd.conf
echo "changed digest.tpl, maiad.conf and $theme_file; removed configtest.pl;"
echo "maiad.conf's \$daemon_group is _maia alone, and clamd.conf's LocalSocketGroup _maia"

note "without UPGRADE in installer.tmpl, the installer stops and changes nothing"
grep -v -e '^UPGRADE' installer.tmpl >/tmp/installer.tmpl && cp /tmp/installer.tmpl installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/no-upgrade.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' /tmp/no-upgrade.log
grep -q 'installed on this host already' /tmp/no-upgrade.log && ok "it found Maia installed" \
    || fail "it did not find Maia installed"
if [ "$(backups)" = 0 ] && [ ! -e "$scripts/configtest.pl" ]; then
    ok "nothing was changed"
else
    fail "something was changed"
fi

note "the upgrade"
echo UPGRADE >>installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade.log 2>&1; then
    ok "the upgrade ran to its end"
else
    fail "the upgrade stopped with status $?"
fi
cat /tmp/upgrade.log
# what it warned about, checked against tests/expected-warnings.txt
if sh tests/warnings.sh "openbsd-$release" upgrade:/tmp/upgrade.log; then
    ok "the upgrade warned of nothing but what tests/expected-warnings.txt lists"
else
    fail "the upgrade warned of things tests/expected-warnings.txt does not list, above"
fi
backup=$(ls -d /var/backups/maia-upgrade-* 2>/dev/null | sort | tail -n 1)

note "the roles it found"
for role in scan web; do
    if grep -E "^  $role +in use " /tmp/upgrade.log >/dev/null; then
        ok "$role: in use"
    else
        fail "$role is not shown in use: $(grep -E "^  $role " /tmp/upgrade.log)"
    fi
done
grep -E '^  cron +dormant ' /tmp/upgrade.log >/dev/null && ok "cron: dormant" || fail "cron is not shown dormant"

note "what the upgrade did"
[ -f "$scripts/configtest.pl" ] && ok "configtest.pl is back" || fail "configtest.pl is still missing"
grep -q "this site's own change" "$templates/digest.tpl" \
    && cmp -s maia_templates/digest.tpl "$templates/digest.tpl.pkgnew" \
    && ok "the changed digest.tpl is kept, with this version beside it as .pkgnew" \
    || fail "the changed digest.tpl is not kept with a .pkgnew"
if [ -f "php/$theme_file" ]; then
    grep -q "this site's own style" "$web/$theme_file" && cmp -s "php/$theme_file" "$web/$theme_file.pkgnew" \
        && ok "the changed $theme_file is kept, with a .pkgnew" || fail "the changed $theme_file is not kept with a .pkgnew"
fi
cmp -s /tmp/maiad.conf.before /etc/maia/maiad.conf && ok "maiad.conf is as the site left it" \
    || fail "maiad.conf was changed"
[ -x "$backup/rollback.sh" ] && ok "$backup/rollback.sh is there" || fail "no rollback.sh"
rcctl check maiad >/dev/null 2>&1 && ok "maiad runs" || fail "maiad does not run"
grep -q 'configtest.pl reports the problems' /tmp/upgrade.log && fail "configtest.pl reported problems" \
    || ok "configtest.pl, at its end, reported nothing"

note "clamd's socket in a group maiad does not keep"
# the upgrade says so, and gives the commands that set it right: clamd.conf
# back to ClamAV's group, and maiad keeping that group too
if grep -q "is in the _clamav group, which maiad does not keep" /tmp/upgrade.log; then
    ok "the upgrade says clamd's socket is out of maiad's reach"
else
    fail "the upgrade does not say clamd's socket is out of maiad's reach"
fi
grep "^  perl -pi -e" /tmp/upgrade.log >/tmp/clamd-fix.sh
if [ "$(wc -l </tmp/clamd-fix.sh | tr -d ' ')" = 2 ]; then
    ok "it gives two commands, for clamd.conf and maiad.conf"
else
    fail "it does not give the two commands, for clamd.conf and maiad.conf:"
    cat /tmp/clamd-fix.sh
fi
while read -r line; do
    sh -c "$line" >>/tmp/clamd-fix.log 2>&1 || { fail "this command failed: $line"; cat /tmp/clamd-fix.log; }
done </tmp/clamd-fix.sh
grep -q '^LocalSocketGroup _clamav$' /etc/clamd.conf && ok "clamd.conf gives the socket to the _clamav group again" \
    || fail "clamd.conf does not give the socket to the _clamav group: $(grep '^LocalSocketGroup' /etc/clamd.conf)"
grep -q "^\$daemon_group = '_maia _clamav';" /etc/maia/maiad.conf && ok "maiad.conf's \$daemon_group is '_maia _clamav'" \
    || fail "maiad.conf's \$daemon_group is not '_maia _clamav': $(grep '^\$daemon_group' /etc/maia/maiad.conf)"
i=0
while [ $i -lt 300 ] && ! [ -S /var/db/clamav/clamd.sock ]; do sleep 2; i=$((i + 2)); done
[ "$(stat -f '%Sg' /var/db/clamav/clamd.sock 2>/dev/null)" = _clamav ] && ok "clamd's socket is in the _clamav group" \
    || fail "clamd's socket is not in the _clamav group: $(ls -l /var/db/clamav/clamd.sock 2>&1)"
i=0
while [ $i -lt 60 ] && ! rcctl check maiad >/dev/null 2>&1; do sleep 2; i=$((i + 2)); done
rcctl check maiad >/dev/null 2>&1 && ok "maiad runs again" || fail "maiad does not run after its restart"

# The install has the 25 MB limits of a new one, maiad's and Postfix's: the
# upgrade says nothing about them
grep -q -e 'those in between are' -e 'maiad takes no message larger than' /tmp/upgrade.log \
    && fail "the upgrade says maiad and Postfix take different sizes: $(grep -e 'those in between' -e 'takes no message' /tmp/upgrade.log)" \
    || ok "the upgrade says nothing about message sizes, the same in maiad and Postfix"

note "the upgraded install, tested as a new one is"
MAIA_TEST_INSTALLED=1 sh tests/openbsd/install-and-test.sh || fail "install-and-test.sh found problems, above"

note "upgrading again changes nothing"
before=$(backups)
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade-again.log 2>&1 \
        && grep -q 'nothing needed changing' /tmp/upgrade-again.log && [ "$(backups)" = "$before" ]; then
    ok "upgrading again changes nothing"
else
    fail "upgrading again changed something, or stopped"
    cat /tmp/upgrade-again.log
fi
grep -q "clamd's socket is in the" /tmp/upgrade-again.log \
    && fail "upgrading again still says clamd's socket is out of maiad's reach" \
    || ok "upgrading again says nothing about clamd's socket"

note "rollback.sh puts the install back as it was"
sh "$backup/rollback.sh" && ok "rollback.sh ran to its end" || fail "rollback.sh stopped with status $?"
[ ! -e "$scripts/configtest.pl" ] && ok "configtest.pl is gone again, as before the upgrade" \
    || fail "configtest.pl is still there"
[ ! -e "$templates/digest.tpl.pkgnew" ] && grep -q "this site's own change" "$templates/digest.tpl" \
    && ok "digest.tpl is as the site left it, without the .pkgnew" || fail "digest.tpl is not as the site left it"
_n=0
until rcctl check maiad >/dev/null 2>&1 || [ "$_n" -ge 60 ]; do sleep 1; _n=$((_n + 1)); done
rcctl check maiad >/dev/null 2>&1 && ok "maiad runs" || fail "maiad does not run"

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed on OpenBSD $release"
    exit 1
fi
echo "all checks passed on OpenBSD $release"
