#!/bin/zsh
# Runs a command in the Linux machine of make-vm.sh, or opens a shell there.
# usage: tools/linux/ssh.sh [command]
set -euo pipefail
name="${ZELDA3_LINUX_VM:-Zelda3 Linux}" key=~/.ssh/zelda3-linux
info="$(prlctl list -i "$name")"
[[ "$info" == *'State: running'* ]] || prlctl start "$name" > /dev/null
mac="$(sed -n 's/.*net0.* mac=\([0-9A-F]*\).*/\1/p' <<< "$info")"
for try in {1..60}; do
  # The start of the machine can leave more than one address. The newest one is in use.
  ip="$(grep -i "$mac" /Library/Preferences/Parallels/parallels_dhcp_leases | sort -t '"' -k 2n | cut -d= -f1 | tail -1)" && nc -z -G 1 "$ip" 22 2> /dev/null && break
  (( try < 60 )) || { echo "The machine \"$name\" does not answer." >&2; exit 1; }
  sleep 1
done
# The machine is on this Mac only, and a new one has a new name for itself.
exec ssh -q -i $key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10 "zelda3@$ip" "$@"
