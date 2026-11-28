#!/bin/sh
set -eu

# Verified against Ubuntu 24.04's list for Mobility Service 9.68.7978.1.
kernel='6.8.0-1070-azure'
entry="Advanced options for Ubuntu>Ubuntu, with Linux $kernel"
current=$(uname -r)

if [ "$current" != "$kernel" ]; then
  if [ ! -f "/boot/vmlinuz-$kernel" ] || [ ! -d "/usr/src/linux-headers-$kernel" ]; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o Acquire::Retries=3 -o APT::Update::Error-Mode=any update
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=300 install -y \
      "linux-image-$kernel" "linux-headers-$kernel"
  fi
  test -f "/boot/vmlinuz-$kernel"
  test -d "/lib/modules/$kernel"
  update-grub
  if ! grep -Fq "menuentry 'Ubuntu, with Linux $kernel'" /boot/grub/grub.cfg; then
    echo "ERROR: the expected GRUB entry for $kernel was not generated." >&2
    exit 1
  fi
  # Trial boot once; the original default remains available if a second boot is needed.
  grub-reboot "$entry"
  printf 'AZ104_ASR_REBOOT_REQUIRED:%s\n' "$kernel"
  exit 0
fi

mkdir -p /etc/default/grub.d
cat > /etc/default/grub.d/99-az104-asr-kernel.cfg <<CONFIG
GRUB_DEFAULT="$entry"
GRUB_SAVEDEFAULT=false
CONFIG
update-grub
grub-editenv /boot/grub/grubenv unset next_entry
printf 'AZ104_ASR_KERNEL_READY:%s\n' "$kernel"
