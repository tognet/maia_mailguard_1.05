#!/bin/bash
# Installs the web interface alone on this Debian 13 system with
# installers/debian-13-web-only.sh, unattended, and checks it: the login
# page and admin/configtest.php work, config.php is readable by PHP and no
# other account, and Postfix sends mail without a content_filter, both what
# sendmail is given (cron's mail, the system's) and what the web interface
# sends through 127.0.0.1:10025. Then it runs the installer again, which
# upgrades: nothing changes, and with a content_filter left over from
# before 1.0.6, the upgrade says how to take it out.
#
# The database a web-only host uses is on another server. This test puts
# MariaDB on this one, with Maia's tables, before it installs, as that
# server would have it.
#
# For a fresh system that is thrown away afterwards, such as the container of
# the "linux-installers" workflow. Run as root, from the top of the source
# tree:
#
#   bash tests/linux/web-only-and-test.sh
set -u

failures=0
ok()   { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
note() { echo; echo "=== $*"; }
# wait_until SECONDS COMMAND...: try the command once a second.
wait_until() {
    local limit=$1 n=0
    shift
    while [ "$n" -lt "$limit" ]; do
        if "$@" >/dev/null 2>&1; then return 0; fi
        sleep 1
        n=$((n + 1))
    done
    return 1
}

[ -f installers/debian-13-web-only.sh ] || { echo "run this from the top of the source tree" >&2; exit 2; }

# The PEAR modules must come from Composer, not files/pear: a system where
# Composer does not work shows here (composer_fallback, in installer-lib.sh).
export MAIA_COMPOSER_REQUIRED=1
. /etc/os-release

host=web
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')

note "the database, as the database server would have it"
export DEBIAN_FRONTEND=noninteractive
if apt-get update -q >/tmp/db.log 2>&1 && apt-get install -y -q mariadb-server >>/tmp/db.log 2>&1; then
    systemctl start mariadb
    mariadb <<SQL
CREATE DATABASE maia CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER 'maia'@'localhost' IDENTIFIED BY '$password';
GRANT CREATE, DROP, ALTER, SELECT, INSERT, UPDATE, DELETE ON maia.* TO 'maia'@'localhost';
SQL
    mariadb maia <files/maia-mysql-linux.sql && ok "MariaDB has the database maia, with Maia's tables" \
        || fail "Maia's tables could not be created"
else
    tail -n 20 /tmp/db.log
    fail "MariaDB could not be installed"
    exit 1
fi

note "$PRETTY_NAME: installers/debian-13-web-only.sh, unattended"
cat >installer.tmpl <<TMPL
HOST=$host
FQDN=$fqdn
DOMAIN=$domain
DBSERVER=localhost
DBUSER=maia
DBNAME=maia
MAIAPASS=$password
WEBSRV=$fqdn
TMPL
if MAIA_INSTALL_UNATTENDED=1 bash installers/debian-13-web-only.sh </dev/null >/tmp/install.log 2>&1; then
    ok "the installer ran to its end"
else
    fail "the installer stopped with status $?"
    grep -v -e '^Get:' -e '^Selecting' -e '^Preparing' -e '^Unpacking' -e '^Setting up' \
        -e '^Processing' /tmp/install.log | cut -c1-240 | tail -n 80
fi

note "what it installed"
got=$(stat -c '%U:%G %a' /var/www/html/maia/config.php 2>&1)
[ "$got" = "root:www-data 640" ] && ok "config.php is root:www-data, mode 640" \
    || fail "config.php is '$got', not 'root:www-data 640'"
[ ! -e /usr/local/sbin/maiad ] && [ ! -e /etc/maia ] && ok "there is no maiad, and no /etc/maia" \
    || fail "maiad or /etc/maia is here"

note "Postfix"
postconf -n | grep -E '^(inet_interfaces|content_filter|myhostname|mydomain|relayhost) '
[ -z "$(postconf -h content_filter)" ] && ok "Postfix has no content_filter" \
    || fail "Postfix hands mail to $(postconf -h content_filter)"
[ "$(postconf -h inet_interfaces)" = loopback-only ] && ok "Postfix listens on this host only" \
    || fail "Postfix listens on $(postconf -h inet_interfaces)"
grep -q '^127\.0\.0\.1:10025[[:space:]]' /etc/postfix/master.cf && ok "Postfix takes mail on 127.0.0.1:10025" \
    || fail "master.cf has no 127.0.0.1:10025 service"

note "mail it sends"
id tester >/dev/null 2>&1 || useradd -m -s /usr/sbin/nologin tester
mailbox=/var/mail/tester
delivered() { grep -q "^Subject: $1\$" "$mailbox" 2>/dev/null; }
printf 'From: root@%s\nTo: tester@%s\nSubject: through sendmail\n\nSent with sendmail.\n' "$fqdn" "$fqdn" \
    | /usr/sbin/sendmail -f "root@$fqdn" "tester@$fqdn"
wait_until 60 delivered "through sendmail" && ok "mail sent with sendmail is delivered" \
    || fail "mail sent with sendmail is not delivered"
# as the web interface sends it: to its smtp_server and smtp_port
perl -MNet::SMTP -e '
    my $s = Net::SMTP->new("127.0.0.1", Port => 10025, Timeout => 30) or die "no answer on 10025\n";
    $s->mail("maia\@$ARGV[0]") && $s->to("tester\@$ARGV[0]") && $s->data
        && $s->datasend("From: maia\@$ARGV[0]\nTo: tester\@$ARGV[0]\nSubject: through 10025\n\nAs the web interface sends it.\n")
        && $s->dataend or die "refused: " . $s->message;
    $s->quit;
' "$fqdn" && ok "127.0.0.1:10025 takes the mail" || fail "127.0.0.1:10025 does not take the mail"
wait_until 60 delivered "through 10025" && ok "mail through 127.0.0.1:10025 is delivered" \
    || fail "mail through 127.0.0.1:10025 is not delivered"
# (Postfix removes a message from its queue a moment after it is delivered)
queue_empty() { postqueue -p 2>&1 | grep -q 'Mail queue is empty'; }
if wait_until 30 queue_empty; then
    ok "Postfix's queue is empty"
else
    fail "mail waits in Postfix's queue:"; postqueue -p 2>&1 | head -n 20
fi

note "the web interface"
page=$(curl -s -S --max-time 30 "http://127.0.0.1/maia/login.php" 2>&1)
if echo "$page" | grep -q 'id="loginform"'; then
    ok "the login page is served"
else
    fail "no login form at http://127.0.0.1/maia/login.php: $(echo "$page" | head -n 5 | cut -c1-200)"
fi
page=$(curl -s -S --max-time 60 "http://127.0.0.1/maia/admin/configtest.php" 2>&1)
echo "$page" | sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' | tr -s ' \t' ' ' | grep -v '^ *$' | cut -c1-160 | head -n 80
if echo "$page" | grep -q -i -e 'Fatal error' -e 'Parse error' -e 'Uncaught'; then
    fail "admin/configtest.php ends in a PHP error"
elif ! echo "$page" | grep -q -i 'mcrypt'; then
    fail "admin/configtest.php did not run to its end: no mcrypt row"
elif echo "$page" | grep -q -i 'FAILED'; then
    fail "admin/configtest.php reports a failure, above"
else
    ok "admin/configtest.php has nothing to complain about"
fi

note "the installer again, which upgrades: nothing changes"
printf 'UPGRADE\n' >installer.tmpl
MAIA_INSTALL_UNATTENDED=1 bash installers/debian-13-web-only.sh </dev/null >/tmp/upgrade.log 2>&1
status=$?
sed -n '/What this host does/,/^$/p;/The upgrade is done/,$p' /tmp/upgrade.log | cut -c1-200
[ "$status" = 0 ] && ok "the upgrade ran to its end" || fail "the upgrade stopped with status $status"
grep -q 'nothing needed changing' /tmp/upgrade.log && ok "nothing needed changing" \
    || fail "the upgrade changed something"
grep -q 'postconf -X content_filter' /tmp/upgrade.log && fail "the upgrade says to take out a content_filter there is not" \
    || ok "the upgrade says nothing about a content_filter"

note "a content_filter left over from before 1.0.6: the upgrade says how to take it out"
postconf -e 'content_filter=maia:[127.0.0.1]:10024'
MAIA_INSTALL_UNATTENDED=1 bash installers/debian-13-web-only.sh </dev/null >/tmp/upgrade-filter.log 2>&1
sed -n '/The upgrade is done/,$p' /tmp/upgrade-filter.log | cut -c1-200
grep -q 'postconf -X content_filter' /tmp/upgrade-filter.log && ok "the upgrade says how to take it out" \
    || fail "the upgrade says nothing about the content_filter"
[ "$(postconf -h content_filter)" = 'maia:[127.0.0.1]:10024' ] && ok "and leaves Postfix as it is" \
    || fail "the upgrade changed Postfix's content_filter"
postconf -X content_filter

# The exchange login method is gone in 1.0.6: a config.php that still names
# it is said, and left as it is
note "a config.php that logs users in with the exchange method: the upgrade says to use imap"
cfg=/var/www/html/maia/config.php
cp -p "$cfg" /tmp/config.php-before-exchange
perl -pi -e 's/^(\s*)\$auth_method\s*=.*/$1\$auth_method = "exchange";/' "$cfg"
MAIA_INSTALL_UNATTENDED=1 bash installers/debian-13-web-only.sh </dev/null >/tmp/upgrade-exchange.log 2>&1
sed -n '/The upgrade is done/,$p' /tmp/upgrade-exchange.log | cut -c1-200
grep -q 'logs users in with the exchange method, which this version removed' /tmp/upgrade-exchange.log \
    && grep -q 'auth_method = "imap";' /tmp/upgrade-exchange.log \
    && ok "the upgrade says the exchange method is gone, and to use imap" \
    || fail "the upgrade says nothing about the exchange method"
grep -q '^ *\$auth_method = "exchange";$' "$cfg" && ok "and leaves config.php as it is" \
    || fail "the upgrade changed config.php"
cp -p /tmp/config.php-before-exchange "$cfg"

echo
if [ "$failures" -gt 0 ]; then
    echo "$failures check(s) failed with installers/debian-13-web-only.sh"
    exit 1
fi
echo "all checks passed with installers/debian-13-web-only.sh"
