#!/bin/sh
# front-end.sh: the installers' questions (frontend/questions.sh, through
# each platform's get-info.sh), asked as plain text with the answers on
# standard input, without installing anything: what installer.tmpl gets for
# each way a host can begin, that nothing is written before the summary is
# answered with yes, and that answers which cannot be used are asked again.
# And tmpl_check's reading of PARTS (installer-lib.sh).
#
# Runs anywhere, as any user, from the top of the source tree:
#
#   sh tests/front-end.sh
cd "$(dirname "$0")/.." || exit 2
tree=$(pwd)
failed=0
ok() { echo "ok   - $*"; }
fail() { echo "FAIL - $*"; failed=1; }
case "$(uname -s)" in
FreeBSD) os=freebsd ;;
OpenBSD) os=openbsd ;;
NetBSD) os=netbsd ;;
*) os=linux ;;
esac

# a folder to work in, with the tree's folders: installer.tmpl is written
# where the installer runs, and the tree's own stays as it is
work=$(mktemp -d) || exit 2
trap 'rm -rf "$work"' EXIT
for d in frontend linux freebsd openbsd netbsd upgrade; do ln -s "$tree/$d" "$work/$d"; done
cd "$work" || exit 2

# answers ANSWERS [VAR=VALUE]: the questions, through the platform's
# get-info.sh, with ANSWERS (printf's %b) on standard input; what it shows
# in out and err, its status in status
answers() {
    rm -f installer.tmpl
    printf '%b' "$1" | env MAIA_INSTALL_PLAIN=1 MAIA_INSTALL_UNATTENDED=0 ${2:-} \
        sh "./$os/scripts/get-info.sh" >out 2>err
    status=$?
}
has() { grep -q -x -e "$1" installer.tmpl 2>/dev/null; }
shown() { grep -q -F -e "$1" err; }

# 1. A new Maia Mailguard, everything on this host: the defaults, a password
#    typed twice, the host's name
answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\nyes\n'
[ "$status" = 0 ] && has 'PARTS=database mx scan web cron' && has DB_INSTALL && has 'DBSERVER=localhost' \
    && has 'HOST=mx' && has 'FQDN=mx.example.com' && has 'DOMAIN=example.com' && has 'WEBSRV=mx.example.com' \
    && has 'DBNAME=maia' && has 'DBUSER=maia' && has 'MAIAPASS=s3cret' && has 'DBTYPE=mysql' \
    && has 'MAILDOMAIN=example.com' && has 'DELIVERY=local' \
    && ok "everything on this host: installer.tmpl has all five parts, DB_INSTALL, and the answers" \
    || { fail "everything on this host: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
case "$(ls -l installer.tmpl 2>/dev/null)" in
-rw-------*) ok "installer.tmpl, which holds the password, is the owner's alone to read" ;;
*) fail "installer.tmpl is not mode 600: $(ls -l installer.tmpl 2>&1)" ;;
esac
shown "Install Maia Mailguard on this host now?" && shown "the maintenance jobs" && ! grep -q s3cret out err \
    && ok "the summary names the parts, and the password is shown nowhere" \
    || fail "the summary is not as expected, or the password is shown"

# 2. "no" at the summary: nothing is written
answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\nno\n'
[ "$status" != 0 ] && [ ! -e installer.tmpl ] && shown "nothing was installed, and nothing changed" \
    && ok "no at the summary: the installer is left, and installer.tmpl is not written" \
    || fail "no at the summary did not leave with nothing written (status $status)"

# 3. Enter alone is not a yes there, nor is anything else: it asks again,
#    and the end of the answers leaves
answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\n\nmaybe\n'
[ "$status" != 0 ] && [ ! -e installer.tmpl ] \
    && [ "$(grep -o 'yes or no:' err | wc -l)" -ge 3 ] \
    && ok "Enter, or another word, at the summary is not a yes: it asks again, and nothing is written" \
    || fail "Enter or another word at the summary was taken for an answer (status $status)"

# 4. A new Maia Mailguard on a database server there is already:
#    PostgreSQL, on a port of its own, mail on to another server
answers '1\n2\ndb.example.com\n2\n5433\nmaiadb\nmaiauser\npw1\nmx.example.com\nwww.example.com\nexample.org\n2\nmail.example.org:2525\nyes\n'
[ "$status" = 0 ] && has 'PARTS=mx scan web cron' && ! has DB_INSTALL && has 'DB_LOAD_TABLES=yes' \
    && has 'DBSERVER=db.example.com' && has 'DBTYPE=pgsql' && has 'DBPORT=5433' && has 'DBNAME=maiadb' \
    && has 'DBUSER=maiauser' && has 'WEBSRV=www.example.com' && has 'MAILDOMAIN=example.org' \
    && has 'DELIVERY=server' && has 'NEXTHOP=mail.example.org:2525' \
    && ok "everything but the database: no DB_INSTALL, its tables loaded if empty, the server as answered" \
    || { fail "everything but the database: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }

# 5. Joining, with the mail server, the scanner and the web interface: the
#    database is the other hosts', and has its tables; no database and no
#    maintenance jobs here. Mailboxes here with the database elsewhere are
#    warned of, refused, and the question comes again.
answers '2\n3\n\ndb.example.com\n\n\n\n\npw1\nmx2.example.com\n\n\n1\nn\n3\nyes\n'
[ "$status" = 0 ] && has 'PARTS=mx scan web' && ! has DB_INSTALL && ! has 'DB_LOAD_TABLES=yes' \
    && has 'DBSERVER=db.example.com' && ! grep -q '^DBPORT=' installer.tmpl && has 'DELIVERY=none' \
    && shown "every Maia host that uses this database" && shown "Maintenance jobs: not on this host" \
    && shown "A Maia Mailguard that works already has that host" \
    && ok "joining: mx, scan and web alone, the database left as it is, and the warning about mailboxes here" \
    || { fail "joining: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }

# 6. Joining as one more mail server (the first choice), and with the web
#    interface alone; a new Maia Mailguard on several hosts: the mail server
#    and scanner, whose web interface is another host's and has to be named,
#    and the web interface, with the maintenance jobs
answers '2\n\n\ndb.example.com\n\n\n\n\npw1\nmx2.example.com\n\nwww.example.com\n\n2\nmail.example.com\nyes\n'
[ "$status" = 0 ] && has 'PARTS=mx scan' && ! has DB_INSTALL && ! has 'DB_LOAD_TABLES=yes' \
    && has 'WEBSRV=www.example.com' && has 'DELIVERY=server' && shown "The web interface is on another host" \
    && shown "Web interface: on another host, http://www.example.com/maia/" \
    && ok "joining as one more mail server: mx and scan, and the web interface's name is asked for" \
    || { fail "joining as a mail server: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
answers '2\n2\n\ndb.example.com\n\n\n\n\npw1\nweb.example.com\n\nyes\n'
[ "$status" = 0 ] && has 'PARTS=web' && ! has DB_INSTALL && ! grep -q -e '^DELIVERY=' -e '^MAILDOMAIN=' installer.tmpl \
    && has 'WEBSRV=web.example.com' && ! has 'DB_LOAD_TABLES=yes' \
    && ok "joining with the web interface alone: PARTS=web, and nothing is asked about mail" \
    || { fail "the web interface alone: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
answers '1\n3\n\ndb.example.com\n\n\n\n\npw1\nmx.example.com\nwww.example.com\n\n3\nyes\n'
[ "$status" = 0 ] && has 'PARTS=mx scan' && has 'DB_LOAD_TABLES=yes' && ! has DB_INSTALL \
    && ok "a new Maia Mailguard's mail server and scanner: mx and scan, and an empty database gets its tables" \
    || { fail "a new mail server and scanner: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
answers '1\n4\n\ndb.example.com\n\n\n\n\npw1\nweb.example.com\n\nyes\n'
[ "$status" = 0 ] && has 'PARTS=web cron' && has 'DB_LOAD_TABLES=yes' && ! has DB_INSTALL \
    && shown "Maintenance jobs: this host runs them, from cron" \
    && ok "a new Maia Mailguard's web interface: web, with the maintenance jobs unless answered no" \
    || { fail "a new web interface: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }

# 6b. The maintenance jobs, which one host only runs: asked for a host of
#     several, not where everything is on this host. A new web interface
#     without them does not load Maia's tables; a host that joins takes
#     them over only when answered yes; a new mail server can have them.
answers '1\n4\nn\ndb.example.com\n\n\n\n\npw1\nweb.example.com\n\nyes\n'
[ "$status" = 0 ] && has 'PARTS=web' && ! has 'DB_LOAD_TABLES=yes' \
    && shown "tables are loaded by the first host with the mail server or the" \
    && ok "a new web interface, answered no: PARTS=web, and the tables are another host's to load" \
    || { fail "a new web interface without the jobs: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
answers '2\n2\ny\ndb.example.com\n\n\n\n\npw1\nweb.example.com\n\nyes\n'
[ "$status" = 0 ] && has 'PARTS=web cron' && ! has 'DB_LOAD_TABLES=yes' \
    && ok "joining with the web interface, the jobs moved here: PARTS=web cron" \
    || { fail "joining with the jobs: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
answers '1\n3\ny\ndb.example.com\n\n\n\n\npw1\nmx.example.com\nwww.example.com\n\n3\nyes\n'
[ "$status" = 0 ] && has 'PARTS=mx scan cron' \
    && ok "a new mail server and scanner, answered yes: PARTS=mx scan cron" \
    || { fail "a new mail server with the jobs: installer.tmpl is not as answered (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\nyes\n'
[ "$status" = 0 ] && ! grep -q '^The maintenance jobs$' err && has 'PARTS=database mx scan web cron' \
    && ok "with everything on this host, the maintenance jobs are its own, unasked" \
    || fail "with everything on this host, the maintenance jobs are asked about, or not its own"

# 7. Answers that cannot be used are asked again: two passwords that
#    differ, a host's name with a space, one without a domain
answers '\n\n\n\npw1\npw2\npw3\npw3\nbad name\nmx\nmx.example.com\n\n\n\nyes\n'
[ "$status" = 0 ] && has 'MAIAPASS=pw3' && has 'FQDN=mx.example.com' \
    && shown "The two passwords differ" && shown "is not a host's name or address" && shown "has no domain" \
    && ok "passwords that differ and names that cannot be used are said, and asked again" \
    || { fail "answers that cannot be used were not asked again (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }

# 8. No program for menus is named with its package only when the terminal
#    could show them: answers on standard input are plain text without a word
shown "No program for menus" && fail "with answers on standard input, it speaks of menus" \
    || ok "with answers on standard input, the questions are plain text, and menus are not spoken of"

# 9. tmpl_check, for an installer.tmpl written by hand: what PARTS can be
check() {
    printf '%b' "$1" >installer.tmpl
    (MAIA_INSTALL_UNATTENDED=1; . "./$os/scripts/installer-lib.sh"; tmpl_check) >out 2>&1
}
check 'DBSERVER=localhost\nDB_INSTALL\n' && ok "no PARTS line: as before" || fail "an installer.tmpl without PARTS is refused"
check 'PARTS=database mx scan web cron\nDB_INSTALL\n' && ok "PARTS with all five parts, and DB_INSTALL" \
    || fail "PARTS with all five parts is refused: $(cat out)"
check 'PARTS=mx scan web\n' && ok "PARTS without the database, and no DB_INSTALL" || fail "PARTS=mx scan web is refused: $(cat out)"
check 'PARTS=web\n' && ok "PARTS=web, the web interface alone" || fail "PARTS=web is refused: $(cat out)"
check 'PARTS=mx scan\n' && ok "PARTS=mx scan, the mail server and its scanner alone" || fail "PARTS=mx scan is refused: $(cat out)"
check 'PARTS=web cron\n' && ok "PARTS=web cron" || fail "PARTS=web cron is refused: $(cat out)"
check 'PARTS=mx scan web dns\n' && fail "a part that is none is taken" || ok "a part that is none is refused"
check 'PARTS=mx web\n' && fail "mx without scan is taken" || ok "mx without scan is refused: they go together"
check 'PARTS=cron\n' && fail "cron alone is taken" || ok "cron alone is refused: neither the mail server nor the web interface"
check 'PARTS=database mx scan web\n' && fail "PARTS with database and no DB_INSTALL is taken" \
    || ok "PARTS with database and no DB_INSTALL is refused"
check 'PARTS=database mx scan\nDB_INSTALL\n' && fail "the database on a host without the web interface is taken" \
    || ok "the database on a host without every part is refused"
check 'PARTS=mx scan web\nDB_INSTALL\n' && fail "DB_INSTALL with no database in PARTS is taken" \
    || ok "DB_INSTALL with no database in PARTS is refused"

# 10. has_part, without a PARTS line: the host the installers always set up,
#     with the database and the maintenance jobs when it has DB_INSTALL
parts_of() {
    printf '%b' "$1" >installer.tmpl
    (MAIA_INSTALL_UNATTENDED=1; . "./$os/scripts/installer-lib.sh"
     for part in database mx scan web cron; do has_part "$part" && printf '%s ' "$part"; done
     wants_scripts && printf 'scripts')
}
[ "$(parts_of 'DBSERVER=localhost\nDB_INSTALL\n')" = "database mx scan web cron scripts" ] \
    && ok "no PARTS line, with DB_INSTALL: every part, the maintenance jobs too" \
    || fail "no PARTS line, with DB_INSTALL: $(parts_of 'DBSERVER=localhost\nDB_INSTALL\n')"
[ "$(parts_of 'DBSERVER=db.example.com\n')" = "mx scan web scripts" ] \
    && ok "no PARTS line, the database elsewhere: mx, scan and web, and no maintenance jobs" \
    || fail "no PARTS line, the database elsewhere: $(parts_of 'DBSERVER=db.example.com\n')"
[ "$(parts_of 'PARTS=web cron\n')" = "web cron scripts" ] && [ "$(parts_of 'PARTS=web\n')" = "web " ] \
    && ok "PARTS=web cron has Maia's scripts; PARTS=web has not" \
    || fail "PARTS=web cron: $(parts_of 'PARTS=web cron\n'); PARTS=web: $(parts_of 'PARTS=web\n')"

# 11. to 13. need python3, for a terminal of the test's own.
#
# 11. On a terminal that could show menus, with no program for them
#     (MAIA_INSTALL_MENUS=none: as if there were none), frontend/menus.sh
#     says so between lines of stars, in colour unless NO_COLOR is set, and
#     offers to install the package. Its status says how the questions come
#     from there on. Needs python3, for a terminal of the test's own.
python=$(command -v python3 || ls /usr/pkg/bin/python3.[0-9]* 2>/dev/null | grep -v -e config -e '-' | head -n 1)
esc=$(printf '\033')
if [ -z "$python" ]; then
    echo "skip - the offer of menus on a terminal: python3 is not here"
else
    cd "$tree" || exit 2
    typed() { "$python" tests/on-terminal.py "$1" "$2" >"$work/out" 2>&1; status=$?; }
    case "$os" in
    freebsd)
        # (bsddialog is the base system's: no package to offer)
        typed "" "MAIA_INSTALL_MENUS=none sh frontend/menus.sh"
        [ "$status" = 3 ] && grep -q "part of FreeBSD's base system" "$work/out" && grep -q -F '***' "$work/out" \
            && ok "FreeBSD without bsddialog: said between stars, and the questions come as plain text" \
            || { fail "FreeBSD without bsddialog (status $status):"; cat "$work/out"; }
        ;;
    *)
        typed "2" "MAIA_INSTALL_MENUS=none sh frontend/menus.sh"
        [ "$status" = 3 ] && grep -q -F '************' "$work/out" && grep -q 'For menus:' "$work/out" \
            && grep -q 'Install .* now, and go on with menus' "$work/out" && grep -q "$esc\[1;33m" "$work/out" \
            && ok "no program for menus: said between stars and in colour, with the offer; plain text is status 3" \
            || { fail "the offer of menus, answered plain text (status $status):"; cat -v "$work/out"; }
        typed "2" "NO_COLOR=1 MAIA_INSTALL_MENUS=none sh frontend/menus.sh"
        [ "$status" = 3 ] && grep -q -F '************' "$work/out" && ! grep -q "$esc" "$work/out" \
            && ok "with NO_COLOR, the stars and no colour" || { fail "NO_COLOR (status $status):"; cat -v "$work/out"; }
        typed "3" "MAIA_INSTALL_MENUS=none sh frontend/menus.sh"
        [ "$status" = 1 ] && grep -q 'nothing was installed, and nothing changed' "$work/out" \
            && ok "answered leave: the installer is left, status 1" \
            || { fail "the offer of menus, answered leave (status $status):"; cat -v "$work/out"; }
        typed "x|2" "MAIA_INSTALL_MENUS=none sh frontend/menus.sh"
        [ "$status" = 3 ] && grep -q 'Please give one of the numbers' "$work/out" \
            && ok "another answer is asked again" || { fail "another answer (status $status):"; cat -v "$work/out"; }
        # the installer's side of it (menus_offer): plain text from there on
        typed "2" "MAIA_INSTALL_UNATTENDED=0 MAIA_INSTALL_MENUS=none sh -c '. ./$os/scripts/installer-lib.sh; menus_offer; echo plain=\${MAIA_INSTALL_PLAIN:-0}'"
        grep -q '^plain=1' "$work/out" && ok "answered plain text: the installer asks as plain text from there on" \
            || { fail "menus_offer, answered plain text:"; cat -v "$work/out"; }
        typed "" "MAIA_INSTALL_UNATTENDED=1 MAIA_INSTALL_MENUS=none sh -c '. ./$os/scripts/installer-lib.sh; menus_offer; echo done'"
        grep -q '^done' "$work/out" && ! grep -q -F '***' "$work/out" && ok "an unattended install is not offered menus" \
            || { fail "menus_offer, unattended:"; cat -v "$work/out"; }
        ;;
    esac
    # answered install, on Debian and Ubuntu, with an apt-get of the test's
    # that brings a whiptail: status 4, and the package's name for the
    # installer's last word if it is left
    if [ "$os" = linux ] && grep -q -i -e debian -e ubuntu /etc/os-release 2>/dev/null; then
        mkdir -p "$work/bin"
        printf '#!/bin/sh\necho "apt-get $*" >"%s/apt-get.ran"\nprintf "#!/bin/sh\\nexit 0\\n" >"%s/bin/whiptail"\nchmod 755 "%s/bin/whiptail"\n' \
            "$work" "$work" "$work" >"$work/bin/apt-get"
        chmod 755 "$work/bin/apt-get"
        typed "1" "PATH=$work/bin:\$PATH MAIA_INSTALL_UNATTENDED=0 MAIA_INSTALL_MENUS=none sh -c '. ./$os/scripts/installer-lib.sh; menus_offer; echo added=\${MAIA_INSTALL_MENUS_ADDED:-} plain=\${MAIA_INSTALL_PLAIN:-0} menus=\${MAIA_INSTALL_MENUS:-any}'"
        grep -q '^added=whiptail plain=0 menus=any' "$work/out" && grep -q 'install -y whiptail' "$work/apt-get.ran" 2>/dev/null \
            && grep -q 'the questions come as menus' "$work/out" \
            && ok "answered install: the package is installed, and the questions come as menus" \
            || { fail "the offer of menus, answered install:"; cat -v "$work/out"; cat "$work/apt-get.ran" 2>&1; }
        rm -f "$work/bin/whiptail"
        printf '#!/bin/sh\nexit 1\n' >"$work/bin/apt-get"
        typed "1" "PATH=$work/bin:\$PATH MAIA_INSTALL_UNATTENDED=0 MAIA_INSTALL_MENUS=none sh -c '. ./$os/scripts/installer-lib.sh; menus_offer; echo added=\${MAIA_INSTALL_MENUS_ADDED:-} plain=\${MAIA_INSTALL_PLAIN:-0}'"
        grep -q '^added= plain=1' "$work/out" && grep -q 'could not be installed' "$work/out" \
            && ok "a package that cannot be installed: said, and the questions come as plain text" \
            || { fail "the offer of menus, the install failing:"; cat -v "$work/out"; }
    fi
    # with the answers on standard input, nothing is offered
    MAIA_INSTALL_MENUS=none sh frontend/menus.sh </dev/null >"$work/out" 2>&1
    [ "$?" = 0 ] && [ ! -s "$work/out" ] && ok "with the answers on standard input, menus are not offered" \
        || { fail "frontend/menus.sh without a terminal:"; cat "$work/out"; }

    # 11b. NetBSD, where the workflow asks for it (MAIA_TEST_MENUS_INSTALL=1,
    #      as root, on a host to throw away): the offer answered with
    #      install, for real. pkgin installs p5-Curses-UI, and the questions
    #      come as menus, which 13. then tests.
    if [ "$os" = netbsd ] && [ "${MAIA_TEST_MENUS_INSTALL:-0}" = 1 ]; then
        if perl -MCurses::UI -e 1 2>/dev/null || /usr/pkg/bin/perl -MCurses::UI -e 1 2>/dev/null \
            || command -v dialog >/dev/null 2>&1; then
            echo "skip - the offer answered with install: this host has a program for menus already"
        else
            ON_TERMINAL_SECONDS=1200 "$python" tests/on-terminal.py "1" \
                "MAIA_INSTALL_UNATTENDED=0 sh -c '. ./$os/scripts/installer-lib.sh; menus_offer; echo added=\${MAIA_INSTALL_MENUS_ADDED:-} plain=\${MAIA_INSTALL_PLAIN:-0}'" \
                >"$work/out" 2>&1
            grep -q '^added=p5-Curses-UI plain=0' "$work/out" && grep -q 'pkgin install p5-Curses-UI' "$work/out" \
                && grep -q 'the questions come as menus' "$work/out" && /usr/pkg/bin/perl -MCurses::UI -e 1 \
                && ok "NetBSD: the offer installs p5-Curses-UI with pkgin, and the questions come as menus" \
                || { fail "NetBSD, the offer answered with install:"; cat -v "$work/out"; }
        fi
    fi

    # 12. A password is shown as stars while it is typed, and nowhere as
    #     itself: as plain text, a star for each character, of which
    #     Backspace takes one back, and the letters an arrow key sends are no
    #     part of it; and with every program for menus that is here.
    #     keyed KEYS COMMAND types single keys ("|" between what is typed
    #     together); ask-secret.sh is the question, whose answer goes to a
    #     file.
    keyed() { "$python" tests/on-terminal.py "keys:$1" "$2" >"$work/out" 2>&1; status=$?; }
    cat >"$work/ask-secret.sh" <<ASK
. ./frontend/ui.sh
p=\$(ui_input 'The account' 'Its secret word.' '' secret) || { echo status=1; stty -a; exit 1; }
printf %s "\$p" >'$work/typed'
ASK
    stars_in() { tr -c -d '*' <"$1" | wc -c | tr -d ' '; }
    rm -f "$work/typed"
    keyed 'pa|ss|x|\x7f|\e[A|!|\r' "MAIA_INSTALL_PLAIN=1 sh '$work/ask-secret.sh'"
    [ "$(cat "$work/typed" 2>/dev/null)" = 'pass!' ] && [ "$(stars_in "$work/out")" = 6 ] \
        && grep -q "$(printf '\b \b')" "$work/out" && ! grep -q -e pass -e 'ss' "$work/out" \
        && ok "as plain text, a password is typed as stars: Backspace takes one back, an arrow key is no part of it" \
        || { fail "a password as plain text (status $status, typed '$(cat "$work/typed" 2>&1)', $(stars_in "$work/out") stars):"; cat -v "$work/out"; }
    keyed '\x04' "MAIA_INSTALL_PLAIN=1 sh '$work/ask-secret.sh'"
    grep -q '^status=1' "$work/out" && grep -q -w 'icanon' "$work/out" && ! grep -q -e '-icanon' -e '-echo ' "$work/out" \
        && ok "Ctrl-D leaves the question, and the terminal is as it was" \
        || { fail "a password as plain text, left with Ctrl-D:"; cat -v "$work/out"; }
    cui_perl=
    for perl in perl /usr/pkg/bin/perl; do
        "$perl" -MCurses::UI -e 1 2>/dev/null && { cui_perl=$perl; break; }
    done
    for prog in bsddialog whiptail dialog cui; do
        case "$os:$prog" in
        linux:bsddialog) continue ;;
        *:cui) [ -n "$cui_perl" ] || continue ;;
        *) command -v "$prog" >/dev/null 2>&1 || continue ;;
        esac
        rm -f "$work/typed"
        keyed 'pa|ss|x|\x7f|\r' "MAIA_INSTALL_MENUS=$prog sh '$work/ask-secret.sh'"
        [ "$(cat "$work/typed" 2>/dev/null)" = pass ] && [ "$(stars_in "$work/out")" -ge 5 ] && ! grep -q pass "$work/out" \
            && ok "$prog shows a password as stars, and gives what was typed" \
            || { fail "a password with $prog (status $status, typed '$(cat "$work/typed" 2>&1)', $(stars_in "$work/out") stars):"; cat -v "$work/out"; }
    done

    # 13. frontend/cui.pl, the boxes drawn with Curses::UI (NetBSD's program
    #     for menus), where that Perl module is here: the answers and the
    #     status of each box, the keys, and the whole of the questions.
    if [ -z "$cui_perl" ]; then
        echo "skip - frontend/cui.pl: the Perl module Curses::UI is not here"
    else
        # box KEYS ARGS: one box; its answer in $answer, its status in $status
        box() {
            _keys=$1
            shift
            rm -f "$work/answer"
            "$python" tests/on-terminal.py "keys:$_keys" "$cui_perl frontend/cui.pl --backtitle Test $* 3>'$work/answer' 2>>'$work/perl-said'" >"$work/out" 2>&1
            status=$?
            answer=$(cat "$work/answer" 2>/dev/null)
        }
        : >"$work/perl-said"
        menu="--title Pick --default-item two --menu 'One of three.' 12 74 3 one 'The first' two 'The second' three 'The third'"
        box '\r' "$menu"
        [ "$status:$answer" = 0:two ] && grep -q 'The second' "$work/out" && ! grep -q -w two "$work/out" \
            && ok "cui.pl, a menu: Enter takes the line it opens on, and the tags are not shown" \
            || { fail "cui.pl, a menu answered with Enter (status $status, answer '$answer'):"; cat -v "$work/out"; }
        box 'j|\r' "$menu"; _a=$answer
        box 'k|\r' "$menu"; _b=$answer
        box '\e[B|\r' "$menu"; _c=$answer
        box '\t|\r' "$menu"
        [ "$_a:$_b:$_c:$status:$answer" = three:one:three:0:two ] \
            && ok "cui.pl, a menu: down and up move the choice, also as an arrow key's letters; OK takes it" \
            || fail "cui.pl, a menu's keys: down '$_a', up '$_b', the down arrow's letters '$_c', OK '$answer' (status $status)"
        box '\t|\t|\r' "$menu"; _s=$status
        box '\e' "$menu"
        [ "$_s:$status:$answer" = 1:255: ] && ok "cui.pl, a menu: Cancel is status 1 and Esc 255, with no answer" \
            || fail "cui.pl, a menu left: Cancel gave status $_s, Esc $status, answer '$answer'"
        box '\r' "--title Name --inputbox 'A name.' 8 74 maia"; _a=$answer
        box '_db|\r' "--title Name --inputbox 'A name.' 8 74 maia"; _b=$answer
        box '\x15|other\r' "--title Name --inputbox 'A name.' 8 74 maia"
        [ "$_a:$_b:$status:$answer" = maia:maia_db:0:other ] \
            && ok "cui.pl, a field: Enter keeps what is offered, typing adds to it, Ctrl-U clears it; text that comes with its Enter is taken" \
            || fail "cui.pl, a field: Enter '$_a', typed '$_b', cleared and pasted '$answer' (status $status)"
        box '\r' "--title Sure --yesno 'Yes or no?' 8 74"; _a=$status
        box '\r' "--title Sure --defaultno --yesno 'Yes or no?' 8 74"; _b=$status
        box '\t|\r' "--title Sure --defaultno --yesno 'Yes or no?' 8 74"; _c=$status
        box '\r' "--title Note --msgbox 'Read this.' 8 74"
        [ "$_a:$_b:$_c:$status" = 0:1:0:0 ] && ok "cui.pl, yes or no: status 0 and 1, and --defaultno opens on No; a note is status 0" \
            || fail "cui.pl, yes or no: yes gave $_a, --defaultno $_b, and moved to Yes $_c; a note $status"
        # a text taller than the terminal scrolls, and says so
        _long=$(i=0; while [ "$i" -lt 40 ]; do i=$((i + 1)); echo "Line $i of a long text."; done)
        box '\e[6~|\e[6~|\r' "--title Long --msgbox '$_long' 21 74"
        [ "$status" = 0 ] && grep -q 'more: Page Down' "$work/out" && grep -q 'Line 40 of' "$work/out" && grep -q 'the end' "$work/out" \
            && ok "cui.pl, a text taller than the terminal: Page Down goes through it to its end" \
            || { fail "cui.pl, a tall text (status $status):"; cat -v "$work/out"; }
        [ ! -s "$work/perl-said" ] && ok "cui.pl, through all of these: Perl had nothing to say (no warnings)" \
            || { fail "cui.pl: Perl said, on standard error:"; cat "$work/perl-said"; }
        "$cui_perl" frontend/cui.pl --title x --nosuchbox y 8 74 >"$work/out" 2>&1 3>&1
        [ "$?" = 2 ] && grep -q 'unknown argument' "$work/out" && ok "cui.pl, arguments it cannot use: said, status 2" \
            || { fail "cui.pl with an unknown argument:"; cat "$work/out"; }
        # the questions themselves, with these boxes: a new Maia Mailguard,
        # everything on this host, as in 1.
        ( cd "$work" && rm -f installer.tmpl && "$python" "$tree/tests/on-terminal.py" \
            'keys:\r|\r|\r|\r|\r|\r|s3cret|\r|s3cret|\r|\x15|mx.example.com|\r|\r|\r|\r|\t|\r' \
            "MAIA_INSTALL_MENUS=cui MAIA_INSTALL_UNATTENDED=0 sh ./$os/scripts/get-info.sh" >out 2>&1 )
        ( cd "$work" && has 'PARTS=database mx scan web cron' && has DB_INSTALL && has 'FQDN=mx.example.com' \
            && has 'MAIAPASS=s3cret' && has 'MAILDOMAIN=example.com' && ! grep -q s3cret out ) \
            && ok "the questions, asked with cui.pl: installer.tmpl is as answered, and the password is shown nowhere" \
            || { fail "the questions with cui.pl:"; cat "$work/installer.tmpl" 2>&1; tail -c 1500 "$work/out" | cat -v; }
    fi
    cd "$work" || exit 2
fi

# 15. is below, after 14.: it needs no terminal of its own for most of it.

# 14. The options, of ./install and of an installer run by itself
#     (frontend/options.sh): the help, which shows nothing else and changes
#     nothing; an option that cannot be used stops before anything is done;
#     and the options that are settings set what their environment variables
#     do.
cd "$tree" || exit 2
this=$(sh ./install -n 2>/dev/null | sed -n 's/^  sh \(installers\/.*\)$/\1/p')
sh ./install --help >"$work/help" 2>&1
status=$?
[ "$status" = 0 ] && head -n 1 "$work/help" | grep -q '^usage: ./install' \
    && grep -q -e '--text ' "$work/help" && grep -q -e '--menus=NAME' "$work/help" && grep -q -e '--no-color' "$work/help" \
    && grep -q -e '--unattended' "$work/help" && grep -q -e '--verbose' "$work/help" && grep -q -e '--show-roles' "$work/help" && grep -q -e '--cron ' "$work/help" \
    && grep -q -e '--rescue ' "$work/help" && grep -q 'ONE host' "$work/help" && grep -q 'the word "rescue" is typed' "$work/help" \
    && ok "./install --help lists the options, and says what --cron and --rescue do" \
    || { fail "./install --help (status $status):"; cat "$work/help"; }
sh ./install -h >"$work/help-h" 2>&1
cmp -s "$work/help" "$work/help-h" && ok "-h is --help" || fail "./install -h does not show what --help shows"
if [ -n "$this" ]; then
    case "$(head -n 1 "$this")" in *bash*) run=bash ;; *) run=sh ;; esac
    $run "$this" --help >"$work/help-installer" 2>&1
    cmp -s "$work/help" "$work/help-installer" && ok "$this --help shows the same, and nothing else" \
        || { fail "$this --help differs from ./install --help:"; head -n 5 "$work/help-installer"; }
    $run "$this" --no-such-option >"$work/out" 2>&1
    status=$?
    [ "$status" = 2 ] && grep -q 'unknown option: --no-such-option' "$work/out" && ! grep -q '==>' "$work/out" \
        && ok "$this with an option it does not know stops at once, status 2" \
        || { fail "$this --no-such-option (status $status):"; cat "$work/out"; }
    $run "$this" -n >"$work/out" 2>&1
    [ "$?" = 2 ] && grep -q "is ./install's" "$work/out" && ok "-n is ./install's alone: an installer says so" \
        || { fail "$this -n:"; cat "$work/out"; }
else
    echo "skip - an installer's own options: there is no installer here for this system"
fi
sh ./install --no-such-option >"$work/out" 2>&1
status=$?
[ "$status" = 2 ] && grep -q 'unknown option: --no-such-option' "$work/out" && grep -q -e '--help lists them' "$work/out" \
    && ok "./install with an option it does not know stops at once, status 2, and names --help" \
    || { fail "./install --no-such-option (status $status):"; cat "$work/out"; }
sh ./install --menus=vim >"$work/out" 2>&1
[ "$?" = 2 ] && grep -q 'takes whiptail, dialog, bsddialog or cui' "$work/out" \
    && ok "--menus takes the four programs' names only" || { fail "./install --menus=vim:"; cat "$work/out"; }
got=$(sh -c 'unset MAIA_INSTALL_PLAIN MAIA_INSTALL_MENUS NO_COLOR MAIA_INSTALL_UNATTENDED MAIA_INSTALL_RESCUE MAIA_INSTALL_VERBOSE
           MAIA_COLOR=1; export MAIA_COLOR
           . ./frontend/options.sh; options_read --text --menus=dialog --no-color --unattended --rescue --verbose || exit 9
           sh -c "echo \$MAIA_INSTALL_PLAIN \$MAIA_INSTALL_MENUS \$NO_COLOR \$MAIA_INSTALL_UNATTENDED \$MAIA_INSTALL_RESCUE \$MAIA_INSTALL_VERBOSE \${MAIA_COLOR:-none}"; echo "$opt_do"' 2>&1)
[ "$got" = "1 dialog 1 1 1 1 none
install" ] && ok "--text, --menus=, --no-color, --unattended, --rescue and --verbose set what their environment variables do, for what the installer runs too" \
    || fail "the options that are settings gave: $got"
got=$(sh -c '. ./frontend/options.sh
    for o in --show-roles --showroles --cron "--cron --show-roles" "--rescue --cron -h" "-n --cron" ""; do
        options_read $o >/dev/null 2>&1; printf "%s " "$opt_do"
    done')
[ "$got" = "show-roles show-roles cron show-roles help which install " ] \
    && ok "--show-roles (and --showroles), --cron, -n and the help are one thing to do each, the one that changes least first" \
    || fail "what the options ask to be done: $got"
got=$(TERM=xterm MAIA_COLOR=1 sh -c ". ./$os/scripts/installer-lib.sh; installer_options --unattended --no-color; echo \"\$UNATTENDED/\$c_stage/\"" 2>&1)
[ "$got" = "1//" ] && ok "an installer has them before it shows anything: unattended, and without colour" \
    || fail "installer_options --unattended --no-color gave: $got"
if sh upgrade/maia-upgrade.sh --installed >/dev/null 2>&1; then
    echo "skip - ./install --show-roles on a host without Maia Mailguard: this one has it (tests/found-screen.sh)"
else
    sh ./install --show-roles >"$work/out" 2>&1
    [ "$?" = 0 ] && grep -q 'No Maia Mailguard was found on this host' "$work/out" && [ "$(wc -l <"$work/out")" -eq 1 ] \
        && ok "./install --show-roles on a host without Maia Mailguard says so, and no more" \
        || { fail "./install --show-roles without Maia Mailguard:"; cat "$work/out"; }
fi

# 14b. The release this host runs (frontend/releases.sh): which are too old,
#      which is about to lose its installer, and which are neither, among
#      them every one that has an installer; what ./install says on one that
#      is too old; and what an installer does there and on one that is about
#      to lose its own (release_check, installer-lib.sh). MAIA_OS_RELEASE
#      names the system.
cd "$tree" || exit 2
system() { printf 'ID=%s\nVERSION_ID="%s"\nPRETTY_NAME="%s"\n' "$1" "$2" "${3:-$1 $2}" >"$work/os-release"; }
wrong=
for want in past:debian:8 past:debian:9 past:debian:10 leaving:debian:11 :debian:12 :debian:13 :debian:14 :debian: \
    past:ubuntu:16.04 past:ubuntu:18.04 past:ubuntu:20.04 past:ubuntu:20.10 :ubuntu:22.04 past:ubuntu:23.10 \
    :ubuntu:24.04 past:ubuntu:24.10 past:ubuntu:25.10 :ubuntu:26.04 :ubuntu:26.10 \
    past:centos:6 past:centos:7 past:centos:8 :centos:9 :centos:10 past:rhel:7.9 old:rhel:8.10 :rhel:9.6 :rhel:10.1 \
    old:rocky:8.10 :rocky:9.6 :rocky:10.1 old:almalinux:8.10 :almalinux:9.6 :almalinux:10.1 past:ol:7.9 old:ol:8.10 \
    past:fedora:32 past:fedora:43 :fedora:44 :fedora:45 :fedora:46 :arch: past:opensuse-leap:15.6 :opensuse-leap:16.0 \
    past:freebsd:12.4 past:freebsd:13.5 :freebsd:14.4 :freebsd:15.2 past:openbsd:6.9 past:openbsd:7.8 :openbsd:7.9 \
    :openbsd:8.0 :openbsd:8.1 past:netbsd:8.3 past:netbsd:9.5 :netbsd:10.2 :netbsd:11.1 :netbsd:12.0; do
    _rest=${want#*:}
    system "${_rest%%:*}" "${_rest#*:}"
    got=$(MAIA_OS_RELEASE=$work/os-release sh -c '. ./frontend/releases.sh; release_here; echo "$rel_state"')
    [ "$got" = "${want%%:*}" ] || wrong="$wrong $_rest(${got:-none})"
done
[ -z "$wrong" ] && ok "the releases that are too old, and the one about to lose its installer, are told from the others" \
    || fail "releases taken for what they are not:$wrong"
wrong=
for f in installers/*-[0-9]*.sh; do
    _n=$(basename "$f" .sh)
    _v=${_n##*-}
    case "$_n" in ubuntu-*) _v=$_v.04 ;; esac
    system "${_n%-*}" "$_v"
    MAIA_OS_RELEASE=$work/os-release sh ./install -n >"$work/out" 2>&1
    [ "$?" = 0 ] && grep -q "^  sh $f\$" "$work/out" || wrong="$wrong $_n"
    case "$_n" in
    debian-11) grep -q 'will be removed after' "$work/out" || wrong="$wrong $_n" ;;
    *) grep -q -e 'support' -e 'too old' "$work/out" && wrong="$wrong $_n" ;;
    esac
done
[ -z "$wrong" ] && ok "every release with an installer gets it, and Debian 11's says that it is about to go" \
    || fail "./install -n is wrong for:$wrong"
wrong=
for want in "debian=10=Debian GNU/Linux 10 (buster)=Debian 12 or 13" "centos=7=CentOS Linux 7 (Core)=Rocky Linux" \
    "ubuntu=20.04=Ubuntu 20.04.6 LTS=Ubuntu 24.04" "rocky=8.10=Rocky Linux 8.10=Rocky Linux 9 or 10" \
    "freebsd=13.5=FreeBSD 13.5-RELEASE=FreeBSD 14 or 15"; do
    _id=${want%%=*}; _r=${want#*=}; _v=${_r%%=*}; _r=${_r#*=}
    system "$_id" "$_v" "${_r%%=*}"
    MAIA_OS_RELEASE=$work/os-release sh ./install >"$work/out" 2>&1 </dev/null
    [ "$?" = 1 ] && grep -q -F "${_r%%=*} is too old" "$work/out" && tr '\n' ' ' <"$work/out" | grep -q -F "${_r##*=}" \
        && grep -q 'Nothing was installed, and nothing changed' "$work/out" && ! grep -q 'by hand' "$work/out" \
        || wrong="$wrong $_id-$_v"
done
[ -z "$wrong" ] && ok "./install on a release that is too old says so, says what to move to, and changes nothing" \
    || { fail "./install on a release that is too old:$wrong"; cat "$work/out"; }
echo 'CentOS release 6.10 (Final)' >"$work/redhat-release"
MAIA_OS_RELEASE=$work/none MAIA_REDHAT_RELEASE=$work/redhat-release sh ./install >"$work/out" 2>&1 </dev/null
[ "$?" = 1 ] && grep -q 'CentOS release 6.10 (Final) is too old' "$work/out" \
    && ok "nor is CentOS 6 missed, which has no /etc/os-release" \
    || { fail "./install on CentOS 6:"; cat "$work/out"; }
system ubuntu 22.04
MAIA_OS_RELEASE=$work/os-release sh ./install >"$work/out" 2>&1 </dev/null
[ "$?" = 1 ] && grep -q 'There is no installer here' "$work/out" && ! grep -q 'too old' "$work/out" \
    && ok "a supported release without an installer is not called too old" \
    || { fail "./install on Ubuntu 22.04:"; cat "$work/out"; }
# an installer there: upgrade_if_installed, with the answers in $1
starts() {
    printf '%b' "$1" | env MAIA_OS_RELEASE="$work/os-release" MAIA_INSTALL_PLAIN=1 MAIA_INSTALL_UNATTENDED="$2" \
        sh -c ". ./$os/scripts/installer-lib.sh; upgrade_if_installed; echo 'it goes on'" >"$work/out" 2>&1
    status=$?
}
if sh upgrade/maia-upgrade.sh --installed >/dev/null 2>&1; then
    echo "skip - an installer on a release that is too old: this host has Maia Mailguard"
else
    system fedora 43 "Fedora Linux 43"
    starts '' 0
    [ "$status" = 1 ] && grep -q 'Fedora Linux 43 is too old' "$work/out" && ! grep -q 'it goes on' "$work/out" \
        && ok "an installer for every release stops on one that is too old, before it asks anything" \
        || { fail "an installer on Fedora 43 (status $status):"; cat "$work/out"; }
    system debian 11 "Debian GNU/Linux 11 (bullseye)"
    starts '\n' 0
    [ "$status" = 1 ] && grep -q 'will be removed' "$work/out" && grep -q 'all the same?' "$work/out" \
        && grep -q 'nothing was installed, and nothing changed' "$work/out" && ! grep -q 'it goes on' "$work/out" \
        && ok "on Debian 11 the installer says that it is about to go, and Enter leaves it" \
        || { fail "an installer on Debian 11, answered with Enter (status $status):"; cat "$work/out"; }
    starts 'y\n' 0
    [ "$status" = 0 ] && grep -q 'it goes on' "$work/out" && ok "answered with yes, it goes on" \
        || { fail "an installer on Debian 11, answered with yes (status $status):"; cat "$work/out"; }
    starts '' 1
    [ "$status" = 0 ] && grep -q 'it goes on' "$work/out" && grep -q '^warning: Debian GNU/Linux 11' "$work/out" \
        && ok "unattended, it warns and goes on" \
        || { fail "an unattended installer on Debian 11 (status $status):"; cat "$work/out"; }
    system fedora 43 "Fedora Linux 43"
    env MAIA_OS_RELEASE="$work/os-release" MAIA_INSTALL_PLAIN=1 MAIA_INSTALL_RESCUE=1 MAIA_INSTALL_UNATTENDED=1 \
        sh -c ". ./$os/scripts/installer-lib.sh; upgrade_if_installed; echo 'it goes on'" >"$work/out" 2>&1
    [ "$?" = 1 ] && grep -q 'is too old' "$work/out" && ! grep -q -i -e 'it goes on' -e 'moved' "$work/out" \
        && ok "--rescue stops on one that is too old too, before it moves anything aside" \
        || { fail "--rescue on Fedora 43:"; cat "$work/out"; }
    system debian 13 "Debian GNU/Linux 13 (trixie)"
    starts '' 0
    [ "$status" = 0 ] && ! grep -q -i -e 'support' -e 'too old' "$work/out" && ok "a supported release hears nothing of it" \
        || { fail "an installer on Debian 13 (status $status):"; cat "$work/out"; }
fi
# (a host that has Maia Mailguard: the upgrade is not refused, and is warned of)
wrong=
for want in "fedora 43" "debian 11"; do
    system ${want% *} ${want#* }
    for un in 0 1; do
        env MAIA_OS_RELEASE="$work/os-release" MAIA_INSTALL_PLAIN=1 MAIA_INSTALL_UNATTENDED=$un \
            sh -c ". ./$os/scripts/installer-lib.sh; release_check upgrade; echo 'it goes on'" >"$work/out" 2>&1 </dev/null
        [ "$?" = 0 ] && grep -q 'it goes on' "$work/out" && tr '\n' ' ' <"$work/out" | tr -s ' ' | grep -q 'can be upgraded' \
            && ! grep -q 'all the same' "$work/out" || wrong="$wrong $want ($un);"
    done
done
[ -z "$wrong" ] && ok "a Maia Mailguard that is on such a host already is upgraded still, with a warning" \
    || { fail "an upgrade on:$wrong"; cat "$work/out"; }

# 15. Long steps (quietly, cpan_modules and step_wait, in installer-lib.sh).
#     With ./install at a terminal, a step shows one line of progress, and
#     what it says goes to the log; its last lines are shown when it fails.
#     Otherwise (no terminal, --verbose, unattended) it says what it says,
#     as before. The steps here are a cpanm of the test's, and sh.
mkdir -p "$work/steps"
cat >"$work/steps/cpanm" <<'STUB'
#!/bin/sh
echo "--> Working on $1"
sleep 2
[ "$1" = Bad::One ] && { echo "! Installing $1 failed"; exit 1; }
echo "Successfully installed $1"
STUB
chmod 755 "$work/steps/cpanm"
cat >"$work/steps.sh" <<STEPS
. ./$os/scripts/installer-lib.sh
cpan_modules Good::One Bad::One Another::Good
quietly_fine="0 1" quietly "Rules of the test" sh -c 'echo fetching; sleep 2; exit 1'
echo "rules status \$?"
quietly "A step that fails" sh -c 'echo its-first-line; echo its-last-line; sleep 2; exit 3' || echo "failing status \$?"
echo "after: quietly_ok=\$quietly_ok quietly_fine=\$quietly_fine"
STEPS
# as they are: no terminal
: >"$work/steps.log"
PATH=$work/steps:$PATH MAIA_INSTALL_TTY=1 MAIA_INSTALL_LOG=$work/steps.log MAIA_INSTALL_VERBOSE=1 \
    sh "$work/steps.sh" >"$work/out" 2>&1
grep -q 'Successfully installed Good::One' "$work/out" && grep -q 'Installing Bad::One failed' "$work/out" \
    && grep -q '^rules status 1' "$work/out" && grep -q '^failing status 3' "$work/out" && grep -q 'its-last-line' "$work/out" \
    && ! grep -q 'what it said' "$work/out" "$work/steps.log" && ! grep -q ' of 3 ' "$work/out" \
    && ok "with --verbose (MAIA_INSTALL_VERBOSE=1), the long steps say what they say, and nothing is added" \
    || { fail "the long steps, with MAIA_INSTALL_VERBOSE=1:"; cat "$work/out"; }
PATH=$work/steps:$PATH MAIA_INSTALL_UNATTENDED=1 MAIA_INSTALL_TTY=1 MAIA_INSTALL_LOG=$work/steps.log \
    sh "$work/steps.sh" >"$work/out" 2>&1
grep -q 'Successfully installed Good::One' "$work/out" && ! grep -q 'what it said' "$work/out" "$work/steps.log" \
    && ok "unattended, the same" || { fail "the long steps, unattended:"; cat "$work/out"; }
# a step that runs behind the shell is stopped with it, and what the shell
# did on a signal before is what it does after
cat >"$work/behind.sh" <<BEHIND
. ./$os/scripts/installer-lib.sh
trap 'echo was-here' USR1
sleep 1 &
step_wait "A short one" \$!
trap >"$work/traps"
sleep 300 &
echo \$! >"$work/behind.pid"
step_wait "A long one" \$!
BEHIND
sh "$work/behind.sh" >"$work/out" 2>&1 &
shell=$!
i=0
while [ ! -s "$work/behind.pid" ] && [ "$i" -lt 20 ]; do sleep 1; i=$((i + 1)); done
sleep 1
behind=$(cat "$work/behind.pid" 2>/dev/null)
kill -TERM "$shell" 2>/dev/null
wait "$shell"
status=$?
sleep 1
[ "$status" = 130 ] && [ -n "$behind" ] && ! kill -0 "$behind" 2>/dev/null && grep -q 'was-here' "$work/traps" \
    && ok "a step that runs behind the installer is stopped with it (status 130); the shell's own traps are kept" \
    || { fail "step_wait, stopped (status $status, the step ${behind:-unknown} $(kill -0 "$behind" 2>/dev/null && echo still runs || echo is gone)):"; cat "$work/out" "$work/traps" 2>&1; kill "$behind" 2>/dev/null; }
if [ -z "$python" ]; then
    echo "skip - the line of progress on a terminal: python3 is not here"
else
    : >"$work/steps.log"
    "$python" tests/on-terminal.py "" \
        "PATH=$work/steps:\$PATH MAIA_INSTALL_TTY=1 MAIA_INSTALL_LOG=$work/steps.log; export PATH MAIA_INSTALL_TTY MAIA_INSTALL_LOG; { sh '$work/steps.sh' 2>&1; } | tee -a '$work/steps.log'" \
        >"$work/out" 2>&1
    grep -q 'Perl modules from CPAN: 1 of 3 (Good::One)  [-|/\\]  0:0' "$work/out" \
        && grep -q 'Perl modules from CPAN: 3 of 3 (Another::Good)  [-|/\\]  0:0' "$work/out" \
        && grep -q 'Rules of the test  [-|/\\]  0:0' "$work/out" \
        && ok "at a terminal with ./install: a line of progress, counted, with a mark that turns and the time" \
        || { fail "the line of progress:"; cat -v "$work/out"; }
    ! grep -q 'Successfully installed' "$work/out" && ! grep -q 'fetching' "$work/out" \
        && grep -q 'what it said ---' "$work/steps.log" && grep -q 'Successfully installed Another::Good' "$work/steps.log" \
        && grep -q '^fetching' "$work/steps.log" && grep -q -- '--- (status 1, 0:0' "$work/steps.log" \
        && ! grep -q '  [-|/\\]  0:0' "$work/steps.log" \
        && ok "what the steps say is in the log, under a line that names each, and not on the terminal; the line of progress is not in the log" \
        || { fail "the steps' output and the log:"; cat -v "$work/out"; cat "$work/steps.log"; }
    grep -q 'Bad::One): status 1' "$work/out" && grep -q '| ! Installing Bad::One failed' "$work/out" \
        && grep -q 'cpanm could not build Bad::One' "$work/out" \
        && grep -q 'A step that fails: status 3' "$work/out" && grep -q '| its-last-line' "$work/out" && grep -q 'failing status 3' "$work/out" \
        && ok "a step that fails shows the last of what it said, and its status is the command's" \
        || { fail "a failing step:"; cat -v "$work/out"; }
    grep -q "ok:.* Rules of the test (0:0" "$work/out" && grep -q '^rules status 1' "$work/out" \
        && grep -q 'after: quietly_ok=1 quietly_fine=0' "$work/out" \
        && ok "a status that is no failure for a command (sa-update's 1) is said as ok, for that step alone" \
        || { fail "quietly_fine:"; cat -v "$work/out"; }
    # ./install itself, with an installer of the test's for this system in
    # a tree of the test's: it is ./install that says a terminal shows the
    # installer, and where the log is
    if [ -n "$this" ]; then
        mkdir -p "$work/tree/installers"
        cp install "$work/tree/install"
        for d in frontend linux freebsd openbsd netbsd upgrade; do ln -s "$tree/$d" "$work/tree/$d"; done
        cat >"$work/tree/$this" <<INSTALLER
. ./$os/scripts/installer-lib.sh
installer_options "\$@"
stage "An installer of the test's"
quietly "A long step of the test's" sh -c 'echo said-by-the-step; sleep 2'
echo "the installer ends"
INSTALLER
        "$python" tests/on-terminal.py "" "cd '$work/tree' && sh ./install" >"$work/out" 2>&1
        status=$?
        [ "$status" = 0 ] && grep -q "A long step of the test's  [-|/\\\\]  0:0" "$work/out" && ! grep -q 'said-by-the-step' "$work/out" \
            && grep -q "ok:.* A long step of the test's (0:0" "$work/out" \
            && grep -q '^said-by-the-step' "$work/tree/install.log" && grep -q "^--- A long step of the test's: what it said ---" "$work/tree/install.log" \
            && grep -q '^the installer ends' "$work/tree/install.log" && ! grep -q "$esc" "$work/tree/install.log" \
            && ok "./install at a terminal: the step's line of progress on the terminal, what it said in install.log" \
            || { fail "./install with a long step (status $status):"; cat -v "$work/out"; cat -v "$work/tree/install.log" 2>&1; }
        "$python" tests/on-terminal.py "" "cd '$work/tree' && sh ./install --verbose" >"$work/out" 2>&1
        grep -q 'said-by-the-step' "$work/out" && ! grep -q "A long step of the test's  [-|/\\\\]  0:0" "$work/out" \
            && grep -q '^said-by-the-step' "$work/tree/install.log" \
            && ok "./install --verbose: the step says what it says, on the terminal and in install.log" \
            || { fail "./install --verbose with a long step:"; cat -v "$work/out"; }
    fi
fi

# 16. A list to tick (ui_checklist, through frontend/choose.sh, which
#     --rescue asks with): as plain text a yes or no for each line, Enter
#     for how the line comes, and a line under another goes with it when
#     that one is yes; with each program for menus that is here, the space
#     bar ticks. The tags that are ticked are printed, one a line.
list="sh frontend/choose.sh 'What to clear' 'Tick them.' one 'The first' on two 'The second' off under '   Under the second' on four 'The fourth' on five 'The fifth' off"
got=$(printf '\n\n\n\n\n' | MAIA_INSTALL_PLAIN=1 sh -c "$list" 2>"$work/err" | tr '\n' ' ')
[ "$got" = "one under four " ] && grep -q 'The second \[y/N\]' "$work/err" && grep -q 'The first \[Y/n\]' "$work/err" \
    && ok "a list to tick, as plain text: Enter takes each line as it comes" \
    || { fail "the list as it comes gave '$got':"; cat "$work/err"; }
got=$(printf 'n\ny\n\ny\n' | MAIA_INSTALL_PLAIN=1 sh -c "$list" 2>"$work/err" | tr '\n' ' ')
[ "$got" = "two under four five " ] && grep -q 'Under the second: with the line above' "$work/err" \
    && ok "a line under another is not asked when that one is yes, and is ticked with it" \
    || { fail "the list with the second line answered yes gave '$got':"; cat "$work/err"; }
printf 'y\n' | MAIA_INSTALL_PLAIN=1 sh -c "$list" >"$work/out" 2>/dev/null
[ "$?" = 1 ] && [ ! -s "$work/out" ] && ok "the end of the answers leaves the list: status 1, and nothing ticked" \
    || { fail "the list, left half way:"; cat "$work/out"; }
if [ -n "$python" ]; then
    cd "$tree" || exit 2
    for prog in bsddialog whiptail dialog cui; do
        case "$os:$prog" in
        linux:bsddialog) continue ;;
        *:cui) [ -n "$cui_perl" ] || continue ;;
        *) command -v "$prog" >/dev/null 2>&1 || continue ;;
        esac
        # the down arrow to the second line, the space bar, Enter
        rm -f "$work/ticked"
        "$python" tests/on-terminal.py 'keys:\eOB| |\r' "MAIA_INSTALL_MENUS=$prog $list >'$work/ticked'" >"$work/out" 2>&1
        status=$?
        got=$(tr '\n' ' ' <"$work/ticked" 2>/dev/null)
        [ "$status" = 0 ] && [ "$got" = "one two under four " ] \
            && ok "$prog: a list to tick, and the space bar ticks a line" \
            || { fail "the list with $prog (status $status) gave '$got':"; cat -v "$work/out" | tail -c 1500; }
    done
fi
cd "$work" || exit 2

# 16b. --sa-add-channel and --sa-remove-channel (frontend/options.sh)
(
    cd "$tree" || exit 9
    . ./frontend/options.sh
    options_read --sa-add-channel=kam && [ "$opt_do:$opt_channels_add" = "sa-channels: kam" ] || exit 1
    options_read --sa-remove-channel=kam && [ "$opt_do:$opt_channels_remove" = "sa-channels: kam" ] || exit 2
    options_read --sa-add-channel="$tree/files/sa-channels/kam.conf" && [ "$opt_do" = sa-channels ] || exit 3
    options_read --sa-add-channel=nosuch 2>"$work/err" && exit 4
    grep -q "takes kam, or a publisher's channel file" "$work/err" || exit 5
    options_read --sa-add-channel= 2>/dev/null && exit 6
    options_read --sa-add-channel=/no/such/file.conf 2>/dev/null && exit 7
    options_read --sa-add-channel=kam --help && [ "$opt_do" = help ] || exit 8
)
status=$?
[ "$status" = 0 ] && ok "--sa-add-channel takes a channel there is, or a file by its path, and no other; --sa-remove-channel takes a name" \
    || fail "--sa-add-channel or --sa-remove-channel is not read as it should be (step $status)"
options_channels=$(cd "$tree" && . ./frontend/options.sh && options_help | grep -c -e '--sa-add-channel=NAME' -e '--sa-remove-channel=NAME')
[ "$options_channels" -ge 3 ] && ok "--help has both" || fail "--help does not have --sa-add-channel and --sa-remove-channel"

# 17. SpamAssassin from its own release (frontend/sa-pin.sh, the question in
#     questions.sh, and sa_tmpl_check in linux/scripts/spamassassin-source.sh).
#     The pin is one of the test's own, in this folder: without one, as in
#     the tests above, nothing is asked.
cp_pin() { mkdir -p files && sed "s/^SYSTEMS=.*/SYSTEMS=$1/" "$tree/files/spamassassin.pin" >files/spamassassin.pin; }
here=$(. ./frontend/sa-pin.sh; sa_system)
pinned=$(sed -n 's/^VERSION=//p' "$tree/files/spamassassin.pin")
case "$(sed -n 's/^SHA256=//p' "$tree/files/spamassassin.pin"):$(sed -n 's/^RULES_SHA256=//p' "$tree/files/spamassassin.pin")" in
????????????????????????????????????????????????????????????????:????????????????????????????????????????????????????????????????)
    [ -n "$pinned" ] && ok "files/spamassassin.pin names a release ($pinned) and two SHA-256 checksums" \
        || fail "files/spamassassin.pin names no release" ;;
*) fail "files/spamassassin.pin does not have two SHA-256 checksums" ;;
esac
# (a system the pin does not name: nothing is asked, and no line is written)
cp_pin "no-such-system-1"
answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\nyes\n'
[ "$status" = 0 ] && has 'PARTS=database mx scan web cron' && ! grep -q '^SPAMASSASSIN=' installer.tmpl && ! shown "from its own release" \
    && ok "a system the pin does not name: SpamAssassin is not asked about" \
    || { fail "SpamAssassin was asked about on a system the pin does not name (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
# (which of two releases is the older one)
( . ./frontend/sa-pin.sh
  sa_older 4.0.1 4.0.3 && sa_older 3.4.6 4.0.3 && sa_older 4.0.3 4.0.10 && sa_older "" 4.0.3 \
      && ! sa_older 4.0.3 4.0.3 && ! sa_older 4.0.10 4.0.3 && ! sa_older 4.1.0 4.0.3 ) \
    && ok "sa_older: 4.0.1 and 3.4.6 are older than 4.0.3, 4.0.3 than 4.0.10, and an unknown one than any" \
    || fail "sa_older does not tell which release is the older"
# (when there is something to install over a release that is here: one that
# is older, or the same without the pin's fix)
(
    . ./frontend/sa-pin.sh
    sa_marker=$work/sa-marker
    printf 'VERSION=4.0.3\nPATCH=one.patch\nREASON=x\n' >files/spamassassin.pin
    sa_perl_version() { echo "$has /usr/local/share/perl/Mail/SpamAssassin.pm"; }
    current() { has=$1; if [ -n "$2" ]; then echo "PATCH=$2"; else echo "VERSION=$1"; fi >"$sa_marker"; sa_source_current; }
    current 4.0.3 one.patch && ! current 4.0.3 "" && ! current 4.0.3 other.patch \
        && ! current 4.0.2 one.patch && current 4.0.4 "" || exit 1
    sed -i.bak '/^PATCH=/d' files/spamassassin.pin
    current 4.0.3 "" && current 4.0.3 one.patch && ! current 4.0.2 ""
) && ok "a release that is here is installed again when it is older than the pin's, or the same without the pin's fix" \
    || fail "sa_source_current does not tell when a release is to be installed again"
rm -f "$work/sa-marker" files/spamassassin.pin.bak
sa_fix=$(sed -n 's/^PATCH=//p' "$tree/files/spamassassin.pin")
if [ -n "$sa_fix" ]; then
    [ -f "$tree/files/$sa_fix" ] && [ -n "$(sed -n 's/^PATCH_REASON=//p' "$tree/files/spamassassin.pin")" ] \
        && ok "the fix the pin names is in files/ ($sa_fix), and the pin says what it is for" \
        || fail "the pin names a fix, $sa_fix, that is not in files/, or does not say what it is for"
fi
if [ -z "$here" ]; then
    echo "skip - the question about SpamAssassin: no /etc/os-release here to name this system by"
elif [ -n "$(. ./frontend/sa-pin.sh; sa_package_needed_by)" ]; then
    echo "skip - the question about SpamAssassin: another package here needs the system's package"
elif ( . ./frontend/sa-pin.sh; sa_source_here ); then
    echo "skip - the question about SpamAssassin: this host has a release from the installer already"
    # (it stays one, unasked)
    cp_pin "no-such-system-1 $here"
    answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\nyes\n'
    [ "$status" = 0 ] && has 'SPAMASSASSIN=source' && ! shown "Install SpamAssassin $pinned from its own release?" \
        && shown "from its own release, as now" \
        && ok "a host that has a release from the installer: not asked, and it stays one (SPAMASSASSIN=source)" \
        || { fail "a host that has a release from the installer (status $status):"; cat installer.tmpl 2>&1; tail -n 8 err; }
elif ( . ./frontend/sa-pin.sh; _p=$(sa_package_version); [ -n "$_p" ] && ! sa_older "$_p" "$pinned" ); then
    echo "skip - the question about SpamAssassin: the system's package here is no older than the pin's release"
else
    cp_pin "no-such-system-1 $here"
    # (yes as it comes)
    answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\n\nyes\n'
    [ "$status" = 0 ] && has 'SPAMASSASSIN=source' && shown "Install SpamAssassin $pinned from its own release?" \
        && shown "SpamAssassin: $pinned, from its own release" && shown "no longer cover SpamAssassin" \
        && shown "Maia recommends it" \
        && ok "a system the pin names: the question is asked, and Enter is yes (SPAMASSASSIN=source)" \
        || { fail "the question about SpamAssassin, answered with Enter (status $status):"; cat installer.tmpl 2>&1; tail -n 8 err; }
    answers '\n\n\n\ns3cret\ns3cret\nmx.example.com\n\n\n\nn\nyes\n'
    [ "$status" = 0 ] && has 'SPAMASSASSIN=package' && shown "SpamAssassin: the system's package" \
        && ok "answered with no: SPAMASSASSIN=package" \
        || { fail "the question about SpamAssassin, answered with no (status $status):"; cat installer.tmpl 2>&1; tail -n 8 err; }
    # (the web interface alone, without the maintenance jobs: no SpamAssassin
    # goes on that host)
    answers '2\n2\n\ndb.example.com\n\n\n\n\npw1\nweb.example.com\n\nyes\n'
    [ "$status" = 0 ] && has 'PARTS=web' && ! grep -q '^SPAMASSASSIN=' installer.tmpl && ! shown "from its own release" \
        && ok "the web interface alone: SpamAssassin is not asked about" \
        || { fail "SpamAssassin was asked about for the web interface alone (status $status):"; cat installer.tmpl 2>&1; tail -n 5 err; }
    # installer.tmpl's line, as an unattended install has it
    check() {
        ( UNATTENDED=1; . ./linux/scripts/installer-lib.sh; . ./linux/scripts/spamassassin-source.sh; sa_tmpl_check ) >out 2>&1
    }
    echo "SPAMASSASSIN=source" >installer.tmpl
    check && ok "SPAMASSASSIN=source is taken on a system the pin names" || { fail "SPAMASSASSIN=source was refused here:"; cat out; }
    echo "SPAMASSASSIN=sauce" >installer.tmpl
    check && fail "SPAMASSASSIN=sauce was taken" || ok "SPAMASSASSIN=sauce is refused"
    : >installer.tmpl
    check && ok "no SPAMASSASSIN line is fine: the system's package" || { fail "no SPAMASSASSIN line was refused:"; cat out; }
    cp_pin "no-such-system-1"
    echo "SPAMASSASSIN=source" >installer.tmpl
    check && fail "SPAMASSASSIN=source was taken on a system the pin does not name" \
        || ok "SPAMASSASSIN=source is refused on a system the pin does not name"
    echo "SPAMASSASSIN=package" >installer.tmpl
    check && ok "SPAMASSASSIN=package is taken anywhere" || { fail "SPAMASSASSIN=package was refused:"; cat out; }
fi
rm -rf files installer.tmpl

exit $failed
