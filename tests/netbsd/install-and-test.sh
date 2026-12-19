#!/bin/sh
# Installs Maia Mailguard on this NetBSD system with installers/netbsd.sh,
# unattended, and then sends mail through it.
#
# For a fresh system that is thrown away afterwards, such as the virtual
# machine of the "netbsd" workflow: it installs packages, sets up Postfix,
# and creates a database and accounts. Run as root, from the top of the
# source tree:
#
#   sh tests/netbsd/install-and-test.sh
#
# Needs Python 3 besides what the installer brings (pkg_add python313).
#
# With MAIA_TEST_NO_WEB=1 it leaves out the web interface's checks. With
# MAIA_TEST_INSTALLED=1 it installs nothing and tests the install that is
# here (tests/netbsd/upgrade-and-test.sh, after an upgrade).
set -u
PATH=/usr/pkg/sbin:/usr/pkg/bin:$PATH
export PATH
no_web=${MAIA_TEST_NO_WEB:-0}
web_url=http://127.0.0.1/maia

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
sql() { mariadb --batch --skip-column-names maia; }
# port_open PORT: something answers on it, on this host
port_open() {
    perl -MIO::Socket::INET -e 'exit(IO::Socket::INET->new(PeerAddr => "127.0.0.1:$ARGV[0]", Timeout => 2) ? 0 : 1)' "$1"
}
python=$(command -v python3 || ls /usr/pkg/bin/python3.[0-9]* 2>/dev/null | grep -v -e config -e '-' | head -n 1)

[ "$(id -u)" = 0 ] || { echo "run this as root" >&2; exit 2; }
[ -f installers/netbsd.sh ] || { echo "run this from the top of the source tree" >&2; exit 2; }

# The PEAR modules must come from Composer, not files/pear: a system where
# Composer does not work shows here (composer_fallback, in installer-lib.sh).
export MAIA_COMPOSER_REQUIRED=1

release=$(uname -r)
host=mx
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')

if [ "${MAIA_TEST_INSTALLED:-0}" = 1 ]; then
note "NetBSD $release: the install that is here"
password=
else
note "NetBSD $release: installers/netbsd.sh, unattended"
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
if MAIA_INSTALL_UNATTENDED=1 sh installers/netbsd.sh </dev/null >/tmp/install.log 2>&1; then
    ok "the installer ran to its end"
else
    fail "the installer stopped with status $?"
fi
echo "--- the installer's output"
grep -v -e '^$' -e ': ok$' -e '^Starting to download' -e '^\[[0-9]*/[0-9]*\]' /tmp/install.log | cut -c1-240 | tail -n 400
echo "--- end of the installer's output"
# pkgsrc's clamd script, told to restart a clamd that is not running
grep -q '^usage: kill' /tmp/install.log && fail "the installer's output has a kill usage message (clamd's restart)" \
    || ok "no kill usage message in the installer's output"
# root's PATH finds NetBSD's own postconf first: the installer says to run
# pkgsrc's by its path
grep -q '/usr/pkg/sbin/postconf, /usr/pkg/sbin/postqueue -p' /tmp/install.log \
    && ok "the installer says to run pkgsrc's postconf, postqueue and postfix by their path" \
    || fail "the installer does not say to run pkgsrc's postconf and the rest by their path"
fi

note "what the installer left behind"
pkg_info | cut -d ' ' -f 1 | grep -E '^(perl|mariadb-server|mariadb-client|clamav|spamassassin|7-zip|unrar|arc|zoo|lha|apache|php83|php83-fpm)-[0-9]' | tr '\n' ' '
echo
for file in /usr/local/sbin/maiad /etc/maia/maiad.conf /etc/maia/maia.conf /etc/rc.d/maiad \
        /var/lib/maia/scripts/configtest.pl /var/lib/maia/templates/digest.tpl; do
    if [ -s "$file" ]; then ok "$file is there"; else fail "$file is missing"; fi
done
[ "$(readlink /var/lib/maia/maiad)" = /usr/local/sbin/maiad ] && ok "/var/lib/maia/maiad is a link to /usr/local/sbin/maiad" \
    || fail "/var/lib/maia/maiad is not a link to /usr/local/sbin/maiad"
id _maia && ok "the _maia account is there" || fail "there is no _maia account"
# maiad and the scripts, pointed at pkgsrc's Perl
[ "$(head -n 1 /usr/local/sbin/maiad)" = '#!/usr/pkg/bin/perl -T' ] && ok "maiad starts with #!/usr/pkg/bin/perl -T" \
    || fail "maiad starts with $(head -n 1 /usr/local/sbin/maiad)"
others=$(for f in /var/lib/maia/scripts/*.pl; do head -n 1 "$f" | grep -q '^#!/usr/bin/' && echo "$f"; done)
[ -z "$others" ] && ok "no script points at a Perl outside pkgsrc" || fail "these still point outside pkgsrc: $others"
# Perl's MySQL driver: DBD::mysql 4.052, built against MariaDB's client
dbd=$(perl -MDBD::mysql -e 'print $DBD::mysql::VERSION' 2>/dev/null)
[ "$dbd" = 4.052 ] && ok "DBD::mysql 4.052 is built" || fail "DBD::mysql is '$dbd', not 4.052"
pkg_info -q -e 'p5-DBD-mysql-[0-9]*' && fail "pkgsrc's p5-DBD-mysql is installed" || ok "pkgsrc's p5-DBD-mysql is not installed"
pkg_info -q -e 'mariadb-client-[0-9]*' && ok "MariaDB's client is installed" || fail "MariaDB's client is gone"
tables=$(echo "SHOW TABLES;" | sql 2>&1 | wc -l | tr -d ' ')
if [ "$tables" -ge 20 ]; then ok "the database has Maia's tables ($tables)"; else fail "the database has $tables tables"; fi
if [ -z "$password" ]; then
    :
elif echo "SELECT 1;" | mariadb --batch --skip-column-names -u maia -p"$password" maia >/dev/null 2>&1; then
    ok "the maia account can log in to the database with its password"
else
    fail "the maia account cannot log in to the database"
fi
# Postfix: pkgsrc's, which takes over from NetBSD's own (an install from
# before 1.0.6, tested after an upgrade, keeps NetBSD's own)
mta=$(awk '$1 == "sendmail" { print $2; exit }' /etc/mailer.conf)
if [ "${MAIA_TEST_INSTALLED:-0}" = 1 ] && [ "$mta" = /usr/libexec/postfix/sendmail ]; then
    ok "/etc/mailer.conf points at NetBSD's own Postfix, as before the upgrade"
    pf_sbin=/usr/sbin pf_libexec=/usr/libexec/postfix
elif [ "$mta" = /usr/pkg/sbin/sendmail ]; then
    ok "/etc/mailer.conf points at pkgsrc's Postfix"
    pf_sbin=/usr/pkg/sbin pf_libexec=/usr/pkg/libexec/postfix
    for line in "postfix_command='/usr/pkg/sbin/postfix'" "required_files='/usr/pkg/etc/postfix/main.cf'" \
            "postconf='/usr/pkg/sbin/postconf'"; do
        grep -q -x "$line" /etc/rc.conf.d/postfix 2>/dev/null && ok "/etc/rc.conf.d/postfix: $line" \
            || fail "/etc/rc.conf.d/postfix has no line $line"
    done
else
    fail "/etc/mailer.conf points at $mta, not pkgsrc's Postfix"
    pf_sbin=/usr/pkg/sbin pf_libexec=/usr/pkg/libexec/postfix
fi
echo "Postfix $("$pf_sbin/postconf" -h mail_version), configuration in $("$pf_sbin/postconf" -h config_directory)"
cf=$("$pf_sbin/postconf" -h content_filter)
[ "$cf" = "maia:[127.0.0.1]:10024" ] && ok "its main.cf hands mail to maiad ($cf)" \
    || fail "its main.cf does not hand mail to maiad: content_filter is '$cf'"
if ps -ax -o command | grep -q "^$pf_libexec/master"; then
    ok "that Postfix runs ($pf_libexec/master)"
else
    fail "that Postfix does not run: $(ps -ax -o command | grep '[/]master' | head -n 3)"
fi

# ClamAV: freshclam, in the installer, needs the Internet and is sometimes
# refused. Without its signatures a signature for the EICAR test file alone
# lets clamd start, which is all this test needs.
note "the virus scanner"
if ls /var/clamav/*.c[vl]d >/dev/null 2>&1; then
    echo "signatures from freshclam: $(ls /var/clamav | tr '\n' ' ')"
else
    echo "freshclam left no signatures; using one for the EICAR test file alone"
    echo "(signature files elsewhere: $(find /var /usr/pkg -name '*.c[vl]d' 2>/dev/null | tr '\n' ' '))"
    echo '44d88612fea8a8f36de82e1278abb02f:68:Eicar-Test-Signature' >/var/clamav/test.hdb
    chown -R clamav:clamav /var/clamav
fi
/etc/rc.d/clamd status >/dev/null 2>&1 || /etc/rc.d/clamd start
if wait_until 300 test -S /var/clamav/clamd.sock; then ok "clamd is listening"; else fail "clamd did not start"; fi
/etc/rc.d/maiad restart >/dev/null 2>&1
if /etc/rc.d/maiad status >/dev/null 2>&1; then ok "its rc.d script finds maiad running"; else fail "its rc.d script does not find maiad running"; fi
# its rc.d script raises NetBSD's limits for it (netbsd/etc/maiad.rc)
mpid=$(cat /var/run/maia/maiad.pid 2>/dev/null)
dsz=$(sysctl -n "proc.$mpid.rlimit.datasize.soft" 2>/dev/null)
nof=$(sysctl -n "proc.$mpid.rlimit.descriptors.soft" 2>/dev/null)
[ "$dsz" = 2147483648 ] && ok "maiad may use 2 GB of data (datasize)" \
    || fail "maiad's datasize limit is ${dsz:-unknown}, not 2147483648"
[ "$nof" = 4096 ] && ok "maiad may open 4096 files" \
    || fail "maiad's open files limit is ${nof:-unknown}, not 4096"

note "services"
ports="25 10024 10025"
[ "$no_web" = 1 ] || ports="$ports 80"
for port in $ports; do
    if wait_until 120 port_open "$port"; then ok "port $port answers"; else fail "nothing answers on port $port"; fi
done
ps -ax -o user,command | grep -e '[m]aiad' -e '[c]lamd' -e '[m]ariadbd' -e '[h]ttpd' -e '[p]hp-fpm' -e '[p]ostfix/master' -e '[m]aster -w' \
    | cut -c1-110 | sort | uniq -c | sort -rn | head -n 12

note "SpamAssassin's rules"
rules_dir=$(find /var /usr/pkg -name 72_active.cf 2>/dev/null | head -n 1 | xargs dirname 2>/dev/null)
rules=$(find "${rules_dir:-/nonexistent}" -name '*.cf' 2>/dev/null | wc -l | tr -d ' ')
if [ "$rules" -ge 20 ]; then ok "sa-update fetched the rules ($rules files, in $rules_dir)"; else fail "SpamAssassin has $rules rule files (${rules_dir:-none found})"; fi
loaded=$(echo "SELECT COUNT(*) FROM maia_sa_rules;" | sql 2>/dev/null)
if [ "${loaded:-0}" -ge 100 ]; then ok "load-sa-rules.pl put $loaded rules in the database"; else fail "the database has ${loaded:-no} rules from load-sa-rules.pl"; fi

note "configtest.pl, as _maia"
su -m _maia -c /var/lib/maia/scripts/configtest.pl >/tmp/configtest.log 2>&1
status=$?
cut -c1-200 /tmp/configtest.log
# (Razor2 too, which the installer builds from CPAN: pkgsrc has no package
# of it, netbsd/scripts/scanner-packages.sh)
if [ "$status" = 0 ] && ! grep -q -i -e 'FAILED' -e 'not found' -e 'NOT INSTALLED' /tmp/configtest.log; then
    ok "configtest.pl has nothing to complain about"
else
    fail "configtest.pl (status $status) reports problems, above"
fi
if grep -q '^maiad install path *: OK$' /tmp/configtest.log; then
    ok "configtest.pl finds maiad installed as it should be, in /usr/local/sbin"
else
    fail "configtest.pl does not report maiad's install path as OK"
fi

# The installer keeps main.cf and master.cf as they were, before its
# changes
if [ "${MAIA_TEST_INSTALLED:-0}" != 1 ]; then
    for f in main.cf master.cf; do
        if ls /usr/pkg/etc/postfix/$f-save-* >/dev/null 2>&1; then
            ok "/usr/pkg/etc/postfix/$f as it was is saved ($(ls /usr/pkg/etc/postfix/$f-save-* | head -n 1))"
        else
            fail "the installer saved no copy of /usr/pkg/etc/postfix/$f before changing it"
        fi
    done
fi

# A new install takes messages of up to 25 MB: Postfix, maiad
# (maia_config.size_limit), and the database server, which has to take a
# quarantined message whole, in one row (max_allowed_packet). An upgraded
# install keeps the site's limits.
if [ "${MAIA_TEST_INSTALLED:-0}" != 1 ]; then
    note "message size"
    pf_size=$(/usr/pkg/sbin/postconf -c /usr/pkg/etc/postfix -h message_size_limit 2>/dev/null)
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

# A domain, and a policy that filters: upstream's default policy lets
# everything through.
note "a domain that is filtered"
if [ "$(echo "SELECT COUNT(*) FROM maia_domains WHERE domain IN ('$fqdn', '@$fqdn');" | sql)" = 1 ]; then
    ok "the domain $fqdn is there already"
elif su -m _maia -c "/var/lib/maia/scripts/maiadbtool.pl --add-domain $fqdn" >/tmp/add-domain.log 2>&1; then
    ok "maiadbtool.pl added the domain $fqdn"
else
    fail "maiadbtool.pl --add-domain: $(tail -n 5 /tmp/add-domain.log | tr '\n' ' ')"
fi
echo "UPDATE policy SET virus_lover = 'N', spam_lover = 'N', banned_files_lover = 'Y', bad_header_lover = 'Y',
          bypass_virus_checks = 'N', bypass_spam_checks = 'N', bypass_banned_checks = 'Y', bypass_header_checks = 'Y',
          discard_viruses = 'N', discard_spam = 'N', spam_modifies_subj = 'N',
          spam_tag_level = 1, spam_tag2_level = 5, spam_kill_level = 5;" | sql \
    || fail "the policies could not be set"
id tester >/dev/null 2>&1 || useradd -m -s /sbin/nologin tester
recipient=tester@$fqdn

note "mail through Postfix, the filter, and back"
send() {
    # KIND SUBJECT [more options for send-mail.py, such as --size BYTES]
    _subject=$2
    _kind=$1
    shift 2
    "$python" tests/freebsd/send-mail.py --to "$recipient" --kind "$_kind" --subject "$_subject" "$@"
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
# UTF-8 in text and HTML, quoted-printable: Convert::UUlib, which maiad
# scans the HTML part with (as file(1)'s "HTML document, Unicode text" is
# text to it), passes its bytes over 0x7f to tolower() as negative chars,
# which NetBSD 11 crashes on (ctype(3)) unless LIBC_ALLOWCTYPEABUSE is set,
# as netbsd/etc/maiad.rc does
send utf8 "Maia UTF-8 test"
if wait_until 240 delivered "Maia UTF-8 test"; then
    ok "the message with UTF-8 text went through the filter and into the mailbox"
else
    fail "the message with UTF-8 text did not arrive in the mailbox: $(grep 'exited on signal' /var/log/messages | tail -n 2 | tr '\n' ' ')"
fi
if new_mail | grep -q -e '^X-Virus-Scanned' -e '^X-Spam'; then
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
    page=$(ftp -V -o - "$web_url/login.php" 2>&1)
    if echo "$page" | grep -q 'id="loginform"'; then
        ok "the login page is served"
    else
        fail "no login form at $web_url/login.php: $(echo "$page" | head -n 5 | cut -c1-200)"
    fi
    page=$(ftp -V -o - "$web_url/admin/configtest.php" 2>&1) \
        || fail "admin/configtest.php could not be fetched: $(echo "$page" | head -n 2 | cut -c1-200)"
    printf '%s\n' "$page" >/tmp/configtest-php.html
    echo "$page" | sed -e 's/<[^>]*>/ /g' -e 's/&nbsp;/ /g' | tr -s ' \t' ' ' | grep -v '^ *$' | cut -c1-160 | head -n 80
    if echo "$page" | grep -q -i -e 'Fatal error' -e 'Parse error' -e 'Uncaught'; then
        fail "admin/configtest.php ends in a PHP error"
    elif echo "$page" | grep -q -i 'FAILED'; then
        fail "admin/configtest.php reports a failure, above"
    else
        ok "admin/configtest.php has nothing to complain about"
    fi
    # gd, for the statistics charts: pkgsrc's needs the X libraries of the
    # xbase set, which the installer adds (netbsd/scripts/web-packages.sh)
    if echo "$page" | tr -d '\n' | awk '{ gsub(/<\/tr>/, "\n"); print }' | sed -e 's/<[^>]*>/ /g' \
            | tr -s ' ' | sed 's/^ //' | grep -q '^gd graphics library OK'; then
        ok "configtest.php finds the gd graphics library OK"
    else
        fail "configtest.php does not find the gd graphics library OK"
    fi
    [ -e /usr/X11R7/lib/libfreetype.so ] && ok "the X libraries (xbase) are in /usr/X11R7" \
        || fail "the X libraries (xbase) are not in /usr/X11R7"

    # The PEAR modules, as Composer installed them from
    # files/composer/composer.lock, in /var/lib/maia/vendor:
    # configtest.php says so, and has each module there with its version.
    rows=$(echo "$page" | tr -d '\n' | awk '{ gsub(/<\/tr>/, "\n"); print }' \
        | sed -e 's/<[^>]*>/ /g' | tr -s ' ' | sed 's/^ //' | grep -E '^(PEAR|Net_IMAP )')
    bad=
    for m in PEAR PEAR::Mail_mimeDecode PEAR::Pager PEAR::Net_Socket PEAR::Net_SMTP PEAR::Auth_SASL \
            Net_IMAP PEAR::Net_POP3 PEAR::Log; do
        echo "$rows" | grep -q "^$m OK : [0-9]" || bad="$bad $m"
    done
    if ! echo "$rows" | grep -q '^PEAR modules from OK : Composer, in /var/lib/maia/vendor'; then
        fail "the PEAR modules do not come from Composer: $(echo "$rows" | grep '^PEAR modules from' | cut -c1-200)"
    elif [ -n "$bad" ]; then
        fail "these PEAR modules are not there with their versions:$bad"
    else
        ok "the PEAR modules come from Composer, in /var/lib/maia/vendor, each with its version"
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
    body=$(cd /var/www/maia && "$php_cli" -d include_path=. -r 'require "autoload.php"; require_once "Mail/mimeDecode.php";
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
    imap=$(cd /var/www/maia && "$php_cli" -d include_path=. -r 'require "autoload.php"; require_once "Net/IMAP.php";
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
if sh tests/warnings.sh "netbsd-$release" "$@"; then
    ok "nothing warned of but what tests/expected-warnings.txt lists"
else
    fail "warnings that tests/expected-warnings.txt does not list, above"
fi

if [ "$failures" -gt 0 ]; then
    note "the logs' last lines"
    tail -n 30 /var/log/httpd/error_log 2>/dev/null | cut -c1-260
    tail -n 80 /var/log/maillog 2>/dev/null | cut -c1-260
    tail -n 40 /var/log/maia/maiad.log 2>/dev/null | cut -c1-260
    echo
    echo "$failures check(s) failed on NetBSD $release"
    exit 1
fi
echo
echo "all checks passed on NetBSD $release"
