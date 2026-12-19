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
#
# With MAIA_TEST_INSTALLED=1 it installs nothing and tests the install that is
# there: tests/freebsd/upgrade-and-test.sh tests an upgraded one so. With
# MAIA_TEST_NO_WEB=1 as well it leaves out the web interface, for a host
# that has only the scanner (tests/freebsd/package-upgrade-and-test.sh);
# MAIA_TEST_WEB_URL gives the web interface's address, if it is not
# http://127.0.0.1/maia-mailguard.
set -u
no_web=${MAIA_TEST_NO_WEB:-0}
# where the web interface is served: MAIA_TEST_WEB_URL for another place
web_url=${MAIA_TEST_WEB_URL:-http://127.0.0.1/maia-mailguard}

failures=0
ok()   { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
note() { echo; echo "=== $*"; }
# maiad's syslog files, and how big they were when the test started: what
# maiad logs from then on is checked for virus scanners that failed
maiad_logs_start=/tmp/maiad-logs-at-start
# admin/configtest.php's page, for tests/warnings.sh
rm -f /tmp/configtest-php.html
for f in /var/log/maillog /var/log/maiad.log /var/log/maia/maiad.log; do
    echo "$f $(wc -c 2>/dev/null <"$f" | tr -d ' ')"
done >"$maiad_logs_start"
maiad_logged() {
    while read -r f n; do
        [ -f "$f" ] && tail -c "+$((${n:-0} + 1))" "$f"
    done <"$maiad_logs_start"
}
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

# The PEAR modules must come from Composer, not files/pear: a system where
# Composer does not work shows here (composer_fallback, in installer-lib.sh).
export MAIA_COMPOSER_REQUIRED=1

release=$(freebsd-version -u)
major=${release%%.*}
installer=installers/freebsd-$major.sh
[ -f "$installer" ] || { echo "there is no installer for FreeBSD $major" >&2; exit 2; }

host=mx
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')

if [ "${MAIA_TEST_INSTALLED:-0}" = 1 ]; then
    # tests/freebsd/upgrade-and-test.sh: the install is there already, upgraded
    note "FreeBSD $release: the install that is here"
    password=$(sed -n "s/^\$password *= *'\(.*\)';.*/\1/p" /usr/local/etc/maia-mailguard/maia.conf)
else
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
fi

note "what the installer left behind"
pkg info -x '^mysql|^mariadb|^php[0-9]+-[0-9]|^apache24|^postfix|^clamav|^spamassassin|^perl5|^7-zip|^unrar|^rar-' 2>/dev/null \
    | tr '\n' ' '
echo
web_config=/usr/local/www/maia-mailguard/config.php
[ "$no_web" = 1 ] && web_config=
for file in /usr/local/sbin/maiad /usr/local/etc/maia-mailguard/maiad.conf /usr/local/etc/maia-mailguard/maia.conf \
        $web_config /usr/local/share/maia-mailguard/scripts/configtest.pl; do
    if [ -s "$file" ]; then ok "$file is there"; else fail "$file is missing"; fi
done
# the configuration files hold the database password: root's, readable by
# the group that needs them, and by no other account
private() {
    _got=$(stat -f '%Su:%Sg %Lp' "$1" 2>&1)
    if [ "$_got" = "root:$2 640" ]; then ok "$1 is root:$2, mode 640"; else fail "$1 is '$_got', not 'root:$2 640'"; fi
}
private /usr/local/etc/maia-mailguard/maiad.conf vscan
private /usr/local/etc/maia-mailguard/maia.conf vscan
[ -n "$web_config" ] && private "$web_config" www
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
ports="25 80 10024 10025"
[ "$no_web" = 1 ] && ports="25 10024 10025"
for port in $ports; do
    if wait_until 120 nc -z 127.0.0.1 "$port"; then ok "port $port answers"; else fail "nothing answers on port $port"; fi
done
ps -ax -o user,command | grep -e '[m]aiad' -e '[c]lamd' -e '[m]ysqld' -e '[h]ttpd' -e '[p]hp-fpm' -e '[p]ostfix/master' \
    | cut -c1-110 | sort | uniq -c | sort -rn | head -n 12

note "SpamAssassin's rules"
rules=$(find /var/db/spamassassin -name '*.cf' 2>/dev/null | wc -l | tr -d ' ')
if [ "$rules" -ge 20 ]; then ok "sa-update fetched the rules ($rules files)"; else fail "SpamAssassin has $rules rule files in /var/db/spamassassin"; fi

if [ "$no_web" != 1 ]; then
    note "PHP"
    if php -m 2>/dev/null | grep -q -x mcrypt; then
        ok "PHP has the mcrypt extension ($(pkg info -x '^php83-(pecl-)?mcrypt' 2>/dev/null | tr '\n' ' '))"
    else
        fail "PHP has no mcrypt extension"
    fi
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

# A new install takes messages of up to 25 MB: Postfix, maiad
# (maia_config.size_limit), and the database server, which has to take a
# quarantined message whole, in one row (max_allowed_packet). An upgraded
# install keeps the site's limits.
if [ "${MAIA_TEST_INSTALLED:-0}" != 1 ]; then
    note "message size"
    pf_size=$(postconf -h message_size_limit 2>/dev/null)
    if [ "$pf_size" = 26214400 ]; then
        ok "Postfix takes messages of up to 25 MB (message_size_limit)"
    else
        fail "Postfix's message_size_limit is $pf_size, not 26214400"
    fi
    db_size=$(echo "SELECT size_limit FROM maia_config WHERE id = 0;" | sql | tr -d '[:space:]')
    if [ "$db_size" = 26214400 ]; then
        ok "maiad takes messages of up to 25 MB (maia_config.size_limit)"
    else
        fail "maia_config.size_limit is $db_size, not 26214400"
    fi
    packet=$(echo 'SELECT @@max_allowed_packet;' | sql | tr -d '[:space:]')
    if [ "${packet:-0}" -ge 26215424 ] 2>/dev/null; then
        ok "the database server takes rows of up to $packet bytes (max_allowed_packet)"
    else
        fail "the database server's max_allowed_packet is $packet, below 26215424"
    fi
    if grep -q '^Message size limit *: OK' /tmp/configtest.log; then
        ok "configtest.pl finds the message size limit OK"
    else
        fail "configtest.pl does not report the message size limit as OK: $(grep '^Message size limit' /tmp/configtest.log)"
    fi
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
    # KIND SUBJECT [more options for send-mail.py, such as --size BYTES]
    _subject=$2
    _kind=$1
    shift 2
    python3 tests/freebsd/send-mail.py --to "$recipient" --kind "$_kind" --subject "$_subject" "$@"
    _status=$?
    case "$_status" in
        0) ok "$_subject: accepted by Postfix" ;;
        3) echo "skip - $_subject: the program to make that archive is not installed" ;;
        *) fail "$_subject: not accepted" ;;
    esac
    return "$_status"
}
# Mail and quarantined copies from an earlier run of this test on this host
# (the upgrade tests run it more than once) do not count: only what comes
# after this point.
mail_from=$(wc -c 2>/dev/null </var/mail/tester | tr -d ' ')
first_id=$(echo "SELECT COALESCE(MAX(id), 0) FROM maia_mail;" | sql | tr -d '[:space:]')
new_mail() { tail -c "+$((${mail_from:-0} + 1))" /var/mail/tester 2>/dev/null; }
delivered() { new_mail | grep -q "^Subject: $1\$"; }
quarantined() {
    echo "SELECT COUNT(*) FROM maia_mail m JOIN maia_mail_recipients r ON r.mail_id = m.id
           WHERE m.subject = '$1' AND r.type IN ($2) AND m.id > ${first_id:-0};" | sql | tr -d '[:space:]'
}
caught() { [ "$(quarantined "$1" "$2")" = 1 ]; }

send clean "Maia clean test"
if wait_until 240 delivered "Maia clean test"; then
    ok "the clean message went through the filter and into the mailbox"
else
    fail "the clean message did not arrive in the mailbox"
fi
if new_mail | grep -q '^X-Virus-Scanned\|^X-Spam'; then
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
# 20 MB, with the EICAR test file: more than Postfix's own default (10 MB),
# maiad's limit before 1.0.6 (1 MB) and MariaDB's max_allowed_packet (16
# MB), within the 25 MB a new install takes. It is quarantined whole.
if [ "${MAIA_TEST_INSTALLED:-0}" != 1 ]; then
    subject="Maia EICAR test, 20 MB"
    if send virus "$subject" --size 20000000; then
        if wait_until 300 caught "$subject" "'V'"; then
            stored=$(echo "SELECT MAX(LENGTH(contents)) FROM maia_mail WHERE subject = '$subject' AND id > ${first_id:-0};" | sql | tr -d '[:space:]')
            if [ "${stored:-0}" -ge 20000000 ] 2>/dev/null; then
                ok "$subject: in the virus quarantine, whole ($stored bytes)"
            else
                fail "$subject: in the virus quarantine, but $stored bytes of it, not 20000000 or more"
            fi
        else
            fail "$subject: not in the virus quarantine ($(quarantined "$subject" "'V'"))"
        fi
    fi
fi
sleep 5
if new_mail | grep -q -e '^Subject: Maia GTUBE test' -e '^Subject: Maia EICAR test'; then
    fail "spam or a virus was delivered to the mailbox"
else
    ok "neither spam nor a virus was delivered"
fi
# A virus scanner that failed: maiad then goes on to the next, the backup
# scanner (clamscan) last, which still finds the test viruses, only slowly.
# clamd has to scan the mail itself.
scanner_failed=$(maiad_logged | grep -e 'av-scanner FAILED' -e 'ask_av (.*) FAILED' \
    -e 'all primary virus scanners failed' -e 'ALL VIRUS SCANNERS FAILED' -e 'File path check failure')
if [ -n "$scanner_failed" ]; then
    fail "a virus scanner failed, and maiad went on to the next:"
    echo "$scanner_failed" | tail -n 5 | cut -c1-240
else
    ok "clamd scanned the mail itself: no virus scanner failed"
fi
echo "what the filter recorded:"
echo "SELECT r.type, m.subject FROM maia_mail m JOIN maia_mail_recipients r ON r.mail_id = m.id ORDER BY m.id;" | sql

if [ "$no_web" != 1 ]; then
    note "the web interface"
    page=$(fetch -q -o - "$web_url/login.php" 2>&1)
    if echo "$page" | grep -q 'id="loginform"'; then
        ok "the login page is served"
    else
        fail "no login form at $web_url/login.php: $(echo "$page" | head -n 5 | cut -c1-200)"
    fi
    # the folder's own address: index.php must be its index page, in the
    # installer's Apache setup. It sends the browser on, to login.php when
    # no one is logged in (else to welcome.php); the redirect is not
    # followed, as later ones go to the host's name.
    if [ -z "${MAIA_TEST_WEB_URL:-}" ]; then
        got=$(python3 - "$web_url/" <<'PY' 2>&1
import sys, urllib.parse, http.client
u = urllib.parse.urlsplit(sys.argv[1])
c = http.client.HTTPConnection(u.hostname, u.port or 80, timeout=30)
c.request("GET", u.path)
r = c.getresponse()
print(r.status, r.getheader("Location") or "")
PY
)
        case "$got" in
            30[0-9]\ *login.php*|30[0-9]\ *welcome.php*) ok "$web_url/ is served by index.php" ;;
            *) fail "$web_url/ is not served by index.php: $(echo "$got" | tail -n 1 | cut -c1-200)" ;;
        esac
    fi
    if page=$(fetch -q -o - "$web_url/admin/configtest.php" 2>&1); then :; else
        fail "admin/configtest.php could not be fetched: $(echo "$page" | head -n 2 | cut -c1-200)"
    fi
    printf '%s\n' "$page" >/tmp/configtest-php.html
    echo "$page" | sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' | tr -s ' \t' ' ' | grep -v '^ *$' | cut -c1-160 | head -n 80
    if echo "$page" | grep -q -i -e 'Fatal error' -e 'Parse error' -e 'Uncaught'; then
        fail "admin/configtest.php ends in a PHP error"
    elif echo "$page" | grep -q -i 'FAILED'; then
        fail "admin/configtest.php reports a failure, above"
    else
        ok "admin/configtest.php has nothing to complain about"
    fi

    # The PEAR modules, as Composer installed them from
    # files/composer/composer.lock, in /usr/local/share/maia-mailguard/vendor:
    # configtest.php says so, and has each module there with its version.
    rows=$(echo "$page" | tr -d '\n' | awk '{ gsub(/<\/tr>/, "\n"); print }' \
        | sed -e 's/<[^>]*>/ /g' | tr -s ' ' | sed 's/^ //' | grep -E '^(PEAR|Net_IMAP )')
    bad=
    for m in PEAR PEAR::Mail_mimeDecode PEAR::Pager PEAR::Net_Socket PEAR::Net_SMTP PEAR::Auth_SASL \
            Net_IMAP PEAR::Net_POP3 PEAR::Log; do
        echo "$rows" | grep -q "^$m OK : [0-9]" || bad="$bad $m"
    done
    if ! echo "$rows" | grep -q '^PEAR modules from OK : Composer, in /usr/local/share/maia-mailguard/vendor'; then
        fail "the PEAR modules do not come from Composer: $(echo "$rows" | grep '^PEAR modules from' | cut -c1-200)"
    elif [ -n "$bad" ]; then
        fail "these PEAR modules are not there with their versions:$bad"
    else
        ok "the PEAR modules come from Composer, in /usr/local/share/maia-mailguard/vendor, each with its version"
    fi
    if grep -q 'lock file is not up to date' /tmp/install.log 2>/dev/null; then
        fail "files/composer/composer.lock is not up to date with composer.json"
    fi

    # Mail_mimeDecode as the message viewer uses it, from the web interface's
    # folder with nothing but autoload.php to find it: a quoted-printable body
    # (PEAR's release 1.5.6 stops PHP 8 there, with create_function)
    php_cli=php
    for p in php php-8.3 php83; do
        if command -v "$p" >/dev/null 2>&1; then php_cli=$p; break; fi
    done
    printf 'Subject: qp\r\nMIME-Version: 1.0\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nCaf=C3=A9 =3D 1\r\n' >/tmp/qp.eml
    body=$(cd /usr/local/www/maia-mailguard && "$php_cli" -d include_path=. -r 'require "autoload.php"; require_once "Mail/mimeDecode.php";
        $m = new Mail_mimeDecode(file_get_contents($argv[1]));
        $s = $m->decode(array("include_bodies" => true, "decode_bodies" => true, "decode_headers" => false));
        echo trim($s->body);' /tmp/qp.eml 2>&1)
    if [ "$body" = "Café = 1" ]; then
        ok "Mail_mimeDecode decodes a quoted-printable body"
    else
        fail "Mail_mimeDecode does not decode a quoted-printable body: $(echo "$body" | head -n 2 | cut -c1-200)"
    fi

    # Maia's IMAP client, as auth_imap() loads it: from Composer's folder, and
    # a server that can not be reached is a refusal at once, not a hang
    imap=$(cd /usr/local/www/maia-mailguard && "$php_cli" -d include_path=. -r 'require "autoload.php"; require_once "Net/IMAP.php";
        $c = new ReflectionClass("Net_IMAP"); echo $c->getFileName(), "\n";
        $auth_imap_timeout = 5;
        $i = new Net_IMAP("127.0.0.1", 1);
        $r = $i->login("someone", "secret", false, false);
        $i->disconnect();
        echo is_object($r) ? $r->getMessage() : var_export($r, true), "\n";' 2>/dev/null)
    case "$imap" in
        */maia/net-imap/Net/IMAP.php*"could not be reached"*)
            ok "Maia's IMAP client is the Net_IMAP PHP finds, and refuses a server that is not there" ;;
        *)
            fail "Maia's IMAP client is not the Net_IMAP PHP finds, or did not refuse: $(echo "$imap" | tr '\n' ' ' | cut -c1-200)" ;;
    esac
fi

# What the installer, configtest.pl, configtest.php and the mail log warned
# about, each checked against tests/expected-warnings.txt
note "warnings"
maiad_logged >/tmp/maillog-test.txt
set -- configtest.pl:/tmp/configtest.log configtest.php:/tmp/configtest-php.html maillog:/tmp/maillog-test.txt
[ "${MAIA_TEST_INSTALLED:-0}" = 1 ] || set -- install:/tmp/install.log "$@"
if sh tests/warnings.sh "freebsd-${release%%-*}" "$@"; then
    ok "nothing warned of but what tests/expected-warnings.txt lists"
else
    fail "warnings that tests/expected-warnings.txt does not list, above"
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
