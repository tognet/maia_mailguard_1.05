#!/bin/sh
# Upgrades Maia 1.0.4 installed from the FreeBSD package (security/maia) with
# this tree's installer, unattended (see docs/upgrade.txt), on a scanner and
# mail host without the web interface, and checks the result: what moved,
# what was kept, the package gone and what it depended on still there, mail
# going through the upgraded maiad, and the roles it found. Before that, a
# ROLES=none line in installer.tmpl, which leaves the package without a
# use, has to stop it. Then it upgrades again to see that nothing more
# changes, and puts the package back with rollback.sh.
#
# A second pass does it all again with the package's web interface in use:
# Apache serves /usr/local/www/maia at /maia, and its config.php is from
# before 1.05. This version's web interface has to go in
# /usr/local/www/maia-mailguard, with its config.php converted and a link at
# /usr/local/www/maia, and work at the same address.
#
# The package is locked (pkg lock) in both passes, as a site may have it:
# the upgrade has to unlock it to remove it, and rollback.sh lock it again.
#
# It also depends on a PostgreSQL client that is not installed, one other
# than the client p5-DBD-Pg brings, as on a host where pkg upgrade replaced
# the client while the package was locked. In the first pass p5-DBD-Pg is
# recorded as older than it is, so that pkg install upgrades it, as on such
# a host: unlocked, pkg would plan to install the old client for the
# package, find after downloading it that it clashes with the client
# installed, and remove the package. The upgrade keeps the package locked,
# so that pkg leaves it alone. p5-DBD-Pg is locked as well, and postfix,
# which the package depends on: the upgrade has to stop on them unattended
# without UPGRADE_UNLOCK, and otherwise unlock and lock them again.
#
# A third pass removes the package with pkg first, as pkg upgrade can,
# leaving its configuration in /usr/local/etc/maia: the upgrade has to carry
# on from there.
#
# The package no longer exists in FreeBSD's repositories, so the test makes
# one like it. It installs an earlier Maia with that version's installer, for
# a host that works, then lays it out as the package did, rewriting the paths
# in its files to the package's, and registers it as maia-1.0.4_12 with a
# deinstall script that does what the package's did (it deletes the
# configuration files that are as shipped, that is, the same as their .dist
# copies). The web server no longer serves the web interface, as on a host
# that has only the scanner.
#
# For a fresh system that is thrown away afterwards, such as the virtual
# machine of the "freebsd" workflow. Run as root, from the top of the source
# tree, naming the earlier version's source tree:
#
#   sh tests/freebsd/package-upgrade-and-test.sh OLD-TREE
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
major=$(freebsd-version -u | cut -d . -f 1)
installer=installers/freebsd-$major.sh
[ -f "$old/$installer" ] || { echo "$old has no $installer" >&2; exit 2; }
new=$(pwd)

conf=/usr/local/etc/maia-mailguard
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
backups() { ls -d /var/backups/maia-upgrade-* 2>/dev/null | wc -l | tr -d ' '; }

note "a host that works: the earlier version, with its own installer"
cd "$old" || exit 2
cat >installer.tmpl <<TMPL
HOST=mx
FQDN=mx.maia.test
DOMAIN=maia.test
DBSERVER=localhost
DBUSER=maia
DBNAME=maia
MAIAPASS=$password
WEBSRV=mx.maia.test
DB_INSTALL
TMPL
MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/old-install.log 2>&1
status=$?
cd "$new" || exit 2
if [ "$status" = 0 ] && [ -f "$conf/maiad.conf" ]; then
    ok "the earlier version is installed"
else
    tail -n 30 /tmp/old-install.log
    fail "the earlier version's installer stopped with status $status"
    exit 1
fi

note "laid out as the maia-1.0.4_12 package had it"
service maiad onestop >/dev/null 2>&1
# The package's places, and the paths in its files
mv "$conf" /usr/local/etc/maia
rm -f /usr/local/share/maia-mailguard/templates
mkdir -p /usr/local/share/maia
mv /usr/local/share/maia-mailguard/scripts /usr/local/share/maia/scripts
rm -rf /usr/local/share/maia-mailguard
rm -f /usr/local/www/apache24/data/maia-mailguard
mv /usr/local/www/maia-mailguard /usr/local/www/maia
rm -f /usr/local/www/maia/cache
for f in /usr/local/etc/maia/maia.conf /usr/local/etc/maia/maiad.conf /usr/local/share/maia/scripts/* \
        /usr/local/sbin/maiad /usr/local/etc/rc.d/maiad /usr/local/www/maia/config.php; do
    sed -i '' -e 's|/usr/local/etc/maia-mailguard|/usr/local/etc/maia|g' \
        -e 's|/usr/local/share/maia-mailguard|/usr/local/share/maia|g' \
        -e 's|/usr/local/www/maia-mailguard|/usr/local/www/maia|g' "$f"
done
# The .dist copies: the configuration as shipped, and the templates
sed -e 's|/usr/local/etc/maia-mailguard|/usr/local/etc/maia|g' -e 's|/usr/local/share/maia-mailguard|/usr/local/share/maia|g' \
    "$old/freebsd/cfg_template/maia.conf.tmpl" >/usr/local/etc/maia/maia.conf.dist
sed -e 's|/usr/local/etc/maia-mailguard|/usr/local/etc/maia|g' -e 's|/usr/local/share/maia-mailguard|/usr/local/share/maia|g' \
    "$old/freebsd/cfg_template/maiad.conf.tmpl" >/usr/local/etc/maia/maiad.conf.dist
cp /usr/local/etc/maia/maia.conf /usr/local/etc/maia/maia.conf.bak
for t in /usr/local/etc/maia/templates/*.tpl; do cp "$t" "$t.dist"; done
cp "$old/php/config.php.dist" /usr/local/www/maia/config.php.dist
mkdir -p /usr/local/share/doc/maia
echo "Maia Mailguard 1.0.4" >/usr/local/share/doc/maia/README
# The files the package owns: not the configuration files themselves,
# which it made from their .dist copies
{
    echo /usr/local/sbin/maiad
    echo /usr/local/etc/rc.d/maiad
    find /usr/local/etc/maia -name '*.dist'
    find /usr/local/share/maia /usr/local/share/doc/maia -type f
    find /usr/local/www/maia -type f ! -name config.php ! -path '*/compiled/*'
} | sort >/tmp/maia-plist
# and a PostgreSQL client that is not installed, one the repository has
pg_installed=$(pkg query '%n' | grep -x 'postgresql[0-9]*-client' | head -n 1)
pg_old=
for n in 15 16 17 14 13 18; do
    [ "postgresql$n-client" = "$pg_installed" ] && continue
    [ -n "$(pkg rquery '%v' "postgresql$n-client" 2>/dev/null)" ] && { pg_old=postgresql$n-client; break; }
done
if [ -n "$pg_installed" ] && [ -n "$pg_old" ]; then
    echo "the package depends on $pg_old too, which is not installed ($pg_installed is)"
else
    fail "no PostgreSQL client to depend on: installed '$pg_installed', other '$pg_old'"
    exit 1
fi
deps=$( { pkg query '  "%n": { origin: "%o", version: "%v" },' postfix clamav spamassassin p5-DBI p5-DBD-Pg p5-Net-Server
          pkg rquery '  "%n": { origin: "%o", version: "%v" },' "$pg_old"; } | sed '$ s/,$//')
cat >/tmp/maia-manifest <<MANIFEST
name: maia
version: "1.0.4_12"
origin: security/maia
comment: "Web-based management system for amavisd-new and SpamAssassin"
desc: "A stand-in for the maia-1.0.4_12 package, made for the upgrade test."
maintainer: "ports@FreeBSD.org"
www: "https://github.com/tognet/maia_mailguard_1.05"
prefix: /usr/local
deps: {
$deps
}
scripts: {
  pre-deinstall: "for f in /usr/local/etc/maia/maia.conf /usr/local/etc/maia/maiad.conf /usr/local/etc/maia/templates/digest.tpl /usr/local/etc/maia/templates/newuser.tpl /usr/local/etc/maia/templates/reminder.tpl /usr/local/www/maia/config.php; do if cmp -s \$f \$f.dist; then rm -f \$f; fi; done; echo 'You should manually remove the vscan user'"
}
MANIFEST
rm -rf /tmp/maia-pkg && mkdir /tmp/maia-pkg
if pkg create -M /tmp/maia-manifest -p /tmp/maia-plist -r / -o /tmp/maia-pkg && pkg add -M /tmp/maia-pkg/maia-1.0.4_12.pkg >/dev/null; then
    ok "registered as $(pkg query '%n-%v (%o)' maia), $(wc -l </tmp/maia-plist | tr -d ' ') files"
else
    fail "the package could not be made"
    exit 1
fi
# what it depends on, as if pkg had installed it for the package
for d in postfix clamav spamassassin; do
    pkg set -y -A 1 "$d" </dev/null >/dev/null
    [ "$(pkg query '%a' "$d")" = 1 ] || fail "$d could not be marked as installed for the package"
done
echo "postfix, clamav and spamassassin are marked as installed only for it"
pkg check -d maia 2>&1 </dev/null | grep -q "missing dependency: $pg_old" \
    && ok "pkg finds $pg_old missing for it" || fail "pkg does not find $pg_old missing"
dbdpg=$(pkg query '%v' p5-DBD-Pg)
echo "UPDATE packages SET version = '1.0' WHERE name = 'p5-DBD-Pg';" | pkg shell
[ "$(pkg query '%v' p5-DBD-Pg)" = 1.0 ] && ok "p5-DBD-Pg $dbdpg is recorded as 1.0, so that pkg install upgrades it" \
    || fail "p5-DBD-Pg could not be recorded as older"
service maiad onestart >/dev/null 2>&1
sleep 5
service maiad onestatus >/dev/null 2>&1 && ok "maiad runs on /usr/local/etc/maia/maiad.conf" \
    || fail "maiad does not run on /usr/local/etc/maia/maiad.conf"

note "changes a site would make"
echo "<!-- this site's own change -->" >>/usr/local/etc/maia/templates/digest.tpl
echo "# this site's own setting" >>/usr/local/etc/maia/maiad.conf
cp /usr/local/etc/maia/maiad.conf /tmp/maiad.conf.before
cp /usr/local/sbin/maiad /tmp/maiad.before
echo "changed digest.tpl and maiad.conf"
pkg lock -y maia >/dev/null && [ "$(pkg query '%k' maia)" = 1 ] && ok "the package is locked, as a site may have it" \
    || fail "the package could not be locked"
# p5-DBD-Pg, which pkg install will upgrade, and postfix, which the package
# depends on (marked as installed only for it), are locked too
pkg lock -y p5-DBD-Pg postfix >/dev/null
[ "$(pkg query '%k' p5-DBD-Pg)" = 1 ] && [ "$(pkg query '%k' postfix)" = 1 ] \
    && ok "p5-DBD-Pg and postfix are locked too" || fail "p5-DBD-Pg and postfix could not be locked"

note "with UPGRADE but not UPGRADE_PACKAGE in installer.tmpl, the upgrade stops and changes nothing"
printf 'UPGRADE\nUPGRADE_DB\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/no-upgrade.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' /tmp/no-upgrade.log
if [ "$(backups)" = 0 ] && pkg info -e maia && cmp -s /usr/local/sbin/maiad /tmp/maiad.before; then
    ok "nothing was changed"
else
    fail "something was changed"
fi

note "with ROLES=none in installer.tmpl, the package is not in use: the upgrade stops and changes nothing"
printf 'UPGRADE\nUPGRADE_DB\nUPGRADE_PACKAGE\nROLES=none\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/no-roles.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' /tmp/no-roles.log
role_shown /tmp/no-roles.log scan 'dormant[*]' '/usr/local/etc/maia/maiad.conf: set to start at boot'
grep -q 'It is not in use here' /tmp/no-roles.log && ok "it says the package is not in use" || fail "it does not say the package is not in use"
if [ "$(backups)" = 0 ] && pkg info -e maia && cmp -s /usr/local/sbin/maiad /tmp/maiad.before; then
    ok "nothing was changed"
else
    fail "something was changed"
fi

note "with UPGRADE_PACKAGE but not UPGRADE_UNLOCK, the locked p5-DBD-Pg stops the upgrade, and nothing is changed"
printf 'UPGRADE\nUPGRADE_DB\nUPGRADE_PACKAGE\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/no-unlock.log 2>&1; then
    fail "the installer ran to its end"
else
    ok "the installer stopped (status $?)"
fi
grep -e 'error:' -e 'warning:' /tmp/no-unlock.log
sed -n '/These packages are locked/,/^error:/p' /tmp/no-unlock.log | grep -q -x '  p5-DBD-Pg' \
    && ok "it names p5-DBD-Pg as locked" || fail "it does not name p5-DBD-Pg as locked"
if [ "$(backups)" = 0 ] && pkg info -e maia && [ "$(pkg query '%k' maia)" = 1 ] && [ "$(pkg query '%k' p5-DBD-Pg)" = 1 ] \
        && [ "$(pkg query '%v' p5-DBD-Pg)" = 1.0 ] && cmp -s /usr/local/sbin/maiad /tmp/maiad.before; then
    ok "nothing was changed: the package and p5-DBD-Pg are as they were, locked"
else
    fail "something was changed"
fi

note "the upgrade, with UPGRADE_UNLOCK"
printf 'UPGRADE\nUPGRADE_DB\nUPGRADE_PACKAGE\nUPGRADE_UNLOCK\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade.log 2>&1; then
    ok "the upgrade ran to its end"
else
    fail "the upgrade stopped with status $?"
fi
cat /tmp/upgrade.log
# what it warned about, checked against tests/expected-warnings.txt
if sh tests/warnings.sh "freebsd-$(freebsd-version -u | sed 's/-.*//')" upgrade:/tmp/upgrade.log; then
    ok "the upgrade warned of nothing but what tests/expected-warnings.txt lists"
else
    fail "the upgrade warned of things tests/expected-warnings.txt does not list, above"
fi
backup=$(ls -d /var/backups/maia-upgrade-* 2>/dev/null | head -n 1)

note "the roles it found"
role_shown /tmp/upgrade.log scan 'in use' '/usr/local/etc/maia/maiad.conf: set to start at boot'
role_shown /tmp/upgrade.log web dormant '/usr/local/www/maia: no web server here serves it'
role_shown /tmp/upgrade.log cron dormant '/usr/local/share/maia/scripts: cron does not run them'
role_shown /tmp/upgrade.log mx yes 'Postfix hands mail to maiad at 127.0.0.1:10024'
grep -q '^The database is .* on localhost, as /usr/local/etc/maia/maia.conf says' /tmp/upgrade.log \
    && ok "the database is named" || fail "the database is not named"

note "what the upgrade did"
pkg info -e maia && fail "the maia package is still installed" || ok "the maia package is removed"
[ -f "$backup/maia-1.0.4_12.pkg" ] && ok "it is saved in $backup" || fail "it is not saved in $backup"
for d in postfix clamav spamassassin; do
    if pkg info -e "$d" && [ "$(pkg query '%a' "$d")" = 0 ]; then
        ok "$d is installed, and marked as wanted"
    else
        fail "$d is not installed, or not marked as wanted"
    fi
done
[ -z "$(pkg autoremove -n 2>/dev/null | grep -e postfix -e clamav -e spamassassin)" ] \
    && ok "pkg autoremove would not remove Postfix, ClamAV or SpamAssassin" || fail "pkg autoremove would remove some of them"
for pair in "/usr/local/etc/maia $conf" "/usr/local/share/maia /usr/local/share/maia-mailguard"; do
    set -- $pair
    [ "$(readlink "$1")" = "$2" ] && ok "$1 is a link to $2" || fail "$1 is not a link to $2"
done
cmp -s /tmp/maiad.conf.before "$conf/maiad.conf" && ok "maiad.conf moved to $conf as it was" \
    || fail "maiad.conf did not move as it was"
[ -f "$conf/maiad.conf.pkgnew" ] && ok "this version's maiad.conf is beside it as .pkgnew" || fail "no maiad.conf.pkgnew"
grep -q "this site's own change" "$conf/templates/digest.tpl" && cmp -s maia_templates/digest.tpl "$conf/templates/digest.tpl.pkgnew" \
    && ok "the changed digest.tpl is kept, with this version beside it as .pkgnew" || fail "the changed digest.tpl is not kept with a .pkgnew"
for t in newuser.tpl reminder.tpl digest-text.tpl; do
    cmp -s "maia_templates/$t" "$conf/templates/$t" && ok "$t is this version's" || fail "$t is not this version's"
done
cmp -s freebsd/sbin/maiad /usr/local/sbin/maiad && ok "maiad is this version's" || fail "maiad is not this version's"
cmp -s freebsd/etc/maiad.rc /usr/local/etc/rc.d/maiad && ok "the rc script is this version's" || fail "the rc script is not this version's"
differ=0
for f in freebsd/maia_scripts/*; do cmp -s "$f" "/usr/local/share/maia-mailguard/scripts/$(basename "$f")" || differ=$((differ + 1)); done
[ "$differ" = 0 ] && ok "every script is this version's" || fail "$differ scripts are not this version's"
[ ! -e /usr/local/www/maia ] && ok "the unused web interface went with the package" || fail "/usr/local/www/maia is still there"
[ -f "$backup/files/usr/local/etc/maia/maia.conf.bak" ] && ok "maia.conf.bak is in the backup folder" \
    || fail "maia.conf.bak is not in the backup folder"
service maiad onestatus >/dev/null 2>&1 && ok "maiad runs" || fail "maiad does not run"
grep -q 'it is locked, and stays so while packages are installed' /tmp/upgrade.log \
    && ok "the locked package stayed locked while packages were installed" || fail "the upgrade does not say it kept the package locked"
grep -q 'What pkg would change' /tmp/upgrade.log && ok "it checked what pkg would change first" \
    || fail "it did not check what pkg would change"
grep -q "It depends on packages that are not installed: $pg_old" /tmp/upgrade.log \
    && ok "it said the package depends on $pg_old, which is not installed" || fail "it did not name $pg_old as missing"
grep -q 'pkg install removed the maia package' /tmp/upgrade.log \
    && fail "pkg install removed the package on its own" || ok "pkg install left the locked package alone"
grep -q '^==> Removing maia-1.0.4_12' /tmp/upgrade.log && ok "the upgrade removed the package itself" \
    || fail "the upgrade did not remove the package itself"
grep -q 'p5-DBD-Pg is unlocked for the install' /tmp/upgrade.log && grep -q 'p5-DBD-Pg is locked again' /tmp/upgrade.log \
    && ok "p5-DBD-Pg was unlocked for the install and locked again" || fail "p5-DBD-Pg was not unlocked and locked again"
[ "$(pkg query '%k' p5-DBD-Pg)" = 1 ] && ok "p5-DBD-Pg is locked" || fail "p5-DBD-Pg is not locked"
[ "$(pkg query '%k' postfix)" = 1 ] && ok "postfix is still locked" || fail "postfix is not locked"
pkg info -e "$pg_old" && fail "$pg_old is installed" || ok "$pg_old is not installed"
[ "$(pkg query '%v' p5-DBD-Pg)" = "$dbdpg" ] && ok "p5-DBD-Pg is $dbdpg again" || fail "p5-DBD-Pg is $(pkg query '%v' p5-DBD-Pg)"
grep -q 'which its dry run had not shown' /tmp/upgrade.log && fail "pkg install removed other packages" \
    || ok "pkg install removed no other package"

note "the upgraded host, tested as a new one is, without the web interface"
MAIA_TEST_INSTALLED=1 MAIA_TEST_NO_WEB=1 sh tests/freebsd/install-and-test.sh || fail "install-and-test.sh found problems, above"

note "upgrading again changes nothing"
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade-again.log 2>&1; then
    ok "the second upgrade ran to its end"
else
    fail "the second upgrade stopped with status $?"
fi
sed -n '/The upgrade is done/,$p' /tmp/upgrade-again.log
grep -q 'nothing needed changing' /tmp/upgrade-again.log && [ "$(backups)" = 1 ] \
    && ok "nothing was changed" || fail "the second upgrade changed something"

note "rollback.sh puts the package back"
sh "$backup/rollback.sh" && ok "rollback.sh ran to its end" || fail "rollback.sh stopped with status $?"
pkg info -e maia && ok "$(pkg query '%n-%v' maia) is installed again" || fail "the maia package is not installed"
[ -d /usr/local/etc/maia ] && [ ! -L /usr/local/etc/maia ] && cmp -s /tmp/maiad.conf.before /usr/local/etc/maia/maiad.conf \
    && ok "/usr/local/etc/maia is a folder again, with maiad.conf as it was" || fail "/usr/local/etc/maia is not as it was"
[ ! -e "$conf" ] && ok "$conf is gone" || fail "$conf is still there"
cmp -s /tmp/maiad.before /usr/local/sbin/maiad && ok "maiad is the package's again" || fail "maiad is not the package's"
for _ in $(seq 1 90); do service maiad onestatus >/dev/null 2>&1 && break; sleep 1; done
service maiad onestatus >/dev/null 2>&1 && ok "maiad runs" || fail "maiad does not run"
[ "$(pkg query '%k' maia)" = 1 ] && ok "the package is locked again" || fail "the package is not locked again"
[ "$(pkg query '%k' p5-DBD-Pg)" = 1 ] && [ "$(pkg query '%k' postfix)" = 1 ] \
    && ok "p5-DBD-Pg and postfix are still locked" || fail "p5-DBD-Pg or postfix is not locked"

note "second pass: the package's web interface in use, with a config.php from before 1.05"
oldweb=/usr/local/www/maia
sed -i '' -e "s|^\( *\)\$maia_sql_dsn = .*|\1\$maia_sql_dsn = \"mysql://maia:$password@tcp(localhost:3306)/maia\";|" \
    -e '/^ *\$maia_dbuser = /d' -e '/^ *\$maia_dbuser_pass = /d' \
    -e 's|^\( *\)\$default_session_timeout = .*|\1$default_session_timeout = 45;|' "$oldweb/config.php"
cp "$oldweb/config.php" /tmp/config.php.before
cat >/usr/local/etc/apache24/Includes/maia-1.0.4.conf <<'APACHE'
# the maia package's web interface, as its pkg-message said to serve it
Alias /maia "/usr/local/www/maia"
<Directory "/usr/local/www/maia">
    Require all granted
</Directory>
APACHE
service apache24 restart >/dev/null 2>&1
grep -q maia_sql_dsn "$oldweb/config.php" && fetch -q -o /dev/null "http://127.0.0.1/maia/login.php" 2>/dev/null \
    && ok "Apache serves $oldweb at /maia" || fail "Apache does not serve $oldweb at /maia"
printf 'UPGRADE\nUPGRADE_DB\nUPGRADE_PACKAGE\nUPGRADE_UNLOCK\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade-web.log 2>&1; then
    ok "the upgrade ran to its end"
else
    fail "the upgrade stopped with status $?"
fi
cat /tmp/upgrade-web.log
backup2=$(ls -d /var/backups/maia-upgrade-* 2>/dev/null | sort | tail -n 1)
role_shown /tmp/upgrade-web.log web 'in use' "$oldweb: apache24 serves it"
pkg info -e maia && fail "the maia package is still installed" || ok "the maia package is removed"
[ "$(readlink "$oldweb")" = /usr/local/www/maia-mailguard ] && ok "$oldweb is a link to /usr/local/www/maia-mailguard" \
    || fail "$oldweb is not a link to /usr/local/www/maia-mailguard: $(ls -ld "$oldweb" 2>&1)"
cmp -s php/login.php /usr/local/www/maia-mailguard/login.php && ok "/usr/local/www/maia-mailguard has this version's code" \
    || fail "/usr/local/www/maia-mailguard does not have this version's code"
newcfg=/usr/local/www/maia-mailguard/config.php
grep -q "^ *\$maia_sql_dsn = 'mysql:host=localhost;port=3306;dbname=maia';" "$newcfg" \
    && grep -q "^ *\$maia_dbuser_pass = '$password';" "$newcfg" && grep -q '^ *\$default_session_timeout = 45;' "$newcfg" \
    && ok "its config.php is converted, with the site's setting" || fail "its config.php is not converted: $(grep -e maia_sql_dsn -e session_timeout "$newcfg" 2>&1)"
cmp -s /tmp/config.php.before "$backup2/files$oldweb/config.php" && ok "the old config.php is in the backup folder" \
    || fail "the old config.php is not in the backup folder"

note "the upgraded host, tested as a new one is, with the web interface at /maia"
MAIA_TEST_INSTALLED=1 MAIA_TEST_WEB_URL=http://127.0.0.1/maia sh tests/freebsd/install-and-test.sh \
    || fail "install-and-test.sh found problems, above"

note "second pass: upgrading again changes nothing"
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade-web-again.log 2>&1; then
    ok "the second upgrade ran to its end"
    sed -n '/The upgrade is done/,$p' /tmp/upgrade-web-again.log
else
    fail "the second upgrade stopped with status $?"
    cat /tmp/upgrade-web-again.log
    service maiad onestatus
    tail -n 40 /var/log/maillog
fi
grep -q 'nothing needed changing' /tmp/upgrade-web-again.log && [ "$(backups)" = 2 ] \
    && ok "nothing was changed" || fail "the second upgrade changed something"

note "second pass: rollback.sh puts the package and its web interface back"
sh "$backup2/rollback.sh" && ok "rollback.sh ran to its end" || fail "rollback.sh stopped with status $?"
pkg info -e maia && ok "$(pkg query '%n-%v' maia) is installed again" || fail "the maia package is not installed"
[ -d "$oldweb" ] && [ ! -L "$oldweb" ] && cmp -s /tmp/config.php.before "$oldweb/config.php" \
    && ok "$oldweb is a folder again, with its config.php as it was" || fail "$oldweb is not as it was"
[ ! -e /usr/local/www/maia-mailguard ] && ok "/usr/local/www/maia-mailguard is gone" || fail "/usr/local/www/maia-mailguard is still there"
[ "$(pkg query '%k' maia)" = 1 ] && ok "the package is locked again" || fail "the package is not locked again"

note "third pass: the package removed by pkg before the upgrade, as pkg upgrade can"
rm -f /usr/local/etc/apache24/Includes/maia-1.0.4.conf
service apache24 restart >/dev/null 2>&1
service maiad onestop >/dev/null 2>&1
pkg unlock -y maia >/dev/null
pkg delete -y maia >/dev/null 2>&1
if ! pkg info -e maia && [ -f /usr/local/etc/maia/maiad.conf ] && [ ! -e /usr/local/sbin/maiad ]; then
    ok "the package is gone, and its configuration is left in /usr/local/etc/maia"
else
    fail "the package could not be removed as pkg removes it"
fi
printf 'UPGRADE\nUPGRADE_DB\nUPGRADE_PACKAGE\nUPGRADE_UNLOCK\n' >installer.tmpl
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade-gone.log 2>&1; then
    ok "the upgrade ran to its end"
else
    fail "the upgrade stopped with status $?"
fi
cat /tmp/upgrade-gone.log
grep -q 'The maia package is no longer installed' /tmp/upgrade-gone.log && ok "it says the package is no longer installed" \
    || fail "it does not say the package is no longer installed"
role_shown /tmp/upgrade-gone.log scan 'in use' '/usr/local/etc/maia/maiad.conf: set to start at boot, not running now'
[ "$(readlink /usr/local/etc/maia)" = "$conf" ] && ok "/usr/local/etc/maia is a link to $conf" || fail "/usr/local/etc/maia is not a link to $conf"
cmp -s /tmp/maiad.conf.before "$conf/maiad.conf" && ok "maiad.conf moved to $conf as it was" || fail "maiad.conf did not move as it was"
grep -q "this site's own change" "$conf/templates/digest.tpl" && ok "the changed digest.tpl is kept" || fail "the changed digest.tpl is not kept"
cmp -s freebsd/sbin/maiad /usr/local/sbin/maiad && ok "maiad is this version's" || fail "maiad is not this version's"
service maiad onestatus >/dev/null 2>&1 && ok "maiad runs" || fail "maiad does not run"
MAIA_TEST_INSTALLED=1 MAIA_TEST_NO_WEB=1 sh tests/freebsd/install-and-test.sh || fail "install-and-test.sh found problems, above"
gone_backups=$(backups)
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/upgrade-gone-again.log 2>&1 \
        && grep -q 'nothing needed changing' /tmp/upgrade-gone-again.log && [ "$(backups)" = "$gone_backups" ]; then
    ok "upgrading again changes nothing"
else
    fail "upgrading again changed something, or stopped"
    cat /tmp/upgrade-gone-again.log
fi

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed upgrading from the package"
    exit 1
fi
echo "all checks passed upgrading from the package"
