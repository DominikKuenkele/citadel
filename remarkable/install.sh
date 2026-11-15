#!/bin/sh
# Run again after a firmware update, which removes the systemd units; configuration and state
# are kept.
set -eu
device=${1:?usage: install.sh root@<device> [server]}
server=${2:-https://citadel.dominik-kuenkele.de}
here=$(dirname "$0")
binary=$here/dist/citadel-remarkable
[ -f "$binary" ] || { echo "Build it first: task remarkable:build" >&2; exit 1; }

ssh "$device" 'mkdir -p /home/root/citadel'
if ! ssh "$device" 'test -f /home/root/citadel/config.json'; then
  printf 'Token for the reMarkable (from Citadel Settings): '
  stty -echo; read -r token; stty echo; echo
  printf '{"server": "%s", "token": "%s"}\n' "$server" "$token" | ssh "$device" 'umask 077; cat > /home/root/citadel/config.json'
fi
ssh "$device" 'systemctl stop citadel-remarkable 2>/dev/null || true'
scp -q "$binary" "$here"/systemd/*.service "$device":/home/root/citadel/
ssh "$device" '
  cd /home/root/citadel
  chmod +x citadel-remarkable
  cp citadel-remarkable.service citadel-remarkable-sleep.service /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable citadel-remarkable-sleep.service
  systemctl enable --now citadel-remarkable.service
  systemctl --no-pager status citadel-remarkable.service | head -n 5
'
