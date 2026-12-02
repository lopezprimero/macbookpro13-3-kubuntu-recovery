#!/usr/bin/env bash
# Read-only, local. Review all output before publication.
set -u
base=${1:-"$HOME/mac-t1"}
cat /etc/os-release
uname -r
systemctl --version | head -1
printf 'Model: '; cat /sys/class/dmi/id/product_name
for repo in t1-revive t1bridge t1bridge-ubuntu snd_hda_macbookpro; do
  printf '\n[%s]\n' "$repo"
  if git -C "$base/$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git -C "$base/$repo" rev-parse HEAD
    git -C "$base/$repo" describe --tags --always --dirty
    # Record tracked local modifications by name only, not contents.
    git -C "$base/$repo" diff --name-only HEAD
  else
    printf 'Repository not found\n'
  fi
done
printf '\n[Packages]\n'
dpkg-query -W -f='${Package}\t${Version}\n' 't1bridge*' 'libfprint*' 'fprintd' 'libpam-fprintd' 'gir1.2-fprint-2.0' 'usbmuxd' 2>/dev/null || true
printf '\n[DKMS]\n'
dkms status
printf '\n[Boot]\n'
systemd-analyze
