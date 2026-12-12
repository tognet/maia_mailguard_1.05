#!/bin/bash
# Starts a fresh Linux system to install Maia Mailguard on: a container of the
# image named, with systemd running in it as on a real host, named maia-test,
# with this source tree copied to /root/maia.
#
#   bash tests/linux/start-system.sh debian:12
#
# The image gets only what a minimal install of that system would have and
# the test itself needs: systemd, and python3 to send the test mail. On
# Debian and Ubuntu, Postfix's install questions are answered beforehand, as
# whoever installs a real host answers them ("Internet Site").
set -eu

image=$1
name=maia-test
hostname=mx.maia.test

case "$image" in
    debian:*|ubuntu:*)
        prepare="apt-get update \
            && printf '%s\n' 'postfix postfix/main_mailer_type select Internet Site' \
                             'postfix postfix/mailname string $hostname' | debconf-set-selections \
            && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
                   systemd systemd-sysv dbus python3 procps ca-certificates \
            && apt-get clean"
        init=/sbin/init ;;
    *rocky*|*alma*|*rhel*)
        prepare="dnf -y install systemd python3 procps-ng hostname && dnf clean all"
        init=/usr/sbin/init ;;
    *)
        echo "no recipe for $image" >&2; exit 2 ;;
esac

docker build -q -t maia-test-system - <<DOCKERFILE
FROM $image
ENV container=docker
RUN $prepare
STOPSIGNAL SIGRTMIN+3
CMD ["$init"]
DOCKERFILE

docker rm -f "$name" >/dev/null 2>&1 || true
docker run -d --name "$name" --hostname "$hostname" \
    --privileged --cgroupns=host -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
    --tmpfs /run --tmpfs /run/lock --tmpfs /tmp:exec \
    maia-test-system >/dev/null

# systemd is up when it reports "running", or "degraded" when a unit that
# has no place in a container failed.
for _ in $(seq 1 60); do
    state=$(docker exec "$name" systemctl is-system-running 2>/dev/null || true)
    case "$state" in running|degraded) break ;; esac
    sleep 1
done
echo "systemd in $image: $state"
case "$state" in
    running|degraded) ;;
    *) docker logs "$name" 2>&1 | tail -n 30; exit 1 ;;
esac
docker exec "$name" systemctl --failed --no-pager --no-legend || true

docker exec "$name" mkdir -p /root/maia
tar --exclude=.git -cf - . | docker exec -i "$name" tar -xf - -C /root/maia
echo "the source tree is in /root/maia"
