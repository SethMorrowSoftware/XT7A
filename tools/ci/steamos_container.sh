#!/bin/sh
# Start a SteamOS standalone (built by tools/ci/standalone_smoke.py) in an
# Arch Linux container, SteamOS 3's base, with GTK 3 and without GTK 2, as
# on a Steam Deck, and keep the report it writes.
#
#   tools/ci/steamos_container.sh <standalone folder> <report file>
#
# Then: python3 tools/ci/standalone_smoke.py check <standalone folder> <report file>
set -eu
app=$(cd "$1" && pwd)
out=$(cd "$(dirname "$2")" && pwd)
name=$(basename "$2")
image=${XT7A_ARCH_IMAGE:-archlinux:latest}
docker run --rm -v "$app:/app:ro" -v "$out:/out" "$image" sh -euc "
  pacman -Syu --noconfirm --needed gtk3 xorg-server-xvfb xorg-xauth ttf-dejavu >/dev/null
  if pacman -Q gtk2 >/dev/null 2>&1; then echo 'the container has GTK 2'; exit 1; fi
  echo \"glibc \$(pacman -Q glibc | cut -d' ' -f2)\"
  XT7A_APP_REPORT=/out/$name timeout 120 xvfb-run -a /app/XT7-ASmoke
"
