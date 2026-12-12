#!/bin/sh
# Installs Maia Mailguard on this FreeBSD system with the installer for its
# release, unattended, and then sends mail through it.
#
# For a fresh system that is thrown away afterwards, such as the virtual
# machine of the "freebsd" workflow: it installs packages, changes Postfix
# and Apache, and creates a database and an account. Run as root, from the
# top of the source tree:
#
#   sh tests/freebsd/install-and-test.sh
#
# Needs python3 besides what the installer brings.
set -u

failures=0
ok()   { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
note() { echo; echo "=== $*"; }
# wait_until SECONDS COMMAND...: try the command once a second.
wait_until() {
    _limit=$1
    shift
    _n=0
    while [ "$_n" -lt "$_limit" ]; do
        if "$@" >/dev/null 2>&1; then return 0; fi
        sleep 1
        _n=$((_n + 1))
    done
    return 1
}
sql() { mysql --batch --skip-column-names maia; }

[ "$(id -u)" = 0 ] || { echo "run this as root" >&2; exit 2; }
[ -f installers/freebsd-15.sh ] || { echo "run this from the top of the source tree" >&2; exit 2; }

release=$(freebsd-version -u)
major=${release%%.*}
installer=installers/freebsd-$major.sh
[ -f "$installer" ] || { echo "there is no installer for FreeBSD $major" >&2; exit 2; }

host=mx
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')

note "FreeBSD $release: $installer, unattended"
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
if MAIA_INSTALL_UNATTENDED=1 sh "$installer" </dev/null >/tmp/install.log 2>&1; then
    ok "the installer ran to its end"
else
    fail "the installer stopped with status $?"
fi
echo "--- the installer's output, without pkg's progress"
grep -v -e '^\[[0-9]*/[0-9]*\]' -e '^Fetching ' -e '^Extracting ' -e '^Installing ' -e '^Checking integrity' \
    -e '^Proceed with ' -e '^$' /tmp/install.log | cut -c1-240 | tail -n 400
echo "--- end of the installer's output"

note "what the installer left behind"
pkg info -x '^mysql|^mariadb|^php[0-9]+-[0-9]|^apache24|^postfix|^clamav|^spamassassin|^perl5|^7-zip|^unrar|^rar-' 2>/dev/null \
    | tr '\n' ' '
echo
for file in /usr/local/sbin/maiad /usr/local/etc/maia-mailguard/maiad.conf /usr/local/etc/maia-mailguard/maia.conf \
        /usr/local/www/maia-mailguard/config.php /usr/local/share/maia-mailguard/scripts/configtest.pl; do
    if [ -s "$file" ]; then ok "$file is there"; else fail "$file is missing"; fi
done
tables=$(echo "SHOW TABLES;" | sql 2>&1 | wc -l | tr -d ' ')
if [ "$tables" -ge 20 ]; then ok "the database has Maia's tables ($tables)"; else fail "the database has $tables tables"; fi
if echo "SELECT 1;" | mysql --batch --skip-column-names -u maia -p"$password" maia >/dev/null 2>&1; then
    ok "the maia account can log in to the database with its password"
else
    fail "the maia account cannot log in to the database"
fi

# ClamAV: freshclam, in the installer, needs the Internet and is sometimes
# refused. Without its signatures a signature for the EICAR test file alone
# lets clamd start, which is all this test needs.
note "the virus scanner"
if ls /var/db/clamav/*.c[vl]d >/dev/null 2>&1; then
    echo "signatures from freshclam: $(ls /var/db/clamav | tr '\n' ' ')"
else
    echo "freshclam left no signatures; using one for the EICAR test file alone"
    mkdir -p /var/db/clamav
    echo '44d88612fea8a8f36de82e1278abb02f:68:Eicar-Test-Signature' >/var/db/clamav/test.hdb
    chown -R clamav:clamav /var/db/clamav
fi
service clamav_clamd restart >/dev/null 2>&1 || service clamav_clamd start
if wait_until 180 test -S /var/run/clamav/clamd.sock; then ok "clamd is listening"; else fail "clamd did not start"; fi
service maiad restart >/dev/null 2>&1 || service maiad start

note "services"
for port in 25 80 10024 10025; do
    if wait_until 120 nc -z 127.0.0.1 "$port"; then ok "port $port answers"; else fail "nothing answers on port $port"; fi
done
ps -ax -o user,command | grep -e '[m]aiad' -e '[c]lamd' -e '[m]ysqld' -e '[h]ttpd' -e '[p]hp-fpm' -e '[p]ostfix/master' \
    | cut -c1-110 | sort | uniq -c | sort -rn | head -n 12

note "SpamAssassin's rules"
rules=$(find /var/db/spamassassin -name '*.cf' 2>/dev/null | wc -l | tr -d ' ')
if [ "$rules" -ge 20 ]; then ok "sa-update fetched the rules ($rules files)"; else fail "SpamAssassin has $rules rule files in /var/db/spamassassin"; fi

note "PHP"
if php -m 2>/dev/null | grep -q -x mcrypt; then
    ok "PHP has the mcrypt extension ($(pkg info -x '^php83-(pecl-)?mcrypt' 2>/dev/null | tr '\n' ' '))"
else
    fail "PHP has no mcrypt extension"
fi

note "configtest.pl"
/usr/local/share/maia-mailguard/scripts/configtest.pl >/tmp/configtest.log 2>&1
status=$?
cat /tmp/configtest.log | cut -c1-200
if [ "$status" = 0 ] && ! grep -q -i -e 'FAILED' -e 'not found' -e 'NOT INSTALLED' /tmp/configtest.log; then
    ok "configtest.pl has nothing to complain about"
else
    fail "configtest.pl (status $status) reports problems, above"
fi
# maiad is started as root, so configtest.pl checks that it is root's, in a
# directory only root can change (docs/maiad-install-path.txt). Then once
# more with /usr/local/sbin writable by its group for a moment, which it has
# to report.
if grep -q '^maiad install path *: OK$' /tmp/configtest.log; then
    ok "configtest.pl finds maiad installed as it should be, in /usr/local/sbin"
else
    fail "configtest.pl does not report maiad's install path as OK"
fi
sbin_mode=$(stat -f %Mp%Lp /usr/local/sbin)
chmod g+w /usr/local/sbin
/usr/local/share/maia-mailguard/scripts/configtest.pl >/tmp/configtest-sbin.log 2>&1
chmod "$sbin_mode" /usr/local/sbin
if grep -q '^maiad install path *: WARNING : directory /usr/local/sbin is writable by group or others$' /tmp/configtest-sbin.log; then
    ok "configtest.pl warns when /usr/local/sbin is writable by its group"
else
    fail "configtest.pl does not warn when /usr/local/sbin is writable by its group"
    grep 'maiad install path' /tmp/configtest-sbin.log
fi

# A domain, and a policy that filters: upstream's default policy lets
# everything through.
note "a domain that is filtered"
if /usr/local/share/maia-mailguard/scripts/maiadbtool.pl --add-domain "$fqdn" >/tmp/add-domain.log 2>&1; then
    ok "maiadbtool.pl added the domain $fqdn"
else
    fail "maiadbtool.pl --add-domain: $(tail -n 5 /tmp/add-domain.log | tr '\n' ' ')"
fi
echo "UPDATE policy SET virus_lover = 'N', spam_lover = 'N', banned_files_lover = 'Y', bad_header_lover = 'Y',
          bypass_virus_checks = 'N', bypass_spam_checks = 'N', bypass_banned_checks = 'Y', bypass_header_checks = 'Y',
          discard_viruses = 'N', discard_spam = 'N', spam_modifies_subj = 'N',
          spam_tag_level = 1, spam_tag2_level = 5, spam_kill_level = 5;" | sql \
    || fail "the policies could not be set"
pw useradd tester -m -s /usr/sbin/nologin >/dev/null 2>&1 || true
recipient=tester@$fqdn

note "mail through Postfix, the filter, and back"
send() {
    python3 tests/freebsd/send-mail.py --to "$recipient" --kind "$1" --subject "$2"
    _status=$?
    case "$_status" in
        0) ok "$2: accepted by Postfix" ;;
        3) echo "skip - $2: the program to make that archive is not installed" ;;
        *) fail "$2: not accepted" ;;
    esac
    return "$_status"
}
delivered() { grep -q "^Subject: $1\$" /var/mail/tester 2>/dev/null; }
quarantined() {
    echo "SELECT COUNT(*) FROM maia_mail m JOIN maia_mail_recipients r ON r.mail_id = m.id
           WHERE m.subject = '$1' AND r.type IN ($2);" | sql | tr -d '[:space:]'
}
caught() { [ "$(quarantined "$1" "$2")" = 1 ]; }

send clean "Maia clean test"
if wait_until 240 delivered "Maia clean test"; then
    ok "the clean message went through the filter and into the mailbox"
else
    fail "the clean message did not arrive in the mailbox"
fi
if grep -q '^X-Virus-Scanned\|^X-Spam' /var/mail/tester 2>/dev/null; then
    ok "it carries the filter's headers"
else
    fail "the delivered message has no header from the filter"
fi

send spam "Maia GTUBE test"
if wait_until 240 caught "Maia GTUBE test" "'S','P'"; then
    ok "the GTUBE message is in the spam quarantine"
else
    fail "the GTUBE message is not in the spam quarantine ($(quarantined 'Maia GTUBE test' "'S','P'"))"
fi

for kind in virus zip-virus rar-virus 7z-virus; do
    subject="Maia EICAR test, $kind"
    if send "$kind" "$subject"; then
        if wait_until 240 caught "$subject" "'V'"; then
            ok "$subject: in the virus quarantine"
        else
            fail "$subject: not in the virus quarantine ($(quarantined "$subject" "'V'"))"
        fi
    fi
done
sleep 5
if grep -q -e '^Subject: Maia GTUBE test' -e '^Subject: Maia EICAR test' /var/mail/tester 2>/dev/null; then
    fail "spam or a virus was delivered to the mailbox"
else
    ok "neither spam nor a virus was delivered"
fi
echo "what the filter recorded:"
echo "SELECT r.type, m.subject FROM maia_mail m JOIN maia_mail_recipients r ON r.mail_id = m.id ORDER BY m.id;" | sql

note "the web interface"
page=$(fetch -q -o - "http://127.0.0.1/maia-mailguard/login.php" 2>&1)
if echo "$page" | grep -q 'id="loginform"'; then
    ok "the login page is served"
else
    fail "no login form at http://127.0.0.1/maia-mailguard/login.php: $(echo "$page" | head -n 5 | cut -c1-200)"
fi
if page=$(fetch -q -o - "http://127.0.0.1/maia-mailguard/admin/configtest.php" 2>&1); then :; else
    fail "admin/configtest.php could not be fetched: $(echo "$page" | head -n 2 | cut -c1-200)"
fi
echo "$page" | sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' | tr -s ' \t' ' ' | grep -v '^ *$' | cut -c1-160 | head -n 80
if echo "$page" | grep -q -i -e 'Fatal error' -e 'Parse error' -e 'Uncaught'; then
    fail "admin/configtest.php ends in a PHP error"
elif echo "$page" | grep -q -i 'FAILED'; then
    fail "admin/configtest.php reports a failure, above"
else
    ok "admin/configtest.php has nothing to complain about"
fi

if [ "$failures" -gt 0 ]; then
    note "the mail log's last lines"
    tail -n 120 /var/log/maillog 2>/dev/null | cut -c1-260
    echo
    echo "$failures check(s) failed on FreeBSD $release"
    exit 1
fi
echo
echo "all checks passed on FreeBSD $release"
