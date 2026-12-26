#!/usr/bin/env bash
#
# debian 11 installer
#

OS=`uname | tr '[A-Z]' '[a-z]'`

# What every installer shares: the unattended mode (see
# docs/linux-unattended-install.txt), and the messages and their colours.
if [ ! -f "${OS}/scripts/installer-lib.sh" ]; then
  echo "Run this installer from the top of the Maia source tree." >&2
  exit 1
fi
. "./${OS}/scripts/installer-lib.sh"

# The options, which are ./install's (./install --help): read before
# anything is shown
installer_options "$@"

# The packages it installs: linux/packages/debian-11.sh, which the upgrade
# reads too (see docs/upgrade.txt)
. "./${OS}/packages/debian-11.sh"

stage "Maia Mailguard: the installer for Debian 11"

# Debian 11's support has ended, and this installer is to be removed after
# Maia Mailguard 1.0.6: upgrade_if_installed says so first, and asks whether to
# go on (release_check, installer-lib.sh).
#
# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed "$@"

echo "This install script is for Debian 11 Bullseye"
echo "It installs a MariaDB server here, or uses a MariaDB, MySQL or"
echo "PostgreSQL database on another server."
echo 
# set path for the install - 
PATH=`pwd`/${OS}/scripts:$PATH
export PATH

# get the info, write parames to a file
get-info.sh || exit 1

# MySQL's or Percona's server here, which apt-get would remove to install
# MariaDB's for a local database: the installer stops before it changes
# anything (installer-lib.sh)
db_conflict_check

echo "If there are no errors, this script will run to completion."
echo
echo "Note that the install could take a good while, dependng on"
echo "available computing power and network bandwidth."
echo
echo "Feel free to take a break!"
echo

stage "Installing the base packages"
slow
# install stage 1 packages

# suppress dialog boxes for package installs
export DEBIAN_FRONTEND=noninteractive

# basic sanity check -
apt-get update

# set locale for apt 
apt-get install -y locales
cp ${OS}/extras/locale.gen /etc
/usr/sbin/locale-gen

# make sure git is installed for fixes
apt-get install -y git

# make sure perl is installed 
apt-get -y install perl

# make sure we have postfix
apt-get remove --purge exim4  exim4-base  exim4-config exim4-daemon-light
apt-get install -y postfix

# find out what we need to change
process-changes.sh

#
# For a host with Maia's scripts: one with the scanner, or with the
# maintenance jobs (wants_scripts, installer-lib.sh):
# The Perl modules and SpamAssassin
if wants_scripts; then
install_scanner_packages
# a database on another server: do its details reach it? (installer-lib.sh)
db_reachable
else
# the web interface alone: the tools its packages are installed with
apt-get install -y make gcc patch
apt-get install -y curl wget telnet
apt-get install -y file
fi


# For a host with the mail server and its scanner (PARTS in installer.tmpl;
# has_part, installer-lib.sh):
# ClamAV, Maia's account, maiad, its scripts and helper programs
if has_part scan; then
stage "Installing ClamAV"
slow
#
# clamav - installed before the maia directories are set up, so that the
# clamav group exists when the temp directory is handed to it below
#
apt-get install -y clamav 
apt-get install -y clamav-daemon
apt-get install -y clamav-freshclam

# Where AppArmor confines clamd (the default on Debian and Ubuntu), its profile
# lets it read amavisd-new's temp directory but not maia's: allow that one too.
if [ -f /etc/apparmor.d/usr.sbin.clamd ] && [ -d /etc/apparmor.d/local ]; then
  if ! grep -q -F '/var/lib/maia/tmp/' /etc/apparmor.d/local/usr.sbin.clamd 2>/dev/null; then
    printf '%s\n' '# maia mailguard: let clamd read the mail maiad asks it to scan' \
                  '/var/lib/maia/tmp/ r,' \
                  '/var/lib/maia/tmp/** r,' >> /etc/apparmor.d/local/usr.sbin.clamd
  fi
  if command -v apparmor_parser >/dev/null 2>&1; then
    apparmor_parser -r /etc/apparmor.d/usr.sbin.clamd || warn "could not reload the clamd AppArmor profile"
  fi
fi

fi

# For a host with Maia's scripts: one with the scanner, or with the
# maintenance jobs (wants_scripts, installer-lib.sh):
# Maia's account, its scripts and templates; maiad, on a host with the scanner
if wants_scripts; then
stage "Setting up the maia account, maiad and its scripts"
#
# add maia user and chown all its files/dirs
#
useradd -d /var/lib/maia maia
mkdir -p /var/lib/maia
chmod 755 /var/lib/maia
chown -R maia:maia /var/lib/maia

# create and chown dirs
mkdir -p /var/log/maia
chown -R maia:maia /var/log/maia

mkdir -p  /var/lib/maia/tmp
mkdir -p  /var/lib/maia/scripts
mkdir -p  /var/lib/maia/templates
# maiad is installed owned by root, outside the maia user's home directory.
# The link keeps the path it used to have working.
mkdir -p /usr/local/sbin
if has_part scan; then
install -o root -g root -m 755 ${OS}/maiad /usr/local/sbin/maiad
ln -sfn /usr/local/sbin/maiad /var/lib/maia/maiad
fi
cp -r ${OS}/maia_scripts/* /var/lib/maia/scripts/
cp -r maia_templates/* /var/lib/maia/templates/

chown -R maia:maia /var/lib/maia
if has_part scan; then
chown -R maia:clamav /var/lib/maia/tmp
fi
chmod 2775 /var/lib/maia/tmp

mkdir -p /etc/maia
# they hold the database password: root's, readable by the maia account
# (a host with the scripts and no maiad: their lock files in a folder of
# Maia's own, as nothing there makes /var/run/maia: scripts_lock_folder)
scripts_lock_folder /var/lib/maia/run maia
install -o root -g maia -m 640 maia.conf /etc/maia/
# (maiad's own, on a host with the scanner)
if has_part scan; then
install -o root -g maia -m 640 maiad.conf /etc/maia/
fi
fi

# For a host with the mail server and its scanner (has_part):
# maiad's helper programs
if has_part scan; then

stage "Installing maiad's helper programs"
slow
# maiad helpers
apt-get install -y arc arj cabextract
# (Not lhasa: 7-Zip unpacks LHA archives, as maiad prefers)
apt-get install -y lzop pax rpm2cpio
# unrar is in Debian's non-free (Ubuntu's multiverse), which a host may not
# have: unrar-free then
if apt-cache policy unrar 2>/dev/null | grep -q 'Candidate: [^(]'; then
  apt-get install -y unrar || warn "unrar not found"
else
  apt-get install -y unrar-free || warn "unrar not found"
fi
# 7-Zip: maiad unpacks 7z, xz, lzma, zst and ISO files with it ($sevenzip)
apt-get install -y 7zip || apt-get install -y p7zip-full || warn "7-Zip not found"

# a handy tool for a quick check
cp -a ${OS}/extras/check-maia-ports.sh /usr/local/bin/
fi

# configtest.pl should work now unless installing a local DB server


# For a host with the web interface (has_part):
# The web server and the web interface
if has_part web; then
stage "Installing the web server and the web interface"
slow
#
# web interface
#

apt-get install -y apache2 apache2-utils 
mkdir -p /var/www/html/maia
cp -r php/* /var/www/html/maia
fi

# enable services
if has_part scan; then
cp ${OS}/extras/maiad.service /etc/systemd/system
systemctl enable maiad
fi

DBINST=`grep -x DB_INSTALL installer.tmpl | wc -l`
DB_INST=`expr $DBINST`

# install mysql server if called for -
if [ $DB_INST -eq 1 ]; then
  echo "creating maia database..."
  # suppress dialog boxes during mysql install -
  apt-get install -q -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" mariadb-server
  # a data folder made new by --rescue (upgrade/rescue.sh): its system tables,
  # which the package makes only when it is installed (what it says is shown
  # only if it fails: it warns of settings Debian's my.cnf has for later)
  if [ ! -d /var/lib/mysql/mysql ]; then
    mariadb-install-db --user=mysql --datadir=/var/lib/mysql --skip-test-db >/tmp/maia-install-db.log 2>&1 \
      || { cat /tmp/maia-install-db.log; fail "mariadb-install-db failed - db needs attention"; needs_attention; }
  fi
  # rows as large as the messages maiad keeps (installer-lib.sh)
  db_packet_conf /etc/mysql/mariadb.conf.d/90-maia.cnf
  systemctl restart mysql
  db_admin create maia
  maia-grants.sh
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem granting maia privileges - db needs attention"
    needs_attention
  fi
  db_client maia < files/maia-mysql-linux.sql
  status=$?
  if [ $status -ne 0 ]; then
    fail "problem importing maia schema - db needs attention"
    needs_attention
  fi
  db_packet_check db_client
fi

ok "stage 1 complete"

#
# the database should be working at this point.
#

# SpamAssassin's Bayes data and TxRep, kept in Maia's database, on a host that
# has SpamAssassin (frontend/sa-sql.sh): before maiad starts, and reads the
# settings
if wants_scripts; then
. ./frontend/sa-sql.sh
sa_sql_setup
fi

# For a host with the mail server and its scanner (PARTS in installer.tmpl;
# has_part, installer-lib.sh):
# ClamAV, maiad and the SpamAssassin rules
if has_part scan; then
stage "Starting ClamAV and maiad"
# set up and start clamd
systemctl enable --now clamav-daemon
systemctl enable --now clamav-freshclam

# start maiad 
systemctl start maiad

# load the spamassassin rulesets -
#
cp files/*.cf /etc/mail/spamassassin/
# /var/lib/maia/scripts/load-sa-rules.pl
# maiad does not use spamd, it replaces spamd
systemctl disable --now spamd
fi

# For a host with the web interface (has_part):
# The web interface's packages and folders
if has_part web; then
install_web_packages

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /var/www/html/maia/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /var/www/html/maia/themes/*/compiled
chown "$(acct_or maia www-data)":www-data /var/www/html/maia/themes/*/compiled
# it holds the database password: root's, readable by the web server's PHP
install -o root -g www-data -m 640 config.php /var/www/html/maia/config.php
mkdir -p /var/www/cache
chown www-data:"$(acct_or maia www-data)" /var/www/cache
chmod 775 /var/www/cache

stage "Restarting the web server"
apachectl restart
fi

ok "stage 2 complete"

stage "Setting up Postfix"
# call postfix setup script
systemctl enable postfix
systemctl start postfix
# (the web interface alone: Postfix only sends its mail, with no
# content_filter, and listens on this host alone)
if has_part scan; then
postfix-setup.sh
else
postfix-setup.sh --web-only
fi
systemctl restart postfix

host=$(tmpl HOST)

stage "Setting up the cron jobs"
# the maintenance jobs, in the crontab of Maia's account, on the one host
# that has that part; sa-update, in root's, where this host has
# SpamAssassin's rules (cron_install, in installer-lib.sh)
cron_install
# rules from channels that others publish, where the install is to have some
# (--sa-add-channel, or SA_CHANNELS in installer.tmpl: frontend/sa-channels.sh)
. ./frontend/sa-channels.sh
sa_channels_setup

stage "The install is done. What to do next:"

# (for a host with the mail server, its scanner and the web interface: one
# with some of them has next_steps_subset, installer-lib.sh)
if has_part scan && has_part web; then
# where filtered mail goes, and how a domain is added (installer-lib.sh)
maia_routing_summary

echo	"any other site specific MTA configuration can be applied now - "
echo
echo
echo    "at this point, a good sanity check would be to run"
echo    " su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl"
echo
echo    "You may now need to edit firewall to allow http access"
echo
echo    "If configtest.pl passes, check the web configuration at"
echo    " http://$host/maia/admin/configtest.php"
echo
# with mailboxes on this host, the web interface takes their logins
# (checked by Dovecot), and internal-init.php, for its own, refuses
if [ "$(delivery)" = local ]; then
echo    "if everything passes, register the first administrator by logging in at"
echo    " http://${host}/maia/login.php?super=register"
echo    "with a mailbox's address and password: an account on this host."
else
echo    "if everything passes, and you are creating a database for the"
echo    "first time, i.e. no existing database, create the initial maia user"
echo    "by visiting http://$host/maia/internal-init.php"
echo
echo    "maia will send your login credentials to the email addess you"
echo    "supplied in the internal-init form. Use those credentials to"
echo    "log into the url below (note the "super=register" arg)"
echo    " http://${host}/maia/login.php?super=register"
fi
echo
# the cron jobs, as cron_install left them (installer-lib.sh)
cron_summary
echo
else
next_steps_subset "su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl"
fi

