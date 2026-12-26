#!/bin/zsh
# Makes the Linux machine for the builds and the checks in Parallels Desktop: Debian 12 for ARM.
# A program that is built there needs no newer C library than the Linux desktops from 2022 on have,
# and Debian has a cross compiler and the libraries for Intel and AMD (x86-64) too.
#
# It downloads the image from cloud.debian.org (266 MB) and the packages from deb.debian.org.
# The machine does not see the Mac's folders. Its user `zelda3` has no password: only the key
# ~/.ssh/zelda3-linux opens it, and its desktop starts by itself.
#
# usage: tools/linux/make-vm.sh    then: tools/tests/linux.sh, or tools/linux/ssh.sh [command]
set -euo pipefail
cd "${0:A:h:h:h}"
name="${ZELDA3_LINUX_VM:-Zelda3 Linux}" key=~/.ssh/zelda3-linux work=$PWD/build/linux-vm
prlctl list -a -o name | grep -qx "$name *" && { echo "The machine \"$name\" is already there." >&2; exit 1; }
mkdir -p $work/image $work/seed
file=debian-12-generic-arm64.tar.xz from=https://cloud.debian.org/images/cloud/bookworm/latest
curl -fsSL -o $work/image/SHA512SUMS $from/SHA512SUMS
check() { (cd $work/image && grep " $file\$" SHA512SUMS | shasum -a 512 -c - > /dev/null 2>&1); }
check || { curl -fL -o $work/image/$file $from/$file && check; } || { echo "$file has not Debian's checksum." >&2; exit 1; }
[[ -f $key ]] || ssh-keygen -q -t ed25519 -N '' -C zelda3-linux -f $key

# The first start of the image reads this.
echo "instance-id: zelda3-linux" > $work/seed/meta-data
{
  cat tools/linux/cloud-config.yaml
  echo "ssh_authorized_keys: [\"$(cat $key.pub)\"]"
} > $work/seed/user-data
rm -f $work/seed.iso
hdiutil makehybrid -quiet -iso -joliet -default-volume-name cidata -o $work/seed.iso $work/seed

prlctl create "$name" --distribution debian --no-hdd > /dev/null
home="$(prlctl list -i "$name" | sed -n 's/^Home: //p')"
# A plain disk of Parallels is the bytes of the disk itself, so the image goes straight in.
prl_disk_tool create --hdd "${home%/}/disk.hdd" --size 40G --alloc-policy sparse > /dev/null
disk=("${home%/}"/disk.hdd/*.hds)
tar xJOf $work/image/$file disk.raw | dd of="$disk[1]" bs=1m conv=notrunc,sparse iflag=fullblock 2> /dev/null
prlctl set "$name" --device-add hdd --image "${home%/}/disk.hdd" > /dev/null
prlctl set "$name" --device-set cdrom0 --image $work/seed.iso --connect > /dev/null
prlctl set "$name" --cpus 8 --memsize 8192 > /dev/null
prlctl set "$name" --isolate-vm on > /dev/null
prlctl set "$name" --sync-ssh-ids off > /dev/null
prlctl set "$name" --sh-app-host-to-guest off > /dev/null
prlctl set "$name" --sh-app-guest-to-host off > /dev/null
prlctl set "$name" --rosetta-linux on > /dev/null
prlctl set "$name" --startup-view headless > /dev/null
prlctl start "$name" > /dev/null
echo "Debian installs the packages. This takes some minutes."
ready() { tools/linux/ssh.sh 'test -f /var/lib/cloud/instance/boot-finished && systemctl is-active -q lightdm' 2> /dev/null; }
until ready; do sleep 3; done
# The Parallels Tools of this Mac bring Rosetta, which runs the programs for Intel and AMD.
prlctl set "$name" --device-set cdrom0 --image "/Applications/Parallels Desktop.app/Contents/Resources/Tools/prl-tools-lin-arm.iso" --connect > /dev/null
tools/linux/ssh.sh 'sudo mount -o ro /dev/sr0 /mnt && sudo /mnt/install --install-unattended-with-deps > /tmp/tools.log 2>&1 || { tail /tmp/tools.log; exit 1; }; sudo umount /mnt'
# The setup is done. At the next start cloud-init would look for its disc for over four minutes.
tools/linux/ssh.sh 'sudo touch /etc/cloud/cloud-init.disabled'
echo "The machine \"$name\" is ready: tools/linux/ssh.sh"
