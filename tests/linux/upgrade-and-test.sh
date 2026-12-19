#!/bin/bash
# Installs an earlier Maia with its own installer, changes a few of its files
# as a site would, and upgrades it with this tree's installer, unattended (see
# docs/upgrade.txt). Then it checks what the upgrade did, tests the upgraded
# install as install-and-test.sh tests a new one, and upgrades once more to
# see that nothing more changes, and lastly puts the earlier version back
# with the rollback.sh the upgrade wrote. It checks the roles the upgrade
# finds (scan, web, cron, mx), and a ROLES line in installer.tmpl that
# corrects them, or that names a role the host can not have.
#
# For a fresh system that is thrown away afterwards, such as the container of
# the "linux-installers" workflow. Run as root, from the top of the source
# tree, naming the earlier version's source tree and the installer:
#
#   bash tests/linux/upgrade-and-test.sh OLD-TREE [debian-12]
#
# The workflow unpacks OLD-TREE from git, at the commit it names.
set -u

failures=0
ok()   { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
note() { echo; echo "=== $*"; }
# role_shown LOG ROLE STATE TEXT: the upgrade showed ROLE as STATE, saying TEXT
role_shown() {
    if grep -q -E "^  $2 +$3 +.*$4" "$1"; then
        ok "$(grep -E "^  $2 +$3 +.*$4" "$1" | head -n 1 | sed 's/^ *//')"
    else
        fail "$2 is not shown as $3 ($4): $(grep -E "^  $2 " "$1" | head -n 1)"
    fi
}

[ "$(id -u)" = 0 ] || { echo "run this as root" >&2; exit 2; }
[ -f upgrade/maia-upgrade.sh ] || { echo "run this from the top of the source tree" >&2; exit 2; }

# The PEAR modules must come from Composer, not files/pear: a system where
# Composer does not work shows here (composer_fallback, in installer-lib.sh).
export MAIA_COMPOSER_REQUIRED=1
old=${1:?"name the earlier version's source tree"}
installer=${2:-debian-12}
case "$installer" in
    rocky-*|almalinux-*|centos-*|rhel-*|fedora*) web_group=apache ;;
    arch) web_group=http ;;
    *)    web_group=www-data ;;
esac
[ -f "$old/installers/$installer.sh" ] || { echo "$old has no installers/$installer.sh" >&2; exit 2; }
new=$(pwd)

host=mx
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
backups() { ls -d /var/backups/maia-upgrade-* 2>/dev/null | wc -l; }

note "the earlier version: installers/$installer.sh from $old"
cd "$old" || exit 2
if grep -q MAIA_INSTALL_UNATTENDED linux/scripts/get-info.sh; then
    cat >installer.tmpl <<TMPL
HOST=$host
FQDN=$fqdn
DOMAIN=$domain
DBSERVER=localhost
DBUSER=maia
DBNAME=maia
MAIAPASS=$password
WEBSRV=$fqdn
DB_INSTALL
TMPL
    MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/old-install.log 2>&1
else
    # Its answers, in the order it asks: Enter to start; a local database
    # server, its name, account and password; no relay host; Continue;
    # Enter to proceed; and Enter for anything else.
    printf '\ny\n\n\n%s\n\n\n\n\n\n\n\n' "$password" \
        | bash "installers/$installer.sh" >/tmp/old-install.log 2>&1
fi
status=$?
cd "$new" || exit 2
tail -n 30 /tmp/old-install.log | cut -c1-200
if [ "$status" = 0 ] && [ -f /etc/maia/maiad.conf ] && [ -f /var/www/html/maia/config.php ]; then
    ok "the earlier version is installed"
else
    fail "the earlier version's installer stopped with status $status"
    exit 1
fi
systemctl is-active -q maiad && ok "its maiad runs" || fail "its maiad does not run"

note "changes a site would make"
echo "<!-- this site's own change -->" >>/var/lib/maia/templates/digest.tpl
theme_file=themes/ocean_surf/templates/login.tpl
echo "<!-- this site's own change -->" >>"/var/www/html/maia/$theme_file"
echo "# this site's own setting" >>/etc/maia/maia.conf
echo "changed digest.tpl, $theme_file and maia.conf"
# the configuration files' owner and mode as the earlier version left them,
# for rollback.sh to put back
modes() { stat -c '%U:%G %a %n' /etc/maia/maiad.conf /etc/maia/maia.conf /var/www/html/maia/config.php; }
modes >/tmp/modes.before
sed 's/^/  /' /tmp/modes.before

note "without UPGRADE in installer.tmpl, the upgrade stops and changes nothing"
cp /usr/local/sbin/maiad /tmp/maiad.before 2>/dev/null || cp /var/lib/maia/maiad /tmp/maiad.before
: >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/no-upgrade.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' /tmp/no-upgrade.log
if [ "$(backups)" = 0 ] && cmp -s "$(readlink -f /var/lib/maia/maiad)" /tmp/maiad.before; then
    ok "nothing was changed"
else
    fail "something was changed"
fi

note "a ROLES line naming a role this host can not have stops the upgrade"
printf 'UPGRADE\nUPGRADE_DB\nROLES=scan mail\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/bad-roles.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' /tmp/bad-roles.log
grep -q 'ROLES=scan mail: mail is not a role' /tmp/bad-roles.log && ok "it says why" || fail "it does not say why"
if [ "$(backups)" = 0 ] && cmp -s "$(readlink -f /var/lib/maia/maiad)" /tmp/maiad.before; then
    ok "nothing was changed"
else
    fail "something was changed"
fi

note "the upgrade"
printf 'UPGRADE\nUPGRADE_DB\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/upgrade.log 2>&1; then
    ok "the upgrade ran to its end"
else
    fail "the upgrade stopped with status $?"
fi
cat /tmp/upgrade.log
# what it warned about, checked against tests/expected-warnings.txt
if sh tests/warnings.sh "$installer" upgrade:/tmp/upgrade.log; then
    ok "the upgrade warned of nothing but what tests/expected-warnings.txt lists"
else
    fail "the upgrade warned of things tests/expected-warnings.txt does not list, above"
fi
backup=$(ls -d /var/backups/maia-upgrade-* 2>/dev/null | head -n 1)

note "the roles it found"
role_shown /tmp/upgrade.log scan 'in use' 'maiad, /etc/maia/maiad.conf: set to start at boot'
role_shown /tmp/upgrade.log web 'in use' '/var/www/html/maia: apache2 serves it'
role_shown /tmp/upgrade.log cron dormant '/var/lib/maia/scripts: cron does not run them'
role_shown /tmp/upgrade.log mx yes 'Postfix hands mail to maiad at 127.0.0.1:10024'
grep -q '^The database is MySQL or MariaDB on localhost, as /etc/maia/maia.conf says' /tmp/upgrade.log \
    && ok "the database is named" || fail "the database is not named"

note "what the upgrade did"
cmp -s linux/maiad /usr/local/sbin/maiad && ok "/usr/local/sbin/maiad is this version's" \
    || fail "/usr/local/sbin/maiad is not this version's"
[ "$(readlink /var/lib/maia/maiad)" = /usr/local/sbin/maiad ] && ok "/var/lib/maia/maiad is a link to it" \
    || fail "/var/lib/maia/maiad is not a link to /usr/local/sbin/maiad: $(ls -l /var/lib/maia/maiad)"
cmp -s linux/extras/maiad.service /etc/systemd/system/maiad.service \
    && ok "maiad.service, as shipped before, is this version's now" || fail "maiad.service was not replaced"
differ=0
for f in linux/maia_scripts/*; do cmp -s "$f" "/var/lib/maia/scripts/$(basename "$f")" || differ=$((differ + 1)); done
[ "$differ" = 0 ] && ok "every script is this version's" || fail "$differ scripts are not this version's"
for f in maia_templates/*.tpl; do
    t=/var/lib/maia/templates/$(basename "$f")
    [ "$t" = /var/lib/maia/templates/digest.tpl ] && continue
    cmp -s "$f" "$t" && ok "$t is this version's" || fail "$t is not this version's"
done
grep -q "this site's own change" /var/lib/maia/templates/digest.tpl \
    && cmp -s maia_templates/digest.tpl /var/lib/maia/templates/digest.tpl.pkgnew \
    && ok "the changed digest.tpl is kept, with this version beside it as .pkgnew" \
    || fail "the changed digest.tpl is not kept with a .pkgnew"
grep -q "this site's own change" "/var/www/html/maia/$theme_file" \
    && cmp -s "php/$theme_file" "/var/www/html/maia/$theme_file.pkgnew" \
    && ok "the changed $theme_file is kept, with a .pkgnew" || fail "the changed $theme_file is not kept with a .pkgnew"
[ -s "$backup/diffs/var/lib/maia/templates/digest.tpl.diff" ] && ok "the difference for digest.tpl is saved" \
    || fail "no difference saved for digest.tpl"
cmp -s php/login.php /var/www/html/maia/login.php && ok "the web interface's code is this version's" \
    || fail "login.php is not this version's"
grep -q "this site's own setting" /etc/maia/maia.conf && ok "maia.conf is unchanged" || fail "maia.conf was changed"
# every account could read them; now only the group that needs them can
for spec in "/etc/maia/maiad.conf maia" "/etc/maia/maia.conf maia" "/var/www/html/maia/config.php $web_group"; do
    f=${spec% *}; g=${spec#* }
    got=$(stat -c '%U:%G %a' "$f")
    [ "$got" = "root:$g 640" ] && ok "$f is root:$g, mode 640 now" || fail "$f is '$got', not 'root:$g 640'"
done
[ -x "$backup/rollback.sh" ] && ok "$backup/rollback.sh is there" || fail "no rollback.sh"
systemctl is-active -q maiad && ok "maiad runs" || fail "maiad does not run"
# maiad's size limit, 1 MB on an install from before 1.0.6, is below
# Postfix's own, 10 MB: said at the end of the upgrade, and left as it is,
# as is Postfix's
grep -q 'maiad up to 1000000: those in between are bounced' /tmp/upgrade.log \
    && ok "the upgrade says maiad's size limit, 1 MB, is below Postfix's" \
    || fail "the upgrade does not say maiad's size limit, 1 MB, is below Postfix's"
size=$(echo "SELECT size_limit FROM maia_config WHERE id = 0;" | mysql --batch --skip-column-names maia | tr -d '[:space:]')
[ "$size" = 1000000 ] && ok "maia_config.size_limit is left at 1000000" \
    || fail "maia_config.size_limit is $size, not 1000000 as before"
[ -z "$(postconf -n message_size_limit)" ] && ok "Postfix's message_size_limit is left as it was, unset" \
    || fail "the upgrade set Postfix's message_size_limit: $(postconf -n message_size_limit)"

note "the upgraded install, tested as a new one is"
MAIA_TEST_INSTALLED=1 bash tests/linux/install-and-test.sh "$installer" || fail "install-and-test.sh found problems, above"

note "upgrading again changes nothing, with the roles corrected by ROLES=scan cron"
printf 'UPGRADE\nUPGRADE_DB\nROLES=scan cron\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/upgrade-again.log 2>&1; then
    ok "the second upgrade ran to its end"
else
    fail "the second upgrade stopped with status $?"
fi
sed -n '/What this host does/,/A dormant part/p' /tmp/upgrade-again.log
role_shown /tmp/upgrade-again.log scan 'in use' 'maiad'
role_shown /tmp/upgrade-again.log web 'dormant\*' 'apache2 serves it'
role_shown /tmp/upgrade-again.log cron 'in use\*' 'cron does not run them'
sed -n '/The upgrade is done/,$p' /tmp/upgrade-again.log
grep -q 'nothing needed changing' /tmp/upgrade-again.log && [ "$(backups)" = 1 ] \
    && ok "nothing was changed" || fail "the second upgrade changed something"

note "with the database server stopped, the upgrade says why it can not reach it"
db_unit=
for u in mariadb mysql mysqld; do systemctl is-active -q "$u" 2>/dev/null && { db_unit=$u; break; }; done
if [ -z "$db_unit" ]; then
    echo "skip - no database server unit runs here"
else
    systemctl stop "$db_unit"
    if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/upgrade-nodb.log 2>&1; then
        fail "the upgrade ran to its end without the database"
    else
        ok "without the database, the upgrade stops"
    fi
    sed -n '/Checking the database/,$p' /tmp/upgrade-nodb.log | head -n 30
    grep -q "Nothing answers on this host's local socket" /tmp/upgrade-nodb.log \
        && ok "it says nothing answers on the local socket, and what to check" \
        || fail "it does not say why it can not reach the database"
    grep -q 'parameter not set\|unbound variable' /tmp/upgrade-nodb.log \
        && fail "the shell stopped it: $(grep -m 1 -e 'parameter not set' -e 'unbound variable' /tmp/upgrade-nodb.log)" \
        || ok "the upgrade itself stops it, not the shell"
    [ "$(backups)" = 1 ] && ok "nothing was changed" || fail "the upgrade without the database changed something"
    systemctl start "$db_unit"
fi

note "rollback.sh puts the earlier version back"
sh "$backup/rollback.sh" && ok "rollback.sh ran to its end" || fail "rollback.sh stopped with status $?"
modes | cmp -s - /tmp/modes.before && ok "the configuration files have their owner and mode from before again" \
    || { fail "the configuration files' owner and mode are not as before:"; modes | sed 's/^/  /'; }
[ -f /var/lib/maia/maiad ] && [ ! -L /var/lib/maia/maiad ] && cmp -s /var/lib/maia/maiad /tmp/maiad.before \
    && ok "/var/lib/maia/maiad is the earlier version's again" || fail "/var/lib/maia/maiad is not the earlier version's"
[ ! -e /usr/local/sbin/maiad ] && ok "/usr/local/sbin/maiad, new in the upgrade, is gone" \
    || fail "/usr/local/sbin/maiad is still there"
[ ! -e /var/lib/maia/templates/digest.tpl.pkgnew ] && grep -q "this site's own change" /var/lib/maia/templates/digest.tpl \
    && ok "digest.tpl is as the site left it, without the .pkgnew" || fail "digest.tpl is not as the site left it"
cmp -s "$old/linux/extras/maiad.service" /etc/systemd/system/maiad.service \
    && ok "maiad.service is the earlier version's again" || fail "maiad.service is not the earlier version's"
for _ in $(seq 1 90); do systemctl -q is-active maiad && break; sleep 1; done
systemctl -q is-active maiad && ok "maiad runs" || fail "maiad does not run"

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed upgrading with installers/$installer.sh"
    exit 1
fi
echo "all checks passed upgrading with installers/$installer.sh"
