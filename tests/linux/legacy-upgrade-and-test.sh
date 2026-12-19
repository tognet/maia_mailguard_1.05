#!/bin/bash
# Upgrades a Linux install of Maia laid out as before 1.05 with this tree's
# installer, unattended (see docs/upgrade.txt), and checks the result: what
# moved, the links left behind, what was kept, maiad.service in place of the
# old service, maiad running as the account its configuration names, mail
# going through. Then it upgrades again to see that nothing more changes,
# and puts the old install back with rollback.sh.
#
# There is no such install to start from, so the test makes one. It installs
# an earlier Maia with that version's installer, for a host that works, then
# lays it out as the Maia 1.0.x documentation did (docs/Maia-manual-install-
# procedure.txt): the daemon as /usr/local/sbin/amavisd-maia, its
# configuration as /etc/amavisd.conf, maia.conf as /etc/maia.conf, the
# scripts and templates in /var/amavisd/maia, the amavis account with its
# home /var/amavisd and the pid file there, an amavisd.service that starts
# it, and a web interface whose config.php is from before 1.05, which Apache
# serves. It also checks that the upgrade's own search finds these paths,
# and the roles it finds.
#
# A Perl module (Text::CSV) and a PHP module (bcmath) this version needs are
# removed first: the upgrade has to install them again, as the installer
# does. The web interface has to get this version, with its config.php
# converted, and its login page and admin/configtest.php have to work.
#
# After the rollback, it upgrades once more with ROLES=scan and
# OLD_WEB=move in installer.tmpl: the web interface, no longer in use, has
# to move to the backup folder, and come back with rollback.sh.
#
# For a fresh system that is thrown away afterwards, such as the container of
# the "linux-installers" workflow. Run as root, from the top of the source
# tree, naming the earlier version's source tree and the installer:
#
#   bash tests/linux/legacy-upgrade-and-test.sh OLD-TREE [debian-12]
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
[ -f "$old/installers/$installer.sh" ] || { echo "$old has no installers/$installer.sh" >&2; exit 2; }
new=$(pwd)

password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
backups() { ls -d /var/backups/maia-upgrade-* 2>/dev/null | wc -l; }
clamd_group=clamav

note "a host that works: the earlier version, with its own installer"
cd "$old" || exit 2
printf '\ny\n\n\n%s\n\n\n\n\n\n\n\n' "$password" | bash "installers/$installer.sh" >/tmp/old-install.log 2>&1
status=$?
cd "$new" || exit 2
if [ "$status" = 0 ] && [ -f /etc/maia/maiad.conf ]; then
    ok "the earlier version is installed"
else
    tail -n 30 /tmp/old-install.log
    fail "the earlier version's installer stopped with status $status"
    exit 1
fi

note "laid out as Maia 1.0.x was"
systemctl disable --now maiad >/dev/null 2>&1
useradd -r -U -d /var/amavisd -s /usr/sbin/nologin amavis
mkdir -p /var/amavisd/tmp /var/amavisd/db /var/amavisd/var /var/amavisd/maia
mv /var/lib/maia/scripts /var/amavisd/maia/scripts
mv /var/lib/maia/templates /var/amavisd/maia/templates
chown -R amavis:amavis /var/amavisd
chown amavis:$clamd_group /var/amavisd/tmp
chmod 2775 /var/amavisd/tmp
chmod 640 /var/amavisd/maia/templates/*.tpl
mv /var/lib/maia/maiad /usr/local/sbin/amavisd-maia
ln -s /usr/local/sbin/amavisd-maia /usr/local/sbin/amavisd
mv /etc/maia/maiad.conf /etc/amavisd.conf
mv /etc/maia/maia.conf /etc/maia.conf
rm -rf /etc/maia /etc/systemd/system/maiad.service
# the account, its home and the pid file, as amavisd.conf had them
sed -i -e "s|^\$daemon_user .*|\$daemon_user  = 'amavis';|" \
    -e "s|^\$daemon_group .*|\$daemon_group = 'amavis';|" \
    -e "s|^\$MYHOME = .*|\$MYHOME = '/var/amavisd';|" /etc/amavisd.conf
printf '%s\n' '$pid_file = "$MYHOME/var/amavisd.pid";' '$lock_file = "$MYHOME/var/amavisd.lock";' '1;' >>/etc/amavisd.conf
sed -i -e 's|/var/lib/maia/scripts|/var/amavisd/maia/scripts|g' \
    -e 's|/var/lib/maia/templates|/var/amavisd/maia/templates|g' /etc/maia.conf
sed -i -e 's|/etc/maia/maia.conf|/etc/maia.conf|g' /var/amavisd/maia/scripts/*
sed -i -e 's|/etc/maia/maiad.conf|/etc/amavisd.conf|g' /usr/local/sbin/amavisd-maia
cat >/etc/systemd/system/amavisd.service <<'UNIT'
[Unit]
Description=amavisd-maia, the Maia Mailguard filter
After=network.target

[Service]
Type=forking
ExecStart=/usr/local/sbin/amavisd-maia -c /etc/amavisd.conf
PIDFile=/var/amavisd/var/amavisd.pid
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now amavisd.service >/dev/null 2>&1
# a web interface whose config.php is from before 1.05: its PEAR DB string,
# without $maia_dbuser and $maia_dbuser_pass, a setting of the site's, one
# this version does not have, a .htaccess and a file of the site's
sed -i -e "s|^\( *\)\$maia_sql_dsn = .*|\1\$maia_sql_dsn = \"mysql://maia:$password@tcp(localhost:3306)/maia\";|" \
    -e '/^ *\$maia_dbuser = /d' -e '/^ *\$maia_dbuser_pass = /d' \
    -e 's|^\( *\)\$default_session_timeout = .*|\1$default_session_timeout = 45;|' \
    -e "s|^?>|    \$site_banner = \"this site's banner\";\n?>|" /var/www/html/maia/config.php
echo "# this site's .htaccess" >/var/www/html/maia/.htaccess
echo "this site's logo" >/var/www/html/maia/site-logo.png
cp /var/www/html/maia/config.php /tmp/config.php.before
cp /var/www/html/maia/login.php /tmp/login.php.before
for _ in $(seq 1 90); do systemctl -q is-active amavisd.service && break; sleep 1; done
if systemctl -q is-active amavisd.service && ps -o user= -C maiad,amavisd-maia 2>/dev/null | grep -q amavis \
        || pgrep -u amavis >/dev/null; then
    ok "amavisd.service runs /usr/local/sbin/amavisd-maia as amavis"
else
    fail "amavisd.service does not run"
    systemctl status amavisd.service --no-pager | tail -n 20
fi

note "changes a site would make"
echo "<!-- this site's own change -->" >>/var/amavisd/maia/templates/digest.tpl
sed -i '$ d' /etc/amavisd.conf
printf '%s\n' "# this site's own setting" '1;' >>/etc/amavisd.conf
cp /etc/amavisd.conf /tmp/amavisd.conf.before
cp /usr/local/sbin/amavisd-maia /tmp/maiad.before
echo "changed digest.tpl and amavisd.conf"

note "what this version needs, removed"
apt-get remove -y libtext-csv-perl >/dev/null 2>&1
bcmath=$(dpkg-query -W -f '${Package}\n' 'php*-bcmath' 2>/dev/null | tr '\n' ' ')
apt-get remove -y $bcmath >/dev/null 2>&1
perl -MText::CSV -e 1 2>/dev/null && fail "Text::CSV is still installed" || ok "Text::CSV is not installed"
php -r 'exit(function_exists("bcadd") ? 0 : 1);' && fail "PHP's bcmath is still installed ($bcmath)" \
    || ok "PHP's bcmath is not installed ($bcmath)"

note "what the upgrade finds by itself"
sh upgrade/maia-upgrade.sh --find >/tmp/found.txt 2>&1
cat /tmp/found.txt
cat >/tmp/expected.txt <<'EXPECTED'
maiad=/usr/local/sbin/amavisd-maia
maiad_conf=/etc/amavisd.conf
maia_conf=/etc/maia.conf
scripts=/var/amavisd/maia/scripts
templates=/var/amavisd/maia/templates
service=amavisd.service
web=/var/www/html/maia
EXPECTED
cmp -s /tmp/expected.txt /tmp/found.txt && ok "it finds every path" || fail "it does not find every path"

note "without UPGRADE in installer.tmpl, the upgrade stops and changes nothing"
: >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/no-upgrade.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' /tmp/no-upgrade.log
[ "$(backups)" = 0 ] && cmp -s /usr/local/sbin/amavisd-maia /tmp/maiad.before && ok "nothing was changed" \
    || fail "something was changed"

note "the upgrade"
{
    echo UPGRADE
    echo UPGRADE_DB
    sed 's/^\([a-z_]*\)=/LEGACY_\1=/' /tmp/expected.txt | awk -F= '{ printf "%s=%s\n", toupper($1), $2 }'
} >installer.tmpl
cat installer.tmpl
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
role_shown /tmp/upgrade.log scan 'in use' 'amavisd-maia [(]amavisd.service[)], /etc/amavisd.conf: set to start at boot, and running'
role_shown /tmp/upgrade.log web 'in use' '/var/www/html/maia [(]from before 1.05[)]: apache2 serves it'
role_shown /tmp/upgrade.log cron dormant '/var/amavisd/maia/scripts: cron does not run them'
role_shown /tmp/upgrade.log mx yes 'Postfix hands mail to maiad at 127.0.0.1:10024'

note "what was missing, installed as installers/$installer.sh installs it"
sed -n '/This version needs what is missing here/,/^$/p' /tmp/upgrade.log
grep -A 8 'This version needs what is missing here' /tmp/upgrade.log | grep -q -e 'Text::CSV' -e 'Text/CSV' \
    && ok "the announcement lists Text::CSV" || fail "the announcement does not list Text::CSV"
grep -A 8 'This version needs what is missing here' /tmp/upgrade.log | grep -q -i 'BC math' \
    && ok "the announcement lists PHP's bcmath" || fail "the announcement does not list PHP's bcmath"
perl -MText::CSV -e 1 2>/dev/null && ok "Text::CSV is installed again" || fail "Text::CSV is not installed"
php -r 'exit(function_exists("bcadd") ? 0 : 1);' && ok "PHP's bcmath is installed again" || fail "PHP's bcmath is not installed"
grep -q 'the database has the current layout' /tmp/upgrade.log \
    && ok "the database's layout was checked once Text::CSV was there" || fail "the database's layout was not checked"
grep -q '^The database is MySQL or MariaDB on localhost, as /etc/maia.conf says' /tmp/upgrade.log \
    && ok "the database is named" || fail "the database is not named"

note "what the upgrade did"
cmp -s linux/maiad /usr/local/sbin/maiad && ok "/usr/local/sbin/maiad is this version's" || fail "/usr/local/sbin/maiad is not this version's"
for pair in "/usr/local/sbin/amavisd-maia /usr/local/sbin/maiad" "/var/lib/maia/maiad /usr/local/sbin/maiad" \
        "/etc/amavisd.conf /etc/maia/maiad.conf" "/etc/maia.conf /etc/maia/maia.conf" \
        "/var/amavisd/maia/scripts /var/lib/maia/scripts" "/var/amavisd/maia/templates /var/lib/maia/templates"; do
    set -- $pair
    [ "$(readlink "$1")" = "$2" ] && ok "$1 is a link to $2" || fail "$1 is not a link to $2: $(ls -ld "$1" 2>&1)"
done
cmp -s /tmp/amavisd.conf.before /etc/maia/maiad.conf && ok "amavisd.conf moved as it was" || fail "amavisd.conf did not move as it was"
[ -f /etc/maia/maiad.conf.pkgnew ] && ok "this version's maiad.conf is beside it as .pkgnew" || fail "no maiad.conf.pkgnew"
grep -q "this site's own change" /var/lib/maia/templates/digest.tpl \
    && cmp -s maia_templates/digest.tpl /var/lib/maia/templates/digest.tpl.pkgnew \
    && ok "the changed digest.tpl is kept, with this version beside it as .pkgnew" || fail "the changed digest.tpl is not kept with a .pkgnew"
for t in newuser.tpl reminder.tpl digest-text.tpl; do
    cmp -s "maia_templates/$t" "/var/lib/maia/templates/$t" && ok "$t is this version's" || fail "$t is not this version's"
done
differ=0
for f in linux/maia_scripts/*; do cmp -s "$f" "/var/lib/maia/scripts/$(basename "$f")" || differ=$((differ + 1)); done
[ "$differ" = 0 ] && ok "every script is this version's" || fail "$differ scripts are not this version's"
cmp -s linux/extras/maiad.service /etc/systemd/system/maiad.service && ok "maiad.service is this version's" || fail "no maiad.service"
dropin=/etc/systemd/system/maiad.service.d/from-earlier-maia.conf
grep -q 'chown -R amavis:amavis /var/run/maia' "$dropin" 2>/dev/null && grep -q 'PIDFile=/var/amavisd/var/amavisd.pid' "$dropin" \
    && ok "its drop-in has the amavis account and the pid file" || fail "no drop-in with the account and pid file: $(cat "$dropin" 2>&1)"
[ "$(systemctl is-enabled amavisd.service 2>&1)" = disabled ] && ok "amavisd.service is disabled" || fail "amavisd.service is $(systemctl is-enabled amavisd.service 2>&1)"
systemctl -q is-enabled maiad.service && ok "maiad.service is enabled" || fail "maiad.service is not enabled"
systemctl -q is-active maiad.service && ok "maiad.service runs" || fail "maiad.service does not run"
pgrep -u amavis >/dev/null && ok "maiad runs as amavis" || fail "maiad does not run as amavis"

note "the web interface, upgraded"
web=/var/www/html/maia
old=$backup/moved$web
cmp -s /tmp/config.php.before "$old/config.php" && cmp -s /tmp/login.php.before "$old/login.php" \
    && ok "the old folder is in $old, as it was" || fail "the old folder is not in $old as it was"
cmp -s php/login.php "$web/login.php" && ok "$web has this version's code" || fail "$web does not have this version's code"
cmp -s "$old/.htaccess" "$web/.htaccess" && ok "its .htaccess came across" || fail "its .htaccess did not come across"
[ ! -e "$web/site-logo.png" ] && grep -q -x site-logo.png "$backup/web-not-carried.txt" \
    && ok "site-logo.png stays in the backup folder, and is listed" || fail "site-logo.png is not left in the backup folder and listed"
grep -q "^ *\$maia_sql_dsn = 'mysql:host=localhost;port=3306;dbname=maia';" "$web/config.php" \
    && grep -q "^ *\$maia_dbuser = 'maia';" "$web/config.php" \
    && grep -q "^ *\$maia_dbuser_pass = '$password';" "$web/config.php" \
    && ok "config.php connects with PDO, as maia" || fail "config.php does not have the converted connection: $(grep -e maia_sql_dsn -e maia_dbuser "$web/config.php")"
grep -q '^ *\$default_session_timeout = 45;' "$web/config.php" && ok "the site's \$default_session_timeout is carried over" \
    || fail "the site's \$default_session_timeout is not carried over"
grep -q "^ *\$site_banner = \"this site's banner\";" "$web/config.php" && ok "the site's own \$site_banner is added at the end" \
    || fail "the site's own \$site_banner is not there"
grep -q 'sa_per_user_bayes' "$web/config.php" && ok "config.php has this version's new settings" || fail "config.php lacks this version's new settings"
[ -s "$backup/diffs$web/config.php.converted.diff" ] && ok "the difference from the old config.php is saved" || fail "no difference saved for config.php"
[ "$(stat -c '%U:%G %a' "$web/themes/ocean_surf/compiled")" = "$(stat -c '%U:%G %a' "$old/themes/ocean_surf/compiled")" ] \
    && ok "the themes' compiled folders are as the old ones were ($(stat -c '%U:%G %a' "$web/themes/ocean_surf/compiled"))" \
    || fail "the compiled folders are $(stat -c '%U:%G %a' "$web/themes/ocean_surf/compiled" 2>&1), not as the old ones"

note "the upgraded host, tested as a new one is"
MAIA_TEST_INSTALLED=1 MAIA_TEST_USER=amavis MAIA_TEST_TMP=/var/amavisd/tmp \
    bash tests/linux/install-and-test.sh "$installer" || fail "install-and-test.sh found problems, above"

note "upgrading again changes nothing"
printf 'UPGRADE\nUPGRADE_DB\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/upgrade-again.log 2>&1; then
    ok "the second upgrade ran to its end"
else
    fail "the second upgrade stopped with status $?"
fi
sed -n '/The upgrade is done/,$p' /tmp/upgrade-again.log
grep -q 'nothing needed changing' /tmp/upgrade-again.log && [ "$(backups)" = 1 ] \
    && ok "nothing was changed" || fail "the second upgrade changed something"

note "rollback.sh puts the earlier install back"
sh "$backup/rollback.sh" && ok "rollback.sh ran to its end" || fail "rollback.sh stopped with status $?"
[ -f /usr/local/sbin/amavisd-maia ] && [ ! -L /usr/local/sbin/amavisd-maia ] && cmp -s /usr/local/sbin/amavisd-maia /tmp/maiad.before \
    && ok "/usr/local/sbin/amavisd-maia is the earlier program again" || fail "/usr/local/sbin/amavisd-maia is not the earlier program"
[ -f /etc/amavisd.conf ] && [ ! -L /etc/amavisd.conf ] && cmp -s /etc/amavisd.conf /tmp/amavisd.conf.before \
    && ok "/etc/amavisd.conf is as it was" || fail "/etc/amavisd.conf is not as it was"
[ -d /var/amavisd/maia/templates ] && [ ! -L /var/amavisd/maia/templates ] && ok "the templates are in /var/amavisd/maia again" \
    || fail "the templates are not in /var/amavisd/maia"
cmp -s /tmp/config.php.before /var/www/html/maia/config.php && cmp -s /tmp/login.php.before /var/www/html/maia/login.php \
    && [ -f /var/www/html/maia/site-logo.png ] \
    && ok "the web interface from before 1.05 is in /var/www/html/maia again" || fail "the web interface is not back in /var/www/html/maia"
[ ! -e /etc/maia ] && [ ! -e /usr/local/sbin/maiad ] && ok "/etc/maia and /usr/local/sbin/maiad are gone" \
    || fail "/etc/maia or /usr/local/sbin/maiad is still there"
for _ in $(seq 1 90); do systemctl -q is-active amavisd.service && break; sleep 1; done
systemctl -q is-active amavisd.service && ok "amavisd.service runs again" || fail "amavisd.service does not run"
systemctl -q is-enabled maiad.service 2>/dev/null && fail "maiad.service is still enabled" || ok "maiad.service is not enabled"

note "once more, with ROLES=scan and OLD_WEB=move: the web interface, not in use, goes to the backup folder"
{
    echo UPGRADE
    echo UPGRADE_DB
    echo ROLES=scan
    echo OLD_WEB=move
    sed 's/^\([a-z_]*\)=/LEGACY_\1=/' /tmp/expected.txt | awk -F= '{ printf "%s=%s\n", toupper($1), $2 }'
} >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/upgrade-move.log 2>&1; then
    ok "the upgrade ran to its end"
else
    fail "the upgrade stopped with status $?"
    tail -n 40 /tmp/upgrade-move.log
fi
role_shown /tmp/upgrade-move.log web 'dormant[*]' 'apache2 serves it'
backup2=$(ls -d /var/backups/maia-upgrade-* 2>/dev/null | sort | tail -n 1)
[ ! -e /var/www/html/maia ] && cmp -s /tmp/config.php.before "$backup2/moved/var/www/html/maia/config.php" \
    && ok "the web interface from before 1.05 is in $backup2/moved, as it was" \
    || fail "the web interface from before 1.05 was not moved to $backup2/moved as it was"
sh "$backup2/rollback.sh" >/dev/null && ok "rollback.sh ran to its end" || fail "rollback.sh stopped with status $?"
cmp -s /tmp/config.php.before /var/www/html/maia/config.php && ok "the web interface is in /var/www/html/maia again" \
    || fail "the web interface is not back in /var/www/html/maia"

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed upgrading the earlier layout"
    exit 1
fi
echo "all checks passed upgrading the earlier layout"
