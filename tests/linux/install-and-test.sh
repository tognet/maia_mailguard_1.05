#!/bin/bash
# Installs Maia Mailguard on this Linux system with the installer for it,
# unattended, and then sends mail through it.
#
# For a fresh system that is thrown away afterwards, such as the container of
# the "linux-installers" workflow: it installs packages, changes Postfix and
# Apache, and creates a database and an account. Run as root, from the top of
# the source tree, naming the installer or letting /etc/os-release pick it:
#
#   bash tests/linux/install-and-test.sh [debian-12|rocky-9|arch|...]
#
# Needs python3 besides what the installer brings.
#
# With MAIA_TEST_INSTALLED=1 it installs nothing and tests the install that is
# there: tests/linux/upgrade-and-test.sh tests an upgraded one so. For a host
# upgraded from an earlier layout (tests/linux/legacy-upgrade-and-test.sh),
# MAIA_TEST_NO_WEB=1 leaves out the web interface, MAIA_TEST_USER names the
# account maiad runs as (maia) and MAIA_TEST_TMP its temporary folder
# (/var/lib/maia/tmp).
set -u
no_web=${MAIA_TEST_NO_WEB:-0}
daemon_user=${MAIA_TEST_USER:-maia}
maiad_tmp=${MAIA_TEST_TMP:-/var/lib/maia/tmp}

failures=0
ok()   { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
note() { echo; echo "=== $*"; }
# when the test started: what maiad logs from then on is checked for virus
# scanners that failed
test_started=$(date '+%Y-%m-%d %H:%M:%S')
# admin/configtest.php's page, for tests/warnings.sh
rm -f /tmp/configtest-php.html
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

# The PEAR modules must come from Composer, not files/pear: a system where
# Composer does not work shows here (composer_fallback, in installer-lib.sh).
export MAIA_COMPOSER_REQUIRED=1

if [ $# -gt 0 ]; then
    installer=$1
else
    # as ./install looks: an installer for every release (arch, fedora),
    # else one for this release (debian-13)
    . /etc/os-release
    if [ -f "installers/$ID.sh" ]; then installer=$ID; else installer=$ID-${VERSION_ID%%.*}; fi
fi
[ -f "installers/$installer.sh" ] || { echo "there is no installer installers/$installer.sh" >&2; exit 2; }
case "$installer" in
    rocky-*|almalinux-*|centos-*|rhel-*|fedora)
             family=rhel;   clamd_group=virusgroup; web_user=apache ;;
    arch)    family=arch;   clamd_group=clamav;     web_user=http ;;
    *)       family=debian; clamd_group=clamav;     web_user=www-data ;;
esac

host=mx
domain=maia.test
fqdn=$host.$domain
password=test-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')

if [ "${MAIA_TEST_INSTALLED:-0}" = 1 ]; then
    # tests/linux/upgrade-and-test.sh: the install is there already, upgraded
    note "$(. /etc/os-release; echo "$PRETTY_NAME"): the install that is here"
    password=$(sed -n "s/^\$password *= *'\(.*\)';.*/\1/p" /etc/maia/maia.conf)
else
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
fi

note "what the installer left behind"
web_config=/var/www/html/maia/config.php
[ "$no_web" = 1 ] && web_config=
for file in /usr/local/sbin/maiad /etc/maia/maiad.conf /etc/maia/maia.conf \
        $web_config /var/lib/maia/scripts/configtest.pl; do
    if [ -s "$file" ]; then ok "$file is there"; else fail "$file is missing"; fi
done
# the configuration files hold the database password: root's, readable by
# the group that needs them, and by no other account
private() {
    local got
    got=$(stat -c '%U:%G %a' "$1" 2>&1)
    if [ "$got" = "root:$2 640" ]; then ok "$1 is root:$2, mode 640"; else fail "$1 is '$got', not 'root:$2 640'"; fi
}
private /etc/maia/maiad.conf "$(id -gn "$daemon_user")"
private /etc/maia/maia.conf "$(id -gn "$daemon_user")"
[ -n "$web_config" ] && private "$web_config" "$web_user"
if [ "$(readlink /var/lib/maia/maiad)" = /usr/local/sbin/maiad ]; then
    ok "/var/lib/maia/maiad is a link to /usr/local/sbin/maiad"
else
    fail "/var/lib/maia/maiad is not a link to /usr/local/sbin/maiad: $(ls -l /var/lib/maia/maiad 2>&1)"
fi
# clamd reads the files maiad puts there through the group, so the directory
# has to be in the virus scanner's group and pass it on to what is made in it.
tmp_owner=$(stat -c '%G %a' "$maiad_tmp" 2>&1)
if [ "$tmp_owner" = "$clamd_group 2775" ]; then
    ok "$maiad_tmp is in group $clamd_group, mode 2775"
else
    fail "$maiad_tmp is '$tmp_owner', not '$clamd_group 2775'"
fi
if command -v 7zz >/dev/null || command -v 7z >/dev/null || command -v 7za >/dev/null; then
    ok "7-Zip is installed"
elif [ "${MAIA_TEST_INSTALLED:-0}" = 1 ]; then
    echo "7-Zip is not installed: the version upgraded from did not install it, and an upgrade installs only what configtest.pl finds missing"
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

# clamd's unit, by whichever of the distributions' names for it is running,
# or else set to start at boot: clamd@scan on Rocky Linux 9, clamd on the
# EL 10 systems, clamav-daemon on Debian, Ubuntu and Arch.
clamd_unit=
for unit in clamd@scan clamd clamav-daemon; do
    if systemctl -q is-active "$unit" 2>/dev/null; then clamd_unit=$unit; break; fi
done
if [ -z "$clamd_unit" ]; then
    for unit in clamd@scan clamd clamav-daemon; do
        case "$(systemctl is-enabled "$unit" 2>/dev/null)" in
            enabled|enabled-runtime|static|indirect|alias) clamd_unit=$unit; break ;;
        esac
    done
fi
if [ -z "$clamd_unit" ]; then
    fail "none of clamd@scan, clamd and clamav-daemon is running or set to start"
    clamd_unit=clamav-daemon
    [ "$family" = rhel ] && clamd_unit=clamd@scan
fi
echo "clamd's unit: $clamd_unit ($(systemctl is-enabled "$clamd_unit" 2>&1) at boot)"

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
ports="25 80 3306 10024 10025"
[ "$no_web" = 1 ] && ports="25 3306 10024 10025"
for port in $ports; do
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
su -s /bin/sh "$daemon_user" -c /var/lib/maia/scripts/configtest.pl >/tmp/configtest.log 2>&1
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
    # KIND SUBJECT [more options for send-mail.py, such as --size BYTES]
    local subject=$2
    _kind=$1
    shift 2
    python3 tests/freebsd/send-mail.py --to "$recipient" --kind "$_kind" --subject "$subject" "$@"
    local status=$?
    case "$status" in
        0) ok "$subject: accepted by Postfix" ;;
        3) echo "skip - $subject: the program to make that archive is not installed" ;;
        *) fail "$subject: not accepted" ;;
    esac
    return "$status"
}
# Mail and quarantined copies from an earlier run of this test on this host
# (the upgrade tests run it more than once) do not count: only what comes
# after this point.
mail_from=$(wc -c 2>/dev/null <"$mailbox" | tr -d ' ')
first_id=$(echo "SELECT COALESCE(MAX(id), 0) FROM maia_mail;" | sql | tr -d '[:space:]')
new_mail() { tail -c "+$((${mail_from:-0} + 1))" "$mailbox" 2>/dev/null; }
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
scanner_failed=$(journalctl --no-pager -q --since "$test_started" 2>/dev/null |
    grep -e 'av-scanner FAILED' -e 'ask_av (.*) FAILED' -e 'all primary virus scanners failed' \
         -e 'ALL VIRUS SCANNERS FAILED' -e 'File path check failure')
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
    page=$(curl -s -S --max-time 30 "http://127.0.0.1/maia/login.php" 2>&1)
    if echo "$page" | grep -q 'id="loginform"'; then
        ok "the login page is served"
    else
        fail "no login form at http://127.0.0.1/maia/login.php: $(echo "$page" | head -n 5 | cut -c1-200)"
    fi
    # the folder's own address: index.php must be its index page. It sends
    # the browser on, to login.php when no one is logged in (else to
    # welcome.php); the redirect is not followed, as later ones go to the
    # host's name.
    got=$(curl -s -S -o /dev/null --max-time 30 -w '%{http_code} %{redirect_url}' "http://127.0.0.1/maia/" 2>&1)
    case "$got" in
        30[0-9]\ *login.php*|30[0-9]\ *welcome.php*) ok "http://127.0.0.1/maia/ is served by index.php" ;;
        *) fail "http://127.0.0.1/maia/ is not served by index.php: $(echo "$got" | cut -c1-200)" ;;
    esac
    page=$(curl -s -S --max-time 60 "http://127.0.0.1/maia/admin/configtest.php" 2>&1)
    printf '%s\n' "$page" >/tmp/configtest-php.html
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

    # The PEAR modules, as Composer installed them from
    # files/composer/composer.lock, in /usr/share/maia/vendor: configtest.php
    # says so, and has each module there with its version, with PEAR's own
    # registry and PEAR/Config.php moved aside for a moment (the modules
    # depend on neither).
    pear_rows() { echo "$1" | tr -d '\n' | sed 's|</tr>|\n|g' | sed -e 's/<[^>]*>/ /g' | tr -s ' ' | sed 's/^ //' | grep -E '^(PEAR|Net_IMAP )'; }
    # (the registry is in PEAR's metadata_dir where it has one, as on Fedora
    # and the RHEL family, /var/lib/pear; else in its php_dir)
    pear_php=$(pear config-get php_dir 2>/dev/null)
    pear_meta=$(pear config-get metadata_dir 2>/dev/null)
    [ -n "$pear_meta" ] || pear_meta=$pear_php
    moved=
    if [ -n "$pear_php" ] && [ -d "$pear_meta/.registry" ]; then
        mv "$pear_meta/.registry" "$pear_meta/.registry-maia-test" && moved="$moved $pear_meta/.registry"
    fi
    if [ -n "$pear_php" ] && [ -f "$pear_php/PEAR/Config.php" ]; then
        mv "$pear_php/PEAR/Config.php" "$pear_php/PEAR/Config.php-maia-test" && moved="$moved $pear_php/PEAR/Config.php"
    fi
    page=$(curl -s -S --max-time 60 "http://127.0.0.1/maia/admin/configtest.php" 2>&1)
    for f in $moved; do mv "$f-maia-test" "$f"; done
    rows=$(pear_rows "$page")
    bad=
    for m in PEAR PEAR::Mail_mimeDecode PEAR::Pager PEAR::Net_Socket PEAR::Net_SMTP PEAR::Auth_SASL \
            Net_IMAP PEAR::Net_POP3 PEAR::Log; do
        echo "$rows" | grep -q "^$m OK : [0-9]" || bad="$bad
  $m: $(echo "$rows" | grep "^$m " | head -n 1 | cut -c1-160)"
    done
    if echo "$page" | grep -q -i -e 'Fatal error' -e 'Parse error' -e 'Uncaught'; then
        fail "without PEAR's registry, admin/configtest.php ends in a PHP error"
    elif ! echo "$rows" | grep -q '^PEAR modules from OK : Composer, in /usr/share/maia/vendor'; then
        fail "the PEAR modules do not come from Composer: $(echo "$rows" | grep '^PEAR modules from' | cut -c1-200)"
    elif [ -n "$bad" ]; then
        fail "these PEAR modules are not there with their versions:$bad"
    else
        ok "the PEAR modules come from Composer, in /usr/share/maia/vendor, each with its version"
    fi
    if grep -q 'lock file is not up to date' /tmp/install.log 2>/dev/null; then
        fail "files/composer/composer.lock is not up to date with composer.json"
    fi

    # Mail_mimeDecode as the message viewer uses it, from the web interface's
    # folder with nothing but autoload.php to find it: a quoted-printable body
    # (PEAR's release 1.5.6 stops PHP 8 there, with create_function)
    printf 'Subject: qp\r\nMIME-Version: 1.0\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nCaf=C3=A9 =3D 1\r\n' >/tmp/qp.eml
    body=$(cd /var/www/html/maia && php -d include_path=. -r 'require "autoload.php"; require_once "Mail/mimeDecode.php";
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
    imap=$(cd /var/www/html/maia && php -d include_path=. -r 'require "autoload.php"; require_once "Net/IMAP.php";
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

    # Its defaults, as PEAR's Net_IMAP had them: an IMAP server on this host
    # that offers no STARTTLS gets the login unencrypted, unless
    # $auth_imap_allow_plaintext is false (a stand-in server, on port 14143)
    python3 - <<'PY' &
import socket, threading
def serve(c):
    f = c.makefile("rwb")
    f.write(b"* OK stand-in IMAP\r\n"); f.flush()
    for line in f:
        tag, cmd = (line.decode().strip().split(" ", 1) + [""])[:2]
        if cmd.upper().startswith("CAPABILITY"):
            f.write(("* CAPABILITY IMAP4rev1 AUTH=PLAIN\r\n%s OK\r\n" % tag).encode())
        elif cmd.upper().startswith("AUTHENTICATE"):
            f.write(b"+ \r\n"); f.flush(); f.readline()
            f.write(("%s OK logged in\r\n" % tag).encode())
        elif cmd.upper().startswith("LOGOUT"):
            f.write(("* BYE\r\n%s OK\r\n" % tag).encode()); f.flush(); break
        else:
            f.write(("%s OK\r\n" % tag).encode())
        f.flush()
    c.close()
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 14143)); s.listen(5); s.settimeout(60)
try:
    while True:
        c, _ = s.accept(); threading.Thread(target=serve, args=(c,), daemon=True).start()
except socket.timeout:
    pass
PY
    imap_server=$!
    sleep 1
    imap_login() {
        (cd /var/www/html/maia && php -d include_path=. -r 'require "autoload.php"; require_once "Net/IMAP.php";
            if ($argv[1] !== "") { $auth_imap_allow_plaintext = false; }
            $i = new Net_IMAP("localhost", 14143);
            $r = $i->login("someone", "secret", false, false);
            $i->disconnect();
            echo $r === true ? "logged in" : $r->getMessage();' "$1" 2>/dev/null)
    }
    got=$(imap_login "")
    if [ "$got" = "logged in" ]; then
        ok "Maia's IMAP client logs in to a server on this host that offers no STARTTLS"
    else
        fail "Maia's IMAP client did not log in to a server on this host without STARTTLS: $got"
    fi
    got=$(imap_login no-plaintext)
    case "$got" in
        *"could not be reached"*) ok "with \$auth_imap_allow_plaintext false, it refuses that server" ;;
        *) fail "with \$auth_imap_allow_plaintext false, it did not refuse that server: $got" ;;
    esac
    kill "$imap_server" 2>/dev/null
fi

# What the installer, configtest.pl, configtest.php and the mail log warned
# about, each checked against tests/expected-warnings.txt
note "warnings"
journalctl --no-pager -q --since "$test_started" >/tmp/maillog-test.txt 2>/dev/null
set -- configtest.pl:/tmp/configtest.log configtest.php:/tmp/configtest-php.html maillog:/tmp/maillog-test.txt
[ "${MAIA_TEST_INSTALLED:-0}" = 1 ] || set -- install:/tmp/install.log "$@"
if sh tests/warnings.sh "$installer" "$@"; then
    ok "nothing warned of but what tests/expected-warnings.txt lists"
else
    fail "warnings that tests/expected-warnings.txt does not list, above"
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
