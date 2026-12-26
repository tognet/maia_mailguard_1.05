#!/usr/bin/env bash
#
# The Fedora installer, for the releases Fedora supports: Fedora 44 and 45
# when this was written. Each Fedora release is supported for about 13
# months, so one installer serves them all, not one per release.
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

# The packages it installs: linux/packages/fedora.sh, which the upgrade
# reads too (see docs/upgrade.txt)
. "./${OS}/packages/fedora.sh"

fedora_ver=$(. /etc/os-release; echo "${VERSION_ID:-}")
stage "Maia Mailguard: the installer for Fedora (this is Fedora $fedora_ver)"

# It is tested on Fedora 44 and 45. An earlier release no longer gets
# updates, and its packages may be gone from the mirrors: a new install stops
# there (release_check, installer-lib.sh; frontend/releases.sh).

# Maia installed here already: upgraded instead (see docs/upgrade.txt)
upgrade_if_installed "$@"

echo "This script is written for Fedora"
echo "It installs a MariaDB server here, or uses a MariaDB, MySQL or"
echo "PostgreSQL database on another server."
echo 
# (what the questions' first screen says besides: frontend/questions.sh;
# an unattended install has no such screen, and is told here)
MAIA_INSTALL_NOTE="SELinux is set to permissive mode by this installer. To keep it enforcing, Maia needs an SELinux policy of its own, which the installer does not bring."
export MAIA_INSTALL_NOTE
if [ "$UNATTENDED" = 1 ]; then
  echo "$MAIA_INSTALL_NOTE" | fold -s -w 76
  echo
fi

# set path for the install - 
PATH=`pwd`/${OS}/scripts:$PATH
export PATH

# the questions, and their summary's yes, before anything is installed or
# changed here: get the info, write params to file (frontend/questions.sh)
get-info.sh || exit 1

# set selinux to warn mode (where there is SELinux: a container, say, has
# no setenforce)
if command -v setenforce >/dev/null 2>&1; then
  setenforce 0
fi

stage "Installing the base packages"
slow
# basic dependencies - 
yum install -y curl wget make gcc sudo net-tools less which rsync git


echo "If there are no errors, this script will run to completion."
echo
echo "Note that the install could take a good while, dependng on"
echo "available computing power and network bandwidth."
echo
echo "Feel free to take a break!"

stage "Installing Perl and Postfix"
slow
# looks like we need to make sure perl and postfix are installed first
yum install -y perl
yum install -y postfix
systemctl enable postfix
systemctl restart postfix

# apply changes to config files
process-changes.sh

# set up conditions for maia to operate
yum install -y firewalld
systemctl enable firewalld
if has_part scan; then
firewall-cmd --permanent --add-service smtp
firewall-cmd --permanent --add-service smtps
fi
if has_part web; then
firewall-cmd --permanent --add-service http
fi
firewall-cmd --reload

# For a host with Maia's scripts: one with the scanner, or with the
# maintenance jobs (wants_scripts, installer-lib.sh):
# The Perl modules and SpamAssassin
if wants_scripts; then
install_scanner_packages
# a database on another server: do its details reach it? (installer-lib.sh)
db_reachable
else
# the web interface alone: the tools its packages are installed with
yum install -y telnet file tar
fi


# For a host with the mail server and its scanner (PARTS in installer.tmpl;
# has_part, installer-lib.sh):
# ClamAV, Maia's account, maiad, its scripts and helper programs
if has_part scan; then
stage "Installing ClamAV"
slow
yum install -y clamav 
yum install -y clamav-update 
yum install -y clamav-data 
yum install -y clamav-server

# Fedora's ClamAV is packaged as on Rocky Linux 9: the same scan.conf
# serves, with clamd's socket where maiad looks for it.
cp -a /etc/clamd.d/scan.conf /etc/clamd.d/scan.conf-`date +%F`
cp ${OS}/extras/scan.conf-rocky-9 /etc/clamd.d/scan.conf
# scan.conf puts clamd's socket in /run/clamav, which nothing else makes;
# /run is emptied at every boot, so systemd makes it each time
echo 'd /run/clamav 0755 clamscan virusgroup -' > /etc/tmpfiles.d/clamd-maia.conf
systemd-tmpfiles --create /etc/tmpfiles.d/clamd-maia.conf

fi

# For a host with Maia's scripts: one with the scanner, or with the
# maintenance jobs (wants_scripts, installer-lib.sh):
# Maia's account, its scripts and templates; maiad, on a host with the scanner
if wants_scripts; then
stage "Setting up the maia account, maiad and its scripts"
#
# add maia user and chown/chmod its files/dirs
#
useradd -d /var/lib/maia maia
mkdir -p /var/lib/maia
chmod 755 /var/lib/maia

# create and chown dirs
mkdir -p /var/log/maia
chown -R maia:maia /var/log/maia

if has_part scan; then
mkdir -p /var/log/clamav
chmod 775 /var/lib/clamav/
fi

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
if has_part scan; then
chown -R maia:virusgroup /var/lib/maia/tmp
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
cp ${OS}/extras/maiad.service /etc/systemd/system/
fi
fi

# For a host with the mail server and its scanner (has_part):
# maiad's helper programs
if has_part scan; then

stage "Installing maiad's helper programs"
slow
# maiad helpers
yum install -y arc
yum install -y arj
yum install -y cpio
yum install -y lzop
# No pax: Fedora's package leaves it as /usr/bin/opax, as its post-install
# script never makes the pax link (it hands alternatives a stray argument and
# fails). maiad does without it, as on RHEL: tar archives are read with
# Archive::Tar, cpio and rpm archives are unpacked with 7-Zip.
# 7-Zip: maiad unpacks 7z, xz, lzma, zst and ISO files with it ($sevenzip)
yum install -y 7zip || yum install -y p7zip p7zip-plugins || warn "7-Zip not found"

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
yum install -y httpd httpd-tools
systemctl enable httpd
mkdir -p /var/www/html/maia
cp -r php/* /var/www/html/maia
fi

# enable services
if has_part scan; then
systemctl enable maiad.service
systemctl enable clamd@scan.service
systemctl enable clamav-freshclam.service
fi

# install mysql client to begin with - 
yum install -y mariadb 

DBINST=`grep -x DB_INSTALL installer.tmpl | wc -l`
DB_INST=`expr $DBINST`

# install mysql server if called for - 
if [ $DB_INST -eq 1 ]; then
  echo "creating maia database..."
  yum install -y mariadb-server
  systemctl enable mariadb.service
  # rows as large as the messages maiad keeps (installer-lib.sh)
  db_packet_conf /etc/my.cnf.d/maia.cnf
  systemctl start mariadb.service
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
# maiad, ClamAV and the SpamAssassin rules
if has_part scan; then
# start maiad 
systemctl start maiad.service
# run freshclam
echo "running freshclam..."
quietly "ClamAV's signatures (freshclam)" freshclam
stage "Starting ClamAV and maiad"
# start clamd
systemctl start clamd@scan.service

# load the spamassassin rulesets -
#
cp files/*.cf /etc/mail/spamassassin/
fi
# /var/lib/maia/scripts/load-sa-rules.pl

# For a host with the web interface (has_part):
# The web interface's packages and folders
if has_part web; then
install_web_packages

### checkpoint 3

stage "Preparing the web interface's folders"

# temp bug workaround
for i in /var/www/html/maia/themes/*
do
 mkdir -p ${i}/compiled
done

chmod 775 /var/www/html/maia/themes/*/compiled
chown apache:"$(acct_or maia apache)" /var/www/html/maia/themes/*/compiled
# it holds the database password: root's, readable by the web server's PHP
install -o root -g apache -m 640 config.php /var/www/html/maia/config.php
mkdir -p /var/www/cache
chown apache:"$(acct_or maia apache)" /var/www/cache
chmod 775 /var/www/cache

stage "Restarting the web server"
systemctl restart httpd
fi

ok "stage 2 complete"

stage "Setting up Postfix"
# call postfix setup script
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
echo 	"at this point, a good sanity check would be to run"
echo	" su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl" 
echo 
echo	"You may now need to edit firewall to allow http access"
echo	"and set selinux to permissive to allow maia to operate"
echo	"Until appropriate selinux policies can be developed"
echo
echo	"If configtest.pl passes, check the web configuration at"
echo	" http://$host/maia/admin/configtest.php"
echo
# with mailboxes on this host, the web interface takes their logins
# (checked by Dovecot), and internal-init.php, for its own, refuses
if [ "$(delivery)" = local ]; then
echo    "if everything passes, register the first administrator by logging in at"
echo	" http://${host}/maia/login.php?super=register"
echo    "with a mailbox's address and password: an account on this host."
else
echo	"if everything passes, and you are creating a database for the"
echo	"first time, (no existing database) create the initial maia user" 
echo	"by visiting http://$host/maia/internal-init.php"
echo
echo	"maia will send your login credentials to the email addess you"
echo	"supplied in the internal-init form. Use those credentials to"
echo	"log into the url below (note the "super=register" arg)"
echo	" http://${host}/maia/login.php?super=register"
fi
echo
# the cron jobs, as cron_install left them (installer-lib.sh)
cron_summary
echo
echo    "Note that if selinux is enabled, you may need to remediate a"
echo    "number of selinux violations preventing maia components from running."
echo    "The script "fix-selinux-errors.pl" can be run repeatedly until"
echo    "all violations have been remediated."
else
next_steps_subset "su -s /bin/sh maia -c /var/lib/maia/scripts/configtest.pl"
fi

