#!/bin/sh
# frontend/release-note.sh install|upgrade: this host's release has reached
# the end of its support, or is about to lose its installer
# (frontend/releases.sh). Says so before the installer asks anything else.
# For a new install it asks whether to go on all the same, with no as the
# answer offered, and leaves with status 1 for a no; before an upgrade it
# only says so, as what comes next asks what to do. Run by release_check
# (installer-lib.sh) for an install that is not unattended, from the top of
# the source tree. How it asks is in frontend/ui.sh.
. ./frontend/ui.sh
. ./frontend/releases.sh
release_here
[ -n "$rel_state" ] || exit 0

if [ "$1" = upgrade ]; then
    ui_note "This system: $rel_name" "$(release_text upgrade)"
else
    ui_yesno "This system: $rel_name" "$(release_text install)

Install Maia Mailguard on it all the same?" no || leave
fi
# (menus leave nothing in install.log)
if [ "$mode" = menus ]; then
    clear >/dev/tty 2>/dev/null || true
    warn "$rel_name has reached the end of its support${rel_ended:+ ($rel_ended)}. For Maia Mailguard: $rel_go"
fi
exit 0
