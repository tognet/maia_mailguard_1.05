#!/bin/bash
# Installs Maia Mailguard on this Linux system with the installer for it,
# unattended, and then sends mail through it.
#
# For a fresh system that is thrown away afterwards, such as the container of
# the "linux-installers" workflow: it installs packages, changes Postfix and
# Apache, and creates a database and an account. Run as root, from the top of
# the source tree, naming the installer or letting /etc/os-release pick it:
#
#   bash tests/linux/install-and-test.sh [debian-12|debian-13|ubuntu-24|rocky-9]
#
# Needs python3 besides what the installer brings.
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
sql() { mysql --batch --skip-column-names maia; }
port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

[ "$(id -u)" = 0 ] || { echo "run this as root" >&2; exit 2; }
[ -f installers/debian-12.sh ] || { echo "run this from the top of the source tree" >&2; exit 2; }

if [ $# -gt 0 ]; then
    installer=$1
else
    . /etc/os-release
    case "$ID" in
        debian) installer=debian-${VERSION_ID%%.*} ;;
        ubuntu) installer=ubuntu-${VERSION_ID%%.*} ;;
        rocky)  installer=rocky-${VERSION_ID%%.*} ;;
        *)      installer=$ID-${VERSION_ID%%.*} ;;
    esac
fi
[ -f "installers/$installer.sh" ] || { echo "there is no installer installers/$installer.sh" >&2; exit 2; }
case "$installer" in
    rocky-*) family=rhel;   clamd_unit=clamd@scan;    clamd_group=virusgroup; web_user=apache ;;
    *)       family=debian; clamd_unit=clamav-daemon; clamd_group=clamav;     web_user=www-data ;;
esac

host=mx
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')

note "$(. /etc/os-release; echo "$PRETTY_NAME"): installers/$installer.sh, unattended"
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
if MAIA_INSTALL_UNATTENDED=1 bash "installers/$installer.sh" </dev/null >/tmp/install.log 2>&1; then
    ok "the installer ran to its end"
else
    fail "the installer stopped with status $?"
fi
echo "--- what the installer reported as a problem"
grep -i -E 'no match for argument|unable to find a match|^error|^E: |not found|cannot|can.t locate|conflict|failed|no such file' /tmp/install.log \
    | grep -v -i -e 'htmlpurifier' -e 'Errors[A-Za-z]*\.php' | cut -c1-240 | sort | uniq -c | sort -rn | head -n 60
echo "--- the installer's output, without the package managers' progress"
grep -v -E -e '^(Get|Hit|Ign|Fetched|Selecting|Preparing|Unpacking|Setting up|Processing triggers|Reading|Building|Downloading|Installing|Verifying|Running scriptlet|Complete!|Dependencies resolved|Transaction|Upgrading|Cleanup|  Installing|  Verifying|  Running|  Preparing|  Cleanup)' \
    -e '^\(Reading database' -e '^$' -e '^-->' -e '^\[' /tmp/install.log | cut -c1-240 | tail -n 150
echo "--- end of the installer's output"

note "what the installer left behind"
for file in /usr/local/sbin/maiad /etc/maia/maiad.conf /etc/maia/maia.conf \
        /var/www/html/maia/config.php /var/lib/maia/scripts/configtest.pl; do
    if [ -s "$file" ]; then ok "$file is there"; else fail "$file is missing"; fi
done
if [ "$(readlink /var/lib/maia/maiad)" = /usr/local/sbin/maiad ]; then
    ok "/var/lib/maia/maiad is a link to /usr/local/sbin/maiad"
else
    fail "/var/lib/maia/maiad is not a link to /usr/local/sbin/maiad: $(ls -l /var/lib/maia/maiad 2>&1)"
fi
# clamd reads the files maiad puts there through the group, so the directory
# has to be in the virus scanner's group and pass it on to what is made in it.
tmp_owner=$(stat -c '%G %a' /var/lib/maia/tmp 2>&1)
if [ "$tmp_owner" = "$clamd_group 2775" ]; then
    ok "/var/lib/maia/tmp is in group $clamd_group, mode 2775"
else
    fail "/var/lib/maia/tmp is '$tmp_owner', not '$clamd_group 2775'"
fi
if command -v 7zz >/dev/null || command -v 7z >/dev/null || command -v 7za >/dev/null; then
    ok "7-Zip is installed"
else
    fail "7-Zip is not installed"
fi
tables=$(echo "SHOW TABLES;" | sql 2>&1 | wc -l)
if [ "$tables" -ge 20 ]; then ok "the database has Maia's tables ($tables)"; else fail "the database has $tables tables"; fi
if echo "SELECT 1;" | mysql --batch --skip-column-names -u maia -p"$password" maia >/dev/null 2>&1; then
    ok "the maia account can log in to the database with its password"
else
    fail "the maia account cannot log in to the database"
fi

# ClamAV: freshclam needs the Internet and is sometimes refused. Without its
# signatures, a signature for the EICAR test file alone lets clamd start,
# which is all this test needs.
note "the virus scanner"
wait_until 240 sh -c 'ls /var/lib/clamav/main.c[vl]d /var/lib/clamav/daily.c[vl]d' || true
if ls /var/lib/clamav/*.c[vl]d >/dev/null 2>&1; then
    echo "signatures from freshclam: $(ls /var/lib/clamav | tr '\n' ' ')"
else
    echo "freshclam left no signatures; using one for the EICAR test file alone"
    mkdir -p /var/lib/clamav
    echo '44d88612fea8a8f36de82e1278abb02f:68:Eicar-Test-Signature' >/var/lib/clamav/test.hdb
    chown -R --reference=/var/lib/clamav /var/lib/clamav/test.hdb 2>/dev/null || true
fi
systemctl restart "$clamd_unit" || systemctl start "$clamd_unit"
if wait_until 240 test -S /run/clamav/clamd.ctl; then
    ok "clamd is listening on /run/clamav/clamd.ctl"
else
    fail "clamd is not listening on /run/clamav/clamd.ctl"
    systemctl status "$clamd_unit" --no-pager 2>&1 | tail -n 15
fi
systemctl restart maiad

note "services"
for port in 25 80 3306 10024 10025; do
    if wait_until 120 port_open "$port"; then ok "port $port answers"; else fail "nothing answers on port $port"; fi
done
for unit in maiad "$clamd_unit" postfix mariadb; do
    state=$(systemctl is-active "$unit" 2>&1)
    if [ "$state" = active ]; then ok "$unit is running"; else fail "$unit is $state"; fi
done
ps -e -o user:12,args | grep -e '[m]aiad' -e '[c]lamd' -e '[m]ariadbd' -e '[m]ysqld' -e '[a]pache2' -e '[h]ttpd' -e '[p]hp-fpm' \
    -e '[p]ostfix/master' | cut -c1-110 | sort | uniq -c | sort -rn | head -n 12

note "PHP"
php -m 2>/dev/null | grep -i -x mcrypt >/dev/null && echo "PHP's command line has the mcrypt extension" \
    || echo "PHP's command line has no mcrypt extension (configtest.php below says what the web interface uses)"

note "configtest.pl"
su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl >/tmp/configtest.log 2>&1
status=$?
cut -c1-200 /tmp/configtest.log
if [ "$status" = 0 ] && ! grep -q -i -e 'FAILED' -e 'not found' -e 'NOT INSTALLED' /tmp/configtest.log; then
    ok "configtest.pl has nothing to complain about"
else
    fail "configtest.pl (status $status) reports problems, above"
fi
if grep -q '^maiad install path *: OK$' /tmp/configtest.log; then
    ok "configtest.pl finds maiad installed as it should be, in /usr/local/sbin, with the link"
else
    fail "configtest.pl does not report maiad's install path as OK"
fi

# A domain, and a policy that filters: upstream's default policy lets
# everything through.
note "a domain that is filtered"
if /var/lib/maia/scripts/maiadbtool.pl --add-domain "$fqdn" >/tmp/add-domain.log 2>&1; then
    ok "maiadbtool.pl added the domain $fqdn"
else
    fail "maiadbtool.pl --add-domain: $(tail -n 5 /tmp/add-domain.log | tr '\n' ' ')"
fi
echo "UPDATE policy SET virus_lover = 'N', spam_lover = 'N', banned_files_lover = 'Y', bad_header_lover = 'Y',
          bypass_virus_checks = 'N', bypass_spam_checks = 'N', bypass_banned_checks = 'Y', bypass_header_checks = 'Y',
          discard_viruses = 'N', discard_spam = 'N', spam_modifies_subj = 'N',
          spam_tag_level = 1, spam_tag2_level = 5, spam_kill_level = 5;" | sql \
    || fail "the policies could not be set"
useradd -m -s /usr/sbin/nologin tester >/dev/null 2>&1 || true
recipient=tester@$fqdn
mailbox=/var/mail/tester
[ -d /var/mail ] || mailbox=/var/spool/mail/tester

note "mail through Postfix, the filter, and back"
send() {
    python3 tests/freebsd/send-mail.py --to "$recipient" --kind "$1" --subject "$2"
    local status=$?
    case "$status" in
        0) ok "$2: accepted by Postfix" ;;
        3) echo "skip - $2: the program to make that archive is not installed" ;;
        *) fail "$2: not accepted" ;;
    esac
    return "$status"
}
delivered() { grep -q "^Subject: $1\$" "$mailbox" 2>/dev/null; }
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
if grep -q '^X-Virus-Scanned\|^X-Spam' "$mailbox" 2>/dev/null; then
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

# Plain, and in ZIP and 7z archives: clamd has to read the parts maiad
# unpacked into its temp directory.
for kind in virus zip-virus 7z-virus; do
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
if grep -q -e '^Subject: Maia GTUBE test' -e '^Subject: Maia EICAR test' "$mailbox" 2>/dev/null; then
    fail "spam or a virus was delivered to the mailbox"
else
    ok "neither spam nor a virus was delivered"
fi
if journalctl --no-pager -q 2>/dev/null | grep -q -e 'ALL VIRUS SCANNERS FAILED' -e 'File path check failure'; then
    fail "clamd could not read what maiad gave it, or the scan failed:"
    journalctl --no-pager -q | grep -e 'ALL VIRUS SCANNERS FAILED' -e 'File path check failure' | tail -n 5 | cut -c1-240
else
    ok "clamd read every part maiad gave it"
fi
echo "what the filter recorded:"
echo "SELECT r.type, m.subject FROM maia_mail m JOIN maia_mail_recipients r ON r.mail_id = m.id ORDER BY m.id;" | sql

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
# Mail stored encrypted can be read in the web interface only with the mcrypt
# extension or phpseclib's mcrypt_compat.
if echo "$page" | sed -e 's/<[^>]*>/ /g' | grep -q -i -e 'mcrypt extension version' -e "mcrypt_compat (no mcrypt"; then
    ok "the web interface can decrypt mail stored encrypted ($(echo "$page" | sed -e 's/<[^>]*>/ /g' | grep -o -i -e 'mcrypt extension version [0-9.]*' -e "phpseclib's mcrypt_compat" | head -n 1))"
else
    fail "the web interface has neither the mcrypt extension nor phpseclib's mcrypt_compat"
fi

if [ "$failures" -gt 0 ]; then
    note "the system log's last lines"
    journalctl --no-pager -q -n 150 2>/dev/null | cut -c1-260
    echo
    echo "$failures check(s) failed with installers/$installer.sh"
    exit 1
fi
echo
echo "all checks passed with installers/$installer.sh"
